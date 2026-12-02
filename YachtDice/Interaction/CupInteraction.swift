import Foundation
import RealityKit
import TabletopKit
internal import Spatial
import simd

final class CupInteraction: TabletopInteraction.Delegate {
    private let game: YachtGame
    private var dice: [Die] = []
    private var startingStates: [EquipmentIdentifier: RawValueState] = [:]
    private var motion = CupMotionTracker()
    private var startedAt = ProcessInfo.processInfo.systemUptime
    private var pourStartedAt: TimeInterval?
    private var pourOrigin: Pose3D?
    private var receivedOutcomes: Set<EquipmentIdentifier> = []
    private var didToss = false
    private var requestedEnd = false
    private var isDemo = false
    private var isSystemInput = false
    private var isAutomaticPour = false
    private var lastPose = Pose3D.identity
    private var lastProgressLog: TimeInterval = -.infinity
    private var lastSampleTime: TimeInterval = -.infinity
    private var lastPosition: SIMD3<Float>?

    init(game: YachtGame) { self.game = game }

    private var configuration: TabletopInteraction.Configuration {
        .init(allowedDestinations: .restricted([.tableID]), hoverAlignment: .disabled)
    }

    // Raw-hand grasp remains available; system pinch is a permission-free fallback.
    func shouldAcceptDirectInteraction(initialValue: TabletopInteraction.Value, handoffValue: TabletopInteraction.Value?) -> TabletopInteraction.NewDirectInteractionIntent {
        guard game.canStartRoll else { return .reject }
        return .accept(configuration: configuration,
                       constants: .init(pickupBehavior: .init(deadZone: .disabled, collisionResolution: .disabled)))
    }

    func shouldAcceptIndirectInteraction(initialValue: TabletopInteraction.Value, handoffValue: TabletopInteraction.Value?) -> TabletopInteraction.NewIndirectInteractionIntent {
        guard game.canStartRoll else { return .reject }
        return .accept(configuration: configuration, constants: .init(rotationAlignment: .alignToInputDevice))
    }

    func update(interaction: TabletopInteraction) {
        let now = ProcessInfo.processInfo.systemUptime
        switch interaction.value.phase {
        case .started:
            isAutomaticPour = game.cupInputSource == .automaticPour
            let accepted: Bool
            if case .programmatic = interaction.value.constants {
                accepted = game.cupInputSource != nil && game.beginCupRoll(for: interaction.value.id)
            } else {
                isSystemInput = true
                accepted = game.beginSystemCupRoll(for: interaction.value.id)
            }
            guard accepted else { interaction.cancel(); return }
            isDemo = game.cupInputSource == .demo
            #if DEBUG
            // Exercises the real end/start handoff without synthesizing private system gestures.
            if isDemo && ProcessInfo.processInfo.arguments.contains("--cup-handoff-demo") { isSystemInput = true }
            #endif
            startedAt = now
            log("STARTED")
            dice = game.rollableDice
            interaction.setConfiguration(configuration)
            if isAutomaticPour {
                guard let origin = game.consumeAutomaticPourPose() else { interaction.cancel(); return }
                pourOrigin = origin
                pourStartedAt = now
                interaction.setPose(origin)
                game.markCupPouring(for: interaction.value.id)
                log("RESUMED_AUTOMATIC_POUR")
                return
            }
            game.tabletopGame.withCurrentSnapshot { snapshot in
                startingStates = Dictionary(uniqueKeysWithValues: dice.map { ($0.id, snapshot.state(for: $0)) })
            }
            game.rememberLoadedDice(startingStates, for: interaction.value.id)
            game.prepareCupLoading(dice)
            for die in dice { interaction.addAction(.moveEquipment(matching: die.id, childOf: .cupID)) }
            // One clatter as the dice enter; automatic-pour handoff does not reload them.
            game.cup.playRattle()

        case .update:
            guard game.ownsRoll(interaction.value.id) else { return }
            if let pourOrigin, let pourStartedAt {
                let elapsed = now - pourStartedAt
                // The app tips the cup toward the felt after the hand stops; no wrist tilt is required.
                let pose = Self.pourPose(from: pourOrigin, elapsed: elapsed)
                interaction.setPose(pose)
                game.cup.agitation = 0
                if elapsed >= 0.55 && !didToss {
                    didToss = true
                    log("POUR shakes=\(game.cupShakeCount)")
                    game.cup.playRattle()
                    for die in dice {
                        interaction.toss(equipmentID: die.id, as: die.tossableRepresentation,
                            linearVelocity: Vector3D(x: Double.random(in: -0.05...0.05), y: -0.12, z: -0.08),
                            angularVelocity: Vector3D(x: Double.random(in: -12...12), y: Double.random(in: -12...12), z: Double.random(in: -12...12)))
                    }
                }
                // Ending the programmatic interaction starts its queued toss simulation.
                // Results arrive in onTossStart before the final ended callback.
                if !requestedEnd && elapsed >= 0.55 && didToss {
                    requestedEnd = true
                    interaction.end()
                }
                return
            }

            let pose: Pose3D
            let sampleTime: TimeInterval
            if isDemo {
                pose = Self.demoPose(elapsed: now - startedAt, dock: game.cupDock.pose)
                sampleTime = now
                if now - startedAt > 7 { interaction.cancel(); return }
            } else if isSystemInput {
                if interaction.value.gesture?.phase == .ended {
                    if motion.release() {
                        beginPour(interaction: interaction, from: lastPose, now: now)
                    } else {
                        log("CANCEL_REASON released_before_ready shakes=\(motion.shakeCount)")
                        interaction.cancel()
                    }
                    return
                }
                if interaction.value.gesture?.phase == .cancelled { interaction.cancel(); return }
                pose = interaction.value.pose
                sampleTime = now
            } else {
                guard let sample = game.handCupSample else {
                    log("CANCEL_REASON missing_hand_sample")
                    interaction.cancel(); return
                }
                if sample.endReason == .released {
                    if motion.release() {
                        beginPour(interaction: interaction, from: sample.pose, now: now)
                    } else {
                        log("CANCEL_REASON released_before_ready shakes=\(motion.shakeCount)")
                        interaction.cancel()
                    }
                    return
                }
                guard sample.isGripping, now - sample.time < 0.6 else {
                    log("CANCEL_REASON hand_interrupted_or_stale shakes=\(motion.shakeCount)")
                    game.handTrackingMessage = "손 추적이 끊겨 통을 돌려놓았어요. 손을 펴고 다시 잡으세요."
                    interaction.cancel(); return
                }
                // Brief tracking gaps freeze the cup; stale samples never count as rest.
                guard now - sample.time < 0.15 else { motion.suspendRestDetection(); return }
                pose = sample.pose
                sampleTime = sample.time
            }
            lastPose = pose
            interaction.setPose(pose)
            // Repeated render frames must not count as fresh still-hand samples.
            guard sampleTime > lastSampleTime else { return }
            let position = SIMD3<Float>(Float(pose.position.x), Float(pose.position.y), Float(pose.position.z))
            if let lastPosition {
                let speed = simd_distance(lastPosition, position) / Float(max(0.001, sampleTime - lastSampleTime))
                game.cup.agitation = min(1, speed / 0.35)
            }
            lastPosition = position
            lastSampleTime = sampleTime
            game.cup.motionTime = sampleTime
            if !isDemo && !isSystemInput && game.handCupSample?.isGripConfirmed != true {
                motion.suspendRestDetection()
                return
            }
            let result = motion.sample(position: position, time: sampleTime)
            game.updateCupProgress(for: interaction.value.id, shakes: motion.shakeCount, overBoard: true)
            if result.didShake {
                game.cup.playRattle()
                log("SHAKE count=\(motion.shakeCount)")
                if motion.isReady { log("READY") }
            }
            if now - lastProgressLog >= 1 {
                lastProgressLog = now
                log("PROGRESS shakes=\(motion.shakeCount) ready=\(motion.isReady)")
            }
            if result.shouldPour {
                beginPour(interaction: interaction, from: pose, now: now)
                #if DEBUG
                if isDemo {
                    for die in dice {
                        let p = die.entity.position(relativeTo: game.cup.entity)
                        log("INTERIOR \(die.id.rawValue) \(p)")
                    }
                }
                #endif
            }

        case .ended:
            guard game.ownsRoll(interaction.value.id) else { return }
            if didToss && receivedOutcomes.count == dice.count {
                game.finishRoll(for: interaction.value.id)
                log("FINISHED completion=submitted")
            } else if isSystemInput && motion.release() {
                // The final gesture callback can skip an ended-gesture update.
                _ = game.continueCupPour(after: interaction.value.id, from: lastPose)
                log("HANDOFF_AT_GESTURE_END")
            } else {
                log("END_WITHOUT_ROLL shakes=\(motion.shakeCount) outcomes=\(receivedOutcomes.count)")
                restoreAndCancel(id: interaction.value.id)
            }

        case .cancelled:
            log("CANCELLED")
            restoreAndCancel(id: interaction.value.id)
        default: break
        }
    }

    private func beginPour(interaction: TabletopInteraction, from pose: Pose3D, now: TimeInterval) {
        if isSystemInput {
            guard game.continueCupPour(after: interaction.value.id, from: pose) else { return }
            log("HANDOFF_TO_AUTOMATIC_POUR")
            interaction.end()
        } else {
            pourOrigin = pose
            pourStartedAt = now
            game.markCupPouring(for: interaction.value.id)
            log("POUR_ARMED")
        }
    }

    private func restoreAndCancel(id: TabletopInteraction.Identifier) {
        // Restart/another interaction may already own the game; never restore stale state.
        guard game.ownsRoll(id) else { game.cancelRoll(for: id); return }
        game.cancelRoll(for: id)
    }

    func onTossStart(interaction: TabletopInteraction, outcomes: [TabletopInteraction.TossOutcome]) {
        guard game.ownsRoll(interaction.value.id), didToss else { return }
        for outcome in outcomes {
            guard let die = dice.first(where: { $0.id == outcome.id }) else { continue }
            let face = outcome.tossableRepresentation.face(for: outcome.restingOrientation)
            interaction.addAction(.updateEquipment(die, rawValue: face.rawValue, pose: outcome.pose))
            interaction.addAction(.moveEquipment(matching: die.id, childOf: .tableID))
            receivedOutcomes.insert(die.id)
        }
        interaction.addAction(.updateEquipment(game.cup, pose: game.cupDock.pose))
        log("OUTCOMES received=\(receivedOutcomes.count)/\(dice.count)")
    }

    /// A straight, upright shake followed by rest exercises the same detector as hand input.
    static func demoPose(elapsed: TimeInterval, dock: TableVisualState.Pose2D = DiceCup.dock) -> Pose3D {
        let position: SIMD3<Double>
        if elapsed < 0.45 {
            let t = max(0, elapsed / 0.45)
            position = [dock.position.x * (1 - t), 0.18 * t, dock.position.z * (1 - t)]
        } else if elapsed < 2.25 {
            let t = elapsed - 0.45
            position = [sin(t * 14) * 0.075, 0.18 + sin(t * 14) * 0.015, 0]
        } else { position = [0, 0.18, 0] }
        return Pose3D(position: position, rotation: simd_quatd(angle: 0, axis: [0, 1, 0]))
    }

    static func pourPose(from origin: Pose3D, elapsed: TimeInterval) -> Pose3D {
        let t = min(1, max(0, elapsed / 0.5))
        let smooth = t * t * (3 - 2 * t)
        let target: SIMD3<Double> = [0, 0.13, 0.05]
        let from = SIMD3<Double>(origin.position.x, origin.position.y, origin.position.z)
        return Pose3D(position: from + (target - from) * smooth,
                      rotation: simd_slerp(origin.rotation.quaternion, simd_quatd(angle: -.pi * 0.72, axis: [1, 0, 0]), smooth))
    }

    private func log(_ text: String) {
        #if DEBUG
        let source = isDemo ? "DEMO" : (isAutomaticPour ? "AUTO" : (isSystemInput ? "PINCH" : "GRASP"))
        FileHandle.standardOutput.write(Data("CUP_\(source)_\(text)\n".utf8))
        #endif
    }
}

struct RejectedInteraction: TabletopInteraction.Delegate {
    func shouldAcceptDirectInteraction(initialValue: TabletopInteraction.Value, handoffValue: TabletopInteraction.Value?) -> TabletopInteraction.NewDirectInteractionIntent { .reject }
    func shouldAcceptIndirectInteraction(initialValue: TabletopInteraction.Value, handoffValue: TabletopInteraction.Value?) -> TabletopInteraction.NewIndirectInteractionIntent { .reject }

    func update(interaction: TabletopInteraction) {
        if interaction.value.phase == .started { interaction.cancel() }
    }
}
