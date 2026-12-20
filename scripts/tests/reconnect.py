"""Exercise the actual macOS launch command on a controlling terminal."""
import os
import pty
import select
import signal
import subprocess
import sys
import time

command = subprocess.check_output([sys.argv[1], "--session-command"], text=True).strip()
assert command.endswith("""'/usr/bin/ssh' '-p' '1' '-i' '/tmp/a'\\''b' '--' '127.0.0.1'""")
pid, terminal = pty.fork()
if pid == 0:
    os.execl("/bin/bash", "bash", "--noprofile", "--norc", "-c", "exec -l " + command)


def wait_for_prompt():
    output = b""
    deadline = time.monotonic() + 5
    while b"Cmd+W" not in output and "⌘W".encode() not in output:
        if not select.select([terminal], [], [], max(0, deadline - time.monotonic()))[0]:
            raise TimeoutError(output)
        output += os.read(terminal, 8192)
    assert b"127.0.0.1" in output, output
    assert output.count(b"Cmd+W") + output.count("⌘W".encode()) == 1


try:
    wait_for_prompt()
    for key in (b"\r", b"x", b" ", b"\x1b[A", "中".encode()):
        time.sleep(0.1)
        os.write(terminal, key)
        wait_for_prompt()
    time.sleep(0.1)
    os.write(terminal, b"\x03")
    for _ in range(50):
        if os.waitpid(pid, os.WNOHANG)[0]:
            pid = None
            break
        time.sleep(0.05)
    assert pid is None, "Ctrl+C did not stop the wrapper"
    print("SSH reconnect PASS")
finally:
    os.close(terminal)
    if pid:
        os.kill(pid, signal.SIGHUP)
        os.waitpid(pid, 0)
