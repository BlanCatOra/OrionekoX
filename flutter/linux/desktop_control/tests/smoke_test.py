#!/usr/bin/env python3
"""Exercise the Linux helper with the task's two-window GTK fixture."""

import json
import os
import select
import subprocess
import sys
import time


def receive(process):
    assert select.select([process.stdout], [], [], 5)[0], "Timed out awaiting reply"
    line = process.stdout.readline()
    assert line, f"{process.args} closed its output"
    return line.rstrip(b"\n")


def send(process, command):
    process.stdin.write(command + b"\n")
    process.stdin.flush()
    return receive(process)


def request(process, command):
    return json.loads(send(process, command.encode()))


def type_text(process, element, text):
    payload = text.encode()
    return json.loads(send(process, f"type {element} {len(payload)}\n".encode() + payload))


def fixture_command(process, command):
    assert send(process, command.encode()) == b"ok"


def find_windows(process):
    expected = {"Ox AT-SPI Fixture A", "Ox AT-SPI Fixture B"}
    deadline = time.monotonic() + 8
    while time.monotonic() < deadline:
        reply = request(process, "windows")
        windows = {window["title"]: window["id"] for window in reply["windows"]}
        if reply["ok"] and expected <= windows.keys():
            assert windows.keys() == expected, windows
            return windows
        time.sleep(0.15)
    raise AssertionError("The isolated session has no GTK fixture windows")


def snapshot(process):
    reply = request(process, "snapshot")
    assert reply["ok"], reply
    return {element["name"]: element for element in reply["elements"]}


def run(helper, fixture):
    unavailable = dict(
        os.environ,
        AT_SPI_BUS_ADDRESS="unix:path=/dev/null/ox-no-accessibility-bus",
    )
    missing_bus = subprocess.run(
        [helper],
        input=b"windows\nsnapshot\n",
        capture_output=True,
        check=True,
        env=unavailable,
        timeout=5,
    )
    assert [json.loads(line) for line in missing_bus.stdout.splitlines()] == [
        {"ok": False, "windows": []},
        {"ok": False},
    ]

    with subprocess.Popen([fixture], stdin=subprocess.PIPE, stdout=subprocess.PIPE,
                          bufsize=0) as app, subprocess.Popen(
        [helper], stdin=subprocess.PIPE, stdout=subprocess.PIPE, bufsize=0
    ) as worker:
        try:
            assert receive(app) == b"ready"
            assert request(worker, "snapshot") == {"ok": False}
            windows = find_windows(worker)
            assert request(worker, f"select {windows['Ox AT-SPI Fixture A']}")["ok"]
            elements = snapshot(worker)
            assert set(elements).isdisjoint({"Action B", "Input B", "Fixture secret name"})
            assert "Fixture secret value" not in str(elements)
            click_id = elements["Action A"]["id"]
            edit_id = elements["Input A"]["id"]
            assert elements["Action A"]["click"]
            assert elements["Input A"]["edit"]
            assert request(worker, f"click {click_id}")["ok"]
            assert receive(app) == b"clicked A"
            assert type_text(worker, edit_id, "质检 ✓")["ok"]
            assert receive(app) == "changed A 质检 ✓".encode()

            fixture_command(app, "hide action")
            assert not request(worker, f"click {click_id}")["ok"]
            fixture_command(app, "show action")
            fixture_command(app, "disable action")
            assert not request(worker, f"click {click_id}")["ok"]
            fixture_command(app, "show action")
            fixture_command(app, "mask input")
            assert not type_text(worker, edit_id, "must not arrive")["ok"]
            refreshed = snapshot(worker)
            assert "Input A" not in refreshed
            assert not request(worker, f"click {click_id}")["ok"]

            moved_id = refreshed["Action A"]["id"]
            fixture_command(app, "move action")
            assert not request(worker, f"click {moved_id}")["ok"]
            assert "Action A" not in snapshot(worker)
            fixture_command(app, "hide window")
            assert not request(worker, "snapshot")["ok"]
            fixture_command(app, "show window")
            assert not request(worker, "snapshot")["ok"]

            windows = find_windows(worker)
            assert request(worker, f"select {windows['Ox AT-SPI Fixture B']}")["ok"]
            elements = snapshot(worker)
            assert "Input A" not in elements
            assert "Action A" in elements
            second_id = elements["Action B"]["id"]
            assert request(worker, f"click {second_id}")["ok"]
            assert receive(app) == b"clicked B"
            assert not request(worker, f"click {moved_id}")["ok"]
            assert request(worker, "release")["ok"]
            assert not request(worker, "snapshot")["ok"]
            assert not request(worker, f"click {second_id}")["ok"]
            assert not request(worker, f"select {windows['Ox AT-SPI Fixture A']}")["ok"]
            app.terminate()
            app.wait(timeout=5)
            assert request(worker, "windows") == {"ok": True, "windows": []}
        finally:
            worker.stdin.close()
            app.stdin.close()


if __name__ == "__main__":
    run(*sys.argv[1:])
    print("AT-SPI desktop control smoke test passed")
