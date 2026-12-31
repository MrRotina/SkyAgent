import Foundation

public struct Usage: Sendable {
    public fileprivate(set) var requests = 0
    public fileprivate(set) var attempts = 0
    public fileprivate(set) var successes = 0
    public fileprivate(set) var retries = 0
    public fileprivate(set) var units = 0
    public fileprivate(set) var remaining: Int
}

/// One session, one selected adapter. No implicit rerouting or cloud retries.
public actor ModelRouter {
    private let provider: ModelProvider
    public nonisolated let cloudEnabled: Bool
    private let localTask: UUID?
    private let windowGrant: UUID?
    private let cloudFixture: Capability?
    private let timeout: UInt64
    private let retryLimit: Int
    private var totals: Usage
    private var running = false
    private var active: UUID?
    private var worker: Task<Void, Never>?
    private var timer: Task<Void, Never>?
    private var waiter: CheckedContinuation<Data, Error>?

    public init(provider: ModelProvider = MockProvider(), cloudEnabled: Bool = false,
                cloudFixture: Capability? = nil, windowGrant: UUID? = nil, budget: Int = 8, timeoutMS: Int = 500, retries: Int = 1, localTask: UUID? = nil) {
        self.provider = provider
        self.localTask = localTask
        self.cloudEnabled = cloudEnabled
        self.windowGrant = windowGrant
        self.cloudFixture = cloudFixture
        totals = Usage(remaining: max(0, budget))
        timeout = UInt64(min(60_000, max(1, timeoutMS))) * 1_000_000
        retryLimit = provider.location == .cloud ? 0 : min(2, max(0, retries))
    }

    public func usage() -> Usage { totals }

    public func run(_ request: ModelRequest) async throws -> ModelResponse {
        totals.requests += 1
        guard !request.cancelled, !Task.isCancelled else { throw ModelError.cancelled }
        guard localTask == nil, request.goal != .reviewStep else { throw ModelError.forbidden }
        let permitted = provider.location == .cloud && cloudEnabled &&
            cloudFixture == request.context.capability && [.image, .observation].contains(request.context.capability)
        switch request.scope {
        case .confirmedWindow(let id):
            guard permitted, cloudFixture == .image, windowGrant == id else { throw ModelError.forbidden }
        case .syntheticOnly:
            guard windowGrant == nil, provider.location == .mock || permitted else { throw ModelError.forbidden }
        case .denied, .localReview: throw ModelError.forbidden
        }
        return try await perform(request, retries: retryLimit) { try validate($0, for: request) }
    }

    /// A task-bound router cannot service regular fixtures or window grants.
    /// Use the same attempt slot, timeout and accounting, without any retry.
    public func review<Decision: Sendable>(_ request: ModelRequest,
        decode: @Sendable (Data) throws -> Decision) async throws -> Decision {
        totals.requests += 1
        guard !Task.isCancelled else { throw ModelError.cancelled }
        guard !cloudEnabled, cloudFixture == nil, windowGrant == nil,
              case .localReview(let task) = request.scope, localTask == task, request.goal == .reviewStep,
              provider.location == .local || provider.location == .mock,
              let offer = request.localOffer, (1...4096).contains(offer.count)
        else { throw ModelError.forbidden }
        return try await perform(request, retries: 0, decode: decode)
    }

    private func perform<Result: Sendable>(_ request: ModelRequest, retries: Int,
        decode: @Sendable (Data) throws -> Result) async throws -> Result {
        guard request.required.isSubset(of: provider.capabilities) else { throw ModelError.unsupported }
        guard !running, active == nil else { throw ModelError.busy }
        running = true
        defer { running = false }
        for index in 0...retries {
            guard !Task.isCancelled else { throw ModelError.cancelled }
            guard totals.remaining > 0 else { throw ModelError.budget }
            // Reserve atomically before suspension. Failed attempts also use a simulated unit.
            totals.remaining -= 1
            totals.units += 1
            totals.attempts += 1
            if index > 0 { totals.retries += 1 }
            do {
                let bytes = try await attempt(request)
                guard !Task.isCancelled else { throw ModelError.cancelled }
                let response = try decode(bytes)
                totals.successes += 1
                return response
            } catch {
                if Task.isCancelled || error is CancellationError { throw ModelError.cancelled }
                let failure = error as? ModelError ?? .invalidResponse
                guard failure == .transient, index < retries else { throw failure }
            }
        }
        throw ModelError.transient
    }

    private func attempt(_ request: ModelRequest) async throws -> Data {
        let key = UUID()
        return try await withTaskCancellationHandler(operation: {
            try await withCheckedThrowingContinuation { continuation in
                active = key
                waiter = continuation
                timer = Task { [timeout] in
                    do { try await Task.sleep(nanoseconds: timeout) } catch { return }
                    self.interrupt(key, .timeout)
                }
                worker = Task.detached { [provider] in
                    do {
                        try Task.checkCancellation()
                        let bytes = try await provider.send(request)
                        await self.finish(key, .success(bytes))
                    } catch {
                        await self.finish(key, .failure(error))
                    }
                }
            }
        }, onCancel: {
            Task { await self.interrupt(key, .cancelled) }
        })
    }

    // Release the caller immediately but retain the busy slot until the worker exits.
    // Even a non-cooperative adapter cannot create a queue of timed-out requests.
    private func interrupt(_ key: UUID, _ error: ModelError) {
        guard active == key, let pending = waiter else { return }
        waiter = nil
        timer?.cancel()
        worker?.cancel()
        pending.resume(throwing: error)
    }

    private func finish(_ key: UUID, _ result: Result<Data, Error>) {
        guard active == key else { return }
        active = nil
        timer?.cancel()
        timer = nil
        worker = nil
        let pending = waiter
        waiter = nil
        pending?.resume(with: result)
    }
}
