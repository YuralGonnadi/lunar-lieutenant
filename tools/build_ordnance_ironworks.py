"""
Batch 5 — Vulcan Ironworks Ordnance & Projectiles (12 models, nose along +Z -> Godot +Y):
  bomb_ironworks, repair_ironworks (+AnimSpinner), spike_ironworks,
  reclaim_ironworks (+AnimSpinner), cluster_ironworks, emp_ironworks (+AnimSpinner),
  missile_ironworks, virus_ironworks (+AnimSpinner), flare_ironworks,
  thumper_ironworks (+AnimPiston), tsar_ironworks, leech_ironworks (+AnimSpinner)

Run via:
  "C:\Program Files\Blender Foundation\Blender 5.0\blender.exe" --background --python tools/build_ordnance_ironworks.py -- --render-previews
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


def build_bomb_ironworks(mats: dict):
    root = _make_root("BombIronRoot")
    pb = PartBuilder("Mesh", mats)
    pb.add_dome("mat_citadel_armor", Vector((0, 0, 0)), 0.35, 1.0, segs=10, rings=6, lat_min=-math.pi * 0.5, lat_max=math.pi * 0.5, smooth=False)
    pb.add_frustum_ring("mat_dark_steel", -0.05, 0.05, 0.30, 0.38, 0.30, 0.38, segs=8, smooth=False)
    pb.add_frustum_ring("mat_3_emissive", -0.02, 0.02, 0.31, 0.395, 0.31, 0.395, segs=8, smooth=False)
    for k in range(4):
        ang = k * (math.pi * 0.5)
        xf = Euler((0, 0, ang), "XYZ").to_matrix().to_4x4()
        pb.add_box("mat_dome_frame", Vector((0.33, 0, 0)), Vector((0.10, 0.08, 0.20)), xf=xf, bevel=0.01)
        pb.add_box("mat_accent_team", Vector((0.30, 0, 0.16)), Vector((0.06, 0.10, 0.08)), xf=xf)
    pb.build_object(parent=root)
    return root


def build_repair_ironworks(mats: dict):
    root = _make_root("RepairIronRoot")
    pb = PartBuilder("Mesh", mats)
    pb.add_cylinder("mat_citadel_armor", Vector((0, 0, 0)), 0.30, 0.26, 0.36, segs=8, smooth=False)
    pb.add_cylinder("mat_dark_steel", Vector((0, 0, 0.22)), 0.24, 0.16, 0.14, segs=8, smooth=False)
    pb.add_cylinder("mat_3_emissive", Vector((0, 0, 0.29)), 0.14, 0.10, 0.08, segs=8)
    pb.build_object(parent=root)

    pb_s = PartBuilder("AnimSpinner", mats)
    pb_s.add_frustum_ring("mat_dome_frame", -0.03, 0.03, 0.36, 0.44, 0.36, 0.44, segs=8, smooth=False)
    for k in range(4):
        ang = k * (math.pi * 0.5)
        xf = Euler((0, 0, ang), "XYZ").to_matrix().to_4x4()
        pb_s.add_box("mat_3_emissive", Vector((0.42, 0, 0)), Vector((0.10, 0.08, 0.07)), xf=xf)
    pb_s.build_object(parent=root, location=Vector((0, 0, 0.06)))
    return root


def build_spike_ironworks(mats: dict):
    root = _make_root("SpikeIronRoot")
    pb = PartBuilder("Mesh", mats)
    pb.add_lathe("mat_citadel_armor", [(0.04, -0.44), (0.18, -0.20), (0.24, 0.08), (0.12, 0.38), (0.02, 0.64)], segs=8, smooth=False)
    pb.add_frustum_ring("mat_3_emissive", -0.04, 0.12, 0.16, 0.26, 0.16, 0.26, segs=8, smooth=False)
    for k in range(4):
        ang = k * (math.pi * 0.5)
        xf = Euler((0, 0, ang), "XYZ").to_matrix().to_4x4()
        pb.add_fin("mat_dark_steel", 0.18, 0.40, -0.36, -0.02, -0.44, -0.20, 0.038, xf=xf)
    pb.build_object(parent=root)
    return root


def build_reclaim_ironworks(mats: dict):
    root = _make_root("ReclaimIronRoot")
    pb = PartBuilder("Mesh", mats)
    pb.add_cylinder("mat_citadel_armor", Vector((0, 0, -0.08)), 0.32, 0.28, 0.24, segs=8, smooth=False)
    pb.add_cylinder("mat_dark_steel", Vector((0, 0, 0.12)), 0.24, 0.18, 0.22, segs=8, smooth=False)
    pb.add_cylinder("mat_3_emissive", Vector((0, 0, 0.28)), 0.12, 0.08, 0.16, segs=8)
    pb.build_object(parent=root)

    pb_s = PartBuilder("AnimSpinner", mats)
    for k in range(4):
        ang = k * (math.pi * 0.5)
        xf = Euler((0, 0, ang), "XYZ").to_matrix().to_4x4()
        pb_s.add_box("mat_dome_frame", Vector((0.32, 0, 0.08)), Vector((0.20, 0.06, 0.08)),
                     xf=xf, rot=Euler((0, math.radians(-26), 0), "XYZ"), bevel=0.008)
        pb_s.add_box("mat_3_emissive", Vector((0.40, 0, 0.14)), Vector((0.06, 0.05, 0.05)), xf=xf)
    pb_s.build_object(parent=root, location=Vector((0, 0, 0.14)))
    return root


def build_cluster_ironworks(mats: dict):
    root = _make_root("ClusterIronRoot")
    pb = PartBuilder("Mesh", mats)
    pb.add_lathe("mat_citadel_armor", [(0.10, -0.34), (0.30, -0.18), (0.30, 0.24), (0.16, 0.44), (0.04, 0.56)], segs=8, smooth=False)
    for k in range(3):
        ang = k * (2.0 * math.pi / 3.0)
        xf = Euler((0, 0, ang), "XYZ").to_matrix().to_4x4()
        pb.add_cylinder("mat_dark_steel", Vector((0.20, 0, 0.02)), 0.14, 0.14, 0.44, segs=8, xf=xf, smooth=False)
        pb.add_box("mat_3_emissive", Vector((0.32, 0, 0.06)), Vector((0.04, 0.10, 0.24)), xf=xf)
        pb.add_fin("mat_citadel_armor", 0.20, 0.40, -0.34, -0.10, -0.38, -0.22, 0.038, xf=xf)
    pb.build_object(parent=root)
    return root


def build_emp_ironworks(mats: dict):
    root = _make_root("EmpIronRoot")
    pb = PartBuilder("Mesh", mats)
    pb.add_cylinder("mat_citadel_armor", Vector((0, 0, 0)), 0.28, 0.28, 0.34, segs=8, smooth=False)
    pb.add_frustum_ring("mat_3_emissive", -0.06, 0.06, 0.24, 0.31, 0.24, 0.31, segs=8, smooth=False)
    pb.add_cylinder("mat_dark_steel", Vector((0, 0, 0.22)), 0.18, 0.12, 0.14, segs=8, smooth=False)
    pb.build_object(parent=root)

    pb_s = PartBuilder("AnimSpinner", mats)
    pb_s.add_frustum_ring("mat_dome_frame", -0.03, 0.03, 0.34, 0.42, 0.34, 0.42, segs=8, smooth=False)
    pb_s.add_torus("mat_3_emissive", Vector((0, 0, 0)), 0.36, 0.018, major_segs=16, minor_segs=6,
                   rot=Euler((math.radians(48), 0, 0), "XYZ"))
    pb_s.build_object(parent=root, location=Vector((0, 0, 0)))
    return root


def build_missile_ironworks(mats: dict):
    root = _make_root("MissileIronRoot")
    pb = PartBuilder("Mesh", mats)
    pb.add_lathe("mat_dark_steel", [(0.16, 0.26), (0.14, 0.48), (0.06, 0.66), (0.02, 0.74)], segs=8, smooth=False)
    pb.add_frustum_ring("mat_3_emissive", 0.38, 0.44, 0.11, 0.165, 0.11, 0.165, segs=8, smooth=False)
    pb.add_cylinder("mat_citadel_armor", Vector((0, 0, -0.05)), 0.155, 0.165, 0.60, segs=8, smooth=False)
    pb.add_frustum_ring("mat_accent_team", -0.14, -0.02, 0.14, 0.175, 0.14, 0.175, segs=8, smooth=False)
    pb.add_lathe("mat_dark_steel", [(0.18, -0.50), (0.12, -0.35)], segs=8, smooth=False)
    pb.add_dome("mat_3_emissive", Vector((0, 0, -0.46)), 0.11, 0.6, segs=10, rings=4, lat_min=-math.pi * 0.5, lat_max=0)
    for k in range(4):
        ang = k * (math.pi * 0.5)
        xf = Euler((0, 0, ang), "XYZ").to_matrix().to_4x4()
        pb.add_fin("mat_citadel_armor", 0.14, 0.38, -0.38, -0.04, -0.46, -0.22, 0.036, xf=xf)
        pb.add_fin("mat_dome_frame", 0.14, 0.26, 0.12, 0.26, 0.08, 0.18, 0.026, xf=xf)
    pb.build_object(parent=root)
    return root


def build_virus_ironworks(mats: dict):
    root = _make_root("VirusIronRoot")
    pb = PartBuilder("Mesh", mats)
    pb.add_cylinder("mat_dark_steel", Vector((0, 0, 0.28)), 0.24, 0.16, 0.18, segs=8, smooth=False)
    pb.add_cylinder("mat_dark_steel", Vector((0, 0, -0.28)), 0.16, 0.24, 0.18, segs=8, smooth=False)
    for k in range(4):
        ang = k * (math.pi * 0.5)
        xf = Euler((0, 0, ang), "XYZ").to_matrix().to_4x4()
        pb.add_box("mat_citadel_armor", Vector((0.23, 0, 0)), Vector((0.06, 0.08, 0.44)), xf=xf, bevel=0.008)
    pb.build_object(parent=root)

    pb_s = PartBuilder("AnimSpinner", mats)
    pb_s.add_cylinder("mat_3_emissive", Vector((0, 0, 0)), 0.14, 0.14, 0.42, segs=8, smooth=False)
    pb_s.add_frustum_ring("mat_accent_team", -0.06, 0.06, 0.14, 0.19, 0.14, 0.19, segs=8, smooth=False)
    pb_s.build_object(parent=root, location=Vector((0, 0, 0)))
    return root


def build_flare_ironworks(mats: dict):
    root = _make_root("FlareIronRoot")
    pb = PartBuilder("Mesh", mats)
    pb.add_lathe("mat_citadel_armor", [(0.16, 0.22), (0.14, 0.38), (0.04, 0.52)], segs=8, smooth=False)
    pb.add_cylinder("mat_dark_steel", Vector((0, 0, -0.02)), 0.15, 0.15, 0.44, segs=8, smooth=False)
    pb.add_frustum_ring("mat_3_emissive", -0.14, 0.12, 0.12, 0.175, 0.12, 0.175, segs=8, smooth=False)
    for k in range(4):
        ang = k * (math.pi * 0.5)
        xf = Euler((0, 0, ang), "XYZ").to_matrix().to_4x4()
        pb.add_fin("mat_citadel_armor", 0.14, 0.30, -0.34, -0.10, -0.38, -0.22, 0.03, xf=xf)
    pb.build_object(parent=root)
    return root


def build_thumper_ironworks(mats: dict):
    root = _make_root("ThumperIronRoot")
    pb = PartBuilder("Mesh", mats)
    pb.add_frustum_ring("mat_citadel_armor", -0.14, 0.22, 0.20, 0.38, 0.20, 0.34, segs=8, smooth=False)
    pb.add_frustum_ring("mat_3_emissive", 0.02, 0.10, 0.30, 0.37, 0.30, 0.37, segs=8, smooth=False)
    pb.build_object(parent=root)

    pb_p = PartBuilder("AnimPiston", mats)
    pb_p.add_cylinder("mat_dark_steel", Vector((0, 0, 0)), 0.19, 0.16, 0.58, segs=8, smooth=False)
    pb_p.add_cylinder("mat_dome_frame", Vector((0, 0, -0.28)), 0.32, 0.28, 0.14, segs=8, smooth=False)
    pb_p.add_cylinder("mat_accent_team", Vector((0, 0, 0.26)), 0.22, 0.18, 0.12, segs=8, smooth=False)
    pb_p.build_object(parent=root, location=Vector((0, 0, 0)))
    return root


def build_tsar_ironworks(mats: dict):
    root = _make_root("TsarIronRoot")
    pb = PartBuilder("Mesh", mats)
    pb.add_lathe("mat_dark_steel", [(0.24, 0.34), (0.18, 0.56), (0.10, 0.70), (0.02, 0.80)], segs=8, smooth=False)
    pb.add_cylinder("mat_citadel_armor", Vector((0, 0, 0.0)), 0.30, 0.27, 0.68, segs=8, smooth=False)
    pb.add_frustum_ring("mat_accent_team", 0.16, 0.26, 0.24, 0.315, 0.24, 0.315, segs=8, smooth=False)
    pb.add_frustum_ring("mat_dark_steel", -0.24, -0.14, 0.24, 0.32, 0.24, 0.32, segs=8, smooth=False)
    for k in range(4):
        ang = k * (math.pi * 0.5) + math.pi * 0.25
        xf = Euler((0, 0, ang), "XYZ").to_matrix().to_4x4()
        pb.add_box("mat_3_emissive", Vector((0.30, 0, 0.02)), Vector((0.05, 0.10, 0.28)), xf=xf)
    pb.add_lathe("mat_dark_steel", [(0.27, -0.54), (0.20, -0.34)], segs=8, smooth=False)
    pb.add_dome("mat_3_emissive", Vector((0, 0, -0.50)), 0.17, 0.5, segs=10, rings=4, lat_min=-math.pi * 0.5, lat_max=0)
    for k in range(6):
        ang = k * (math.pi / 3.0)
        xf = Euler((0, 0, ang), "XYZ").to_matrix().to_4x4()
        pb.add_fin("mat_citadel_armor", 0.24, 0.44, -0.46, -0.10, -0.52, -0.26, 0.04, xf=xf)
    pb.add_frustum_ring("mat_dome_frame", -0.43, -0.37, 0.34, 0.40, 0.34, 0.40, segs=12, smooth=False)
    pb.build_object(parent=root)
    return root


def build_leech_ironworks(mats: dict):
    root = _make_root("LeechIronRoot")
    pb = PartBuilder("Mesh", mats)
    pb.add_cylinder("mat_citadel_armor", Vector((0, 0, 0.05)), 0.24, 0.18, 0.38, segs=8, smooth=False)
    pb.add_frustum_ring("mat_3_emissive", 0.02, 0.10, 0.20, 0.26, 0.20, 0.26, segs=8, smooth=False)
    pb.add_cylinder("mat_dark_steel", Vector((0, 0, 0.26)), 0.14, 0.08, 0.14, segs=8, smooth=False)
    for k in range(4):
        ang = k * (math.pi * 0.5)
        xf = Euler((0, 0, ang), "XYZ").to_matrix().to_4x4()
        pb.add_strut("mat_dome_frame", Vector((0.20, 0, -0.06)), Vector((0.38, 0, -0.28)), 0.045, 0.02, segs=6, xf=xf)
    pb.build_object(parent=root)

    pb_s = PartBuilder("AnimSpinner", mats)
    pb_s.add_frustum_ring("mat_3_emissive", -0.02, 0.02, 0.24, 0.30, 0.24, 0.30, segs=8, smooth=False)
    pb_s.build_object(parent=root, location=Vector((0, 0, 0)))
    return root


MODELS = [
    ("bomb_ironworks", build_bomb_ironworks, True),
    ("repair_ironworks", build_repair_ironworks, True),
    ("spike_ironworks", build_spike_ironworks, True),
    ("reclaim_ironworks", build_reclaim_ironworks, True),
    ("cluster_ironworks", build_cluster_ironworks, True),
    ("emp_ironworks", build_emp_ironworks, True),
    ("missile_ironworks", build_missile_ironworks, True),
    ("virus_ironworks", build_virus_ironworks, True),
    ("flare_ironworks", build_flare_ironworks, True),
    ("thumper_ironworks", build_thumper_ironworks, True),
    ("tsar_ironworks", build_tsar_ironworks, True),
    ("leech_ironworks", build_leech_ironworks, True),
]

if __name__ == "__main__":
    run_batch(MODELS, contact_sheet_name="batch5_ordnance_ironworks.png", render_previews=RENDER_PREVIEWS,
              cols=4, spacing=1.8, cam_height=3.6, cam_dist=7.2)
