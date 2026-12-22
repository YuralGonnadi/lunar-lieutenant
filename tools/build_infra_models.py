"""
Batch 2 — Infrastructure & Economy Models (12 models):
  - tower_biosphere, tower_ironworks
  - collector_biosphere, collector_ironworks
  - collector_geo_biosphere, collector_geo_ironworks
  - pylon_biosphere, pylon_ironworks
  - capacitor_biosphere, capacitor_ironworks
  - drone_bay_biosphere, drone_bay_ironworks

Run via:
  "C:\Program Files\Blender Foundation\Blender 5.0\blender.exe" --background --python tools/build_infra_models.py -- --render-previews
"""

import math
import os
import sys
import bpy
from mathutils import Vector, Matrix, Euler

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from ll_blender_kit import (
    PartBuilder, add_biosphere_base, add_ironworks_base, run_batch,
)

ARGV = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
RENDER_PREVIEWS = "--render-previews" in ARGV


def _make_root(name: str):
    r = bpy.data.objects.new(name, None)
    bpy.context.scene.collection.objects.link(r)
    return r


# =============================================================================
# 1. RELAY TOWER (SearchlightPivot at z=1.65, AnimSpinner at z=1.90)
# =============================================================================

def build_tower_biosphere(mats: dict):
    root = _make_root("TowerBiosphereRoot")
    pb = PartBuilder("Mesh", mats)
    add_biosphere_base(pb, radius=0.84, top_z=0.34, legs=4, has_conduit=True)
    # Tapered aerospace truss + central elevator core
    pb.add_cylinder("mat_hull_titanium", Vector((0, 0, 0.92)), 0.24, 0.17, 1.24, segs=20)
    pb.add_cylinder("mat_gold_foil", Vector((0, 0, 0.52)), 0.28, 0.26, 0.26, segs=20)
    for k in range(4):
        ang = k * (math.pi * 0.5) + math.pi * 0.25
        ca, sa = math.cos(ang), math.sin(ang)
        pb.add_strut("mat_dome_frame", Vector((ca * 0.52, sa * 0.52, 0.30)), Vector((ca * 0.26, sa * 0.26, 1.50)), 0.042, 0.030, segs=8)
        for rz in (0.68, 1.06, 1.40):
            na = ang + math.pi * 0.5
            rr = 0.52 + (0.26 - 0.52) * ((rz - 0.30) / 1.20)
            pb.add_strut("mat_dark_steel", Vector((ca * rr, sa * rr, rz)), Vector((math.cos(na) * rr, math.sin(na) * rr, rz)), 0.02, 0.02, segs=6)
    # Observation deck + frosted glass visor collar
    pb.add_cylinder("mat_hull_titanium", Vector((0, 0, 1.54)), 0.40, 0.44, 0.22, segs=24)
    pb.add_frustum_ring("mat_dome_glass", 1.58, 1.72, 0.35, 0.42, 0.35, 0.40, segs=24)
    pb.add_cylinder("mat_dark_steel", Vector((0, 0, 1.77)), 0.38, 0.30, 0.12, segs=24)
    pb.add_frustum_ring("mat_accent_team", 1.48, 1.53, 0.39, 0.445, 0.39, 0.445, segs=24)
    pb.build_object(parent=root)

    # Rotating parabolic radar dish array (faces -Y to match SearchlightPivot at Godot +Z)
    pb_s = PartBuilder("AnimSpinner", mats)
    pb_s.add_cylinder("mat_dark_steel", Vector((0, 0, 0.0)), 0.18, 0.15, 0.18, segs=18)
    # Parabolic dish facing -Y
    d_rot = Euler((math.radians(82), 0, 0), "XYZ")
    pb_s.add_lathe("mat_hull_titanium", [(0.02, 0.0), (0.16, 0.02), (0.30, 0.08), (0.38, 0.15)],
                   segs=22, center=Vector((0, -0.14, 0.16)), rot=d_rot)
    pb_s.add_torus("mat_dome_frame", Vector((0, -0.28, 0.18)), 0.38, 0.022, major_segs=22, minor_segs=6, rot=d_rot)
    # Feed horn tripod
    pb_s.add_strut("mat_dome_frame", Vector((0, -0.14, 0.16)), Vector((0, -0.44, 0.22)), 0.018, 0.012, segs=8)
    pb_s.add_cylinder("mat_3_emissive", Vector((0, -0.45, 0.22)), 0.04, 0.03, 0.05, segs=12, rot=d_rot)
    # Rear counterweight beacon mast
    pb_s.add_box("mat_dark_steel", Vector((0, 0.20, 0.12)), Vector((0.20, 0.18, 0.16)), bevel=0.015)
    pb_s.add_strut("mat_dome_frame", Vector((0, 0.20, 0.20)), Vector((0, 0.20, 0.50)), 0.014, 0.008, segs=8)
    pb_s.add_cylinder("mat_3_emissive", Vector((0, 0.20, 0.52)), 0.028, 0.028, 0.035, segs=10)
    pb_s.build_object(parent=root, location=Vector((0.0, 0.0, 1.90)))
    return root


def build_tower_ironworks(mats: dict):
    root = _make_root("TowerIronworksRoot")
    pb = PartBuilder("Mesh", mats)
    add_ironworks_base(pb, radius=0.88, top_z=0.36, buttresses=8)
    oct_rot = Euler((0, 0, math.pi / 8.0), "XYZ")
    # Heavy tapered octagonal bunker watchtower
    pb.add_cylinder("mat_citadel_armor", Vector((0, 0, 0.96)), 0.44, 0.28, 1.24, segs=8, rot=oct_rot, smooth=False)
    for k in range(4):
        ang = k * (math.pi * 0.5)
        xf = Euler((0, 0, ang), "XYZ").to_matrix().to_4x4()
        pb.add_box("mat_dark_steel", Vector((0.36, 0, 0.92)), Vector((0.18, 0.14, 1.18)),
                   xf=xf, rot=Euler((0, math.radians(-8), 0), "XYZ"), bevel=0.014)
        pb.add_box("mat_3_emissive", Vector((0.35, 0, 1.08)), Vector((0.04, 0.05, 0.56)),
                   xf=xf, rot=Euler((0, math.radians(-8), 0), "XYZ"))
    # Armored slit-glow command crown
    pb.add_cylinder("mat_citadel_armor", Vector((0, 0, 1.60)), 0.46, 0.48, 0.28, segs=8, rot=oct_rot, smooth=False)
    pb.add_frustum_ring("mat_3_emissive", 1.59, 1.66, 0.36, 0.49, 0.36, 0.49, segs=8, smooth=False)
    pb.add_cylinder("mat_dark_steel", Vector((0, 0, 1.79)), 0.40, 0.32, 0.14, segs=8, rot=oct_rot, smooth=False)
    pb.build_object(parent=root)

    # Rotating heavy dual-panel armored radar bar (faces -Y)
    pb_s = PartBuilder("AnimSpinner", mats)
    pb_s.add_cylinder("mat_dark_steel", Vector((0, 0, 0)), 0.20, 0.18, 0.20, segs=8, smooth=False)
    pb_s.add_box("mat_citadel_armor", Vector((0, -0.10, 0.16)), Vector((0.92, 0.16, 0.26)), bevel=0.02)
    pb_s.add_box("mat_dome_frame", Vector((0, -0.20, 0.16)), Vector((0.82, 0.06, 0.18)), bevel=0.01)
    pb_s.add_box("mat_3_emissive", Vector((0, -0.235, 0.16)), Vector((0.68, 0.025, 0.05)))
    pb_s.add_box("mat_accent_team", Vector((0, -0.10, 0.30)), Vector((0.52, 0.10, 0.03)))
    pb_s.add_strut("mat_dome_frame", Vector((0.28, 0.05, 0.22)), Vector((0.28, 0.05, 0.54)), 0.02, 0.012, segs=6)
    pb_s.add_cylinder("mat_3_emissive", Vector((0.28, 0.05, 0.56)), 0.032, 0.032, 0.04, segs=8)
    pb_s.build_object(parent=root, location=Vector((0.0, 0.0, 1.90)))
    return root


# =============================================================================
# 2. COLLECTOR (Floating Energy Pool Harvester)
# =============================================================================

def build_collector_biosphere(mats: dict):
    root = _make_root("CollectorBiosphereRoot")
    pb = PartBuilder("Mesh", mats)
    # 3 buoyant white-titanium pontoon pods
    for k in range(3):
        ang = k * (2.0 * math.pi / 3.0)
        xf = Euler((0, 0, ang), "XYZ").to_matrix().to_4x4()
        pb.add_cylinder("mat_hull_titanium", Vector((0.76, 0, 0.08)), 0.24, 0.22, 0.28, segs=20, xf=xf)
        pb.add_frustum_ring("mat_dark_steel", -0.06, 0.02, 0.16, 0.26, 0.16, 0.25, segs=20, xf=xf)
        pb.add_box("mat_accent_team", Vector((0.88, 0, 0.14)), Vector((0.08, 0.22, 0.06)), xf=xf)
        pb.add_strut("mat_dome_frame", Vector((0.74, 0, 0.22)), Vector((0.46, 0, 0.96)), 0.055, 0.042, segs=8, xf=xf)
        # Gold-foil cryo storage cylinder slung beside leg
        pb.add_cylinder("mat_gold_foil", Vector((0.58, 0.22, 0.48)), 0.12, 0.12, 0.42, segs=16, xf=xf)
    # Ring collar & lower siphon housing
    pb.add_frustum_ring("mat_hull_titanium", 0.20, 0.34, 0.42, 0.72, 0.42, 0.70, segs=28)
    pb.add_frustum_ring("mat_dark_steel", 0.88, 1.04, 0.32, 0.56, 0.30, 0.52, segs=28)
    pb.add_torus("mat_3_emissive", Vector((0, 0, 0.28)), 0.72, 0.018, major_segs=28, minor_segs=6)
    pb.build_object(parent=root)

    # Reciprocating energy siphon plunger
    pb_p = PartBuilder("AnimPiston", mats)
    pb_p.add_cylinder("mat_dark_steel", Vector((0, 0, 0.0)), 0.22, 0.18, 0.88, segs=20)
    pb_p.add_frustum_ring("mat_3_emissive", -0.24, -0.14, 0.16, 0.24, 0.16, 0.24, segs=20)
    pb_p.add_frustum_ring("mat_3_emissive", 0.14, 0.24, 0.14, 0.22, 0.14, 0.22, segs=20)
    pb_p.build_object(parent=root, location=Vector((0.0, 0.0, 0.46)))

    # Spinning frosted-glass turbine crown
    pb_s = PartBuilder("AnimSpinner", mats)
    pb_s.add_dome("mat_dome_glass", Vector((0, 0, 0.0)), 0.30, 0.85, segs=20, rings=8, lat_min=0.0, lat_max=math.pi * 0.5)
    pb_s.add_torus("mat_hull_titanium", Vector((0, 0, -0.02)), 0.44, 0.045, major_segs=24, minor_segs=8)
    for k in range(3):
        ang = k * (2.0 * math.pi / 3.0)
        xf = Euler((0, 0, ang), "XYZ").to_matrix().to_4x4()
        pb_s.add_box("mat_dome_frame", Vector((0.40, 0, 0.04)), Vector((0.30, 0.09, 0.05)), xf=xf, bevel=0.008)
        pb_s.add_box("mat_3_emissive", Vector((0.54, 0, 0.04)), Vector((0.06, 0.05, 0.04)), xf=xf)
    pb_s.build_object(parent=root, location=Vector((0.0, 0.0, 1.24)))
    return root


def build_collector_ironworks(mats: dict):
    root = _make_root("CollectorIronworksRoot")
    pb = PartBuilder("Mesh", mats)
    oct_rot = Euler((0, 0, math.pi / 8.0), "XYZ")
    # Heavy floating octagonal barge skirt
    pb.add_frustum_ring("mat_dark_steel", -0.06, 0.14, 0.50, 1.02, 0.50, 0.98, segs=8, smooth=False)
    pb.add_frustum_ring("mat_citadel_armor", 0.14, 0.32, 0.48, 0.96, 0.44, 0.86, segs=8, smooth=False)
    for k in range(4):
        ang = k * (math.pi * 0.5) + math.pi * 0.25
        xf = Euler((0, 0, ang), "XYZ").to_matrix().to_4x4()
        pb.add_box("mat_citadel_armor", Vector((0.68, 0, 0.64)), Vector((0.20, 0.22, 0.72)),
                   xf=xf, rot=Euler((0, math.radians(-20), 0), "XYZ"), bevel=0.02)
        pb.add_box("mat_3_emissive", Vector((0.76, 0, 0.58)), Vector((0.04, 0.12, 0.34)),
                   xf=xf, rot=Euler((0, math.radians(-20), 0), "XYZ"))
        pb.add_box("mat_accent_team", Vector((0.88, 0, 0.24)), Vector((0.08, 0.28, 0.06)), xf=xf)
    pb.add_frustum_ring("mat_dark_steel", 0.90, 1.06, 0.34, 0.60, 0.32, 0.56, segs=8, smooth=False)
    pb.build_object(parent=root)

    pb_p = PartBuilder("AnimPiston", mats)
    pb_p.add_cylinder("mat_dark_steel", Vector((0, 0, 0)), 0.25, 0.22, 0.90, segs=8, rot=oct_rot, smooth=False)
    pb_p.add_frustum_ring("mat_3_emissive", -0.22, -0.10, 0.18, 0.27, 0.18, 0.27, segs=8, smooth=False)
    pb_p.add_frustum_ring("mat_dome_frame", 0.14, 0.24, 0.18, 0.28, 0.18, 0.28, segs=8, smooth=False)
    pb_p.build_object(parent=root, location=Vector((0.0, 0.0, 0.46)))

    pb_s = PartBuilder("AnimSpinner", mats)
    pb_s.add_frustum_ring("mat_citadel_armor", -0.06, 0.06, 0.30, 0.52, 0.30, 0.50, segs=8, smooth=False)
    for k in range(8):
        ang = k * (math.pi * 0.25)
        xf = Euler((0, 0, ang), "XYZ").to_matrix().to_4x4()
        pb_s.add_box("mat_dome_frame", Vector((0.52, 0, 0)), Vector((0.18, 0.10, 0.10)), xf=xf, bevel=0.01)
    pb_s.add_dome("mat_3_emissive", Vector((0, 0, 0.0)), 0.22, 0.8, segs=12, rings=6, lat_min=0.0, lat_max=math.pi * 0.5)
    pb_s.build_object(parent=root, location=Vector((0.0, 0.0, 1.24)))
    return root


# =============================================================================
# 3. COLLECTOR GEOTHERMAL (Grounded Thermal Drill Rig)
# =============================================================================

def build_collector_geo_biosphere(mats: dict):
    root = _make_root("CollectorGeoBiosphereRoot")
    pb = PartBuilder("Mesh", mats)
    add_biosphere_base(pb, radius=0.92, top_z=0.30, legs=3, has_conduit=True)
    # 3 gold-foil heat-exchanger towers + support struts
    for k in range(3):
        ang = k * (2.0 * math.pi / 3.0) + math.pi / 6.0
        xf = Euler((0, 0, ang), "XYZ").to_matrix().to_4x4()
        pb.add_cylinder("mat_gold_foil", Vector((0.62, 0, 0.62)), 0.16, 0.15, 0.58, segs=18, xf=xf)
        pb.add_cylinder("mat_hull_titanium", Vector((0.62, 0, 0.94)), 0.17, 0.12, 0.12, segs=18, xf=xf)
        pb.add_strut("mat_dome_frame", Vector((0.62, 0, 0.94)), Vector((0.34, 0, 1.08)), 0.04, 0.03, segs=8, xf=xf)
    pb.add_frustum_ring("mat_hull_titanium", 0.92, 1.10, 0.28, 0.52, 0.28, 0.48, segs=24)
    pb.build_object(parent=root)

    pb_p = PartBuilder("AnimPiston", mats)
    pb_p.add_cylinder("mat_dark_steel", Vector((0, 0, 0)), 0.20, 0.16, 0.96, segs=18)
    pb_p.add_cylinder("mat_dome_frame", Vector((0, 0, -0.44)), 0.24, 0.12, 0.22, segs=12)
    pb_p.add_frustum_ring("mat_3_emissive", 0.12, 0.22, 0.15, 0.23, 0.15, 0.23, segs=18)
    pb_p.build_object(parent=root, location=Vector((0.0, 0.0, 0.56)))

    pb_s = PartBuilder("AnimSpinner", mats)
    pb_s.add_frustum_ring("mat_dome_frame", -0.05, 0.05, 0.18, 0.46, 0.18, 0.46, segs=20)
    for k in range(6):
        ang = k * (math.pi / 3.0)
        xf = Euler((0, 0, ang), "XYZ").to_matrix().to_4x4()
        pb_s.add_box("mat_hull_titanium", Vector((0.30, 0, 0)), Vector((0.28, 0.09, 0.04)),
                     xf=xf, rot=Euler((math.radians(28), 0, 0), "XYZ"))
    pb_s.add_cylinder("mat_3_emissive", Vector((0, 0, 0)), 0.14, 0.14, 0.12, segs=16)
    pb_s.build_object(parent=root, location=Vector((0.0, 0.0, 1.22)))
    return root


def build_collector_geo_ironworks(mats: dict):
    root = _make_root("CollectorGeoIronworksRoot")
    pb = PartBuilder("Mesh", mats)
    add_ironworks_base(pb, radius=0.98, top_z=0.34, buttresses=8)
    for k in range(4):
        ang = k * (math.pi * 0.5)
        xf = Euler((0, 0, ang), "XYZ").to_matrix().to_4x4()
        pb.add_cylinder("mat_citadel_armor", Vector((0.64, 0, 0.64)), 0.17, 0.15, 0.62, segs=8, xf=xf, smooth=False)
        pb.add_box("mat_3_emissive", Vector((0.77, 0, 0.64)), Vector((0.04, 0.08, 0.36)), xf=xf)
        pb.add_strut("mat_dark_steel", Vector((0.64, 0, 0.94)), Vector((0.36, 0, 1.08)), 0.055, 0.045, segs=8, xf=xf)
    pb.add_frustum_ring("mat_dark_steel", 0.92, 1.12, 0.30, 0.54, 0.30, 0.50, segs=8, smooth=False)
    pb.build_object(parent=root)

    pb_p = PartBuilder("AnimPiston", mats)
    pb_p.add_cylinder("mat_dark_steel", Vector((0, 0, 0)), 0.24, 0.19, 0.96, segs=8, smooth=False)
    pb_p.add_cylinder("mat_dome_frame", Vector((0, 0, -0.44)), 0.28, 0.14, 0.24, segs=8, smooth=False)
    pb_p.add_frustum_ring("mat_3_emissive", 0.10, 0.22, 0.18, 0.26, 0.18, 0.26, segs=8, smooth=False)
    pb_p.build_object(parent=root, location=Vector((0.0, 0.0, 0.56)))

    pb_s = PartBuilder("AnimSpinner", mats)
    pb_s.add_frustum_ring("mat_citadel_armor", -0.06, 0.06, 0.20, 0.48, 0.20, 0.48, segs=8, smooth=False)
    for k in range(6):
        ang = k * (math.pi / 3.0)
        xf = Euler((0, 0, ang), "XYZ").to_matrix().to_4x4()
        pb_s.add_box("mat_dome_frame", Vector((0.31, 0, 0)), Vector((0.28, 0.10, 0.05)),
                     xf=xf, rot=Euler((math.radians(30), 0, 0), "XYZ"))
    pb_s.add_cylinder("mat_3_emissive", Vector((0, 0, 0)), 0.16, 0.16, 0.14, segs=12)
    pb_s.build_object(parent=root, location=Vector((0.0, 0.0, 1.22)))
    return root


# =============================================================================
# 4. TESLA PYLON (AnimSpinner at z=1.52 matching RoleFx_PylonArcs y=1.56)
# =============================================================================

def build_pylon_biosphere(mats: dict):
    root = _make_root("PylonBiosphereRoot")
    pb = PartBuilder("Mesh", mats)
    add_biosphere_base(pb, radius=0.76, top_z=0.32, legs=3, has_conduit=True)
    pb.add_cylinder("mat_hull_titanium", Vector((0, 0, 0.88)), 0.18, 0.12, 1.22, segs=20)
    # 3 gold-foil base transformer drums
    for k in range(3):
        ang = k * (2.0 * math.pi / 3.0)
        xf = Euler((0, 0, ang), "XYZ").to_matrix().to_4x4()
        pb.add_cylinder("mat_gold_foil", Vector((0.44, 0, 0.44)), 0.11, 0.11, 0.30, segs=14, xf=xf)
    # Stacked insulator & glowing coil rings
    for i in range(4):
        rz = 0.62 + i * 0.22
        rr = 0.34 - i * 0.03
        pb.add_frustum_ring("mat_dome_glass", rz - 0.03, rz + 0.03, 0.12, rr, 0.12, rr, segs=22)
        pb.add_torus("mat_dome_frame", Vector((0, 0, rz + 0.05)), rr + 0.02, 0.022, major_segs=22, minor_segs=6)
    pb.build_object(parent=root)

    pb_s = PartBuilder("AnimSpinner", mats)
    pb_s.add_dome("mat_3_emissive", Vector((0, 0, 0.04)), 0.20, 1.0, segs=18, rings=8, lat_min=-math.pi * 0.5, lat_max=math.pi * 0.5)
    for k in range(3):
        ang = k * (2.0 * math.pi / 3.0)
        xf = Euler((0, 0, ang), "XYZ").to_matrix().to_4x4()
        pb_s.add_strut("mat_hull_titanium", Vector((0.18, 0, -0.02)), Vector((0.44, 0, 0.10)), 0.042, 0.028, segs=8, xf=xf)
        pb_s.add_cylinder("mat_3_emissive", Vector((0.44, 0, 0.14)), 0.048, 0.038, 0.10, segs=12, xf=xf)
    pb_s.build_object(parent=root, location=Vector((0.0, 0.0, 1.52)))
    return root


def build_pylon_ironworks(mats: dict):
    root = _make_root("PylonIronworksRoot")
    pb = PartBuilder("Mesh", mats)
    add_ironworks_base(pb, radius=0.80, top_z=0.34, buttresses=8)
    oct_rot = Euler((0, 0, math.pi / 8.0), "XYZ")
    pb.add_cylinder("mat_citadel_armor", Vector((0, 0, 0.90)), 0.26, 0.16, 1.24, segs=8, rot=oct_rot, smooth=False)
    for i in range(4):
        rz = 0.60 + i * 0.22
        rr = 0.36 - i * 0.03
        pb.add_frustum_ring("mat_dark_steel", rz - 0.04, rz + 0.04, 0.14, rr + 0.03, 0.14, rr + 0.03, segs=8, smooth=False)
        pb.add_frustum_ring("mat_3_emissive", rz - 0.015, rz + 0.015, 0.14, rr + 0.045, 0.14, rr + 0.045, segs=8, smooth=False)
    pb.build_object(parent=root)

    pb_s = PartBuilder("AnimSpinner", mats)
    pb_s.add_cylinder("mat_3_emissive", Vector((0, 0, 0.02)), 0.18, 0.14, 0.24, segs=12)
    pb_s.add_frustum_ring("mat_citadel_armor", -0.05, 0.05, 0.28, 0.44, 0.28, 0.42, segs=8, smooth=False)
    for k in range(4):
        ang = k * (math.pi * 0.5)
        xf = Euler((0, 0, ang), "XYZ").to_matrix().to_4x4()
        pb_s.add_box("mat_dome_frame", Vector((0.44, 0, 0.08)), Vector((0.12, 0.08, 0.22)), xf=xf, bevel=0.01)
        pb_s.add_box("mat_3_emissive", Vector((0.44, 0, 0.20)), Vector((0.06, 0.06, 0.06)), xf=xf)
    pb_s.build_object(parent=root, location=Vector((0.0, 0.0, 1.52)))
    return root


# =============================================================================
# 5. CAPACITOR NODE (3 energy cells + spinning inductive rotor)
# =============================================================================

def build_capacitor_biosphere(mats: dict):
    root = _make_root("CapacitorBiosphereRoot")
    pb = PartBuilder("Mesh", mats)
    add_biosphere_base(pb, radius=0.86, top_z=0.32, legs=3, has_conduit=True)
    for k in range(3):
        ang = k * (2.0 * math.pi / 3.0)
        xf = Euler((0, 0, ang), "XYZ").to_matrix().to_4x4()
        pb.add_cylinder("mat_dome_glass", Vector((0.44, 0, 0.72)), 0.19, 0.19, 0.76, segs=20, xf=xf)
        pb.add_cylinder("mat_gold_foil", Vector((0.44, 0, 0.40)), 0.21, 0.21, 0.16, segs=20, xf=xf)
        pb.add_cylinder("mat_hull_titanium", Vector((0.44, 0, 1.12)), 0.21, 0.16, 0.14, segs=20, xf=xf)
        pb.add_torus("mat_dome_frame", Vector((0.44, 0, 0.72)), 0.205, 0.018, major_segs=20, minor_segs=6, xf=xf)
    pb.build_object(parent=root)

    pb_s = PartBuilder("AnimSpinner", mats)
    pb_s.add_cylinder("mat_3_emissive", Vector((0, 0, 0)), 0.12, 0.12, 0.72, segs=16)
    pb_s.add_torus("mat_dome_frame", Vector((0, 0, 0.18)), 0.24, 0.025, major_segs=20, minor_segs=6)
    pb_s.add_torus("mat_accent_team", Vector((0, 0, -0.18)), 0.24, 0.025, major_segs=20, minor_segs=6)
    pb_s.build_object(parent=root, location=Vector((0.0, 0.0, 0.88)))
    return root


def build_capacitor_ironworks(mats: dict):
    root = _make_root("CapacitorIronworksRoot")
    pb = PartBuilder("Mesh", mats)
    add_ironworks_base(pb, radius=0.90, top_z=0.34, buttresses=8)
    for k in range(4):
        ang = k * (math.pi * 0.5) + math.pi * 0.25
        xf = Euler((0, 0, ang), "XYZ").to_matrix().to_4x4()
        pb.add_box("mat_citadel_armor", Vector((0.46, 0, 0.70)), Vector((0.26, 0.26, 0.74)), xf=xf, bevel=0.02)
        pb.add_box("mat_3_emissive", Vector((0.60, 0, 0.70)), Vector((0.03, 0.10, 0.56)), xf=xf)
        pb.add_box("mat_accent_team", Vector((0.46, 0, 1.09)), Vector((0.20, 0.20, 0.05)), xf=xf)
    pb.build_object(parent=root)

    pb_s = PartBuilder("AnimSpinner", mats)
    pb_s.add_cylinder("mat_dark_steel", Vector((0, 0, 0)), 0.18, 0.18, 0.76, segs=8, smooth=False)
    pb_s.add_frustum_ring("mat_dome_frame", -0.08, 0.08, 0.20, 0.34, 0.20, 0.34, segs=8, smooth=False)
    pb_s.add_frustum_ring("mat_3_emissive", 0.22, 0.30, 0.16, 0.28, 0.16, 0.28, segs=8, smooth=False)
    pb_s.build_object(parent=root, location=Vector((0.0, 0.0, 0.88)))
    return root


# =============================================================================
# 6. REPAIR DRONE BAY (Orbiting repair drone AnimSpinner at z=0.86)
# =============================================================================

def build_drone_bay_biosphere(mats: dict):
    root = _make_root("DroneBayBiosphereRoot")
    pb = PartBuilder("Mesh", mats)
    add_biosphere_base(pb, radius=0.94, top_z=0.30, legs=4, has_conduit=True)
    # Recessed launch pad & beacon ring
    pb.add_cylinder("mat_dark_steel", Vector((0, 0, 0.32)), 0.58, 0.54, 0.08, segs=28)
    pb.add_torus("mat_3_emissive", Vector((0, 0, 0.365)), 0.44, 0.018, major_segs=28, minor_segs=6)
    # Twin arched white-titanium launch-cradle ribs
    for sx in (-1.0, 1.0):
        pb.add_strut("mat_hull_titanium", Vector((sx * 0.72, 0, 0.28)), Vector((sx * 0.52, 0, 0.86)), 0.09, 0.075, segs=10)
        pb.add_strut("mat_hull_titanium", Vector((sx * 0.52, 0, 0.86)), Vector((sx * 0.20, 0, 1.12)), 0.075, 0.06, segs=10)
        pb.add_box("mat_accent_team", Vector((sx * 0.64, 0, 0.58)), Vector((0.06, 0.14, 0.26)),
                   rot=Euler((0, sx * math.radians(-20), 0), "XYZ"))
    pb.add_box("mat_dome_frame", Vector((0, 0, 1.12)), Vector((0.46, 0.18, 0.10)), bevel=0.015)
    pb.add_cylinder("mat_gold_foil", Vector((0, 0.54, 0.48)), 0.14, 0.14, 0.34, segs=16)
    pb.build_object(parent=root)

    # Orbiting miniature repair drone + telemetry ring
    pb_s = PartBuilder("AnimSpinner", mats)
    pb_s.add_torus("mat_dome_frame", Vector((0, 0, 0)), 0.58, 0.015, major_segs=28, minor_segs=6)
    # Miniature articulated repair drone at r=0.58
    pb_s.add_box("mat_hull_titanium", Vector((0.58, 0, 0.08)), Vector((0.20, 0.26, 0.12)), bevel=0.02)
    pb_s.add_dome("mat_3_emissive", Vector((0.58, -0.10, 0.08)), 0.055, 0.8, segs=10, rings=5, lat_min=0, lat_max=math.pi * 0.5)
    for ox in (-0.12, 0.12):
        pb_s.add_box("mat_dark_steel", Vector((0.58 + ox, 0.04, 0.04)), Vector((0.05, 0.12, 0.05)))
    pb_s.build_object(parent=root, location=Vector((0.0, 0.0, 0.86)))
    return root


def build_drone_bay_ironworks(mats: dict):
    root = _make_root("DroneBayIronworksRoot")
    pb = PartBuilder("Mesh", mats)
    add_ironworks_base(pb, radius=0.96, top_z=0.32, buttresses=8)
    pb.add_cylinder("mat_dark_steel", Vector((0, 0, 0.34)), 0.58, 0.54, 0.08, segs=8, smooth=False)
    pb.add_torus("mat_3_emissive", Vector((0, 0, 0.385)), 0.44, 0.020, major_segs=16, minor_segs=6)
    for sx in (-1.0, 1.0):
        pb.add_box("mat_citadel_armor", Vector((sx * 0.68, 0, 0.62)), Vector((0.20, 0.30, 0.66)),
                   rot=Euler((0, sx * math.radians(-18), 0), "XYZ"), bevel=0.02)
        pb.add_box("mat_accent_team", Vector((sx * 0.78, 0, 0.62)), Vector((0.04, 0.18, 0.38)),
                   rot=Euler((0, sx * math.radians(-18), 0), "XYZ"))
    pb.add_box("mat_citadel_armor", Vector((0, 0, 1.02)), Vector((1.06, 0.24, 0.16)), bevel=0.02)
    pb.add_box("mat_3_emissive", Vector((0, -0.125, 1.02)), Vector((0.66, 0.025, 0.05)))
    pb.build_object(parent=root)

    pb_s = PartBuilder("AnimSpinner", mats)
    pb_s.add_torus("mat_dome_frame", Vector((0, 0, 0)), 0.58, 0.018, major_segs=16, minor_segs=6)
    pb_s.add_box("mat_citadel_armor", Vector((0.58, 0, 0.08)), Vector((0.24, 0.28, 0.14)), bevel=0.018)
    pb_s.add_box("mat_3_emissive", Vector((0.58, -0.14, 0.08)), Vector((0.12, 0.03, 0.05)))
    pb_s.add_box("mat_dark_steel", Vector((0.46, 0.0, 0.04)), Vector((0.08, 0.16, 0.06)))
    pb_s.add_box("mat_dark_steel", Vector((0.70, 0.0, 0.04)), Vector((0.08, 0.16, 0.06)))
    pb_s.build_object(parent=root, location=Vector((0.0, 0.0, 0.86)))
    return root


MODELS = [
    ("tower_biosphere", build_tower_biosphere, False),
    ("tower_ironworks", build_tower_ironworks, True),
    ("collector_biosphere", build_collector_biosphere, False),
    ("collector_ironworks", build_collector_ironworks, True),
    ("collector_geo_biosphere", build_collector_geo_biosphere, False),
    ("collector_geo_ironworks", build_collector_geo_ironworks, True),
    ("pylon_biosphere", build_pylon_biosphere, False),
    ("pylon_ironworks", build_pylon_ironworks, True),
    ("capacitor_biosphere", build_capacitor_biosphere, False),
    ("capacitor_ironworks", build_capacitor_ironworks, True),
    ("drone_bay_biosphere", build_drone_bay_biosphere, False),
    ("drone_bay_ironworks", build_drone_bay_ironworks, True),
]

if __name__ == "__main__":
    run_batch(MODELS, contact_sheet_name="batch2_infra.png", render_previews=RENDER_PREVIEWS,
              cols=4, spacing=2.8, cam_height=6.8, cam_dist=12.6)
