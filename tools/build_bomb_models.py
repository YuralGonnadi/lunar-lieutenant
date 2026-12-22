"""
Hero Artillery Bomb / Plasma Warhead Package (Both Factions, nose along +Z -> Godot +Y):
  assets/models/bomb_biosphere.{blend,glb}
    - Weathered white-titanium ogive nose with 6 dark-steel sensor petals & glowing optical lens,
      crinkled gold Kapton MLI band + hazard stripes, recessed 3-ring plasma waist chamber bridged by
      4 heavy steel frame bars, rear tail drum with 4 hinged stabilizer fins & thruster nozzle.
  assets/models/bomb_ironworks.{blend,glb}
    - Dark gunmetal 8-sided faceted armor-piercing nose with 4 recessed plasma slits & tip ring,
      octagonal slatted armored plasma containment cage, rear stealth tail drum with 4 swept-back
      serrated stabilizer fins & bolted hinges, and armored rear plasma booster nozzle ring.

Run via:
  "C:\Program Files\Blender Foundation\Blender 5.0\blender.exe" --background --python tools/build_bomb_models.py -- --render-previews
"""

import math
import os
import sys
import bpy
from mathutils import Vector, Euler

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from ll_blender_kit import (
    PartBuilder, PREVIEW_DIR, clear_scene,
    create_biosphere_materials, create_ironworks_materials,
    export_glb_and_blend, render_closeup_preview,
)

ARGV = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
RENDER_PREVIEWS = "--render-previews" in ARGV


def _make_root(name: str):
    r = bpy.data.objects.new(name, None)
    bpy.context.scene.collection.objects.link(r)
    return r


def _ensure_extra_mats(mats: dict) -> dict:
    if "mat_dome_frame" not in mats:
        m = bpy.data.materials.new("mat_dome_frame")
        m.use_nodes = True
        bsdf = m.node_tree.nodes.get("Principled BSDF")
        if bsdf:
            bsdf.inputs["Base Color"].default_value = (0.34, 0.36, 0.40, 1.0)
            bsdf.inputs["Metallic"].default_value = 0.85
            bsdf.inputs["Roughness"].default_value = 0.28
        mats["mat_dome_frame"] = m
    if "mat_dome_glass" not in mats:
        m = bpy.data.materials.new("mat_dome_glass")
        m.use_nodes = True
        bsdf = m.node_tree.nodes.get("Principled BSDF")
        if bsdf:
            bsdf.inputs["Base Color"].default_value = (0.76, 0.70, 0.96, 1.0)
            bsdf.inputs["Roughness"].default_value = 0.08
            bsdf.inputs["Alpha"].default_value = 0.28
        mats["mat_dome_glass"] = m
    return mats


# =============================================================================
# 1. SOLSTICE BIOSPHERE BOMB (NASA / Apollo Aerospace Plasma Warhead)
# =============================================================================

def build_bomb_biosphere(mats: dict):
    mats = _ensure_extra_mats(mats)
    root = _make_root("BombBiosphereRoot")
    pb = PartBuilder("Mesh", mats)

    # --- A. OGIVE WHITE-TITANIUM NOSE & 6-PETAL OPTICAL IMPACT FUZE (z = +0.24 .. +0.56) ---
    pb.add_lathe(
        "mat_hull_titanium",
        [
            (0.228, 0.24),
            (0.226, 0.30),
            (0.212, 0.37),
            (0.184, 0.43),
            (0.142, 0.48),
            (0.112, 0.50),
        ],
        segs=28,
        uv_scale=0.9,
    )
    # Machined dark-steel nose sensor collar & 6 raised impact petals
    pb.add_frustum_ring("mat_dark_steel", 0.485, 0.530, 0.078, 0.132, 0.078, 0.112, segs=24)
    pb.add_dome("mat_3_emissive", Vector((0, 0, 0.512)), 0.074, z_scale=0.55, segs=18, rings=6)
    pb.add_dome("mat_dome_glass", Vector((0, 0, 0.515)), 0.082, z_scale=0.62, segs=18, rings=6)
    for k in range(6):
        ang = k * (math.pi / 3.0)
        xf = Euler((0, 0, ang), "XYZ").to_matrix().to_4x4()
        pb.add_box("mat_dome_frame", Vector((0.106, 0.0, 0.508)), Vector((0.036, 0.036, 0.056)),
                   rot=Euler((0, math.radians(-26), 0), "XYZ"), xf=xf, bevel=0.004)
        pb.add_box("mat_dark_steel", Vector((0.118, 0.0, 0.495)), Vector((0.018, 0.020, 0.032)),
                   rot=Euler((0, math.radians(-26), 0), "XYZ"), xf=xf)

    # --- B. CRINKLED GOLD KAPTON MLI BAND & HAZARD COLLAR (z = -0.04 .. +0.24) ---
    pb.add_frustum_ring("mat_dark_steel", 0.215, 0.245, 0.20, 0.236, 0.20, 0.234, segs=28)
    pb.add_cylinder("mat_gold_foil", Vector((0, 0, 0.155)), 0.232, 0.232, 0.125, segs=28, uv_scale=1.2)
    # 6 Kapton foil clamp straps + ochre/dark-steel hazard band
    for k in range(6):
        ang = k * (math.pi / 3.0)
        xf = Euler((0, 0, ang), "XYZ").to_matrix().to_4x4()
        pb.add_box("mat_dome_frame", Vector((0.234, 0.0, 0.155)), Vector((0.012, 0.026, 0.132)), xf=xf, bevel=0.002)
    pb.add_cylinder("mat_catwalk_gold", Vector((0, 0, 0.072)), 0.230, 0.230, 0.044, segs=28)
    for k in range(12):
        ang = k * (math.pi / 6.0)
        xf = Euler((0, 0, ang), "XYZ").to_matrix().to_4x4()
        pb.add_box("mat_dark_steel", Vector((0.231, 0.0, 0.072)), Vector((0.008, 0.026, 0.046)), xf=xf)
    pb.add_cylinder("mat_hull_titanium", Vector((0, 0, 0.005)), 0.228, 0.228, 0.095, segs=28, uv_scale=0.9)
    pb.add_frustum_ring("mat_dark_steel", -0.060, -0.035, 0.18, 0.236, 0.18, 0.232, segs=28)

    # --- C. RECESSED 3-RING GLOWING PLASMA CORE CHAMBER (z = -0.28 .. -0.05) ---
    pb.add_cylinder("mat_dark_steel", Vector((0, 0, -0.165)), 0.135, 0.135, 0.23, segs=22)
    for wz in (-0.220, -0.165, -0.110):
        pb.add_torus("mat_3_emissive", Vector((0, 0, wz)), 0.155, 0.018, major_segs=26, minor_segs=8)
    pb.add_cylinder("mat_dome_glass", Vector((0, 0, -0.165)), 0.190, 0.190, 0.21, segs=24)
    # 4 heavy steel frame bars bridging the plasma chamber
    for k in range(4):
        ang = k * (math.pi * 0.5) + math.pi * 0.25
        xf = Euler((0, 0, ang), "XYZ").to_matrix().to_4x4()
        pb.add_box("mat_dark_steel", Vector((0.214, 0.0, -0.165)), Vector((0.044, 0.052, 0.245)), xf=xf, bevel=0.006)
        pb.add_box("mat_dome_frame", Vector((0.232, 0.0, -0.165)), Vector((0.018, 0.028, 0.215)), xf=xf, bevel=0.003)
        pb.add_box("mat_accent_team", Vector((0.240, 0.0, -0.165)), Vector((0.008, 0.018, 0.085)), xf=xf)

    # --- D. REAR TAIL DRUM, 4 HINGED AEROSPACE FINS & THRUSTER NOZZLE (z = -0.56 .. -0.27) ---
    pb.add_frustum_ring("mat_dark_steel", -0.295, -0.268, 0.18, 0.232, 0.18, 0.236, segs=28)
    pb.add_cylinder("mat_hull_titanium", Vector((0, 0, -0.388)), 0.218, 0.226, 0.195, segs=28, uv_scale=0.9)
    pb.add_cylinder("mat_dark_steel", Vector((0, 0, -0.505)), 0.165, 0.212, 0.068, segs=24)
    pb.add_cylinder("mat_3_emissive", Vector((0, 0, -0.542)), 0.115, 0.125, 0.022, segs=20)

    # 4 swept-back aerospace stabilizer fins with hydraulic deployment actuator hinges
    for k in range(4):
        ang = k * (math.pi * 0.5)
        xf = Euler((0, 0, ang), "XYZ").to_matrix().to_4x4()
        # Fin hinge bracket housing
        pb.add_box("mat_dark_steel", Vector((0.222, 0.0, -0.385)), Vector((0.046, 0.048, 0.135)), xf=xf, bevel=0.005)
        # Swept stabilizer fin blade
        pb.add_fin("mat_hull_titanium", 0.215, 0.415, -0.475, -0.315, -0.515, -0.375, 0.026, xf=xf)
        # Leading-edge titanium trim + hydraulic actuator strut
        pb.add_strut("mat_dome_frame", Vector((0.235, 0.0, -0.315)), Vector((0.335, 0.0, -0.415)), 0.010, 0.009, segs=8, xf=xf)
        pb.add_box("mat_dark_steel", Vector((0.265, 0.0, -0.445)), Vector((0.042, 0.036, 0.026)), xf=xf, bevel=0.003)

    pb.build_object(parent=root)
    return root


# =============================================================================
# 2. VULCAN IRONWORKS BOMB (Angular Stealth Armor-Piercing Plasma Warhead)
# =============================================================================

def build_bomb_ironworks(mats: dict):
    mats = _ensure_extra_mats(mats)
    root = _make_root("BombIronworksRoot")
    pb = PartBuilder("Mesh", mats)

    # --- A. FACETED 8-SIDED ARMOR-PIERCING NOSE WITH 4 PLASMA SLITS (z = +0.22 .. +0.58) ---
    pb.add_lathe(
        "mat_citadel_armor",
        [
            (0.242, 0.22),
            (0.238, 0.28),
            (0.185, 0.40),
            (0.105, 0.50),
            (0.052, 0.545),
            (0.010, 0.585),
        ],
        segs=8,
        smooth=False,
        uv_scale=0.85,
    )
    # Glowing plasma ring near nose tip
    pb.add_torus("mat_3_emissive", Vector((0, 0, 0.525)), 0.068, 0.010, major_segs=16, minor_segs=6)
    # 4 recessed glowing plasma impact slits converging along the faceted nose
    for k in range(4):
        ang = k * (math.pi * 0.5)
        xf = Euler((0, 0, ang), "XYZ").to_matrix().to_4x4()
        pb.add_strut("mat_3_emissive", Vector((0.232, 0.0, 0.278)), Vector((0.106, 0.0, 0.495)), 0.019, 0.012, segs=6, xf=xf)
        pb.add_box("mat_dark_steel", Vector((0.238, 0.0, 0.235)), Vector((0.036, 0.058, 0.042)), xf=xf, bevel=0.004)

    # --- B. OCTAGONAL ARMORED MID-BODY PLASMA CONTAINMENT CAGE (z = -0.22 .. +0.22) ---
    pb.add_frustum_ring("mat_dark_steel", 0.195, 0.228, 0.18, 0.248, 0.18, 0.246, segs=8,
                        xf=Euler((0, 0, math.pi / 8.0), "XYZ").to_matrix().to_4x4())
    pb.add_frustum_ring("mat_dark_steel", -0.232, -0.198, 0.18, 0.246, 0.18, 0.248, segs=8,
                        xf=Euler((0, 0, math.pi / 8.0), "XYZ").to_matrix().to_4x4())
    # Glowing plasma charge core + 3 inner compression rings
    pb.add_cylinder("mat_3_emissive", Vector((0, 0, 0.0)), 0.145, 0.145, 0.36, segs=18)
    for wz in (-0.11, 0.0, 0.11):
        pb.add_torus("mat_dark_steel", Vector((0, 0, wz)), 0.168, 0.014, major_segs=16, minor_segs=6)
    pb.add_cylinder("mat_dome_glass", Vector((0, 0, 0.0)), 0.188, 0.188, 0.38, segs=16)

    # 4 heavy diagonal corner armor ribs + 4 slatted window cages around the plasma core
    for k in range(4):
        ang = k * (math.pi * 0.5) + math.pi * 0.25
        xf = Euler((0, 0, ang), "XYZ").to_matrix().to_4x4()
        pb.add_box("mat_citadel_armor", Vector((0.225, 0.0, 0.0)), Vector((0.068, 0.088, 0.425)), xf=xf, bevel=0.008)
        pb.add_box("mat_accent_team", Vector((0.260, 0.0, 0.0)), Vector((0.010, 0.032, 0.18)), xf=xf)
        # Cardinal slatted armor bars across each glowing plasma window
        c_ang = k * (math.pi * 0.5)
        cxf = Euler((0, 0, c_ang), "XYZ").to_matrix().to_4x4()
        for sy in (-0.048, 0.048):
            pb.add_box("mat_citadel_armor", Vector((0.208, sy, 0.0)), Vector((0.026, 0.022, 0.39)), xf=cxf, bevel=0.004)
        for sz in (-0.095, 0.0, 0.095):
            pb.add_box("mat_dark_steel", Vector((0.205, 0.0, sz)), Vector((0.024, 0.155, 0.020)), xf=cxf, bevel=0.003)

    # --- C. STEALTH TAIL DRUM, 4 SERRATED FINS & PLASMA BOOSTER NOZZLE (z = -0.56 .. -0.22) ---
    pb.add_cylinder("mat_citadel_armor", Vector((0, 0, -0.325)), 0.182, 0.225, 0.195, segs=8,
                    rot=Euler((0, 0, math.pi / 8.0), "XYZ"), smooth=False, uv_scale=0.85)
    # Recessed glowing rear plasma thruster ring + armored nozzle shroud
    pb.add_cylinder("mat_3_emissive", Vector((0, 0, -0.455)), 0.148, 0.155, 0.075, segs=18)
    pb.add_frustum_ring("mat_citadel_armor", -0.555, -0.485, 0.125, 0.178, 0.135, 0.186, segs=8,
                        xf=Euler((0, 0, math.pi / 8.0), "XYZ").to_matrix().to_4x4())
    for k in range(8):
        ang = k * (math.pi * 0.25)
        xf = Euler((0, 0, ang), "XYZ").to_matrix().to_4x4()
        pb.add_box("mat_dark_steel", Vector((0.172, 0.0, -0.458)), Vector((0.026, 0.024, 0.095)), xf=xf, bevel=0.003)

    # 4 swept-back serrated stealth stabilizer fins with bolted hinge brackets
    for k in range(4):
        ang = k * (math.pi * 0.5)
        xf = Euler((0, 0, ang), "XYZ").to_matrix().to_4x4()
        pb.add_box("mat_dark_steel", Vector((0.202, 0.0, -0.345)), Vector((0.056, 0.052, 0.125)), xf=xf, bevel=0.005)
        pb.add_fin("mat_citadel_armor", 0.185, 0.435, -0.435, -0.285, -0.535, -0.405, 0.028, xf=xf)
        pb.add_box("mat_dome_frame", Vector((0.305, 0.0, -0.405)), Vector((0.085, 0.036, 0.028)),
                   rot=Euler((0, math.radians(-28), 0), "XYZ"), xf=xf, bevel=0.003)

    pb.build_object(parent=root)
    return root


def _lift_bio(mats: dict):
    r = build_bomb_biosphere(mats)
    r.location = Vector((0.0, 0.0, 0.62))
    r.rotation_euler = Euler((math.radians(52), 0.0, math.radians(24)), "XYZ")
    return r


def _lift_iw(mats: dict):
    r = build_bomb_ironworks(mats)
    r.location = Vector((0.0, 0.0, 0.62))
    r.rotation_euler = Euler((math.radians(52), 0.0, math.radians(24)), "XYZ")
    return r


def main():
    clear_scene()
    bio_mats = create_biosphere_materials()
    build_bomb_biosphere(bio_mats)
    export_glb_and_blend("bomb_biosphere")

    clear_scene()
    iw_mats = create_ironworks_materials()
    build_bomb_ironworks(iw_mats)
    export_glb_and_blend("bomb_ironworks")

    if RENDER_PREVIEWS:
        render_closeup_preview(
            "bomb_biosphere", _lift_bio, False,
            os.path.join(PREVIEW_DIR, "bomb_biosphere_preview.png"),
            cam_loc=Vector((1.45, -1.75, 1.15)), target=Vector((0.0, 0.0, 0.62)),
            res_x=640, res_y=640, samples=24,
        )
        render_closeup_preview(
            "bomb_ironworks", _lift_iw, True,
            os.path.join(PREVIEW_DIR, "bomb_ironworks_preview.png"),
            cam_loc=Vector((1.45, -1.75, 1.15)), target=Vector((0.0, 0.0, 0.62)),
            res_x=640, res_y=640, samples=24,
        )


if __name__ == "__main__":
    main()
