#!/usr/bin/env python3
"""Verify and package a release bundle for the current desktop target."""

import argparse
import hashlib
import json
import re
import struct
import subprocess
import tarfile
import zipfile
from pathlib import Path

from sanitize_scan import scan_artifact


ROOT = Path(__file__).resolve().parents[1]
TARGETS = {
    "linux-x64": ("linux/x64/release/bundle", "linux-x86_64", 62),
    "linux-arm64": ("linux/arm64/release/bundle", "linux-arm64", 183),
    "windows-x64": ("windows/x64/runner/Release", "windows-x64", 0x8664),
    "windows-arm64": ("windows/arm64/runner/Release", "windows-arm64", 0xAA64),
}
BUILD_ARTIFACTS = {".pdb", ".lib", ".exp", ".obj", ".ilk", ".debug", ".pyc"}


def desktop_version():
    source = ROOT / "flutter/lib/core/services/settings/ox_app_version.dart"
    match = re.search(r"const String oxDesktopVersion = '(\d+\.\d+\.\d+)';", source.read_text(encoding="utf-8"))
    if not match:
        raise ValueError("Desktop version is missing")
    return match[1]


def machine(path):
    with path.open("rb") as stream:
        head = stream.read(64)
        if head[:4] == b"\x7fELF" and head[4:6] == b"\x02\x01":
            return struct.unpack_from("<H", head, 18)[0]
        if head[:2] == b"MZ":
            stream.seek(struct.unpack_from("<I", head, 60)[0])
            pe = stream.read(6)
            if pe[:4] == b"PE\0\0":
                return struct.unpack_from("<H", pe, 4)[0]
    raise ValueError(f"Unrecognized executable format: {path.name}")


def release_files(bundle, windows, expected):
    executables = (
        (
            "orionekox.exe", "ox.exe", "flutter_windows.dll",
            "libexec/ox-desktop-control.exe", "libexec/ox-voice-audio.exe",
        )
        if windows
        else ("orionekox", "lib/libflutter_linux_gtk.so", "libexec/ox-desktop-control")
    )
    if windows:
        runtime = ("msvcp140.dll", "vcruntime140.dll")
        if expected == TARGETS["windows-x64"][2]:
            runtime += ("vcruntime140_1.dll",)
        executables += runtime + tuple(f"libexec/{name}" for name in runtime)
    for name in executables:
        path = bundle / name
        if not path.is_file():
            raise ValueError(f"Missing release file: {name}")
        if machine(path) != expected:
            raise ValueError(f"Wrong architecture: {name}")
    for name in (
        "data/app.so" if windows else "lib/libapp.so",
        "data/icudtl.dat",
        "data/flutter_assets/AssetManifest.bin",
        "libexec/ox-harness-bridge.py",
        "libexec/ox-cli.py",
        "libexec/ox_backends.py",
        "libexec/ox_backend_install.py",
        "libexec/ox_native_profiles.py",
        "libexec/ox_model_gateway.py",
        "libexec/ox_gateway_credentials.py",
        "libexec/ox_gateway_protocol.py",
        "libexec/ox_gateway_replay.py",
        "libexec/ox_tui.py",
        "libexec/vendor/tomli/__init__.py",
        "libexec/vendor/tomli/_parser.py",
        "libexec/vendor/tomli/_re.py",
        "libexec/vendor/tomli/_types.py",
        "libexec/vendor/tomli/LICENSE",
        *(("ox",) if not windows else ()),
    ):
        path = bundle / name
        if not path.is_file() or path.stat().st_size == 0:
            raise ValueError(f"Missing release file: {name}")
    files = []
    for item in sorted(bundle.rglob("*")):
        if item.is_symlink():
            raise ValueError(f"Unexpected symlink: {item.relative_to(bundle)}")
        if item.is_file() and item.suffix.lower() not in BUILD_ARTIFACTS:
            files.append(item)
    for item in files:
        relative = item.relative_to(bundle).as_posix()
        findings = scan_artifact(relative, item.read_bytes())
        if findings:
            raise ValueError(f"Release content check failed: {relative} ({', '.join(findings)})")
    return files


def package(target, out):
    build_path, target_name, expected = TARGETS[target]
    windows = target.startswith("windows")
    bundle = ROOT / "flutter/build" / build_path
    version = desktop_version()
    name = f"OrionekoX-Desktop-{version}-{target_name}"
    out.mkdir(parents=True, exist_ok=True)
    destination = out / (name + (".zip" if windows else ".tar.gz"))
    paths = release_files(bundle, windows, expected)
    if windows:
        with zipfile.ZipFile(destination, "w", zipfile.ZIP_DEFLATED) as archive:
            for path in paths:
                archive.write(path, f"{name}/{path.relative_to(bundle).as_posix()}")
    else:
        with tarfile.open(destination, "w:gz") as archive:
            for path in paths:
                entry = archive.gettarinfo(path, f"{name}/{path.relative_to(bundle).as_posix()}")
                entry.uid = entry.gid = 0
                entry.uname = entry.gname = ""
                with path.open("rb") as stream:
                    archive.addfile(entry, stream)
    with destination.open("rb") as stream:
        digest = hashlib.file_digest(stream, "sha256").hexdigest()
    head = subprocess.check_output(["git", "rev-parse", "HEAD"], cwd=ROOT, text=True).strip()
    receipt = {"version": version, "target": target, "commit": head,
               "asset": destination.name, "sha256": digest}
    (out / f"{target}.json").write_text(json.dumps(receipt) + "\n", encoding="utf-8")
    print(f"{destination.name} {digest}")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--version", action="store_true")
    parser.add_argument("--build-number", action="store_true")
    parser.add_argument("--target", choices=TARGETS)
    parser.add_argument("--output", type=Path)
    args = parser.parse_args()
    if args.version:
        print(desktop_version())
    elif args.build_number:
        major, minor, patch = (int(item) for item in desktop_version().split("."))
        print(major * 10000 + minor * 100 + patch)
    elif args.target and args.output:
        package(args.target, args.output)
    else:
        parser.error("specify --version or --target and --output")


if __name__ == "__main__":
    main()
