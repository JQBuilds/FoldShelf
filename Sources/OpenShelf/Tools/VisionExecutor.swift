import Dispatch

/// Runs synchronous Vision framework requests on a dedicated serial GCD queue,
/// off Swift Concurrency's cooperative thread pool.
///
/// Vision blocks its calling thread while scheduling internal Swift tasks and
/// model work. Running multiple Vision calls directly on cooperative threads
/// can starve Swift's cooperative pool on machines with few cores (e.g. 3-core
/// macOS CI VMs) and deadlock.
enum VisionExecutor {
    private static let queue = DispatchQueue(label: "dev.jqbuilds.FoldShelf.Vision", qos: .userInitiated)

    static func run<T: Sendable>(_ work: @escaping @Sendable () throws -> T) async throws -> T {
        try await withCheckedThrowingContinuation { continuation in
            queue.async {
                do {
                    continuation.resume(returning: try autoreleasepool(invoking: work))
                } catch {
                    continuation.resume(throwing: error)
                }
            }
        }
    }

    static func run<T: Sendable>(_ work: @escaping @Sendable () -> T) async -> T {
        await withCheckedContinuation { continuation in
            queue.async {
                continuation.resume(returning: autoreleasepool(invoking: work))
            }
        }
    }
}
