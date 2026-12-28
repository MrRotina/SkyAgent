import Foundation
import SkyAgentModels
import CoreGraphics
import ImageIO
import Darwin

enum Route: String { case tags, ps, generate }
protocol Transport: Sendable {
    func call(_ route: Route, body: Data?) async throws -> Data
}

final class Loopback: NSObject, URLSessionTaskDelegate, Transport {
    static let origin = "http://127.0.0.1:11434"
    init(origin: String = Loopback.origin) throws {
        guard origin == Self.origin else { throw ModelError.forbidden }
        super.init()
    }

    func urlSession(_ session: URLSession, task: URLSessionTask,
                    willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void) {
        completionHandler(nil)
    }

    func call(_ route: Route, body: Data?) async throws -> Data {
        let config = URLSessionConfiguration.ephemeral
        config.connectionProxyDictionary = ["HTTPEnable": false, "HTTPSEnable": false,
            "SOCKSEnable": false, "ProxyAutoConfigEnable": false, "ProxyAutoDiscoveryEnable": false]
        config.urlCache = nil
        config.httpCookieStorage = nil
        config.urlCredentialStorage = nil
        config.timeoutIntervalForResource = route == .generate ? 55 : 3
        let session = URLSession(configuration: config, delegate: self, delegateQueue: nil)
        defer { session.invalidateAndCancel() }
        var request = URLRequest(url: URL(string: Self.origin + "/api/" + route.rawValue)!)
        if let body = body {
            request.httpMethod = "POST"
            request.httpBody = body
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        }
        try Task.checkCancellation()
        let start = DispatchTime.now().uptimeNanoseconds
        let (bytes, response) = try await session.bytes(for: request)
        guard let http = response as? HTTPURLResponse, http.statusCode == 200,
              http.url == request.url else { throw ModelError.invalidResponse }
        if route == .generate {
            print("headers_ms=\((DispatchTime.now().uptimeNanoseconds - start) / 1_000_000)")
        }
        var data = Data()
        let limit = route == .generate ? 16384 : 524288
        for try await byte in bytes {
            guard data.count < limit else { throw ModelError.invalidResponse }
            data.append(byte)
        }
        return data
    }
}

func availableBytes() -> UInt64 {
    var info = vm_statistics64()
    var count = mach_msg_type_number_t(MemoryLayout<vm_statistics64>.size / 4)
    let status = withUnsafeMutablePointer(to: &info) {
        $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
            host_statistics64(mach_host_self(), HOST_VM_INFO64, $0, &count)
        }
    }
    guard status == KERN_SUCCESS else { return 0 }
    return (UInt64(info.free_count) + UInt64(info.external_page_count)) * UInt64(getpagesize())
}

struct Ollama: ModelProvider {
    static let tag = "qwen3.8:27b"
    let location = Location.local
    let capabilities: Set<Capability> = [.image, .structured]
    let transport: Transport
    let memory: @Sendable () -> UInt64

    init(model: String, transport: Transport, memory: @escaping @Sendable () -> UInt64 = { availableBytes() }) throws {
        guard model == Self.tag else { throw ModelError.forbidden }
        self.transport = transport
        self.memory = memory
    }

    private struct List: Decodable {
        struct Item: Decodable {
            let name: String
            let size: UInt64
            let remote_host, remote_model: String?
        }
        let models: [Item]
    }

    func preflight() async throws {
        let decoder = JSONDecoder()
        let tags = try await transport.call(.tags, body: nil)
        let matches = try decoder.decode(List.self, from: tags).models.filter { $0.name == Self.tag }
        guard matches.count == 1, let model = matches.first, model.remote_host == nil,
              model.remote_model == nil, model.size >= 18_000_000_000 else { throw ModelError.forbidden }
        let ps = try await transport.call(.ps, body: nil)
        guard try decoder.decode(List.self, from: ps).models.isEmpty else { throw ModelError.busy }
        let bytes = memory()
        guard bytes > model.size, bytes - model.size >= 4 * 1024 * 1024 * 1024 else {
            throw ModelError.insufficientMemory
        }
    }

    static func fixture() throws -> Data {
        let data = NSMutableData()
        guard let context = CGContext(data: nil, width: 128, height: 64, bitsPerComponent: 8,
                                      bytesPerRow: 512, space: CGColorSpaceCreateDeviceRGB(),
                                      bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue),
              let target = CGImageDestinationCreateWithData(data, "public.png" as CFString, 1, nil)
        else { throw ModelError.unsupported }
        context.setFillColor(red: 1, green: 0, blue: 0, alpha: 1)
        context.fill(CGRect(x: 0, y: 0, width: 64, height: 64))
        context.setFillColor(red: 0, green: 0, blue: 1, alpha: 1)
        context.fill(CGRect(x: 64, y: 0, width: 64, height: 64))
        guard let image = context.makeImage() else { throw ModelError.unsupported }
        CGImageDestinationAddImage(target, image, nil)
        guard CGImageDestinationFinalize(target) else { throw ModelError.unsupported }
        return data as Data
    }

    private struct Reply: Decodable {
        let model, response, done_reason: String
        let done: Bool
        let error: String?
    }

    func send(_ request: ModelRequest) async throws -> Data {
        guard request.scope == .syntheticOnly, !request.cancelled, request.goal == .detectChange,
              request.required == capabilities else { throw ModelError.unsupported }
        try await preflight()
        let schema: [String: Any] = ["type": "object", "additionalProperties": false,
            "required": ["verdict", "confidence"], "properties": [
                "verdict": ["type": "string", "enum": ["changed", "unchanged"]],
                "confidence": ["type": "number", "minimum": 0, "maximum": 1]]]
        let payload: [String: Any] = ["model": Self.tag, "stream": false, "think": false,
            "keep_alive": 0, "format": schema, "images": [try Self.fixture().base64EncodedString()],
            "prompt": "Compare left and right halves. Different colors: changed. Same color: unchanged. Return verdict and confidence from 0 to 1 as JSON.",
            "options": ["temperature": 0, "num_ctx": 2048, "num_predict": 48]]
        try Task.checkCancellation()
        let data = try await transport.call(.generate, body: JSONSerialization.data(withJSONObject: payload))
        let reply = try JSONDecoder().decode(Reply.self, from: data)
        let json = reply.response.trimmingCharacters(in: CharacterSet(charactersIn: " \r\n\t"))
        guard reply.model == Self.tag, reply.done, reply.done_reason == "stop", reply.error == nil,
              json.first == "{", json.last == "}" else { throw ModelError.invalidResponse }
        // Keep raw members for the router's duplicate-key and schema checks.
        return Data("{\"id\":\"\(request.id)\",\"units\":1,\(json.dropFirst())".utf8)
    }
}
