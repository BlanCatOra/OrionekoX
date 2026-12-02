"""桌面终端的后端清单与原生登录入口。"""

import os
from pathlib import Path
import subprocess
import sys


LOGIN_COMMANDS = {
    "codex": ("login",),
    "claude": ("auth", "login"),
    "opencode": ("auth", "login"),
    "kiro": ("login",),
}
NATIVE_BACKENDS = ("codex", "claude", "opencode")


def binary_architecture(path):
    """从 ELF 或 PE 文件头读取架构。脚本及未识别的文件返回 None。"""
    try:
        with open(path, "rb") as binary:
            header = binary.read(64)
            if len(header) >= 20 and header[:4] == b"\x7fELF":
                encoding = {1: "little", 2: "big"}.get(header[5])
                if header[4] in (1, 2) and encoding is not None and header[6] == 1:
                    machine = int.from_bytes(header[18:20], encoding)
                    return {3: "x86", 40: "arm", 62: "x86_64", 183: "arm64"}.get(machine)
            if len(header) == 64 and header[:2] == b"MZ":
                offset = int.from_bytes(header[60:64], "little")
                binary.seek(offset)
                pe = binary.read(6)
                if len(pe) == 6 and pe[:4] == b"PE\0\0":
                    machine = int.from_bytes(pe[4:6], "little")
                    return {0x014C: "x86", 0x01C4: "arm", 0x8664: "x86_64",
                            0xAA64: "arm64", 0xA641: "arm64", 0xA64E: "arm64"}.get(machine)
    except OSError:
        pass
    return None


def resolve_backend_command(bridge, backend, *, mode=None):
    binary = bridge.backend_binary_name(backend)
    command = bridge.find_cli_command(binary, mode=mode)
    if command and os.path.isfile(command[0]):
        return [os.path.abspath(command[0]), *command[1:]]
    return None


def _windows_launcher(backend):
    if sys.platform != "win32":
        return None
    for directory in os.get_exec_path():
        if not directory:
            continue
        for extension in (".cmd", ".bat", ".ps1"):
            path = Path(directory.strip('"')) / (backend + extension)
            if os.path.isfile(path):
                return str(path.absolute())
    return None


def _installation(path, source, version, *, selected):
    return {"path": path, "resolvedPath": os.path.realpath(path) if path else None,
            "source": source, "version": version,
            "architecture": binary_architecture(path) if path else None,
            "selected": selected}


def _diagnostic(backend, startup, authentication):
    state, reason = startup["state"], startup.get("reason")
    if state == "missing":
        if backend == "kiro":
            return "请将已安装的 kiro-cli 加入 PATH。"
        return f"请将 {backend} 加入 PATH，或运行 ox backend install {backend}。"
    if reason == "not_executable":
        return "请检查文件的执行权限。"
    if reason == "shell_launcher":
        if backend == "kiro":
            return "请将 Kiro CLI 的原生可执行文件加入 PATH。"
        return f"找到脚本启动器。请将原生 .exe 加入 PATH，或运行 ox backend install {backend}。"
    if reason == "unsupported_version" and backend == "kiro":
        return f'Kiro 的 V2 ACP 需要 Kiro CLI {startup.get("minimumVersion", "2.36.0")} 或更新版本。'
    if reason == "timeout":
        return f'版本探测在 {startup["seconds"]} 秒后超时。'
    if reason == "signal":
        return f'版本探测被信号 {startup["signal"]} 终止。'
    if "exitCode" in startup:
        return f'版本探测退出码为 {startup["exitCode"]}。'
    if state != "ready":
        return "无法启动 CLI。请检查安装路径和依赖。"
    if authentication == "signed_out":
        return f"运行 ox backend login {backend} 登录。"
    if authentication == "unknown" and backend in LOGIN_COMMANDS:
        if backend == "opencode":
            return "OpenCode 按 Provider 管理凭据。运行 opencode auth list 查看连接。"
        return "原生 CLI 未返回可识别的登录状态。"
    return ""


def list_backends(bridge, *, managed_lookup=None):
    """列出桌面支持的安装项，以及 Host 已发现的其它后端。"""
    known = tuple(name for name in LOGIN_COMMANDS if name in bridge.CAPABILITIES)
    other_backends = [name for name in bridge.HARNESSES
                      if name not in (*known, "fake", "generic")]
    entries = []
    for backend in (*known, *other_backends):
        command = resolve_backend_command(bridge, backend)
        native = backend in NATIVE_BACKENDS
        if command is None and backend not in known:
            continue
        managed = managed_lookup(backend) if managed_lookup and native else None
        version, authentication = "", "unknown"
        if command:
            path = command[0]
            version, startup = bridge.probe_cli_startup(backend, command)
            if startup["state"] == "ready" and backend in LOGIN_COMMANDS:
                authentication = bridge.probe_cli_login(backend, command)
        else:
            present = resolve_backend_command(bridge, backend, mode=os.F_OK)
            path = present[0] if present else _windows_launcher(bridge.backend_binary_name(backend))
            startup = {"state": "missing"}
            if path:
                startup = {"state": "failed",
                           "reason": "not_executable" if present else "shell_launcher"}

        managed_path = managed["path"] if managed else None
        source = "missing"
        if path:
            selected_managed = managed_path and os.path.normcase(path) == os.path.normcase(managed_path)
            source = "managed" if selected_managed else "path"
        current = _installation(path, source, version, selected=command is not None)
        installations = [current] if path else []
        if managed_path and source != "managed":
            installations.append(_installation(managed_path, "managed", managed["version"],
                                               selected=False))
        entries.append({**current, "id": backend, "label": bridge.CAPABILITIES[backend]["label"],
                        "found": command is not None, "command": command, "startup": startup,
                        "authentication": authentication, "installations": installations,
                        "diagnostic": _diagnostic(backend, startup, authentication)})
    return entries


def login_backend(bridge, backend, *, cwd=None):
    """通过当前终端运行原生登录命令，返回退出状态。"""
    if backend not in LOGIN_COMMANDS:
        raise ValueError("请选择支持原生登录的 CLI。")
    command = resolve_backend_command(bridge, backend)
    if not command or (sys.platform == "win32" and not command[0].lower().endswith(".exe")):
        raise ValueError(f"找不到可运行的 {backend}。请运行 ox backend list 查看安装状态。")
    result = subprocess.run([*command, *LOGIN_COMMANDS[backend]], cwd=cwd, shell=False)
    return 128 - result.returncode if result.returncode < 0 and os.name == "posix" else result.returncode
