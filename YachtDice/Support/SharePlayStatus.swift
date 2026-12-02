import Foundation
import Observation
import Combine
import GroupActivities

/// Connection feedback comes from GroupSession, never the local hot-seat count.
@MainActor @Observable
final class SharePlayStatus {
    enum Phase { case idle, starting, waiting, connected, ended, failed }

    private(set) var phase: Phase = .idle
    private(set) var participantCount = 0
    private(set) var issue: String?
    private(set) var sessionID: UUID?
    private var joined = false
    @ObservationIgnored private var session: GroupSession<YachtDiceActivity>?
    @ObservationIgnored private var subscriptions: Set<AnyCancellable> = []
    @ObservationIgnored private var requestID: UUID?
    @ObservationIgnored private var timeoutTask: Task<Void, Never>?

    var hasSession: Bool { sessionID != nil }
    var isStarting: Bool { phase == .starting }
    var title: String {
        switch phase {
        case .idle: "함께 플레이하기"
        case .starting: "연결 중…"
        case .waiting: "상대방의 참여를 기다리고 있어요"
        case .connected: "SharePlay 연결됨"
        case .ended: "SharePlay 연결이 종료됐어요"
        case .failed: "SharePlay를 연결하지 못했어요"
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
        issue = nil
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
                activationFailed("공유를 시작하지 못했어요. 상대방과 연결된 상태인지 확인하고 다시 시도해 주세요.")
            }
        } catch {
            guard requestID == request else { return }
            activationFailed(error.localizedDescription)
        }
    }

    private func activationFailed(_ reason: String) {
        requestID = nil
        timeoutTask?.cancel()
        phase = .failed
        issue = reason
    }

    private func activationTimedOut(request: UUID) {
        guard requestID == request, !hasSession else { return }
        activationFailed("연결 응답이 없어요. FaceTime 또는 근처 공유 상태를 확인하고 다시 시도해 주세요.")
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
    }

    func beginSession(id: UUID) {
        requestID = nil
        timeoutTask?.cancel()
        sessionID = id
        joined = false
        participantCount = 0
        issue = nil
        phase = .starting
    }

    func receive(_ state: GroupSession<YachtDiceActivity>.State, sessionID id: UUID) {
        guard sessionID == id else { return }
        switch state {
        case .waiting:
            joined = false
            if phase != .failed { phase = .starting }
        case .joined:
            joined = true
            if phase != .failed { phase = participantCount > 1 ? .connected : .waiting }
        case .invalidated(let reason):
            finishSession(reason: reason.localizedDescription)
        @unknown default:
            finishSession(reason: "연결 상태를 확인할 수 없어요. 다시 연결해 주세요.")
        }
    }

    func receiveParticipants(_ count: Int, sessionID id: UUID) {
        guard sessionID == id else { return }
        participantCount = max(0, count)
        if joined && phase != .failed {
            phase = count > 1 ? .connected : .waiting
        }
    }

    func reportGameFailure(_ error: any Error) {
        guard hasSession else { return }
        phase = .failed
        issue = "게임판 연결에 실패했어요. \(error.localizedDescription)"
    }

    func reportRejectedPlayer(_ error: any Error) {
        guard hasSession else { return }
        issue = "플레이어가 게임에 참여하지 못했어요. \(error.localizedDescription)"
    }

    func leave() {
        session?.leave()
        finishSession(reason: nil)
    }

    private func finishSession(reason: String?) {
        subscriptions.removeAll()
        session = nil
        sessionID = nil
        joined = false
        participantCount = 0
        phase = .ended
        issue = reason
    }
}
