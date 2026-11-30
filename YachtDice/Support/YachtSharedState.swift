/*
Abstract:
Yacht game state that every SharePlay participant must agree on. It lives in
TabletopKit's table state (score counters and the turn) so TabletopKit
synchronizes it together with the dice, and it only changes through the custom
actions below so every device applies the same changes in the same order.
*/
import TabletopKit

enum YachtCounters {
    static let seatCount = 4

    static let rollCount = ScoreCounter.Identifier(1)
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
        var counters = [ScoreCounter(id: rollCount), ScoreCounter(id: heldMask)]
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

    func validate(snapshot: TableSnapshot) -> Bool {
        snapshot.turn.contains(TableSeatIdentifier(seat)) &&
        (snapshot.counter(matching: YachtCounters.rollCount)?.value ?? 0) < Int64(YachtGame.maximumRollCount)
    }

    func apply(table: inout TableState) {
        table.counters[YachtCounters.rollCount] = (table.counters[YachtCounters.rollCount] ?? 0) + 1
    }
}

/// Holds or releases one die between rolls.
struct ToggleHoldAction: CustomAction {
    var seat: Int
    var dieIndex: Int

    func validate(snapshot: TableSnapshot) -> Bool {
        let rolls = snapshot.counter(matching: YachtCounters.rollCount)?.value ?? 0
        return snapshot.turn.contains(TableSeatIdentifier(seat)) &&
            rolls > 0 && rolls < Int64(YachtGame.maximumRollCount)
    }

    func apply(table: inout TableState) {
        let mask = table.counters[YachtCounters.heldMask] ?? 0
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
        snapshot.turn.contains(TableSeatIdentifier(seat)) &&
        (snapshot.counter(matching: YachtCounters.rollCount)?.value ?? 0) > 0 &&
        snapshot.counter(matching: YachtCounters.score(seat: seat, categoryIndex: categoryIndex))?.value
            == YachtCounters.unrecorded
    }

    func apply(table: inout TableState) {
        table.counters[YachtCounters.score(seat: seat, categoryIndex: categoryIndex)] = score
        table.counters[YachtCounters.dice(seat: seat, categoryIndex: categoryIndex)] = dice
        table.counters[YachtCounters.rollCount] = 0
        table.counters[YachtCounters.heldMask] = 0
        table.turn = [TableSeatIdentifier(nextSeat)]
    }
}

/// Clears every score sheet and starts a new game at `firstSeat`.
struct NewGameAction: CustomAction {
    var firstSeat: Int

    func apply(table: inout TableState) {
        for seat in 0..<YachtCounters.seatCount {
            for index in YachtCategory.allCases.indices {
                table.counters[YachtCounters.score(seat: seat, categoryIndex: index)] = YachtCounters.unrecorded
                table.counters[YachtCounters.dice(seat: seat, categoryIndex: index)] = 0
            }
        }
        table.counters[YachtCounters.rollCount] = 0
        table.counters[YachtCounters.heldMask] = 0
        table.turn = [TableSeatIdentifier(firstSeat)]
    }
}
