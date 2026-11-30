/*
See the LICENSE.txt file for this sample’s licensing information.

Abstract:
A container that coordinates the tabletop, turn state, and Yacht scoring.
*/
import SwiftUI
import RealityKit
import TabletopKit
internal import Spatial

@Observable
final class YachtGame {
    static let maximumRollCount = 3

    let tabletopGame: TabletopGame
    let root = Entity()
    let dice: [Die]
    let cup: DiceCup
    let holdRack: HoldRack
    private var unheldPoses: [EquipmentIdentifier: TableVisualState.Pose2D] = [:]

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

    private(set) var scoreSheet = YachtScoreSheet()
    private(set) var lastRollResults: [Int] = []
    private(set) var heldDieIDs: Set<EquipmentIdentifier> = []
    private(set) var rollCount = 0

    private var activeRollID: TabletopInteraction.Identifier?
    private var isResetting = false

    var isRolling: Bool {
        activeRollID != nil || isResetting || pendingCupInteractionID != nil || pendingAutomaticPose != nil
    }

    @MainActor
    init() {
        root.name = "Yacht game root"

        let tabletop = RoundTabletop()
        let createdDice = (1...5).map { cubeDie(index: $0) }
        dice = createdDice
        cup = DiceCup()
        holdRack = HoldRack()

        var setup = TableSetup(tabletop: tabletop)
        setup.add(
            seat: PlayerSeat(
                index: 0,
                position: .init(x: 0, z: 0.5),
                rotation: .init(degrees: 0)
            )
        )

        for die in createdDice {
            setup.add(equipment: die)
        }
        setup.add(equipment: cup)
        setup.add(equipment: holdRack)

        tabletopGame = TabletopGame(tableSetup: setup)
        tabletopGame.claimAnySeat()
    }

    var lastRollScore: Int {
        lastRollResults.reduce(0, +)
    }

    var hasRolled: Bool {
        lastRollResults.count == dice.count
    }

    var rollableDice: [Die] {
        dice.filter { !heldDieIDs.contains($0.id) }
    }

    var heldDieIndices: Set<Int> {
        Set(
            dice.indices.filter { index in
                heldDieIDs.contains(dice[index].id)
            }
        )
    }

    var canStartRoll: Bool {
        !isRolling &&
        !isGameFinished &&
        rollCount < Self.maximumRollCount &&
        !rollableDice.isEmpty
    }

    var canToggleHold: Bool {
        hasRolled &&
        !isRolling &&
        !isGameFinished &&
        rollCount < Self.maximumRollCount
    }

    var canCommitScore: Bool {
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
        scoreSheet.isComplete
    }

    func isHeld(_ die: Die) -> Bool {
        heldDieIDs.contains(die.id)
    }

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
              dice.indices.contains(index) else {
            return
        }

        let die = dice[index]
        let shouldHold = !isHeld(die)

        if shouldHold {
            tabletopGame.withCurrentSnapshot { snapshot in
                unheldPoses[die.id] = snapshot.state(for: die).pose
            }
            heldDieIDs.insert(die.id)
            tabletopGame.addAction(.moveEquipment(matching: die.id, childOf: .holdRackID))
        } else {
            releaseHeldDie(die)
            heldDieIDs.remove(die.id)
        }

        // The physical pocket communicates holding; retain the delivered white/pip colors.
        die.setHeldAppearance(false)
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

    func updateDiceResults() {
        tabletopGame.withCurrentSnapshot { snapshot in
            lastRollResults = dice.map { die in
                die.calculateScore(for: snapshot.state(for: die))
            }
        }
    }

    @discardableResult
    func beginRoll(
        for interactionID: TabletopInteraction.Identifier,
        controlling die: Die
    ) -> Bool {
        guard canStartRoll, !isHeld(die) else {
            return false
        }

        activeRollID = interactionID
        return true
    }

    func ownsRoll(_ interactionID: TabletopInteraction.Identifier) -> Bool {
        !isResetting && activeRollID == interactionID
    }

    func cancelRoll(for interactionID: TabletopInteraction.Identifier) {
        if pendingCupInteractionID == interactionID { pendingCupInteractionID = nil }
        guard ownsRoll(interactionID) else { return }
        restoreLoadedDice()
        activeRollID = nil
        resetCupFeedback()
    }

    func finishRoll(for interactionID: TabletopInteraction.Identifier) {
        guard ownsRoll(interactionID) else { return }

        updateDiceResults()
        rollCount += 1
        loadedCupStates.removeAll()
        activeRollID = nil
        resetCupFeedback()
    }

    func startNewGame() {
        guard !isResetting else { return }
        isResetting = true
        defer { isResetting = false }

        // Invalidate ownership before cancellation can deliver callbacks.
        cancelAutomaticPourTask()
        activeRollID = nil
        pendingCupInteractionID = nil
        loadedCupStates.removeAll()
        tabletopGame.cancelAllInteractions()

        // Restore both the table hierarchy and the original die poses/faces.
        for die in dice {
            tabletopGame.addAction(.moveEquipment(matching: die.id, childOf: .tableID))
            tabletopGame.addAction(.updateEquipment(die, state: die.initialState))
        }
        tabletopGame.addAction(.updateEquipment(cup, state: cup.initialState))

        // Do not restore pre-hold poses after resetting dice to their initial state.
        unheldPoses.removeAll()
        heldDieIDs.removeAll()
        scoreSheet.reset()
        resetTurnState()
    }

    @discardableResult
    func commitScore(for category: YachtCategory) -> Bool {
        guard canCommitScore else {
            return false
        }

        let score = scoreCalculator.score(
            dice: lastRollResults,
            category: category
        )

        guard scoreSheet.record(
            category: category,
            score: score,
            dice: lastRollResults
        ) else {
            return false
        }

        if isGameFinished {
            clearHeldDice()
        } else {
            resetTurnState()
        }

        return true
    }

    private func resetTurnState() {
        rollCount = 0
        clearHeldDice()
        activeRollID = nil
        lastRollResults = []
        resetCupFeedback()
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
              !isGameFinished, rollCount < Self.maximumRollCount,
              !rollableDice.isEmpty else { return false }
        pendingCupInteractionID = nil
        activeRollID = interactionID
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
            self.restoreLoadedDice()
            self.resetCupFeedback()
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
        // Explicitly restore before invalidating ownership: cancellation may arrive later.
        let states = loadedCupStates
        cancelAutomaticPourTask()
        tabletopGame.cancelAllInteractions()
        loadedCupStates = states
        restoreLoadedDice()
        activeRollID = nil
        pendingCupInteractionID = nil
        resetCupFeedback()
    }

    var cupInstruction: String {
        if isGameFinished { return "게임이 끝났습니다. New Game으로 다시 시작하세요." }
        switch cupPhase {
        case .shaking: return "통을 좌우로 흔드세요. \(cupShakeCount) / \(CupMotionTracker.requiredShakes)"
        case .ready:
            return "준비됐어요. 잠깐 멈추거나 손을 놓으면 주사위가 굴러갑니다."
        case .pouring: return "주사위가 굴러가고 있어요. 잠시 기다려 주세요."
        case .idle:
            if isRolling { return "주사위가 멈출 때까지 기다려 주세요." }
            if rollCount >= Self.maximumRollCount || rollableDice.isEmpty { return "점수판에서 기록할 항목을 선택하세요." }
            return "통을 잡으면 보관하지 않은 주사위가 통에 담깁니다."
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

    private func releaseHeldDie(_ die: Die) {
        let pose = unheldPoses.removeValue(forKey: die.id) ?? die.initialState.pose
        tabletopGame.addAction(.moveEquipment(matching: die.id, childOf: .tableID))
        tabletopGame.addAction(.updateEquipment(die, pose: pose))
    }

    private func clearHeldDice() {
        for die in dice {
            if heldDieIDs.contains(die.id) { releaseHeldDie(die) }
            die.setHeldAppearance(false)
        }
        unheldPoses.removeAll()
        heldDieIDs.removeAll()
    }
}
