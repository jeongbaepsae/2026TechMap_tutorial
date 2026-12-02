import Foundation
import RealityKit
import RealityKitContent
import TabletopKit
import UIKit
internal import Spatial
import simd

extension EquipmentIdentifier {
    static var cupID: Self { .init(2000) }
}

final class DiceCup: EntityEquipment {
    let id: EquipmentIdentifier = .cupID
    let entity: Entity
    let initialState: BaseEquipmentState
    private var rattle: AudioFileResource?
    private let readyLight: ModelEntity
    var agitation: Float = 0
    var motionTime: Double = 0

    // Authored in metres with the origin at the bottom; +Y is the opening.
    static let height: Float = 0.0952
    static let radius: Float = 0.0408
    static let dock = TableVisualState.Pose2D(position: .init(x: -0.18, z: 0.015), rotation: .zero)
    static let interiorCenters: [SIMD3<Float>] = [
        [-0.011, 0.022, -0.011], [0.011, 0.022, -0.011],
        [-0.011, 0.022, 0.011], [0.011, 0.022, 0.011], [0, 0.053, 0]
    ]

    init() {
        entity = try! Entity.load(named: "yacht/yacht_cup", in: realityKitContentBundle)
        entity.name = "Yacht cup"
        YachtAppearance.applyBlueFelt(to: entity)
        entity.components.set(InputTargetComponent())
        // Input hit shape only: the closed box must not become a physics lid.
        entity.components.set(CollisionComponent(
            shapes: [.generateBox(size: [Self.radius * 2, Self.height, Self.radius * 2])
                .offsetBy(translation: [0, Self.height / 2, 0])],
            filter: .init(group: [], mask: [])))
        entity.components.set(HoverEffectComponent())
        // A small status light on the outside leaves the delivered materials intact.
        readyLight = ModelEntity(mesh: .generateSphere(radius: 0.003), materials: [UnlitMaterial(color: .systemMint)])
        readyLight.position = [0, 0.073, Self.radius]
        entity.addChild(readyLight)
        readyLight.isEnabled = false
        addShadowRecursive(entity: entity)
        initialState = .init(parentID: .tableID, pose: Self.dock, entity: entity)
        rattle = try? AudioFileResource.load(named: "cup-rattle.wav", in: .main)
    }

    func setReady(_ ready: Bool) { readyLight.isEnabled = ready }
    func playRattle() { if let rattle { entity.playAudio(rattle) } }

    func layoutChildren(for snapshot: TableSnapshot, visualState: TableVisualState) -> any EquipmentLayout {
        let children = snapshot.equipmentIDs(childrenOf: id).sorted { $0.rawValue < $1.rawValue }
        return .volumetric(layout: children.enumerated().map { index, child in
            var center = Self.interiorCenters[index % Self.interiorCenters.count]
            let phase = Float(motionTime * 22) + Float(index) * 1.7
            center += SIMD3<Float>(sin(phase), abs(cos(phase)), cos(phase)) * agitation * 0.002
            // TabletopKit's child layout origin is on the parent's top surface.
            // Move back down into the vessel, rather than stacking dice on its rim.
            center.y -= Self.height
            return EquipmentPose3D(id: child, pose: Pose3D(
                position: SIMD3<Double>(center),
                rotation: simd_quatd(angle: Double(sin(phase) * agitation * 0.16), axis: simd_normalize([1, 0.4, 0.7]))
            ))
        }, animationDuration: 0)
    }
}
