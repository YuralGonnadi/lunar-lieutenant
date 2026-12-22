"""
Hub 2 (Vulcan Ironworks) Hero Pylon Package:
  assets/models/pylon_ironworks.{blend,glb}
    - 8-pointed starburst stealth armored base plinth (buried cleanly to z = -0.17)
    - 03. STEALTH ARMOR: tall tapered faceted monolith spire with 4 recessed vertical glowing energy channels
    - 02. OUTRIGGERS: 4 cantilevered armored outrigger booms with under-slung truss struts & double-ended plasma spike tips
    - 01. APEX ENERGY EMITTER: 3 sweeping inward-curving boomerang containment claws with lightning pins cradling a suspended rotating plasma orb (AnimSpinner at z = 2.02)

Run via:
  "C:\Program Files\Blender Foundation\Blender 5.0\blender.exe" --background --python tools/build_pylon_ironworks.py -- --render-previews
"""

import math
import os
import sys
import bpy
from mathutils import Vector, Matrix, Euler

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


def _make_pylon_ironworks_materials() -> dict:
    mats = create_ironworks_materials()
    bio = create_biosphere_materials()
    mats["mat_dome_glass"] = bio["mat_dome_glass"]
    return mats


def build_pylon_ironworks(mats: dict):
    if "mat_dome_glass" not in mats:
        mats = dict(mats)
        mats["mat_dome_glass"] = create_biosphere_materials()["mat_dome_glass"]
    root = _make_root("PylonIronworksRoot")
    pb_b = PartBuilder("Mesh", mats)

    oct_rot = Euler((0, 0, math.pi / 8.0), "XYZ")
    oct_xf = oct_rot.to_matrix().to_4x4()

    # =========================================================================
    # 1. 8-POINTED STARBURST BRUTALIST STEALTH BASE (z = -0.17..0.44, R ~ 1.04)
    # =========================================================================
    # Buried dark-steel octagonal core foundation slab
    pb_b.add_cylinder("mat_dark_steel", Vector((0, 0, -0.05)), 0.78, 0.72, 0.24, segs=8, rot=oct_rot, smooth=False, uv_scale=0.75)
    pb_b.add_cylinder("mat_citadel_armor", Vector((0, 0, 0.19)), 0.68, 0.50, 0.28, segs=8, rot=oct_rot, smooth=False, uv_scale=0.8)

    # 8 radial pointed starburst armored fins (4 primary slightly longer at 0°/90°, 4 secondary at 45°)
    for k in range(8):
        ang = k * (math.pi * 0.25)
        is_primary = (k % 2 == 0)
        tip_r = 1.04 if is_primary else 0.94
        root_r = 0.44 if is_primary else 0.46
        w_root = 0.34 if is_primary else 0.28
        w_tip = 0.10 if is_primary else 0.085
        xf = Euler((0, 0, ang), "XYZ").to_matrix().to_4x4()

        # Buried lower dark-steel star skirt beneath each fin (z = -0.16..0.06)
        pb_b.add_tapered_prism(
            "mat_dark_steel",
            Vector((root_r, 0.0, 0.08)), Vector((root_r, 0.0, -0.16)), w_root * 1.04, w_root * 1.08,
            Vector((tip_r, 0.0, 0.05)), Vector((tip_r + 0.03, 0.0, -0.16)), w_tip * 1.10, w_tip * 1.25,
            Vector((0.0, 1.0, 0.0)), xf=xf, bevel=0.012, segments=2, uv_scale=0.85,
        )
        # Sloped faceted stealth armor star deck climbing smoothly toward spire root
        pb_b.add_tapered_prism(
            "mat_citadel_armor",
            Vector((root_r - 0.04, 0.0, 0.36 if is_primary else 0.31)), Vector((root_r, 0.0, 0.05)), w_root * 0.88, w_root * 1.02,
            Vector((tip_r - 0.02, 0.0, 0.10)), Vector((tip_r, 0.0, 0.03)), w_tip * 0.88, w_tip * 1.05,
            Vector((0.0, 1.0, 0.0)), xf=xf, bevel=0.014, segments=2, uv_scale=0.88,
        )

        # Recessed glowing trapezoidal energy channel inset along each starburst ridge crest
        ridge_len = (tip_r - root_r) * 0.62
        ridge_mid = root_r + (tip_r - root_r) * 0.48
        ridge_z = 0.22 if is_primary else 0.195
        ridge_pitch = math.radians(24.0 if is_primary else 20.0)
        pb_b.add_box("mat_dark_steel", Vector((ridge_mid, 0.0, ridge_z)), Vector((ridge_len, 0.105, 0.045)),
                     xf=xf, rot=Euler((0, ridge_pitch, 0), "XYZ"), bevel=0.006)
        pb_b.add_box("mat_3_emissive", Vector((ridge_mid, 0.0, ridge_z + 0.016)), Vector((ridge_len * 0.84, 0.058, 0.022)),
                     xf=xf, rot=Euler((0, ridge_pitch, 0), "XYZ"))

        # Subtle glowing rim slits on outer side walls of primary star tips
        if is_primary:
            for sy in (-0.11, 0.11):
                pb_b.add_box("mat_3_emissive", Vector((tip_r - 0.22, sy, 0.055)), Vector((0.18, 0.018, 0.024)),
                             xf=xf, rot=Euler((0, 0, math.radians(-14.0 if sy > 0 else 14.0)), "XYZ"))
            # Stepped armored shoulder collar climbing from base into central monolith spire
            pb_b.add_tapered_prism(
                "mat_citadel_armor",
                Vector((0.36, 0.0, 0.56)), Vector((0.38, 0.0, 0.32)), 0.16, 0.22,
                Vector((0.64, 0.0, 0.28)), Vector((0.62, 0.0, 0.18)), 0.20, 0.26,
                Vector((0.0, 1.0, 0.0)), xf=xf, bevel=0.012, segments=2, uv_scale=0.9,
            )
            pb_b.add_box("mat_accent_team", Vector((0.49, 0.0, 0.43)), Vector((0.14, 0.052, 0.028)),
                         xf=xf, rot=Euler((0, math.radians(38.0), 0), "XYZ"))

    # =========================================================================
    # 2. 03. STEALTH ARMOR — TALL TAPERED FACETED MONOLITH SPIRE (z = 0.34..1.58)
    # =========================================================================
    pb_b.add_cylinder("mat_citadel_armor", Vector((0, 0, 0.94)), 0.46, 0.26, 1.20, segs=8, rot=oct_rot, smooth=False, uv_scale=0.88)

    # 4 raised chamfered diagonal armor ribs + 4 tall recessed glowing vertical energy channels
    for k in range(4):
        ang = k * (math.pi * 0.5)
        xf = Euler((0, 0, ang), "XYZ").to_matrix().to_4x4()

        # Tall vertical recessed glowing energy conduit running up each cardinal spire face (z = 0.46..1.38)
        spire_pitch = math.radians(-9.5)
        pb_b.add_box("mat_dark_steel", Vector((0.345, 0.0, 0.92)), Vector((0.068, 0.145, 0.90)),
                     xf=xf, rot=Euler((0, spire_pitch, 0), "XYZ"), bevel=0.008, segments=2)
        pb_b.add_box("mat_3_emissive", Vector((0.376, 0.0, 0.92)), Vector((0.022, 0.064, 0.80)),
                     xf=xf, rot=Euler((0, spire_pitch, 0), "XYZ"))
        for sy in (-0.056, 0.056):
            pb_b.add_box("mat_dome_frame", Vector((0.374, sy, 0.92)), Vector((0.026, 0.020, 0.84)),
                         xf=xf, rot=Euler((0, spire_pitch, 0), "XYZ"), bevel=0.003)

        # Raised chamfered diagonal corner armor spine climbing along 45° edges
        d_ang = ang + math.pi * 0.25
        dxf = Euler((0, 0, d_ang), "XYZ").to_matrix().to_4x4()
        pb_b.add_strut("mat_dark_steel", Vector((0.43, 0.0, 0.40)), Vector((0.265, 0.0, 1.48)), 0.048, 0.032, segs=6, xf=dxf)
        pb_b.add_strut("mat_citadel_armor", Vector((0.45, 0.0, 0.42)), Vector((0.278, 0.0, 1.46)), 0.028, 0.020, segs=6, xf=dxf)

    # Stepped octagonal armored outrigger collar hub (z = 1.44..1.72)
    pb_b.add_cylinder("mat_dark_steel", Vector((0, 0, 1.54)), 0.34, 0.32, 0.18, segs=8, rot=oct_rot, smooth=False)
    pb_b.add_cylinder("mat_citadel_armor", Vector((0, 0, 1.66)), 0.30, 0.25, 0.10, segs=8, rot=oct_rot, smooth=False)
    pb_b.add_torus("mat_3_emissive", Vector((0, 0, 1.57)), 0.33, 0.014, major_segs=24, minor_segs=6)
    pb_b.add_torus("mat_3_emissive", Vector((0, 0, 1.71)), 0.245, 0.014, major_segs=24, minor_segs=6)

    # =========================================================================
    # 3. 02. OUTRIGGERS — 4 CANTILEVERED ARMS + DOUBLE-ENDED PLASMA SPIKES
    # =========================================================================
    for k in range(4):
        d_ang = k * (math.pi * 0.5) + math.pi * 0.25
        dxf = Euler((0, 0, d_ang), "XYZ").to_matrix().to_4x4()

        # Horizontal cantilevered stealth-armor boom arm (R = 0.26..0.68 at z = 1.54)
        pb_b.add_tapered_prism(
            "mat_citadel_armor",
            Vector((0.26, 0.0, 1.61)), Vector((0.26, 0.0, 1.48)), 0.125, 0.115,
            Vector((0.68, 0.0, 1.58)), Vector((0.68, 0.0, 1.50)), 0.088, 0.080,
            Vector((0.0, 1.0, 0.0)), xf=dxf, bevel=0.010, segments=2, uv_scale=1.0,
        )
        # Glowing top conduit strip running out along each outrigger boom
        pb_b.add_box("mat_3_emissive", Vector((0.47, 0.0, 1.60)), Vector((0.36, 0.032, 0.018)),
                     xf=dxf, rot=Euler((0, math.radians(4.0), 0), "XYZ"))
        # Under-slung diagonal dark-steel support strut + cross-tie truss bracing the arm into the spire
        pb_b.add_strut("mat_dark_steel", Vector((0.28, 0.0, 1.24)), Vector((0.62, 0.0, 1.50)), 0.024, 0.018, segs=8, xf=dxf)
        pb_b.add_strut("mat_dome_frame", Vector((0.44, 0.0, 1.38)), Vector((0.46, 0.0, 1.51)), 0.014, 0.014, segs=6, xf=dxf)

        # Outrigger tip octagonal emitter collar + double-ended pointed plasma discharge spikes (+Z & -Z!)
        tip_c = Vector((0.71, 0.0, 1.54))
        pb_b.add_cylinder("mat_citadel_armor", tip_c, 0.105, 0.095, 0.10, segs=8, xf=dxf, rot=oct_rot, smooth=False)
        pb_b.add_frustum_ring("mat_dome_frame", 1.57, 1.605, 0.055, 0.095, 0.055, 0.090, segs=8, xf=dxf @ Matrix.Translation(Vector((0.71, 0.0, 0.0))))
        # Upper plasma discharge spire (+Z)
        pb_b.add_cylinder("mat_3_emissive", tip_c + Vector((0.0, 0.0, 0.13)), 0.048, 0.008, 0.18, segs=10, xf=dxf)
        pb_b.add_strut("mat_dome_frame", tip_c + Vector((0.0, 0.0, 0.06)), tip_c + Vector((0.0, 0.0, 0.26)), 0.012, 0.005, segs=6, xf=dxf)
        # Lower plasma discharge spire (-Z)
        pb_b.add_cylinder("mat_3_emissive", tip_c + Vector((0.0, 0.0, -0.12)), 0.008, 0.044, 0.16, segs=10, xf=dxf)
        pb_b.add_strut("mat_dome_frame", tip_c + Vector((0.0, 0.0, -0.05)), tip_c + Vector((0.0, 0.0, -0.23)), 0.010, 0.004, segs=6, xf=dxf)

    # =========================================================================
    # 4. 01. APEX ENERGY EMITTER — 3-PRONGED CONTAINMENT CLAW CROWN (z = 1.68..2.48)
    # =========================================================================
    # Glowing circular plasma projector basin at the floor of the containment crown
    pb_b.add_cylinder("mat_dark_steel", Vector((0, 0, 1.74)), 0.25, 0.27, 0.10, segs=18, smooth=False)
    pb_b.add_cylinder("mat_3_emissive", Vector((0, 0, 1.795)), 0.19, 0.19, 0.035, segs=18)
    pb_b.add_frustum_ring("mat_dome_frame", 1.77, 1.815, 0.18, 0.26, 0.18, 0.24, segs=18)

    # Three dramatic boomerang-shaped faceted stealth containment prongs (120° apart, matching concept art!)
    for k in range(3):
        ang = k * (2.0 * math.pi / 3.0) + math.radians(30.0)
        cxf = Euler((0, 0, ang), "XYZ").to_matrix().to_4x4()

        # Lower outward-sweeping claw knee (R = 0.22..0.38, z = 1.72..2.02)
        pb_b.add_tapered_prism(
            "mat_citadel_armor",
            Vector((0.22, 0.0, 1.72)), Vector((0.30, 0.0, 1.72)), 0.13, 0.14,
            Vector((0.31, 0.0, 2.02)), Vector((0.40, 0.0, 2.02)), 0.11, 0.13,
            Vector((0.0, 1.0, 0.0)), xf=cxf, bevel=0.012, segments=2, uv_scale=1.0,
        )
        # Upper inward-curving tapered containment prong blade (R = 0.38..0.21, z = 2.02..2.44)
        pb_b.add_tapered_prism(
            "mat_citadel_armor",
            Vector((0.31, 0.0, 2.00)), Vector((0.40, 0.0, 2.00)), 0.11, 0.13,
            Vector((0.20, 0.0, 2.43)), Vector((0.26, 0.0, 2.41)), 0.055, 0.068,
            Vector((0.0, 1.0, 0.0)), xf=cxf, bevel=0.010, segments=2, uv_scale=1.0,
        )
        # Inner dark-steel containment rail & glowing emitter strip facing inward toward the plasma orb
        pb_b.add_strut("mat_dark_steel", Vector((0.30, 0.0, 2.02)), Vector((0.20, 0.0, 2.40)), 0.028, 0.018, segs=6, xf=cxf)
        pb_b.add_box("mat_3_emissive", Vector((0.36, 0.0, 2.02)), Vector((0.022, 0.048, 0.24)),
                     xf=cxf, rot=Euler((0, math.radians(-16.0), 0), "XYZ"))
        pb_b.add_box("mat_accent_team", Vector((0.33, 0.0, 1.88)), Vector((0.032, 0.062, 0.16)),
                     xf=cxf, rot=Euler((0, math.radians(16.0), 0), "XYZ"))
        # Slender apex lightning needle & glowing corona pin at each claw tip
        pb_b.add_strut("mat_dome_frame", Vector((0.225, 0.0, 2.41)), Vector((0.21, 0.0, 2.58)), 0.011, 0.005, segs=6, xf=cxf)
        pb_b.add_dome("mat_3_emissive", Vector((0.21, 0.0, 2.59)), 0.022, 1.2, segs=8, rings=4, lat_min=-math.pi * 0.5, xf=cxf)

    pb_b.build_object(parent=root)

    # =========================================================================
    # 5. SUSPENDED ROTATING APEX PLASMA ORB & GYRO ARCS (AnimSpinner at z = 2.06)
    # =========================================================================
    pb_s = PartBuilder("AnimSpinner", mats)
    # Intense bright core + frosted plasma containment shell
    pb_s.add_dome("mat_3_emissive", Vector((0, 0, 0.0)), 0.125, 1.0, segs=18, rings=8, lat_min=-math.pi * 0.5)
    pb_s.add_dome("mat_dome_glass", Vector((0, 0, 0.0)), 0.185, 1.0, segs=22, rings=10, lat_min=-math.pi * 0.5)
    # Twin fast-spinning magnetic plasma filament rings hugging the suspended orb
    pb_s.add_torus("mat_3_emissive", Vector((0, 0, 0.0)), 0.215, 0.011, major_segs=24, minor_segs=6,
                   rot=Euler((math.radians(48), math.radians(24), 0.0), "XYZ"))
    pb_s.add_torus("mat_dome_frame", Vector((0, 0, 0.0)), 0.225, 0.009, major_segs=24, minor_segs=6,
                   rot=Euler((math.radians(-52), math.radians(32), 0.0), "XYZ"))

    pb_s.build_object(parent=root, location=Vector((0.0, 0.0, 2.06)))
    return root


# =============================================================================
# MAIN EXPORT & OPTIONAL CYCLES PREVIEW
# =============================================================================

def main():
    clear_scene()
    mats = _make_pylon_ironworks_materials()
    build_pylon_ironworks(mats)
    export_glb_and_blend("pylon_ironworks")
    if RENDER_PREVIEWS:
        out_png = os.path.join(PREVIEW_DIR, "pylon_ironworks_preview.png")
        render_closeup_preview(
            "pylon_ironworks", build_pylon_ironworks, True, out_png,
            cam_loc=Vector((2.75, -3.55, 2.45)), target=Vector((0.0, 0.0, 1.18)),
            res_x=640, res_y=640, samples=24,
        )


if __name__ == "__main__":
    main()
