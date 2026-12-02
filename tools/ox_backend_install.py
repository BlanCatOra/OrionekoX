"""管理当前用户的桌面 CLI 及其版本指针。"""

from contextlib import closing, contextmanager
from dataclasses import dataclass
import errno
import hashlib
import http.client
import json
import os
from pathlib import Path
import platform
import re
import shutil
import stat
import subprocess
import tarfile
import tempfile
import time
import urllib.parse
import urllib.request
import uuid
import zipfile
import zlib


MANAGED_BACKENDS = ("codex", "claude", "opencode")
_CODEX_RELEASES = "https://releases.openai.com/codex"
_CLAUDE_RELEASES = "https://downloads.claude.ai/claude-code-releases"
_OPENCODE_LATEST = "https://opencode.ai/update/api/latest/cli/npm"
_GITHUB_ASSETS = "https://github.com/{repo}/releases/download/{tag}/{asset}"
_GITHUB_RELEASES = "https://api.github.com/repos/{repo}/releases/{reference}"
_DOWNLOAD_HOSTS = {
    "releases.openai.com", "downloads.claude.ai", "opencode.ai",
    "github.com", "api.github.com", "release-assets.githubusercontent.com",
}
_VERSION = re.compile(r"(?:0|[1-9][0-9]{0,8})(?:\.(?:0|[1-9][0-9]{0,8})){2}")
_SHA256 = re.compile(r"[0-9a-f]{64}")
_BAD_PATH_CHAR = re.compile(r'[\\:\x00-\x1f<>"|?*]')
_WINDOWS_DEVICE = re.compile(r"(?:CON|PRN|AUX|NUL|COM[1-9¹²³]|LPT[1-9¹²³]|CONIN\$|CONOUT\$)", re.I)
_CHUNK_SIZE = 1024 * 1024
_MAX_METADATA = 2 * _CHUNK_SIZE
_MAX_DOWNLOAD = 1024 * _CHUNK_SIZE
_MAX_UNPACKED = 2 * _MAX_DOWNLOAD


class BackendInstallError(ValueError):
    """可直接显示给终端用户的安装错误。"""


class _DownloadError(BackendInstallError):
    pass


@dataclass(frozen=True)
class _Target:
    vendor: str
    asset: str
    executable: str
    archive: str = "binary"


@dataclass(frozen=True)
class _Release:
    version: str
    url: str
    sha256: str
    size: int | None = None
    fallback_url: str | None = None


def managed_backend_root():
    if os.name == "nt":
        variable, default = "LOCALAPPDATA", Path.home() / "AppData" / "Local"
    else:
        variable, default = "XDG_DATA_HOME", Path.home() / ".local" / "share"
    base = Path(os.environ.get(variable, ""))
    return (base if base.is_absolute() else default) / "orionekox" / "desktop-harness" / "backends"


def _target(backend):
    if backend not in MANAGED_BACKENDS:
        raise BackendInstallError("托管安装支持 codex、claude 和 opencode。")
    system = platform.system()
    machine = platform.machine().lower()
    arch = {"amd64": "x64", "x86_64": "x64", "arm64": "arm64", "aarch64": "arm64"}.get(machine)
    if system not in ("Linux", "Windows") or not arch:
        raise BackendInstallError(f"没有适用于 {system} {machine} 的 {backend} 托管安装包。")
    windows = system == "Windows"
    suffix = ".exe" if windows else ""
    if backend == "codex":
        cpu = "aarch64" if arch == "arm64" else "x86_64"
        vendor = f"{cpu}-{'pc-windows-msvc' if windows else 'unknown-linux-musl'}"
        return _Target(vendor, f"codex-package-{vendor}.tar.gz", f"bin/codex{suffix}", "tar.gz")
    if backend == "claude":
        vendor = f"{'win32' if windows else 'linux'}-{arch}"
        return _Target(vendor, f"claude{suffix}", f"claude{suffix}")
    vendor = f"{'windows' if windows else 'linux'}-{arch}"
    if arch == "x64":
        vendor += "-baseline"
    archive = "zip" if windows else "tar.gz"
    return _Target(vendor, f"opencode-{vendor}.{archive}", f"opencode{suffix}", archive)


def _require_version(value):
    if not isinstance(value, str) or not _VERSION.fullmatch(value):
        raise BackendInstallError("发行版本应采用 X.Y.Z 格式，例如 2.4.1。")
    return value


def _check_download_url(url):
    parsed = urllib.parse.urlsplit(url)
    if (parsed.scheme != "https" or parsed.hostname not in _DOWNLOAD_HOSTS
            or parsed.username is not None or parsed.port not in (None, 443)):
        raise BackendInstallError("发行下载地址不在官方 HTTPS 站点列表中。")


class _OfficialRedirect(urllib.request.HTTPRedirectHandler):
    def redirect_request(self, req, fp, code, msg, headers, newurl):
        _check_download_url(newurl)
        return super().redirect_request(req, fp, code, msg, headers, newurl)


@contextmanager
def _network_errors(url):
    try:
        yield
    except (OSError, http.client.HTTPException) as exc:
        host = urllib.parse.urlsplit(url).hostname
        raise _DownloadError(f"无法读取官方发行站点 {host}（{exc}）。") from exc


def _open_release(url):
    _check_download_url(url)
    request = urllib.request.Request(url, headers={"User-Agent": "OrionekoX"})
    with _network_errors(url):
        return urllib.request.build_opener(_OfficialRedirect()).open(request, timeout=30)


def _fetch_text(url):
    with _open_release(url) as stream, _network_errors(url):
        data = stream.read(_MAX_METADATA + 1)
    if len(data) > _MAX_METADATA:
        raise BackendInstallError("发行清单超出大小限制。")
    try:
        return data.decode("utf-8")
    except UnicodeError as exc:
        raise BackendInstallError("无法读取官方发行清单的文本。") from exc


def _json_object(data):
    try:
        result = json.loads(data)
    except (ValueError, RecursionError) as exc:
        raise BackendInstallError("无法读取发行或安装清单。") from exc
    if not isinstance(result, dict):
        raise BackendInstallError("发行或安装清单的格式无效。")
    return result


def _require_digest(value):
    if not isinstance(value, str) or not _SHA256.fullmatch(value.lower()):
        raise BackendInstallError("官方发行清单缺少目标文件的 SHA-256。")
    return value.lower()


def _github_asset(repo, tag, asset):
    return _GITHUB_ASSETS.format(repo=repo, tag=tag, asset=asset)


def _github_release(repo, reference):
    return _json_object(_fetch_text(_GITHUB_RELEASES.format(repo=repo, reference=reference)))


def _asset_digest(metadata, name):
    assets = metadata.get("assets")
    if isinstance(assets, list):
        for asset in assets:
            if isinstance(asset, dict) and asset.get("name") == name:
                digest = asset.get("digest")
                if isinstance(digest, str) and digest.startswith("sha256:"):
                    return _require_digest(digest.removeprefix("sha256:"))
    raise BackendInstallError(f"官方发行清单缺少 {name} 的 SHA-256。")


def _codex_release(target, version):
    endpoint = f"releases/{version}/release.json" if version else "channels/latest"
    try:
        metadata = _json_object(_fetch_text(f"{_CODEX_RELEASES}/{endpoint}"))
    except _DownloadError:
        reference = f"tags/rust-v{version}" if version else "latest"
        metadata = _github_release("openai/codex", reference)
    tag = metadata.get("tag_name")
    if not isinstance(tag, str) or not tag.startswith("rust-v"):
        raise BackendInstallError("Codex 发行清单缺少版本标签。")
    resolved = _require_version(tag.removeprefix("rust-v"))
    if version is not None and resolved != version:
        raise BackendInstallError("Codex 发行清单返回了不同的版本。")
    digest = _asset_digest(metadata, target.asset)
    return _Release(resolved, f"{_CODEX_RELEASES}/releases/{resolved}/{target.asset}", digest,
                    fallback_url=_github_asset("openai/codex", tag, target.asset))


def _claude_release(target, version):
    version = version or _require_version(_fetch_text(f"{_CLAUDE_RELEASES}/latest").strip())
    base = f"{_CLAUDE_RELEASES}/{version}"
    manifest = _json_object(_fetch_text(f"{base}/manifest.json"))
    if manifest.get("version") != version:
        raise BackendInstallError("Claude Code 发行清单返回了不同的版本。")
    platforms = manifest.get("platforms")
    entry = platforms.get(target.vendor) if isinstance(platforms, dict) else None
    if not isinstance(entry, dict) or entry.get("binary") != target.asset:
        raise BackendInstallError(f"Claude Code {version} 未发布 {target.vendor} 的目标文件。")
    digest = _require_digest(entry.get("checksum"))
    size = entry.get("size")
    if type(size) is not int or not 0 < size <= _MAX_DOWNLOAD:
        raise BackendInstallError("Claude Code 发行清单中的目标文件大小无效。")
    return _Release(version, f"{base}/{target.vendor}/{target.asset}", digest, size)


def _opencode_release(target, version):
    # GitHub 的默认发行页和 OpenCode 安装器读到的版本可能不同。
    version = version or _require_version(_json_object(_fetch_text(_OPENCODE_LATEST)).get("version"))
    repo, tag = "anomalyco/opencode", f"v{version}"
    try:
        sums = _fetch_text(_github_asset(repo, tag, "SHA256SUMS"))
    except _DownloadError:
        metadata = _github_release(repo, f"tags/{tag}")
        if metadata.get("tag_name") != tag:
            raise BackendInstallError("OpenCode 发行清单返回了不同的版本。")
        digest = _asset_digest(metadata, target.asset)
    else:
        entries = [line.split(maxsplit=1) for line in sums.splitlines()]
        matches = [entry[0] for entry in entries if len(entry) == 2 and entry[1].lstrip("*") == target.asset]
        digest = _require_digest(matches[0] if len(matches) == 1 else None)
    return _Release(version, _github_asset(repo, tag, target.asset), digest)


def _resolve_release(backend, target, version):
    return {"codex": _codex_release, "claude": _claude_release, "opencode": _opencode_release}[backend](target, version)


def _download_to(url, release, path):
    digest = hashlib.sha256()
    size = 0
    deadline = time.monotonic() + 600
    with _open_release(url) as source, path.open("wb") as destination:
        while True:
            with _network_errors(url):
                chunk = source.read(_CHUNK_SIZE)
            if not chunk:
                break
            if time.monotonic() > deadline:
                raise _DownloadError("下载发行文件超时。")
            size += len(chunk)
            if size > (release.size or _MAX_DOWNLOAD):
                raise BackendInstallError("下载的发行文件超出预期大小。")
            destination.write(chunk)
            digest.update(chunk)
    if (release.size is not None and size != release.size) or digest.hexdigest() != release.sha256:
        raise BackendInstallError("发行文件 SHA-256 或大小校验失败。")


def _download(release, path):
    try:
        _download_to(release.url, release, path)
    except _DownloadError:
        if not release.fallback_url:
            raise
        _download_to(release.fallback_url, release, path)


def _safe_member_path(name, is_directory):
    if is_directory and name in (".", "./"):
        return None
    name = name.removeprefix("./")
    if is_directory:
        name = name.removesuffix("/")
    parts = name.split("/")
    if (_BAD_PATH_CHAR.search(name) or any(
            part in ("", ".", "..") or part.endswith((".", " "))
            or _WINDOWS_DEVICE.fullmatch(part.split(".", 1)[0].rstrip()) for part in parts)):
        raise BackendInstallError(f"归档包含无效路径 {name!r}。")
    return parts


def _tar_entries(path):
    with tarfile.open(path, "r:gz") as archive:
        for entry in archive:
            if entry.isdir():
                yield entry.name, 0, False, None
            elif entry.type in (tarfile.REGTYPE, tarfile.AREGTYPE) and entry.sparse is None:
                with archive.extractfile(entry) as source:
                    yield entry.name, entry.size, bool(entry.mode & 0o111), source
            else:
                raise BackendInstallError(f"归档包含不支持的文件类型 {entry.name!r}。")


def _zip_entries(path):
    with zipfile.ZipFile(path) as archive:
        for entry in archive.infolist():
            mode = entry.external_attr >> 16
            is_directory = entry.is_dir()
            if stat.S_IFMT(mode) not in (0, stat.S_IFDIR if is_directory else stat.S_IFREG):
                raise BackendInstallError(f"归档包含不支持的文件类型 {entry.orig_filename!r}。")
            if is_directory:
                yield entry.orig_filename, 0, False, None
            else:
                with archive.open(entry) as source:
                    yield entry.orig_filename, entry.file_size, bool(mode & 0o111), source


def _unpack(archive_path, destination, target):
    destination.mkdir(mode=0o700)
    if target.archive == "binary":
        binary = destination / target.executable
        archive_path.rename(binary)
        binary.chmod(0o755)
        return
    entries = _zip_entries if target.archive == "zip" else _tar_entries
    unpacked = 0
    names = set()
    try:
        with closing(entries(archive_path)) as stream:
            for index, (name, size, executable, source) in enumerate(stream):
                unpacked += size
                if index >= 4096 or size < 0 or unpacked > _MAX_UNPACKED:
                    raise BackendInstallError("归档超出解包大小或文件数量限制。")
                parts = _safe_member_path(name, source is None)
                if parts is None:
                    continue
                key = "/".join(parts).casefold()
                if key in names:
                    raise BackendInstallError(f"归档包含重复路径 {name!r}。")
                names.add(key)
                path = destination.joinpath(*parts)
                if source is None:
                    path.mkdir(parents=True, exist_ok=True)
                else:
                    path.parent.mkdir(parents=True, exist_ok=True)
                    with path.open("xb") as output:
                        shutil.copyfileobj(source, output, _CHUNK_SIZE)
                        if output.tell() != size:
                            raise BackendInstallError(f"归档文件 {name!r} 长度不完整。")
                    path.chmod(0o755 if executable else 0o644)
    except (tarfile.TarError, zipfile.BadZipFile, EOFError, RuntimeError, zlib.error) as exc:
        raise BackendInstallError("无法解包官方发行文件。") from exc


def _local_stat(path):
    info = path.lstat()
    if (stat.S_ISLNK(info.st_mode)
            or getattr(info, "st_file_attributes", 0) & stat.FILE_ATTRIBUTE_REPARSE_POINT
            or path.resolve(strict=True) != path):
        raise BackendInstallError(f"托管路径包含链接 {path}。")
    return info


def _read_json(path):
    if not stat.S_ISREG(_local_stat(path).st_mode):
        raise BackendInstallError(f"安装清单不是普通文件 {path}。")
    with path.open("rb") as stream:
        data = stream.read(64 * 1024 + 1)
    if len(data) > 64 * 1024:
        raise BackendInstallError(f"安装清单超出大小限制 {path}。")
    return _json_object(data)


def _verify_layout(backend, target, version, directory):
    binary = directory / target.executable
    required = [binary]
    if backend == "codex":
        manifest = _read_json(directory / "codex-package.json")
        if (manifest.get("version") != version or manifest.get("target") != target.vendor
                or manifest.get("variant") != "codex" or manifest.get("entrypoint") != target.executable):
            raise BackendInstallError("Codex 归档的版本、目标或入口与发行清单不符。")
        suffix = binary.suffix
        required.extend([directory / f"bin/codex-code-mode-host{suffix}", directory / f"codex-path/rg{suffix}"])
        if suffix:
            required.extend([directory / "codex-resources/codex-command-runner.exe",
                             directory / "codex-resources/codex-windows-sandbox-setup.exe"])
        else:
            required.append(directory / "codex-resources/bwrap")
        if "execServer" in manifest:
            required.append(directory / f"bin/codex-exec-server{suffix}")
    for file in required:
        if not stat.S_ISREG(_local_stat(file).st_mode) or not os.access(file, os.X_OK):
            raise BackendInstallError(f"托管 CLI 缺少可执行文件 {file}。")
    return binary


def _probe_version(backend, binary, version, scratch):
    home = str(scratch)
    env = {name: home for name in ("HOME", "USERPROFILE", "APPDATA", "LOCALAPPDATA", "XDG_DATA_HOME",
                                   "XDG_CONFIG_HOME", "XDG_CACHE_HOME", "XDG_STATE_HOME", "TEMP", "TMP", "TMPDIR")}
    env.update({"PATH": os.defpath, "NO_COLOR": "1"})
    if os.name == "nt":
        for name in ("SystemRoot", "WINDIR", "COMSPEC"):
            if name in os.environ:
                env[name] = os.environ[name]
    expected = {"codex": (f"codex-cli {version}",), "claude": (f"{version} (Claude Code)",),
                "opencode": (version, f"opencode v{version}")}[backend]
    try:
        result = subprocess.run([str(binary), "--version"], cwd=scratch, env=env, stdin=subprocess.DEVNULL,
                                capture_output=True, encoding="utf-8", errors="replace", timeout=15, check=False)
    except (OSError, subprocess.TimeoutExpired) as exc:
        raise BackendInstallError(f"无法运行 {backend} {version} 的版本检查（{exc}）。") from exc
    if result.returncode or result.stdout.strip() not in expected:
        detail = (result.stderr or result.stdout).strip()[:400]
        raise BackendInstallError(f"{backend} {version} 的版本检查失败（退出码 {result.returncode}，{detail}）。")


def _backend_directory(backend, root):
    base = managed_backend_root() if root is None else Path(root).absolute()
    return base.parent.resolve() / base.name / backend


def _require_directory(path):
    if not stat.S_ISDIR(_local_stat(path).st_mode):
        raise BackendInstallError(f"托管路径不是目录 {path}。")


@contextmanager
def _lock(directory):
    for path in (directory.parent, directory):
        path.mkdir(mode=0o700, parents=True, exist_ok=True)
        _require_directory(path)
    path = directory / ".install.lock"
    try:
        if not stat.S_ISREG(_local_stat(path).st_mode):
            raise BackendInstallError(f"安装锁不是普通文件 {path}。")
    except FileNotFoundError:
        pass
    with path.open("a+b") as lock:
        try:
            if os.name == "nt":
                import msvcrt
                lock.seek(0)
                msvcrt.locking(lock.fileno(), msvcrt.LK_NBLCK, 1)
            else:
                import fcntl
                fcntl.flock(lock, fcntl.LOCK_EX | fcntl.LOCK_NB)
        except OSError as exc:
            if exc.errno in (errno.EACCES, errno.EAGAIN, errno.EDEADLK):
                raise BackendInstallError(f"{directory.name} 正在执行另一项托管操作，请稍后重试。") from exc
            raise
        yield


def _read_state(directory, target):
    try:
        _require_directory(directory.parent)
        _require_directory(directory)
        state = _read_json(directory / "active.json")
    except FileNotFoundError:
        return None, None
    for key in ("current", "previous"):
        record = state.get(key)
        if key == "previous" and record is None:
            continue
        if not isinstance(record, dict):
            raise BackendInstallError("托管 CLI 的版本记录无效。")
        version = _require_version(record.get("version"))
        identifier = record.get("directory")
        if (not isinstance(identifier, str) or not re.fullmatch(re.escape(version) + r"-[0-9a-f]{12}", identifier)
                or record.get("target") != target.vendor):
            raise BackendInstallError("托管 CLI 的版本记录与本机目标目录不一致。")
        _require_digest(record.get("sha256"))
    return state["current"], state.get("previous")


def _write_state(directory, current, previous):
    fd, temporary = tempfile.mkstemp(prefix=".active-", dir=directory)
    try:
        with os.fdopen(fd, "w", encoding="utf-8") as stream:
            json.dump({"current": current, "previous": previous}, stream)
            stream.flush()
            os.fsync(stream.fileno())
        for attempt in range(8):
            try:
                os.replace(temporary, directory / "active.json")
                break
            except PermissionError as exc:
                # Windows 上的其他读进程可能短暂持有指针文件。
                if os.name != "nt" or getattr(exc, "winerror", None) not in (5, 32, 33) or attempt == 7:
                    raise
                time.sleep(0.05)
    finally:
        Path(temporary).unlink(missing_ok=True)


def _usable_binary(backend, target, directory, record):
    if record is not None:
        try:
            return _verify_layout(backend, target, record["version"], directory / record["directory"])
        except (OSError, ValueError, RuntimeError):
            pass
    return None


def _result(backend, record, binary, status=None):
    result = {"backend": backend, "version": record["version"], "path": str(binary), "source": "managed"}
    if status is not None:
        result["status"] = status
    return result


def read_managed_backend(backend, *, root=None):
    """读取当前可用的托管入口。活动版本文件缺失时可使用上一版本。"""
    try:
        target = _target(backend)
        directory = _backend_directory(backend, root)
        current, previous = _read_state(directory, target)
        for record in (current, previous):
            if binary := _usable_binary(backend, target, directory, record):
                return _result(backend, record, binary)
    except (OSError, ValueError, RuntimeError):
        pass
    return None


def _prepare_installation(backend, target, release, directory):
    identifier = f"{release.version}-{uuid.uuid4().hex[:12]}"
    with tempfile.TemporaryDirectory(prefix=".stage-", dir=directory, ignore_cleanup_errors=True) as temporary:
        stage = Path(temporary)
        archive, package, probe = (stage / name for name in ("archive", "package", "probe"))
        _download(release, archive)
        _unpack(archive, package, target)
        binary = _verify_layout(backend, target, release.version, package)
        probe.mkdir(mode=0o700)
        _probe_version(backend, binary, release.version, probe)
        package.rename(directory / identifier)
    return {"version": release.version, "directory": identifier, "target": target.vendor, "sha256": release.sha256}


def manage_backend(action, backend, *, version=None, root=None):
    """安装、更新、重建或回退当前用户的托管 CLI。"""
    target = _target(backend)
    if action not in ("install", "upgrade", "repair", "rollback"):
        raise BackendInstallError("请选择 install、upgrade、repair 或 rollback。")
    if version is not None:
        _require_version(version)
        if action != "install":
            raise BackendInstallError("--version 用于首次托管安装。")

    directory = _backend_directory(backend, root)
    with _lock(directory):
        current, previous = _read_state(directory, target)
        usable = _usable_binary(backend, target, directory, current)
        if action == "install" and current:
            if usable and version in (None, current["version"]):
                return _result(backend, current, usable, "up_to_date")
            raise BackendInstallError(f"{backend} 已托管。请使用 ox backend upgrade 或 ox backend repair。")
        if action != "install" and current is None:
            raise BackendInstallError(f"{backend} 没有托管版本。请先运行 ox backend install {backend}。")
        if action == "rollback":
            binary = _usable_binary(backend, target, directory, previous)
            if binary is None:
                raise BackendInstallError(f"{backend} 没有可用的上一托管版本。")
            with tempfile.TemporaryDirectory(prefix=".probe-", dir=directory, ignore_cleanup_errors=True) as temporary:
                _probe_version(backend, binary, previous["version"], Path(temporary))
            _write_state(directory, previous, None)
            return _result(backend, previous, binary, "rolled_back")

        release = _resolve_release(backend, target, current["version"] if action == "repair" else version)
        if action == "upgrade" and tuple(map(int, release.version.split("."))) <= tuple(map(int, current["version"].split("."))):
            if usable:
                return _result(backend, current, usable, "up_to_date")
            raise BackendInstallError(f"{backend} 的托管文件需要修复。请运行 ox backend repair {backend}。")

        record = _prepare_installation(backend, target, release, directory)
        if action == "upgrade" and usable:
            previous = current
        _write_state(directory, record, previous)
        status = {"install": "installed", "upgrade": "upgraded", "repair": "repaired"}[action]
        return _result(backend, record, directory / record["directory"] / target.executable, status)
