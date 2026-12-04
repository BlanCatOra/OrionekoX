#!/usr/bin/env python3
"""Validate the 4-APK + SHA256SUMS release candidate matrix; only --publish creates the tag and Release (never clobbers)."""
from __future__ import annotations

import argparse
import hashlib
import json
import os
import re
import subprocess
import sys
import tarfile
import time
from pathlib import Path
from zipfile import ZipFile

from sanitize_scan import scan, scan_artifact

DESKTOP_TARGETS = {
    "linux-x64": ("linux-x86_64", ".tar.gz"),
    "linux-arm64": ("linux-arm64", ".tar.gz"),
    "windows-x64": ("windows-x64", ".zip"),
    "windows-arm64": ("windows-arm64", ".zip"),
}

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
    required = ("aapt2", "apksigner", "zipalign")
    if all((bt_36 / tool).is_file() for tool in required):
        return bt_36
    bt_root = Path(sdk) / "build-tools"
    if bt_root.is_dir():
        for cand in sorted(bt_root.iterdir(), reverse=True):
            if all((cand / tool).is_file() for tool in required):
                return cand
    raise SystemExit(f"No usable build-tools (aapt2, apksigner, zipalign) found under {sdk}")


def sha256_file(path: Path) -> str:
    digest = hashlib.sha256()
    with path.open("rb") as file:
        for block in iter(lambda: file.read(1024 * 1024), b""):
            digest.update(block)
    return digest.hexdigest()


def parse_checksums(checksums_path: Path, expected_count: int = 4) -> dict[str, str]:
    require(checksums_path.is_file(), f"Missing checksums manifest: {checksums_path}")
    lines = [ln.strip() for ln in checksums_path.read_text(encoding="utf-8").splitlines() if ln.strip()]
    require(len(lines) == expected_count, f"SHA256SUMS must contain exactly {expected_count} entries, got {len(lines)}")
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
    with ZipFile(resolved) as archive:
        for entry in archive.infolist():
            if entry.is_dir():
                continue
            findings = scan_artifact(entry.filename, archive.read(entry))
            require(not findings,
                    f"Release content check failed: {apk_path.name}/{entry.filename} ({', '.join(findings)})")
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
    run_cmd(build_tools, str(build_tools / "zipalign"), "-c", "-P", "16", "4", str(resolved))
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
        "sha256": sha256_file(resolved),
    }


def remote_tag_commit(repo_root: Path, tag: str) -> str | None:
    ref = f"refs/tags/{tag}"
    result = run_cmd(repo_root, "git", "ls-remote", "origin", ref, f"{ref}^{{}}")
    refs = {name: sha for sha, name in (line.split() for line in result.splitlines())}
    return refs.get(f"{ref}^{{}}", refs.get(ref))


def require_remote_main(repo_root: Path, head: str) -> None:
    remote_main = run_cmd(repo_root, "git", "ls-remote", "origin", "refs/heads/main")
    require(bool(remote_main) and remote_main.split()[0] == head, "Local HEAD must equal pushed origin/main commit")


def inspect_release_assets(release: dict, expected: dict[str, str], *, complete: bool) -> set[str]:
    seen = set()
    for asset in release["assets"]:
        name = asset["name"]
        require(name in expected and name not in seen, f"Unexpected remote asset: {name}")
        require(asset.get("digest") == f"sha256:{expected[name]}", f"Remote asset digest mismatch: {name}")
        seen.add(name)
    if complete:
        require(seen == expected.keys(), f"Missing remote assets: {', '.join(sorted(expected.keys() - seen))}")
    return seen


def resolve_desktop_version(repo_root: Path, explicit: str | None) -> str:
    if explicit:
        require(re.fullmatch(r"\d+\.\d+\.\d+", explicit) is not None, "Expected desktop version format major.minor.patch")
        return explicit
    source = repo_root / "flutter/lib/core/services/settings/ox_app_version.dart"
    match = re.search(r"const String oxDesktopVersion = '(\d+\.\d+\.\d+)';", source.read_text(encoding="utf-8"))
    require(match is not None, "Desktop version is missing in ox_app_version.dart")
    return match.group(1)


def inspect_desktop_package(
    desktop_dir: Path,
    target: str,
    expected_version: str,
    expected_commit: str,
) -> dict:
    target_name, suffix = DESKTOP_TARGETS[target]
    receipt_path = desktop_dir / f"{target}.json"
    require(receipt_path.is_file(), f"Missing desktop receipt: {receipt_path}")
    receipt = json.loads(receipt_path.read_text(encoding="utf-8"))
    expected_asset = f"OrionekoX-Desktop-{expected_version}-{target_name}{suffix}"
    require(receipt.get("version") == expected_version, f"Desktop version mismatch in {receipt_path.name}")
    require(receipt.get("target") == target, f"Desktop target mismatch in {receipt_path.name}")
    require(receipt.get("commit") == expected_commit, f"Desktop commit mismatch in {receipt_path.name}: {receipt.get('commit')} != {expected_commit}")
    require(receipt.get("asset") == expected_asset, f"Desktop asset mismatch in {receipt_path.name}: {receipt.get('asset')}")
    archive_path = (desktop_dir / expected_asset).resolve()
    require(archive_path.is_file(), f"Missing desktop archive: {archive_path}")
    digest = sha256_file(archive_path)
    require(digest == receipt.get("sha256"), f"Desktop SHA256 mismatch for {expected_asset}")
    if suffix == ".zip":
        with ZipFile(archive_path) as archive:
            for entry in archive.infolist():
                if entry.is_dir():
                    continue
                findings = scan_artifact(entry.filename, archive.read(entry))
                require(not findings, f"Release content check failed: {expected_asset}/{entry.filename} ({', '.join(findings)})")
    else:
        with tarfile.open(archive_path, "r:gz") as archive:
            for member in archive.getmembers():
                if not member.isfile():
                    continue
                extracted = archive.extractfile(member)
                data = extracted.read() if extracted is not None else b""
                findings = scan_artifact(member.name, data)
                require(not findings, f"Release content check failed: {expected_asset}/{member.name} ({', '.join(findings)})")
    return {
        "path": archive_path,
        "name": expected_asset,
        "target": target,
        "version": expected_version,
        "sha256": digest,
    }


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("version", help="Semantic version major.minor.patch (without leading v)")
    parser.add_argument("dual_standalone_apk", metavar="dual_release_apk", type=Path,
                        help="Release dual-ABI (arm64-v8a + x86_64) APK")
    parser.add_argument("arm64_standalone_apk", metavar="arm64_release_apk", type=Path,
                        help="Release arm64-v8a APK")
    parser.add_argument("dual_debug_apk", type=Path, help="Debug dual-ABI (arm64-v8a + x86_64) APK")
    parser.add_argument("arm64_debug_apk", type=Path, help="Debug arm64-v8a APK")
    parser.add_argument("checksums", type=Path, help="SHA256SUMS.txt covering all release archives")
    parser.add_argument("notes", type=Path, help="Sanitized release notes with a title line and bullet items")
    parser.add_argument("--desktop-dir", type=Path, default=None, help="Directory with 4 desktop archives and JSON receipts for combined release")
    parser.add_argument("--desktop-version", default=None, help="Expected desktop version (defaults to oxDesktopVersion)")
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

    existing_draft = False
    if not args.skip_remote_check:
        require_remote_main(repo_root, head)
        repo_info = json.loads(run_cmd(repo_root, "gh", "api", f"repos/{REPOSITORY}"))
        require(
            repo_info.get("private") and not repo_info.get("fork") and repo_info.get("default_branch") == "main",
            "Expected a private standalone repository with main as its default branch",
        )
        releases = json.loads(run_cmd(repo_root, "gh", "api", "--paginate", "--slurp", f"repos/{REPOSITORY}/releases"))
        matching = [r for page in releases for r in page if r.get("tag_name") == tag]
        require(
            not matching or (len(matching) == 1 and matching[0].get("draft")),
            f"Conflicting GitHub Release for {tag}",
        )
        existing_draft = bool(matching)
        tag_commit = remote_tag_commit(repo_root, tag)
        require(
            tag_commit is None or (existing_draft and tag_commit == head),
            f"Conflicting remote version tag: {tag}",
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

    # 4. Optional 4-package Desktop verification + SHA256SUMS.txt 1-to-1 verification
    desktop_items = []
    if args.desktop_dir is not None:
        desktop_ver = resolve_desktop_version(repo_root, args.desktop_version)
        desktop_dir = args.desktop_dir.resolve()
        require(desktop_dir.is_dir(), f"Missing desktop directory: {args.desktop_dir}")
        desktop_items = [
            inspect_desktop_package(desktop_dir, target, desktop_ver, head)
            for target in DESKTOP_TARGETS
        ]

    all_items = [*inspected, *desktop_items]
    all_names = [item["name"] for item in all_items]
    require(len(set(all_names)) == len(all_items), f"All release filenames must be distinct, got: {all_names}")

    manifest_map = parse_checksums(args.checksums, expected_count=len(all_items))
    require(args.checksums.name == "SHA256SUMS.txt", "Expected the manifest filename SHA256SUMS.txt")
    require(args.checksums.name not in all_names, "The manifest and archive filenames must be distinct")
    checksum_digest = sha256_file(args.checksums)
    for item in all_items:
        fname = item["name"]
        require(fname in manifest_map, f"Archive missing from SHA256SUMS.txt: {fname}")
        require(
            manifest_map[fname] == item["sha256"],
            f"SHA256 mismatch for {fname}: manifest={manifest_map[fname]}, actual={item['sha256']}",
        )

    # 5. Release notes sanitization, title line and bullet items
    require(args.notes.is_file(), f"Missing release notes file: {args.notes}")
    notes_text = args.notes.read_text(encoding="utf-8").strip()
    require(bool(notes_text), "Release notes cannot be empty")
    require(not scan("release-notes.md", notes_text.encode("utf-8"), "notes"), "Release notes failed sanitization scan")
    note_lines = notes_text.splitlines()
    # 只要求有首行标题与至少一条要点。
    require(len(note_lines) >= 2, "Release notes need a title line and at least one bullet")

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
        "desktopFiles": [
            {
                "name": item["name"],
                "target": item["target"],
                "version": item["version"],
                "sha256": item["sha256"],
            }
            for item in desktop_items
        ],
        "checksumsFile": args.checksums.name,
        "checksumsSha256": checksum_digest,
        "validated": True,
        "publishRequested": args.publish,
    }
    print(json.dumps(summary, indent=2, ensure_ascii=False))

    if not args.publish:
        return

    assets = [(item["path"], item["name"], item["sha256"]) for item in all_items]
    assets.append((args.checksums.resolve(), args.checksums.name, checksum_digest))
    expected = {name: digest for _, name, digest in assets}

    def read_release(*, draft: bool) -> dict:
        release = json.loads(run_cmd(
            repo_root, "gh", "release", "view", tag, "--repo", REPOSITORY,
            "--json", "tagName,targetCommitish,isDraft,isPrerelease,name,body,assets,url",
        ))
        require(
            release["tagName"] == tag and release["targetCommitish"] == head
            and release["isDraft"] == draft and not release["isPrerelease"]
            and release["name"] == title_line and release["body"].strip() == notes_text,
            f"Release metadata differs from the verified candidate: {tag}",
        )
        return release

    if not existing_draft:
        run_cmd(repo_root, "gh", "release", "create", tag, "--repo", REPOSITORY,
                "--draft", "--target", head, "--title", title_line, "--notes-file", str(args.notes.resolve()))
    have = inspect_release_assets(read_release(draft=True), expected, complete=False)
    for path, name, _ in assets:
        if name in have:
            continue
        for attempt in range(1, 4):
            upload = subprocess.run(
                ["gh", "release", "upload", tag, str(path), "--repo", REPOSITORY],
                cwd=repo_root, text=True, capture_output=True,
            )
            if upload.returncode == 0:
                print(f"[uploaded] {name}", flush=True)
                break
            have = inspect_release_assets(read_release(draft=True), expected, complete=False)
            if name in have:
                break
            error = (upload.stderr or upload.stdout).strip()
            require(attempt < 3, f"Asset upload failed: {name}. Draft retained. {error}")
            time.sleep(2 * attempt)

    inspect_release_assets(read_release(draft=True), expected, complete=True)
    require_remote_main(repo_root, head)
    require(remote_tag_commit(repo_root, tag) in (None, head), f"Conflicting remote version tag: {tag}")
    run_cmd(repo_root, "gh", "release", "edit", tag, "--repo", REPOSITORY, "--draft=false")
    published = read_release(draft=False)
    inspect_release_assets(published, expected, complete=True)
    require(remote_tag_commit(repo_root, tag) == head, f"Published tag does not point to {head}")
    print(f"[published] {published['url']}", flush=True)


if __name__ == "__main__":
    main()
