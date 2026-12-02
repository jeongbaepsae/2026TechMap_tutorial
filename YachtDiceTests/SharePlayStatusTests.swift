import XCTest
import GroupActivities
@testable import YachtDice

@MainActor
final class SharePlayStatusTests: XCTestCase {
    private let error = NSError(domain: "SharePlayTest", code: 1,
                                userInfo: [NSLocalizedDescriptionKey: "테스트 연결 오류"])

    func testUnavailableSharingDoesNotActivateOrPretendToConnect() async {
        let status = SharePlayStatus()
        var called = false
        await status.start(isEligible: false) { called = true; return true }
        XCTAssertFalse(called)
        XCTAssertEqual(status.phase, .idle)
        XCTAssertEqual(status.participantCount, 0)
    }

    func testActivationFailureAndRetry() async {
        let status = SharePlayStatus()
        await status.start(isEligible: true) { throw self.error }
        XCTAssertEqual(status.phase, .failed)
        XCTAssertEqual(status.issue, error.localizedDescription)
        await status.start(isEligible: true) { false }
        XCTAssertEqual(status.phase, .failed)
        XCTAssertNotNil(status.issue)
        await status.start(isEligible: true) { true }
        // activate() succeeding alone is not evidence of a joined session.
        XCTAssertEqual(status.phase, .starting)
        XCTAssertNil(status.issue)
        status.beginSession(id: UUID())
    }

    func testLateActivationFailureCannotOverwriteDeliveredSession() async {
        let status = SharePlayStatus()
        let id = UUID()
        await status.start(isEligible: true) {
            status.beginSession(id: id)
            status.receive(.joined, sessionID: id)
            status.receiveParticipants(2, sessionID: id)
            throw self.error
        }
        XCTAssertEqual(status.phase, .connected)
        XCTAssertNil(status.issue)
    }

    func testParticipantCountDoesNotClaimConnectionBeforeJoining() {
        let status = SharePlayStatus()
        let id = UUID()
        status.beginSession(id: id)
        status.receiveParticipants(2, sessionID: id)
        XCTAssertEqual(status.phase, .starting)
        status.receive(.joined, sessionID: id)
        XCTAssertEqual(status.phase, .connected)
        status.receiveParticipants(1, sessionID: id)
        XCTAssertEqual(status.phase, .waiting)
        XCTAssertEqual(status.participantCount, 1)
        status.receiveParticipants(3, sessionID: id)
        XCTAssertEqual(status.phase, .connected)
        XCTAssertEqual(status.participantCount, 3)
    }

    func testOldSessionEventsCannotAffectReplacement() {
        let status = SharePlayStatus()
        let old = UUID(), current = UUID()
        status.beginSession(id: old)
        status.beginSession(id: current)
        status.receive(.joined, sessionID: current)
        status.receiveParticipants(2, sessionID: current)
        status.receive(.invalidated(reason: error), sessionID: old)
        status.receiveParticipants(0, sessionID: old)
        XCTAssertEqual(status.phase, .connected)
        XCTAssertEqual(status.participantCount, 2)
        XCTAssertEqual(status.sessionID, current)
    }

    func testSessionEndClearsCountAndPreservesReason() {
        let status = SharePlayStatus()
        let id = UUID()
        status.beginSession(id: id)
        status.receive(.joined, sessionID: id)
        status.receiveParticipants(2, sessionID: id)
        status.receive(.invalidated(reason: error), sessionID: id)
        status.receiveParticipants(3, sessionID: id)
        XCTAssertFalse(status.hasSession)
        XCTAssertEqual(status.phase, .ended)
        XCTAssertEqual(status.participantCount, 0)
        XCTAssertEqual(status.issue, error.localizedDescription)
    }

    func testRejectedPeerDoesNotDisconnectExistingPlayersAndGameFailureRemainsVisible() {
        let status = SharePlayStatus()
        let id = UUID()
        status.beginSession(id: id)
        status.receive(.joined, sessionID: id)
        status.receiveParticipants(2, sessionID: id)
        status.reportRejectedPlayer(error)
        XCTAssertEqual(status.phase, .connected)
        XCTAssertTrue(status.issue?.contains(error.localizedDescription) == true)
        status.reportGameFailure(error)
        status.receive(.waiting, sessionID: id)
        XCTAssertEqual(status.phase, .failed)
        status.receiveParticipants(3, sessionID: id)
        status.receive(.joined, sessionID: id)
        XCTAssertEqual(status.phase, .failed)
        status.leave()
        XCTAssertFalse(status.hasSession)
        XCTAssertEqual(status.phase, .ended)
        XCTAssertNil(status.issue)
    }
}
