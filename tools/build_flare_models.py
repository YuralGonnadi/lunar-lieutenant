"""
Hero 2-Stage Reconnaissance Illumination Flare Package (Both Factions, nose along +Z -> Godot +Y):
  assets/models/flare_biosphere.{blend,glb}
    - Mesh (Outer Casing): white-titanium canister, 4 fins + 4 vernier pods, gold Kapton collars,
                           and open X-braced dark-steel lattice cage.
    - FlareCore (Ejectable Payload): glowing team-color middle core + ribbed heat-sink collar +
                                     glowing red-orange magnesium illumination nose cone.
  assets/models/flare_ironworks.{blend,glb}
    - Mesh (Outer Casing): beveled octagonal dark-gunmetal stealth canister, 4 serrated fins,
                           armored rear nozzle, and slatted X-braced emitter cage.
    - FlareCore (Ejectable Payload): glowing team-color middle core + twin guide rails +
                                     angular slatted red-orange glowing thermal spearhead.

Run via:
  "C:\Program Files\Blender Foundation\Blender 5.0\blender.exe" --background --python tools/build_flare_models.py -- --render-previews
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


def _ensure_flare_mats(mats: dict) -> dict:
    if "mat_dome_frame" not in mats:
        m = bpy.data.materials.new("mat_dome_frame")
        m.use_nodes = True
        bsdf = m.node_tree.nodes.get("Principled BSDF")
        if bsdf:
            bsdf.inputs["Base Color"].default_value = (0.34, 0.36, 0.40, 1.0)
            bsdf.inputs["Metallic"].default_value = 0.85
            bsdf.inputs["Roughness"].default_value = 0.28
        mats["mat_dome_frame"] = m
    if "mat_flare_tip" not in mats:
        m = bpy.data.materials.new("mat_flare_tip")
        m.use_nodes = True
        bsdf = m.node_tree.nodes.get("Principled BSDF")
        if bsdf:
            bsdf.inputs["Base Color"].default_value = (1.0, 0.32, 0.08, 1.0)
            bsdf.inputs["Roughness"].default_value = 0.18
            bsdf.inputs["Emission Color"].default_value = (1.0, 0.28, 0.05, 1.0)
            bsdf.inputs["Emission Strength"].default_value = 5.5
        mats["mat_flare_tip"] = m
    return mats


# =============================================================================
# 1. SOLSTICE BIOSPHERE FLARE (Separable Casing + Ejectable Core)
# =============================================================================

def build_flare_biosphere(mats: dict):
    mats = _ensure_flare_mats(mats)
    root = _make_root("FlareBiosphereRoot")

    # --- OUTER CASING (Mesh) ---
    pb = PartBuilder("Mesh", mats)
    # Rear thruster nozzle + main white-titanium casing drum
    pb.add_cylinder("mat_dark_steel", Vector((0, 0, -0.525)), 0.145, 0.175, 0.065, segs=24)
    pb.add_cylinder("mat_hull_titanium", Vector((0, 0, -0.295)), 0.182, 0.182, 0.40, segs=28, uv_scale=0.9)
    pb.add_frustum_ring("mat_dark_steel", -0.45, -0.425, 0.16, 0.190, 0.16, 0.190, segs=24)
    pb.add_frustum_ring("mat_dark_steel", -0.125, -0.095, 0.16, 0.192, 0.16, 0.192, segs=24)

    # 4 swept aerospace tail fins + 4 side vernier thruster pods (offset 45 deg)
    for k in range(4):
        ang = k * (math.pi * 0.5)
        xf = Euler((0, 0, ang), "XYZ").to_matrix().to_4x4()
        pb.add_fin("mat_hull_titanium", 0.175, 0.355, -0.495, -0.355, -0.525, -0.415, 0.022, xf=xf)
        pb.add_box("mat_dark_steel", Vector((0.185, 0.0, -0.425)), Vector((0.036, 0.038, 0.11)), xf=xf, bevel=0.004)
        # Vernier pod at 45 deg
        vxf = Euler((0, 0, ang + math.pi * 0.25), "XYZ").to_matrix().to_4x4()
        pb.add_cylinder("mat_hull_titanium", Vector((0.185, 0.0, -0.435)), 0.032, 0.022, 0.095, segs=12, xf=vxf)
        pb.add_cylinder("mat_dark_steel", Vector((0.185, 0.0, -0.495)), 0.028, 0.020, 0.032, segs=12, xf=vxf)

    # Lower crinkled gold Kapton collar
    pb.add_cylinder("mat_gold_foil", Vector((0, 0, -0.055)), 0.184, 0.184, 0.075, segs=24, uv_scale=1.2)
    pb.add_frustum_ring("mat_dark_steel", -0.022, 0.004, 0.135, 0.188, 0.135, 0.186, segs=24)

    # Open X-braced dark-steel lattice cage around middle team-colored core (z = 0.00 .. +0.24)
    for k in range(4):
        ang = k * (math.pi * 0.5)
        xf = Euler((0, 0, ang), "XYZ").to_matrix().to_4x4()
        pb.add_box("mat_dark_steel", Vector((0.168, 0.0, 0.12)), Vector((0.028, 0.032, 0.245)), xf=xf, bevel=0.004)
        # X-brace struts between adjacent pillars
        ang2 = ang + math.pi * 0.5
        p0 = Vector((0.165 * math.cos(ang), 0.165 * math.sin(ang), 0.015))
        p1 = Vector((0.165 * math.cos(ang2), 0.165 * math.sin(ang2), 0.225))
        p2 = Vector((0.165 * math.cos(ang), 0.165 * math.sin(ang), 0.225))
        p3 = Vector((0.165 * math.cos(ang2), 0.165 * math.sin(ang2), 0.015))
        pb.add_strut("mat_dome_frame", p0, p1, 0.008, 0.008, segs=6)
        pb.add_strut("mat_dome_frame", p2, p3, 0.008, 0.008, segs=6)

    # Upper gold Kapton collar & separation rim
    pb.add_frustum_ring("mat_dark_steel", 0.232, 0.258, 0.135, 0.184, 0.135, 0.182, segs=24)
    pb.add_cylinder("mat_gold_foil", Vector((0, 0, 0.285)), 0.172, 0.166, 0.055, segs=24, uv_scale=1.2)
    pb.build_object(parent=root)

    # --- EJECTABLE PAYLOAD CORE (FlareCore: Booster Bell + RCS Nozzles + Team-Color Middle + Red/Orange Tip) ---
    pb_c = PartBuilder("FlareCore", mats)
    # Bottom rocket booster engine bell & gimbal throat (revealed when outer casing drops!)
    pb_c.add_cylinder("mat_dark_steel", Vector((0, 0, -0.005)), 0.085, 0.112, 0.055, segs=20)
    pb_c.add_lathe(
        "mat_dark_steel",
        [
            (0.064, -0.020),
            (0.056, -0.048),
            (0.088, -0.105),
            (0.116, -0.155),
            (0.104, -0.155),
            (0.076, -0.105),
            (0.046, -0.048),
        ],
        segs=22,
    )
    pb_c.add_torus("mat_dome_frame", Vector((0, 0, -0.148)), 0.114, 0.008, major_segs=22, minor_segs=6)
    pb_c.add_cylinder("mat_flare_tip", Vector((0, 0, -0.048)), 0.044, 0.044, 0.018, segs=16)

    # 4 lower & 4 upper machined cold-gas RCS thruster nozzle pods (flush at R=0.14..0.165 on +-X and +-Y)
    for k in range(4):
        ang = k * (math.pi * 0.5)
        xf = Euler((0, 0, ang), "XYZ").to_matrix().to_4x4()
        # Lower RCS thruster block & outward nozzle bell at z = -0.01
        pb_c.add_box("mat_dark_steel", Vector((0.122, 0.0, -0.01)), Vector((0.036, 0.034, 0.042)), xf=xf, bevel=0.004)
        pb_c.add_cylinder("mat_dome_frame", Vector((0.148, 0.0, -0.01)), 0.016, 0.010, 0.028, segs=10,
                          rot=Euler((0, -math.pi * 0.5, 0), "XYZ"), xf=xf)
        # Upper RCS thruster block & outward nozzle bell at z = +0.35
        pb_c.add_box("mat_dark_steel", Vector((0.145, 0.0, 0.35)), Vector((0.032, 0.034, 0.042)), xf=xf, bevel=0.004)
        pb_c.add_cylinder("mat_dome_frame", Vector((0.168, 0.0, 0.35)), 0.016, 0.010, 0.026, segs=10,
                          rot=Euler((0, -math.pi * 0.5, 0), "XYZ"), xf=xf)

    # Glowing team-color middle core cylinder (visible through lattice cage during flight!)
    pb_c.add_cylinder("mat_3_emissive", Vector((0, 0, 0.12)), 0.118, 0.118, 0.21, segs=22)
    for rz in (0.05, 0.12, 0.19):
        pb_c.add_torus("mat_dome_frame", Vector((0, 0, rz)), 0.124, 0.009, major_segs=22, minor_segs=6)
    # Machined structural neck joining core to heat-sink collar (so zero gap when outer casing drops!)
    pb_c.add_cylinder("mat_dark_steel", Vector((0, 0, 0.262)), 0.104, 0.114, 0.095, segs=22)
    pb_c.add_torus("mat_dome_frame", Vector((0, 0, 0.262)), 0.112, 0.008, major_segs=22, minor_segs=6)
    # Ribbed dark-steel heat-sink collar
    pb_c.add_cylinder("mat_dark_steel", Vector((0, 0, 0.355)), 0.145, 0.138, 0.115, segs=24)
    for hz in (0.32, 0.35, 0.38, 0.41):
        pb_c.add_torus("mat_dome_frame", Vector((0, 0, hz)), 0.148, 0.008, major_segs=24, minor_segs=6)
    pb_c.add_frustum_ring("mat_dark_steel", 0.415, 0.455, 0.095, 0.142, 0.095, 0.128, segs=24)
    # Glowing red-orange magnesium illumination nose cone!
    pb_c.add_lathe(
        "mat_flare_tip",
        [
            (0.112, 0.445),
            (0.106, 0.495),
            (0.082, 0.545),
            (0.044, 0.595),
            (0.008, 0.625),
        ],
        segs=24,
    )
    pb_c.build_object(parent=root)
    return root


# =============================================================================
# 2. VULCAN IRONWORKS FLARE (Separable Stealth Casing + Ejectable Spearhead Core)
# =============================================================================

def build_flare_ironworks(mats: dict):
    mats = _ensure_flare_mats(mats)
    root = _make_root("FlareIronworksRoot")

    # --- OUTER CASING (Mesh) ---
    pb = PartBuilder("Mesh", mats)
    # Armored rear thruster nozzle + beveled octagonal stealth canister
    pb.add_cylinder("mat_dark_steel", Vector((0, 0, -0.545)), 0.128, 0.148, 0.085, segs=16)
    pb.add_cylinder("mat_citadel_armor", Vector((0, 0, -0.295)), 0.192, 0.192, 0.42, segs=8,
                    rot=Euler((0, 0, math.pi / 8.0), "XYZ"), smooth=False, uv_scale=0.85)
    pb.add_frustum_ring("mat_dark_steel", -0.105, -0.075, 0.14, 0.200, 0.14, 0.198, segs=8,
                        xf=Euler((0, 0, math.pi / 8.0), "XYZ").to_matrix().to_4x4())

    # 4 swept-back serrated stealth stabilizer fins + armor ribs
    for k in range(4):
        ang = k * (math.pi * 0.5)
        xf = Euler((0, 0, ang), "XYZ").to_matrix().to_4x4()
        pb.add_fin("mat_citadel_armor", 0.180, 0.375, -0.495, -0.345, -0.545, -0.425, 0.024, xf=xf)
        pb.add_box("mat_dark_steel", Vector((0.192, 0.0, -0.415)), Vector((0.042, 0.040, 0.125)), xf=xf, bevel=0.004)
        pb.add_box("mat_accent_team", Vector((0.195, 0.0, -0.22)), Vector((0.012, 0.028, 0.14)), xf=xf)

    # Slatted octagonal X-braced armored cage around middle team-colored core (z = -0.08 .. +0.22)
    for k in range(4):
        ang = k * (math.pi * 0.5) + math.pi * 0.25
        xf = Euler((0, 0, ang), "XYZ").to_matrix().to_4x4()
        pb.add_box("mat_citadel_armor", Vector((0.178, 0.0, 0.07)), Vector((0.042, 0.048, 0.295)), xf=xf, bevel=0.005)
        ang2 = ang + math.pi * 0.5
        p0 = Vector((0.172 * math.cos(ang), 0.172 * math.sin(ang), -0.055))
        p1 = Vector((0.172 * math.cos(ang2), 0.172 * math.sin(ang2), 0.195))
        p2 = Vector((0.172 * math.cos(ang), 0.172 * math.sin(ang), 0.195))
        p3 = Vector((0.172 * math.cos(ang2), 0.172 * math.sin(ang2), -0.055))
        pb.add_strut("mat_citadel_armor", p0, p1, 0.011, 0.011, segs=6)
        pb.add_strut("mat_citadel_armor", p2, p3, 0.011, 0.011, segs=6)
    pb.add_frustum_ring("mat_citadel_armor", 0.205, 0.238, 0.132, 0.196, 0.132, 0.192, segs=8,
                        xf=Euler((0, 0, math.pi / 8.0), "XYZ").to_matrix().to_4x4())
    pb.build_object(parent=root)

    # --- EJECTABLE PAYLOAD CORE (FlareCore: Booster Bell + RCS Nozzles + Team-Color Middle + Red/Orange Spearhead) ---
    pb_c = PartBuilder("FlareCore", mats)
    # Bottom stealth rocket booster engine bell & throat (revealed when outer casing drops!)
    pb_c.add_cylinder("mat_citadel_armor", Vector((0, 0, -0.055)), 0.092, 0.118, 0.055, segs=8,
                      rot=Euler((0, 0, math.pi / 8.0), "XYZ"), smooth=False)
    pb_c.add_lathe(
        "mat_dark_steel",
        [
            (0.066, -0.068),
            (0.058, -0.095),
            (0.092, -0.148),
            (0.118, -0.195),
            (0.106, -0.195),
            (0.080, -0.148),
            (0.048, -0.095),
        ],
        segs=16,
    )
    pb_c.add_cylinder("mat_flare_tip", Vector((0, 0, -0.095)), 0.046, 0.046, 0.018, segs=14)

    # 4 lower & 4 upper machined cold-gas RCS thruster nozzle pods (flush on +-X and +-Y)
    for k in range(4):
        ang = k * (math.pi * 0.5)
        xf = Euler((0, 0, ang), "XYZ").to_matrix().to_4x4()
        # Lower RCS thruster block & outward nozzle at z = -0.05
        pb_c.add_box("mat_citadel_armor", Vector((0.124, 0.0, -0.05)), Vector((0.036, 0.036, 0.044)), xf=xf, bevel=0.004)
        pb_c.add_cylinder("mat_dome_frame", Vector((0.150, 0.0, -0.05)), 0.016, 0.010, 0.028, segs=10,
                          rot=Euler((0, -math.pi * 0.5, 0), "XYZ"), xf=xf)
        # Upper RCS thruster block & outward nozzle at z = +0.35
        pb_c.add_box("mat_citadel_armor", Vector((0.145, 0.0, 0.35)), Vector((0.034, 0.036, 0.044)), xf=xf, bevel=0.004)
        pb_c.add_cylinder("mat_dome_frame", Vector((0.168, 0.0, 0.35)), 0.016, 0.010, 0.026, segs=10,
                          rot=Euler((0, -math.pi * 0.5, 0), "XYZ"), xf=xf)

    # Glowing team-color middle core cylinder (visible through slatted cage during flight!)
    pb_c.add_cylinder("mat_3_emissive", Vector((0, 0, 0.07)), 0.122, 0.122, 0.25, segs=18)
    # Separation neck & twin guide rails
    pb_c.add_cylinder("mat_dark_steel", Vector((0, 0, 0.285)), 0.105, 0.105, 0.12, segs=16)
    for k in range(2):
        ang = k * math.pi
        xf = Euler((0, 0, ang), "XYZ").to_matrix().to_4x4()
        pb_c.add_box("mat_dome_frame", Vector((0.128, 0.0, 0.295)), Vector((0.026, 0.024, 0.14)), xf=xf, bevel=0.003)
    # Angular slatted red-orange glowing thermal spearhead cage (z = +0.35 .. +0.63)
    pb_c.add_cylinder("mat_flare_tip", Vector((0, 0, 0.445)), 0.125, 0.125, 0.165, segs=16)
    pb_c.add_lathe(
        "mat_flare_tip",
        [(0.122, 0.525), (0.075, 0.585), (0.012, 0.635)],
        segs=8,
        smooth=False,
    )
    # Armored outer cage bars around the glowing red-orange spearhead
    pb_c.add_frustum_ring("mat_citadel_armor", 0.345, 0.375, 0.10, 0.155, 0.10, 0.155, segs=8,
                          xf=Euler((0, 0, math.pi / 8.0), "XYZ").to_matrix().to_4x4())
    for k in range(4):
        ang = k * (math.pi * 0.5) + math.pi * 0.25
        xf = Euler((0, 0, ang), "XYZ").to_matrix().to_4x4()
        pb_c.add_box("mat_citadel_armor", Vector((0.140, 0.0, 0.445)), Vector((0.024, 0.028, 0.165)), xf=xf, bevel=0.003)
        pb_c.add_strut("mat_citadel_armor", Vector((0.138, 0.0, 0.525)), Vector((0.022, 0.0, 0.628)), 0.016, 0.010, segs=6, xf=xf)
    pb_c.build_object(parent=root)
    return root


def _lift_bio(mats: dict):
    r = build_flare_biosphere(mats)
    r.location = Vector((0.0, 0.0, 0.65))
    r.rotation_euler = Euler((math.radians(52), 0.0, math.radians(24)), "XYZ")
    return r


def _lift_iw(mats: dict):
    r = build_flare_ironworks(mats)
    r.location = Vector((0.0, 0.0, 0.65))
    r.rotation_euler = Euler((math.radians(52), 0.0, math.radians(24)), "XYZ")
    return r


def main():
    clear_scene()
    bio_mats = create_biosphere_materials()
    build_flare_biosphere(bio_mats)
    export_glb_and_blend("flare_biosphere")

    clear_scene()
    iw_mats = create_ironworks_materials()
    build_flare_ironworks(iw_mats)
    export_glb_and_blend("flare_ironworks")

    if RENDER_PREVIEWS:
        render_closeup_preview(
            "flare_biosphere", _lift_bio, False,
            os.path.join(PREVIEW_DIR, "flare_biosphere_preview.png"),
            cam_loc=Vector((1.55, -1.85, 1.25)), target=Vector((0.0, 0.0, 0.65)),
            res_x=640, res_y=640, samples=24,
        )
        render_closeup_preview(
            "flare_ironworks", _lift_iw, True,
            os.path.join(PREVIEW_DIR, "flare_ironworks_preview.png"),
            cam_loc=Vector((1.55, -1.85, 1.25)), target=Vector((0.0, 0.0, 0.65)),
            res_x=640, res_y=640, samples=24,
        )


if __name__ == "__main__":
    main()
