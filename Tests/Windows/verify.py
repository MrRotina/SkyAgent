"""Validate one bounded synthetic geometry trace. Never open a file or a network socket."""
import re
import secrets
import subprocess
import sys


def require(ok):
    if not ok:
        raise ValueError("invalid trace")


def verify(data, kind, run):
    require(len(data) <= 4096 and len(data.splitlines()) == 30)
    previous = -1
    geometry = None
    for index, line in enumerate(data.decode("ascii").splitlines()):
        fields = line.split(" ")
        require(len(fields) == 12 and fields[:3] == ["M6", kind, run])
        require(all(re.fullmatch(r"[0-9]{1,8}", f) for f in fields[3:10]))
        require(all(re.fullmatch(r"[0-9]{1,5}\.[0-9]{6}", f) for f in fields[10:]))
        seq, tick, w, h, dpi, x, y = map(int, fields[3:10])
        require(seq == index and previous < tick <= 10000 and (index != 0 or tick == 0))
        require(2 <= w <= 4096 and 2 <= h <= 4096 and 48 <= dpi <= 768)
        if geometry is None:
            geometry = (w, h, dpi)
        require(geometry == (w, h, dpi))
        require(x == index * (w - 1) // 29 and y == h // 2)
        require(abs(float(fields[10]) - x * 96 / dpi) < 0.000001)
        require(abs(float(fields[11]) - y * 96 / dpi) < 0.000001)
        previous = tick


def self_test():
    run = secrets.token_hex(16)
    data = subprocess.check_output(["build/direct/windows/fixture", "--trace", run], timeout=5)
    verify(data, "portable", run)
    rows = data.splitlines(keepends=True)
    faults = [data + data, b"".join(rows[:-1]), data.replace(rows[1], rows[0]),
              data.replace(run.encode(), b"old"), data.replace(b"portable", b"win32")]
    for column in (4, 5, 6, 7, 8, 9, 10, 11):
        fields = rows[1].split()
        fields[column] = b"0.000000" if column >= 10 else b"0"
        faults.append(data.replace(rows[1], b" ".join(fields) + b"\n"))
    for bad in faults:
        try:
            verify(bad, "portable", run)
        except ValueError:
            continue
        raise ValueError("fault accepted")
    print("PASS 30 portable frames and", len(faults), "rejections")


if __name__ == "__main__":
    args = sys.argv[1:]
    if args == ["--test"]:
        self_test()
    elif args == ["--challenge"]:
        print(secrets.token_hex(16))
    elif len(args) == 2 and args[0] == "--win32" and re.fullmatch("[0-9a-f]{32}", args[1]):
        try:
            verify(sys.stdin.buffer.read(4097), "win32", args[1])
        except ValueError:
            sys.exit("Rejected synthetic trace")
        print("PASS 30 Win32-format geometry records")
    else:
        sys.exit(2)
