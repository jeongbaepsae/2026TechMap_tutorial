/*
See the LICENSE.txt file for this sample’s licensing information.

Abstract:
A structure that represents a seat.
*/
import SwiftUI
import RealityKit
import TabletopKit
import RealityKitContent

struct PlayerSeat: TableSeat {
    let id: TableSeatIdentifier
    let initialState: TableSeatState

    init(index: Int, position: TableVisualState.Point2D, rotation: Angle2D) {
        id = .init(index)
        initialState = .init(pose: .init(position: position, rotation: rotation))
    }

    // Seats spaced evenly around the table, each facing its center.
    // Seat 0 is in front of the table, where the single-player seat was.
    static func aroundTable(count: Int, radius: Double = 0.5) -> [PlayerSeat] {
        (0..<count).map { index in
            let angle = Angle2D(degrees: 360.0 / Double(count) * Double(index))
            return PlayerSeat(
                index: index,
                position: .init(x: radius * sin(angle.radians), z: radius * cos(angle.radians)),
                rotation: angle
            )
        }
    }
}
