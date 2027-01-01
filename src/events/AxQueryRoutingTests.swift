import XCTest

/// Pins the AX query pool-selection as a pure, deterministic decision — no queues, threads, or timing.
/// Covers the three lanes and the use-cases we walked through. Future refactors of `AXCallScheduler`'s
/// pool routing must keep this green.
final class AxQueryRoutingTests: XCTestCase {

    // MARK: - Pool routing (queue selection)

    func testPoolFirstTryForResponsiveEvent() {
        XCTAssertEqual(AxQuery.badges.pool(unresponsive: false), .firstTry)
    }

    func testPoolScanIsolatesBulkInventory() {
        XCTAssertEqual(AxQuery.discoveries.pool(unresponsive: false), .scan)
    }

    func testPoolUnresponsiveQuarantinesToRetry() {
        XCTAssertEqual(AxQuery.badges.pool(unresponsive: true), .retry)
        // unresponsive wins over scan — a beach-balling app's scan call must not clog the scan pool
        XCTAssertEqual(AxQuery.discoveries.pool(unresponsive: true), .retry)
    }
}
