import Foundation
import XCTest

func XCTAssertThrowsAsync(_ expression: @autoclosure () async throws -> Void,
                          file: StaticString = #filePath, line: UInt = #line) async {
    do {
        try await expression()
        XCTFail("Expected an error", file: file, line: line)
    } catch {}
}

/// Waits until `condition` holds, for work that reaches its next step after an unknown number of suspensions.
/// Fails the test if it doesn't hold within `timeout` seconds.
@MainActor
func waitUntil(timeout: TimeInterval = 5, file: StaticString = #filePath, line: UInt = #line,
               _ condition: () async -> Bool) async {
    let deadline = Date().addingTimeInterval(timeout)
    while await !condition() {
        guard Date() < deadline else {
            XCTFail("Timed out waiting for the condition", file: file, line: line)
            return
        }
        try? await Task.sleep(nanoseconds: 1_000_000)
    }
}

/// A clock tests move by hand.
final class TestClock: @unchecked Sendable {
    /// SyncEngine reads it from its own actor.
    @Locked var now = Date(timeIntervalSince1970: 0)
}

/// Holds fake GitHub calls until the test opens it.
actor Gate {
    private var isOpen = false
    private var waiters: [CheckedContinuation<Void, Never>] = []

    func open() {
        isOpen = true
        waiters.forEach { $0.resume() }
        waiters = []
    }

    func wait() async {
        guard !isOpen else { return }
        await withCheckedContinuation { waiters.append($0) }
    }
}
