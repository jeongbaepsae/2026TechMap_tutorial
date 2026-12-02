import RealityKit
import UIKit

/// Preserve imported leather/plastic and felt roughness; recolor only the lining.
enum YachtAppearance {
    static func applyBlueFelt(to entity: Entity) {
        if var model = entity.components[ModelComponent.self] {
            model.materials = model.materials.map { material in
                guard var felt = material as? PhysicallyBasedMaterial,
                      felt.name == "Red_Felt" else { return material }
                felt.baseColor.tint = .systemBlue
                return felt
            }
            entity.components.set(model)
        }
        for child in entity.children { applyBlueFelt(to: child) }
    }
}
