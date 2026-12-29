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

Use a Windows 10 version 1703 or newer test environment with an existing recent Windows SDK and MSVC developer shell. From the repository root in cmd.exe run the following commands individually, stopping on failure.

```bat
if not exist build\direct\windows mkdir build\direct\windows
cd build\direct\windows
cl /std:c++17 /EHsc /W4 /D_WIN32_WINNT=0x0A00 ..\..\..\Tests\Windows\Fixture.cpp user32.lib gdi32.lib
Fixture.exe
```

For each display run generate a fresh public run ID on the Mac with `python3 Tests/Windows/verify.py --challenge`. In the isolated Windows build directory use `Fixture.exe --show RUN_ID` with that exact ID. Transfer only its 30 stdout lines via an approved project channel. On the Mac feed these lines to `python3 Tests/Windows/verify.py --win32 RUN_ID` on stdin and close stdin. Discard the ID after one attempt. Never stream a desktop, VM window or arbitrary file into the verifier.

The explicit display option creates one synthetic window for 30 draws, reads only its own backing buffer, checks marker positions, then exits. Minimize, close or change DPI during a separate run to check early exit on invalidation. The display path has not been compiled or executed on Windows. This cannot establish compositor visibility, occlusion or Windows Graphics Capture behavior. A future capture test must independently bind the exact fixture window and reject fallback to a monitor or VM desktop.

## Mac-side trace checks

The independent Python verifier limits input to 4096 bytes and checks 30 ordered records, a fresh caller-supplied run ID, stable geometry, monotonic relative milliseconds, the full marker trajectory and logical coordinates. The trace contains no pixels, process identifiers, window handles or absolute timestamps. Reusing an ID across invocations defeats cross-run replay detection. IDs correlate runs and cannot authenticate the sender. A valid trace cannot prove which executable produced it.

The portable generator passed the Mac verifier. Thirteen corruptions were rejected including duplicates, truncation, wrong run and source, timing, geometry and coordinates. Windows execution remains pending because the available VM management command could not establish guest status and no separately attached Windows environment was available. No guest desktop was inspected. No network setup is required.
