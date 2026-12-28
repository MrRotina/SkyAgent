"""Exercise hidden input using a random marker and a non-sending test executable."""
import os
import pty
import select
import tempfile
import uuid
from pathlib import Path

binary = Path(__file__).resolve().parents[1] / "build/direct/flash/FlashChecks"
marker = uuid.uuid4().hex.encode()
with tempfile.TemporaryDirectory() as directory:
    pid, fd = pty.fork()
    if pid == 0:
        os.chdir(directory)
        os.execv(binary, [str(binary), "--terminal-probe"])
    output = b""
    sent = False
    try:
        while select.select([fd], [], [], 4)[0]:
            try:
                chunk = os.read(fd, 4096)
            except OSError:
                break
            if not chunk:
                break
            output += chunk
            if not sent and b"(hidden): " in output:
                os.write(fd, marker + b"\n")
                sent = True
    finally:
        os.close(fd)
        _, status = os.waitpid(pid, 0)
    if status or not sent or marker in output or b"PASS input only" not in output or os.listdir(directory):
        raise SystemExit("FAIL terminal probe")
    print("PASS hidden random input, no echo or working-directory files")
