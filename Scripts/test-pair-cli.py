"""PairCLI subprocess checks. Cloud-shaped invocations have no TTY or input."""
import signal
import subprocess
from pathlib import Path

binary = Path(__file__).resolve().parents[1] / "build/direct/flash/PairCLI"
flags = ["--cloud", "--synthetic-pair", "--approve-red-blue", "--approve-blue-red"]
for args, code in [([], 64), (flags[:-1], 64), (flags + ["--extra"], 64), (flags, 1)]:
    result = subprocess.run([binary, *args], stdin=subprocess.DEVNULL, capture_output=True,
                            start_new_session=True, timeout=5)
    assert result.returncode == code and b"verified=" not in result.stdout
print("PASS disabled, partial consent, extra argument and non-TTY refusal")

with subprocess.Popen([binary, "--offline"], stdin=subprocess.DEVNULL, stdout=subprocess.PIPE,
                      start_new_session=True) as process:
    assert b"OFFLINE" in process.stdout.readline()
    assert b"verified=1" in process.stdout.readline()
    process.send_signal(signal.SIGINT)
    tail, _ = process.communicate(timeout=5)
    assert process.returncode == -signal.SIGINT and b"verified=2" not in tail and b"PASS" not in tail
print("PASS offline Ctrl-C between frames, no second receipt")
