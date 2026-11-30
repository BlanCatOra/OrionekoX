"""Rebuild the compact archive from the pinned upstream releases."""

import hashlib
from pathlib import Path
import subprocess
import sys
import tarfile
import tempfile

HERE = Path(__file__).resolve().parent
SOURCES = {
    "libarchive-3.8.11.tar.xz": "a3dc0872b1b39da34dc18ef1b944f0f11ffd37425d70ae04be679279f1cf43d2",
    "xz-5.8.4.tar.xz": "4ce24038fd4221e0d13bc1a2de7a4db56e90b92b3bf75321f6c14be73f65de4b",
    "bzip2-1.0.8.tar.gz": "ab5a03176ee106d3f0fa90e381da478ddae405918153cca248e682cd0c4a2269",
}
BZIP2_FILES = {
    "LICENSE", "README", "blocksort.c", "bzlib.c", "bzlib.h", "bzlib_private.h",
    "compress.c", "crctable.c", "decompress.c", "huffman.c", "randtable.c",
}


def retain(package, name):
    if package.startswith("libarchive-"):
        return (
            name in {
                "CMakeLists.txt", "COPYING", "README.md", "build/version",
                "libarchive/test/CMakeLists.txt", "cat/CMakeLists.txt",
                "tar/CMakeLists.txt", "cpio/CMakeLists.txt", "unzip/CMakeLists.txt",
                "cat/test/CMakeLists.txt", "tar/test/CMakeLists.txt",
                "cpio/test/CMakeLists.txt", "unzip/test/CMakeLists.txt",
                "build/pkgconfig/libarchive.pc.in",
            }
            or name.startswith(("build/cmake/", "contrib/android/include/"))
            or (name.startswith("libarchive/") and name.count("/") == 1)
        )
    if package.startswith("xz-"):
        return (
            name in {"AUTHORS", "CMakeLists.txt", "README"}
            or name.startswith(("COPYING", "cmake/", "src/common/", "src/liblzma/"))
        )
    return name in BZIP2_FILES


def copy_release(source, digest, destination):
    with source.open("rb") as release:
        if hashlib.file_digest(release, "sha256").hexdigest() != digest:
            raise ValueError(f"Unexpected SHA-256 for {source.name}")
        release.seek(0)
        package = source.name.rsplit(".tar.", 1)[0]
        with tarfile.open(fileobj=release) as archive:
            for entry in archive:
                if not entry.isfile() or not entry.name.startswith(package + "/"):
                    continue
                name = entry.name.removeprefix(package + "/")
                if retain(package, name):
                    archive.extract(entry, destination, filter="data")


def write_bundle(destination, source_root):
    with tarfile.open(destination, mode="w:xz", format=tarfile.GNU_FORMAT, preset=6) as bundle:
        for path in sorted(source_root.rglob("*")):
            if not path.is_file():
                continue
            info = tarfile.TarInfo(path.relative_to(source_root).as_posix())
            info.mode = 0o644
            info.size = path.stat().st_size
            with path.open("rb") as payload:
                bundle.addfile(info, payload)


def main():
    if len(sys.argv) != 3:
        raise SystemExit("Usage: prepare_sources.py <release-directory> <output.tar.xz>")
    releases = Path(sys.argv[1])
    result = Path(sys.argv[2])
    with tempfile.TemporaryDirectory(prefix="ox-workspace-archive-") as temporary:
        source_root = Path(temporary)
        for name, digest in SOURCES.items():
            copy_release(releases / name, digest, source_root)
        for patch in ("libarchive-workspace-limits.patch", "libarchive-workspace-integration.patch"):
            with (HERE / patch).open("rb") as source:
                subprocess.run(
                    ["patch", "--batch", "--forward", "-p1"],
                    cwd=source_root / "libarchive-3.8.11", stdin=source, check=True,
                )
        write_bundle(result, source_root)


if __name__ == "__main__":
    main()
