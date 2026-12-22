"""
Batch 1 (HERO REBUILD) — Defense & Heavy Artillery Models (7 models):
  - antiair_ironworks
  - offense_biosphere, offense_ironworks
  - mortar_biosphere, mortar_ironworks
  - shield_biosphere, shield_ironworks

Engineered to full AntiAir / Hub / Core hero detail parity (11k-18k tris each):
  - 3-tier forms (primary mass + secondary mechanical sub-assemblies + micro-hardware)
  - Machined ring gears, bolted buttresses, hydraulic recoil/elevation pistons, fluted shrouds
  - ZERO unframed neon slabs: every team accent and emissive sits recessed inside a dark-steel bezel.

Run via:
  "C:\Program Files\Blender Foundation\Blender 5.0\blender.exe" --background --python tools/build_defense_models.py -- --render-previews
"""

import math
import os
import sys
import bpy
from mathutils import Vector, Matrix, Euler

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from ll_blender_kit import (
    PartBuilder, PREVIEW_DIR, add_biosphere_base, add_ironworks_base,
    render_closeup_preview, run_batch,
)

ARGV = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
RENDER_PREVIEWS = "--render-previews" in ARGV


def _make_root(name: str):
    r = bpy.data.objects.new(name, None)
    bpy.context.scene.collection.objects.link(r)
    return r


def _add_recessed_bezel_strip(pb: PartBuilder, center: Vector, size: Vector, xf: Matrix = None,
                              rot: Euler = None, accent_mat: str = "mat_accent_team",
                              emis_mat: str = "mat_3_emissive", axis: str = "z"):
    """Recesses a crisp narrow team accent + thin glowing core inside a beveled dark-steel bezel."""
    local_xf = Matrix.Translation(center) @ (rot.to_matrix().to_4x4() if rot else Matrix.Identity(4))
    full_xf = (xf @ local_xf) if xf is not None else local_xf
    sx, sy, sz = size.x, size.y, size.z
    pb.add_box("mat_dark_steel", Vector((0, 0, 0)), Vector((sx, sy, sz)), xf=full_xf, bevel=min(sx, sy, sz) * 0.14)
    if axis == "z":
        pb.add_box(accent_mat, Vector((0, 0, sz * 0.36)), Vector((sx * 0.78, sy * 0.80, sz * 0.38)), xf=full_xf, bevel=0.003)
        pb.add_box(emis_mat, Vector((0, 0, sz * 0.56)), Vector((sx * 0.28, sy * 0.58, sz * 0.22)), xf=full_xf)
    elif axis == "x":
        pb.add_box(accent_mat, Vector((sx * 0.36, 0, 0)), Vector((sx * 0.38, sy * 0.80, sz * 0.72)), xf=full_xf, bevel=0.003)
        pb.add_box(emis_mat, Vector((sx * 0.56, 0, 0)), Vector((sx * 0.22, sy * 0.58, sz * 0.30)), xf=full_xf)
    elif axis == "y":
        pb.add_box(accent_mat, Vector((0, sy * 0.36, 0)), Vector((sx * 0.80, sy * 0.38, sz * 0.72)), xf=full_xf, bevel=0.003)
        pb.add_box(emis_mat, Vector((0, sy * 0.56, 0)), Vector((sx * 0.58, sy * 0.22, sz * 0.30)), xf=full_xf)


# =============================================================================
# 1. ANTIAIR — IRONWORKS (Hero armored twin 6-barrel rotary flak battery)
# =============================================================================

def build_antiair_ironworks(mats: dict):
    root = _make_root("AntiAirIronworksRoot")
    pb_base = PartBuilder("Mesh", mats)
    add_ironworks_base(pb_base, radius=0.98, top_z=0.38, buttresses=8)
    pb_base.build_object(parent=root)

    pb_t = PartBuilder("AnimTurret", mats)
    # Multi-stepped octagonal armored slewing neck & bolted yoke cradle
    pb_t.add_cylinder("mat_dark_steel", Vector((0, 0, 0.045)), 0.49, 0.46, 0.13, segs=24)
    pb_t.add_frustum_ring("mat_citadel_armor", 0.05, 0.14, 0.34, 0.48, 0.32, 0.42, segs=16, smooth=False)
    pb_t.add_frustum_ring("mat_dome_frame", 0.13, 0.165, 0.28, 0.425, 0.28, 0.405, segs=16, smooth=False)
    for k in range(8):
        a = k * (math.pi * 0.25)
        bxf = Euler((0, 0, a), "XYZ").to_matrix().to_4x4()
        pb_t.add_cylinder("mat_dome_frame", Vector((0.405, 0, 0.14)), 0.015, 0.015, 0.032, segs=6, xf=bxf)

    # Heavy yoke cradle base plate
    pb_t.add_box("mat_dark_steel", Vector((0, 0.02, 0.195)), Vector((0.60, 0.62, 0.12)), bevel=0.020, segments=2)
    pb_t.add_box("mat_dome_frame", Vector((0, 0.02, 0.228)), Vector((0.50, 0.54, 0.042)), bevel=0.008)

    # Brutalist sloped central fire-control core with overhanging brow hood
    pb_t.add_box("mat_dark_steel", Vector((0, 0.04, 0.39)), Vector((0.40, 0.58, 0.34)), bevel=0.022, segments=2)
    pb_t.add_tapered_prism(
        "mat_citadel_armor",
        Vector((0, -0.24, 0.29)), Vector((0, -0.20, 0.55)), 0.38, 0.30,
        Vector((0, 0.30, 0.29)), Vector((0, 0.30, 0.58)), 0.42, 0.34,
        Vector((1, 0, 0)), bevel=0.024, segments=2,
    )
    # Overhanging armored brow hood & recessed dorsal crest bezel
    pb_t.add_box("mat_citadel_armor", Vector((0, -0.02, 0.59)), Vector((0.32, 0.46, 0.085)),
                 rot=Euler((math.radians(9), 0, 0), "XYZ"), bevel=0.016, segments=2)
    _add_recessed_bezel_strip(pb_t, Vector((0, 0.01, 0.635)), Vector((0.20, 0.28, 0.032)),
                              rot=Euler((math.radians(9), 0, 0), "XYZ"), axis="z")

    # Side armor cheek fairings & bolted bearing bosses
    for sx in (-1.0, 1.0):
        pb_t.add_box("mat_citadel_armor", Vector((sx * 0.21, 0.04, 0.40)), Vector((0.065, 0.44, 0.26)), bevel=0.014, segments=2)
        pb_t.add_box("mat_dome_frame", Vector((sx * 0.238, -0.05, 0.37)), Vector((0.032, 0.17, 0.11)), bevel=0.006)
        pb_t.add_box("mat_dark_steel", Vector((sx * 0.295, 0.0, 0.42)), Vector((0.12, 0.26, 0.22)), bevel=0.016, segments=2)
        pb_t.add_cylinder("mat_dome_frame", Vector((sx * 0.345, 0.0, 0.42)), 0.10, 0.10, 0.055, segs=16,
                          rot=Euler((0, math.radians(90), 0), "XYZ"))
        # Hydraulic elevation actuator (dark cylinder + brushed chrome rod)
        p_b = Vector((sx * 0.275, -0.19, 0.205))
        p_m = Vector((sx * 0.36, -0.23, 0.315))
        p_top = Vector((sx * 0.44, -0.26, 0.415))
        pb_t.add_strut("mat_dark_steel", p_b, p_m, 0.034, 0.032, segs=12)
        pb_t.add_strut("mat_dome_frame", p_m, p_top, 0.020, 0.020, segs=12)

    # Recessed front dual-lens electro-optical targeting visor
    pb_t.add_box("mat_dark_steel", Vector((0, -0.275, 0.425)), Vector((0.28, 0.12, 0.20)), bevel=0.016, segments=2)
    pb_t.add_box("mat_dome_frame", Vector((0, -0.31, 0.43)), Vector((0.23, 0.06, 0.16)), bevel=0.010)
    pb_t.add_cylinder("mat_dark_steel", Vector((-0.048, -0.338, 0.43)), 0.056, 0.048, 0.046, segs=16,
                      rot=Euler((math.radians(90), 0, 0), "XYZ"))
    pb_t.add_cylinder("mat_3_emissive", Vector((-0.048, -0.358, 0.43)), 0.036, 0.036, 0.018, segs=16,
                      rot=Euler((math.radians(90), 0, 0), "XYZ"))
    pb_t.add_cylinder("mat_dark_steel", Vector((0.064, -0.338, 0.44)), 0.032, 0.028, 0.04, segs=12,
                      rot=Euler((math.radians(90), 0, 0), "XYZ"))
    pb_t.add_cylinder("mat_3_emissive", Vector((0.064, -0.356, 0.44)), 0.018, 0.018, 0.015, segs=12,
                      rot=Euler((math.radians(90), 0, 0), "XYZ"))

    # Rear louvered cooling exhaust pack + dual whip aerials
    pb_t.add_box("mat_dark_steel", Vector((0, 0.33, 0.40)), Vector((0.32, 0.14, 0.25)), bevel=0.018, segments=2)
    for k in range(4):
        pb_t.add_box("mat_dome_frame", Vector((0, 0.402, 0.315 + k * 0.05)), Vector((0.24, 0.024, 0.018)),
                     rot=Euler((math.radians(-22), 0, 0), "XYZ"), bevel=0.003)
    pb_t.add_box("mat_3_emissive", Vector((0, 0.392, 0.505)), Vector((0.14, 0.018, 0.020)))
    for ax in (-0.115, 0.115):
        pb_t.add_cylinder("mat_dark_steel", Vector((ax, 0.22, 0.60)), 0.024, 0.018, 0.075, segs=10)
        pb_t.add_strut("mat_dome_frame", Vector((ax, 0.22, 0.63)), Vector((ax, 0.22, 0.90 if ax < 0 else 0.78)), 0.008, 0.004, segs=8)
        pb_t.add_cylinder("mat_3_emissive", Vector((ax, 0.22, 0.908 if ax < 0 else 0.788)), 0.012, 0.012, 0.018, segs=8)

    # Transverse trunnion axle
    pb_t.add_cylinder("mat_dark_steel", Vector((0, 0, 0.42)), 0.108, 0.108, 0.98, segs=20,
                      rot=Euler((0, math.radians(90), 0), "XYZ"))
    pb_t.add_cylinder("mat_dome_frame", Vector((0, 0, 0.42)), 0.132, 0.132, 0.64, segs=20,
                      rot=Euler((0, math.radians(90), 0), "XYZ"))

    # Twin flanking armored 6-barrel rotary flak pods (pitched 32 deg toward -Y)
    pitch = math.radians(32.0)
    pod_rot = Euler((math.radians(90.0) - pitch, 0.0, 0.0), "XYZ")
    for sx in (-1.0, 1.0):
        pxf = Matrix.Translation(Vector((sx * 0.50, 0.0, 0.42))) @ pod_rot.to_matrix().to_4x4()
        # Stepped rear ammo drum + concentric hub + 8 perimeter bolts
        pb_t.add_cylinder("mat_dark_steel", Vector((0, 0, -0.22)), 0.19, 0.21, 0.16, segs=24, xf=pxf)
        pb_t.add_cylinder("mat_dome_frame", Vector((0, 0, -0.31)), 0.138, 0.168, 0.055, segs=20, xf=pxf)
        pb_t.add_cylinder("mat_dark_steel", Vector((0, 0, -0.342)), 0.085, 0.105, 0.038, segs=16, xf=pxf)
        pb_t.add_torus("mat_dome_frame", Vector((0, 0, -0.295)), 0.158, 0.014, major_segs=24, minor_segs=6, xf=pxf)
        for k in range(8):
            a = k * (math.pi * 0.25)
            pb_t.add_cylinder("mat_dome_frame", Vector((math.cos(a) * 0.172, math.sin(a) * 0.172, -0.28)),
                            0.013, 0.013, 0.03, segs=6, xf=pxf)

        # Faceted multi-rib armored receiver shroud
        pb_t.add_cylinder("mat_citadel_armor", Vector((0, 0, 0.075)), 0.215, 0.208, 0.45, segs=16, xf=pxf, smooth=False)
        pb_t.add_frustum_ring("mat_dark_steel", -0.165, -0.115, 0.19, 0.23, 0.19, 0.23, segs=16, xf=pxf, smooth=False)
        pb_t.add_frustum_ring("mat_dome_frame", 0.275, 0.318, 0.185, 0.228, 0.185, 0.222, segs=16, xf=pxf, smooth=False)
        for ang_deg in (0, 90, 180, 270):
            rxf = pxf @ Euler((0, 0, math.radians(ang_deg)), "XYZ").to_matrix().to_4x4()
            pb_t.add_box("mat_citadel_armor", Vector((0.212, 0, 0.075)), Vector((0.052, 0.10, 0.39)), xf=rxf, bevel=0.011, segments=2)
        for ang_deg in (45, 135, 225, 315):
            rxf = pxf @ Euler((0, 0, math.radians(ang_deg)), "XYZ").to_matrix().to_4x4()
            pb_t.add_box("mat_dark_steel", Vector((0.208, 0, 0.075)), Vector((0.028, 0.058, 0.33)), xf=rxf, bevel=0.005)
        # Recessed dorsal bezel trim strip
        _add_recessed_bezel_strip(pb_t, Vector((0, 0.236, 0.09)), Vector((0.095, 0.030, 0.28)), xf=pxf, axis="y")

        # Fluted forward cooling shroud (3 rings + 12 radial flutes)
        pb_t.add_cylinder("mat_dark_steel", Vector((0, 0, 0.39)), 0.182, 0.166, 0.18, segs=20, xf=pxf)
        for k in range(3):
            rz = 0.335 + k * 0.052
            rr = 0.200 - k * 0.006
            pb_t.add_frustum_ring("mat_dome_frame", rz - 0.016, rz + 0.016, 0.145, rr, 0.145, rr, segs=20, xf=pxf)
        for k in range(12):
            fxf = pxf @ Euler((0, 0, k * (math.pi / 6.0)), "XYZ").to_matrix().to_4x4()
            pb_t.add_box("mat_dark_steel", Vector((0.180, 0, 0.395)), Vector((0.028, 0.024, 0.15)), xf=fxf, bevel=0.003)
        pb_t.add_cylinder("mat_dark_steel", Vector((0, 0, 0.485)), 0.158, 0.150, 0.028, segs=20, xf=pxf)

        # 6 heavy rotary barrels + central spindle + dual clamp collars + muzzle brakes
        for k in range(6):
            a = k * (math.pi / 3.0) + math.pi / 6.0
            bx, by = math.cos(a) * 0.090, math.sin(a) * 0.090
            pb_t.add_cylinder("mat_dark_steel", Vector((bx, by, 0.785)), 0.025, 0.023, 0.63, segs=12, xf=pxf)
            pb_t.add_cylinder("mat_dome_frame", Vector((bx, by, 1.095)), 0.029, 0.027, 0.068, segs=12, xf=pxf)
            pb_t.add_cylinder("mat_dark_steel", Vector((bx, by, 1.132)), 0.022, 0.018, 0.018, segs=10, xf=pxf)
        pb_t.add_cylinder("mat_dome_frame", Vector((0, 0, 0.75)), 0.032, 0.026, 0.56, segs=12, xf=pxf)
        for cz, thick in ((0.76, 0.056), (1.00, 0.062)):
            pb_t.add_frustum_ring("mat_dome_frame", cz - thick * 0.5, cz + thick * 0.5, 0.055, 0.136, 0.055, 0.136, segs=20, xf=pxf)
            pb_t.add_torus("mat_dark_steel", Vector((0, 0, cz)), 0.136, 0.009, major_segs=20, minor_segs=6, xf=pxf)

    pb_t.build_object(parent=root, location=Vector((0.0, 0.0, 0.38)))
    return root


# =============================================================================
# 2. OFFENSE HUB — HEAVY RAILGUN ARTILLERY (HERO REBUILD)
# =============================================================================

def build_offense_biosphere(mats: dict):
    root = _make_root("OffenseBiosphereRoot")
    pb_b = PartBuilder("Mesh", mats)
    add_biosphere_base(pb_b, radius=1.02, top_z=0.44, legs=4, has_conduit=True)
    pb_b.build_object(parent=root)

    pb_t = PartBuilder("AnimTurret", mats)
    # 1. Stepped slewing turntable neck + bolted collar flange
    pb_t.add_cylinder("mat_dark_steel", Vector((0, 0, 0.05)), 0.58, 0.54, 0.14, segs=32)
    pb_t.add_frustum_ring("mat_hull_titanium", 0.06, 0.16, 0.38, 0.56, 0.36, 0.50, segs=32)
    pb_t.add_frustum_ring("mat_dome_frame", 0.15, 0.18, 0.34, 0.505, 0.34, 0.49, segs=28)
    for k in range(12):
        a = k * (math.pi / 6.0)
        bxf = Euler((0, 0, a), "XYZ").to_matrix().to_4x4()
        pb_t.add_cylinder("mat_dome_frame", Vector((0.485, 0, 0.165)), 0.015, 0.015, 0.028, segs=6, xf=bxf)

    # 2. Sculpted multi-layer NASA titanium casemate with sloped glacis & side armor cheeks
    pb_t.add_box("mat_dark_steel", Vector((0, 0.08, 0.25)), Vector((0.76, 0.90, 0.16)), bevel=0.024, segments=2)
    pb_t.add_tapered_prism(
        "mat_hull_titanium",
        Vector((0, -0.34, 0.24)), Vector((0, -0.26, 0.54)), 0.72, 0.56,
        Vector((0, 0.52, 0.24)), Vector((0, 0.48, 0.58)), 0.76, 0.60,
        Vector((1, 0, 0)), bevel=0.036, segments=2,
    )
    # Recessed dark-bezel dorsal hatch + narrow framed team/emissive status strip
    pb_t.add_box("mat_dome_frame", Vector((0, 0.10, 0.575)), Vector((0.42, 0.48, 0.042)), bevel=0.008)
    _add_recessed_bezel_strip(pb_t, Vector((0, 0.08, 0.602)), Vector((0.28, 0.34, 0.032)), axis="z")
    # Chamfered side armor cheeks + recessed louver vents + bolt strips
    for sx in (-1.0, 1.0):
        pb_t.add_box("mat_hull_titanium", Vector((sx * 0.39, 0.10, 0.39)), Vector((0.085, 0.66, 0.25)), bevel=0.016, segments=2)
        pb_t.add_box("mat_dark_steel", Vector((sx * 0.432, 0.14, 0.39)), Vector((0.032, 0.38, 0.14)), bevel=0.006)
        for k in range(4):
            pb_t.add_box("mat_dome_frame", Vector((sx * 0.448, -0.01 + k * 0.095, 0.39)), Vector((0.018, 0.024, 0.10)),
                         rot=Euler((0, 0, sx * math.radians(24)), "XYZ"))
        for by in (-0.18, 0.38):
            pb_t.add_cylinder("mat_dome_frame", Vector((sx * 0.434, by, 0.34)), 0.014, 0.014, 0.024, segs=6,
                              rot=Euler((0, math.radians(90), 0), "XYZ"))
            pb_t.add_cylinder("mat_dome_frame", Vector((sx * 0.434, by, 0.44)), 0.014, 0.014, 0.024, segs=6,
                              rot=Euler((0, math.radians(90), 0), "XYZ"))

    # 3. Rear gold Kapton twin capacitor drums in dark saddle clamps + heat-sink fins + conduit loops
    pb_t.add_box("mat_dark_steel", Vector((0, 0.56, 0.34)), Vector((0.64, 0.28, 0.30)), bevel=0.022, segments=2)
    for sx in (-0.19, 0.19):
        pb_t.add_cylinder("mat_gold_foil", Vector((sx, 0.65, 0.37)), 0.118, 0.118, 0.28, segs=22,
                          rot=Euler((0, math.radians(90), 0), "XYZ"))
        for cx in (sx - 0.09, sx + 0.09):
            pb_t.add_frustum_ring("mat_dark_steel", -0.018, 0.018, 0.10, 0.132, 0.10, 0.132, segs=20,
                                  xf=Matrix.Translation(Vector((cx, 0.65, 0.37))) @ Euler((0, math.radians(90), 0), "XYZ").to_matrix().to_4x4())
        # Power conduit loop from capacitor into rear casemate
        pb_t.add_strut("mat_dome_frame", Vector((sx, 0.65, 0.48)), Vector((sx, 0.44, 0.54)), 0.018, 0.018, segs=8)
    for k in range(5):
        fx = -0.22 + k * 0.11
        pb_t.add_box("mat_dome_frame", Vector((fx, 0.71, 0.23)), Vector((0.022, 0.07, 0.12)), bevel=0.003)
    # Rear telemetry whip mast
    pb_t.add_cylinder("mat_dark_steel", Vector((-0.26, 0.38, 0.58)), 0.028, 0.020, 0.08, segs=10)
    pb_t.add_strut("mat_dome_frame", Vector((-0.26, 0.38, 0.61)), Vector((-0.26, 0.38, 1.02)), 0.010, 0.004, segs=8)
    pb_t.add_cylinder("mat_3_emissive", Vector((-0.26, 0.38, 1.03)), 0.015, 0.015, 0.022, segs=8)

    # 4. Side articulated electro-optical rangefinder pod (dual recessed lenses + micro dish)
    pb_t.add_box("mat_dark_steel", Vector((0.46, -0.10, 0.42)), Vector((0.18, 0.34, 0.22)), bevel=0.020, segments=2)
    pb_t.add_box("mat_hull_titanium", Vector((0.46, -0.10, 0.51)), Vector((0.15, 0.26, 0.06)), bevel=0.010)
    pb_t.add_cylinder("mat_dome_frame", Vector((0.43, -0.27, 0.42)), 0.056, 0.048, 0.045, segs=16,
                      rot=Euler((math.radians(90), 0, 0), "XYZ"))
    pb_t.add_cylinder("mat_3_emissive", Vector((0.43, -0.292, 0.42)), 0.036, 0.036, 0.018, segs=16,
                      rot=Euler((math.radians(90), 0, 0), "XYZ"))
    pb_t.add_cylinder("mat_dark_steel", Vector((0.51, -0.27, 0.435)), 0.028, 0.024, 0.036, segs=12,
                      rot=Euler((math.radians(90), 0, 0), "XYZ"))
    pb_t.add_cylinder("mat_3_emissive", Vector((0.51, -0.288, 0.435)), 0.016, 0.016, 0.014, segs=10,
                      rot=Euler((math.radians(90), 0, 0), "XYZ"))
    # Micro rangefinder dish on left cheek
    pb_t.add_strut("mat_dome_frame", Vector((-0.42, 0.04, 0.46)), Vector((-0.48, 0.04, 0.62)), 0.020, 0.016, segs=8)
    pb_t.add_lathe("mat_hull_titanium", [(0.02, 0.0), (0.09, 0.02), (0.14, 0.06)], segs=16,
                   center=Vector((-0.48, -0.02, 0.64)), rot=Euler((math.radians(82), 0, 0), "XYZ"))
    pb_t.add_cylinder("mat_3_emissive", Vector((-0.48, -0.10, 0.65)), 0.022, 0.018, 0.03, segs=10,
                      rot=Euler((math.radians(82), 0, 0), "XYZ"))

    # 5. Recessed gun mantlet & long twin-rail EM linear accelerator (20 deg toward -Y)
    g_xf = Matrix.Translation(Vector((0, -0.22, 0.39))) @ Euler((math.radians(70.0), 0, 0), "XYZ").to_matrix().to_4x4()
    pb_t.add_box("mat_dark_steel", Vector((0, 0, 0.06)), Vector((0.50, 0.34, 0.46)), xf=g_xf, bevel=0.028, segments=2)
    pb_t.add_frustum_ring("mat_dome_frame", 0.22, 0.29, 0.16, 0.25, 0.16, 0.24, segs=16, xf=g_xf)
    # Twin underside hydraulic recoil dampers
    for sx in (-0.15, 0.15):
        pb_t.add_cylinder("mat_dark_steel", Vector((sx, -0.17, 0.34)), 0.046, 0.044, 0.48, segs=14, xf=g_xf)
        pb_t.add_cylinder("mat_dome_frame", Vector((sx, -0.17, 0.68)), 0.028, 0.028, 0.32, segs=12, xf=g_xf)
        pb_t.add_box("mat_dome_frame", Vector((sx, -0.15, 0.84)), Vector((0.08, 0.09, 0.06)), xf=g_xf, bevel=0.008)

    # Twin chamfered titanium rail beams + side cooling ribs + bolted flange plates
    for sx in (-0.145, 0.145):
        pb_t.add_box("mat_hull_titanium", Vector((sx, 0, 0.94)), Vector((0.115, 0.185, 1.44)), xf=g_xf, bevel=0.018, segments=2)
        pb_t.add_box("mat_dark_steel", Vector((sx * 1.48, 0, 0.90)), Vector((0.028, 0.085, 1.24)), xf=g_xf, bevel=0.004)
        # Sculpted vented muzzle brake blade
        pb_t.add_box("mat_dome_frame", Vector((sx, 0, 1.62)), Vector((0.135, 0.22, 0.20)), xf=g_xf, bevel=0.016, segments=2)
        pb_t.add_box("mat_dark_steel", Vector((sx, 0, 1.64)), Vector((0.145, 0.075, 0.11)), xf=g_xf, bevel=0.006)
        pb_t.add_box("mat_dark_steel", Vector((sx * 0.92, 0, 1.72)), Vector((0.085, 0.16, 0.04)), xf=g_xf, bevel=0.005)
    # Recessed narrow glowing magnetic accelerator rail spine inside channel
    pb_t.add_box("mat_dark_steel", Vector((0, 0, 0.92)), Vector((0.12, 0.11, 1.38)), xf=g_xf)
    pb_t.add_box("mat_3_emissive", Vector((0, 0, 0.92)), Vector((0.042, 0.065, 1.32)), xf=g_xf)

    # 7 machined brushed-steel U-frame coil yokes + recessed insulator ribs (NO giant flat neon slabs!)
    for k in range(7):
        cz = 0.36 + k * 0.19
        for sy in (-0.112, 0.112):
            pb_t.add_box("mat_dome_frame", Vector((0, sy, cz)), Vector((0.43, 0.036, 0.048)), xf=g_xf, bevel=0.006)
        for sx in (-0.215, 0.215):
            pb_t.add_box("mat_dome_frame", Vector((sx, 0, cz)), Vector((0.036, 0.24, 0.048)), xf=g_xf, bevel=0.006)
        pb_t.add_box("mat_dark_steel", Vector((0, 0.118, cz)), Vector((0.20, 0.018, 0.032)), xf=g_xf)
        if k % 2 == 0:
            pb_t.add_box("mat_3_emissive", Vector((0, 0.128, cz)), Vector((0.11, 0.010, 0.014)), xf=g_xf)

    pb_t.build_object(parent=root, location=Vector((0.0, 0.0, 0.44)))
    return root


def build_offense_ironworks(mats: dict):
    root = _make_root("OffenseIronworksRoot")
    pb_b = PartBuilder("Mesh", mats)
    add_ironworks_base(pb_b, radius=1.06, top_z=0.46, buttresses=8)
    pb_b.build_object(parent=root)

    pb_t = PartBuilder("AnimTurret", mats)
    pb_t.add_cylinder("mat_dark_steel", Vector((0, 0, 0.055)), 0.59, 0.55, 0.14, segs=24)
    pb_t.add_frustum_ring("mat_dome_frame", 0.12, 0.16, 0.36, 0.54, 0.35, 0.52, segs=16, smooth=False)
    for k in range(12):
        a = k * (math.pi / 6.0)
        bxf = Euler((0, 0, a), "XYZ").to_matrix().to_4x4()
        pb_t.add_cylinder("mat_dome_frame", Vector((0.51, 0, 0.155)), 0.015, 0.015, 0.028, segs=6, xf=bxf)

    # Sloped trapezoidal armored siege casemate
    pb_t.add_box("mat_dark_steel", Vector((0, 0.10, 0.25)), Vector((0.86, 0.96, 0.15)), bevel=0.022, segments=2)
    pb_t.add_tapered_prism(
        "mat_citadel_armor",
        Vector((0, -0.36, 0.24)), Vector((0, -0.26, 0.58)), 0.84, 0.66,
        Vector((0, 0.58, 0.24)), Vector((0, 0.52, 0.62)), 0.90, 0.72,
        Vector((1, 0, 0)), bevel=0.032, segments=2,
    )
    # Recessed dorsal crest bezel + commander cupola
    _add_recessed_bezel_strip(pb_t, Vector((-0.08, 0.04, 0.618)), Vector((0.30, 0.38, 0.034)), axis="z")
    pb_t.add_cylinder("mat_citadel_armor", Vector((0.20, 0.22, 0.63)), 0.15, 0.12, 0.11, segs=8, smooth=False)
    pb_t.add_frustum_ring("mat_3_emissive", 0.64, 0.66, 0.11, 0.145, 0.11, 0.145, segs=8, smooth=False)
    # Side louvered furnace grilles + bolted corner plates
    for sx in (-1.0, 1.0):
        pb_t.add_box("mat_dark_steel", Vector((sx * 0.44, 0.14, 0.40)), Vector((0.085, 0.58, 0.22)), bevel=0.012)
        pb_t.add_box("mat_3_emissive", Vector((sx * 0.478, 0.14, 0.40)), Vector((0.02, 0.46, 0.065)))
        for k in range(3):
            pb_t.add_box("mat_dome_frame", Vector((sx * 0.492, 0.14, 0.35 + k * 0.048)), Vector((0.022, 0.48, 0.018)), bevel=0.003)
        pb_t.add_box("mat_dome_frame", Vector((sx * 0.40, -0.22, 0.38)), Vector((0.06, 0.14, 0.18)), bevel=0.008)
    # Rear armored ammo bustle + exposed loader hydraulics + dual aerials
    pb_t.add_box("mat_dark_steel", Vector((0, 0.64, 0.38)), Vector((0.76, 0.28, 0.34)), bevel=0.022, segments=2)
    for k in range(5):
        pb_t.add_box("mat_dome_frame", Vector((-0.24 + k * 0.12, 0.785, 0.36)), Vector((0.028, 0.04, 0.22)), bevel=0.004)
    for sx in (-0.28, 0.28):
        pb_t.add_strut("mat_dome_frame", Vector((sx, 0.46, 0.58)), Vector((sx, 0.46, 0.96 if sx < 0 else 0.84)), 0.010, 0.004, segs=8)
        pb_t.add_cylinder("mat_3_emissive", Vector((sx, 0.46, 0.968 if sx < 0 else 0.848)), 0.014, 0.014, 0.02, segs=8)

    # Massive twin-rail forged siege rail-cannon (20 deg toward -Y)
    g_xf = Matrix.Translation(Vector((0, -0.24, 0.41))) @ Euler((math.radians(70.0), 0, 0), "XYZ").to_matrix().to_4x4()
    pb_t.add_box("mat_citadel_armor", Vector((0, 0, 0.10)), Vector((0.58, 0.40, 0.56)), xf=g_xf, bevel=0.028, segments=2)
    # Twin heavy underside recoil cylinders + top recuperator tube
    for sx in (-0.18, 0.18):
        pb_t.add_cylinder("mat_dark_steel", Vector((sx, -0.20, 0.42)), 0.056, 0.054, 0.56, segs=12, xf=g_xf)
        pb_t.add_cylinder("mat_dome_frame", Vector((sx, -0.20, 0.78)), 0.036, 0.036, 0.32, segs=12, xf=g_xf)
    pb_t.add_cylinder("mat_dome_frame", Vector((0, 0.18, 0.48)), 0.048, 0.044, 0.62, segs=12, xf=g_xf)
    # Heavy forged rail beams + bolted ribs + glowing spine inside recessed channel
    for sx in (-0.165, 0.165):
        pb_t.add_box("mat_citadel_armor", Vector((sx, 0, 0.96)), Vector((0.145, 0.25, 1.48)), xf=g_xf, bevel=0.018, segments=2)
        pb_t.add_box("mat_dark_steel", Vector((sx * 1.48, 0, 0.94)), Vector((0.034, 0.11, 1.28)), xf=g_xf, bevel=0.005)
    pb_t.add_box("mat_dark_steel", Vector((0, 0, 0.94)), Vector((0.14, 0.14, 1.42)), xf=g_xf)
    pb_t.add_box("mat_3_emissive", Vector((0, 0, 0.94)), Vector((0.052, 0.08, 1.34)), xf=g_xf)
    for k in range(6):
        cz = 0.40 + k * 0.21
        for sy in (-0.145, 0.145):
            pb_t.add_box("mat_dome_frame", Vector((0, sy, cz)), Vector((0.50, 0.045, 0.058)), xf=g_xf, bevel=0.008)
        for sx in (-0.25, 0.25):
            pb_t.add_box("mat_dome_frame", Vector((sx, 0, cz)), Vector((0.045, 0.30, 0.058)), xf=g_xf, bevel=0.008)
    # Brutal slotted siege muzzle brake with vertical blast baffles
    pb_t.add_box("mat_dark_steel", Vector((0, 0, 1.62)), Vector((0.52, 0.34, 0.28)), xf=g_xf, bevel=0.024, segments=2)
    for sx in (-0.14, 0.0, 0.14):
        pb_t.add_box("mat_dome_frame", Vector((sx, 0, 1.68)), Vector((0.045, 0.36, 0.18)), xf=g_xf, bevel=0.006)
    pb_t.add_box("mat_3_emissive", Vector((0, 0, 1.54)), Vector((0.10, 0.16, 0.06)), xf=g_xf)

    pb_t.build_object(parent=root, location=Vector((0.0, 0.0, 0.46)))
    return root


# =============================================================================
# 3. MORTAR HUB — HIGH-ARC SIEGE MORTAR (62 deg steep elevation, HERO REBUILD)
# =============================================================================

def build_mortar_biosphere(mats: dict):
    root = _make_root("MortarBiosphereRoot")
    pb_b = PartBuilder("Mesh", mats)
    add_biosphere_base(pb_b, radius=1.00, top_z=0.44, legs=4, has_conduit=True)
    pb_b.build_object(parent=root)

    pb_t = PartBuilder("AnimTurret", mats)
    pb_t.add_cylinder("mat_dark_steel", Vector((0, 0, 0.06)), 0.56, 0.52, 0.15, segs=32)
    pb_t.add_frustum_ring("mat_dome_frame", 0.125, 0.16, 0.36, 0.53, 0.36, 0.51, segs=28)

    # Twin sculpted faceted titanium trunnion stanchions + bolted bearing hubs + rear elevation rams
    for sx in (-1.0, 1.0):
        pb_t.add_tapered_prism(
            "mat_hull_titanium",
            Vector((sx * 0.36, -0.26, 0.14)), Vector((sx * 0.36, -0.18, 0.52)), 0.20, 0.16,
            Vector((sx * 0.36, 0.36, 0.14)), Vector((sx * 0.36, 0.22, 0.54)), 0.22, 0.18,
            Vector((1, 0, 0)), bevel=0.022, segments=2,
        )
        _add_recessed_bezel_strip(pb_t, Vector((sx * 0.468, 0.04, 0.33)), Vector((0.030, 0.34, 0.10)), axis="x")
        pb_t.add_cylinder("mat_dome_frame", Vector((sx * 0.38, -0.02, 0.47)), 0.138, 0.138, 0.24, segs=20,
                          rot=Euler((0, math.radians(90), 0), "XYZ"))
        pb_t.add_cylinder("mat_dark_steel", Vector((sx * 0.495, -0.02, 0.47)), 0.08, 0.08, 0.045, segs=12,
                          rot=Euler((0, math.radians(90), 0), "XYZ"))
        # Diagonal rear hydraulic elevation ram
        pb_t.add_strut("mat_dark_steel", Vector((sx * 0.29, 0.36, 0.18)), Vector((sx * 0.29, 0.18, 0.36)), 0.038, 0.036, segs=12)
        pb_t.add_strut("mat_dome_frame", Vector((sx * 0.29, 0.18, 0.36)), Vector((sx * 0.28, 0.06, 0.48)), 0.022, 0.022, segs=12)

    # Rear gold Kapton autoloader drum + shell-feed chute + ballistic weather-radar mast
    pb_t.add_cylinder("mat_gold_foil", Vector((0, 0.42, 0.28)), 0.23, 0.23, 0.48, segs=22,
                      rot=Euler((0, math.radians(90), 0), "XYZ"))
    for cx in (-0.16, 0.0, 0.16):
        pb_t.add_frustum_ring("mat_dark_steel", -0.018, 0.018, 0.20, 0.248, 0.20, 0.248, segs=20,
                              xf=Matrix.Translation(Vector((cx, 0.42, 0.28))) @ Euler((0, math.radians(90), 0), "XYZ").to_matrix().to_4x4())
    pb_t.add_box("mat_dark_steel", Vector((0, 0.24, 0.32)), Vector((0.30, 0.22, 0.16)),
                 rot=Euler((math.radians(-28), 0, 0), "XYZ"), bevel=0.016)
    pb_t.add_strut("mat_dome_frame", Vector((-0.36, 0.28, 0.50)), Vector((-0.36, 0.28, 0.96)), 0.014, 0.008, segs=8)
    pb_t.add_cylinder("mat_3_emissive", Vector((-0.36, 0.28, 0.97)), 0.022, 0.022, 0.032, segs=10)

    # Steep 62-deg wide-bore EM mortar tube with longitudinal flutes & perimeter-vented muzzle crown
    m_xf = Matrix.Translation(Vector((0, -0.02, 0.47))) @ Euler((math.radians(28.0), 0, 0), "XYZ").to_matrix().to_4x4()
    pb_t.add_cylinder("mat_dark_steel", Vector((0, 0, -0.10)), 0.30, 0.28, 0.38, segs=28, xf=m_xf)
    pb_t.add_cylinder("mat_hull_titanium", Vector((0, 0, 0.38)), 0.275, 0.245, 0.72, segs=28, xf=m_xf)
    # 8 longitudinal cooling flutes along jacket
    for k in range(8):
        fxf = m_xf @ Euler((0, 0, k * (math.pi * 0.25)), "XYZ").to_matrix().to_4x4()
        pb_t.add_box("mat_dome_frame", Vector((0.265, 0, 0.38)), Vector((0.032, 0.036, 0.62)), xf=fxf, bevel=0.004)
    # Twin parallel barrel-mounted hydraulic recoil cylinders
    for sx in (-0.285, 0.285):
        pb_t.add_cylinder("mat_dark_steel", Vector((sx, -0.08, 0.16)), 0.052, 0.050, 0.44, segs=14, xf=m_xf)
        pb_t.add_cylinder("mat_dome_frame", Vector((sx, -0.08, 0.46)), 0.032, 0.032, 0.26, segs=12, xf=m_xf)
    # 4 machined accelerator collar rings with recessed glowing coil seams
    for cz in (0.14, 0.32, 0.50, 0.66):
        pb_t.add_frustum_ring("mat_dark_steel", cz - 0.022, cz + 0.022, 0.21, 0.288, 0.21, 0.288, segs=24, xf=m_xf)
        pb_t.add_frustum_ring("mat_3_emissive", cz - 0.010, cz + 0.010, 0.21, 0.296, 0.21, 0.296, segs=24, xf=m_xf)
        pb_t.add_frustum_ring("mat_dome_frame", cz + 0.022, cz + 0.054, 0.21, 0.298, 0.21, 0.298, segs=24, xf=m_xf)
    # Wide chamfered muzzle crown + 6 perimeter vent ports + glowing inner bore
    pb_t.add_frustum_ring("mat_dome_frame", 0.72, 0.83, 0.165, 0.30, 0.175, 0.285, segs=28, xf=m_xf)
    for k in range(6):
        vxf = m_xf @ Euler((0, 0, k * (math.pi / 3.0)), "XYZ").to_matrix().to_4x4()
        pb_t.add_box("mat_dark_steel", Vector((0.275, 0, 0.775)), Vector((0.045, 0.068, 0.055)), xf=vxf, bevel=0.004)
    pb_t.add_cylinder("mat_3_emissive", Vector((0, 0, 0.71)), 0.162, 0.162, 0.04, segs=24, xf=m_xf)

    pb_t.build_object(parent=root, location=Vector((0.0, 0.0, 0.44)))
    return root


def build_mortar_ironworks(mats: dict):
    root = _make_root("MortarIronworksRoot")
    pb_b = PartBuilder("Mesh", mats)
    add_ironworks_base(pb_b, radius=1.04, top_z=0.46, buttresses=8)
    pb_b.build_object(parent=root)

    pb_t = PartBuilder("AnimTurret", mats)
    pb_t.add_cylinder("mat_dark_steel", Vector((0, 0, 0.06)), 0.58, 0.54, 0.15, segs=24)
    pb_t.add_frustum_ring("mat_dome_frame", 0.12, 0.16, 0.36, 0.54, 0.36, 0.52, segs=16, smooth=False)

    # Twin sloped trapezoidal armored trunnion bastions + bolted hubs + oversized elevation rams
    for sx in (-1.0, 1.0):
        pb_t.add_tapered_prism(
            "mat_citadel_armor",
            Vector((sx * 0.40, -0.30, 0.14)), Vector((sx * 0.40, -0.22, 0.54)), 0.24, 0.18,
            Vector((sx * 0.40, 0.40, 0.14)), Vector((sx * 0.40, 0.24, 0.56)), 0.26, 0.20,
            Vector((1, 0, 0)), bevel=0.022, segments=2,
        )
        _add_recessed_bezel_strip(pb_t, Vector((sx * 0.525, 0.04, 0.35)), Vector((0.032, 0.36, 0.11)), axis="x")
        pb_t.add_cylinder("mat_dome_frame", Vector((sx * 0.42, -0.02, 0.48)), 0.145, 0.145, 0.26, segs=16,
                          rot=Euler((0, math.radians(90), 0), "XYZ"))
        pb_t.add_strut("mat_dark_steel", Vector((sx * 0.31, 0.38, 0.18)), Vector((sx * 0.31, 0.18, 0.38)), 0.045, 0.042, segs=12)
        pb_t.add_strut("mat_dome_frame", Vector((sx * 0.31, 0.18, 0.38)), Vector((sx * 0.30, 0.05, 0.50)), 0.028, 0.028, segs=12)

    # Rear armored autoloader bunker + louvered furnace vents + twin feed rails
    pb_t.add_box("mat_dark_steel", Vector((0, 0.44, 0.30)), Vector((0.72, 0.30, 0.34)), bevel=0.022, segments=2)
    pb_t.add_box("mat_3_emissive", Vector((0, 0.592, 0.30)), Vector((0.40, 0.02, 0.075)))
    for k in range(3):
        pb_t.add_box("mat_dome_frame", Vector((0, 0.605, 0.24 + k * 0.055)), Vector((0.44, 0.024, 0.018)), bevel=0.003)

    # Steep 62-deg forged wide-bore siege mortar tube
    m_xf = Matrix.Translation(Vector((0, -0.02, 0.48))) @ Euler((math.radians(28.0), 0, 0), "XYZ").to_matrix().to_4x4()
    pb_t.add_cylinder("mat_dark_steel", Vector((0, 0, -0.08)), 0.34, 0.32, 0.40, segs=12, xf=m_xf, smooth=False)
    pb_t.add_cylinder("mat_citadel_armor", Vector((0, 0, 0.38)), 0.31, 0.28, 0.68, segs=12, xf=m_xf, smooth=False)
    for k in range(8):
        fxf = m_xf @ Euler((0, 0, k * (math.pi * 0.25)), "XYZ").to_matrix().to_4x4()
        pb_t.add_box("mat_dome_frame", Vector((0.305, 0, 0.38)), Vector((0.036, 0.042, 0.58)), xf=fxf, bevel=0.004)
    for sx in (-0.31, 0.31):
        pb_t.add_cylinder("mat_dark_steel", Vector((sx, -0.09, 0.16)), 0.06, 0.056, 0.44, segs=12, xf=m_xf)
        pb_t.add_cylinder("mat_dome_frame", Vector((sx, -0.09, 0.44)), 0.038, 0.038, 0.28, segs=12, xf=m_xf)
    for cz in (0.16, 0.38, 0.58):
        pb_t.add_frustum_ring("mat_dark_steel", cz - 0.025, cz + 0.025, 0.24, 0.328, 0.24, 0.328, segs=12, xf=m_xf, smooth=False)
        pb_t.add_frustum_ring("mat_3_emissive", cz - 0.012, cz + 0.012, 0.24, 0.336, 0.24, 0.336, segs=12, xf=m_xf, smooth=False)
        pb_t.add_frustum_ring("mat_dome_frame", cz + 0.025, cz + 0.068, 0.24, 0.34, 0.24, 0.34, segs=12, xf=m_xf, smooth=False)
    pb_t.add_frustum_ring("mat_dark_steel", 0.70, 0.84, 0.19, 0.345, 0.19, 0.32, segs=12, xf=m_xf, smooth=False)
    pb_t.add_cylinder("mat_3_emissive", Vector((0, 0, 0.69)), 0.185, 0.185, 0.04, segs=16, xf=m_xf)

    pb_t.build_object(parent=root, location=Vector((0.0, 0.0, 0.46)))
    return root


# =============================================================================
# 4. SHIELD GENERATOR — DEFLECTOR DOME PROJECTOR (HERO REBUILD)
# =============================================================================

def build_shield_biosphere(mats: dict):
    root = _make_root("ShieldBiosphereRoot")
    pb_b = PartBuilder("Mesh", mats)
    add_biosphere_base(pb_b, radius=0.96, top_z=0.34, legs=3, has_conduit=True)
    # Recessed stepped emitter well + 6 radial power busbars
    pb_b.add_cylinder("mat_dark_steel", Vector((0, 0, 0.36)), 0.44, 0.36, 0.18, segs=28)
    pb_b.add_frustum_ring("mat_dome_frame", 0.43, 0.46, 0.26, 0.36, 0.26, 0.35, segs=24)
    pb_b.add_cylinder("mat_3_emissive", Vector((0, 0, 0.45)), 0.25, 0.25, 0.04, segs=24)
    for k in range(6):
        bxf = Euler((0, 0, k * (math.pi / 3.0)), "XYZ").to_matrix().to_4x4()
        pb_b.add_box("mat_dome_frame", Vector((0.52, 0, 0.34)), Vector((0.30, 0.048, 0.036)), xf=bxf, bevel=0.005)

    # 3 articulated multi-segment NASA titanium projector pylons + gold-foil capacitor drums
    for k in range(3):
        ang = k * (2.0 * math.pi / 3.0) + math.pi / 6.0
        xf = Euler((0, 0, ang), "XYZ").to_matrix().to_4x4()
        # Bolted base hinge block
        pb_b.add_box("mat_dark_steel", Vector((0.76, 0, 0.33)), Vector((0.26, 0.26, 0.14)), xf=xf, bevel=0.018, segments=2)
        # Gold-foil capacitor drum tucked cleanly inside dark collar clamps behind pylon knee
        pb_b.add_cylinder("mat_gold_foil", Vector((0.58, 0.0, 0.45)), 0.125, 0.125, 0.22, segs=20, xf=xf)
        for cz in (0.37, 0.53):
            pb_b.add_frustum_ring("mat_dark_steel", cz - 0.016, cz + 0.016, 0.10, 0.142, 0.10, 0.142, segs=20, xf=xf)
        # Lower sloped arm + recessed narrow bezel trim (clean outer face, zero gold-drum overlap)
        pb_b.add_tapered_prism(
            "mat_hull_titanium",
            Vector((0.79, 0, 0.32)), Vector((0.68, 0, 0.34)), 0.20, 0.16,
            Vector((0.66, 0, 0.78)), Vector((0.55, 0, 0.78)), 0.15, 0.13,
            Vector((0, 1, 0)), xf=xf, bevel=0.018, segments=2,
        )
        _add_recessed_bezel_strip(pb_b, Vector((0.755, 0, 0.57)), Vector((0.030, 0.105, 0.26)),
                                  xf=xf, rot=Euler((0, math.radians(-16), 0), "XYZ"), axis="x")
        # Elbow actuator housing + braided conduit strut
        pb_b.add_cylinder("mat_dark_steel", Vector((0.58, 0, 0.79)), 0.11, 0.11, 0.18, segs=16, xf=xf,
                          rot=Euler((math.radians(90), 0, 0), "XYZ"))
        pb_b.add_strut("mat_dome_frame", Vector((0.68, 0.10, 0.36)), Vector((0.58, 0.10, 0.76)), 0.022, 0.018, segs=8, xf=xf)
        # Upper brushed focal horn + recessed glowing emitter lens + 3 micro prongs
        pb_b.add_strut("mat_dome_frame", Vector((0.58, 0, 0.80)), Vector((0.39, 0, 1.09)), 0.088, 0.058, segs=14, xf=xf)
        pb_b.add_cylinder("mat_dark_steel", Vector((0.39, 0, 1.09)), 0.068, 0.058, 0.075, segs=14, xf=xf,
                          rot=Euler((0, math.radians(-32), 0), "XYZ"))
        pb_b.add_cylinder("mat_3_emissive", Vector((0.36, 0, 1.11)), 0.044, 0.038, 0.05, segs=12, xf=xf,
                          rot=Euler((0, math.radians(-32), 0), "XYZ"))

    pb_b.build_object(parent=root)

    # Rotating frosted-glass gyro-core with interlocking machined gimbal cage
    pb_s = PartBuilder("AnimSpinner", mats)
    pb_s.add_dome("mat_dome_glass", Vector((0, 0, 0)), 0.27, 1.0, segs=24, rings=12, lat_min=-math.pi * 0.5, lat_max=math.pi * 0.5)
    pb_s.add_torus("mat_dome_frame", Vector((0, 0, 0)), 0.37, 0.034, major_segs=32, minor_segs=8)
    pb_s.add_torus("mat_3_emissive", Vector((0, 0, 0)), 0.33, 0.015, major_segs=28, minor_segs=6,
                   rot=Euler((math.radians(60), 0, 0), "XYZ"))
    pb_s.add_torus("mat_hull_titanium", Vector((0, 0, 0)), 0.43, 0.030, major_segs=32, minor_segs=8,
                   rot=Euler((0, math.radians(90), 0), "XYZ"))
    for k in range(6):
        a = k * (math.pi / 3.0)
        pb_s.add_cylinder("mat_dome_frame", Vector((math.cos(a) * 0.37, math.sin(a) * 0.37, 0)), 0.042, 0.038, 0.06, segs=10)
    pb_s.build_object(parent=root, location=Vector((0.0, 0.0, 0.76)))
    return root


def build_shield_ironworks(mats: dict):
    root = _make_root("ShieldIronworksRoot")
    pb_b = PartBuilder("Mesh", mats)
    add_ironworks_base(pb_b, radius=0.98, top_z=0.36, buttresses=8)
    pb_b.add_cylinder("mat_dark_steel", Vector((0, 0, 0.38)), 0.46, 0.38, 0.18, segs=16, smooth=False)
    pb_b.add_frustum_ring("mat_dome_frame", 0.44, 0.48, 0.28, 0.39, 0.28, 0.38, segs=16, smooth=False)
    pb_b.add_cylinder("mat_3_emissive", Vector((0, 0, 0.47)), 0.27, 0.27, 0.05, segs=16)

    for k in range(4):
        ang = k * (math.pi * 0.5) + math.pi * 0.25
        xf = Euler((0, 0, ang), "XYZ").to_matrix().to_4x4()
        pb_b.add_tapered_prism(
            "mat_citadel_armor",
            Vector((0.86, 0, 0.28)), Vector((0.68, 0, 0.32)), 0.26, 0.20,
            Vector((0.58, 0, 0.98)), Vector((0.46, 0, 0.96)), 0.18, 0.15,
            Vector((0, 1, 0)), xf=xf, bevel=0.020, segments=2,
        )
        _add_recessed_bezel_strip(pb_b, Vector((0.73, 0, 0.62)), Vector((0.036, 0.14, 0.36)),
                                  xf=xf, rot=Euler((0, math.radians(-22), 0), "XYZ"), axis="x")
        pb_b.add_strut("mat_dome_frame", Vector((0.86, 0, 0.30)), Vector((0.62, 0, 0.80)), 0.034, 0.026, segs=10, xf=xf)
        pb_b.add_box("mat_dome_frame", Vector((0.49, 0, 1.02)), Vector((0.18, 0.18, 0.20)),
                     xf=xf, rot=Euler((0, math.radians(-38), 0), "XYZ"), bevel=0.014, segments=2)
        pb_b.add_box("mat_3_emissive", Vector((0.43, 0, 0.98)), Vector((0.055, 0.10, 0.15)),
                     xf=xf, rot=Euler((0, math.radians(-38), 0), "XYZ"))
    pb_b.build_object(parent=root)

    pb_s = PartBuilder("AnimSpinner", mats)
    pb_s.add_dome("mat_3_emissive", Vector((0, 0, 0)), 0.23, 1.0, segs=18, rings=10, lat_min=-math.pi * 0.5, lat_max=math.pi * 0.5)
    pb_s.add_frustum_ring("mat_citadel_armor", -0.05, 0.05, 0.32, 0.44, 0.32, 0.44, segs=16, smooth=False)
    for k in range(8):
        a = k * (math.pi * 0.25)
        pb_s.add_box("mat_dome_frame", Vector((math.cos(a) * 0.44, math.sin(a) * 0.44, 0)), Vector((0.06, 0.06, 0.11)),
                     rot=Euler((0, 0, a), "XYZ"), bevel=0.008)
    pb_s.add_torus("mat_dome_frame", Vector((0, 0, 0)), 0.39, 0.036, major_segs=24, minor_segs=8,
                   rot=Euler((math.radians(55), 0, 0), "XYZ"))
    pb_s.add_torus("mat_3_emissive", Vector((0, 0, 0)), 0.31, 0.018, major_segs=24, minor_segs=6,
                   rot=Euler((0, math.radians(70), 0), "XYZ"))
    pb_s.build_object(parent=root, location=Vector((0.0, 0.0, 0.76)))
    return root


MODELS = [
    ("antiair_ironworks", build_antiair_ironworks, True),
    ("offense_biosphere", build_offense_biosphere, False),
    ("offense_ironworks", build_offense_ironworks, True),
    ("mortar_biosphere", build_mortar_biosphere, False),
    ("mortar_ironworks", build_mortar_ironworks, True),
    ("shield_biosphere", build_shield_biosphere, False),
    ("shield_ironworks", build_shield_ironworks, True),
]

if __name__ == "__main__":
    run_batch(MODELS, contact_sheet_name="batch1_defense.png", render_previews=RENDER_PREVIEWS,
              cols=4, spacing=3.0, cam_height=5.4, cam_dist=10.6)
    if RENDER_PREVIEWS:
        render_closeup_preview("offense_biosphere", build_offense_biosphere, False,
                               os.path.join(PREVIEW_DIR, "hero_offense_biosphere.png"),
                               cam_loc=Vector((2.15, -2.95, 2.05)), target=Vector((0.0, -0.15, 0.56)))
        render_closeup_preview("antiair_ironworks", build_antiair_ironworks, True,
                               os.path.join(PREVIEW_DIR, "hero_antiair_ironworks.png"),
                               cam_loc=Vector((2.15, -2.95, 2.05)), target=Vector((0.0, -0.05, 0.56)))
        render_closeup_preview("mortar_biosphere", build_mortar_biosphere, False,
                               os.path.join(PREVIEW_DIR, "hero_mortar_biosphere.png"),
                               cam_loc=Vector((2.15, -2.95, 2.10)), target=Vector((0.0, -0.05, 0.62)))
        render_closeup_preview("shield_biosphere", build_shield_biosphere, False,
                               os.path.join(PREVIEW_DIR, "hero_shield_biosphere.png"),
                               cam_loc=Vector((2.15, -2.85, 2.05)), target=Vector((0.0, 0.0, 0.62)))
