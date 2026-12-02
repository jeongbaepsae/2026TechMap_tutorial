import Foundation
import Observation
import Combine
@preconcurrency import GroupActivities
internal import Spatial

/// Connection feedback comes from GroupSession, never the local hot-seat count.
@MainActor @Observable
final class SharePlayStatus {
    enum Phase { case idle, starting, waiting, connected, ended, failed }

    private(set) var phase: Phase = .idle
    private(set) var participantCount = 0
    private(set) var seatedPlayerCount = 0
    private(set) var localSeatAssigned = false
    var isGameReady: Bool {
        hasSession && joined && phase == .connected && localSeatAssigned &&
        participantCount > 1 && seatedPlayerCount >= min(participantCount, YachtCounters.seatCount)
    }
    var blocksGameInput: Bool { hasSession && !isGameReady }
    var isSynchronizing: Bool { hasSession && phase == .connected && !isGameReady }

    func updateGameReadiness(seatedPlayerCount: Int, localSeatAssigned: Bool) {
        self.seatedPlayerCount = seatedPlayerCount
        self.localSeatAssigned = localSeatAssigned
    }
    private var issueKey: String?
    var issue: String? { issueKey.map { L10n.tr($0) } }
    private(set) var participantPlacement: ParticipantPlacement?
    @ObservationIgnored private var placementTask: Task<Void, Never>?
    private(set) var sessionID: UUID?
    private var joined = false
    @ObservationIgnored var onSessionChange: (() -> Void)?
    @ObservationIgnored private var session: GroupSession<YachtDiceActivity>?
    @ObservationIgnored private var subscriptions: Set<AnyCancellable> = []
    @ObservationIgnored private var requestID: UUID?
    @ObservationIgnored private var timeoutTask: Task<Void, Never>?

    var hasSession: Bool { sessionID != nil }
    var isStarting: Bool { phase == .starting }
    var title: String {
        switch phase {
        case .idle: L10n.tr("share.idle")
        case .starting: L10n.tr("share.starting")
        case .waiting: L10n.tr("share.waiting")
        case .connected: L10n.tr(isGameReady ? "share.connected" : "share.synchronizing")
        case .ended: L10n.tr("share.ended")
        case .failed: L10n.tr("share.failed")
        }
    }

    func start(
        isEligible: Bool,
        activate: @MainActor () async throws -> Bool = { try await YachtDiceActivity().activate() }
    ) async {
        guard isEligible, !hasSession, !isStarting else { return }
        let request = UUID()
        requestID = request
        phase = .starting
        issueKey = nil
        timeoutTask?.cancel()
        timeoutTask = Task { [weak self] in
            do { try await Task.sleep(for: .seconds(20)) } catch { return }
            self?.activationTimedOut(request: request)
        }
        do {
            let activated = try await activate()
            // Session delivery can precede activate() returning. A late failure
            // must not replace the state of a successfully joined session.
            guard requestID == request else { return }
            if !activated {
                activationFailed("share.error.activation")
            }
        } catch {
            guard requestID == request else { return }
            activationFailed(errorKey(error, fallback: "share.error.activation"))
        }
    }

    private func activationFailed(_ reason: String) {
        requestID = nil
        timeoutTask?.cancel()
        phase = .failed
        issueKey = reason
    }

    private func activationTimedOut(request: UUID) {
        guard requestID == request, !hasSession else { return }
        activationFailed("share.error.timeout")
    }

    func observe(_ session: GroupSession<YachtDiceActivity>) {
        subscriptions.removeAll()
        self.session = session
        beginSession(id: session.id)
        let id = session.id
        session.$state.sink { [weak self] state in
            Task { @MainActor [weak self] in self?.receive(state, sessionID: id) }
        }.store(in: &subscriptions)
        session.$activeParticipants.sink { [weak self] participants in
            let count = participants.count
            Task { @MainActor [weak self] in self?.receiveParticipants(count, sessionID: id) }
        }.store(in: &subscriptions)
        placementTask = Task { @MainActor [weak self] in
            guard let coordinator = await session.systemCoordinator,
                  !Task.isCancelled, self?.sessionID == id else { return }
            @MainActor func receive(_ state: SystemCoordinator.ParticipantState) {
                self?.receivePlacement(participant: state.pose, assignedSeat: state.seat?.pose, sessionID: id)
            }
            receive(coordinator.localParticipantState)
            for await state in coordinator.localParticipantStates {
                guard !Task.isCancelled, self?.sessionID == id else { return }
                receive(state)
            }
        }
    }

    func receivePlacement(participant: Pose3D?, assignedSeat: Pose3D?, sessionID id: UUID) {
        guard sessionID == id else { return }
        let placement = participant.flatMap { person in assignedSeat.map { ParticipantPlacement(participant: person, assignedSeat: $0) } }
        guard placement != participantPlacement else { return }
        participantPlacement = placement
        onSessionChange?()
        #if DEBUG
        FileHandle.standardOutput.write(Data("SHAREPLAY_PARTICIPANT_PLACEMENT available=\(placement != nil)\n".utf8))
        #endif
    }

    func beginSession(id: UUID) {
        defer { onSessionChange?() }
        requestID = nil
        timeoutTask?.cancel()
        placementTask?.cancel()
        participantPlacement = nil
        sessionID = id
        joined = false
        participantCount = 0
        seatedPlayerCount = 0
        localSeatAssigned = false
        issueKey = nil
        phase = .starting
    }

    func receive(_ state: GroupSession<YachtDiceActivity>.State, sessionID id: UUID) {
        defer { onSessionChange?() }
        guard sessionID == id else { return }
        switch state {
        case .waiting:
            joined = false
            if phase != .failed { phase = .starting }
        case .joined:
            joined = true
            if phase != .failed { phase = participantCount > 1 ? .connected : .waiting }
        case .invalidated(let reason):
            finishSession(reason: errorKey(reason, fallback: "share.error.ended"))
        @unknown default:
            finishSession(reason: "share.error.unknown")
        }
    }

    func receiveParticipants(_ count: Int, sessionID id: UUID) {
        defer { onSessionChange?() }
        guard sessionID == id else { return }
        participantCount = max(0, count)
        if joined && phase != .failed {
            phase = count > 1 ? .connected : .waiting
        }
    }

    func reportGameFailure(_ error: any Error) {
        guard hasSession else { return }
        phase = .failed
        issueKey = errorKey(error, fallback: "share.error.game")
    }

    func reportRejectedPlayer(_ error: any Error) {
        guard hasSession else { return }
        issueKey = errorKey(error, fallback: "share.error.player")
    }

    // System error descriptions use the device language, which may differ from
    // the in-app choice. Show localized recovery advice and keep details in logs.
    private func errorKey(_ error: any Error, fallback: String) -> String {
        #if DEBUG
        FileHandle.standardOutput.write(Data("SHAREPLAY_ERROR \(error)\n".utf8))
        #endif
        let nsError = error as NSError
        if error is CancellationError || (nsError.domain == NSURLErrorDomain && nsError.code == NSURLErrorCancelled) {
            return "share.error.cancelled"
        }
        if nsError.domain == NSURLErrorDomain { return "share.error.network" }
        return fallback
    }

    func leave() {
        session?.leave()
        finishSession(reason: nil)
    }

    private func finishSession(reason: String?) {
        defer { onSessionChange?() }
        subscriptions.removeAll()
        session = nil
        placementTask?.cancel()
        placementTask = nil
        participantPlacement = nil
        sessionID = nil
        joined = false
        participantCount = 0
        seatedPlayerCount = 0
        localSeatAssigned = false
        phase = .ended
        issueKey = reason
    }
}
