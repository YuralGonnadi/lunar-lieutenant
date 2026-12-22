"""
Batch 3 — Deployable & Mobile Models (8 models):
  - bridge_biosphere, bridge_ironworks
  - mine_biosphere, mine_ironworks
  - balloon_biosphere, balloon_ironworks
  - crawler_biosphere, crawler_ironworks

Run via:
  "C:\Program Files\Blender Foundation\Blender 5.0\blender.exe" --background --python tools/build_deployable_models.py -- --render-previews
"""

import math
import os
import sys
import bpy
from mathutils import Vector, Matrix, Euler

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from ll_blender_kit import PartBuilder, run_batch

ARGV = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
RENDER_PREVIEWS = "--render-previews" in ARGV


def _make_root(name: str):
    r = bpy.data.objects.new(name, None)
    bpy.context.scene.collection.objects.link(r)
    return r


# =============================================================================
# 1. WATER BRIDGE (Mesh only, buoyant R ~ 1.05, z=-0.18..0.28)
# =============================================================================

def build_bridge_biosphere(mats: dict):
    root = _make_root("BridgeBiosphereRoot")
    pb = PartBuilder("Mesh", mats)
    # Hexagonal white-titanium buoyant pontoon deck
    pb.add_cylinder("mat_dark_steel", Vector((0, 0, -0.05)), 1.00, 0.96, 0.24, segs=6, smooth=False)
    pb.add_cylinder("mat_hull_titanium", Vector((0, 0, 0.14)), 0.94, 0.90, 0.16, segs=6, smooth=False)
    pb.add_frustum_ring("mat_dark_steel", 0.20, 0.26, 0.0, 0.72, 0.0, 0.68, segs=6, smooth=False)
    for k in range(6):
        ang = k * (math.pi / 3.0)
        xf = Euler((0, 0, ang), "XYZ").to_matrix().to_4x4()
        pb.add_cylinder("mat_hull_titanium", Vector((0.88, 0, 0.04)), 0.16, 0.14, 0.34, segs=14, xf=xf)
        pb.add_box("mat_accent_team", Vector((0.88, 0, 0.22)), Vector((0.18, 0.22, 0.04)), xf=xf)
        pb.add_box("mat_3_emissive", Vector((0.76, 0, 0.25)), Vector((0.06, 0.18, 0.02)), xf=xf)
    pb.add_torus("mat_3_emissive", Vector((0, 0, 0.26)), 0.44, 0.016, major_segs=18, minor_segs=6)
    pb.build_object(parent=root)
    return root


def build_bridge_ironworks(mats: dict):
    root = _make_root("BridgeIronworksRoot")
    pb = PartBuilder("Mesh", mats)
    oct_rot = Euler((0, 0, math.pi / 8.0), "XYZ")
    pb.add_cylinder("mat_dark_steel", Vector((0, 0, -0.05)), 1.04, 1.00, 0.26, segs=8, rot=oct_rot, smooth=False)
    pb.add_cylinder("mat_citadel_armor", Vector((0, 0, 0.15)), 0.96, 0.92, 0.18, segs=8, rot=oct_rot, smooth=False)
    for k in range(8):
        ang = k * (math.pi * 0.25)
        xf = Euler((0, 0, ang), "XYZ").to_matrix().to_4x4()
        pb.add_box("mat_dark_steel", Vector((0.94, 0, 0.10)), Vector((0.20, 0.24, 0.26)), xf=xf, bevel=0.015)
        if k % 2 == 0:
            pb.add_box("mat_dome_frame", Vector((0.82, 0, 0.28)), Vector((0.10, 0.10, 0.10)), xf=xf, bevel=0.01)
            pb.add_box("mat_accent_team", Vector((0.96, 0, 0.20)), Vector((0.04, 0.18, 0.05)), xf=xf)
        else:
            pb.add_box("mat_3_emissive", Vector((0.95, 0, 0.16)), Vector((0.03, 0.16, 0.04)), xf=xf)
    pb.add_frustum_ring("mat_3_emissive", 0.23, 0.26, 0.42, 0.48, 0.42, 0.48, segs=8, smooth=False)
    pb.build_object(parent=root)
    return root


# =============================================================================
# 2. PROXIMITY MINE (R ~ 0.56, AnimSpinner at z=0.22)
# =============================================================================

def build_mine_biosphere(mats: dict):
    root = _make_root("MineBiosphereRoot")
    pb = PartBuilder("Mesh", mats)
    pb.add_cylinder("mat_dark_steel", Vector((0, 0, 0.02)), 0.48, 0.44, 0.16, segs=22)
    pb.add_cylinder("mat_hull_titanium", Vector((0, 0, 0.14)), 0.40, 0.32, 0.14, segs=22)
    for k in range(3):
        ang = k * (2.0 * math.pi / 3.0)
        xf = Euler((0, 0, ang), "XYZ").to_matrix().to_4x4()
        pb.add_strut("mat_dome_frame", Vector((0.36, 0, 0.10)), Vector((0.56, 0, -0.02)), 0.05, 0.024, segs=8, xf=xf)
        pb.add_box("mat_accent_team", Vector((0.40, 0, 0.14)), Vector((0.10, 0.08, 0.05)), xf=xf)
    pb.build_object(parent=root)

    pb_s = PartBuilder("AnimSpinner", mats)
    pb_s.add_dome("mat_dome_glass", Vector((0, 0, 0.0)), 0.18, 0.72, segs=18, rings=7, lat_min=0, lat_max=math.pi * 0.5)
    pb_s.add_torus("mat_3_emissive", Vector((0, 0, 0.02)), 0.25, 0.02, major_segs=20, minor_segs=6)
    pb_s.add_box("mat_dome_frame", Vector((0, 0, 0.06)), Vector((0.50, 0.04, 0.03)))
    pb_s.add_box("mat_dome_frame", Vector((0, 0, 0.06)), Vector((0.04, 0.50, 0.03)))
    pb_s.build_object(parent=root, location=Vector((0.0, 0.0, 0.22)))
    return root


def build_mine_ironworks(mats: dict):
    root = _make_root("MineIronworksRoot")
    pb = PartBuilder("Mesh", mats)
    pb.add_cylinder("mat_dark_steel", Vector((0, 0, 0.02)), 0.50, 0.44, 0.16, segs=8, smooth=False)
    pb.add_cylinder("mat_citadel_armor", Vector((0, 0, 0.15)), 0.40, 0.30, 0.14, segs=8, smooth=False)
    for k in range(6):
        ang = k * (math.pi / 3.0)
        xf = Euler((0, 0, ang), "XYZ").to_matrix().to_4x4()
        pb.add_strut("mat_dome_frame", Vector((0.36, 0, 0.12)), Vector((0.56, 0, 0.02)), 0.055, 0.02, segs=6, xf=xf)
        if k % 2 == 0:
            pb.add_box("mat_3_emissive", Vector((0.39, 0, 0.12)), Vector((0.06, 0.10, 0.04)), xf=xf)
    pb.build_object(parent=root)

    pb_s = PartBuilder("AnimSpinner", mats)
    pb_s.add_dome("mat_3_emissive", Vector((0, 0, 0)), 0.16, 0.72, segs=12, rings=6, lat_min=0, lat_max=math.pi * 0.5)
    pb_s.add_frustum_ring("mat_citadel_armor", -0.02, 0.04, 0.22, 0.30, 0.22, 0.29, segs=8, smooth=False)
    pb_s.add_box("mat_dome_frame", Vector((0, 0, 0.06)), Vector((0.46, 0.05, 0.04)))
    pb_s.build_object(parent=root, location=Vector((0.0, 0.0, 0.22)))
    return root


# =============================================================================
# 3. RECON BALLOON (Aerostat hovering, AnimSpinner at z=-0.52)
# =============================================================================

def build_balloon_biosphere(mats: dict):
    root = _make_root("BalloonBiosphereRoot")
    pb = PartBuilder("Mesh", mats)
    # Ribbed NASA lunar aerostat envelope
    pb.add_lathe("mat_hull_titanium", [
        (0.05, -0.34), (0.38, -0.22), (0.64, 0.04), (0.72, 0.34),
        (0.66, 0.64), (0.42, 0.88), (0.06, 0.98),
    ], segs=24)
    # Vertical structural straps & team band
    pb.add_torus("mat_accent_team", Vector((0, 0, 0.34)), 0.725, 0.032, major_segs=24, minor_segs=6)
    pb.add_torus("mat_3_emissive", Vector((0, 0, 0.26)), 0.71, 0.016, major_segs=24, minor_segs=6)
    for k in range(4):
        ang = k * (math.pi * 0.5)
        xf = Euler((0, 0, ang), "XYZ").to_matrix().to_4x4()
        pb.add_fin("mat_dome_frame", 0.56, 0.84, -0.02, 0.34, -0.10, 0.14, 0.032, xf=xf)
        pb.add_strut("mat_dome_frame", Vector((0.30, 0, -0.24)), Vector((0.18, 0, -0.52)), 0.016, 0.014, segs=6, xf=xf)
    # Gold-foil suspended telemetry gondola
    pb.add_cylinder("mat_gold_foil", Vector((0, 0, -0.50)), 0.20, 0.22, 0.20, segs=18)
    pb.add_dome("mat_dome_glass", Vector((0, 0, -0.32)), 0.32, 0.38, segs=20, rings=6, lat_min=-math.pi * 0.5, lat_max=0.0)
    pb.build_object(parent=root)

    pb_s = PartBuilder("AnimSpinner", mats)
    pb_s.add_cylinder("mat_dark_steel", Vector((0, 0, -0.10)), 0.06, 0.06, 0.14, segs=12)
    pb_s.add_box("mat_hull_titanium", Vector((0, -0.12, -0.16)), Vector((0.46, 0.08, 0.10)), bevel=0.01)
    pb_s.add_box("mat_3_emissive", Vector((0, -0.17, -0.16)), Vector((0.32, 0.02, 0.04)))
    pb_s.build_object(parent=root, location=Vector((0.0, 0.0, -0.52)))
    return root


def build_balloon_ironworks(mats: dict):
    root = _make_root("BalloonIronworksRoot")
    pb = PartBuilder("Mesh", mats)
    # Faceted armored dirigible-drone
    pb.add_lathe("mat_citadel_armor", [
        (0.08, -0.30), (0.44, -0.18), (0.72, 0.08), (0.76, 0.36),
        (0.68, 0.64), (0.42, 0.88), (0.10, 0.96),
    ], segs=8, smooth=False)
    pb.add_frustum_ring("mat_dark_steel", 0.28, 0.40, 0.72, 0.79, 0.72, 0.79, segs=8, smooth=False)
    pb.add_frustum_ring("mat_3_emissive", 0.20, 0.26, 0.70, 0.77, 0.70, 0.77, segs=8, smooth=False)
    for k in range(4):
        ang = k * (math.pi * 0.5)
        xf = Euler((0, 0, ang), "XYZ").to_matrix().to_4x4()
        pb.add_fin("mat_citadel_armor", 0.58, 0.90, -0.04, 0.38, -0.14, 0.16, 0.046, xf=xf)
        pb.add_strut("mat_dark_steel", Vector((0.34, 0, -0.22)), Vector((0.20, 0, -0.52)), 0.024, 0.02, segs=6, xf=xf)
    pb.add_cylinder("mat_citadel_armor", Vector((0, 0, -0.50)), 0.24, 0.26, 0.22, segs=8, smooth=False)
    pb.add_box("mat_accent_team", Vector((0, -0.26, -0.50)), Vector((0.18, 0.04, 0.10)))
    pb.build_object(parent=root)

    pb_s = PartBuilder("AnimSpinner", mats)
    pb_s.add_cylinder("mat_dark_steel", Vector((0, 0, -0.10)), 0.08, 0.08, 0.14, segs=8, smooth=False)
    pb_s.add_box("mat_citadel_armor", Vector((0, 0, -0.16)), Vector((0.56, 0.12, 0.10)), bevel=0.01)
    pb_s.add_box("mat_3_emissive", Vector((0, -0.065, -0.16)), Vector((0.42, 0.02, 0.045)))
    pb_s.build_object(parent=root, location=Vector((0.0, 0.0, -0.52)))
    return root


# =============================================================================
# 4. ASSAULT CRAWLER (Hexapod facing -Y -> Godot +Z, AnimSpinner at z=0.58)
# =============================================================================

def build_crawler_biosphere(mats: dict):
    root = _make_root("CrawlerBiosphereRoot")
    pb = PartBuilder("Mesh", mats)
    # NASA white-titanium hexapod rover shell + gold-foil belly pack
    pb.add_cylinder("mat_gold_foil", Vector((0, 0, 0.28)), 0.36, 0.40, 0.18, segs=12)
    pb.add_cylinder("mat_hull_titanium", Vector((0, 0, 0.44)), 0.46, 0.38, 0.22, segs=12)
    pb.add_box("mat_dark_steel", Vector((0, -0.38, 0.42)), Vector((0.36, 0.20, 0.16)), bevel=0.02)
    pb.add_box("mat_3_emissive", Vector((0, -0.485, 0.42)), Vector((0.26, 0.03, 0.06)))
    pb.add_box("mat_accent_team", Vector((0, 0.06, 0.56)), Vector((0.40, 0.42, 0.03)))
    # 6 articulated lunar rover legs
    for deg in (-52, 0, 52, 128, 180, 232):
        ang = math.radians(deg)
        d = Vector((math.cos(ang), math.sin(ang), 0))
        p_hip = d * 0.38 + Vector((0, 0, 0.36))
        p_knee = d * 0.66 + Vector((0, 0, 0.50))
        p_foot = d * 0.78 + Vector((0, 0, -0.02))
        pb.add_strut("mat_hull_titanium", p_hip, p_knee, 0.06, 0.05, segs=8)
        pb.add_dome("mat_dome_frame", p_knee, 0.066, 1.0, segs=10, rings=5, lat_min=-math.pi * 0.5, lat_max=math.pi * 0.5)
        pb.add_strut("mat_dark_steel", p_knee, p_foot, 0.048, 0.028, segs=8)
        pb.add_cylinder("mat_dome_frame", p_foot, 0.068, 0.045, 0.04, segs=10)
    pb.build_object(parent=root)

    # Dorsal scanning sensor/warhead head
    pb_s = PartBuilder("AnimSpinner", mats)
    pb_s.add_dome("mat_dome_glass", Vector((0, 0, 0.0)), 0.19, 0.72, segs=16, rings=7, lat_min=0, lat_max=math.pi * 0.5)
    pb_s.add_torus("mat_3_emissive", Vector((0, 0, 0.02)), 0.21, 0.018, major_segs=18, minor_segs=6)
    pb_s.build_object(parent=root, location=Vector((0.0, 0.0, 0.58)))
    return root


def build_crawler_ironworks(mats: dict):
    root = _make_root("CrawlerIronworksRoot")
    pb = PartBuilder("Mesh", mats)
    # Armored siege-beetle carapace
    pb.add_cylinder("mat_dark_steel", Vector((0, 0, 0.28)), 0.44, 0.42, 0.20, segs=6, smooth=False)
    pb.add_cylinder("mat_citadel_armor", Vector((0, 0, 0.44)), 0.50, 0.36, 0.24, segs=6, smooth=False)
    pb.add_box("mat_citadel_armor", Vector((0, -0.40, 0.42)), Vector((0.42, 0.24, 0.18)), bevel=0.02)
    pb.add_box("mat_3_emissive", Vector((0, -0.525, 0.42)), Vector((0.30, 0.03, 0.065)))
    for sx in (-0.22, 0.22):
        pb.add_box("mat_dark_steel", Vector((sx, 0.42, 0.42)), Vector((0.14, 0.22, 0.14)), bevel=0.015)
        pb.add_box("mat_3_emissive", Vector((sx, 0.535, 0.42)), Vector((0.09, 0.02, 0.08)))
    # 6 heavy hydraulic armored siege legs
    for deg in (-52, 0, 52, 128, 180, 232):
        ang = math.radians(deg)
        d = Vector((math.cos(ang), math.sin(ang), 0))
        p_hip = d * 0.40 + Vector((0, 0, 0.36))
        p_knee = d * 0.68 + Vector((0, 0, 0.52))
        p_foot = d * 0.80 + Vector((0, 0, -0.02))
        pb.add_strut("mat_citadel_armor", p_hip, p_knee, 0.072, 0.06, segs=6, smooth=False)
        pb.add_dome("mat_dark_steel", p_knee, 0.078, 1.0, segs=8, rings=4, lat_min=-math.pi * 0.5, lat_max=math.pi * 0.5)
        pb.add_strut("mat_dome_frame", p_knee, p_foot, 0.056, 0.032, segs=6, smooth=False)
    pb.build_object(parent=root)

    pb_s = PartBuilder("AnimSpinner", mats)
    pb_s.add_box("mat_citadel_armor", Vector((0, 0, 0.04)), Vector((0.34, 0.34, 0.14)), bevel=0.02)
    pb_s.add_box("mat_3_emissive", Vector((0, -0.175, 0.04)), Vector((0.20, 0.03, 0.06)))
    pb_s.add_box("mat_accent_team", Vector((0, 0, 0.12)), Vector((0.22, 0.22, 0.03)))
    pb_s.build_object(parent=root, location=Vector((0.0, 0.0, 0.58)))
    return root


MODELS = [
    ("bridge_biosphere", build_bridge_biosphere, False),
    ("bridge_ironworks", build_bridge_ironworks, True),
    ("mine_biosphere", build_mine_biosphere, False),
    ("mine_ironworks", build_mine_ironworks, True),
    ("balloon_biosphere", build_balloon_biosphere, False),
    ("balloon_ironworks", build_balloon_ironworks, True),
    ("crawler_biosphere", build_crawler_biosphere, False),
    ("crawler_ironworks", build_crawler_ironworks, True),
]

if __name__ == "__main__":
    run_batch(MODELS, contact_sheet_name="batch3_deployables.png", render_previews=RENDER_PREVIEWS,
              cols=4, spacing=2.8, cam_height=5.6, cam_dist=10.2)
