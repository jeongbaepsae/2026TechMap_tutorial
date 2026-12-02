import Foundation
import RealityKit
import TabletopKit
import simd

/// A local visual path; TabletopKit remains responsible for dice ownership and physics.
/// Every participant starts the same effect when their snapshot reparents dice into the cup.
final class CupLoadingAnimation {
    static let duration: Double = 0.66
    static let stagger: Double = 0.035
    static let clearance: Float = DiceCup.height + 0.035

    private struct Flight {
        let die: Die
        let visual: Entity
        let originalOpacity: OpacityComponent?
        let start: SIMD3<Float>
        let rotation: simd_quatf
        let scale: SIMD3<Float>
        let destination: SIMD3<Float>
        var elapsed: Double
        var hasEnteredCup = false
    }

    private let root: Entity
    private let cup: DiceCup
    private let dice: [Die]
    private var previousParents: [EquipmentIdentifier: EquipmentIdentifier] = [:]
    private var previousTransforms: [EquipmentIdentifier: Transform] = [:]
    private var flights: [EquipmentIdentifier: Flight] = [:]

    init(root: Entity, cup: DiceCup, dice: [Die]) {
        self.root = root
        self.cup = cup
        self.dice = dice
    }

    /// Rise outside the wall, cross above the rim, then descend entirely inside the opening.
    static func position(from start: SIMD3<Float>, to destination: SIMD3<Float>, progress: Double) -> SIMD3<Float> {
        let high = max(clearance, start.y)
        let lifted = SIMD3<Float>(start.x, high, start.z)
        let mouth = SIMD3<Float>(0, high, 0)
        let t = Float(min(1, max(0, progress))) * 3
        let (a, b, fraction): (SIMD3<Float>, SIMD3<Float>, Float)
        if t < 1 { (a, b, fraction) = (start, lifted, t) }
        else if t < 2 { (a, b, fraction) = (lifted, mouth, t - 1) }
        else { (a, b, fraction) = (mouth, destination, t - 2) }
        let eased = fraction * fraction * (3 - 2 * fraction)
        return a + (b - a) * eased
    }

    // Capture before moveEquipment changes the entity hierarchy. This does not
    // depend on having received a render callback since launch or scene recreation.
    func prepare(_ loadingDice: [Die]) {
        for (index, die) in loadingDice.sorted(by: { $0.id.rawValue < $1.id.rawValue }).enumerated() {
            let source = Transform(matrix: die.entity.transformMatrix(relativeTo: root))
            begin(die, source: source, index: index)
        }
    }

    private func begin(_ die: Die, source: Transform, index: Int) {
        guard flights[die.id] == nil else { return }
        let local = Transform(matrix: simd_inverse(cup.entity.transformMatrix(relativeTo: root)) * source.matrix)
        // Copy only geometry/materials. Runtime clones can inherit hidden state,
        // animation players and renderer-owned components from the real equipment.
        let visual = Self.makeVisualCopy(of: die.entity)
        visual.name = "Cup loading visual"
        root.addChild(visual)
        visual.transform = source
        let originalOpacity = die.entity.components[OpacityComponent.self]
        die.entity.components.set(OpacityComponent(opacity: 0))
        flights[die.id] = Flight(die: die, visual: visual, originalOpacity: originalOpacity,
            start: local.translation, rotation: local.rotation, scale: local.scale,
            destination: DiceCup.interiorCenters[index % DiceCup.interiorCenters.count],
            elapsed: -Double(index) * Self.stagger)
        #if DEBUG
        FileHandle.standardOutput.write(Data("CUP_LOAD_STARTED \(die.id.rawValue)\n".utf8))
        #endif
    }

    // Called by RealityView's SceneEvents.Update, even while TabletopKit has no
    // changing state. A long scene pause cannot consume the whole animation.
    func update(deltaTime: Double, snapshot: TableSnapshot) {
        let step = deltaTime.isFinite ? min(1.0 / 30, max(0, deltaTime)) : 0
        let cupTransform = cup.entity.transformMatrix(relativeTo: root)
        let children = dice.filter { snapshot.state(for: $0).parentID == .cupID }
            .sorted { $0.id.rawValue < $1.id.rawValue }

        // Remote participants discover loading through the shared snapshot.
        for (index, die) in children.enumerated() where previousParents[die.id] != nil && previousParents[die.id] != .cupID {
            guard let source = previousTransforms[die.id] else { continue }
            begin(die, source: source, index: index)
        }

        for id in Array(flights.keys) {
            guard var flight = flights[id] else { continue }
            let isInCup = snapshot.state(for: flight.die).parentID == .cupID
            if !isInCup {
                if flight.hasEnteredCup { finish(id) }
                // The local capture can precede the queued move action by a frame.
                continue
            }
            flight.hasEnteredCup = true
            flight.elapsed += step
            flights[id] = flight
            guard flight.elapsed < Self.duration else { finish(id); continue }
            flight.die.entity.components.set(OpacityComponent(opacity: 0))
            let progress = max(0, flight.elapsed / Self.duration)
            let transform = Transform(scale: flight.scale,
                rotation: simd_slerp(flight.rotation, simd_quatf(angle: 0, axis: [0, 1, 0]), Float(progress)),
                translation: Self.position(from: flight.start, to: flight.destination, progress: progress))
            // The path is cup-relative, so a moving hand cannot leave the opening behind.
            flight.visual.transform = Transform(matrix: cupTransform * transform.matrix)
        }

        for die in dice {
            previousParents[die.id] = snapshot.state(for: die).parentID
            previousTransforms[die.id] = Transform(matrix: die.entity.transformMatrix(relativeTo: root))
        }
    }

    func cancel() {
        for id in Array(flights.keys) { finish(id) }
    }

    private func finish(_ id: EquipmentIdentifier) {
        guard let flight = flights.removeValue(forKey: id) else { return }
        flight.visual.removeFromParent()
        if let original = flight.originalOpacity { flight.die.entity.components.set(original) }
        else { flight.die.entity.components.remove(OpacityComponent.self) }
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("--hand-input-demo") {
            FileHandle.standardOutput.write(Data("CUP_LOAD_FINISHED \(id.rawValue)\n".utf8))
        }
        #endif
    }

    static func makeVisualCopy(of entity: Entity) -> Entity {
        let visual = Entity()
        visual.transform = entity.transform
        if let model = entity.components[ModelComponent.self] { visual.components.set(model) }
        for child in entity.children { visual.addChild(makeVisualCopy(of: child)) }
        return visual
    }
}
