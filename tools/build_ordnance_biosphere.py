"""
Batch 4 — Solstice Biosphere Ordnance & Projectiles (12 models, nose along +Z -> Godot +Y):
  bomb_biosphere, repair_biosphere (+AnimSpinner), spike_biosphere,
  reclaim_biosphere (+AnimSpinner), cluster_biosphere, emp_biosphere (+AnimSpinner),
  missile_biosphere, virus_biosphere (+AnimSpinner), flare_biosphere,
  thumper_biosphere (+AnimPiston), tsar_biosphere, leech_biosphere (+AnimSpinner)

Run via:
  "C:\Program Files\Blender Foundation\Blender 5.0\blender.exe" --background --python tools/build_ordnance_biosphere.py -- --render-previews
"""

import math
import os
import sys
import bpy
from mathutils import Vector, Euler

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from ll_blender_kit import PartBuilder, run_batch

ARGV = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
RENDER_PREVIEWS = "--render-previews" in ARGV


def _make_root(name: str):
    r = bpy.data.objects.new(name, None)
    bpy.context.scene.collection.objects.link(r)
    return r


def build_bomb_biosphere(mats: dict):
    root = _make_root("BombBioRoot")
    pb = PartBuilder("Mesh", mats)
    pb.add_dome("mat_hull_titanium", Vector((0, 0, 0)), 0.34, 1.0, segs=22, rings=10, lat_min=-math.pi * 0.5, lat_max=math.pi * 0.5)
    pb.add_torus("mat_dark_steel", Vector((0, 0, 0)), 0.345, 0.032, major_segs=24, minor_segs=8)
    pb.add_torus("mat_3_emissive", Vector((0, 0, 0)), 0.365, 0.015, major_segs=24, minor_segs=6)
    pb.add_frustum_ring("mat_accent_team", 0.14, 0.21, 0.22, 0.32, 0.18, 0.28, segs=22)
    for k in range(4):
        ang = k * (math.pi * 0.5)
        xf = Euler((0, 0, ang), "XYZ").to_matrix().to_4x4()
        pb.add_box("mat_dome_frame", Vector((0.32, 0, -0.10)), Vector((0.08, 0.04, 0.14)), xf=xf, bevel=0.006)
    pb.build_object(parent=root)
    return root


def build_repair_biosphere(mats: dict):
    root = _make_root("RepairBioRoot")
    pb = PartBuilder("Mesh", mats)
    pb.add_cylinder("mat_hull_titanium", Vector((0, 0, 0)), 0.28, 0.24, 0.34, segs=20)
    pb.add_cylinder("mat_gold_foil", Vector((0, 0, 0.20)), 0.22, 0.14, 0.14, segs=18)
    pb.add_dome("mat_3_emissive", Vector((0, 0, 0.26)), 0.12, 0.85, segs=14, rings=6, lat_min=0, lat_max=math.pi * 0.5)
    pb.add_dome("mat_dark_steel", Vector((0, 0, -0.16)), 0.24, 0.55, segs=18, rings=5, lat_min=-math.pi * 0.5, lat_max=0)
    pb.build_object(parent=root)

    pb_s = PartBuilder("AnimSpinner", mats)
    pb_s.add_torus("mat_dome_frame", Vector((0, 0, 0)), 0.40, 0.025, major_segs=24, minor_segs=6)
    for k in range(3):
        ang = k * (2.0 * math.pi / 3.0)
        xf = Euler((0, 0, ang), "XYZ").to_matrix().to_4x4()
        pb_s.add_box("mat_3_emissive", Vector((0.40, 0, 0)), Vector((0.09, 0.07, 0.06)), xf=xf)
        pb_s.add_box("mat_accent_team", Vector((0.40, 0, 0.05)), Vector((0.07, 0.05, 0.03)), xf=xf)
    pb_s.build_object(parent=root, location=Vector((0, 0, 0.06)))
    return root


def build_spike_biosphere(mats: dict):
    root = _make_root("SpikeBioRoot")
    pb = PartBuilder("Mesh", mats)
    pb.add_lathe("mat_hull_titanium", [(0.02, -0.44), (0.14, -0.22), (0.20, 0.08), (0.09, 0.36), (0.02, 0.62)], segs=16)
    pb.add_frustum_ring("mat_dome_glass", -0.06, 0.16, 0.14, 0.24, 0.12, 0.22, segs=16)
    pb.add_torus("mat_3_emissive", Vector((0, 0, 0.05)), 0.24, 0.022, major_segs=20, minor_segs=6)
    for k in range(4):
        ang = k * (math.pi * 0.5)
        xf = Euler((0, 0, ang), "XYZ").to_matrix().to_4x4()
        pb.add_fin("mat_dome_frame", 0.16, 0.38, -0.34, -0.02, -0.42, -0.20, 0.028, xf=xf)
    pb.build_object(parent=root)
    return root


def build_reclaim_biosphere(mats: dict):
    root = _make_root("ReclaimBioRoot")
    pb = PartBuilder("Mesh", mats)
    pb.add_cylinder("mat_dark_steel", Vector((0, 0, -0.10)), 0.30, 0.26, 0.22, segs=18)
    pb.add_cylinder("mat_gold_foil", Vector((0, 0, 0.10)), 0.22, 0.18, 0.22, segs=18)
    pb.add_cylinder("mat_3_emissive", Vector((0, 0, 0.28)), 0.10, 0.06, 0.18, segs=14)
    pb.build_object(parent=root)

    pb_s = PartBuilder("AnimSpinner", mats)
    for k in range(3):
        ang = k * (2.0 * math.pi / 3.0)
        xf = Euler((0, 0, ang), "XYZ").to_matrix().to_4x4()
        pb_s.add_strut("mat_hull_titanium", Vector((0.18, 0, 0)), Vector((0.40, 0, 0.16)), 0.032, 0.022, segs=8, xf=xf)
        pb_s.add_cylinder("mat_3_emissive", Vector((0.40, 0, 0.18)), 0.038, 0.038, 0.05, segs=10, xf=xf)
    pb_s.build_object(parent=root, location=Vector((0, 0, 0.14)))
    return root


def build_cluster_biosphere(mats: dict):
    root = _make_root("ClusterBioRoot")
    pb = PartBuilder("Mesh", mats)
    pb.add_lathe("mat_hull_titanium", [(0.08, -0.34), (0.28, -0.18), (0.28, 0.24), (0.14, 0.44), (0.02, 0.56)], segs=18)
    for k in range(3):
        ang = k * (2.0 * math.pi / 3.0)
        xf = Euler((0, 0, ang), "XYZ").to_matrix().to_4x4()
        pb.add_cylinder("mat_hull_titanium", Vector((0.19, 0, 0.02)), 0.13, 0.13, 0.44, segs=16, xf=xf)
        pb.add_frustum_ring("mat_accent_team", -0.04, 0.06, 0.10, 0.145, 0.10, 0.145, segs=16,
                            xf=xf @ Euler((0, 0, 0), "XYZ").to_matrix().to_4x4())
        pb.add_dome("mat_3_emissive", Vector((0.19, 0, 0.24)), 0.10, 0.7, segs=12, rings=5, lat_min=0, lat_max=math.pi * 0.5, xf=xf)
        pb.add_fin("mat_dark_steel", 0.20, 0.38, -0.34, -0.12, -0.38, -0.22, 0.03, xf=xf)
    pb.build_object(parent=root)
    return root


def build_emp_biosphere(mats: dict):
    root = _make_root("EmpBioRoot")
    pb = PartBuilder("Mesh", mats)
    pb.add_dome("mat_hull_titanium", Vector((0, 0, 0)), 0.26, 1.0, segs=20, rings=8, lat_min=-math.pi * 0.5, lat_max=math.pi * 0.5)
    pb.add_dome("mat_dome_glass", Vector((0, 0, 0)), 0.28, 0.45, segs=20, rings=5, lat_min=-0.35, lat_max=0.35)
    pb.add_cylinder("mat_3_emissive", Vector((0, 0, 0.26)), 0.06, 0.04, 0.12, segs=12)
    pb.build_object(parent=root)

    pb_s = PartBuilder("AnimSpinner", mats)
    pb_s.add_torus("mat_dome_frame", Vector((0, 0, 0)), 0.38, 0.025, major_segs=22, minor_segs=6,
                   rot=Euler((math.radians(35), 0, 0), "XYZ"))
    pb_s.add_torus("mat_3_emissive", Vector((0, 0, 0)), 0.35, 0.014, major_segs=22, minor_segs=6,
                   rot=Euler((0, math.radians(55), 0), "XYZ"))
    pb_s.build_object(parent=root, location=Vector((0, 0, 0)))
    return root


def build_missile_biosphere(mats: dict):
    root = _make_root("MissileBioRoot")
    pb = PartBuilder("Mesh", mats)
    pb.add_lathe("mat_hull_titanium", [(0.14, 0.24), (0.12, 0.46), (0.06, 0.62), (0.01, 0.72)], segs=18)
    pb.add_torus("mat_3_emissive", Vector((0, 0, 0.44)), 0.125, 0.02, major_segs=18, minor_segs=6)
    pb.add_cylinder("mat_gold_foil", Vector((0, 0, 0.24)), 0.148, 0.148, 0.10, segs=18)
    pb.add_cylinder("mat_hull_titanium", Vector((0, 0, -0.05)), 0.138, 0.145, 0.56, segs=18)
    pb.add_frustum_ring("mat_accent_team", -0.14, -0.04, 0.12, 0.152, 0.12, 0.152, segs=18)
    pb.add_lathe("mat_dome_frame", [(0.16, -0.49), (0.10, -0.34)], segs=16)
    pb.add_dome("mat_3_emissive", Vector((0, 0, -0.45)), 0.10, 0.6, segs=14, rings=5, lat_min=-math.pi * 0.5, lat_max=0)
    for k in range(4):
        ang = k * (math.pi * 0.5)
        xf = Euler((0, 0, ang), "XYZ").to_matrix().to_4x4()
        pb.add_fin("mat_dark_steel", 0.13, 0.36, -0.38, -0.06, -0.44, -0.24, 0.028, xf=xf)
        pb.add_fin("mat_dome_frame", 0.13, 0.24, 0.12, 0.26, 0.08, 0.18, 0.022, xf=xf)
    pb.build_object(parent=root)
    return root


def build_virus_biosphere(mats: dict):
    root = _make_root("VirusBioRoot")
    pb = PartBuilder("Mesh", mats)
    pb.add_cylinder("mat_dome_glass", Vector((0, 0, 0)), 0.20, 0.20, 0.56, segs=20)
    pb.add_dome("mat_hull_titanium", Vector((0, 0, 0.28)), 0.21, 0.72, segs=20, rings=6, lat_min=0, lat_max=math.pi * 0.5)
    pb.add_dome("mat_dark_steel", Vector((0, 0, -0.28)), 0.21, 0.72, segs=20, rings=6, lat_min=-math.pi * 0.5, lat_max=0)
    for k in range(4):
        ang = k * (math.pi * 0.5)
        xf = Euler((0, 0, ang), "XYZ").to_matrix().to_4x4()
        pb.add_strut("mat_dome_frame", Vector((0.22, 0, -0.26)), Vector((0.22, 0, 0.26)), 0.02, 0.02, segs=6, xf=xf)
    pb.build_object(parent=root)

    pb_s = PartBuilder("AnimSpinner", mats)
    for i in range(6):
        t = (i - 2.5) * 0.085
        a = i * 0.9
        pb_s.add_dome("mat_3_emissive", Vector((math.cos(a) * 0.07, math.sin(a) * 0.07, t)), 0.055, 1.0,
                      segs=10, rings=4, lat_min=-math.pi * 0.5, lat_max=math.pi * 0.5)
    pb_s.build_object(parent=root, location=Vector((0, 0, 0)))
    return root


def build_flare_biosphere(mats: dict):
    root = _make_root("FlareBioRoot")
    pb = PartBuilder("Mesh", mats)
    pb.add_lathe("mat_gold_foil", [(0.14, 0.22), (0.12, 0.38), (0.04, 0.50)], segs=18)
    pb.add_cylinder("mat_hull_titanium", Vector((0, 0, -0.02)), 0.135, 0.135, 0.44, segs=18)
    pb.add_frustum_ring("mat_3_emissive", -0.14, 0.10, 0.11, 0.155, 0.11, 0.155, segs=18)
    for k in range(3):
        ang = k * (2.0 * math.pi / 3.0)
        xf = Euler((0, 0, ang), "XYZ").to_matrix().to_4x4()
        pb.add_fin("mat_dome_frame", 0.12, 0.28, -0.34, -0.10, -0.38, -0.22, 0.022, xf=xf)
    pb.build_object(parent=root)
    return root


def build_thumper_biosphere(mats: dict):
    root = _make_root("ThumperBioRoot")
    pb = PartBuilder("Mesh", mats)
    pb.add_frustum_ring("mat_hull_titanium", -0.14, 0.22, 0.18, 0.34, 0.18, 0.30, segs=20)
    pb.add_frustum_ring("mat_gold_foil", 0.04, 0.16, 0.28, 0.35, 0.28, 0.35, segs=20)
    pb.add_torus("mat_3_emissive", Vector((0, 0, 0.20)), 0.26, 0.022, major_segs=20, minor_segs=6)
    pb.build_object(parent=root)

    pb_p = PartBuilder("AnimPiston", mats)
    pb_p.add_cylinder("mat_dark_steel", Vector((0, 0, 0)), 0.16, 0.14, 0.56, segs=18)
    pb_p.add_cylinder("mat_dome_frame", Vector((0, 0, -0.28)), 0.28, 0.24, 0.12, segs=18)
    pb_p.add_cylinder("mat_accent_team", Vector((0, 0, 0.26)), 0.20, 0.16, 0.10, segs=18)
    pb_p.build_object(parent=root, location=Vector((0, 0, 0)))
    return root


def build_tsar_biosphere(mats: dict):
    root = _make_root("TsarBioRoot")
    pb = PartBuilder("Mesh", mats)
    pb.add_lathe("mat_dome_frame", [(0.22, 0.34), (0.16, 0.54), (0.09, 0.68), (0.015, 0.78)], segs=16)
    pb.add_cylinder("mat_hull_titanium", Vector((0, 0, 0.0)), 0.27, 0.24, 0.68, segs=18)
    pb.add_frustum_ring("mat_accent_team", 0.16, 0.26, 0.21, 0.285, 0.21, 0.285, segs=18)
    pb.add_frustum_ring("mat_gold_foil", -0.22, -0.10, 0.22, 0.29, 0.22, 0.29, segs=18)
    for k in range(4):
        ang = k * (math.pi * 0.5) + math.pi * 0.25
        xf = Euler((0, 0, ang), "XYZ").to_matrix().to_4x4()
        pb.add_box("mat_3_emissive", Vector((0.265, 0, 0.02)), Vector((0.05, 0.09, 0.26)), xf=xf)
    pb.add_lathe("mat_dark_steel", [(0.25, -0.54), (0.18, -0.34)], segs=16)
    pb.add_dome("mat_3_emissive", Vector((0, 0, -0.50)), 0.16, 0.5, segs=14, rings=4, lat_min=-math.pi * 0.5, lat_max=0)
    for k in range(6):
        ang = k * (math.pi / 3.0)
        xf = Euler((0, 0, ang), "XYZ").to_matrix().to_4x4()
        pb.add_fin("mat_dark_steel", 0.22, 0.42, -0.46, -0.12, -0.50, -0.28, 0.032, xf=xf)
    pb.add_torus("mat_dome_frame", Vector((0, 0, -0.40)), 0.36, 0.026, major_segs=20, minor_segs=6)
    pb.build_object(parent=root)
    return root


def build_leech_biosphere(mats: dict):
    root = _make_root("LeechBioRoot")
    pb = PartBuilder("Mesh", mats)
    pb.add_cylinder("mat_hull_titanium", Vector((0, 0, 0.05)), 0.22, 0.16, 0.38, segs=18)
    pb.add_cylinder("mat_gold_foil", Vector((0, 0, 0.05)), 0.23, 0.23, 0.14, segs=18)
    pb.add_dome("mat_3_emissive", Vector((0, 0, 0.24)), 0.12, 0.9, segs=14, rings=5, lat_min=0, lat_max=math.pi * 0.5)
    for k in range(4):
        ang = k * (math.pi * 0.5)
        xf = Euler((0, 0, ang), "XYZ").to_matrix().to_4x4()
        pb.add_strut("mat_dome_frame", Vector((0.18, 0, -0.06)), Vector((0.36, 0, -0.26)), 0.04, 0.018, segs=6, xf=xf)
    pb.build_object(parent=root)

    pb_s = PartBuilder("AnimSpinner", mats)
    pb_s.add_torus("mat_3_emissive", Vector((0, 0, 0)), 0.28, 0.02, major_segs=20, minor_segs=6)
    pb_s.build_object(parent=root, location=Vector((0, 0, 0)))
    return root


MODELS = [
    ("bomb_biosphere", build_bomb_biosphere, False),
    ("repair_biosphere", build_repair_biosphere, False),
    ("spike_biosphere", build_spike_biosphere, False),
    ("reclaim_biosphere", build_reclaim_biosphere, False),
    ("cluster_biosphere", build_cluster_biosphere, False),
    ("emp_biosphere", build_emp_biosphere, False),
    ("missile_biosphere", build_missile_biosphere, False),
    ("virus_biosphere", build_virus_biosphere, False),
    ("flare_biosphere", build_flare_biosphere, False),
    ("thumper_biosphere", build_thumper_biosphere, False),
    ("tsar_biosphere", build_tsar_biosphere, False),
    ("leech_biosphere", build_leech_biosphere, False),
]

if __name__ == "__main__":
    run_batch(MODELS, contact_sheet_name="batch4_ordnance_biosphere.png", render_previews=RENDER_PREVIEWS,
              cols=4, spacing=1.8, cam_height=3.6, cam_dist=7.2)
