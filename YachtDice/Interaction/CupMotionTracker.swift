import Foundation
import simd

/// Filters small hand jitter and requires real back-and-forth strokes before pouring.
struct CupMotionTracker {
    static let requiredShakes = 3
    static let minimumStroke: Float = 0.035
    static let minimumRestDuration = 0.45
    static let restRadius: Float = 0.025

    private(set) var shakeCount = 0
    private(set) var didPour = false
    private var lastPosition: SIMD3<Float>?
    private var lastTime: TimeInterval?
    private var extremePosition: SIMD3<Float>?
    private var strokeDirection: SIMD3<Float>?
    private var lastShakeTime: TimeInterval = -.infinity
    private var restStart: TimeInterval?
    private var restPosition: SIMD3<Float>?

    var isReady: Bool { shakeCount >= Self.requiredShakes }

    struct Update {
        let didShake: Bool
        let shouldPour: Bool
    }

    mutating func release() -> Bool {
        guard isReady, !didPour else { return false }
        didPour = true
        return true
    }

    mutating func suspendRestDetection() {
        restStart = nil
        restPosition = nil
    }

    mutating func sample(
        position: SIMD3<Float>,
        time: TimeInterval
    ) -> Update {
        guard !didPour, time.isFinite,
              position.x.isFinite, position.y.isFinite, position.z.isFinite else {
            return .init(didShake: false, shouldPour: false)
        }
        defer { lastPosition = position; lastTime = time }
        guard let previousPosition = lastPosition, let previousTime = lastTime,
              time > previousTime, time - previousTime <= 0.25 else {
            extremePosition = position
            strokeDirection = nil
            restStart = nil
            restPosition = nil
            return .init(didShake: false, shouldPour: false)
        }

        let speed = simd_length(position - previousPosition) / Float(time - previousTime)
        let stroke = position - (extremePosition ?? position)
        let distance = simd_length(stroke)
        var didShake = false
        if let direction = strokeDirection {
            if distance >= Self.minimumStroke, speed > 0.12,
               abs(simd_dot(stroke / distance, direction)) < 0.55 {
                // Picking the cup up may establish a vertical stroke first. A later
                // sideways shake establishes its own axis without counting as a reversal.
                strokeDirection = stroke / distance
                extremePosition = position
            } else if simd_dot(stroke, direction) > 0 {
                extremePosition = position
            } else if distance >= Self.minimumStroke,
                      simd_dot(stroke / distance, direction) < -0.55,
                      speed > 0.12, time - lastShakeTime >= 0.12 {
                shakeCount = min(shakeCount + 1, Self.requiredShakes)
                strokeDirection = stroke / distance
                extremePosition = position
                lastShakeTime = time
                didShake = true
            }
        } else if distance >= Self.minimumStroke, speed > 0.12 {
            strokeDirection = stroke / distance
            extremePosition = position
        }

        // A reversal briefly slows the hand; require a sustained small rest area,
        // not an instantaneous low velocity. Orientation and board position do not gate it.
        if isReady {
            if restPosition == nil || simd_distance(position, restPosition!) > Self.restRadius {
                restPosition = position
                restStart = time
            }
            if time - (restStart ?? time) >= Self.minimumRestDuration { didPour = true }
        }
        return .init(didShake: didShake, shouldPour: didPour)
    }
}
