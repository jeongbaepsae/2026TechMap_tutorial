import RealityKit
import RealityKitContent
import TabletopKit
internal import Spatial
import simd

/// The imported felt surface is aligned to y = 0 in game coordinates.
struct RoundTabletop: EntityTabletop {
    let entity: Entity
    var id: EquipmentIdentifier { .tableID }
    let shape: TabletopShape

    static let modelScale: Float = 1.25
    static let playingWidth: Float = 0.128 * modelScale
    static let playingDepth: Float = 0.10 * modelScale

    init() {
        entity = Entity()
        entity.name = "Yacht tray"
        let model = try! Entity.load(named: "yacht/yacht_tray", in: realityKitContentBundle)
        // 22.5 cm outside width, with the five authored pockets on the far edge.
        // The authored felt center is +.014 in world Z; its top is .014 in Y.
        model.scale = [Self.modelScale, 1, Self.modelScale]
        model.position = [0, -0.014, -0.014 * Self.modelScale]
        YachtAppearance.applyBlueFelt(to: model)
        entity.addChild(model)
        shape = .rectangular(center: .init(x: 0, y: -0.007, z: 0), width: Self.playingWidth, height: Self.playingDepth, thickness: 0.014)
        addShadowRecursive(entity: entity)
    }

    static func allowsPour(at mouth: SIMD3<Float>) -> Bool {
        abs(mouth.x) < playingWidth / 2 - 0.015 &&
        abs(mouth.z) < playingDepth / 2 - 0.015 &&
        mouth.y > 0.055 && mouth.y < 0.5
    }
}
