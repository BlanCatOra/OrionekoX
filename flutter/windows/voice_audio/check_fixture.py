"""Check Windows voice-worker arguments, PCM boundaries, and available devices."""

import os
import queue
import subprocess
import sys
from pathlib import Path
from threading import Thread


worker = str(Path(sys.argv[1]).resolve())
owner = str(os.getpid())


def run(*arguments, pcm=b""):
    return subprocess.run(
        [worker, *arguments], input=pcm, stdout=subprocess.PIPE,
        stderr=subprocess.PIPE, timeout=12, check=False,
    )


def require_exit(result, code):
    if result.returncode != code or result.stdout:
        raise RuntimeError(f"PCM worker expected {code}, got {result.returncode}")


require_exit(run("capture", "pid"), 2)
require_exit(run("play", owner, "15", "1"), 2)
require_exit(run("play", owner, "16000", "3"), 2)
require_exit(run("play", owner, "16000", "1"), 13)
require_exit(run("play", owner, "16000", "2", pcm=b"\x00" * 7), 13)
print("Windows voice worker arguments and PCM frame boundaries verified")

# Hosted runners may lack audio endpoints. When a device is present, exercise
# the same capture and playback pipes used by the application.
playback = run("play", owner, "16000", "1", pcm=b"\x00" * 5120)
if playback.returncode == 0:
    print("WASAPI playback and buffer drain verified")
elif playback.returncode in (10, 11, 12):
    print(f"WASAPI playback unavailable on this runner ({playback.returncode})")
else:
    raise RuntimeError(f"Unexpected playback exit: {playback.returncode}")

with subprocess.Popen(
    [worker, "capture", owner], stdin=subprocess.DEVNULL,
    stdout=subprocess.PIPE, stderr=subprocess.DEVNULL,
) as capture:
    result = queue.Queue()
    read = Thread(target=lambda: result.put(capture.stdout.read(3200)), daemon=True)
    read.start()
    try:
        data = result.get(timeout=8)
        if len(data) == 3200:
            print("WASAPI microphone PCM stream verified")
        else:
            code = capture.wait(timeout=2)
            if code not in (10, 11, 12):
                raise RuntimeError(f"Unexpected capture exit: {code}")
            print(f"WASAPI capture unavailable on this runner ({code})")
    finally:
        if capture.poll() is None:
            capture.terminate()
        capture.wait(timeout=3)
        read.join(timeout=1)
