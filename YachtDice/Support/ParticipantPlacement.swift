import Foundation
import TabletopKit
import simd
internal import Spatial

/// Both poses use the same spatial-template origin. Nearby people can stand
/// somewhere different from their assigned virtual seat.
struct ParticipantPlacement: Equatable {
    var participant: Pose3D
    var assignedSeat: Pose3D

    func headingDegrees(tableSeat: TableVisualState.Pose2D) -> Int64? {
        let offset = SIMD3<Double>(participant.position.x - assignedSeat.position.x,
                                  participant.position.y - assignedSeat.position.y,
                                  participant.position.z - assignedSeat.position.z)
        let seatLocal = simd_act(assignedSeat.rotation.quaternion.inverse, offset)
        let tableRotation = simd_quatd(angle: tableSeat.rotation.radians, axis: [0, 1, 0])
        let tablePosition = SIMD3<Double>(tableSeat.position.x, 0, tableSeat.position.z) + simd_act(tableRotation, seatLocal)
        guard tablePosition.x.isFinite, tablePosition.z.isFinite,
              hypot(tablePosition.x, tablePosition.z) > 0.1 else { return nil }
        // Use position around the board, not head rotation: looking at a menu
        // must not swap left and right. Quantize to avoid tiny corrective moves.
        let degrees = atan2(tablePosition.x, tablePosition.z) * 180 / .pi
        return (Int64(degrees.rounded()) + 360) % 360
    }
}
