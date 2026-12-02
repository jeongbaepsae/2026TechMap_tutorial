import Foundation
import simd
internal import Spatial

/// Geometry only: no dependence on ARKit, so recorded/synthetic poses can be tested.
struct HandGrasp {
    struct Finger {
        let knuckle: SIMD3<Float>
        let middle: SIMD3<Float>
        let distal: SIMD3<Float>
        let tip: SIMD3<Float>
        var palmForward: SIMD3<Float> = [0, 1, 0]
        var isTracked = true

        var hasValidGeometry: Bool {
            let points = [knuckle, middle, distal, tip, palmForward]
            guard points.allSatisfy({ $0.x.isFinite && $0.y.isFinite && $0.z.isFinite }) else { return false }
            let length = simd_distance(knuckle, middle) + simd_distance(middle, distal) + simd_distance(distal, tip)
            return (0.015...0.16).contains(length) && simd_distance(knuckle, tip) > 0.001 && simd_length(palmForward) > 0.001
        }

        var curl: Float {
            guard hasValidGeometry else { return 0 }
            let length = simd_distance(knuckle, middle) + simd_distance(middle, distal) + simd_distance(distal, tip)
            guard length > 0.015 else { return 0 }
            let chord = tip - knuckle
            guard simd_length(chord) > 0.001, simd_length(palmForward) > 0.001 else { return 0 }
            let segmentCurl = 1 - min(1, simd_length(chord) / length)
            // A cylinder grip can bend mainly at the knuckle while the finger
            // segments remain almost straight; the old chord-only metric missed it.
            let knuckleCurl = (1 - simd_dot(simd_normalize(chord), simd_normalize(palmForward))) * 0.5
            return max(segmentCurl, knuckleCurl)
        }
    }

    let fingers: [Finger] // index, middle, ring, little
    let thumbTip: SIMD3<Float>

    // ARKit provides estimated joint poses when curled fingers occlude one another.
    // Joint.isTracked is diagnostic only; HandAnchor.isTracked gates the input stream.
    var wrappedFingerCount: Int {
        fingers.dropFirst().filter { $0.hasValidGeometry && $0.curl > 0.16 }.count
    }

    var isClosed: Bool {
        guard fingers.count == 4 else { return false }
        // Two of middle/ring/little must wrap; index/thumb pinching cannot satisfy it.
        return wrappedFingerCount >= 2
    }

    var isOpen: Bool {
        let visible = fingers.dropFirst().filter(\.hasValidGeometry)
        return visible.count >= 2 && visible.allSatisfy { $0.curl < 0.10 }
    }

    static func isNearCup(palmInCup: SIMD3<Float>) -> Bool {
        simd_length(SIMD2(palmInCup.x, palmInCup.z)) < DiceCup.radius + 0.055 &&
            (-0.025...DiceCup.height + 0.04).contains(palmInCup.y)
    }
}

enum CupHandEndReason { case released, interrupted }

struct CupHandSample {
    let pose: Pose3D
    let time: TimeInterval
    let isGripping: Bool
    var isGripConfirmed = true
    var endReason: CupHandEndReason?
}

/// ARKit origin and volume scene origin are different. Never substitute scene-local
/// coordinates when the immersive conversion is unavailable.
struct HandCupCoordinates {
    static func gameFromHand(worldFromGame: simd_float4x4, worldFromHand: simd_float4x4) -> simd_float4x4 {
        worldFromGame.inverse * worldFromHand
    }
}
