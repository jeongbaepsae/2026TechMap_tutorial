import Foundation
import TabletopKit
internal import Spatial

enum CupSide: Int64, Codable, CaseIterable {
    case left = -1
    case right = 1

    static let preferenceKey = "cupSide"
    var title: String { self == .right ? L10n.tr("settings.right") : L10n.tr("settings.left") }

    static func saved(in defaults: UserDefaults) -> Self {
        Self(rawValue: Int64(defaults.integer(forKey: preferenceKey))) ?? .right
    }
}

/// The shared cup rests beside the active player's seat, in that player's frame.
/// Hot-seat keeps seat 0's view because one device plays every simulated seat.
struct CupDock: Codable, Equatable {
    var seat: Int
    var side: CupSide
    var headingDegrees: Int64

    init(seat: Int, side: CupSide, headingDegrees: Int64? = nil) {
        self.seat = seat
        self.side = side
        self.headingDegrees = headingDegrees ?? Int64(seat * 90)
    }
    static let initial = Self(seat: 0, side: .right)

    var pose: TableVisualState.Pose2D {
        let angle = Double(headingDegrees) * .pi / 180
        let x = 0.18 * Double(side.rawValue)
        // Bring the cup 15 cm toward the active seat, within the game volume.
        let z = 0.165
        return .init(position: .init(x: x * cos(angle) + z * sin(angle),
                                     z: -x * sin(angle) + z * cos(angle)),
                     rotation: .init(radians: angle))
    }
}

struct SetCupDockAction: CustomAction {
    var seat: Int
    var generation: Int64
    var dock: CupDock

    func validate(snapshot: TableSnapshot) -> Bool {
        (0..<YachtCounters.seatCount).contains(dock.seat) && (0..<360).contains(dock.headingDegrees) &&
        snapshot.turn.contains(TableSeatIdentifier(seat)) &&
        snapshot.counter(matching: YachtCounters.generation)?.value == generation &&
        (snapshot.counter(matching: YachtCounters.rollingSeat)?.value ?? -1) == -1
    }

    func apply(table: inout TableState) {
        table.counters[YachtCounters.cupDockSeat] = Int64(dock.seat)
        table.counters[YachtCounters.cupDockSide] = dock.side.rawValue
        table.counters[YachtCounters.cupDockHeading] = dock.headingDegrees
        table.equipment.state[of: DiceCup.self, id: .cupID]?.pose = dock.pose
    }
}

func cupDock(in table: borrowing TableState) -> CupDock {
    CupDock(seat: Int(table.counters[YachtCounters.cupDockSeat] ?? 0),
            side: CupSide(rawValue: table.counters[YachtCounters.cupDockSide] ?? 1) ?? .right,
            headingDegrees: table.counters[YachtCounters.cupDockHeading] ?? 0)
}
