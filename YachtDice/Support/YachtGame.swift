/*
See the LICENSE.txt file for this sample’s licensing information.

Abstract:
A container that coordinates the tabletop, turn state, and Yacht scoring.
*/
import SwiftUI
import RealityKit
import TabletopKit
import GroupActivities
internal import Spatial

@Observable
final class YachtGame {
    static let maximumRollCount = 3

    let sharePlay = SharePlayStatus()
    let tabletopGame: TabletopGame
    let root = Entity()
    let dice: [Die]

    let cup: DiceCup
    let holdRack: HoldRack

    enum CupInputSource { case hand, system, demo, automaticPour }
    var cupInputSource: CupInputSource?
    var handCupSample: CupHandSample?
    var immersiveActive = false
    var immersiveTransitioning = false
    var handInputDetails = ""
    var handInputIssue: String?
    var handTrackingMessage = "손 모드를 열면 통을 직접 움켜쥘 수 있어요."

    enum CupPhase { case idle, shaking, ready, pouring }
    private(set) var cupPhase: CupPhase = .idle
    private(set) var cupShakeCount = 0
    private(set) var cupIsOverBoard = false
    private var loadedCupStates: [EquipmentIdentifier: RawValueState] = [:]
    private var pendingAutomaticPose: Pose3D?
    private var automaticPourToken: UUID?
    private var automaticPourTask: Task<Void, Never>?
    private var pendingCupInteractionID: TabletopInteraction.Identifier?

    private let scoreCalculator = YachtScoreCalculator()

    // A local copy of the shared table state, refreshed whenever it changes.
    // Change it only through the custom actions in YachtSharedState.swift.
    private(set) var completedResult: YachtGameResult?
    private(set) var scoreSheets: [Int: YachtScoreSheet] = [:]
    private(set) var lastRollResults: [Int] = []
    private(set) var heldDieIndices: Set<Int> = []
    private var pendingHeldIndices: Set<Int>?
    private(set) var rollCount = 0
    private(set) var turnSeat: Int?
    private(set) var occupiedSeats: [Int] = []
    private(set) var localSeat: Int?

    // True only on the device that is currently throwing the dice.
    private var activeRollID: TabletopInteraction.Identifier?
    private var localRollGeneration: Int64?
    private var localRollSeat: Int?
    private var isResetting = false
    private(set) var sharedRollingSeat: Int?
    private(set) var sharedGeneration: Int64 = 0
    var isRolling: Bool {
        activeRollID != nil || pendingCupInteractionID != nil || pendingAutomaticPose != nil ||
        sharedRollingSeat != nil || isResetting
    }
    var scoreSheet: YachtScoreSheet { localScoreSheet }
    var heldDieIDs: Set<EquipmentIdentifier> { Set(heldDieIndices.map { dice[$0].id }) }

    @ObservationIgnored private var tableObserver: TableObserver?
    @ObservationIgnored private var sharePlayTask: Task<Void, Never>?
    @ObservationIgnored private let playHoldFeedback: (Die) -> Void
    @ObservationIgnored private var appliedHeldMask: Set<Int> = []

    @MainActor
    init(playHoldFeedback: @escaping (Die) -> Void = { $0.playHoldSound() }) {
        self.playHoldFeedback = playHoldFeedback
        root.name = "Yacht game root"

        let tabletop = RoundTabletop()
        let createdDice = (1...5).map { cubeDie(index: $0) }
        dice = createdDice
        cup = DiceCup()
        holdRack = HoldRack()

        var setup = TableSetup(tabletop: tabletop)
        setup.add(seats: PlayerSeat.aroundTable(count: YachtCounters.seatCount))
        for die in createdDice {
            setup.add(equipment: die)
        }
        setup.add(equipment: cup)
        setup.add(equipment: holdRack)
        setup.register(action: BeginRollAction.self)
        setup.register(action: CancelRollAction.self)
        setup.register(action: RecoverTurnAction.self)
        setup.add(counters: YachtCounters.all)
        setup.register(action: FinishRollAction.self)
        setup.register(action: ToggleHoldAction.self)
        setup.register(action: CommitScoreAction.self)
        setup.register(action: NewGameAction.self)

        tabletopGame = TabletopGame(tableSetup: setup, version: 1)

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

        sharePlayTask = Task { @MainActor [weak self] in
            for await session in YachtDiceActivity.sessions() {
                guard let self else { return }
                self.cancelForSceneChange()
                // An incoming network session must never show simulated players.
                self.hotSeatPlayerCount = 1
                self.sharePlay.observe(session)
                self.tabletopGame.coordinateWithSession(session)
                self.refresh()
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
        !isRolling && pendingHeldIndices == nil &&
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

    /// Mesh hits can target a descendant, including after moving a die into its pocket.
    func toggleHold(tappedEntity: Entity) {
        var candidate: Entity? = tappedEntity
        while let entity = candidate {
            if let index = dice.firstIndex(where: { $0.entity === entity }) {
                toggleHold(at: index)
                return
            }
            candidate = entity.parent
        }
    }

    func toggleHold(at index: Int) {
        guard canToggleHold,
              let seat = localSeat,
              dice.indices.contains(index) else {
            return
        }

        // Do not load the cup from the old hold mask while this action is queued.
        var pending = pendingHeldIndices ?? heldDieIndices
        if pending.contains(index) { pending.remove(index) } else { pending.insert(index) }
        pendingHeldIndices = pending
        tabletopGame.addAction(ToggleHoldAction(seat: seat, dieIndex: index))
    }

    @discardableResult
    func beginRoll(for id: TabletopInteraction.Identifier, controlling die: Die) -> Bool {
        guard !isHeld(die) else { return false }
        return acquireRoll(id)
    }

    private func acquireRoll(_ id: TabletopInteraction.Identifier) -> Bool {
        guard canStartRoll, let seat = localSeat else { return false }
        activeRollID = id
        localRollSeat = seat
        localRollGeneration = sharedGeneration + 1
        tabletopGame.addAction(BeginRollAction(seat: seat, generation: sharedGeneration))
        return true
    }

    func ownsRoll(_ id: TabletopInteraction.Identifier) -> Bool {
        guard !isResetting, activeRollID == id, let generation = localRollGeneration,
              localRollSeat == turnSeat else { return false }
        // addAction is queued until TabletopKit advances. Keep ownership during
        // submission so the started callback can save the pre-grab dice state.
        return (generation == sharedGeneration && sharedRollingSeat == localRollSeat) ||
            (generation == sharedGeneration + 1 && sharedRollingSeat == nil)
    }

    func discardHoldChange(seat: Int) {
        if seat == localSeat { pendingHeldIndices = nil }
    }

    func discardRollStart(seat: Int, generation: Int64) {
        if localRollSeat == seat && localRollGeneration == generation + 1 {
            invalidateLocalRoll()
        }
    }

    func finishRoll(for id: TabletopInteraction.Identifier) {
        guard ownsRoll(id), let seat = localRollSeat, let generation = localRollGeneration else { return }
        activeRollID = nil
        localRollGeneration = nil
        localRollSeat = nil
        loadedCupStates.removeAll()
        resetCupFeedback()
        tabletopGame.addAction(FinishRollAction(seat: seat, generation: generation))
    }

    func cancelRoll(for id: TabletopInteraction.Identifier) {
        if pendingCupInteractionID == id { pendingCupInteractionID = nil }
        guard ownsRoll(id), let seat = localRollSeat, let generation = localRollGeneration else { return }
        restoreLoadedDice()
        activeRollID = nil
        localRollGeneration = nil
        localRollSeat = nil
        resetCupFeedback()
        tabletopGame.addAction(CancelRollAction(seat: seat, generation: generation))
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

    var canStartNewGame: Bool {
        !isResetting && (occupiedSeats.first ?? localSeat) != nil
    }

    @discardableResult
    func startNewGame() -> Bool {
        guard canStartNewGame, let firstSeat = occupiedSeats.first ?? localSeat else { return false }
        isResetting = true
        invalidateLocalRoll()
        // Close the old result immediately. Keep the input lock until TabletopKit
        // processes the shared reset, even if its render loop resumes a frame later.
        completedResult = nil
        tabletopGame.addAction(NewGameAction(firstSeat: firstSeat))
        return true
    }

    func finishRestartRequest() {
        isResetting = false
    }

    private func invalidateLocalRoll() {
        let ids = [activeRollID, pendingCupInteractionID].compactMap { $0 }
        activeRollID = nil
        pendingCupInteractionID = nil
        localRollGeneration = nil
        localRollSeat = nil
        loadedCupStates.removeAll()
        resetCupFeedback()
        // Observer callbacks can arrive inside an action application. Retire only
        // our obsolete cursors after it returns, never another player's interaction.
        let tabletop = tabletopGame
        Task { @MainActor in
            for id in ids { tabletop.cancelInteraction(matching: id) }
        }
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
            y: frame.min.y + 0.035,
            // Keep game content centered in depth. Moving this root forward made
            // all equipment disappear at the volume boundary; use window placement
            // for reachability instead of adding a model-space depth offset.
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
        let previousGeneration = sharedGeneration
        sharedGeneration = snapshot.counter(matching: YachtCounters.generation)?.value ?? 0
        let rolling = snapshot.counter(matching: YachtCounters.rollingSeat)?.value ?? -1
        sharedRollingSeat = rolling >= 0 ? Int(rolling) : nil
        rollCount = Int(snapshot.counter(matching: YachtCounters.rollCount)?.value ?? 0)

        let mask = snapshot.counter(matching: YachtCounters.heldMask)?.value ?? 0
        heldDieIndices = Set(dice.indices.filter { mask & (1 << $0) != 0 })
        if pendingHeldIndices == heldDieIndices || previousGeneration != sharedGeneration {
            pendingHeldIndices = nil
        }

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
        updateCompletedResult()
        if let generation = localRollGeneration {
            let submitting = generation == sharedGeneration + 1 && sharedRollingSeat == nil
            let acquired = generation == sharedGeneration && sharedRollingSeat == localRollSeat
            if localRollSeat != turnSeat || (!submitting && !acquired) { invalidateLocalRoll() }
        }
    }

    private func updateCompletedResult() {
        guard !isResetting else { return }
        // A rollback or shared restart invalidates the result; a player leaving
        // does not change the already-recorded final ranking.
        if let result = completedResult,
           !result.standings.allSatisfy({ scoreSheet(forSeat: $0.seat).isComplete && scoreSheet(forSeat: $0.seat).totalScore == $0.score }) {
            completedResult = nil
        }
        if completedResult == nil && isGameFinished {
            completedResult = YachtGameResult(
                scores: occupiedSeats.map {
                    .init(seat: $0, name: "Player \($0 + 1)", total: scoreSheet(forSeat: $0).totalScore)
                },
                localSeat: isHotSeat ? nil : localSeat
            )
        } else if !isHotSeat, let localSeat {
            completedResult?.localSeat = localSeat
        }
    }

    func confirmedHold(_ action: ToggleHoldAction, oldSnapshot: TableSnapshot, newSnapshot: TableSnapshot) {
        guard dice.indices.contains(action.dieIndex) else { return }
        let bit: Int64 = 1 << action.dieIndex
        let before = oldSnapshot.counter(matching: YachtCounters.heldMask)?.value ?? 0
        let after = newSnapshot.counter(matching: YachtCounters.heldMask)?.value ?? 0
        // Only a confirmed 0 -> 1 transition produces sound, never release,
        // snapshot refresh, rollback, or the optimistic pending callback.
        if before & bit == 0 && after & bit != 0 {
            playHoldFeedback(dice[action.dieIndex])
        }
    }

    private func applyLocalEffects() {
        if heldDieIndices != appliedHeldMask {
            for die in dice {
                die.setHeldAppearance(false)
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
        tabletopGame.addAction(RecoverTurnAction(nextSeat: next))
    }
    func makeInteraction(for value: TabletopInteraction.Value) -> any TabletopInteraction.Delegate {
        if value.startingEquipmentID == .cupID {
            return CupInteraction(game: self)
        }
        return RejectedInteraction()
    }

    @discardableResult
    func beginCupRoll(for interactionID: TabletopInteraction.Identifier) -> Bool {
        guard !isResetting, activeRollID == nil,
              pendingCupInteractionID == nil || pendingCupInteractionID == interactionID,
              isLocalTurn, !isGameFinished, rollCount < Self.maximumRollCount,
              !rollableDice.isEmpty else { return false }
        pendingCupInteractionID = nil
        if cupInputSource == .automaticPour {
            guard localRollGeneration == sharedGeneration, sharedRollingSeat == localSeat else { return false }
            activeRollID = interactionID
        } else {
            guard acquireRoll(interactionID) else { return false }
        }
        let continuing = cupInputSource == .automaticPour
        cupPhase = continuing ? .pouring : .shaking
        cupShakeCount = continuing ? CupMotionTracker.requiredShakes : 0
        cup.setReady(false)
        return true
    }

    @discardableResult
    func beginSystemCupRoll(for id: TabletopInteraction.Identifier) -> Bool {
        guard canStartRoll, beginCupRoll(for: id) else { return false }
        cupInputSource = .system
        return true
    }

    func updateCupProgress(for interactionID: TabletopInteraction.Identifier, shakes: Int, overBoard: Bool) {
        guard ownsRoll(interactionID), cupPhase != .pouring else { return }
        cupShakeCount = shakes
        cupIsOverBoard = overBoard
        let ready = shakes >= CupMotionTracker.requiredShakes
        cupPhase = ready ? .ready : .shaking
        cup.setReady(ready)
    }

    func markCupPouring(for interactionID: TabletopInteraction.Identifier) {
        guard ownsRoll(interactionID) else { return }
        cupPhase = .pouring
    }

    func playCupDemo() {
        guard canStartRoll else { return }
        cupInputSource = .demo
        startCupInteraction()
    }

    @discardableResult
    func startHandCup(sample: CupHandSample) -> Bool {
        guard canStartRoll else { return false }
        cupInputSource = .hand
        handCupSample = sample
        return startCupInteraction()
    }

    @discardableResult
    private func startCupInteraction() -> Bool {
        guard let id = tabletopGame.startInteraction(onEquipmentID: .cupID) else {
            resetCupFeedback()
            return false
        }
        if !ownsRoll(id) { pendingCupInteractionID = id }
        return true
    }

    func interruptCupInput() {
        guard cupInputSource == .hand, cupPhase != .pouring else { return }
        if let sample = handCupSample {
            handCupSample = .init(pose: sample.pose, time: sample.time, isGripping: false, endReason: .interrupted)
        }
    }

    func releaseHandCup() {
        guard cupInputSource == .hand, cupPhase != .pouring, let sample = handCupSample else { return }
        handCupSample = .init(pose: sample.pose, time: ProcessInfo.processInfo.systemUptime,
                              isGripping: false, endReason: .released)
    }

    /// Reserve the roll across a system gesture ending. A separate programmatic
    /// interaction owns the complete pour, so releasing a pinch cannot abort it.
    @discardableResult
    func continueCupPour(after id: TabletopInteraction.Identifier, from pose: Pose3D) -> Bool {
        guard ownsRoll(id), cupShakeCount >= CupMotionTracker.requiredShakes else { return false }
        let token = UUID()
        automaticPourToken = token
        pendingAutomaticPose = pose
        activeRollID = nil
        cupInputSource = .automaticPour
        cupPhase = .pouring
        automaticPourTask = Task { @MainActor [weak self] in
            for _ in 0..<20 {
                // Let TabletopKit retire the old gesture cursor before acquiring the cup.
                do { try await Task.sleep(for: .milliseconds(16)) } catch { return }
                guard let self, !Task.isCancelled, self.automaticPourToken == token else { return }
                if let nextID = self.tabletopGame.startInteraction(onEquipmentID: .cupID) {
                    if !self.ownsRoll(nextID) { self.pendingCupInteractionID = nextID }
                    return
                }
            }
            guard let self, self.automaticPourToken == token else { return }
            self.cancelForSceneChange()
            self.handTrackingMessage = "자동 굴림을 시작하지 못했어요. 통을 다시 잡아 주세요."
        }
        return true
    }

    func consumeAutomaticPourPose() -> Pose3D? {
        let pose = pendingAutomaticPose
        pendingAutomaticPose = nil
        automaticPourToken = nil
        return pose
    }

    private func cancelAutomaticPourTask() {
        automaticPourToken = nil
        pendingAutomaticPose = nil
        automaticPourTask?.cancel()
        automaticPourTask = nil
    }

    func rememberLoadedDice(_ states: [EquipmentIdentifier: RawValueState], for id: TabletopInteraction.Identifier) {
        guard ownsRoll(id) else { return }
        loadedCupStates = states
    }

    func restoreLoadedDice() {
        for die in dice {
            guard let state = loadedCupStates[die.id] else { continue }
            tabletopGame.addAction(.moveEquipment(matching: die.id, childOf: state.parentID))
            tabletopGame.addAction(.updateEquipment(die, state: state))
        }
        if !loadedCupStates.isEmpty { tabletopGame.addAction(.updateEquipment(cup, state: cup.initialState)) }
        loadedCupStates.removeAll()
    }

    func cancelForSceneChange() {
        guard localRollGeneration != nil else { return }
        let seat = localRollSeat
        let generation = localRollGeneration
        if generation == sharedGeneration { restoreLoadedDice() }
        invalidateLocalRoll()
        if let seat, let generation {
            tabletopGame.addAction(CancelRollAction(seat: seat, generation: generation))
        }
    }

    var cupInstruction: String {
        if !isLocalTurn { return "다른 플레이어의 차례예요." }
        if isGameFinished { return "게임이 끝났습니다. New Game으로 다시 시작하세요." }
        switch cupPhase {
        case .shaking: return "통을 좌우로 흔드세요. \(cupShakeCount) / \(CupMotionTracker.requiredShakes)"
        case .ready:
            return "준비됐어요. 잠깐 멈추거나 손을 놓으면 주사위가 굴러갑니다."
        case .pouring: return "주사위가 굴러가고 있어요. 잠시 기다려 주세요."
        case .idle:
            if isRolling { return "주사위가 멈출 때까지 기다려 주세요." }
            if rollCount >= Self.maximumRollCount || rollableDice.isEmpty { return "점수판에서 기록할 항목을 선택하세요." }
            return "통을 잡아 흔들어 주사위를 섞어보세요"
        }
    }

    private func resetCupFeedback() {
        cancelAutomaticPourTask()
        cupPhase = .idle
        cupShakeCount = 0
        cupIsOverBoard = false
        cup.setReady(false)
        cup.agitation = 0
        cupInputSource = nil
        handCupSample = nil
    }


}

/// Forwards TabletopKit's state and session callbacks to the game.
private final class TableObserver: TabletopGame.Observer, TabletopGame.MultiplayerDelegate {
    weak var game: YachtGame?

    func actionIsPending(_ action: some TabletopAction, oldSnapshot: TableSnapshot, newSnapshot: TableSnapshot) {
        if NewGameAction(from: action) != nil { game?.finishRestartRequest() }
        game?.refresh(from: newSnapshot)
    }

    func actionWasConfirmed(_ action: some TabletopAction, oldSnapshot: TableSnapshot, newSnapshot: TableSnapshot) {
        if let hold = ToggleHoldAction(from: action) {
            game?.confirmedHold(hold, oldSnapshot: oldSnapshot, newSnapshot: newSnapshot)
        }
        if NewGameAction(from: action) != nil { game?.finishRestartRequest() }
        game?.refresh(from: newSnapshot)
        #if DEBUG
        if FinishRollAction(from: action) != nil, let game {
            FileHandle.standardOutput.write(Data("ROLL_CONFIRMED rolls=\(game.rollCount) dice=\(game.lastRollResults)\n".utf8))
        }
        #endif
    }

    func actionWasRolledBack(_ action: some TabletopAction, snapshot: TableSnapshot) {
        if NewGameAction(from: action) != nil { game?.finishRestartRequest() }
        if let hold = ToggleHoldAction(from: action) { game?.discardHoldChange(seat: hold.seat) }
        if let start = BeginRollAction(from: action) {
            game?.discardRollStart(seat: start.seat, generation: start.generation)
        }
        game?.refresh(from: snapshot)
    }

    func actionWasDiscarded(_ action: some TabletopAction) {
        if NewGameAction(from: action) != nil {
            game?.finishRestartRequest()
            game?.refresh()
        }
        if let hold = ToggleHoldAction(from: action) { game?.discardHoldChange(seat: hold.seat) }
        if let start = BeginRollAction(from: action) {
            game?.discardRollStart(seat: start.seat, generation: start.generation)
        }
    }

    func playerChangedSeats(_ player: Player, oldSeat: (any TableSeat)?, newSeat: (any TableSeat)?, snapshot: TableSnapshot) {
        game?.refresh(from: snapshot)
    }

    func playerJoined(_ playerID: PlayerIdentifier) {
        game?.refresh()
    }

    func didRejectPlayer(_ playerID: PlayerIdentifier, reason: any Error) {
        game?.sharePlay.reportRejectedPlayer(reason)
    }

    // After joining someone else's game, take a free seat at their table.
    func joinAccepted() {
        game?.tabletopGame.claimAnySeat()
        game?.refresh()
    }

    func multiplayerSessionFailed(reason: any Error) {
        game?.sharePlay.reportGameFailure(reason)
        game?.refresh()
    }
}
