import Foundation
import Darwin
import SkyAgentModels

protocol CredentialSource: Sendable {
    func read() throws -> String
}

struct Terminal: CredentialSource {
    func read() throws -> String {
        // Require a controlling terminal. Never fall back to echoed or piped input.
        guard isatty(STDIN_FILENO) == 1 else { throw ModelError.missingCredential }
        var buffer = [CChar](repeating: 0, count: 514)
        defer { buffer.withUnsafeMutableBytes { _ = memset_s($0.baseAddress!, $0.count, 0, $0.count) } }
        guard readpassphrase("DeepSeek credential (hidden): ", &buffer, buffer.count, RPP_REQUIRE_TTY) != nil
        else { throw ModelError.missingCredential }
        return String(cString: buffer)
    }
}

protocol FlashTransport: Sendable {
    func post(_ payload: Data) async throws -> Data
}

final class Official: NSObject, URLSessionTaskDelegate, FlashTransport {
    static let endpoint = "https://api.deepseek.com/chat/completions"
    private let source: CredentialSource
    init(source: CredentialSource, endpoint: String = Official.endpoint) throws {
        guard endpoint == Self.endpoint else { throw ModelError.forbidden }
        self.source = source
        super.init()
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void) {
        completionHandler(nil)
    }

    static func check(_ status: Int) throws {
        switch status {
        case 200: return
        case 300...399: throw ModelError.redirected
        case 401, 403: throw ModelError.authentication
        case 429: throw ModelError.rateLimited
        case 500...599: throw ModelError.server
        default: throw ModelError.httpFailure
        }
    }

    func prepare(_ body: Data) throws -> URLRequest {
        let value = try source.read()
        guard (1...512).contains(value.utf8.count), value.utf8.allSatisfy({ (33...126).contains($0) })
        else { throw ModelError.missingCredential }
        var request = URLRequest(url: URL(string: Self.endpoint)!)
        request.httpMethod = "POST"
        request.httpBody = body
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("Bearer " + value, forHTTPHeaderField: "Authorization")
        return request
    }

    func post(_ payload: Data) async throws -> Data {
        try Task.checkCancellation()
        let request = try prepare(payload)
        try Task.checkCancellation()
        let config = URLSessionConfiguration.ephemeral
        config.httpCookieStorage = nil
        config.urlCache = nil
        config.urlCredentialStorage = nil
        config.timeoutIntervalForResource = 20
        let session = URLSession(configuration: config, delegate: self, delegateQueue: nil)
        defer { session.invalidateAndCancel() }
        do {
            let (bytes, response) = try await session.bytes(for: request)
            guard let http = response as? HTTPURLResponse, http.url == request.url else { throw ModelError.redirected }
            try Self.check(http.statusCode)
            var data = Data()
            for try await byte in bytes {
                guard data.count < 65536 else { throw ModelError.invalidResponse }
                data.append(byte)
            }
            return data
        } catch let error as ModelError { throw error }
        catch is CancellationError { throw ModelError.cancelled }
        catch let error as URLError where error.code == .timedOut { throw ModelError.timeout }
        catch { throw ModelError.transport }
    }
}
