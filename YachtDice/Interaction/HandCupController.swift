import ARKit
import Foundation
import RealityKit
import simd
internal import Spatial

/// Owns the raw-hand session only while the mixed immersive scene is visible.
@MainActor
final class HandCupController {
    private var session: ARKitSession?
    private var providerState: DataProviderState = .initialized
    private var lastAnchorUpdate: TimeInterval = 0
    private var reportedAt: [HandAnchor.Chirality: TimeInterval] = [:]
    private var handReports: [HandAnchor.Chirality: String] = [:]
    private var generation = 0
    private var selectedHand: HandAnchor.Chirality?
    private var blockedHands: Set<HandAnchor.Chirality> = []
    private var closingSince: [HandAnchor.Chirality: TimeInterval] = [:]
    private var openingSince: TimeInterval?
    private var lastGripEvidence: TimeInterval = 0
    private var lastNearCupTime: TimeInterval = 0
    private var handFromCup = matrix_identity_float4x4
    private var filteredTransform: Transform?

    func run(game: YachtGame) async {
        guard HandTrackingProvider.isSupported else {
            game.handInputIssue = "손으로 잡기는 Vision Pro에서 사용할 수 있어요."
            return
        }
        game.handInputIssue = nil
        generation += 1
        reportedAt.removeAll()
        handReports.removeAll()
        game.handInputDetails = "손 데이터 수신 대기 중"
        let runID = generation
        selectedHand = nil
        blockedHands.removeAll()
        closingSince.removeAll()
        openingSince = nil
        filteredTransform = nil
        let session = ARKitSession()
        let hands = HandTrackingProvider()
        self.session = session
        defer {
            session.stop()
            diagnostic("SESSION_ENDED cancelled=\(Task.isCancelled)")
            if generation == runID {
                self.session = nil
                selectedHand = nil
                blockedHands.removeAll()
                game.interruptCupInput()
            }
        }
        game.handTrackingMessage = "손 추적 권한을 확인하고 있어요."
        let authorization = await session.requestAuthorization(for: [.handTracking])
        guard !Task.isCancelled, generation == runID else { return }
        guard authorization[.handTracking] == .allowed else {
            diagnostic("PERMISSION_NOT_ALLOWED")
            game.handInputIssue = "손 추적 권한이 필요해요. 설정에서 이 앱의 손 추적을 허용한 뒤 손 모드에 다시 들어오세요."
            return
        }
        do {
            try await session.run([hands])
            guard !Task.isCancelled, generation == runID else { return }
            providerState = hands.state
            lastAnchorUpdate = ProcessInfo.processInfo.systemUptime
            diagnostic("SESSION_RUNNING")
            game.handTrackingMessage = "통 옆에 손을 대고 손가락으로 통을 감싸 쥐세요."
            let monitor = Task { @MainActor in await self.observeEvents(session, game: game, runID: runID) }
            let watchdog = Task { @MainActor in
                while !Task.isCancelled && self.generation == runID {
                    do { try await Task.sleep(for: .seconds(1)) } catch { return }
                    guard !Task.isCancelled, self.generation == runID else { return }
                    if self.providerState == .running && ProcessInfo.processInfo.systemUptime - self.lastAnchorUpdate > 2 {
                        game.handTrackingMessage = "손 데이터가 들어오지 않아요. 손이 기기 앞쪽에 보이도록 해주세요."
                        game.handInputDetails = "세션 실행 중 · 손 데이터 수신 대기"
                        self.diagnostic("NO_ANCHOR_UPDATES")
                    }
                }
            }
            defer { monitor.cancel(); watchdog.cancel() }
            for await update in hands.anchorUpdates {
                guard !Task.isCancelled, generation == runID else { break }
                consume(update.anchor, game: game)
            }
        } catch {
            guard !Task.isCancelled, generation == runID else { return }
            diagnostic("SESSION_ERROR \(error.localizedDescription)")
            game.handInputIssue = "손 추적을 시작하지 못했어요. 손 모드를 닫았다가 다시 열어 주세요."
        }
    }

    private func observeEvents(_ session: ARKitSession, game: YachtGame, runID: Int) async {
        for await event in session.events {
            guard !Task.isCancelled, generation == runID else { break }
            switch event {
            case .authorizationChanged(type: .handTracking, status: let status) where status != .allowed:
                game.handInputIssue = "손 추적 권한이 꺼졌어요. 권한을 허용한 뒤 다시 시작하세요."
                game.interruptCupInput()
                session.stop()
                return
            case .dataProviderStateChanged(_, let state, let error):
                providerState = state
                diagnostic("PROVIDER state=\(state) error=\(String(describing: error))")
                if error != nil || state == .stopped {
                    game.handInputIssue = "손 추적이 중지됐어요. 손 모드를 닫았다가 다시 열어 주세요."
                    game.interruptCupInput()
                    return
                }
                if state == .paused {
                    game.handTrackingMessage = "시스템이 손 추적을 일시 정지했어요. 재개를 기다리고 있어요."
                    game.interruptCupInput()
                } else if state == .running {
                    lastAnchorUpdate = ProcessInfo.processInfo.systemUptime
                    game.handTrackingMessage = "손 추적이 실행 중이에요. 통을 감싸 쥐세요."
                }
            default: break
            }
        }
    }

    func stop(game: YachtGame) {
        generation += 1
        diagnostic("STOP_REQUESTED spaceClosed")
        session?.stop()
        session = nil
        selectedHand = nil
        blockedHands.removeAll()
        closingSince.removeAll()
        openingSince = nil
        filteredTransform = nil
        game.interruptCupInput()
    }

    private func consume(_ anchor: HandAnchor, game: YachtGame) {
        let now = ProcessInfo.processInfo.systemUptime
        let side = anchor.chirality
        lastAnchorUpdate = now
        // Never reuse another hand's pose or fabricate stillness from missing tracking.
        guard anchor.isTracked, let skeleton = anchor.handSkeleton else {
            closingSince[side] = nil
            report(side: side, now: now, game: game, detail: "손 전체 추적 안 됨", code: "anchor=untracked")
            return
        }
        let names: [[HandSkeleton.JointName]] = [
            [.indexFingerKnuckle, .indexFingerIntermediateBase, .indexFingerIntermediateTip, .indexFingerTip],
            [.middleFingerKnuckle, .middleFingerIntermediateBase, .middleFingerIntermediateTip, .middleFingerTip],
            [.ringFingerKnuckle, .ringFingerIntermediateBase, .ringFingerIntermediateTip, .ringFingerTip],
            [.littleFingerKnuckle, .littleFingerIntermediateBase, .littleFingerIntermediateTip, .littleFingerTip]
        ]
        // Joint.isTracked intentionally does NOT gate custom gestures: ARKit
        // supplies estimated poses for occluded fingers. Validate geometry below.
        guard let worldFromGame = game.root.transformMatrix(relativeTo: .immersiveSpace) else {
            report(side: side, now: now, game: game, detail: "판 좌표 연결 대기", code: "coordinates=missing")
            game.handTrackingMessage = "판과 손의 위치를 연결하고 있어요. 잠시 기다려 주세요."
            return
        }
        let gameFromHand = HandCupCoordinates.gameFromHand(worldFromGame: worldFromGame, worldFromHand: anchor.originFromAnchorTransform)
        func position(_ name: HandSkeleton.JointName) -> SIMD3<Float> {
            let p = skeleton.joint(name).anchorFromJointTransform.columns.3
            return [p.x, p.y, p.z]
        }
        let grasp = HandGrasp(fingers: names.map {
            .init(knuckle: position($0[0]), middle: position($0[1]), distal: position($0[2]), tip: position($0[3]),
                  palmForward: position($0[0]) - position(.wrist),
                  isTracked: skeleton.joint($0[0]).isTracked && skeleton.joint($0[3]).isTracked)
        }, thumbTip: position(.thumbTip))
        let palm = (position(.wrist) + position(.middleFingerKnuckle)) / 2
        let gameFromCup = game.cup.entity.transformMatrix(relativeTo: game.root)
        let inCup = gameFromCup.inverse * gameFromHand * SIMD4(palm, 1)
        let palmInCup = SIMD3<Float>(inCup.x, inCup.y, inCup.z)
        guard palmInCup.x.isFinite, palmInCup.y.isFinite, palmInCup.z.isFinite else {
            report(side: side, now: now, game: game, detail: "손 위치 확인 대기", code: "pose=invalid")
            return
        }
        let distance = simd_distance(palmInCup, [0, DiceCup.height / 2, 0])
        let nearCup = HandGrasp.isNearCup(palmInCup: palmInCup)
        report(side: side, now: now, game: game,
               detail: "통까지 \(Int(distance * 100))cm · 감싸기 \(grasp.wrappedFingerCount)/3",
               code: "anchor=tracked joints=\(grasp.fingers.filter(\.isTracked).count)/4 valid=\(grasp.fingers.filter(\.hasValidGeometry).count)/4 wrap=\(grasp.wrappedFingerCount) near=\(nearCup) distanceCM=\(Int(distance * 100)) canRoll=\(game.canStartRoll)")
        if selectedHand != nil && game.cupInputSource != .hand {
            selectedHand = nil
            openingSince = nil
            filteredTransform = nil
        }
        if let selectedHand {
            guard selectedHand == side, game.cupPhase != .pouring else { return }
            // Once armed, a slightly relaxed grip is still a hold. A positively
            // recognized open hand is a release, not a tracking interruption.
            let relaxedReadyGrip = game.cupPhase == .ready && !grasp.isOpen &&
                grasp.fingers.filter(\.hasValidGeometry).count >= 2
            let confirmsHold = grasp.isClosed || relaxedReadyGrip
            if confirmsHold { lastGripEvidence = now }
            if now - lastGripEvidence > 0.4 {
                game.interruptCupInput()
                self.selectedHand = nil
                return
            }
            if grasp.isOpen {
                if openingSince == nil { openingSince = now }
                if now - (openingSince ?? now) > 0.15 {
                    game.releaseHandCup()
                    self.selectedHand = nil
                    return
                }
            } else { openingSince = nil }
            let localMatrix = gameFromHand * handFromCup
            var target = Transform(matrix: localMatrix)
            if let previous = filteredTransform {
                target.translation = simd_mix(previous.translation, target.translation, SIMD3(repeating: 0.45))
                target.rotation = simd_slerp(previous.rotation, target.rotation, 0.45)
            }
            filteredTransform = target
            game.handCupSample = .init(pose: Self.pose(target), time: now, isGripping: true, isGripConfirmed: confirmsHold)
            return
        }
        if grasp.isOpen { blockedHands.remove(side); closingSince[side] = nil }
        guard game.canStartRoll, !blockedHands.contains(side) else {
            closingSince[side] = nil
            return
        }
        guard nearCup else {
            closingSince[side] = nil
            if now - lastNearCupTime > 0.3 {
                game.handTrackingMessage = "손이 보여요. 손바닥을 통 옆으로 가까이 가져오세요."
            }
            return
        }
        lastNearCupTime = now
        guard grasp.isClosed else {
            closingSince[side] = nil
            game.handTrackingMessage = "통에 닿았어요. 중지·약지로 통을 감싸듯 굽혀 주세요."
            return
        }
        if closingSince[side] == nil { closingSince[side] = now }
        guard now - (closingSince[side] ?? now) >= 0.10 else { return }
        handFromCup = gameFromHand.inverse * gameFromCup
        let local = Transform(matrix: gameFromCup)
        guard game.startHandCup(sample: .init(pose: Self.pose(local), time: now, isGripping: true)) else { return }
        selectedHand = side
        diagnostic("GRABBED \(side)")
        filteredTransform = local
        openingSince = nil
        blockedHands.insert(side)
        lastGripEvidence = now
        closingSince.removeAll()
        game.handTrackingMessage = "통을 잡았어요. 좌우로 흔든 뒤 잠깐 멈추세요."
    }

    private func report(side: HandAnchor.Chirality, now: TimeInterval, game: YachtGame, detail: String, code: String) {
        guard now - (reportedAt[side] ?? -.infinity) >= 1 else { return }
        reportedAt[side] = now
        handReports[side] = detail
        let left = handReports[.left] ?? "수신 대기"
        let right = handReports[.right] ?? "수신 대기"
        game.handInputDetails = "왼손: \(left)\n오른손: \(right)"
        diagnostic("SAMPLE hand=\(side) \(code)")
    }

    private func diagnostic(_ message: String) {
        #if DEBUG
        FileHandle.standardOutput.write(Data("HAND_INPUT_\(message)\n".utf8))
        #endif
    }

    private static func pose(_ transform: Transform) -> Pose3D {
        Pose3D(position: SIMD3<Double>(transform.translation), rotation: simd_quatd(vector: SIMD4<Double>(transform.rotation.vector)))
    }
}
