/*
Abstract:
Yacht game state that every SharePlay participant must agree on. It lives in
TabletopKit's table state (score counters and the turn) so TabletopKit
synchronizes it together with the dice, and it only changes through the custom
actions below so every device applies the same changes in the same order.
*/
import TabletopKit
internal import Spatial

enum YachtCounters {
    static let seatCount = 4

    static let rollCount = ScoreCounter.Identifier(1)
    static let rollingSeat = ScoreCounter.Identifier(3)
    static let generation = ScoreCounter.Identifier(4)
    static let cupDockSeat = ScoreCounter.Identifier(5)
    static let cupDockSide = ScoreCounter.Identifier(6)
    static let cupDockHeading = ScoreCounter.Identifier(7)
    // Bit i is set while die i is held.
    static let heldMask = ScoreCounter.Identifier(2)

    // Score counters hold this until the category is recorded.
    static let unrecorded: Int64 = -1

    static func score(seat: Int, categoryIndex: Int) -> ScoreCounter.Identifier {
        .init(1000 + seat * 100 + categoryIndex)
    }

    // The dice a category was recorded with, packed by `encode(dice:)`.
    static func dice(seat: Int, categoryIndex: Int) -> ScoreCounter.Identifier {
        .init(2000 + seat * 100 + categoryIndex)
    }

    static var all: [ScoreCounter] {
        var counters = [ScoreCounter(id: rollCount), ScoreCounter(id: heldMask),
                        ScoreCounter(id: rollingSeat, value: -1), ScoreCounter(id: generation),
                        ScoreCounter(id: cupDockSeat), ScoreCounter(id: cupDockSide, value: 1),
                        ScoreCounter(id: cupDockHeading)]
        for seat in 0..<seatCount {
            for index in YachtCategory.allCases.indices {
                counters.append(ScoreCounter(id: score(seat: seat, categoryIndex: index), value: unrecorded))
                counters.append(ScoreCounter(id: dice(seat: seat, categoryIndex: index)))
            }
        }
        return counters
    }

    // Three bits per die value (1...6).
    static func encode(dice: [Int]) -> Int64 {
        dice.enumerated().reduce(0) { packed, die in
            packed | Int64(die.element) << (3 * die.offset)
        }
    }

    static func decode(dice packed: Int64, count: Int) -> [Int] {
        (0..<count).map { Int((packed >> (3 * $0)) & 0b111) }
    }
}

extension YachtCategory {
    var counterIndex: Int {
        Self.allCases.firstIndex(of: self)!
    }
}

/// Counts one finished roll for the seat whose turn it is.
struct FinishRollAction: CustomAction {
    var seat: Int
    var generation: Int64

    func validate(snapshot: TableSnapshot) -> Bool {
        ownsSharedRoll(snapshot, seat: seat, generation: generation) &&
        (snapshot.counter(matching: YachtCounters.rollCount)?.value ?? 0) < Int64(YachtGame.maximumRollCount)
    }

    func apply(table: inout TableState) {
        table.counters[YachtCounters.rollCount] = (table.counters[YachtCounters.rollCount] ?? 0) + 1
        table.counters[YachtCounters.rollingSeat] = -1
    }
}

/// Holds or releases one die between rolls.
struct ToggleHoldAction: CustomAction {
    var seat: Int
    var dieIndex: Int

    func validate(snapshot: TableSnapshot) -> Bool {
        let rolls = snapshot.counter(matching: YachtCounters.rollCount)?.value ?? 0
        return (0..<5).contains(dieIndex) && snapshot.turn.contains(TableSeatIdentifier(seat)) &&
            (snapshot.counter(matching: YachtCounters.rollingSeat)?.value ?? -1) == -1 &&
            rolls > 0 && rolls < Int64(YachtGame.maximumRollCount)
    }

    func apply(table: inout TableState) {
        let mask = table.counters[YachtCounters.heldMask] ?? 0
        let id = EquipmentIdentifier.diceID(dieIndex + 1)
        guard let state = table.equipment.state[of: Die.self, id: id] else { return }
        // The pocket layout ignores Pose2D, so retain the last table pose in state.
        table.equipment.reparent(id: id, to: mask & (1 << dieIndex) == 0 ? .holdRackID : .tableID)
        table.equipment.state[of: Die.self, id: id]?.pose = state.pose
        table.counters[YachtCounters.heldMask] = mask ^ (1 << dieIndex)
    }
}

/// Records a category for the current seat, then passes the turn to `nextSeat`.
struct CommitScoreAction: CustomAction {
    var seat: Int
    var categoryIndex: Int
    var score: Int64
    var dice: Int64
    var nextSeat: Int

    func validate(snapshot: TableSnapshot) -> Bool {
        YachtCategory.allCases.indices.contains(categoryIndex) &&
        (0..<YachtCounters.seatCount).contains(nextSeat) &&
        snapshot.turn.contains(TableSeatIdentifier(seat)) &&
        (snapshot.counter(matching: YachtCounters.rollingSeat)?.value ?? -1) == -1 &&
        (snapshot.counter(matching: YachtCounters.rollCount)?.value ?? 0) > 0 &&
        snapshot.counter(matching: YachtCounters.score(seat: seat, categoryIndex: categoryIndex))?.value
            == YachtCounters.unrecorded
    }

    func apply(table: inout TableState) {
        table.counters[YachtCounters.score(seat: seat, categoryIndex: categoryIndex)] = score
        table.counters[YachtCounters.dice(seat: seat, categoryIndex: categoryIndex)] = dice
        table.counters[YachtCounters.rollCount] = 0
        table.counters[YachtCounters.heldMask] = 0
        returnDiceToTable(table: &table, reset: false)
        table.turn = [TableSeatIdentifier(nextSeat)]
    }
}

/// Clears every score sheet and starts a new game at `firstSeat`.
struct NewGameAction: CustomAction {
    var firstSeat: Int

    func validate(snapshot: TableSnapshot) -> Bool { (0..<YachtCounters.seatCount).contains(firstSeat) }

    func apply(table: inout TableState) {
        for seat in 0..<YachtCounters.seatCount {
            for index in YachtCategory.allCases.indices {
                table.counters[YachtCounters.score(seat: seat, categoryIndex: index)] = YachtCounters.unrecorded
                table.counters[YachtCounters.dice(seat: seat, categoryIndex: index)] = 0
            }
        }
        table.counters[YachtCounters.rollCount] = 0
        table.counters[YachtCounters.heldMask] = 0
        table.counters[YachtCounters.generation] = (table.counters[YachtCounters.generation] ?? 0) + 1
        table.counters[YachtCounters.rollingSeat] = -1
        returnDiceToTable(table: &table, reset: true)
        table.turn = [TableSeatIdentifier(firstSeat)]
    }
}


private func ownsSharedRoll(_ snapshot: TableSnapshot, seat: Int, generation: Int64) -> Bool {
    snapshot.turn.contains(TableSeatIdentifier(seat)) &&
    snapshot.counter(matching: YachtCounters.generation)?.value == generation &&
    snapshot.counter(matching: YachtCounters.rollingSeat)?.value == Int64(seat)
}

struct BeginRollAction: CustomAction {
    var seat: Int
    var generation: Int64
    func validate(snapshot: TableSnapshot) -> Bool {
        let rolls = snapshot.counter(matching: YachtCounters.rollCount)?.value ?? 0
        return snapshot.turn.contains(TableSeatIdentifier(seat)) &&
            snapshot.counter(matching: YachtCounters.generation)?.value == generation &&
            (snapshot.counter(matching: YachtCounters.rollingSeat)?.value ?? -1) == -1 &&
            rolls < Int64(YachtGame.maximumRollCount) &&
            snapshot.counter(matching: YachtCounters.heldMask)?.value != 31
    }
    func apply(table: inout TableState) {
        table.counters[YachtCounters.generation] = generation + 1
        table.counters[YachtCounters.rollingSeat] = Int64(seat)
    }
}

struct CancelRollAction: CustomAction {
    var seat: Int
    var generation: Int64
    func validate(snapshot: TableSnapshot) -> Bool { ownsSharedRoll(snapshot, seat: seat, generation: generation) }
    func apply(table: inout TableState) {
        table.counters[YachtCounters.rollingSeat] = -1
        for id in table.equipment.ids(childrenOf: .cupID) {
            let pose = table.equipment.state[of: Die.self, id: id]?.pose
            table.equipment.reparent(id: id, to: .tableID)
            if let pose { table.equipment.state[of: Die.self, id: id]?.pose = pose }
        }
        let dockPose = cupDock(in: table).pose
        table.equipment.state[of: DiceCup.self, id: .cupID]?.pose = dockPose
    }
}

/// A departed player's incomplete turn cannot keep the shared roll locked.
struct RecoverTurnAction: CustomAction {
    var nextSeat: Int
    var generation: Int64
    var previousTurn: Int
    func validate(snapshot: TableSnapshot) -> Bool {
        // Joining peers replay actions before live seat occupancy is populated.
        // Never query playerID/seats here: that data is not part of TableState.
        // The sender checks occupancy; replay validates deterministic game state.
        (0..<YachtCounters.seatCount).contains(nextSeat) &&
        snapshot.counter(matching: YachtCounters.generation)?.value == generation &&
        snapshot.turn.map(\.rawValue).sorted() == (previousTurn < 0 ? [] : [previousTurn]) &&
        !snapshot.turn.contains(TableSeatIdentifier(nextSeat))
    }
    func apply(table: inout TableState) {
        table.counters[YachtCounters.generation] = (table.counters[YachtCounters.generation] ?? 0) + 1
        table.counters[YachtCounters.rollingSeat] = -1
        table.counters[YachtCounters.rollCount] = 0
        table.counters[YachtCounters.heldMask] = 0
        returnDiceToTable(table: &table, reset: true)
        table.turn = [TableSeatIdentifier(nextSeat)]
    }
}

private func returnDiceToTable(table: inout TableState, reset: Bool) {
    for index in 1...5 {
        let id = EquipmentIdentifier.diceID(index)
        guard var state = table.equipment.state[of: Die.self, id: id] else { continue }
        table.equipment.reparent(id: id, to: .tableID)
        state.parentID = .tableID
        if reset {
            state.rawValue = TossableRepresentation.cube(height: 0.02).face(for: .identity).rawValue
            state.pose = .init(position: .init(x: -0.084 + Double(index) * 0.028, z: 0), rotation: .zero)
        }
        table.equipment.state[of: Die.self, id: id] = state
    }
    let dockPose = cupDock(in: table).pose
    table.equipment.state[of: DiceCup.self, id: .cupID]?.pose = dockPose
}
