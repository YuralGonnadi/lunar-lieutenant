"""
Hub 1 (Solstice Biosphere) Hero Seismic Thumper Package:
  assets/models/thumper_biosphere.{blend,glb}
    - Mesh: two-stage white-titanium NASA canister (lower drum with vertical clamps, recessed 3-ring glowing plasma waist bridged by 6 heavy steel ribs, upper drum with horizontal EVA grab handles & hazard trim tabs) + top translucent glass dome housing a central 3-ring plasma coil, 4 surrounding emitter electrodes, and arched plasma filaments.
    - AnimPiston: heavy gunmetal/brushed-steel bottom seismic impact rammer anvil + internal hydraulic shaft executing rhythmic hydraulic slam strokes.

Run via:
  "C:\Program Files\Blender Foundation\Blender 5.0\blender.exe" --background --python tools/build_thumper_biosphere.py -- --render-previews
"""

import math
import os
import sys
import bpy
from mathutils import Vector, Matrix, Euler

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from ll_blender_kit import (
    PartBuilder, PREVIEW_DIR, clear_scene,
    create_biosphere_materials, export_glb_and_blend, render_closeup_preview,
)

ARGV = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
RENDER_PREVIEWS = "--render-previews" in ARGV


def _make_root(name: str):
    r = bpy.data.objects.new(name, None)
    bpy.context.scene.collection.objects.link(r)
    return r


def _add_u_handle(pb: PartBuilder, radius: float, z: float, ang: float, vertical: bool = False):
    """Adds a crisp machined aerospace EVA grab-rail U-handle mounted flush on the cylindrical hull."""
    xf = Euler((0, 0, ang), "XYZ").to_matrix().to_4x4()
    if vertical:
        # Vertical clamp handle (lower canister)
        p_top = Vector((radius + 0.036, 0.0, z + 0.068))
        p_bot = Vector((radius + 0.036, 0.0, z - 0.068))
        pb.add_box("mat_dark_steel", Vector((radius + 0.008, 0.0, z + 0.072)), Vector((0.032, 0.044, 0.034)), xf=xf, bevel=0.004)
        pb.add_box("mat_dark_steel", Vector((radius + 0.008, 0.0, z - 0.072)), Vector((0.032, 0.044, 0.034)), xf=xf, bevel=0.004)
        pb.add_strut("mat_dome_frame", Vector((radius + 0.012, 0.0, z + 0.068)), p_top, 0.011, 0.011, segs=8, xf=xf)
        pb.add_strut("mat_dome_frame", Vector((radius + 0.012, 0.0, z - 0.068)), p_bot, 0.011, 0.011, segs=8, xf=xf)
        pb.add_strut("mat_dome_frame", p_top, p_bot, 0.012, 0.012, segs=8, xf=xf)
    else:
        # Horizontal EVA grab rail (upper canister)
        p_l = Vector((radius + 0.036, -0.072, z))
        p_r = Vector((radius + 0.036,  0.072, z))
        pb.add_box("mat_dark_steel", Vector((radius + 0.008, -0.076, z)), Vector((0.030, 0.030, 0.036)), xf=xf, bevel=0.004)
        pb.add_box("mat_dark_steel", Vector((radius + 0.008,  0.076, z)), Vector((0.030, 0.030, 0.036)), xf=xf, bevel=0.004)
        pb.add_strut("mat_dome_frame", Vector((radius + 0.010, -0.072, z)), p_l, 0.010, 0.010, segs=8, xf=xf)
        pb.add_strut("mat_dome_frame", Vector((radius + 0.010,  0.072, z)), p_r, 0.010, 0.010, segs=8, xf=xf)
        pb.add_strut("mat_dome_frame", p_l, p_r, 0.011, 0.011, segs=8, xf=xf)


def build_thumper_biosphere(mats: dict):
    root = _make_root("ThumperBiosphereRoot")
    pb_b = PartBuilder("Mesh", mats)

    # =========================================================================
    # 1. LOWER WHITE-TITANIUM PRESSURIZED CANISTER DRUM (z = -0.34..-0.05, R = 0.34)
    # =========================================================================
    # Tapered lower bevel skirt into rammer socket
    pb_b.add_cylinder("mat_dark_steel", Vector((0, 0, -0.365)), 0.255, 0.305, 0.055, segs=28, uv_scale=0.9)
    pb_b.add_cylinder("mat_hull_titanium", Vector((0, 0, -0.315)), 0.310, 0.342, 0.055, segs=28, uv_scale=0.9)
    pb_b.add_cylinder("mat_hull_titanium", Vector((0, 0, -0.175)), 0.342, 0.342, 0.23, segs=28, uv_scale=0.9)
    # Upper & lower machined dark-steel bezel trim rings on lower drum
    pb_b.add_frustum_ring("mat_dark_steel", -0.075, -0.045, 0.28, 0.352, 0.28, 0.345, segs=28)
    pb_b.add_frustum_ring("mat_dome_frame", -0.295, -0.275, 0.32, 0.350, 0.32, 0.348, segs=28)

    # 6 recessed vertical panel seams + 6 vertical heavy clamp handles + subtle warning badges
    for k in range(6):
        ang = k * (math.pi / 3.0)
        xf = Euler((0, 0, ang), "XYZ").to_matrix().to_4x4()
        pb_b.add_box("mat_dark_steel", Vector((0.336, 0.0, -0.18)), Vector((0.024, 0.036, 0.23)), xf=xf, bevel=0.004)
        pb_b.add_box("mat_dome_frame", Vector((0.346, 0.0, -0.18)), Vector((0.014, 0.018, 0.21)), xf=xf, bevel=0.003)

        # Mid-panel vertical clamp handles (offset 30°)
        h_ang = ang + math.pi / 6.0
        _add_u_handle(pb_b, 0.338, -0.18, h_ang, vertical=True)
        hxf = Euler((0, 0, h_ang), "XYZ").to_matrix().to_4x4()
        pb_b.add_box("mat_catwalk_gold", Vector((0.342, 0.09, -0.11)), Vector((0.012, 0.045, 0.022)), xf=hxf)

    # =========================================================================
    # 2. RECESSED 3-RING GLOWING PLASMA WAIST & 6 HEAVY BRIDGE BRACKETS (z = -0.05..+0.13)
    # =========================================================================
    pb_b.add_cylinder("mat_dark_steel", Vector((0, 0, 0.04)), 0.275, 0.275, 0.20, segs=28)
    # 3 stacked bright glowing plasma compression coils visible around the waist!
    for wz in (-0.015, 0.040, 0.095):
        pb_b.add_torus("mat_3_emissive", Vector((0, 0, wz)), 0.295, 0.019, major_segs=32, minor_segs=8)
        pb_b.add_torus("mat_dome_frame", Vector((0, 0, wz - 0.024)), 0.285, 0.008, major_segs=28, minor_segs=6)

    # 6 heavy external steel bridge brackets straddling the glowing plasma waist (exact match to concept art!)
    for k in range(6):
        ang = k * (math.pi / 3.0)
        xf = Euler((0, 0, ang), "XYZ").to_matrix().to_4x4()
        pb_b.add_box("mat_dark_steel", Vector((0.335, 0.0, 0.04)), Vector((0.068, 0.064, 0.24)), xf=xf, bevel=0.008, segments=2)
        pb_b.add_box("mat_dome_frame", Vector((0.356, 0.0, 0.04)), Vector((0.036, 0.040, 0.20)), xf=xf, bevel=0.005)
        # Bolted upper & lower bracket feet gripping the white canister collars
        for bz in (-0.065, 0.145):
            pb_b.add_box("mat_dark_steel", Vector((0.346, 0.0, bz)), Vector((0.052, 0.078, 0.042)), xf=xf, bevel=0.006)
            pb_b.add_box("mat_accent_team", Vector((0.372, 0.0, bz)), Vector((0.012, 0.048, 0.018)), xf=xf)

    # =========================================================================
    # 3. UPPER WHITE-TITANIUM PRESSURIZED CANISTER DRUM (z = +0.13..+0.45, R = 0.34)
    # =========================================================================
    pb_b.add_frustum_ring("mat_dark_steel", 0.120, 0.150, 0.28, 0.345, 0.28, 0.352, segs=28)
    pb_b.add_cylinder("mat_hull_titanium", Vector((0, 0, 0.275)), 0.344, 0.344, 0.26, segs=28, uv_scale=0.9)
    # Chamfered upper shoulder bezel tapering cleanly toward dome rim
    pb_b.add_cylinder("mat_hull_titanium", Vector((0, 0, 0.435)), 0.344, 0.295, 0.065, segs=28, uv_scale=0.9)

    # 6 vertical panel ribs + 6 horizontal EVA grab-rail handles + hazard stripe bars!
    for k in range(6):
        ang = k * (math.pi / 3.0)
        xf = Euler((0, 0, ang), "XYZ").to_matrix().to_4x4()
        pb_b.add_box("mat_dark_steel", Vector((0.338, 0.0, 0.28)), Vector((0.026, 0.040, 0.26)), xf=xf, bevel=0.005)
        pb_b.add_box("mat_dome_frame", Vector((0.348, 0.0, 0.28)), Vector((0.016, 0.020, 0.24)), xf=xf, bevel=0.003)
        # Slanted shoulder strap climbing the upper chamfer
        pb_b.add_box("mat_dome_frame", Vector((0.318, 0.0, 0.435)), Vector((0.040, 0.042, 0.065)),
                     xf=xf, rot=Euler((0, math.radians(-35), 0), "XYZ"), bevel=0.004)

        # Mid-panel horizontal EVA grab rails + caution stripe bar at lower edge (offset 30°)
        h_ang = ang + math.pi / 6.0
        _add_u_handle(pb_b, 0.340, 0.335, h_ang, vertical=False)
        hxf = Euler((0, 0, h_ang), "XYZ").to_matrix().to_4x4()
        pb_b.add_box("mat_catwalk_gold", Vector((0.345, 0.0, 0.172)), Vector((0.012, 0.14, 0.022)), xf=hxf)
        for sx in (-0.045, 0.0, 0.045):
            pb_b.add_box("mat_dark_steel", Vector((0.350, sx, 0.172)), Vector((0.008, 0.018, 0.024)), xf=hxf)

    # =========================================================================
    # 4. TOP TRANSLUCENT PLASMA DOME + INTERNAL 3-RING COIL & 4 ELECTRODES (z = +0.44..+0.71)
    # =========================================================================
    # Machined dome seat bezel collar
    pb_b.add_frustum_ring("mat_dark_steel", 0.445, 0.485, 0.235, 0.298, 0.235, 0.288, segs=28)
    pb_b.add_frustum_ring("mat_dome_frame", 0.468, 0.495, 0.245, 0.288, 0.245, 0.278, segs=28)
    pb_b.add_cylinder("mat_dark_steel", Vector((0, 0, 0.455)), 0.25, 0.25, 0.04, segs=24)

    # Central miniature 3-ring plasma induction coil inside the dome
    pb_b.add_cylinder("mat_dark_steel", Vector((0, 0, 0.54)), 0.072, 0.068, 0.14, segs=18)
    for cz in (0.495, 0.535, 0.575):
        pb_b.add_torus("mat_3_emissive", Vector((0, 0, cz)), 0.078, 0.012, major_segs=20, minor_segs=6)
    pb_b.add_cylinder("mat_3_emissive", Vector((0, 0, 0.612)), 0.064, 0.056, 0.022, segs=16)

    # 4 surrounding miniature emitter anode posts + delicate arched glowing plasma filaments
    for k in range(4):
        ang = k * (math.pi * 0.5) + math.pi * 0.25
        xf = Euler((0, 0, ang), "XYZ").to_matrix().to_4x4()
        pb_b.add_cylinder("mat_dark_steel", Vector((0.155, 0.0, 0.505)), 0.036, 0.028, 0.075, segs=12, xf=xf)
        pb_b.add_torus("mat_dome_frame", Vector((0.155, 0.0, 0.51)), 0.034, 0.007, major_segs=14, minor_segs=5, xf=xf)
        pb_b.add_dome("mat_3_emissive", Vector((0.155, 0.0, 0.545)), 0.024, 0.9, segs=10, rings=5, xf=xf)
        # 2-segment arched glowing plasma arc from electrode tip up to central coil cap
        p0 = Vector((0.155, 0.0, 0.562))
        p1 = Vector((0.105, 0.015, 0.635))
        p2 = Vector((0.042, 0.0, 0.618))
        pb_b.add_strut("mat_3_emissive", p0, p1, 0.0085, 0.0075, segs=6, xf=xf)
        pb_b.add_strut("mat_3_emissive", p1, p2, 0.0075, 0.0085, segs=6, xf=xf)

    # Smooth translucent glowing dome hemisphere capping the top emitter chamber!
    pb_b.add_dome("mat_dome_glass", Vector((0, 0, 0.468)), 0.262, z_scale=0.92, segs=28, rings=12, lat_min=0.0)

    pb_b.build_object(parent=root)

    # =========================================================================
    # 5. HEAVY SEISMIC IMPACT RAMMER ANVIL FOOT (AnimPiston, strokes +-0.14 along Z -> Godot Y)
    # =========================================================================
    pb_p = PartBuilder("AnimPiston", mats)
    # Internal hydraulic rammer shaft sliding up into the lower canister core
    pb_p.add_cylinder("mat_dark_steel", Vector((0, 0, -0.22)), 0.155, 0.145, 0.36, segs=20)
    pb_p.add_cylinder("mat_dome_frame", Vector((0, 0, -0.35)), 0.195, 0.175, 0.10, segs=20)
    # Heavy solid brushed-steel / dark gunmetal seismic impact anvil puck at bottom
    pb_p.add_cylinder("mat_dark_steel", Vector((0, 0, -0.455)), 0.275, 0.265, 0.135, segs=28, uv_scale=0.9)
    pb_p.add_frustum_ring("mat_dome_frame", -0.525, -0.495, 0.20, 0.270, 0.20, 0.278, segs=28)
    pb_p.add_cylinder("mat_3_emissive", Vector((0, 0, -0.528)), 0.16, 0.14, 0.018, segs=20)

    pb_p.build_object(parent=root, location=Vector((0.0, 0.0, 0.0)))
    return root


# =============================================================================
# MAIN EXPORT & OPTIONAL CYCLES PREVIEW
# =============================================================================

def main():
    clear_scene()
    mats = create_biosphere_materials()
    build_thumper_biosphere(mats)
    export_glb_and_blend("thumper_biosphere")
    if RENDER_PREVIEWS:
        out_png = os.path.join(PREVIEW_DIR, "thumper_biosphere_preview.png")
        render_closeup_preview(
            "thumper_biosphere", build_thumper_biosphere, False, out_png,
            cam_loc=Vector((1.35, -1.65, 0.95)), target=Vector((0.0, 0.0, 0.12)),
            res_x=640, res_y=640, samples=24,
        )


if __name__ == "__main__":
    main()
