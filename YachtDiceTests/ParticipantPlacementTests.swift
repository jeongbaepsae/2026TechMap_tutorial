import XCTest
import TabletopKit
import simd
import Spatial
@testable import YachtDice

@MainActor
final class ParticipantPlacementTests: XCTestCase {
    func testNearbyPlayerOppositeBoardDoesNotUseTheirAssignedSideSeat() {
        let seat = PlayerSeat.aroundTable(count: 4)[1].initialState.pose
        let placement = ParticipantPlacement(
            participant: Pose3D(position: [0, 1.6, -0.6], rotation: simd_quatd(angle: .pi, axis: [0, 1, 0])),
            assignedSeat: Pose3D(position: [0.5, 1.6, 0], rotation: simd_quatd(angle: .pi / 2, axis: [0, 1, 0])))
        XCTAssertEqual(placement.headingDegrees(tableSeat: seat), 180)
        let right = CupDock(seat: 1, side: .right, headingDegrees: 180).pose.position
        XCTAssertEqual(right.x, -0.18, accuracy: 0.000001)
        XCTAssertEqual(right.z, -0.165, accuracy: 0.000001)
        let left = CupDock(seat: 1, side: .left, headingDegrees: 180).pose.position
        XCTAssertEqual(left.x, 0.18, accuracy: 0.000001)
        XCTAssertEqual(left.z, -0.165, accuracy: 0.000001)
    }

    func testTemplateTranslationRotationAndLookingAwayDoNotChangeSide() {
        let seat = PlayerSeat.aroundTable(count: 4)[1].initialState.pose
        let origin = SIMD3<Double>(3, 1.3, -2)
        let rotation = simd_quatd(angle: 0.7, axis: [0, 1, 0])
        let assigned = Pose3D(position: origin + simd_act(rotation, [0.5, 0, 0]),
                              rotation: rotation * simd_quatd(angle: .pi / 2, axis: [0, 1, 0]))
        for headYaw in [-1.0, 0, 1, Double.pi] {
            let person = Pose3D(position: origin + simd_act(rotation, [0, 0, -0.6]),
                                rotation: simd_quatd(angle: headYaw, axis: [0, 1, 0]))
            XCTAssertEqual(ParticipantPlacement(participant: person, assignedSeat: assigned).headingDegrees(tableSeat: seat), 180)
        }
    }

    func testParticipantInAssignedSeatKeepsExistingDockAndInvalidPositionFallsBack() {
        for seat in PlayerSeat.aroundTable(count: 4) {
            let pose = seat.initialState.pose
            let placement = ParticipantPlacement(participant: .identity, assignedSeat: .identity)
            XCTAssertEqual(placement.headingDegrees(tableSeat: pose), Int64(seat.id.rawValue * 90))
        }
        let invalid = ParticipantPlacement(participant: .init(position: [.nan, 0, 0], rotation: simd_quatd(angle: 0, axis: [0, 1, 0])), assignedSeat: .identity)
        XCTAssertNil(invalid.headingDegrees(tableSeat: .identity))
        XCTAssertNil(ParticipantPlacement(participant: .identity, assignedSeat: .identity).headingDegrees(tableSeat: .identity))
    }

    func testOldSessionPlacementCannotChangeNewSessionAndLeavingClearsIt() {
        let status = SharePlayStatus()
        let old = UUID(), current = UUID()
        status.beginSession(id: old)
        status.receivePlacement(participant: .identity, assignedSeat: .identity, sessionID: old)
        XCTAssertNotNil(status.participantPlacement)
        status.beginSession(id: current)
        status.receivePlacement(participant: .identity, assignedSeat: .identity, sessionID: old)
        XCTAssertNil(status.participantPlacement)
        status.receivePlacement(participant: .identity, assignedSeat: .identity, sessionID: current)
        XCTAssertNotNil(status.participantPlacement)
        status.leave()
        XCTAssertNil(status.participantPlacement)
    }
}
