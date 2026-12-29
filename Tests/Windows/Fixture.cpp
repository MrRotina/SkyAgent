// Standalone synthetic fixture. No desktop DC, window enumeration or input injection.
#include <algorithm>
#include <cstdint>
#include <cstdio>
#include <optional>
#include <stdexcept>
#include <string_view>
#include <string>
#include <vector>

namespace {
struct Source {
    std::uintptr_t window;
    unsigned long process;
    std::uint64_t epoch;
    int width, height, dpi;
    bool operator==(const Source& b) const {
        return window == b.window && process == b.process && epoch == b.epoch &&
            width == b.width && height == b.height && dpi == b.dpi;
    }
};
struct Sample {
    int x, y;
    double xDip, yDip;
    std::uint64_t tick;
};

class Reader {
    std::optional<Source> bound;
    std::uint64_t epoch = 0, last = 0;
public:
    void revoke() { bound.reset(); }
    bool bind(Source s) {
        revoke();
        if (!s.window || !s.process || s.epoch <= epoch || s.width < 2 || s.height < 2 ||
            s.width > 4096 || s.height > 4096 || s.dpi < 48 || s.dpi > 768) return false;
        bound = s;
        epoch = s.epoch;
        last = 0;
        return true;
    }

    // Top-down 32-bit BGRX surface owned only by the fixture.
    std::optional<Sample> read(Source actual, const std::vector<std::uint32_t>& pixels,
                               int stride, std::uint64_t tick) {
        if (!bound || !(*bound == actual) || tick <= last || stride < actual.width ||
            stride > 8192 || pixels.size() != std::size_t(stride) * actual.height) {
            revoke();
            return {};
        }
        std::optional<Sample> result;
        for (int y = 0; y < actual.height; ++y) {
            for (int x = 0; x < actual.width; ++x) {
                const auto value = pixels[y * stride + x] & 0xffffffu;
                if (value == 0xff9900 && !result) {
                    result = Sample{x, y, x * 96.0 / actual.dpi, y * 96.0 / actual.dpi, tick};
                } else if (value != (x < actual.width / 2 ? 0xff0000u : 0x0000ffu)) {
                    revoke();
                    return {};
                }
            }
        }
        if (!result) revoke();
        else last = tick;
        return result;
    }
};

std::vector<std::uint32_t> pattern(Source s, int stride, int x, int y) {
    std::vector<std::uint32_t> pixels(std::size_t(stride) * s.height);
    for (int row = 0; row < s.height; ++row)
        for (int col = 0; col < s.width; ++col)
            pixels[row * stride + col] = col < s.width / 2 ? 0xff0000u : 0x0000ffu;
    pixels.at(y * stride + x) = 0xff9900;
    return pixels;
}

void check(bool ok) { if (!ok) throw std::runtime_error("fixture check failed"); }

void test() {
    Reader reader;
    Source s{1, 7, 1, 320, 180, 144};
    auto pixels = pattern(s, 324, 120, 90);
    check(!reader.read(s, pixels, 324, 1));
    check(reader.bind(s));
    auto sample = reader.read(s, pixels, 324, 1);
    check(sample && sample->xDip == 80 && sample->yDip == 60);
    auto moved = reader.read(s, pattern(s, 324, 319, 179), 324, 2);
    check(moved && moved->x == 319 && moved->y == 179);
    check(!reader.read(s, pixels, 324, 2) && !reader.bind(s));
    for (int fault = 0; fault < 10; ++fault) {
        ++s.epoch;
        check(reader.bind(s));
        auto actual = s;
        auto copy = pixels;
        switch (fault) {
        case 0: actual.window++; break;
        case 1: actual.process++; break;
        case 2: actual.epoch--; break;
        case 3: actual.dpi = 96; break;
        case 4: actual.width++; break;
        case 5: copy.pop_back(); break;
        case 6: copy[0] = 0xff9900; break;
        case 7: copy[90 * 324 + 120] = 0xff0000; break;
        case 8: copy[0] = 0; break;
        case 9: reader.revoke(); break;
        }
        check(!reader.read(actual, copy, 324, 3));
        check(!reader.read(s, pixels, 324, 4));
    }
    std::puts("PASS synthetic BGRX, stride, DPI, motion, replay and ten fail-closed paths");
}
// Export only generated marker geometry and relative times. No handles or pixels.
void emit(const char* kind, const char* run, Source s, int i, Sample a, std::uint64_t origin) {
    std::printf("M6 %s %s %d %llu %d %d %d %d %d %.6f %.6f\n", kind, run, i,
        static_cast<unsigned long long>(a.tick - origin), s.width, s.height, s.dpi,
        a.x, a.y, a.xDip, a.yDip);
}

void portableTrace(const char* run) {
    Reader reader;
    Source s{1, 7, 1, 321, 181, 144};
    check(reader.bind(s));
    for (int i = 0; i < 30; ++i) {
        const auto pixels = pattern(s, 324, i * (s.width - 1) / 29, s.height / 2);
        const auto a = reader.read(s, pixels, 324, 1 + 50 * i);
        check(a.has_value());
        emit("portable", run, s, i, *a, 1);
    }
}
} // namespace

#ifdef _WIN32
#define NOMINMAX
#define WIN32_LEAN_AND_MEAN
#include <windows.h>

// Optional visible Win32 harness. Read only the private backing store used to paint.
static int showFixture(const char* run) {
    if (!SetThreadDpiAwarenessContext(DPI_AWARENESS_CONTEXT_PER_MONITOR_AWARE_V2)) return 1;
    const auto instance = GetModuleHandleW(nullptr);
    WNDCLASSW cls{};
    cls.hInstance = instance;
    cls.lpszClassName = L"SkyAgentSyntheticOnly";
    cls.lpfnWndProc = DefWindowProcW;
    if (!RegisterClassW(&cls)) return 1;
    const auto window = CreateWindowW(cls.lpszClassName, L"SkyAgent Synthetic",
        WS_OVERLAPPED | WS_CAPTION | WS_SYSMENU, CW_USEDEFAULT, CW_USEDEFAULT,
        480, 300, nullptr, nullptr, instance, nullptr);
    if (!window) return 1;
    ShowWindow(window, SW_SHOWNOACTIVATE);
    RECT r{};
    DWORD pid = 0;
    GetWindowThreadProcessId(window, &pid);
    if (!GetClientRect(window, &r) || pid != GetCurrentProcessId()) return 1;
    Source s{reinterpret_cast<std::uintptr_t>(window), pid, 1, int(r.right), int(r.bottom),
             int(GetDpiForWindow(window))};
    Reader reader;
    if (!reader.bind(s)) return 1;
    BITMAPINFO bitmap{};
    auto& h = bitmap.bmiHeader;
    h.biSize = sizeof(h);
    h.biWidth = s.width;
    h.biHeight = -s.height;
    h.biPlanes = 1;
    h.biBitCount = 32;
    std::vector<Sample> samples;
    for (int i = 0; i < 30; ++i) {
        MSG msg{};
        while (PeekMessageW(&msg, nullptr, 0, 0, PM_REMOVE)) {
            TranslateMessage(&msg);
            DispatchMessageW(&msg);
        }
        if (!IsWindow(window) || !IsWindowVisible(window) || IsIconic(window) ||
            !GetClientRect(window, &r) || !GetWindowThreadProcessId(window, &pid)) return 1;
        Source actual{reinterpret_cast<std::uintptr_t>(window), pid, 1, int(r.right),
                      int(r.bottom), int(GetDpiForWindow(window))};
        if (!(actual == s)) return 1;
        const int x = i * (s.width - 1) / 29;
        const auto pixels = pattern(s, s.width, x, s.height / 2);
        auto dc = GetDC(window);
        if (!dc) return 1;
        const auto lines = SetDIBitsToDevice(dc, 0, 0, s.width, s.height, 0, 0, 0,
                                             s.height, pixels.data(), &bitmap, DIB_RGB_COLORS);
        ReleaseDC(window, dc);
        if (lines != s.height) return 1;
        const auto sample = reader.read(actual, pixels, s.width, GetTickCount64());
        if (!sample || sample->x != x || sample->y != s.height / 2) return 1;
        samples.push_back(*sample);
        Sleep(50);
    }
    reader.revoke();
    if (!DestroyWindow(window)) return 1;
    for (int i = 0; i < 30; ++i)
        emit("win32", run, s, i, samples[i], samples.front().tick);
    return 0;
}
#endif

int main(int argc, char** argv) {
    if (argc == 1) { test(); return 0; }
    char challenge[35]{};
    if (argc == 2 && std::string_view(argv[1]) == "--prompt") {
        std::fputs("Enter fresh Mac run ID and press Return: ", stderr);
        if (!std::fgets(challenge, sizeof(challenge), stdin)) return 2;
        std::string_view line(challenge);
        if (line.size() != 33 || line.back() != '\n') return 2;
        challenge[32] = 0;
    } else if (argc != 3) return 2;
    const std::string_view run(argc == 2 ? challenge : argv[2]);
    if (run.size() != 32 || run.find_first_not_of("0123456789abcdef") != std::string_view::npos)
        return 2;
    if (argc == 2) {
#ifdef _WIN32
        return showFixture(challenge);
#else
        return 2;
#endif
    }
    if (std::string_view(argv[1]) == "--trace") { portableTrace(argv[2]); return 0; }
#ifdef _WIN32
    if (std::string_view(argv[1]) == "--show") return showFixture(argv[2]);
#endif
    return 2;
}
