"""Exercise the actual executable without a terminal, credentials or network."""
from pathlib import Path
import subprocess

binary = Path(__file__).resolve().parents[1] / "build/direct/flash/VisualCLI"

def invoke(args, expected, commands=b""):
    result = subprocess.run([binary, *args], input=commands, capture_output=True,
                            start_new_session=True, timeout=8)
    assert result.returncode == expected
    return result.stdout

for args in [[], ["--cloud"], ["--cloud", "--synthetic-plan", "--extra"]]:
    assert b"Disabled" in invoke(args, 64)
assert b"Stopped before dispatch" in invoke(["--cloud", "--synthetic-plan"], 1)
assert b"Executed=0" in invoke(["--offline"], 0)
review = ["--offline", "--review"]
assert b"Stopped" in invoke(review, 1, b"stop\n")
assert b"PASS reviewed memory receipts 4/4" in invoke(review, 0, b"1\n2\n3\n4\n")
print("PASS disabled, no TTY, suggestion only, stop and 4/4 simulated confirmations")
