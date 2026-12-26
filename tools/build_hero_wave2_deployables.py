"""
Hero-Grade Wave 2 Tactical Structures & Deployables (Blender 5.0):
  1. assets/models/capacitor_biosphere.{blend,glb}  (Solstice Biosphere Energy Capacitor)
  2. assets/models/capacitor_ironworks.{blend,glb}  (Vulcan Ironworks Energy Capacitor)
  3. assets/models/bridge_biosphere.{blend,glb}     (Solstice Biosphere Water Bridge)
  4. assets/models/bridge_ironworks.{blend,glb}     (Vulcan Ironworks Water Bridge)
  5. assets/models/balloon_biosphere.{blend,glb}    (Solstice Biosphere Recon Balloon)
  6. assets/models/balloon_ironworks.{blend,glb}    (Vulcan Ironworks Recon Balloon)
  7. assets/models/mine_biosphere.{blend,glb}       (Solstice Biosphere Proximity Mine)
  8. assets/models/mine_ironworks.{blend,glb}       (Vulcan Ironworks Proximity Mine)

Every model implements the 3-tier detail budget faithful to Concept Sheets 2 & 3.

Run via:
  "C:\Program Files\Blender Foundation\Blender 5.0\blender.exe" --background --python tools/build_hero_wave2_deployables.py -- --render-previews
"""

import math
import os
import sys
import bpy
from mathutils import Vector, Euler, Matrix

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from ll_blender_kit import (
    PartBuilder, PREVIEW_DIR, clear_scene,
    create_biosphere_materials, create_ironworks_materials,
    export_glb_and_blend, render_contact_sheet,
)

ARGV = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
RENDER_PREVIEWS = "--render-previews" in ARGV


def _make_root(name: str):
    r = bpy.data.objects.new(name, None)
    bpy.context.scene.collection.objects.link(r)
    return r


def _add_radiator_bank(pb: PartBuilder, center: Vector, width: float, height: float, depth: float,
                       fins: int, xf: Matrix, frame_mat: str = "mat_dark_steel", fin_mat: str = "mat_dome_frame"):
    pb.add_box(frame_mat, center, Vector((depth, width, height)), xf=xf, bevel=0.006)
    step = (width * 0.84) / max(fins, 1)
    for i in range(fins):
        fy = -0.42 * width + (i + 0.5) * step
        pb.add_box(fin_mat, Vector((center.x + depth * 0.25, center.y + fy, center.z)),
                   Vector((depth * 0.72, step * 0.42, height * 0.84)), xf=xf)


# =============================================================================
# 1. SOLSTICE BIOSPHERE — ENERGY CAPACITOR (5E)
# =============================================================================
def build_capacitor_biosphere(mats: dict):
    root = _make_root("CapacitorBiosphereRoot")
    pb = PartBuilder("Mesh", mats)
    oct_rot = Euler((0, 0, math.pi / 8.0), "XYZ")

    # Wide octagonal gold-Kapton wrapped insulated base plinth (buried skirt to z=-0.16)
    pb.add_cylinder("mat_dark_steel", Vector((0, 0, -0.06)), 1.00, 0.96, 0.22, segs=8, rot=oct_rot, smooth=False)
    pb.add_cylinder("mat_gold_foil", Vector((0, 0, 0.14)), 0.96, 0.92, 0.24, segs=8, rot=oct_rot, smooth=False, uv_scale=1.1, circ_tiles=4.0)
    pb.add_cylinder("mat_hull_titanium", Vector((0, 0, 0.28)), 0.88, 0.80, 0.10, segs=8, rot=oct_rot, smooth=False)
    pb.add_frustum_ring("mat_dome_frame", 0.03, 0.08, 0.90, 0.99, 0.90, 0.98, segs=8, xf=oct_rot.to_matrix().to_4x4(), smooth=False)

    # 8 corner hold-down anchor shoes + base clamping lugs
    for k in range(8):
        a = k * (math.pi * 0.25)
        xf = Euler((0, 0, a), "XYZ").to_matrix().to_4x4()
        pb.add_box("mat_dark_steel", Vector((0.94, 0.0, 0.06)), Vector((0.14, 0.14, 0.22)), xf=xf, bevel=0.010)
        pb.add_box("mat_dome_frame", Vector((0.92, 0.0, 0.22)), Vector((0.12, 0.09, 0.08)), xf=xf, bevel=0.006)

    # 2 side rectangular NASA power-bus junction boxes + ochre-yellow braided bus cables
    for side_ang in (-math.pi * 0.25, math.pi * 0.75):
        jxf = Euler((0, 0, side_ang), "XYZ").to_matrix().to_4x4()
        pb.add_box("mat_hull_titanium", Vector((1.02, 0.0, 0.16)), Vector((0.24, 0.30, 0.26)), xf=jxf, bevel=0.014, segments=2)
        pb.add_box("mat_dark_steel", Vector((1.14, 0.0, 0.15)), Vector((0.03, 0.20, 0.16)), xf=jxf, bevel=0.004)
        pb.add_box("mat_accent_team", Vector((1.02, 0.0, 0.295)), Vector((0.16, 0.22, 0.024)), xf=jxf)
        # Yellow insulated bus conduits curving from junction box up into the capacitor deck
        for cy in (-0.07, 0.07):
            pb.add_strut("mat_catwalk_gold", Vector((0.92, cy, 0.24)), Vector((0.76, cy, 0.42)), 0.024, 0.024, segs=8, xf=jxf)
            pb.add_strut("mat_catwalk_gold", Vector((1.02, cy, 0.05)), Vector((1.18, cy * 1.4, -0.02)), 0.022, 0.022, segs=8, xf=jxf)

    # 4 tall frosted-glass plasma storage cylinders in a diamond cluster (z = 0.32 .. 1.18)
    for k in range(4):
        a = k * (math.pi * 0.5)
        cx, cy = math.cos(a) * 0.34, math.sin(a) * 0.34
        # Bottom & top machined steel electrode caps
        pb.add_cylinder("mat_dark_steel", Vector((cx, cy, 0.36)), 0.23, 0.22, 0.09, segs=20)
        pb.add_cylinder("mat_dome_frame", Vector((cx, cy, 0.42)), 0.24, 0.24, 0.04, segs=20)
        pb.add_cylinder("mat_dome_glass", Vector((cx, cy, 0.78)), 0.205, 0.205, 0.68, segs=22)
        pb.add_cylinder("mat_3_emissive", Vector((cx, cy, 0.78)), 0.125, 0.125, 0.62, segs=18)
        for z_ring in (0.58, 0.78, 0.98):
            pb.add_torus("mat_dome_frame", Vector((cx, cy, z_ring)), 0.214, 0.012, major_segs=20, minor_segs=6)
        pb.add_cylinder("mat_dome_frame", Vector((cx, cy, 1.14)), 0.24, 0.22, 0.06, segs=20)
        pb.add_dome("mat_hull_titanium", Vector((cx, cy, 1.17)), 0.21, z_scale=0.52, segs=18, rings=5, cap_open=False)

    # Central vertical bus column linking the 4 cells
    pb.add_cylinder("mat_dark_steel", Vector((0, 0, 0.78)), 0.10, 0.10, 0.88, segs=16)
    pb.add_torus("mat_3_emissive", Vector((0, 0, 0.78)), 0.14, 0.020, major_segs=20, minor_segs=6)

    # Open octagonal geodesic brushed-steel outer protective cage (8 ribs + diagonal X-truss)
    r_cage = 0.76
    z_levels = (0.34, 0.78, 1.22)
    ring_pts = []
    for zl in z_levels:
        r_here = r_cage if zl < 1.1 else r_cage * 0.84
        pts = [Vector((math.cos(k * math.pi * 0.25) * r_here, math.sin(k * math.pi * 0.25) * r_here, zl)) for k in range(8)]
        ring_pts.append(pts)
        for k in range(8):
            pb.add_strut("mat_dome_frame", pts[k], pts[(k + 1) % 8], 0.022, 0.022, segs=8)
            pb.add_dome("mat_dark_steel", pts[k], 0.036, z_scale=1.0, segs=10, rings=4, lat_min=-math.pi * 0.5, lat_max=math.pi * 0.5, cap_open=False)
    for li in range(2):
        for k in range(8):
            nk = (k + 1) % 8
            pb.add_strut("mat_dome_frame", ring_pts[li][k], ring_pts[li + 1][k], 0.022, 0.022, segs=8)
            # Geodesic diagonal X braces
            pb.add_strut("mat_dome_frame", ring_pts[li][k], ring_pts[li + 1][nk], 0.015, 0.015, segs=6)
            pb.add_strut("mat_dome_frame", ring_pts[li][nk], ring_pts[li + 1][k], 0.015, 0.015, segs=6)
    # Top cage pyramid struts converging to upper collector crown
    crown_r = 0.28
    for k in range(8):
        a = k * (math.pi * 0.25)
        pb.add_strut("mat_dome_frame", ring_pts[2][k], Vector((math.cos(a) * crown_r, math.sin(a) * crown_r, 1.38)), 0.020, 0.018, segs=8)

    # Top insulator stack + 4 upturned surge-arrester corona prongs (z = 1.32 .. 1.72)
    pb.add_cylinder("mat_dark_steel", Vector((0, 0, 1.36)), 0.30, 0.24, 0.12, segs=16)
    for iz in (1.44, 1.50, 1.56):
        pb.add_cylinder("mat_hull_titanium", Vector((0, 0, iz)), 0.145, 0.145, 0.032, segs=16)
    pb.add_cylinder("mat_dark_steel", Vector((0, 0, 1.50)), 0.085, 0.085, 0.22, segs=14)
    pb.add_dome("mat_3_emissive", Vector((0, 0, 1.62)), 0.065, z_scale=0.85, segs=14, rings=5, cap_open=False)
    for k in range(4):
        a = k * (math.pi * 0.5) + math.pi * 0.25
        xf = Euler((0, 0, a), "XYZ").to_matrix().to_4x4()
        pb.add_strut("mat_dome_frame", Vector((0.06, 0.0, 1.56)), Vector((0.18, 0.0, 1.66)), 0.014, 0.011, segs=6, xf=xf)
        pb.add_strut("mat_dome_frame", Vector((0.18, 0.0, 1.66)), Vector((0.14, 0.0, 1.80)), 0.011, 0.006, segs=6, xf=xf)

    pb.build_object(parent=root)

    # AnimSpinner: rotating internal plasma bus rings inside the capacitor cluster
    sp = PartBuilder("AnimSpinner", mats)
    for k in range(4):
        a = k * (math.pi * 0.5) + math.pi * 0.25
        xf = Euler((0, 0, a), "XYZ").to_matrix().to_4x4()
        sp.add_strut("mat_3_emissive", Vector((0.08, 0, -0.22)), Vector((0.28, 0, 0.22)), 0.016, 0.016, segs=6, xf=xf)
    sp.build_object(parent=root, location=Vector((0, 0, 0.78)))
    return root


# =============================================================================
# 2. VULCAN IRONWORKS — ENERGY CAPACITOR (5E)
# =============================================================================
def build_capacitor_ironworks(mats: dict):
    root = _make_root("CapacitorIronworksRoot")
    pb = PartBuilder("Mesh", mats)
    hex_rot = Euler((0, 0, math.pi / 6.0), "XYZ")

    # Heavy beveled dark-gunmetal hexagonal fortress plinth (buried skirt to z=-0.16)
    pb.add_cylinder("mat_dark_steel", Vector((0, 0, -0.06)), 1.04, 0.98, 0.22, segs=6, rot=hex_rot, smooth=False)
    pb.add_cylinder("mat_citadel_armor", Vector((0, 0, 0.14)), 0.98, 0.88, 0.24, segs=6, rot=hex_rot, smooth=False, uv_scale=0.72)

    # Stacked heavy perimeter power-bus conduit pipes wrapping the base + 6 corner anchor lugs
    for pz in (0.09, 0.17):
        pb.add_torus("mat_dome_frame", Vector((0, 0, pz)), 0.92, 0.028, major_segs=6, minor_segs=8, rot=hex_rot)
    for k in range(6):
        a = k * (math.pi / 3.0) + math.pi / 6.0
        xf = Euler((0, 0, a), "XYZ").to_matrix().to_4x4()
        pb.add_box("mat_citadel_armor", Vector((0.96, 0.0, 0.10)), Vector((0.22, 0.22, 0.24)), xf=xf, bevel=0.016, segments=2)
        pb.add_box("mat_dark_steel", Vector((1.06, 0.0, -0.04)), Vector((0.14, 0.18, 0.16)), xf=xf, bevel=0.010)
        # Curved feeder conduits rising from base pipe into the monolith body
        for py in (-0.09, 0.09):
            pb.add_strut("mat_dome_frame", Vector((0.86, py, 0.18)), Vector((0.76, py, 0.36)), 0.020, 0.020, segs=8, xf=xf)

    # Tall beveled hexagonal dark-gunmetal armored monolith core (z = 0.24 .. 1.28)
    pb.add_cylinder("mat_citadel_armor", Vector((0, 0, 0.74)), 0.72, 0.68, 1.00, segs=6, rot=hex_rot, smooth=False, uv_scale=0.72)
    pb.add_cylinder("mat_citadel_armor", Vector((0, 0, 1.28)), 0.68, 0.54, 0.16, segs=6, rot=hex_rot, smooth=False, uv_scale=0.72)

    # 6 alternating recessed tall frosted-glass glowing plasma capacitor bays & ribbed armor columns
    for k in range(6):
        a = k * (math.pi / 3.0)
        xf = Euler((0, 0, a), "XYZ").to_matrix().to_4x4()
        # Tall vertical corner buttress pillar at facet boundary
        bxf = Euler((0, 0, a + math.pi / 6.0), "XYZ").to_matrix().to_4x4()
        pb.add_box("mat_citadel_armor", Vector((0.72, 0.0, 0.76)), Vector((0.20, 0.20, 0.96)), xf=bxf, bevel=0.018, segments=2)
        pb.add_box("mat_accent_team", Vector((0.825, 0.0, 0.76)), Vector((0.024, 0.055, 0.42)), xf=bxf)
        if k % 2 == 0:
            # Wide vertical recessed plasma capacitor window behind frosted glass
            pb.add_box("mat_dark_steel", Vector((0.63, 0.0, 0.76)), Vector((0.12, 0.34, 0.74)), xf=xf, bevel=0.012)
            pb.add_cylinder("mat_dome_glass", Vector((0.67, 0.0, 0.76)), 0.13, 0.13, 0.64, segs=16, xf=xf)
            pb.add_cylinder("mat_3_emissive", Vector((0.66, 0.0, 0.76)), 0.085, 0.085, 0.58, segs=14, xf=xf)
            for cz in (0.52, 0.76, 1.00):
                pb.add_box("mat_dome_frame", Vector((0.75, 0.0, cz)), Vector((0.06, 0.26, 0.032)), xf=xf, bevel=0.004)
        else:
            # Heavy ribbed cooling baffle column + central vertical segmented charge bar
            _add_radiator_bank(pb, Vector((0.66, 0.0, 0.76)), 0.36, 0.70, 0.10, fins=7, xf=xf)
            pb.add_box("mat_dark_steel", Vector((0.72, 0.0, 0.74)), Vector((0.08, 0.13, 0.54)), xf=xf, bevel=0.008)
            for iz in range(7):
                zz = 0.52 + iz * 0.072
                pb.add_box("mat_3_emissive", Vector((0.765, 0.0, zz)), Vector((0.020, 0.075, 0.038)), xf=xf)

    # Top heavy toroidal magnetic corona ring held by 6 bolted steel yoke clamps (z = 1.46)
    pb.add_cylinder("mat_dark_steel", Vector((0, 0, 1.38)), 0.42, 0.38, 0.10, segs=18)
    pb.add_torus("mat_dome_frame", Vector((0, 0, 1.48)), 0.34, 0.062, major_segs=28, minor_segs=10)
    for k in range(6):
        a = k * (math.pi / 3.0)
        xf = Euler((0, 0, a), "XYZ").to_matrix().to_4x4()
        pb.add_box("mat_citadel_armor", Vector((0.34, 0.0, 1.47)), Vector((0.16, 0.09, 0.17)), xf=xf, bevel=0.010, segments=2)

    pb.build_object(parent=root)

    # AnimSpinner: rotating top magnetic induction turbine inside the corona torus
    sp = PartBuilder("AnimSpinner", mats)
    sp.add_cylinder("mat_dark_steel", Vector((0, 0, 0)), 0.12, 0.12, 0.14, segs=12)
    sp.add_torus("mat_3_emissive", Vector((0, 0, 0.02)), 0.19, 0.024, major_segs=20, minor_segs=6)
    for k in range(3):
        a = k * (2.0 * math.pi / 3.0)
        xf = Euler((0, 0, a), "XYZ").to_matrix().to_4x4()
        sp.add_box("mat_dome_frame", Vector((0.14, 0, 0.03)), Vector((0.16, 0.045, 0.06)), xf=xf, bevel=0.005)
    sp.build_object(parent=root, location=Vector((0, 0, 1.46)))
    return root


# =============================================================================
# 3. SOLSTICE BIOSPHERE — BUOYANT WATER BRIDGE (1E)
# =============================================================================
def build_bridge_biosphere(mats: dict):
    root = _make_root("BridgeBiosphereRoot")
    pb = PartBuilder("Mesh", mats)

    # Twin horizontal cylindrical NASA white-titanium & gold-Kapton buoyancy pontoons (x = ±0.46)
    for sx in (-0.46, 0.46):
        pb.add_cylinder("mat_hull_titanium", Vector((sx, 0.0, 0.06)), 0.21, 0.21, 1.38, segs=22,
                        rot=Euler((math.pi * 0.5, 0, 0), "XYZ"), uv_scale=0.85, circ_tiles=2.0)
        pb.add_cylinder("mat_gold_foil", Vector((sx, 0.0, 0.06)), 0.218, 0.218, 0.72, segs=22,
                        rot=Euler((math.pi * 0.5, 0, 0), "XYZ"), uv_scale=1.2, circ_tiles=2.5)
        for sy in (-0.69, 0.69):
            rot_cap = Euler((math.pi * 0.5 if sy > 0 else -math.pi * 0.5, 0, 0), "XYZ")
            pb.add_dome("mat_hull_titanium", Vector((sx, sy, 0.06)), 0.21, z_scale=0.68, segs=18, rings=5, rot=rot_cap, cap_open=False)
            pb.add_torus("mat_dark_steel", Vector((sx, sy * 0.96, 0.06)), 0.214, 0.018, major_segs=18, minor_segs=6,
                         rot=Euler((math.pi * 0.5, 0, 0), "XYZ"))
        for cy in (-0.42, 0.0, 0.42):
            pb.add_cylinder("mat_dome_frame", Vector((sx, cy, 0.06)), 0.226, 0.226, 0.055, segs=22,
                            rot=Euler((math.pi * 0.5, 0, 0), "XYZ"))
            pb.add_box("mat_dark_steel", Vector((sx, cy, 0.25)), Vector((0.24, 0.09, 0.14)), bevel=0.008)

    # Cross-braced under-deck steel chassis linking the twin pontoons
    for cy in (-0.48, 0.0, 0.48):
        pb.add_box("mat_dark_steel", Vector((0.0, cy, 0.24)), Vector((1.06, 0.09, 0.09)), bevel=0.006)

    # Rectangular chamfered NASA white-titanium perimeter frame deck (z = 0.34)
    pb.add_box("mat_dark_steel", Vector((0.0, 0.0, 0.32)), Vector((1.22, 1.56, 0.08)), bevel=0.014, segments=2)
    # 4 perimeter white-titanium armored frame rails
    for sx in (-0.56, 0.56):
        pb.add_box("mat_hull_titanium", Vector((sx, 0.0, 0.36)), Vector((0.18, 1.52, 0.12)), bevel=0.016, segments=2)
    for sy in (-0.72, 0.72):
        pb.add_box("mat_hull_titanium", Vector((0.0, sy, 0.36)), Vector((1.20, 0.20, 0.12)), bevel=0.016, segments=2)
        # Glowing end-docking edge strips + alignment sockets
        pb.add_box("mat_3_emissive", Vector((0.0, sy * 1.14, 0.35)), Vector((0.52, 0.028, 0.036)))
        pb.add_box("mat_accent_team", Vector((0.0, sy * 0.99, 0.425)), Vector((0.46, 0.045, 0.014)))

    # Recessed industrial grated steel deck ribs (4x6 grid panels)
    for gx in (-0.24, 0.24):
        pb.add_box("mat_dome_frame", Vector((gx, 0.0, 0.365)), Vector((0.036, 1.24, 0.024)))
    for gy in (-0.42, -0.14, 0.14, 0.42):
        pb.add_box("mat_dome_frame", Vector((0.0, gy, 0.365)), Vector((0.92, 0.032, 0.024)))
    for i in range(9):
        gy = -0.52 + i * 0.13
        pb.add_box("mat_dark_steel", Vector((0.0, gy, 0.368)), Vector((0.90, 0.014, 0.016)))

    # 4 beveled corner bumper blocks + steel mooring cleats
    for sx in (-0.55, 0.55):
        for sy in (-0.68, 0.68):
            pb.add_box("mat_hull_titanium", Vector((sx, sy, 0.37)), Vector((0.24, 0.24, 0.14)), bevel=0.020, segments=2)
            pb.add_torus("mat_dome_frame", Vector((sx, sy, 0.445)), 0.055, 0.014, major_segs=14, minor_segs=6)

    # Twin ochre-yellow tubular side grab-rail barriers on stanchions + glowing side strips
    for sx in (-0.58, 0.58):
        pb.add_strut("mat_catwalk_gold", Vector((sx, -0.44, 0.52)), Vector((sx, 0.44, 0.52)), 0.020, 0.020, segs=8)
        for ry in (-0.44, 0.0, 0.44):
            pb.add_strut("mat_catwalk_gold", Vector((sx, ry, 0.40)), Vector((sx, ry, 0.52)), 0.016, 0.016, segs=8)
        pb.add_box("mat_3_emissive", Vector((sx * 1.13, 0.0, 0.35)), Vector((0.024, 0.68, 0.032)))

    pb.build_object(parent=root)
    return root


# =============================================================================
# 4. VULCAN IRONWORKS — ARMORED WATER BRIDGE (1E)
# =============================================================================
def build_bridge_ironworks(mats: dict):
    root = _make_root("BridgeIronworksRoot")
    pb = PartBuilder("Mesh", mats)

    # Twin heavy dark-gunmetal armored cylindrical pontoons (x = ±0.48)
    for sx in (-0.48, 0.48):
        pb.add_cylinder("mat_citadel_armor", Vector((sx, 0.0, 0.06)), 0.22, 0.22, 1.44, segs=16,
                        rot=Euler((math.pi * 0.5, 0, 0), "XYZ"), smooth=False, uv_scale=0.8)
        for sy in (-0.72, 0.72):
            pb.add_cylinder("mat_dark_steel", Vector((sx, sy, 0.06)), 0.22, 0.16, 0.14, segs=12,
                            rot=Euler((math.pi * 0.5 if sy > 0 else -math.pi * 0.5, 0, 0), "XYZ"), smooth=False)
        for cy in (-0.46, 0.0, 0.46):
            pb.add_cylinder("mat_dome_frame", Vector((sx, cy, 0.06)), 0.238, 0.238, 0.065, segs=16,
                            rot=Euler((math.pi * 0.5, 0, 0), "XYZ"), smooth=False)
            pb.add_box("mat_dark_steel", Vector((sx, cy, 0.25)), Vector((0.26, 0.11, 0.15)), bevel=0.010)

    # Heavy beveled dark-gunmetal armored tactical deck slab (z = 0.34)
    pb.add_box("mat_dark_steel", Vector((0.0, 0.0, 0.31)), Vector((1.26, 1.62, 0.09)), bevel=0.016, segments=2)
    for sx in (-0.58, 0.58):
        pb.add_box("mat_citadel_armor", Vector((sx, 0.0, 0.36)), Vector((0.20, 1.56, 0.14)), bevel=0.018, segments=2)
    for sy in (-0.74, 0.74):
        pb.add_box("mat_citadel_armor", Vector((0.0, sy, 0.36)), Vector((1.24, 0.22, 0.14)), bevel=0.018, segments=2)
        pb.add_box("mat_3_emissive", Vector((0.0, sy * 1.15, 0.35)), Vector((0.56, 0.028, 0.038)))
        pb.add_box("mat_accent_team", Vector((0.0, sy * 1.0, 0.435)), Vector((0.48, 0.05, 0.016)))

    # Industrial grated tactical deck ribbing
    for gx in (-0.28, 0.0, 0.28):
        pb.add_box("mat_dome_frame", Vector((gx, 0.0, 0.362)), Vector((0.042, 1.28, 0.028)))
    for i in range(10):
        gy = -0.54 + i * 0.12
        pb.add_box("mat_dome_frame", Vector((0.0, gy, 0.365)), Vector((0.94, 0.020, 0.018)))

    # 4 heavy beveled armor corner clamp blocks + heavy dark-steel grab bars
    for sx in (-0.58, 0.58):
        for sy in (-0.70, 0.70):
            pb.add_box("mat_citadel_armor", Vector((sx, sy, 0.38)), Vector((0.26, 0.26, 0.16)), bevel=0.022, segments=2)
            pb.add_box("mat_dome_frame", Vector((sx, sy, 0.465)), Vector((0.12, 0.12, 0.032)), bevel=0.005)
        pb.add_strut("mat_dome_frame", Vector((sx, -0.46, 0.54)), Vector((sx, 0.46, 0.54)), 0.024, 0.024, segs=8)
        for ry in (-0.46, 0.46):
            pb.add_strut("mat_dark_steel", Vector((sx, ry, 0.41)), Vector((sx, ry, 0.54)), 0.024, 0.024, segs=8)
        pb.add_box("mat_3_emissive", Vector((sx * 1.16, 0.0, 0.35)), Vector((0.024, 0.74, 0.036)))

    pb.build_object(parent=root)
    return root


# =============================================================================
# 5. SOLSTICE BIOSPHERE — RECON BALLOON / AEROSTAT (3E)
# =============================================================================
def build_balloon_biosphere(mats: dict):
    root = _make_root("BalloonBiosphereRoot")
    pb = PartBuilder("Mesh", mats)
    # Front faces -Y (Godot +Z). Hovering center at z = 0.88 so icon & sky flight both look crisp.
    zc = 0.88
    rot_blimp = Euler((math.pi * 0.5, 0, 0), "XYZ")  # lathe +Z maps to -Y (nose!)

    # Pressurized NASA blimp envelope: gold-Kapton nose + segmented white-titanium mid + gold-Kapton tail
    pb.add_lathe(
        "mat_gold_foil",
        [(0.11, 0.84), (0.24, 0.76), (0.35, 0.62), (0.42, 0.44), (0.44, 0.32)],
        segs=28, center=Vector((0, 0, zc)), rot=rot_blimp, uv_scale=1.2,
    )
    pb.add_lathe(
        "mat_hull_titanium",
        [(0.44, 0.32), (0.46, 0.14), (0.46, -0.14), (0.43, -0.34)],
        segs=28, center=Vector((0, 0, zc)), rot=rot_blimp, uv_scale=0.85,
    )
    pb.add_lathe(
        "mat_gold_foil",
        [(0.43, -0.34), (0.38, -0.52), (0.28, -0.68), (0.16, -0.80)],
        segs=28, center=Vector((0, 0, zc)), rot=rot_blimp, uv_scale=1.2,
    )
    # White-titanium nose mooring cap + glowing forward beacon ring
    pb.add_dome("mat_hull_titanium", Vector((0, -0.82, zc)), 0.135, z_scale=0.68, segs=20, rings=5,
                rot=Euler((math.pi * 0.5, 0, 0), "XYZ"), cap_open=False)
    pb.add_torus("mat_3_emissive", Vector((0, -0.83, zc)), 0.118, 0.012, major_segs=20, minor_segs=6,
                 rot=Euler((math.pi * 0.5, 0, 0), "XYZ"))
    # Structural metal hoop ribs along the envelope
    for ry, rr in ((-0.32, 0.448), (0.0, 0.466), (0.34, 0.438)):
        pb.add_torus("mat_dome_frame", Vector((0, ry, zc)), rr, 0.015, major_segs=28, minor_segs=6,
                     rot=Euler((math.pi * 0.5, 0, 0), "XYZ"))
    # Rear shrouded vector thruster nozzle
    pb.add_cylinder("mat_dark_steel", Vector((0, 0.85, zc)), 0.14, 0.10, 0.16, segs=18, rot=rot_blimp)
    pb.add_cylinder("mat_3_emissive", Vector((0, 0.91, zc)), 0.09, 0.07, 0.05, segs=16, rot=rot_blimp)

    # Twin side equipment pods + angled solar wing arrays (x = ±0.46..±0.94)
    for sx in (-1.0, 1.0):
        pb.add_cylinder("mat_hull_titanium", Vector((sx * 0.47, 0.05, zc - 0.06)), 0.075, 0.075, 0.44, segs=14, rot=rot_blimp)
        pb.add_box("mat_accent_team", Vector((sx * 0.52, 0.05, zc - 0.06)), Vector((0.025, 0.24, 0.032)))
        # Solar panel frame + dark photovoltaic grid + ochre trim edges
        w_xf = Matrix.Translation(Vector((sx * 0.74, 0.08, zc - 0.04))) @ Euler((0, sx * math.radians(-16), 0), "XYZ").to_matrix().to_4x4()
        pb.add_box("mat_dome_frame", Vector((0, 0, 0)), Vector((0.46, 0.28, 0.024)), xf=w_xf, bevel=0.004)
        pb.add_box("mat_dark_steel", Vector((0, 0, 0.004)), Vector((0.42, 0.24, 0.022)), xf=w_xf)
        for gx in (-0.12, 0.0, 0.12):
            pb.add_box("mat_catwalk_gold", Vector((gx, 0, 0.014)), Vector((0.012, 0.24, 0.008)), xf=w_xf)
        pb.add_box("mat_catwalk_gold", Vector((0, 0, 0.014)), Vector((0.42, 0.012, 0.008)), xf=w_xf)

    # Cruciform 4-fin swept rear stabilizers (top, bottom, left, right)
    for k in range(4):
        a = k * (math.pi * 0.5)
        fxf = Matrix.Translation(Vector((0, 0.0, zc))) @ Euler((0, a, 0), "XYZ").to_matrix().to_4x4()
        # Fin in local +X, extending backward along +Y! Rotate add_fin (which uses +X radial, +Z length)
        fin_rot = Euler((math.pi * 0.5, 0, 0), "XYZ")
        pb.add_fin("mat_hull_titanium", 0.24, 0.62, -0.78, -0.44, -0.86, -0.60, 0.032, xf=fxf, rot=fin_rot)
        pb.add_fin("mat_catwalk_gold", 0.54, 0.63, -0.84, -0.60, -0.86, -0.62, 0.036, xf=fxf, rot=fin_rot)

    # Suspended ventral multi-lens optical sensor gondola (z = 0.38)
    g_c = Vector((0.0, -0.06, 0.38))
    for sx in (-0.16, 0.16):
        for sy in (-0.14, 0.14):
            pb.add_strut("mat_dome_frame", Vector((sx * 1.4, sy * 1.4, zc - 0.36)), g_c + Vector((sx, sy, 0.08)), 0.014, 0.012, segs=6)
    pb.add_box("mat_hull_titanium", g_c, Vector((0.36, 0.42, 0.18)), bevel=0.022, segments=2)
    pb.add_box("mat_dark_steel", g_c + Vector((0, 0, -0.08)), Vector((0.28, 0.34, 0.06)), bevel=0.010)
    # Forward twin telephoto optical lenses + glowing side telemetry LEDs
    for lx in (-0.09, 0.09):
        pb.add_cylinder("mat_dark_steel", g_c + Vector((lx, -0.22, -0.01)), 0.072, 0.064, 0.10, segs=16, rot=rot_blimp)
        pb.add_dome("mat_dome_glass", g_c + Vector((lx, -0.26, -0.01)), 0.056, z_scale=0.55, segs=14, rings=4, rot=rot_blimp, cap_open=False)
        pb.add_cylinder("mat_3_emissive", g_c + Vector((lx, -0.25, -0.01)), 0.040, 0.040, 0.03, segs=14, rot=rot_blimp)
    for sx in (-0.185, 0.185):
        pb.add_cylinder("mat_3_emissive", g_c + Vector((sx, 0.04, 0.0)), 0.026, 0.026, 0.02, segs=10,
                        rot=Euler((0, math.pi * 0.5, 0), "XYZ"))

    pb.build_object(parent=root)

    # AnimSpinner: rotating ventral radar/optic scanner dish beneath gondola
    sp = PartBuilder("AnimSpinner", mats)
    sp.add_cylinder("mat_dark_steel", Vector((0, 0, 0)), 0.09, 0.07, 0.07, segs=12)
    sp.add_box("mat_dome_frame", Vector((0, -0.06, -0.02)), Vector((0.18, 0.05, 0.05)), bevel=0.006)
    sp.add_cylinder("mat_3_emissive", Vector((0, -0.09, -0.02)), 0.028, 0.028, 0.03, segs=10, rot=rot_blimp)
    sp.build_object(parent=root, location=Vector((0.0, -0.04, 0.25)))
    return root


# =============================================================================
# 6. VULCAN IRONWORKS — STEALTH RECON AEROSTAT (3E)
# =============================================================================
def build_balloon_ironworks(mats: dict):
    root = _make_root("BalloonIronworksRoot")
    pb = PartBuilder("Mesh", mats)
    zc = 0.84
    rot_fwd = Euler((math.pi * 0.5, 0, 0), "XYZ")

    # Faceted dark-gunmetal stealth diamond lifting-body fuselage (front -Y, rear +Y)
    # Central armored core deck + sloped nose wedge + sloped tail taper
    pb.add_tapered_prism(
        "mat_citadel_armor",
        Vector((0.0, -0.84, zc - 0.06)), Vector((0.0, -0.78, zc + 0.06)), 0.34, 0.28,
        Vector((0.0, -0.08, zc - 0.16)), Vector((0.0, -0.08, zc + 0.24)), 0.96, 0.68,
        Vector((1.0, 0.0, 0.0)), bevel=0.026, segments=2,
    )
    pb.add_tapered_prism(
        "mat_citadel_armor",
        Vector((0.0, -0.08, zc - 0.16)), Vector((0.0, -0.08, zc + 0.24)), 0.96, 0.68,
        Vector((0.0, 0.84, zc - 0.08)), Vector((0.0, 0.78, zc + 0.12)), 0.42, 0.30,
        Vector((1.0, 0.0, 0.0)), bevel=0.026, segments=2,
    )
    # Recessed stealth nose sensor slit + flush glowing flank strips + dorsal stealth spine panels + rear thruster vent
    pb.add_box("mat_dark_steel", Vector((0.0, -0.82, zc)), Vector((0.28, 0.08, 0.08)), bevel=0.008)
    pb.add_box("mat_3_emissive", Vector((0.0, -0.85, zc)), Vector((0.22, 0.028, 0.032)))
    # Stepped dorsal armor cowling & recessed top radiator vents
    pb.add_tapered_prism(
        "mat_citadel_armor",
        Vector((0.0, -0.48, zc + 0.14)), Vector((0.0, -0.44, zc + 0.21)), 0.34, 0.24,
        Vector((0.0, 0.42, zc + 0.16)), Vector((0.0, 0.38, zc + 0.28)), 0.48, 0.34,
        Vector((1.0, 0.0, 0.0)), bevel=0.016, segments=2,
    )
    for ry in (-0.18, 0.02, 0.22):
        pb.add_box("mat_dark_steel", Vector((0.0, ry, zc + 0.26)), Vector((0.28, 0.12, 0.03)), bevel=0.004)
    for sx in (-1.0, 1.0):
        # Flush cheek armor blisters + recessed glowing intake slits
        pb.add_box("mat_dark_steel", Vector((sx * 0.35, -0.26, zc + 0.02)), Vector((0.075, 0.44, 0.068)),
                   rot=Euler((0, 0, sx * math.radians(22)), "XYZ"), bevel=0.008)
        pb.add_box("mat_3_emissive", Vector((sx * 0.37, -0.26, zc + 0.02)), Vector((0.036, 0.36, 0.026)),
                   rot=Euler((0, 0, sx * math.radians(22)), "XYZ"))
        pb.add_box("mat_dome_frame", Vector((sx * 0.30, 0.16, zc + 0.24)), Vector((0.055, 0.46, 0.026)), bevel=0.004)
        pb.add_box("mat_accent_team", Vector((sx * 0.30, 0.16, zc + 0.258)), Vector((0.028, 0.38, 0.014)))
    pb.add_box("mat_dark_steel", Vector((0.0, 0.82, zc + 0.02)), Vector((0.32, 0.10, 0.12)), bevel=0.010)
    pb.add_box("mat_3_emissive", Vector((0.0, 0.86, zc + 0.02)), Vector((0.24, 0.03, 0.055)))

    # Twin side swivel vector-thruster pods (x = ±0.56)
    for sx in (-1.0, 1.0):
        pb.add_strut("mat_dark_steel", Vector((sx * 0.42, 0.10, zc - 0.04)), Vector((sx * 0.58, 0.12, zc - 0.06)), 0.045, 0.042, segs=8)
        pb.add_box("mat_citadel_armor", Vector((sx * 0.62, 0.12, zc - 0.06)), Vector((0.18, 0.28, 0.20)), bevel=0.016, segments=2)
        pb.add_cylinder("mat_dark_steel", Vector((sx * 0.62, 0.25, zc - 0.06)), 0.075, 0.065, 0.08, segs=12, rot=rot_fwd)
        pb.add_cylinder("mat_3_emissive", Vector((sx * 0.62, 0.28, zc - 0.06)), 0.055, 0.055, 0.03, segs=12, rot=rot_fwd)

    # Angular stealth V-tail upper fins + twin swept horizontal rear fins
    for sx in (-1.0, 1.0):
        vxf = Matrix.Translation(Vector((sx * 0.18, 0.66, zc + 0.14))) @ Euler((math.radians(-20), sx * math.radians(28), 0), "XYZ").to_matrix().to_4x4()
        pb.add_box("mat_citadel_armor", Vector((0, 0, 0.18)), Vector((0.042, 0.34, 0.34)), xf=vxf, bevel=0.008)
        hxf = Matrix.Translation(Vector((sx * 0.44, 0.64, zc - 0.02))) @ Euler((0, 0, sx * math.radians(-24)), "XYZ").to_matrix().to_4x4()
        pb.add_box("mat_citadel_armor", Vector((0, 0, 0)), Vector((0.40, 0.28, 0.042)), xf=hxf, bevel=0.008)

    # Ventral armored reconnaissance sensor pod housing
    pb.add_box("mat_dark_steel", Vector((0.0, -0.18, zc - 0.22)), Vector((0.44, 0.50, 0.14)), bevel=0.016, segments=2)
    pb.build_object(parent=root)

    # AnimSpinner: rotating twin-optic armored stealth recon turret beneath the fuselage
    sp = PartBuilder("AnimSpinner", mats)
    sp.add_box("mat_citadel_armor", Vector((0, 0, 0)), Vector((0.30, 0.32, 0.16)), bevel=0.016, segments=2)
    for lx in (-0.08, 0.08):
        sp.add_cylinder("mat_dark_steel", Vector((lx, -0.18, -0.01)), 0.068, 0.060, 0.11, segs=14, rot=rot_fwd)
        sp.add_dome("mat_dome_glass", Vector((lx, -0.22, -0.01)), 0.052, z_scale=0.55, segs=12, rings=4, rot=rot_fwd, cap_open=False)
        sp.add_cylinder("mat_3_emissive", Vector((lx, -0.21, -0.01)), 0.038, 0.038, 0.03, segs=12, rot=rot_fwd)
    sp.build_object(parent=root, location=Vector((0.0, -0.18, zc - 0.34)))
    return root


# =============================================================================
# 7. SOLSTICE BIOSPHERE — PROXIMITY MINE (3E)
# =============================================================================
def build_mine_biosphere(mats: dict):
    root = _make_root("MineBiosphereRoot")
    pb = PartBuilder("Mesh", mats)

    # Low-profile circular NASA white-titanium & gold-Kapton proximity mine disc (R = 0.62)
    pb.add_cylinder("mat_dark_steel", Vector((0, 0, -0.04)), 0.64, 0.60, 0.14, segs=30)
    pb.add_cylinder("mat_gold_foil", Vector((0, 0, 0.08)), 0.60, 0.54, 0.14, segs=30, uv_scale=1.3, circ_tiles=3.0)
    pb.add_cylinder("mat_hull_titanium", Vector((0, 0, 0.19)), 0.38, 0.34, 0.11, segs=24)
    pb.add_torus("mat_dome_frame", Vector((0, 0, 0.16)), 0.56, 0.016, major_segs=30, minor_segs=6)

    # Central recessed glowing proximity eye under smoked frosted lens
    pb.add_frustum_ring("mat_dark_steel", 0.22, 0.28, 0.15, 0.24, 0.15, 0.22, segs=24)
    pb.add_dome("mat_3_emissive", Vector((0, 0, 0.24)), 0.135, z_scale=0.45, segs=20, rings=5, cap_open=False)
    pb.add_dome("mat_dome_glass", Vector((0, 0, 0.245)), 0.150, z_scale=0.52, segs=20, rings=5, cap_open=False)

    # 6 radial white-titanium armor wedge plates + 3 hinged upright trip-sensor blades + 3 anchor pins
    for k in range(6):
        a = k * (math.pi / 3.0)
        xf = Euler((0, 0, a), "XYZ").to_matrix().to_4x4()
        pb.add_box("mat_hull_titanium", Vector((0.44, 0.0, 0.14)), Vector((0.28, 0.19, 0.10)),
                   rot=Euler((0, math.radians(18), 0), "XYZ"), xf=xf, bevel=0.012, segments=2)
        if k % 2 == 0:
            # Hinged upright proximity trip-sensor blade angled outward at 120 deg intervals
            pb.add_box("mat_dark_steel", Vector((0.52, 0.0, 0.18)), Vector((0.12, 0.11, 0.10)), xf=xf, bevel=0.008)
            pb.add_box("mat_hull_titanium", Vector((0.62, 0.0, 0.34)), Vector((0.06, 0.11, 0.34)),
                       rot=Euler((0, math.radians(32), 0), "XYZ"), xf=xf, bevel=0.008)
            pb.add_box("mat_3_emissive", Vector((0.60, 0.0, 0.36)), Vector((0.025, 0.05, 0.20)),
                       rot=Euler((0, math.radians(32), 0), "XYZ"), xf=xf)
            pb.add_strut("mat_dome_frame", Vector((0.56, 0.0, 0.24)), Vector((0.76, 0.0, 0.0)), 0.014, 0.012, segs=6, xf=xf)
            pb.add_cylinder("mat_dark_steel", Vector((0.76, 0.0, -0.02)), 0.055, 0.045, 0.10, segs=10, xf=xf)
        else:
            # Perimeter anchor pin & gold-ochre hazard clip
            pb.add_box("mat_catwalk_gold", Vector((0.46, 0.0, 0.20)), Vector((0.08, 0.12, 0.022)), xf=xf)
            pb.add_box("mat_dark_steel", Vector((0.63, 0.0, 0.04)), Vector((0.10, 0.12, 0.14)), xf=xf, bevel=0.008)

    pb.build_object(parent=root)
    return root


# =============================================================================
# 8. VULCAN IRONWORKS — STEALTH SPIDER PROXIMITY MINE (3E)
# =============================================================================
def build_mine_ironworks(mats: dict):
    root = _make_root("MineIronworksRoot")
    pb = PartBuilder("Mesh", mats)
    hex_rot = Euler((0, 0, math.pi / 6.0), "XYZ")

    # Stepped chamfered dark-gunmetal hexagonal stealth mine carapace (R = 0.62)
    pb.add_cylinder("mat_dark_steel", Vector((0, 0, -0.04)), 0.62, 0.56, 0.14, segs=6, rot=hex_rot, smooth=False)
    pb.add_cylinder("mat_citadel_armor", Vector((0, 0, 0.10)), 0.62, 0.48, 0.16, segs=6, rot=hex_rot, smooth=False, uv_scale=0.8)
    pb.add_cylinder("mat_citadel_armor", Vector((0, 0, 0.22)), 0.44, 0.32, 0.10, segs=6, rot=hex_rot, smooth=False, uv_scale=0.8)

    # Central hexagonal recessed stealth proximity sensor eye
    pb.add_frustum_ring("mat_dark_steel", 0.25, 0.30, 0.12, 0.22, 0.12, 0.20, segs=6, xf=hex_rot.to_matrix().to_4x4(), smooth=False)
    pb.add_cylinder("mat_3_emissive", Vector((0, 0, 0.27)), 0.105, 0.095, 0.04, segs=6, rot=hex_rot, smooth=False)

    # 6 armored radial petal ridges, glowing chevron slits & articulated spider claw legs
    for k in range(6):
        a = k * (math.pi / 3.0)
        xf = Euler((0, 0, a), "XYZ").to_matrix().to_4x4()
        # Raised chamfered armor ridge on carapace facet
        pb.add_box("mat_citadel_armor", Vector((0.40, 0.0, 0.18)), Vector((0.30, 0.22, 0.08)),
                   rot=Euler((0, math.radians(20), 0), "XYZ"), xf=xf, bevel=0.012, segments=2)
        pb.add_box("mat_3_emissive", Vector((0.34, 0.0, 0.245)), Vector((0.14, 0.032, 0.018)),
                   rot=Euler((0, math.radians(18), 0), "XYZ"), xf=xf)
        # Articulated heavy hydraulic spider anchor claw at each vertex
        cxf = Euler((0, 0, a + math.pi / 6.0), "XYZ").to_matrix().to_4x4()
        pb.add_cylinder("mat_dark_steel", Vector((0.56, 0.0, 0.12)), 0.045, 0.045, 0.12, segs=10,
                        rot=Euler((math.pi * 0.5, 0, 0), "XYZ"), xf=cxf)
        pb.add_box("mat_citadel_armor", Vector((0.68, 0.0, 0.10)), Vector((0.20, 0.095, 0.085)),
                   rot=Euler((0, math.radians(22), 0), "XYZ"), xf=cxf, bevel=0.010, segments=2)
        pb.add_box("mat_dark_steel", Vector((0.79, 0.0, -0.02)), Vector((0.11, 0.085, 0.18)),
                   rot=Euler((0, math.radians(-18), 0), "XYZ"), xf=cxf, bevel=0.008)
        pb.add_box("mat_dome_frame", Vector((0.76, 0.0, 0.06)), Vector((0.06, 0.06, 0.04)), xf=cxf, bevel=0.004)

    pb.build_object(parent=root)
    return root


def main():
    builders = [
        ("capacitor_biosphere", build_capacitor_biosphere, False),
        ("capacitor_ironworks", build_capacitor_ironworks, True),
        ("bridge_biosphere", build_bridge_biosphere, False),
        ("bridge_ironworks", build_bridge_ironworks, True),
        ("balloon_biosphere", build_balloon_biosphere, False),
        ("balloon_ironworks", build_balloon_ironworks, True),
        ("mine_biosphere", build_mine_biosphere, False),
        ("mine_ironworks", build_mine_ironworks, True),
    ]
    for stem, build_fn, is_iron in builders:
        clear_scene()
        mats = create_ironworks_materials() if is_iron else create_biosphere_materials()
        build_fn(mats)
        export_glb_and_blend(stem)

    if RENDER_PREVIEWS:
        out_png = os.path.join(PREVIEW_DIR, "hero_wave2_sheet.png")
        render_contact_sheet(builders, out_png, cols=4, spacing=2.8, cam_height=5.8, cam_dist=11.6, res_x=1800, res_y=960, samples=28)


if __name__ == "__main__":
    main()
