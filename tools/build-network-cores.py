#!/usr/bin/env python3
"""Builds userspace ox-tailnet and ox-mihomo binaries into gitignored staging dirs.

Never commits compiled binaries to Git.
"""

import argparse
import os
import shutil
import subprocess
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
TAILNET_DIR = ROOT / "tools" / "ox-tailnet"
MIHOMO_VERSION = "v1.19.6"
DEFAULT_CACHE_ROOT = Path(os.environ.get("TMPDIR", "/tmp")) / "ox-net-cache"

TARGETS = {
    "linux-amd64": {
        "goos": "linux",
        "goarch": "amd64",
        "out_dir": ROOT / "flutter" / "build" / "ox-network-cores" / "linux-amd64",
        "tailnet_name": "ox-tailnet",
        "mihomo_name": "ox-mihomo",
    },
    "android-arm64": {
        "goos": "android",
        "goarch": "arm64",
        "out_dir": ROOT / "flutter" / "android" / "app" / "build" / "oxNetJniLibs" / "arm64-v8a",
        "tailnet_name": "libox-tailnet.so",
        "mihomo_name": "libox-mihomo.so",
    },
    "android-x86_64": {
        "goos": "android",
        "goarch": "amd64",
        "out_dir": ROOT / "flutter" / "android" / "app" / "build" / "oxNetJniLibs" / "x86_64",
        "tailnet_name": "libox-tailnet.so",
        "mihomo_name": "libox-mihomo.so",
    },
}


def find_go_binary() -> str:
    env_go = os.environ.get("OX_GO_BIN", "").strip()
    if env_go and Path(env_go).exists():
        return env_go
    preferred = Path.home() / "orioneko-toolchain" / "go" / "bin" / "go"
    if preferred.exists():
        return str(preferred)
    found = shutil.which("go")
    if found:
        return found
    raise RuntimeError("Go toolchain not found")


def run(cmd: list[str], cwd: Path, env: dict[str, str]) -> None:
    print(f"+ ({cwd}) {' '.join(cmd)}")
    subprocess.run(cmd, cwd=str(cwd), env=env, check=True)


def build_tailnet(go_bin: str, target_name: str, spec: dict, env_base: dict[str, str]) -> Path:
    out_dir: Path = spec["out_dir"]
    out_dir.mkdir(parents=True, exist_ok=True)
    out_path = out_dir / spec["tailnet_name"]
    env = {
        **env_base,
        "CGO_ENABLED": "0",
        "GOOS": spec["goos"],
        "GOARCH": spec["goarch"],
    }
    run([go_bin, "build", "-trimpath", "-ldflags=-s -w", "-o", str(out_path), "."], TAILNET_DIR, env)
    out_path.chmod(0o755)
    return out_path


def ensure_mihomo_source(cache_root: Path) -> Path:
    src_dir = cache_root / f"mihomo-{MIHOMO_VERSION}"
    if (src_dir / "go.mod").exists():
        return src_dir
    src_dir.parent.mkdir(parents=True, exist_ok=True)
    subprocess.run(
        [
            "git",
            "clone",
            "--depth",
            "1",
            "--branch",
            MIHOMO_VERSION,
            "https://github.com/MetaCubeX/mihomo.git",
            str(src_dir),
        ],
        check=True,
    )
    return src_dir


def build_mihomo(
    go_bin: str,
    mihomo_src: Path,
    target_name: str,
    spec: dict,
    env_base: dict[str, str],
) -> Path:
    out_dir: Path = spec["out_dir"]
    out_dir.mkdir(parents=True, exist_ok=True)
    out_path = out_dir / spec["mihomo_name"]
    env = {
        **env_base,
        "CGO_ENABLED": "0",
        "GOOS": spec["goos"],
        "GOARCH": spec["goarch"],
    }
    run(
        [
            go_bin,
            "build",
            "-trimpath",
            "-tags",
            "with_gvisor",
            "-ldflags=-s -w",
            "-o",
            str(out_path),
            ".",
        ],
        mihomo_src,
        env,
    )
    out_path.chmod(0o755)
    return out_path


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument(
        "--target",
        action="append",
        choices=sorted(TARGETS.keys()),
        help="Target platform(s) to build; defaults to linux-amd64",
    )
    parser.add_argument(
        "--only",
        choices=["all", "tailnet", "mihomo"],
        default="all",
    )
    parser.add_argument(
        "--cache-dir",
        default=str(DEFAULT_CACHE_ROOT if DEFAULT_CACHE_ROOT.exists() else Path("/tmp/ox-net-cache")),
    )
    args = parser.parse_args()

    targets = args.target or ["linux-amd64"]
    cache_dir = Path(args.cache_dir)
    cache_dir.mkdir(parents=True, exist_ok=True)
    gocache = cache_dir / "gocache"
    gomodcache = cache_dir / "gomodcache"
    gocache.mkdir(parents=True, exist_ok=True)
    gomodcache.mkdir(parents=True, exist_ok=True)

    go_bin = find_go_binary()
    env_base = {
        **os.environ,
        "TMPDIR": str(cache_dir),
        "GOCACHE": str(gocache),
        "GOMODCACHE": str(gomodcache),
    }

    mihomo_src: Path | None = None
    if args.only in ("all", "mihomo"):
        mihomo_src = ensure_mihomo_source(cache_dir)

    for target_name in targets:
        spec = TARGETS[target_name]
        if args.only in ("all", "tailnet"):
            built = build_tailnet(go_bin, target_name, spec, env_base)
            print(f"built {built} ({built.stat().st_size} bytes)")
        if args.only in ("all", "mihomo") and mihomo_src is not None:
            built = build_mihomo(go_bin, mihomo_src, target_name, spec, env_base)
            print(f"built {built} ({built.stat().st_size} bytes)")

    return 0


if __name__ == "__main__":
    sys.exit(main())
