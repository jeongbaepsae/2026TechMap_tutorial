/*
See the LICENSE.txt file for this sample’s licensing information.

Abstract:
A container that coordinates the tabletop, turn state, and Yacht scoring.
*/
import SwiftUI
import RealityKit
import TabletopKit
import GroupActivities

@Observable
final class YachtGame {
    static let maximumRollCount = 3

    let tabletopGame: TabletopGame
    let root = Entity()
    let dice: [Die]

    private let scoreCalculator = YachtScoreCalculator()

    // A local copy of the shared table state, refreshed whenever it changes.
    // Change it only through the custom actions in YachtSharedState.swift.
    private(set) var scoreSheets: [Int: YachtScoreSheet] = [:]
    private(set) var lastRollResults: [Int] = []
    private(set) var heldDieIndices: Set<Int> = []
    private(set) var rollCount = 0
    private(set) var turnSeat: Int?
    private(set) var occupiedSeats: [Int] = []
    private(set) var localSeat: Int?

    // True only on the device that is currently throwing the dice.
    var isRolling = false

    @ObservationIgnored private var tableObserver: TableObserver?
    @ObservationIgnored private var sharePlayTask: Task<Void, Never>?
    @ObservationIgnored private var appliedHeldMask: Set<Int> = []

    @MainActor
    init() {
        root.name = "Yacht game root"

        let tabletop = RoundTabletop()
        let createdDice = (1...5).map { cubeDie(index: $0) }
        dice = createdDice

        var setup = TableSetup(tabletop: tabletop)
        setup.add(seats: PlayerSeat.aroundTable(count: YachtCounters.seatCount))
        for die in createdDice {
            setup.add(equipment: die)
        }
        setup.add(counters: YachtCounters.all)
        setup.register(action: FinishRollAction.self)
        setup.register(action: ToggleHoldAction.self)
        setup.register(action: CommitScoreAction.self)
        setup.register(action: NewGameAction.self)

        tabletopGame = TabletopGame(tableSetup: setup)

        let observer = TableObserver()
        tabletopGame.addObserver(observer)
        tabletopGame.multiplayerDelegate = observer
        tableObserver = observer
        observer.game = self

        #if DEBUG
        // Launch with `-HotSeatPlayers 2` (Scheme > Run > Arguments) to start in hot-seat mode.
        let launchPlayers = UserDefaults.standard.integer(forKey: "HotSeatPlayers")
        hotSeatPlayerCount = min(max(launchPlayers, 1), YachtCounters.seatCount)
        #endif

        tabletopGame.claimAnySeat()
        refresh()

        let tabletopGame = tabletopGame
        sharePlayTask = Task { @MainActor in
            for await session in YachtDiceActivity.sessions() {
                tabletopGame.coordinateWithSession(session)
            }
        }
    }

    // MARK: - Players and turns

    var isLocalTurn: Bool {
        localSeat != nil && localSeat == turnSeat
    }

    var isMultiplayer: Bool {
        occupiedSeats.count > 1
    }

    var localScoreSheet: YachtScoreSheet {
        localSeat.flatMap { scoreSheets[$0] } ?? YachtScoreSheet()
    }

    func scoreSheet(forSeat seat: Int) -> YachtScoreSheet {
        scoreSheets[seat] ?? YachtScoreSheet()
    }

    func playerName(forSeat seat: Int) -> String {
        seat == localSeat && !isHotSeat ? "You" : "Player \(seat + 1)"
    }

    // MARK: - Hot-seat test (Debug builds only)

    // One device plays every seat in turn, so turn order, per-player score
    // sheets, and the game-over screen can be tested without a second Vision Pro.
    // Nothing goes over the network for the extra players.
    private(set) var hotSeatPlayerCount = 1
    // True while the pretend players are actually seated.
    private(set) var isHotSeat = false

    #if DEBUG
    func setHotSeatPlayerCount(_ count: Int) {
        guard !isRolling else {
            return
        }
        hotSeatPlayerCount = min(max(count, 1), YachtCounters.seatCount)
        refresh()
        startNewGame()
    }

    // Seats the pretend players and lets this device act for whoever's turn it is.
    // Turned off while a real SharePlay session has other people at the table.
    private func applyHotSeat() {
        isHotSeat = hotSeatPlayerCount > 1 && occupiedSeats.count <= 1
        guard isHotSeat else {
            return
        }
        occupiedSeats = Array(0..<hotSeatPlayerCount)
        localSeat = turnSeat.flatMap { occupiedSeats.contains($0) ? $0 : nil } ?? occupiedSeats.first
    }
    #endif

    // MARK: - Turn state

    var lastRollScore: Int {
        lastRollResults.reduce(0, +)
    }

    var hasRolled: Bool {
        lastRollResults.count == dice.count
    }

    var rollableDice: [Die] {
        dice.indices
            .filter { !heldDieIndices.contains($0) }
            .map { dice[$0] }
    }

    var canStartRoll: Bool {
        isLocalTurn &&
        !isRolling &&
        !isGameFinished &&
        rollCount < Self.maximumRollCount &&
        !rollableDice.isEmpty
    }

    var canToggleHold: Bool {
        isLocalTurn &&
        hasRolled &&
        !isRolling &&
        !isGameFinished &&
        rollCount < Self.maximumRollCount
    }

    var canCommitScore: Bool {
        isLocalTurn &&
        hasRolled &&
        !isRolling &&
        !isGameFinished
    }

    var yachtScorePreviews: [YachtCategory: Int] {
        guard hasRolled else {
            return [:]
        }

        return scoreCalculator.scores(for: lastRollResults)
    }

    var isGameFinished: Bool {
        !occupiedSeats.isEmpty &&
        occupiedSeats.allSatisfy { scoreSheet(forSeat: $0).isComplete }
    }

    var winningSeats: [Int] {
        guard let best = occupiedSeats.map({ scoreSheet(forSeat: $0).totalScore }).max() else {
            return []
        }
        return occupiedSeats.filter { scoreSheet(forSeat: $0).totalScore == best }
    }

    func isHeld(_ die: Die) -> Bool {
        guard let index = dice.firstIndex(where: { $0.id == die.id }) else {
            return false
        }
        return heldDieIndices.contains(index)
    }

    // MARK: - Actions

    func toggleHold(at index: Int) {
        guard canToggleHold,
              let seat = localSeat,
              dice.indices.contains(index) else {
            return
        }

        tabletopGame.addAction(ToggleHoldAction(seat: seat, dieIndex: index))
    }

    func finishRoll() {
        if let seat = localSeat, rollCount < Self.maximumRollCount {
            tabletopGame.addAction(FinishRollAction(seat: seat))
        }
        isRolling = false
    }

    @discardableResult
    func commitScore(for category: YachtCategory) -> Bool {
        guard canCommitScore,
              let seat = localSeat,
              !localScoreSheet.contains(category) else {
            return false
        }

        let score = scoreCalculator.score(
            dice: lastRollResults,
            category: category
        )

        tabletopGame.addAction(
            CommitScoreAction(
                seat: seat,
                categoryIndex: category.counterIndex,
                score: Int64(score),
                dice: YachtCounters.encode(dice: lastRollResults),
                nextSeat: seatAfterCommit(by: seat)
            )
        )
        return true
    }

    func startNewGame() {
        guard !isRolling,
              let firstSeat = occupiedSeats.first ?? localSeat else {
            return
        }

        tabletopGame.addAction(NewGameAction(firstSeat: firstSeat))
    }

    func repositionTable(
        content: RealityViewContent,
        proxy: GeometryProxy3D
    ) {
        let frame = content.convert(
            proxy.frame(in: .global),
            from: .global,
            to: .scene
        )

        root.transform.translation = .init(
            x: 0,
            y: frame.min.y,
            z: 0
        )
    }

    // MARK: - Reading the shared state

    func refresh() {
        tabletopGame.withCurrentSnapshot { snapshot in
            read(snapshot)
        }
        applyLocalEffects()
    }

    // TabletopKit calls the observer before `withCurrentSnapshot` catches up,
    // so the callbacks pass along the snapshot they were given.
    func refresh(from snapshot: TableSnapshot) {
        read(snapshot)
        applyLocalEffects()
    }

    private func read(_ snapshot: TableSnapshot) {
        rollCount = Int(snapshot.counter(matching: YachtCounters.rollCount)?.value ?? 0)

        let mask = snapshot.counter(matching: YachtCounters.heldMask)?.value ?? 0
        heldDieIndices = Set(dice.indices.filter { mask & (1 << $0) != 0 })

        lastRollResults = rollCount > 0
            ? dice.map { $0.calculateScore(for: snapshot.state(for: $0)) }
            : []

        occupiedSeats = snapshot.seats(of: PlayerSeat.self)
            .filter { $0.1.playerID != nil }
            .map { $0.0.id.rawValue }
            .sorted()
        localSeat = snapshot.seat(of: PlayerSeat.self, for: tabletopGame.localPlayer)?.0.id.rawValue
        turnSeat = snapshot.turn.first?.rawValue

        #if DEBUG
        applyHotSeat()
        #endif

        var sheets: [Int: YachtScoreSheet] = [:]
        for seat in 0..<YachtCounters.seatCount {
            sheets[seat] = Self.scoreSheet(seat: seat, in: snapshot, diceCount: dice.count)
        }
        scoreSheets = sheets
    }

    private func applyLocalEffects() {
        if heldDieIndices != appliedHeldMask {
            for (index, die) in dice.enumerated() {
                die.setHeldAppearance(heldDieIndices.contains(index))
            }
            appliedHeldMask = heldDieIndices
        }

        repairTurnIfNeeded()
    }

    private static func scoreSheet(seat: Int, in snapshot: TableSnapshot, diceCount: Int) -> YachtScoreSheet {
        var sheet = YachtScoreSheet()
        for (index, category) in YachtCategory.allCases.enumerated() {
            guard let score = snapshot.counter(matching: YachtCounters.score(seat: seat, categoryIndex: index))?.value,
                  score != YachtCounters.unrecorded else {
                continue
            }
            let packedDice = snapshot.counter(matching: YachtCounters.dice(seat: seat, categoryIndex: index))?.value ?? 0
            sheet.record(
                category: category,
                score: Int(score),
                dice: YachtCounters.decode(dice: packedDice, count: diceCount)
            )
        }
        return sheet
    }

    // The next seat in table order that still has categories to fill,
    // counting the category `seat` is about to record.
    private func seatAfterCommit(by seat: Int) -> Int {
        let order = occupiedSeats.isEmpty ? [seat] : occupiedSeats
        let start = order.firstIndex(of: seat) ?? 0
        for offset in 1...order.count {
            let candidate = order[(start + offset) % order.count]
            let filled = scoreSheet(forSeat: candidate).entries.count + (candidate == seat ? 1 : 0)
            if filled < YachtCategory.allCases.count {
                return candidate
            }
        }
        return seat
    }

    // Gives the turn to a seated player when nobody has it yet, or when the player
    // whose turn it was left. Only the lowest seated player does this, so the
    // devices don't race each other.
    private func repairTurnIfNeeded() {
        guard let localSeat,
              localSeat == occupiedSeats.first else {
            return
        }

        if let turnSeat, occupiedSeats.contains(turnSeat) {
            return
        }

        let next: Int
        if let turnSeat {
            next = occupiedSeats.first(where: { $0 > turnSeat }) ?? localSeat
        } else {
            next = localSeat
        }
        tabletopGame.addAction(.setTurn(matching: TableSeatIdentifier(next)))
    }
}

/// Forwards TabletopKit's state and session callbacks to the game.
private final class TableObserver: TabletopGame.Observer, TabletopGame.MultiplayerDelegate {
    weak var game: YachtGame?

    func actionIsPending(_ action: some TabletopAction, oldSnapshot: TableSnapshot, newSnapshot: TableSnapshot) {
        game?.refresh(from: newSnapshot)
    }

    func actionWasConfirmed(_ action: some TabletopAction, oldSnapshot: TableSnapshot, newSnapshot: TableSnapshot) {
        game?.refresh(from: newSnapshot)
    }

    func actionWasRolledBack(_ action: some TabletopAction, snapshot: TableSnapshot) {
        game?.refresh(from: snapshot)
    }

    func playerChangedSeats(_ player: Player, oldSeat: (any TableSeat)?, newSeat: (any TableSeat)?, snapshot: TableSnapshot) {
        game?.refresh(from: snapshot)
    }

    func playerJoined(_ playerID: PlayerIdentifier) {
        game?.refresh()
    }

    func didRejectPlayer(_ playerID: PlayerIdentifier, reason: any Error) {}

    // After joining someone else's game, take a free seat at their table.
    func joinAccepted() {
        game?.tabletopGame.claimAnySeat()
        game?.refresh()
    }

    func multiplayerSessionFailed(reason: any Error) {
        game?.refresh()
    }
}
