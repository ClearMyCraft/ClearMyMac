import Foundation

// Scans run their heavy work off the main actor. A plain `Task.detached` ignores
// the caller's cancellation, so Stop used to leave the work running (and some
// sections jumped to results when it finished anyway). These helpers forward
// cancellation into the detached work.

func offMain<T: Sendable>(_ work: @escaping @Sendable () async -> T) async -> T {
    let job = Task.detached(priority: .userInitiated, operation: work)
    return await withTaskCancellationHandler {
        await job.value
    } onCancel: {
        job.cancel()
    }
}

func offMainThrowing<T: Sendable>(_ work: @escaping @Sendable () async throws -> T) async throws -> T {
    let job = Task.detached(priority: .userInitiated, operation: work)
    return try await withTaskCancellationHandler {
        try await job.value
    } onCancel: {
        job.cancel()
    }
}
