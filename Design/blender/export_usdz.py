# Exports a .blend in this folder to a RealityKit-ready USDZ.
#
#   /Applications/Blender.app/Contents/MacOS/Blender -b yacht_die.blend \
#     --python export_usdz.py -- ../../Packages/RealityKitContent/Sources/RealityKitContent/RealityKitContent.rkassets/dice/D6.usdz --center
#
# The die is exported as dice/D6.usdz, the model the game and tutorial load. Use --center
# for it so its origin is the cube's center, matching TossableRepresentation.cube; the cup
# and tray keep their origin at the bottom. If its face layout changes, update cubeFaceMap.
import bpy, bmesh, sys, mathutils

args = sys.argv[sys.argv.index("--") + 1:]
out = args[0]
center_origin = "--center" in args

# The models are authored in centimetres typed as metres (the die is 2 units wide).
SCALE = 0.01

bpy.ops.object.select_all(action='DESELECT')
for o in bpy.context.scene.objects:
    if o.type == 'MESH' and o.parent is None:
        o.matrix_world = mathutils.Matrix.Scale(SCALE, 4) @ o.matrix_world
        o.select_set(True)
        bpy.context.view_layer.objects.active = o
bpy.ops.object.transform_apply(location=False, rotation=False, scale=True)

# RealityKit culls back faces and splits concave n-gons badly, which shows up as holes
# in the cup and staircase artifacts in the tray. Make normals face outward and
# triangulate with Blender's concave-aware method before export.
for o in bpy.context.selected_objects:
    bm = bmesh.new()
    bm.from_mesh(o.data)
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    bmesh.ops.triangulate(bm, faces=bm.faces, quad_method='BEAUTY', ngon_method='BEAUTY')
    bm.to_mesh(o.data)
    bm.free()
    o.data.update()

if center_origin:
    for o in bpy.context.selected_objects:
        corners = [o.matrix_world @ mathutils.Vector(c) for c in o.bound_box]
        center = sum(corners, mathutils.Vector()) / 8
        o.matrix_world = mathutils.Matrix.Translation(-center) @ o.matrix_world

bpy.ops.wm.usd_export(
    filepath=out,
    export_materials=True,
    generate_preview_surface=True,
    export_normals=True,
    export_uvmaps=True,
    convert_orientation=True,
    export_global_up_selection='Y',
    export_global_forward_selection='NEGATIVE_Z',
    convert_scene_units='METERS',
    export_animation=False,
    # The world shader and lights would otherwise become a DomeLight inside the asset.
    convert_world_material=False,
    export_lights=False,
    export_cameras=False,
)
print("Exported", out)
