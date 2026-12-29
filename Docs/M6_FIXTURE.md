# M6 synthetic client surface

This standalone experiment has no link to the release app. It accepts no target identifier or file. The portable C++17 reader consumes only a generated top-down BGRX buffer. Coordinates use client pixels and 96-DPI logical units. Each binding pins window, process, epoch, client size and DPI. Invalid geometry, identity, timing or content invalidates the binding. A new epoch is required to continue.

The portable check passed on macOS with Apple Clang, address and undefined behavior sanitizers. It covered padded rows, a 144-DPI sample, motion to the last pixel, duplicate timestamps, reuse of a revoked epoch and ten rejection cases including missing and duplicate markers. Reproduce from the repository root.

```sh
mkdir -p build/direct/windows
xcrun clang++ -std=c++17 -Wall -Wextra -Werror -fsanitize=address,undefined Tests/Windows/Fixture.cpp -o build/direct/windows/fixture
build/direct/windows/fixture
python3 Tests/Windows/verify.py --test
```

## Pending Windows validation

Use a dedicated Windows 10 version 1703 or newer environment with an existing recent Windows SDK and MSVC Developer Command Prompt. No downloads, PowerShell, Python on Windows, administrator rights, or network listener are needed. The launcher requires the installed compiler. It does not provision a toolchain.

1. On the Mac run `python3 Tests/Windows/verify.py --receive` from the project root. Leave the verifier waiting with its fresh public 32-character ID.
2. In the dedicated Windows developer shell run `Tests\Windows\RunFixture.cmd` from the project root. The launcher compiles the adjacent source in a newly created temporary directory and runs the portable checks first.
3. At the fixture prompt enter only the ID. It is read as data directly by the executable. Wait for the window to close. Check `echo %ERRORLEVEL%` immediately after the launcher returns. Zero means the fixture finished. One indicates failure and two indicates unavailable setup. Discard partial output on any error.
4. Transfer only the 30 lines beginning with `M6 win32 ` to the waiting Mac verifier using an approved project channel. End the input with EOF (Control-D on an empty line). Require exit zero and the 30-record success message. Start over with a fresh verifier on any error. Never transfer a desktop, VM window, file contents or terminal history.

The launcher attempts to delete only its two build outputs and remove its empty scratch directory. A cleanup warning requires inspection of this run's temporary directory. Interrupted runs may leave build outputs. An operator can alternatively use `--challenge` and `--win32 RUN_ID` on the Mac with a prebuilt `Fixture.exe --show RUN_ID` on Windows.

The explicit display option creates one synthetic window for 30 draws, reads only its own backing buffer, checks marker positions, then exits. Minimize, close or change DPI during a separate run to check early exit on invalidation. The display path has not been compiled or executed on Windows. This cannot establish compositor visibility, occlusion or Windows Graphics Capture behavior. A future capture test must independently bind the exact fixture window and reject fallback to a monitor or VM desktop.

## Mac-side trace checks

The independent Python verifier limits input to 4096 bytes and checks 30 ordered records, a fresh caller-supplied run ID, stable geometry, monotonic relative milliseconds, the full marker trajectory and logical coordinates. The trace contains no pixels, process identifiers, window handles or absolute timestamps. Reusing an ID across invocations defeats cross-run replay detection. IDs correlate runs and cannot authenticate the sender. A valid trace cannot prove which executable produced it.

The portable generator passed the Mac verifier. Thirteen corruptions were rejected including duplicates, truncation, wrong run and source, timing, geometry and coordinates. Windows execution remains pending because the available VM management command could not establish guest status and no separately attached Windows environment was available. No guest desktop was inspected. No network setup is required.

The Mac recipient also passed a mock CRLF trace and five rejection cases, including wrong challenge and oversize input. A separate subprocess check exercised the interactive challenge with matching and stale synthetic data. Five malformed prompt inputs returned exit 2 on the portable build. The command script and Win32 rendering remain unexecuted. Interactive guest access was unavailable.
