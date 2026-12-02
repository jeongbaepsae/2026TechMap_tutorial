import XCTest
import TabletopKit
import simd
import Spatial
@testable import YachtDice

/// Two independent TabletopKit games exchange actual protocol messages in memory.
/// This exercises snapshot/history replay; it is not a FaceTime/device test.
@MainActor
final class SharePlayNetworkTests: XCTestCase {
    private final class Transport: TabletopNetworkSessionCoordinator {
        struct Peer: Hashable, Identifiable { let id: UUID }
        let peer: Peer
        var session: TabletopNetworkSession<Transport>?
        weak var other: Transport?
        var inbox: [(Data, Peer, Bool)] = []
        init(id: UUID) { peer = Peer(id: id) }
        func coordinateWithSession(_ session: TabletopNetworkSession<Transport>) { self.session = session }
        func sendMessage(_ message: Data, to peers: Set<Peer>, completion: @escaping (TabletopSendMessageResult) -> Void) {
            if let other, peers.contains(other.peer) { other.inbox.append((message, peer, false)) }
            completion(.success)
        }
        func sendMessageUnreliably(_ message: Data, to peers: Set<Peer>, completion: @escaping (TabletopSendMessageResult) -> Void) {
            if let other, peers.contains(other.peer) { other.inbox.append((message, peer, true)) }
            completion(.success)
        }
        func peerJoinedGame(_ peerID: UUID) {}
        func peerLeftGame(_ peerID: UUID) {}
        func deliver() {
            let messages = inbox
            inbox.removeAll()
            for (data, sender, unreliable) in messages {
                if unreliable { session?.processIncomingUnreliableMessage(data, from: sender) }
                else { session?.processIncomingMessage(data, from: sender) }
            }
        }
    }

    func testJoiningReplaysRecoveryAndSynchronizesSeatsScoresAndTurns() async throws {
        let host = makeReadyGame()
        let guest = makeReadyGame()
        // Both start with their own solo history, including RecoverTurnAction.
        XCTAssertEqual(host.localSeat, 0)
        XCTAssertEqual(guest.localSeat, 0)
        for game in [host, guest] {
            let id = UUID()
            game.sharePlay.beginSession(id: id)
            game.sharePlay.receive(.joined, sessionID: id)
            game.sharePlay.receiveParticipants(2, sessionID: id)
            XCTAssertTrue(game.isMultiplayer)
            XCTAssertFalse(game.canStartRoll)
        }
        let a = Transport(id: host.tabletopGame.localPlayer.id.uuid)
        let b = Transport(id: guest.tabletopGame.localPlayer.id.uuid)
        a.other = b; b.other = a
        host.tabletopGame.attachNetworkCoordinator(a)
        guest.tabletopGame.attachNetworkCoordinator(b)
        defer {
            host.tabletopGame.detachNetworkCoordinator()
            guest.tabletopGame.detachNetworkCoordinator()
        }
        let hostSession = try XCTUnwrap(a.session)
        let guestSession = try XCTUnwrap(b.session)
        hostSession.addPeer(b.peer)
        guestSession.addPeer(a.peer)
        hostSession.start()
        guestSession.join()

        func advance(until condition: () -> Bool) async -> Bool {
            for _ in 0..<600 {
                a.deliver(); b.deliver()
                host.tabletopGame.update(deltaTime: 1.0 / 60)
                guest.tabletopGame.update(deltaTime: 1.0 / 60)
                host.refresh(); guest.refresh()
                if condition() { return true }
                try? await Task.sleep(for: .milliseconds(5))
            }
            return false
        }
        let joined = await advance { host.occupiedSeats.count == 2 && guest.occupiedSeats.count == 2 && host.localSeat != guest.localSeat && host.sharePlay.isGameReady && guest.sharePlay.isGameReady }
        XCTAssertTrue(joined, "host=\(host.occupiedSeats)/\(String(describing: host.localSeat)), guest=\(guest.occupiedSeats)/\(String(describing: guest.localSeat))")
        guard joined else { return }
        XCTAssertEqual(host.turnSeat, guest.turnSeat)
        XCTAssertEqual(host.sharePlay.title, L10n.tr("share.connected"))
        XCTAssertEqual(guest.sharePlay.title, L10n.tr("share.connected"))
        let active = host.isLocalTurn ? host : guest
        let waiting = host.isLocalTurn ? guest : host
        XCTAssertTrue(active.canStartRoll)
        XCTAssertFalse(waiting.canStartRoll)
        var assignedPose = Pose3D.identity
        waiting.tabletopGame.withCurrentSnapshot { snapshot in
            let pose = snapshot.seat(of: PlayerSeat.self, for: waiting.tabletopGame.localPlayer)!.1.pose
            assignedPose = Pose3D(position: [pose.position.x, 0, pose.position.z],
                                  rotation: simd_quatd(angle: pose.rotation.radians, axis: [0, 1, 0]))
        }
        waiting.sharePlay.receivePlacement(
            participant: Pose3D(position: [0, 0, -0.6], rotation: simd_quatd(angle: .pi, axis: [0, 1, 0])),
            assignedSeat: assignedPose, sessionID: waiting.sharePlay.sessionID!)
        XCTAssertEqual(active.cupDock.headingDegrees, 0, "A waiting player's placement must not move the active cup")
        let seat = try XCTUnwrap(active.localSeat)
        XCTAssertTrue(active.beginCupRoll(for: .init(800)))
        let locked = await advance { host.sharedRollingSeat == seat && guest.sharedRollingSeat == seat }
        XCTAssertTrue(locked)
        active.finishRoll(for: .init(800))
        let rolled = await advance { host.rollCount == 1 && guest.rollCount == 1 && active.canCommitScore }
        XCTAssertTrue(rolled)
        XCTAssertEqual(host.lastRollResults, guest.lastRollResults)
        XCTAssertTrue(active.commitScore(for: .choice))
        let passedTurn = await advance { waiting.isLocalTurn && waiting.canStartRoll && host.scoreSheet(forSeat: seat).entries.count == 1 && guest.scoreSheet(forSeat: seat).entries.count == 1 }
        XCTAssertTrue(passedTurn)
        XCTAssertEqual(host.turnSeat, guest.turnSeat)
        let dockSynced = await advance { host.cupDock.headingDegrees == 180 && guest.cupDock.headingDegrees == 180 }
        XCTAssertTrue(dockSynced)
        XCTAssertEqual(host.cupDock, guest.cupDock)
        XCTAssertEqual(host.cupDock.side, waiting.cupSide)
        XCTAssertEqual(host.scoreSheet(forSeat: seat).totalScore, guest.scoreSheet(forSeat: seat).totalScore)
    }
}
