/*
See the LICENSE.txt file for this sample’s licensing information.

Abstract:
An object that represents a die and functions for different dice types.
*/
import UIKit
import Foundation
import RealityKit
import TabletopKit
import RealityKitContent
internal import Spatial

extension EquipmentIdentifier {
    static var tableID: Self { .init(0) }
    static func diceID(_ index: Int) -> Self { .init(1000 + index) }
}

final class Die: EntityEquipment {
    let entity: Entity
    let id: EquipmentIdentifier
    // Reuse the short dice clatter already used inside the cup. Load it once.
    private static let holdSound = try? AudioFileResource.load(named: "cup-rattle.wav", in: .main)
    private var originalMaterials: [(Entity, ModelComponent)] = []
    let initialState: RawValueState

    let tossableRepresentation: TossableRepresentation
    let faceType: any TossableRepresentation.TossableFace.Type
    let faceMap: any TossableFaceMap

    init(
        index: Int,
        entityName: String,
        representation: TossableRepresentation,
        faceMap: any TossableFaceMap
    ) {
        let spacing: Double = 0.028
        let startX: Double = -0.084
        let initialPose = TableVisualState.Pose2D(
            position: .init(
                x: startX + Double(index) * spacing,
                z: 0
            ),
            rotation: .zero
        )
        let initialFace = representation.face(for: .identity)

        entity = try! ModelEntity.load(
            named: entityName,
            in: realityKitContentBundle
        )
        addShadowRecursive(entity: entity)
        entity.generateCollisionShapes(recursive: true)
        entity.components.set(InputTargetComponent())
        entity.components.set(HoverEffectComponent())

        id = .diceID(index)
        initialState = .init(
            rawValue: initialFace.rawValue,
            parentID: .tableID,
            pose: initialPose,
            entity: entity
        )
        tossableRepresentation = representation
        faceType = type(of: initialFace)
        self.faceMap = faceMap
        captureMaterials(in: entity)
    }

    func restingOrientation(state: RawValueState) -> Rotation3D {
        guard let currentFace = faceType.init(rawValue: state.rawValue) else {
            fatalError("The rawValue in the state was set with an invalid value.")
        }

        return currentFace.restingOrientation
    }

    func calculateScore(for state: RawValueState) -> Int {
        guard let currentFace = faceType.init(rawValue: state.rawValue) else {
            fatalError("The rawValue in the state was set with an invalid value")
        }

        guard let score = faceMap.value(for: currentFace) else {
            fatalError("The wrong face map was used when initializing this die")
        }

        return score
    }

    func playHoldSound() {
        guard entity.scene != nil, let sound = Self.holdSound else { return }
        entity.playAudio(sound)
        #if DEBUG
        FileHandle.standardOutput.write(Data("DIE_HOLD_SOUND \(id.rawValue)\n".utf8))
        #endif
    }

    func setHeldAppearance(_ isHeld: Bool) {
        for (entity, original) in originalMaterials {
            var component = original
            if isHeld {
                component.materials = component.materials.map { material in
                    guard var pbr = material as? PhysicallyBasedMaterial else { return material }
                    pbr.baseColor.tint = pbr.baseColor.tint.withAlphaComponent(1).blendedForHold()
                    return pbr
                }
            }
            entity.components.set(component)
        }
    }

    private func captureMaterials(in entity: Entity) {
        if let model = entity.components[ModelComponent.self] { originalMaterials.append((entity, model)) }
        for child in entity.children { captureMaterials(in: child) }
    }
}

private extension UIColor {
    func blendedForHold() -> UIColor {
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        getRed(&r, green: &g, blue: &b, alpha: &a)
        return UIColor(red: r * 0.55, green: g * 0.65 + 0.15, blue: b * 0.65 + 0.35, alpha: a)
    }
}

func cubeDie(index: Int, height: Float = 0.02) -> Die {
    Die(index: index, entityName: "dice/D6", representation: .cube(height: height), faceMap: cubeFaceMap)
}
