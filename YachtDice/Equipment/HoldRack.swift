import RealityKit
import TabletopKit
internal import Spatial
import simd

extension EquipmentIdentifier {
    static var holdRackID: Self { .init(2001) }
}

/// Invisible equipment matching the five pockets already modeled in yacht_tray.
/// Parenting held dice here gives them the pocket floor height without faking game results.
final class HoldRack: EntityEquipment {
    let id: EquipmentIdentifier = .holdRackID
    let entity = Entity()
    let initialState: BaseEquipmentState
    static let slotSpacing: Double = 0.0262 * Double(RoundTabletop.modelScale)
    static let centerZ: Double = -0.0725 * Double(RoundTabletop.modelScale)
    static let floorHeight: Double = 0.016

    init() {
        entity.name = "Five hold pockets"
        initialState = .init(parentID: .tableID,
            pose: .init(position: .init(x: 0, z: Self.centerZ), rotation: .zero),
            boundingBox: .init(origin: .init(x: -0.08, y: 0, z: -0.015),
                               size: .init(width: 0.16, height: Self.floorHeight, depth: 0.03)))
    }

    static func slotX(for id: EquipmentIdentifier) -> Double {
        Double(id.rawValue - 1003) * slotSpacing
    }

    func layoutChildren(for snapshot: TableSnapshot, visualState: TableVisualState) -> any EquipmentLayout {
        .volumetric(layout: snapshot.equipmentIDs(childrenOf: id).map { child in
            EquipmentPose3D(id: child, pose: Pose3D(
                position: [Self.slotX(for: child), 0.01, 0],
                rotation: simd_quatd(angle: 0, axis: [0, 1, 0])))
        }, animationDuration: 0.25)
    }
}
