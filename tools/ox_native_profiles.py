"""Named desktop CLI configurations referenced by project routes."""

import hashlib
import importlib.util
import json
import os
from pathlib import Path
import re
import stat
import sys
from functools import lru_cache


PROFILE_NAME = re.compile(r"[A-Za-z0-9][A-Za-z0-9_.-]{0,47}")
DEFAULT_PROFILE = "official"
MAX_CONFIG_BYTES = 2 * 1024 * 1024
PROFILE_FORMATS = {
    "codex": ((".config.toml",), "codex-profile"),
    "claude": ((".json",), "claude-settings"),
    "opencode": ((".json", ".jsonc"), "opencode-config"),
}
_JSONC_COMMENTS = re.compile(r'("(?:\\.|[^"\\])*")|(?://[^\r\n]*|/\*.*?\*/)', re.S)
_JSONC_TRAILING_COMMAS = re.compile(r'("(?:\\.|[^"\\])*")|,(?=\s*[}\]])', re.S)
_FILE_REFERENCE = re.compile(r"\{file:([^}\r\n]+)\}")


@lru_cache(maxsize=1)
def toml_reader():
    try:
        import tomllib
        return tomllib
    except ModuleNotFoundError:
        package = Path(__file__).with_name("vendor") / "tomli"
        spec = importlib.util.spec_from_file_location(
            "_ox_tomli", package / "__init__.py", submodule_search_locations=[str(package)])
        if spec is None or spec.loader is None:
            raise ValueError("桌面包缺少 Codex 配置解析组件。")
        module = importlib.util.module_from_spec(spec)
        sys.modules[spec.name] = module
        spec.loader.exec_module(module)
        return module


def codex_provider_overrides(path):
    with path.open("rb") as source:
        raw = source.read(MAX_CONFIG_BYTES + 1)
    if len(raw) > MAX_CONFIG_BYTES:
        raise ValueError("Provider 配置文件超过 2 MiB。")
    config = toml_reader().loads(raw.decode("utf-8"))
    fields = ("model", "model_provider", "model_providers", "openai_base_url", "model_reasoning_effort",
              "model_verbosity", "model_context_window", "model_auto_compact_token_limit", "service_tier",
              "web_search")
    overrides = {key: config[key] for key in fields if key in config}
    selected = overrides.get("model_provider", "")
    providers = overrides.get("model_providers", {})
    if not isinstance(selected, str) or not isinstance(providers, dict):
        raise ValueError("Codex 的 Provider 配置格式无效。")
    json.dumps(overrides, allow_nan=False)
    return overrides


def config_home(variable, fallback):
    path = Path(os.environ.get(variable, ""))
    return path if path.is_absolute() else fallback


def profile_directory(backend):
    home = Path.home()
    if backend == "codex":
        return config_home("CODEX_HOME", home / ".codex")
    if os.name == "nt":
        root = config_home("APPDATA", home / "AppData" / "Roaming")
    else:
        root = config_home("XDG_CONFIG_HOME", home / ".config")
    return root / "orionekox" / "harness-profiles" / backend


def selectable_name(name):
    return name != DEFAULT_PROFILE and bool(PROFILE_NAME.fullmatch(name))


def profile_file(backend, name):
    directory = profile_directory(backend)
    formats = PROFILE_FORMATS.get(backend)
    if not formats or not selectable_name(name):
        raise ValueError("请选择该 CLI 可用的 Provider 配置。")
    matches = []
    for suffix in formats[0]:
        candidate = directory / (name + suffix)
        try:
            info = candidate.stat()
        except FileNotFoundError:
            continue
        if not stat.S_ISREG(info.st_mode) or not 0 < info.st_size <= MAX_CONFIG_BYTES:
            raise ValueError("Provider 配置需为有效的普通文件，大小上限为 2 MiB。")
        matches.append(candidate)
    if len(matches) != 1:
        if matches:
            raise ValueError("发现同名的 Provider 配置文件，请保留要使用的文件。")
        raise ValueError("找不到所选的 Provider 配置文件。")
    return matches[0]


def profile_digest(path):
    if not stat.S_ISREG(path.stat().st_mode):
        raise ValueError("Provider 配置文件无法读取。")
    with path.open("rb") as stream:
        content = stream.read(MAX_CONFIG_BYTES + 1)
    if not 0 < len(content) <= MAX_CONFIG_BYTES:
        raise ValueError("Provider 配置文件为空或超过 2 MiB。")
    return hashlib.sha256(content).hexdigest()


def config_object(text):
    without_comments = _JSONC_COMMENTS.sub(lambda match: match[1] or " ", text)
    normalized = _JSONC_TRAILING_COMMAS.sub(lambda match: match[1] or "", without_comments)
    data = json.loads(normalized)
    if not isinstance(data, dict):
        raise ValueError("Provider 配置应为 JSON 对象。")
    return data


def resolve_file_references(value, directory):
    if isinstance(value, dict):
        return {key: resolve_file_references(item, directory) for key, item in value.items()}
    if isinstance(value, list):
        return [resolve_file_references(item, directory) for item in value]
    if not isinstance(value, str):
        return value

    def replacement(match):
        reference = Path(match[1]).expanduser()
        return "{file:" + (directory / reference).as_posix() + "}"

    return _FILE_REFERENCE.sub(replacement, value)


_OPENCODE_FILENAMES = ("opencode.json", "opencode.jsonc")
_OPENCODE_PROVIDER_KEYS = ("provider", "providers")
_OPENCODE_V1_IDS = {"azure-cognitive-services": "azure", "google-vertex-anthropic": "google-vertex"}
_OPENCODE_INLINE_SIZE_ERROR = ("OpenCode 的 Provider 设置超过当前系统的环境变量长度上限。"
                               "请缩小所选配置或 OPENCODE_CONFIG_CONTENT 后重试。")


def _opencode_config_file(path):
    with path.open("rb") as source:
        raw = source.read(MAX_CONFIG_BYTES + 1)
    if len(raw) > MAX_CONFIG_BYTES:
        raise ValueError("Provider 配置文件超过 2 MiB。")
    try:
        return config_object(raw.decode("utf-8-sig"))
    except (ValueError, RecursionError):
        raise ValueError("OpenCode 配置须为有效的 JSON 或 JSONC 对象。") from None


def _opencode_provider_id(field, name):
    if field == "provider":
        return _OPENCODE_V1_IDS.get(name, name)
    return name


def _opencode_provider_entries(config):
    for field in _OPENCODE_PROVIDER_KEYS:
        providers = config.get(field)
        if isinstance(providers, dict):
            for name, definition in providers.items():
                yield _opencode_provider_id(field, name), definition


def _check_opencode_provider_ids(config, source):
    names = (*config, *(name for name, _ in _opencode_provider_entries(config)))
    if any("{env:" in name or "{file:" in name for name in names):
        raise ValueError(f"无法核对{source}的 Provider ID。请使用固定的配置键名和 Provider ID。")


def _opencode_system_directory(environ):
    if sys.platform == "win32":
        return Path(environ.get("PROGRAMDATA") or environ.get("ProgramData") or r"C:\ProgramData") / "opencode"
    if sys.platform == "darwin":
        return Path("/Library/Application Support/opencode")
    return Path("/etc/opencode")


def _opencode_native_configs(cwd, environ):
    # OpenCode v2 searches the working directory and its parents, and loads system settings last.
    home_key = "USERPROFILE" if sys.platform == "win32" else "HOME"
    home = Path(environ.get(home_key) or Path.home())
    config_home = Path(environ.get("XDG_CONFIG_HOME") or home / ".config")
    global_dir = cwd / (environ.get("OPENCODE_CONFIG_DIR") or config_home / "opencode")
    system_dir = _opencode_system_directory(environ)
    for directory, source in ((global_dir, "全局 OpenCode 配置"), (system_dir, "系统 OpenCode 配置")):
        for filename in _OPENCODE_FILENAMES:
            yield directory / filename, source

    project_disabled = environ.get("OPENCODE_CONFIG_PROJECT_DISABLE", environ.get("OPENCODE_DISABLE_PROJECT_CONFIG"))
    if (project_disabled or "").lower() in ("1", "true"):
        return
    if cwd in (global_dir.resolve(), system_dir.resolve()):
        return
    for parent in (cwd, *cwd.parents):
        for directory in (parent, parent / ".opencode"):
            for filename in _OPENCODE_FILENAMES:
                yield directory / filename, "项目 OpenCode 配置"


def _check_opencode_native_providers(path, provider_ids, cwd, environ):
    for native_path, source in _opencode_native_configs(cwd, environ):
        if native_path == path:
            continue
        try:
            if not stat.S_ISREG(native_path.stat().st_mode):
                continue
            native = _opencode_config_file(native_path)
        except (FileNotFoundError, NotADirectoryError):
            continue
        except (OSError, ValueError):
            raise ValueError(f"无法核对{source}中的 Provider。请检查 {native_path.name} 文件。") from None
        _check_opencode_provider_ids(native, source)
        # Same-ID request settings can survive native merging, including per-model settings.
        for name, definition in _opencode_provider_entries(native):
            if name in provider_ids and isinstance(definition, dict) and definition.keys() - {"name"}:
                raise ValueError(f"所选 Provider ID 与{source}中设置连接参数的 Provider 重复。"
                                 "请在所选配置中使用独立的 Provider ID，并更新对应的模型选择。")


def _check_opencode_inline_size(content, path, environ):
    entry = f"OPENCODE_CONFIG_CONTENT={content}\0"
    if sys.platform == "win32":
        if len(entry.encode("utf-16-le")) // 2 > 32767:
            raise ValueError(_OPENCODE_INLINE_SIZE_ERROR)
        return
    entry_size = len(os.fsencode(entry))
    if sys.platform.startswith("linux") and entry_size > 32 * os.sysconf("SC_PAGE_SIZE"):
        raise ValueError(_OPENCODE_INLINE_SIZE_ERROR)

    limit = os.sysconf("SC_ARG_MAX")
    environment_size = entry_size + len(os.fsencode(f"OPENCODE_CONFIG={path}\0")) + sum(
        len(os.fsencode(f"{key}={value}\0")) for key, value in environ.items()
        if key not in ("OPENCODE_CONFIG", "OPENCODE_CONFIG_CONTENT")
    )
    if limit > 0 and environment_size >= limit:
        raise ValueError(_OPENCODE_INLINE_SIZE_ERROR)


def opencode_overrides(path, inherited, *, cwd=None, environ=None):
    environ = os.environ if environ is None else environ
    cwd = Path(cwd).resolve() if cwd is not None else Path.cwd()
    config = _opencode_config_file(path)
    if any(field in config and not isinstance(config[field], dict) for field in _OPENCODE_PROVIDER_KEYS):
        raise ValueError("所选 OpenCode 配置中的 provider 和 providers 须为 JSON 对象。")
    _check_opencode_provider_ids(config, "所选 OpenCode 配置")
    provider_ids = {name for name, _ in _opencode_provider_entries(config)}
    if provider_ids:
        _check_opencode_native_providers(path, provider_ids, cwd, environ)

    try:
        prior = config_object(inherited) if inherited else {}
    except (ValueError, RecursionError):
        raise ValueError("OPENCODE_CONFIG_CONTENT 须为有效的 JSON 或 JSONC 对象。") from None
    if provider_ids:
        _check_opencode_provider_ids(prior, "现有 OpenCode 环境配置")
        for field in _OPENCODE_PROVIDER_KEYS:
            if isinstance(prior.get(field), dict):
                # Keep other inline providers, and replace the selected IDs in both OpenCode spellings.
                prior[field] = {name: definition for name, definition in prior[field].items()
                                if _opencode_provider_id(field, name) not in provider_ids}

    overlay = {key: config[key] for key in (*_OPENCODE_PROVIDER_KEYS, "model", "small_model") if key in config}
    overlay = resolve_file_references(overlay, path.parent)
    for field in _OPENCODE_PROVIDER_KEYS:
        if isinstance(prior.get(field), dict) and isinstance(overlay.get(field), dict):
            overlay[field] = {**prior[field], **overlay[field]}
    try:
        content = json.dumps({**prior, **overlay}, ensure_ascii=False, separators=(",", ":"), allow_nan=False)
        _check_opencode_inline_size(content, path, environ)
    except UnicodeError:
        raise ValueError("OpenCode 的 Provider 设置包含无法传递给 CLI 的字符。") from None
    return content


def available_profiles(backend):
    entries = [{"id": DEFAULT_PROFILE, "label": "CLI 默认", "source": "native-default"}]
    formats = PROFILE_FORMATS.get(backend)
    if not formats:
        return entries
    suffixes, source = formats
    directory = profile_directory(backend)
    try:
        candidates = {
            file.name.removesuffix(suffix) for file in directory.iterdir()
            for suffix in suffixes if file.name.endswith(suffix)
        }
    except FileNotFoundError:
        return entries
    for name in sorted(candidates):
        if not selectable_name(name):
            continue
        try:
            profile_file(backend, name)
        except ValueError:
            continue
        entries.append({"id": name, "label": name, "source": source})
        if len(entries) >= 128:
            break
    return entries
