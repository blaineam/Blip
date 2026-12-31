/// Gives up on an async call that may never return. The call is cancelled, but the caller does not depend on it honoring that.
enum SuiteDeadline {
    struct Expired: Error {}

    static func run<T: Sendable>(_ limit: Duration, _ work: @escaping @Sendable () async throws -> T) async throws -> T {
        let (results, done) = AsyncStream.makeStream(of: Result<T, any Error>.self)
        let job = Task {
            do { done.yield(.success(try await work())) } catch { done.yield(.failure(error)) }
            done.finish()
        }
        let clock = Task {
            try? await Task.sleep(for: limit)
            guard !Task.isCancelled else { return }
            done.yield(.failure(Expired()))
            done.finish()
        }
        defer { job.cancel(); clock.cancel() }
        for await result in results { return try result.get() }
        throw CancellationError()
    }
}
