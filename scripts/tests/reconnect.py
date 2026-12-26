"""Exercise the actual macOS launch command on a controlling terminal."""
import os
import pty
import select
import shlex
import signal
import subprocess
import sys
import tempfile
import time
from pathlib import Path

command = subprocess.check_output([sys.argv[1], "--session-command"], text=True).strip()
assert command.endswith("""'/usr/bin/ssh' '-p' '1' '-i' '/tmp/a'\\''b' '--' '127.0.0.1'""")
# Run the real launcher against a stand-in SSH client. The remote shell
# reports TERM instead of starting an interactive login session.
with tempfile.TemporaryDirectory() as tmp:
    root = Path(tmp)
    client = root / "ssh"
    client.write_text("""#!/bin/sh
if [ "$1" = -G ]; then
    echo "$SETTINGS"
    exit 0
fi
if [ "$1" = -t ]; then
    shift
    [ "$2" = 1 ] && [ "$6" = 127.0.0.1 ] || exit 1
    exec /bin/sh -c "$7"
fi
echo "unchanged $TERM"
""")
    shell = root / "shell"
    shell.write_text('#!/bin/sh\n[ "$1" = -l ] && echo "login $TERM"\n')
    probe = root / "infocmp"
    probe.write_text('#!/bin/sh\n[ "$1" = xterm-ghostty ] && [ "$AVAILABLE" = yes ]\n')
    for file in (client, shell, probe):
        file.chmod(0o700)
    argv = shlex.split(command)
    argv[argv.index("/usr/bin/ssh")] = str(client)
    for available, settings, term, expected in [
        ("yes", "", "xterm-ghostty", "login xterm-ghostty"),
        ("no", "", "xterm-ghostty", "login xterm-256color"),
        ("yes", "remotecommand custom", "xterm-ghostty", "unchanged xterm-ghostty"),
        ("yes", "requesttty false", "xterm-ghostty", "unchanged xterm-ghostty"),
        ("yes", "", "vt100", "unchanged vt100"),
        ("missing", "", "xterm-ghostty", "login xterm-256color"),
    ]:
        if available == "missing":
            probe.unlink()
        env = dict(os.environ, PATH=tmp + ":/bin", TERM=term, AVAILABLE=available,
                   SETTINGS=settings, SHELL=str(shell))
        result = subprocess.run(argv, env=env, stdout=subprocess.PIPE, stderr=subprocess.PIPE,
                                stdin=subprocess.DEVNULL, text=True, timeout=5, start_new_session=True)
        assert result.stdout.splitlines()[0] == expected, result
    print("SSH TERM selection PASS")

os.environ["TERM"] = "xterm-ghostty"
pid, terminal = pty.fork()
if pid == 0:
    os.execl("/bin/bash", "bash", "--noprofile", "--norc", "-c", "exec -l " + command)


def wait_for_prompt(retry=False):
    output = b""
    deadline = time.monotonic() + 5
    while b"Cmd+W" not in output and "⌘W".encode() not in output:
        if not select.select([terminal], [], [], max(0, deadline - time.monotonic()))[0]:
            raise TimeoutError(output)
        output += os.read(terminal, 8192)
    lines = output.strip().splitlines()
    progress = ("Reconnecting to 127.0.0.1…".encode(), "正在重新连接 127.0.0.1…".encode())
    assert sum(line in progress for line in lines) == int(retry), output
    if retry:
        assert lines.pop(0) in progress, output
    assert any(b"127.0.0.1" in line for line in lines), output
    assert output.count(b"Cmd+W") + output.count("⌘W".encode()) == 1


try:
    wait_for_prompt()
    for key in (b"\r", b"x", b" ", b"\x1b[A", "中".encode()):
        time.sleep(0.1)
        os.write(terminal, key)
        wait_for_prompt(retry=True)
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
