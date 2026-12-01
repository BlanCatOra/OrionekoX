"""Check the desktop automation helper against two task-owned windows."""

import argparse
import json
import queue
import secrets
import subprocess
import threading
import time
from pathlib import Path


def require(condition, message):
    if not condition:
        raise RuntimeError(message)


class Process:
    def __init__(self, program):
        self.process = subprocess.Popen(
            program, stdin=subprocess.PIPE, stdout=subprocess.PIPE
        )
        self.lines = queue.Queue()
        self.reader = threading.Thread(target=self._read, daemon=True)
        self.reader.start()

    def _read(self):
        for line in self.process.stdout:
            self.lines.put(line)
        self.lines.put(None)

    def read(self, description):
        try:
            line = self.lines.get(timeout=12)
        except queue.Empty as error:
            raise RuntimeError(f"Timed out waiting for {description}") from error
        require(line, f"Process exited waiting for {description}")
        return line

    def command(self, command, payload=None):
        data = command.encode("ascii") + b"\n"
        if payload is not None:
            data += payload + b"\n"
        self.process.stdin.write(data)
        self.process.stdin.flush()
        return json.loads(self.read(f"response to {command}"))

    def expect(self, event):
        require(self.read(f"fixture event {event}").strip() == event.encode("ascii"),
                f"Fixture did not report {event}")

    def __enter__(self):
        return self

    def __exit__(self, *_):
        self.process.stdin.close()
        try:
            self.process.wait(timeout=2)
        except subprocess.TimeoutExpired:
            self.process.kill()
            self.process.wait(timeout=5)
        self.reader.join(timeout=2)
        self.process.stdout.close()


def windows(helper, suffix):
    result = helper.command("windows")
    require(result["ok"], "Windows UI Automation is unavailable")
    titles = {f"OX UIA fixture {part} {suffix}": part for part in ("A", "B")}
    return {
        titles[entry["title"]]: entry["id"]
        for entry in result["windows"]
        if entry["title"] in titles
    }


def snapshot(helper, expected=()):
    stop = time.monotonic() + 5
    while True:
        result = helper.command("snapshot")
        require(result["ok"], "Could not snapshot the selected fixture window")
        elements = result["elements"]
        named = {item["name"]: item for item in elements if item["name"]}
        if all(name in named for name in expected):
            return elements, named
        require(time.monotonic() < stop, f"Missing fixture elements {set(expected) - named.keys()}")
        time.sleep(0.075)


def action(helper, verb, element, result=True):
    require(helper.command(f"{verb} {element['id']}")["ok"] == result,
            f"{verb} of {element['name'] or element['role']} did not return {result}")


def check(helper, fixture, suffix):
    fixture.expect("ready")
    require(not helper.command("snapshot")["ok"], "Snapshot succeeded without a selection")
    listed = windows(helper, suffix)
    require(set(listed) == {"A", "B"}, "Both fixture windows must be selectable")
    require(helper.command(f"select {listed['A']}")["ok"], "Could not select fixture A")

    elements, named = snapshot(helper, ["Fixture invoke", "Fixture toggle", "Fixture option two"])
    require("Fixture second window" not in named, "Fixture B leaked into fixture A")
    require(not any("fixture-private-" in item["name"] for item in elements),
            "An edit control exposed its contents")
    edits = [item for item in elements if item["role"] == "edit"]
    require(len(edits) == 2 and sum(item["edit"] for item in edits) == 1,
            "Expected one writable edit, one read-only edit, and an excluded password edit")
    editable = next(item for item in edits if item["edit"])
    require(not named["Fixture disabled target"]["click"], "Disabled control exposed an action")
    action(helper, "click", named["Fixture disabled target"], False)

    action(helper, "click", named["Fixture invoke"])
    action(helper, "click", named["Fixture toggle"])
    option = named["Fixture option two"]
    require(option["click"], f"The list option has no select action ({option['role']})")
    action(helper, "click", option)
    require(not helper.command(f"type {editable['id']} 1", b"\xff")["ok"],
            "Malformed UTF-8 reached the edit control")
    text = "Fixture text \u03a9".encode("utf-8")
    require(helper.command(f"type {editable['id']} {len(text)}", text)["ok"],
            "Setting UTF-8 text in the editable control failed")
    current_elements, current = snapshot(
        helper, ["Fixture invoked", "Fixture checked", "Fixture selected", "Fixture text set"]
    )
    action(helper, "click", named["Fixture invoke"], False)

    current_edit = next(item for item in current_elements if item["edit"] and item["role"] == "edit")
    action(helper, "click", current["Fixture protect editor"])
    fixture.expect("protected")
    require(not helper.command(f"type {current_edit['id']} {len(text)}", text)["ok"],
            "A control that became a password edit accepted a stale write")
    action(helper, "click", current["Fixture hide target"])
    fixture.expect("hidden")
    action(helper, "click", current["Fixture hidden target"], False)
    action(helper, "click", current["Fixture move target"])
    fixture.expect("moved")
    action(helper, "click", current["Fixture movable"], False)
    remaining_elements, remaining = snapshot(helper)
    require(not any(item["edit"] and item["role"] == "edit" for item in remaining_elements),
            "A control that became a password edit remained writable")
    require("Fixture hidden target" not in remaining and "Fixture movable" not in remaining,
            "A hidden or moved control remained in fixture A")

    relisted = windows(helper, suffix)
    require(helper.command(f"select {relisted['B']}")["ok"], "Could not switch to fixture B")
    action(helper, "click", remaining["Fixture invoke"], False)
    _, second = snapshot(helper, ["Fixture second window", "Fixture movable"])
    require("Fixture invoke" not in second, "Fixture A leaked into fixture B")
    relisted = windows(helper, suffix)
    require(helper.command(f"select {relisted['A']}")["ok"], "Could not switch back to fixture A")
    action(helper, "click", second["Fixture movable"], False)
    _, remaining = snapshot(helper, ["Fixture minimize", "Fixture invoke"])

    action(helper, "click", remaining["Fixture minimize"])
    fixture.expect("minimized")
    action(helper, "click", remaining["Fixture invoke"], False)
    require(not helper.command("snapshot")["ok"], "Minimized window remained authorized")
    relisted = windows(helper, suffix)
    require(set(relisted) == {"B"}, "Window enumeration included the minimized fixture")
    require(helper.command(f"select {relisted['B']}")["ok"], "Could not select fixture B")
    _, second = snapshot(helper, ["Fixture second window", "Fixture movable"])
    action(helper, "click", remaining["Fixture invoke"], False)
    require(helper.command("release")["ok"], "Could not release the selected fixture")
    action(helper, "click", second["Fixture movable"], False)
    require(not helper.command("snapshot")["ok"], "Snapshot succeeded after release")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("helper", type=Path)
    parser.add_argument("fixture", type=Path)
    parser.add_argument("--launcher", help="Executable to launch both Windows programs")
    args = parser.parse_args()
    suffix = str(secrets.randbits(96))
    launcher = [args.launcher] if args.launcher else []
    with Process([*launcher, str(args.fixture.resolve()), suffix]) as fixture:
        with Process([*launcher, str(args.helper.resolve())]) as helper:
            check(helper, fixture, suffix)
    print("Windows desktop control fixture passed")


if __name__ == "__main__":
    main()
