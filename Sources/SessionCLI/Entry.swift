#if SWIFT_PACKAGE
import SkyAgentSessionKit
#endif

@main enum SessionCLI {
    static func main() async { await SessionDemo.run() }
}
