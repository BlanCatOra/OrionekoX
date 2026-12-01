#!/usr/bin/env python3
"""Scan Git content without printing credential values; fail closed on Git errors."""
import argparse
import os
import re
import subprocess
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
RULES = {
    "home-path": re.compile(r"/(?:home|Users)/(?!<|user(?:/|\b)|example(?:/|\b)|gradle(?:/|\b)|source(?:/|\b)|fred(?:/|\b))[A-Za-z0-9._-]+/"),
    "private-mail": re.compile(r"\b[A-Za-z0-9._%+-]+@(?:qq\.com|163\.com|126\.com)\b"),
    "lan-address": re.compile(r"\b(?:192\.168\.\d{1,3}\.\d{1,3}|10\.(?:\d{1,3}\.){2}\d{1,3}|172\.(?:1[6-9]|2\d|3[01])\.\d{1,3}\.\d{1,3})\b"),
    "provider-key": re.compile(r"\b(?:gh[pousr]_[A-Za-z0-9]{20,}|github_pat_[A-Za-z0-9_]{20,}|sk-(?:proj-|ant-)?[A-Za-z0-9_-]{20,}|AIza[0-9A-Za-z_-]{30,}|AKIA[0-9A-Z]{16})\b"),
    "private-key": re.compile(r"-----BEGIN (?:RSA |EC |OPENSSH )?PRIVATE KEY-----"),
    "personal-id": re.compile(r"\b(?:wxid_[A-Za-z0-9_]+|(?:oc|om)_[a-f0-9]{16,}|adb-[A-Za-z0-9_-]{6,})\b"),
    "signing-password": re.compile(r"^[ \t]*RELEASE_(?:STORE|KEY)_PASSWORD[ \t]*=[ \t]*(?!$|<|\$\{)\S+", re.M),
}
# Exact, documented fixtures; no directory-wide exclusions.
FIXTURES = {
    "10.0.2.2": "Android emulator host-loopback alias, used by controlled QA backends",
    "192.168.1.10": "Onboarding example address, not a configured device",
}
EXAMPLE_ADDRESS_PATH = "TMessagesProj/src/main/java/org/telegram/ox/ui/onboarding/OxOnboardingOxView.java"
DENIED_SUFFIXES = {".keystore", ".jks", ".p12", ".pfx"}
DENIED_NAMES = {".env", "local.properties", "signing.local.properties", "google-services.json"}
ARTIFACT_RULES = {
    kind: re.compile(RULES[kind].pattern.encode())
    for kind in ("private-mail", "provider-key", "private-key")
}
ARTIFACT_RULES["personal-id"] = re.compile(
    rb"\b(?:wxid_[A-Za-z0-9_]+|(?:oc|om)_[a-f0-9]{16,})\b",
)


def build_home_markers():
    home = Path.home().resolve()
    if home == home.parent or home.name.lower() in {"runner", "runneradmin"}:
        return ()
    paths = {str(home) + os.sep, home.as_posix() + "/"}
    return tuple(
        path.encode(encoding)
        for path in paths
        for encoding in ("utf-8", "utf-16le")
    )


BUILD_HOME_MARKERS = build_home_markers()


def git(*args):
    return subprocess.check_output(["git", *args], cwd=ROOT)


def scan(path, data, label):
    bad = []
    file = Path(path)
    if file.suffix.lower() in DENIED_SUFFIXES or file.name in DENIED_NAMES or (
            file.name.startswith(".env.") and file.name != ".env.example"):
        bad.append((label, path, 0, "private-file"))
    try:
        text = data.decode("utf-8")
    except UnicodeDecodeError:
        return bad
    for kind, pattern in RULES.items():
        for match in pattern.finditer(text):
            value = match.group()
            if kind == "lan-address" and value in FIXTURES:
                if value == "10.0.2.2" or path in {EXAMPLE_ADDRESS_PATH, "tools/sanitize_scan.py"}:
                    continue
            bad.append((label, path, text.count("\n", 0, match.start()) + 1, kind))
    return bad


def scan_artifact(path, data):
    """Read private markers in release files, including compiled binaries."""
    kinds = {finding[3] for finding in scan(path, data, "artifact")}
    kinds.update(kind for kind, pattern in ARTIFACT_RULES.items() if pattern.search(data))
    # SDK binaries can contain the upstream compiler's paths and API examples.
    if any(marker in data for marker in BUILD_HOME_MARKERS):
        kinds.add("home-path")
    return sorted(kinds)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    mode = parser.add_mutually_exclusive_group()
    mode.add_argument("--staged", action="store_true")
    mode.add_argument("--all", action="store_true", help="Every reachable commit tree, including deleted files")
    args = parser.parse_args()
    bad, count = [], 0
    if args.staged:
        paths = git("diff", "--cached", "--name-only", "--diff-filter=ACMR", "-z").split(b"\0")
        for raw in filter(None, paths):
            path = raw.decode()
            bad += scan(path, git("show", ":" + path), "index")
            count += 1
    elif args.all:
        # The same path/blob pair is scanned once, even when present in many commits.
        seen = set()
        for commit in git("rev-list", "--all").decode().splitlines():
            for entry in filter(None, git("ls-tree", "-r", "-z", commit).split(b"\0")):
                metadata, rawpath = entry.split(b"\t", 1)
                mode, kind, oid = metadata.split()
                if kind != b"blob":
                    raise RuntimeError("Unexpected non-blob entry: " + rawpath.decode())
                key = (rawpath, oid)
                if key in seen:
                    continue
                seen.add(key)
                bad += scan(rawpath.decode(), git("cat-file", "blob", oid.decode()), commit[:12])
                count += 1
    else:
        paths = set(git("ls-files", "--cached", "--others", "--exclude-standard", "-z").split(b"\0"))
        for raw in sorted(filter(None, paths)):
            path = raw.decode()
            file = ROOT / path
            if file.is_file():
                bad += scan(path, file.read_bytes(), "worktree")
                count += 1
    for label, path, line, kind in sorted(set(bad)):
        print(f"{label} {path}:{line}: {kind}")
    print(f"Scanned {count} file versions; findings: {len(set(bad))}")
    return bool(bad)


if __name__ == "__main__":
    try:
        sys.exit(main())
    except (OSError, subprocess.CalledProcessError, RuntimeError) as error:
        print(f"Scan failed: {type(error).__name__}", file=sys.stderr)
        sys.exit(2)
