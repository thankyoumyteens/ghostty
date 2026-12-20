#!/usr/bin/python3
"""Run with /usr/bin/python3 scripts/benchmark-local.py Base.app 'Ghostty Plus.app'."""
import os
import select
import statistics
import subprocess
import sys
import tempfile
import termios
import time
import tty
from pathlib import Path


def sample(pid):
    line = subprocess.check_output(
        ["/bin/ps", "-p", pid, "-o", "time=,rss="], text=True
    ).split()
    minutes, seconds = line[0].split(":")
    return 60 * int(minutes) + float(seconds), int(line[1]) / 1024


def probe(directory, started):
    startup = (time.time() - float(started)) * 1000
    time.sleep(4)
    pid = (directory / "pid").read_text()
    before, _ = sample(pid)
    time.sleep(10)
    after, rss = sample(pid)
    old = termios.tcgetattr(0)
    latency = []
    try:
        tty.setraw(0)
        for _ in range(100):
            start = time.monotonic()
            os.write(1, b"\x1b[6n")
            while select.select([0], [], [], 1)[0]:
                if os.read(0, 1) == b"R":
                    break
            else:
                raise TimeoutError("No cursor position reply")
            latency.append((time.monotonic() - start) * 1000)
    finally:
        termios.tcsetattr(0, termios.TCSANOW, old)
    values = [startup, (after - before) * 10, rss, statistics.median(latency), sorted(latency)[94]]
    (directory / "result").write_text(",".join(f"{v:.4f}" for v in values))


def measure(bundle):
    with tempfile.TemporaryDirectory() as tmp:
        directory = Path(tmp)
        command = [
            str(Path(bundle).resolve() / "Contents/MacOS/ghostty"),
            "--config-default-files=false", "--auto-update=off",
            "--window-save-state=never", "--quit-after-last-window-closed=true",
            "--wait-after-command=false", "-e", "/usr/bin/python3",
            str(Path(__file__).resolve()), "--probe", tmp, str(time.time()),
        ]
        process = subprocess.Popen(
            command, env=dict(os.environ, LLVM_PROFILE_FILE=tmp + "/local.profraw"),
            stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL,
        )
        (directory / "pid").write_text(str(process.pid))
        process.wait(timeout=40)
        print(f"{Path(bundle).name},{(directory / 'result').read_text()}", flush=True)


if __name__ == "__main__":
    if sys.argv[1:2] == ["--probe"]:
        probe(Path(sys.argv[2]), sys.argv[3])
    elif len(sys.argv) == 3:
        print("bundle,startup_ms,idle_cpu_percent,rss_mib,dsr_median_ms,dsr_p95_ms")
        for _ in range(3):
            for app in sys.argv[1:]:
                measure(app)
    else:
        sys.exit(__doc__)
