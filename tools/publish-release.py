#!/usr/bin/env python3
"""Validate an existing release; only --publish creates the version tag and Release."""
import argparse
import hashlib
import json
import os
import re
import subprocess
import tempfile
from pathlib import Path

from sanitize_scan import scan

ROOT = Path(__file__).resolve().parents[1]
REPOSITORY = "BlanCatOra/OrionekoX"


def run(*args):
    return subprocess.check_output(args, cwd=ROOT, text=True).strip()


def require(condition, message):
    if not condition:
        raise SystemExit(message)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("version")
    parser.add_argument("dual_apk", type=Path)
    parser.add_argument("arm64_apk", type=Path)
    parser.add_argument("notes", type=Path)
    parser.add_argument("--publish", action="store_true")
    args = parser.parse_args()
    require(re.fullmatch(r"\d+\.\d+\.\d+", args.version), "Expected major.minor.patch")
    require(run("git", "branch", "--show-current") == "main", "Expected main")
    require(not run("git", "status", "--porcelain"), "Commit or resolve local changes first")
    remote = run("git", "remote", "get-url", "origin")
    require(remote in {f"https://github.com/{REPOSITORY}.git", f"git@github.com:{REPOSITORY}.git"}, "Unexpected origin")
    head = run("git", "rev-parse", "HEAD")
    require(run("git", "ls-remote", "origin", "refs/heads/main").split()[0] == head,
            "Local HEAD must equal the pushed main commit")
    tag = "v" + args.version
    require(not run("git", "ls-remote", "origin", "refs/tags/" + tag), "Version tag already exists")
    repo = json.loads(run("gh", "api", "repos/" + REPOSITORY))
    require(repo["private"] and not repo["fork"], "Expected a private standalone repository")
    releases = json.loads(run("gh", "api", "--paginate", "--slurp", "repos/" + REPOSITORY + "/releases"))
    require(not any(r["tag_name"] == tag for page in releases for r in page), "Release already exists")
    run("python3", "tools/sanitize_scan.py", "--all")
    sdk = os.environ.get("ANDROID_HOME") or os.environ.get("ANDROID_SDK_ROOT")
    if not sdk:
        properties = ROOT / "local.properties"
        if properties.exists():
            sdk = next((line.split("=", 1)[1] for line in properties.read_text().splitlines()
                        if line.startswith("sdk.dir=")), None)
    require(sdk, "Set ANDROID_HOME or local.properties sdk.dir")
    build_tools = Path(sdk) / "build-tools" / "36.0.0"
    expected_cert = os.environ.get("OX_RELEASE_CERT_SHA256", "").lower().replace(":", "")
    require(re.fullmatch(r"[a-f0-9]{64}", expected_cert), "Set OX_RELEASE_CERT_SHA256 to the approved update certificate")
    metadata = []
    for apk, expected_abis, suffix in [(args.dual_apk, {"arm64-v8a", "x86_64"}, "9"),
                                      (args.arm64_apk, {"arm64-v8a"}, "8")]:
        apk = apk.resolve()
        require(apk.is_file(), "Missing APK: " + apk.name)
        badging = run(str(build_tools / "aapt2"), "dump", "badging", str(apk))
        package = re.search(r"package: name='([^']+)' versionCode='(\d+)' versionName='([^']+)'", badging)
        require(package and package[1] == "io.github.blancatora.orionekox" and package[3] == args.version,
                "APK package/version mismatch: " + apk.name)
        require(package[2].endswith(suffix), "APK ABI versionCode mismatch")
        abis = re.search(r"^native-code:(.*)$", badging, re.M)
        require(abis and set(re.findall(r"'([^']+)'", abis[1])) == expected_abis, "Unexpected native ABIs")
        require("application-debuggable" not in badging, "Debuggable APK cannot be a formal release")
        certs = run(str(build_tools / "apksigner"), "verify", "--print-certs", str(apk))
        cert = re.search(r"Signer #1 certificate SHA-256 digest: ([a-fA-F0-9]+)", certs)
        require(cert and cert[1].lower() == expected_cert, "Update certificate mismatch")
        metadata.append((apk, package[2], hashlib.sha256(apk.read_bytes()).hexdigest()))
    require(metadata[0][1][:-1] == metadata[1][1][:-1], "APK versionCodes have different bases")
    require(metadata[0][0].name != metadata[1][0].name, "Use distinct attachment names for dual and arm64 APKs")
    notes = args.notes.read_text().strip()
    require(not scan("release-notes.md", notes.encode(), "notes"), "Release notes need sanitization")
    require(notes.splitlines()[-1] == "aicoding" and notes.splitlines().count("aicoding") == 1,
            "Notes must end with exactly one aicoding line")
    print(json.dumps({"repository": REPOSITORY, "commit": head, "tag": tag,
                      "files": [{"name": p.name, "sha256": digest} for p, _, digest in metadata],
                      "validated": True, "publish_requested": args.publish}, indent=2))
    if not args.publish:
        return
    # All validation completes before the one external publication step.
    with tempfile.TemporaryDirectory(prefix="ox-release-") as temp:
        checksums = Path(temp) / "SHA256SUMS.txt"
        checksums.write_text("".join(f"{digest}  {p.name}\n" for p, _, digest in metadata))
        subprocess.run(["gh", "release", "create", tag, *[str(p) for p, _, _ in metadata], str(checksums),
                        "--repo", REPOSITORY, "--target", head, "--title", args.version,
                        "--notes-file", str(args.notes.resolve())], cwd=ROOT, check=True)


if __name__ == "__main__":
    main()
