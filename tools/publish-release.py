#!/usr/bin/env python3
"""Validate the 4-APK + SHA256SUMS release candidate matrix; only --publish creates the tag and Release (never clobbers)."""
import argparse
import hashlib
import json
import os
import re
import subprocess
import sys
from pathlib import Path

from sanitize_scan import scan

DEFAULT_ROOT = Path(__file__).resolve().parents[1]
REPOSITORY = "BlanCatOra/OrionekoX"


def run_cmd(cwd: Path, *args: str) -> str:
    try:
        return subprocess.check_output(args, cwd=cwd, text=True, stderr=subprocess.STDOUT).strip()
    except subprocess.CalledProcessError as exc:
        out = (exc.output or "").strip()
        raise SystemExit(f"Command failed ({' '.join(args)}): {out or exc.returncode}") from exc


def require(condition: bool, message: str) -> None:
    if not condition:
        raise SystemExit(message)


def resolve_build_tools(repo_root: Path) -> Path:
    sdk = os.environ.get("ANDROID_HOME") or os.environ.get("ANDROID_SDK_ROOT")
    if not sdk:
        properties = repo_root / "local.properties"
        if properties.exists():
            sdk = next(
                (line.split("=", 1)[1].strip() for line in properties.read_text(encoding="utf-8").splitlines()
                 if line.startswith("sdk.dir=")),
                None,
            )
    require(bool(sdk), "Set ANDROID_HOME or local.properties sdk.dir")
    bt_36 = Path(sdk) / "build-tools" / "36.0.0"
    if (bt_36 / "aapt2").is_file() and (bt_36 / "apksigner").is_file():
        return bt_36
    bt_root = Path(sdk) / "build-tools"
    if bt_root.is_dir():
        for cand in sorted(bt_root.iterdir(), reverse=True):
            if (cand / "aapt2").is_file() and (cand / "apksigner").is_file():
                return cand
    raise SystemExit(f"No usable build-tools (aapt2 + apksigner) found under {sdk}")


def parse_checksums(checksums_path: Path) -> dict[str, str]:
    require(checksums_path.is_file(), f"Missing checksums manifest: {checksums_path}")
    lines = [ln.strip() for ln in checksums_path.read_text(encoding="utf-8").splitlines() if ln.strip()]
    require(len(lines) == 4, f"SHA256SUMS must contain exactly 4 APK entries, got {len(lines)}")
    parsed: dict[str, str] = {}
    for line in lines:
        m = re.fullmatch(r"([a-fA-F0-9]{64})\s+\*?([^\s/]+)", line)
        require(m is not None, f"Invalid SHA256SUMS line format: {line}")
        digest, filename = m.group(1).lower(), m.group(2)
        require(filename not in parsed, f"Duplicate filename in SHA256SUMS: {filename}")
        parsed[filename] = digest
    return parsed


def inspect_apk(
    build_tools: Path,
    apk_path: Path,
    expected_pkg: str,
    expected_ver_name: str,
    expected_vc_suffix: str,
    expected_abis: set[str],
    expected_debuggable: bool,
    expected_cert_sha256: str,
) -> dict:
    resolved = apk_path.resolve()
    require(resolved.is_file(), f"Missing APK: {apk_path}")
    badging = run_cmd(build_tools, str(build_tools / "aapt2"), "dump", "badging", str(resolved))
    pkg_match = re.search(
        r"package:\s+name='([^']+)'\s+versionCode='(\d+)'\s+versionName='([^']+)'",
        badging,
    )
    require(pkg_match is not None, f"Unable to parse package badging from {apk_path.name}")
    pkg_name, version_code, version_name = pkg_match.group(1), pkg_match.group(2), pkg_match.group(3)
    require(
        pkg_name == expected_pkg and version_name == expected_ver_name,
        f"APK identity mismatch in {apk_path.name}: got {pkg_name}@{version_name}, expected {expected_pkg}@{expected_ver_name}",
    )
    require(
        len(version_code) >= 2 and version_code.endswith(expected_vc_suffix),
        f"APK ABI versionCode suffix mismatch in {apk_path.name}: got {version_code}, expected *{expected_vc_suffix}",
    )
    is_debuggable = "application-debuggable" in badging
    require(
        is_debuggable == expected_debuggable,
        f"APK debuggable flag mismatch in {apk_path.name}: got debuggable={is_debuggable}, expected {expected_debuggable}",
    )
    abis_match = re.search(r"^native-code:(.*)$", badging, re.M)
    actual_abis = set(re.findall(r"'([^']+)'", abis_match.group(1))) if abis_match else set()
    require(
        actual_abis == expected_abis,
        f"Unexpected native ABIs in {apk_path.name}: got {sorted(actual_abis)}, expected {sorted(expected_abis)}",
    )
    certs_out = run_cmd(build_tools, str(build_tools / "apksigner"), "verify", "--print-certs", str(resolved))
    cert_match = re.search(r"Signer #1 certificate SHA-256 digest:\s*([a-fA-F0-9]+)", certs_out)
    require(cert_match is not None, f"Missing Signer #1 SHA-256 certificate in {apk_path.name}")
    actual_cert = cert_match.group(1).lower()
    require(
        actual_cert == expected_cert_sha256,
        f"Signing certificate mismatch in {apk_path.name}: got {actual_cert}, expected {expected_cert_sha256}",
    )
    sha256 = hashlib.sha256(resolved.read_bytes()).hexdigest()
    return {
        "path": resolved,
        "name": apk_path.name,
        "package": pkg_name,
        "versionName": version_name,
        "versionCode": version_code,
        "baseVersionCode": version_code[:-1],
        "debuggable": is_debuggable,
        "abis": sorted(actual_abis),
        "certSha256": actual_cert,
        "sha256": sha256,
    }


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("version", help="Semantic version major.minor.patch (without leading v)")
    parser.add_argument("dual_standalone_apk", type=Path, help="Standalone dual-ABI (arm64-v8a + x86_64) APK")
    parser.add_argument("arm64_standalone_apk", type=Path, help="Standalone arm64-v8a APK")
    parser.add_argument("dual_debug_apk", type=Path, help="Debug dual-ABI (arm64-v8a + x86_64) APK")
    parser.add_argument("arm64_debug_apk", type=Path, help="Debug arm64-v8a APK")
    parser.add_argument("checksums", type=Path, help="SHA256SUMS.txt covering all 4 APKs")
    parser.add_argument("notes", type=Path, help="Sanitized release notes ending with single aicoding")
    parser.add_argument("--publish", action="store_true", help="Create tag and GitHub Release after all gates pass")
    parser.add_argument("--repo-root", type=Path, default=DEFAULT_ROOT, help="Git repository root")
    parser.add_argument(
        "--skip-remote-check",
        action="store_true",
        help="Offline local gate test only (strictly forbidden with --publish)",
    )
    args = parser.parse_args()

    repo_root = args.repo_root.resolve()
    require(not (args.publish and args.skip_remote_check), "--skip-remote-check cannot be combined with --publish")
    require(re.fullmatch(r"\d+\.\d+\.\d+", args.version) is not None, "Expected version format major.minor.patch")

    # 1. Git branch, clean working tree, origin & tag non-collision gates
    require(run_cmd(repo_root, "git", "branch", "--show-current") == "main", "Expected current branch to be main")
    require(not run_cmd(repo_root, "git", "status", "--porcelain"), "Dirty working tree: commit or resolve local changes first")
    remote = run_cmd(repo_root, "git", "remote", "get-url", "origin")
    require(
        remote in {f"https://github.com/{REPOSITORY}.git", f"git@github.com:{REPOSITORY}.git"},
        f"Unexpected origin URL: {remote}",
    )
    head = run_cmd(repo_root, "git", "rev-parse", "HEAD")
    tag = "v" + args.version
    require(not run_cmd(repo_root, "git", "tag", "-l", tag), f"Local version tag already exists: {tag}")

    if not args.skip_remote_check:
        remote_main = run_cmd(repo_root, "git", "ls-remote", "origin", "refs/heads/main")
        require(bool(remote_main) and remote_main.split()[0] == head, "Local HEAD must equal pushed origin/main commit")
        require(not run_cmd(repo_root, "git", "ls-remote", "origin", f"refs/tags/{tag}"), f"Remote version tag already exists: {tag}")
        repo_info = json.loads(run_cmd(repo_root, "gh", "api", f"repos/{REPOSITORY}"))
        require(bool(repo_info.get("private")) and not bool(repo_info.get("fork")), "Expected a private standalone repository")
        releases = json.loads(run_cmd(repo_root, "gh", "api", "--paginate", "--slurp", f"repos/{REPOSITORY}/releases"))
        require(
            not any(r.get("tag_name") == tag for page in releases for r in page),
            f"GitHub Release already exists for {tag} (overwriting/clobbering is prohibited)",
        )

    # 2. Full reachable commit history sanitization scan
    sanitize_script = repo_root / "tools" / "sanitize_scan.py"
    if sanitize_script.is_file():
        run_cmd(repo_root, sys.executable, str(sanitize_script), "--all")

    # 3. Four-APK binary inspection & certificate verification
    build_tools = resolve_build_tools(repo_root)
    rel_cert = os.environ.get("OX_RELEASE_CERT_SHA256", "").strip().lower().replace(":", "")
    require(bool(re.fullmatch(r"[a-f0-9]{64}", rel_cert)), "Set OX_RELEASE_CERT_SHA256 to the 64-hex approved certificate SHA-256")
    dbg_cert = os.environ.get("OX_DEBUG_CERT_SHA256", rel_cert).strip().lower().replace(":", "")
    require(bool(re.fullmatch(r"[a-f0-9]{64}", dbg_cert)), "Invalid OX_DEBUG_CERT_SHA256 format")

    specs = [
        (args.dual_standalone_apk, "io.github.blancatora.orionekox", args.version, "9", {"arm64-v8a", "x86_64"}, False, rel_cert),
        (args.arm64_standalone_apk, "io.github.blancatora.orionekox", args.version, "8", {"arm64-v8a"}, False, rel_cert),
        (args.dual_debug_apk, "io.github.blancatora.orionekox.debug", f"{args.version}-debug", "9", {"arm64-v8a", "x86_64"}, True, dbg_cert),
        (args.arm64_debug_apk, "io.github.blancatora.orionekox.debug", f"{args.version}-debug", "8", {"arm64-v8a"}, True, dbg_cert),
    ]
    inspected = [inspect_apk(build_tools, *sp) for sp in specs]

    names = [item["name"] for item in inspected]
    require(len(set(names)) == 4, f"All 4 APK filenames must be distinct, got: {names}")
    base_codes = {item["baseVersionCode"] for item in inspected}
    require(len(base_codes) == 1, f"All 4 APKs must share the exact same base versionCode, got: {sorted(base_codes)}")

    # 4. SHA256SUMS.txt 1-to-1 verification over all 4 APKs
    manifest_map = parse_checksums(args.checksums)
    for item in inspected:
        fname = item["name"]
        require(fname in manifest_map, f"APK missing from SHA256SUMS.txt: {fname}")
        require(
            manifest_map[fname] == item["sha256"],
            f"SHA256 mismatch for {fname}: manifest={manifest_map[fname]}, actual={item['sha256']}",
        )

    # 5. Release notes sanitization & single trailing aicoding marker
    require(args.notes.is_file(), f"Missing release notes file: {args.notes}")
    notes_text = args.notes.read_text(encoding="utf-8").strip()
    require(bool(notes_text), "Release notes cannot be empty")
    require(not scan("release-notes.md", notes_text.encode("utf-8"), "notes"), "Release notes failed sanitization scan")
    note_lines = notes_text.splitlines()
    require(
        note_lines[-1].strip() == "aicoding" and sum(1 for ln in note_lines if "aicoding" in ln) == 1,
        "Release notes must end with a single 'aicoding' line and contain no duplicate markers",
    )

    # 标题沿用发布说明首行：`OrionekoX <版本> — <一句话主题>`（历史 Release 都是这个形状）。
    title_line = note_lines[0].strip()
    require(title_line.startswith(f"OrionekoX {args.version}"),
            f"发布说明首行应以 'OrionekoX {args.version}' 开头，实际: {title_line[:60]}")

    summary = {
        "repository": REPOSITORY,
        "title": title_line,
        "commit": head,
        "tag": tag,
        "baseVersionCode": next(iter(base_codes)),
        "files": [
            {
                "name": item["name"],
                "package": item["package"],
                "versionName": item["versionName"],
                "versionCode": item["versionCode"],
                "debuggable": item["debuggable"],
                "abis": item["abis"],
                "sha256": item["sha256"],
            }
            for item in inspected
        ],
        "checksumsFile": args.checksums.name,
        "validated": True,
        "publishRequested": args.publish,
    }
    print(json.dumps(summary, indent=2, ensure_ascii=False))

    if not args.publish:
        return

    # 发布：先建草稿，再逐个上传并核对 digest，最后解除草稿。
    #
    # 2026-11-13 实测：`gh release create` 一次带 4 个 APK（约 50 MB）会整条失败，
    # 留下只有 SHA256SUMS 的半成品草稿，脚本却已退出。逐个上传 + 断点续传 +
    # 服务端 digest 比对，才能保证「要么全在，要么明确报错」，也不会覆盖已有资产。
    assets = [(str(item["path"]), item["name"], item["sha256"]) for item in inspected]
    sums_path = args.checksums.resolve()
    sums_name = args.checksums.name
    local_sums = {}
    for line in sums_path.read_text(encoding="utf-8").splitlines():
        line = line.strip()
        if not line:
            continue
        digest, _, fname = line.partition("  ")
        local_sums[fname.strip()] = digest.strip()
    assets.append((str(sums_path), sums_name, local_sums.get(sums_name, "")))

    def gh(*argv, check=True):
        return subprocess.run(["gh", *argv], cwd=repo_root, text=True,
                              capture_output=True, check=check)

    def remote_assets():
        out = gh("release", "view", tag, "--repo", REPOSITORY, "--json", "assets")
        import json as _json
        return {a["name"]: (a.get("digest") or "") for a in _json.loads(out.stdout)["assets"]}

    # 已有同名草稿则续传（不覆盖已上传资产）
    existing = gh("release", "view", tag, "--repo", REPOSITORY, "--json", "isDraft", check=False)
    if existing.returncode == 0:
        import json as _json
        if not _json.loads(existing.stdout).get("isDraft"):
            raise SystemExit(f"Release {tag} 已发布存在，禁止覆盖")
        print(f"[resume] 继续未完成的草稿 {tag}", flush=True)
    else:
        gh("release", "create", tag, "--repo", REPOSITORY, "--draft",
           "--target", head, "--title", title_line,
           "--notes-file", str(args.notes))

    for attempt in range(3):
        have = remote_assets()
        missing = [(path, name, digest) for path, name, digest in assets if name not in have]
        if not missing:
            break
        for path, name, _digest in missing:
            for retry in range(3):
                r = gh("release", "upload", tag, path, "--repo", REPOSITORY, check=False)
                if r.returncode == 0:
                    break
                err = (r.stderr or r.stdout or "").strip()
                if "already exists" in err:
                    break
                print(f"[retry {retry + 1}] 上传 {name} 失败: {err[:200]}", flush=True)
                import time as _time
                _time.sleep(2 * (retry + 1))
            else:
                raise SystemExit(f"资产上传失败且重试耗尽: {name}（草稿保留，可重跑脚本续传）")

    # 服务端 digest 必须与本地一致
    have = remote_assets()
    for _path, name, digest in assets:
        if name not in have:
            raise SystemExit(f"上传后仍缺失资产: {name}（草稿保留，可重跑续传）")
        if digest and not have[name].endswith(digest):
            raise SystemExit(f"远端 digest 与本地不符: {name} local={digest} remote={have[name]}")

    gh("release", "edit", tag, "--repo", REPOSITORY, "--draft=false")
    print(f"[published] https://github.com/{REPOSITORY}/releases/tag/{tag}", flush=True)


if __name__ == "__main__":
    main()
