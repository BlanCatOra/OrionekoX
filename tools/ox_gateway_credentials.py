"""当前用户的本机网关令牌存储。"""

from contextlib import contextmanager
import os
from pathlib import Path
import re
import secrets
import stat


ENV_NAME = "OX_MANAGED_GATEWAY_TOKEN"
_MAX_TOKEN_BYTES = 4096
_TOKEN = re.compile(rb"[!-~]{1,%d}" % _MAX_TOKEN_BYTES)
_MAX_WINDOWS_BLOB_BYTES = 64 * 1024
_SHARED_WRITE = stat.S_IWGRP | stat.S_IWOTH


def credential_path() -> Path:
    if os.name == "nt":
        base = Path(os.environ.get("APPDATA", ""))
        fallback = ("AppData", "Roaming")
    else:
        base = Path(os.environ.get("XDG_CONFIG_HOME", ""))
        fallback = (".config",)
    if not base.is_absolute():
        try:
            base = Path.home().joinpath(*fallback)
        except RuntimeError:
            raise ValueError("无法确定当前用户的配置目录。") from None
    if not base.is_absolute() or ".." in base.parts:
        raise ValueError("本机网关令牌需要使用不含 .. 的绝对配置目录。")
    return base / "orionekox" / "gateway.token"


@contextmanager
def _storage_directory(path: Path, *, create: bool = False):
    directory = Path(path.anchor)
    if os.name == "nt":
        for name in path.parts[1:]:
            directory /= name
            try:
                info = directory.lstat()
            except FileNotFoundError:
                if not create:
                    raise
                directory.mkdir(exist_ok=True)
                info = directory.lstat()
            if not stat.S_ISDIR(info.st_mode) or info.st_file_attributes & stat.FILE_ATTRIBUTE_REPARSE_POINT:
                raise ValueError("本机网关令牌目录必须是普通目录，请检查符号链接和重解析点。")
        yield None
        return

    uid = os.geteuid()
    flags = os.O_RDONLY | os.O_DIRECTORY | os.O_NOFOLLOW
    fd = os.open(directory, flags)
    try:
        # 逐级通过目录描述符访问，防止路径检查后目录被替换为符号链接。
        for name in path.parts[1:]:
            info = os.fstat(fd)
            shared_without_sticky_bit = info.st_mode & _SHARED_WRITE and not info.st_mode & stat.S_ISVTX
            if info.st_uid not in (0, uid) or shared_without_sticky_bit:
                raise ValueError("本机网关令牌的上级目录可被其他用户修改，请检查目录权限和所有者。")
            if create:
                try:
                    os.mkdir(name, 0o700, dir_fd=fd)
                except FileExistsError:
                    pass
            next_fd = os.open(name, flags, dir_fd=fd)
            os.close(fd)
            fd = next_fd
        info = os.fstat(fd)
        if info.st_uid != uid or info.st_mode & _SHARED_WRITE:
            raise ValueError("本机网关令牌目录必须归当前用户所有，并禁止其他用户写入。")
        yield fd
    finally:
        os.close(fd)


def _dpapi(data: bytes, *, protect: bool) -> bytes:
    import ctypes
    from ctypes import wintypes

    class DataBlob(ctypes.Structure):
        _fields_ = [("cbData", wintypes.DWORD), ("pbData", ctypes.POINTER(ctypes.c_ubyte))]

    crypt32 = ctypes.WinDLL("crypt32.dll", use_last_error=True)
    kernel32 = ctypes.WinDLL("kernel32.dll", use_last_error=True)
    operation = crypt32.CryptProtectData if protect else crypt32.CryptUnprotectData
    blob_pointer = ctypes.POINTER(DataBlob)
    operation.argtypes = [blob_pointer, ctypes.c_void_p, blob_pointer, ctypes.c_void_p,
                          ctypes.c_void_p, wintypes.DWORD, blob_pointer]
    operation.restype = wintypes.BOOL
    free = kernel32.LocalFree
    free.argtypes = [wintypes.HLOCAL]
    free.restype = wintypes.HLOCAL

    buffer = (ctypes.c_ubyte * len(data)).from_buffer_copy(data)
    source = DataBlob(len(data), buffer)
    output = DataBlob()
    # DPAPI 默认使用当前用户的密钥。CRYPTPROTECT_UI_FORBIDDEN 禁止交互提示。
    if not operation(ctypes.byref(source), None, None, None, None, 0x01, ctypes.byref(output)):
        action = "加密" if protect else "解密"
        raise ValueError(f"无法用当前 Windows 用户的密钥{action}本机网关令牌。")
    try:
        return ctypes.string_at(output.pbData, output.cbData)
    finally:
        free(ctypes.cast(output.pbData, wintypes.HLOCAL))


def _read_token(path: Path, directory_fd: int | None) -> str:
    if directory_fd is None:
        info = path.lstat()
        if not stat.S_ISREG(info.st_mode) or info.st_file_attributes & stat.FILE_ATTRIBUTE_REPARSE_POINT:
            raise ValueError("本机网关令牌需要使用普通文件，请检查符号链接和重解析点。")
        with path.open("rb") as stream:
            data = stream.read(_MAX_WINDOWS_BLOB_BYTES + 1)
        if len(data) > _MAX_WINDOWS_BLOB_BYTES:
            raise ValueError("本机网关令牌文件过大。")
        data = _dpapi(data, protect=False)
    else:
        fd = os.open(path.name, os.O_RDONLY | os.O_NOFOLLOW | os.O_NONBLOCK, dir_fd=directory_fd)
        try:
            info = os.fstat(fd)
            if (not stat.S_ISREG(info.st_mode) or info.st_uid != os.geteuid()
                    or stat.S_IMODE(info.st_mode) != 0o600):
                raise ValueError("本机网关令牌需要使用当前用户所有、权限为 0600 的普通文件。")
            with os.fdopen(fd, "rb", closefd=False) as stream:
                data = stream.read(_MAX_TOKEN_BYTES + 2).removesuffix(b"\n")
        finally:
            os.close(fd)
    if not _TOKEN.fullmatch(data):
        raise ValueError("本机网关令牌文件内容无效。")
    return data.decode("ascii")


def _publish_token(path: Path, directory_fd: int | None, data: bytes) -> bool:
    destination = path if directory_fd is None else Path(path.name)
    temporary = destination.with_name(f".gateway-token-{secrets.token_hex(16)}.tmp")
    flags = os.O_WRONLY | os.O_CREAT | os.O_EXCL | getattr(os, "O_BINARY", 0)
    fd = os.open(temporary, flags, 0o600, dir_fd=directory_fd)
    try:
        with os.fdopen(fd, "wb") as stream:
            if directory_fd is not None:
                os.fchmod(fd, 0o600)
            stream.write(data)
            stream.flush()
            os.fsync(fd)
        # 两个平台都在写入完成后发布文件，保留已有的令牌。
        try:
            if directory_fd is None:
                os.rename(temporary, destination)
            else:
                os.link(temporary, destination, src_dir_fd=directory_fd, dst_dir_fd=directory_fd,
                        follow_symlinks=False)
        except FileExistsError:
            return False
        return True
    finally:
        try:
            os.unlink(temporary, dir_fd=directory_fd)
        except FileNotFoundError:
            pass


def init_token() -> bool:
    """初始化令牌，返回本次是否创建文件。"""
    path = credential_path()
    try:
        with _storage_directory(path.parent, create=True) as directory_fd:
            try:
                _read_token(path, directory_fd)
                return False
            except FileNotFoundError:
                pass
            data = secrets.token_urlsafe(32).encode("ascii")
            if directory_fd is None:
                data = _dpapi(data, protect=True)
            if _publish_token(path, directory_fd, data):
                return True
            _read_token(path, directory_fd)
            return False
    except OSError:
        raise ValueError("无法安全初始化本机网关令牌。请检查配置目录、文件权限和符号链接。") from None


def read_token() -> str:
    """读取当前用户的本机网关令牌。"""
    path = credential_path()
    try:
        with _storage_directory(path.parent) as directory_fd:
            return _read_token(path, directory_fd)
    except FileNotFoundError:
        raise ValueError("本机网关令牌尚未初始化。请运行 ox gateway init-token。") from None
    except OSError:
        raise ValueError("无法安全读取本机网关令牌。请检查配置目录、文件权限和符号链接。") from None
