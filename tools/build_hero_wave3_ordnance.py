"""
Hero-Grade Wave 3 Precision & Tactical Ordnance (Blender 5.0, nose along +Z -> Godot +Y):
  1. assets/models/cluster_biosphere.{blend,glb}   (Solstice Biosphere 3-Chamber MIRV Canister)
  2. assets/models/cluster_ironworks.{blend,glb}   (Vulcan Ironworks Armored MIRV Canister)
  3. assets/models/missile_biosphere.{blend,glb}   (Solstice Biosphere Guided Homing Missile)
  4. assets/models/missile_ironworks.{blend,glb}   (Vulcan Ironworks Stealth Guided Missile)
  5. assets/models/spike_biosphere.{blend,glb}     (Solstice Biosphere Solar Spike Containment Orb)
  6. assets/models/spike_ironworks.{blend,glb}     (Vulcan Ironworks Armored Solar Spike Orb)
  7. assets/models/emp_biosphere.{blend,glb}       (Solstice Biosphere Induction Coil EMP Torpedo)
  8. assets/models/emp_ironworks.{blend,glb}       (Vulcan Ironworks Armored Induction EMP Warhead)

Every model follows the 3-tier detail budget faithful to Concept Sheet 5.

Run via:
  "C:\Program Files\Blender Foundation\Blender 5.0\blender.exe" --background --python tools/build_hero_wave3_ordnance.py -- --render-previews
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


# =============================================================================
# 1. SOLSTICE BIOSPHERE — CLUSTER MIRV CANISTER (1E)
# =============================================================================
def build_cluster_biosphere(mats: dict):
    root = _make_root("ClusterBiosphereRoot")
    pb = PartBuilder("Mesh", mats)

    # Central release spine core + glowing separation charge ring
    pb.add_cylinder("mat_dark_steel", Vector((0, 0, 0.0)), 0.075, 0.075, 0.94, segs=12)
    pb.add_cylinder("mat_3_emissive", Vector((0, 0, 0.0)), 0.095, 0.095, 0.12, segs=16)

    # 3 tightly packed NASA white-titanium & gold-Kapton sub-munition bomblet tubes at 120 deg
    for k in range(3):
        a = k * (2.0 * math.pi / 3.0) + math.pi / 6.0
        cx, cy = math.cos(a) * 0.145, math.sin(a) * 0.145
        xf = Euler((0, 0, a), "XYZ").to_matrix().to_4x4()
        # Sub-munition main white hull + fore/aft gold-Kapton thermal wraps
        pb.add_cylinder("mat_hull_titanium", Vector((cx, cy, 0.0)), 0.120, 0.120, 0.54, segs=20, uv_scale=1.1)
        pb.add_cylinder("mat_gold_foil", Vector((cx, cy, 0.34)), 0.124, 0.120, 0.18, segs=20, uv_scale=1.4)
        pb.add_cylinder("mat_gold_foil", Vector((cx, cy, -0.34)), 0.120, 0.124, 0.18, segs=20, uv_scale=1.4)
        # Machined nose impact bezel + glowing optical fuze core
        pb.add_frustum_ring("mat_dark_steel", 0.42, 0.49, 0.055, 0.118, 0.050, 0.098, segs=18,
                            xf=Matrix.Translation(Vector((cx, cy, 0.0))))
        pb.add_dome("mat_3_emissive", Vector((cx, cy, 0.46)), 0.048, z_scale=0.6, segs=14, rings=4, cap_open=False)
        pb.add_dome("mat_dome_glass", Vector((cx, cy, 0.465)), 0.056, z_scale=0.65, segs=14, rings=4, cap_open=False)
        # Rear stabilizer cap & thruster throat
        pb.add_cylinder("mat_dark_steel", Vector((cx, cy, -0.46)), 0.092, 0.114, 0.08, segs=16)
        pb.add_cylinder("mat_3_emissive", Vector((cx, cy, -0.505)), 0.058, 0.052, 0.025, segs=12)
        # Twin titanium retention clamp hoops + recessed release latches on exterior
        for rz in (-0.22, 0.22):
            pb.add_torus("mat_dome_frame", Vector((cx, cy, rz)), 0.126, 0.012, major_segs=18, minor_segs=6)
        pb.add_box("mat_catwalk_gold", Vector((0.268, 0.0, 0.0)), Vector((0.026, 0.068, 0.16)), xf=xf, bevel=0.004)
        pb.add_box("mat_dark_steel", Vector((0.258, 0.0, 0.22)), Vector((0.036, 0.055, 0.065)), xf=xf, bevel=0.005)
        pb.add_box("mat_dark_steel", Vector((0.258, 0.0, -0.22)), Vector((0.036, 0.055, 0.065)), xf=xf, bevel=0.005)

    # Fore & aft heavy beveled triangular NASA canister end-frames + 3 longitudinal frame rails
    for ez in (-0.43, 0.43):
        for k in range(3):
            a0 = k * (2.0 * math.pi / 3.0) + math.pi / 6.0
            a1 = (k + 1) * (2.0 * math.pi / 3.0) + math.pi / 6.0
            p0 = Vector((math.cos(a0) * 0.275, math.sin(a0) * 0.275, ez))
            p1 = Vector((math.cos(a1) * 0.275, math.sin(a1) * 0.275, ez))
            pb.add_strut("mat_hull_titanium", p0, p1, 0.042, 0.042, segs=8)
            pb.add_cylinder("mat_dark_steel", p0, 0.046, 0.046, 0.08, segs=10)
    for k in range(3):
        a = k * (2.0 * math.pi / 3.0) + math.pi / 2.0
        xf = Euler((0, 0, a), "XYZ").to_matrix().to_4x4()
        pb.add_box("mat_hull_titanium", Vector((0.215, 0.0, 0.0)), Vector((0.052, 0.095, 0.90)), xf=xf, bevel=0.010, segments=2)
        pb.add_box("mat_accent_team", Vector((0.244, 0.0, 0.0)), Vector((0.016, 0.042, 0.44)), xf=xf)

    pb.build_object(parent=root)
    return root


# =============================================================================
# 2. VULCAN IRONWORKS — ARMORED MIRV CLUSTER CANISTER (1E)
# =============================================================================
def build_cluster_ironworks(mats: dict):
    root = _make_root("ClusterIronworksRoot")
    pb = PartBuilder("Mesh", mats)

    pb.add_cylinder("mat_dark_steel", Vector((0, 0, 0.0)), 0.080, 0.080, 0.96, segs=12)

    # 3 dark-gunmetal sub-munition warheads with twin glowing plasma charge collars
    for k in range(3):
        a = k * (2.0 * math.pi / 3.0) + math.pi / 6.0
        cx, cy = math.cos(a) * 0.148, math.sin(a) * 0.148
        pb.add_cylinder("mat_citadel_armor", Vector((cx, cy, 0.0)), 0.122, 0.122, 0.86, segs=12, smooth=False, uv_scale=1.0)
        for gz in (-0.18, 0.18):
            pb.add_cylinder("mat_3_emissive", Vector((cx, cy, gz)), 0.126, 0.126, 0.045, segs=16)
        pb.add_frustum_ring("mat_dark_steel", 0.42, 0.50, 0.052, 0.120, 0.046, 0.095, segs=12,
                            xf=Matrix.Translation(Vector((cx, cy, 0.0))), smooth=False)
        pb.add_cylinder("mat_3_emissive", Vector((cx, cy, 0.48)), 0.046, 0.040, 0.04, segs=12)
        pb.add_cylinder("mat_dark_steel", Vector((cx, cy, -0.47)), 0.095, 0.118, 0.08, segs=12, smooth=False)

    # Heavy beveled dark-gunmetal triangular armored exocage + side release clamp rails
    for ez in (-0.43, 0.0, 0.43):
        rad = 0.285 if ez != 0.0 else 0.278
        th = 0.046 if ez != 0.0 else 0.028
        for k in range(3):
            a0 = k * (2.0 * math.pi / 3.0) + math.pi / 6.0
            a1 = (k + 1) * (2.0 * math.pi / 3.0) + math.pi / 6.0
            p0 = Vector((math.cos(a0) * rad, math.sin(a0) * rad, ez))
            p1 = Vector((math.cos(a1) * rad, math.sin(a1) * rad, ez))
            pb.add_strut("mat_citadel_armor", p0, p1, th, th, segs=6, smooth=False)
            pb.add_box("mat_dark_steel", p0, Vector((0.085, 0.085, 0.10)), bevel=0.010)
    for k in range(3):
        a = k * (2.0 * math.pi / 3.0) + math.pi / 2.0
        xf = Euler((0, 0, a), "XYZ").to_matrix().to_4x4()
        pb.add_box("mat_citadel_armor", Vector((0.228, 0.0, 0.0)), Vector((0.068, 0.115, 0.92)), xf=xf, bevel=0.012, segments=2)
        pb.add_box("mat_dome_frame", Vector((0.264, 0.0, 0.0)), Vector((0.026, 0.052, 0.72)), xf=xf, bevel=0.004)
        pb.add_box("mat_accent_team", Vector((0.276, 0.0, 0.0)), Vector((0.012, 0.028, 0.24)), xf=xf)

    pb.build_object(parent=root)
    return root


# =============================================================================
# 3. SOLSTICE BIOSPHERE — GUIDED HOMING MISSILE (3E)
# =============================================================================
def build_missile_biosphere(mats: dict):
    root = _make_root("MissileBiosphereRoot")
    pb = PartBuilder("Mesh", mats)

    # Frosted/smoked optical seeker dome revealing internal glowing targeting eyeball (z = +0.34 .. +0.66)
    pb.add_dome("mat_dome_glass", Vector((0, 0, 0.36)), 0.156, z_scale=1.78, segs=24, rings=10, cap_open=False)
    pb.add_cylinder("mat_dark_steel", Vector((0, 0, 0.42)), 0.095, 0.082, 0.12, segs=18)
    pb.add_dome("mat_3_emissive", Vector((0, 0, 0.47)), 0.072, z_scale=0.90, segs=16, rings=6, cap_open=False)
    # Metallic nose pitot impact cap
    pb.add_cylinder("mat_dome_frame", Vector((0, 0, 0.635)), 0.044, 0.012, 0.075, segs=14)
    pb.add_frustum_ring("mat_dark_steel", 0.34, 0.38, 0.13, 0.165, 0.13, 0.162, segs=24)

    # Forward white-titanium guidance body + ochre hazard band + gold-Kapton mid thermal wrap
    pb.add_cylinder("mat_hull_titanium", Vector((0, 0, 0.22)), 0.162, 0.158, 0.26, segs=24, uv_scale=1.1)
    pb.add_cylinder("mat_catwalk_gold", Vector((0, 0, 0.075)), 0.165, 0.165, 0.045, segs=24)
    pb.add_cylinder("mat_gold_foil", Vector((0, 0, -0.055)), 0.168, 0.168, 0.22, segs=24, uv_scale=1.4, circ_tiles=2.5)
    pb.add_cylinder("mat_hull_titanium", Vector((0, 0, -0.32)), 0.160, 0.164, 0.32, segs=24, uv_scale=1.1)

    # Clamping rings & twin external propellant/umbilical conduits along hull flanks
    for rz in (0.10, -0.17, -0.45):
        pb.add_torus("mat_dome_frame", Vector((0, 0, rz)), 0.170, 0.012, major_segs=24, minor_segs=6)
    for k in range(2):
        a = k * math.pi + math.pi * 0.25
        xf = Euler((0, 0, a), "XYZ").to_matrix().to_4x4()
        pb.add_strut("mat_dome_frame", Vector((0.180, 0, -0.42)), Vector((0.180, 0, 0.26)), 0.016, 0.016, segs=8, xf=xf)
        for cz in (-0.30, 0.0, 0.20):
            pb.add_box("mat_dark_steel", Vector((0.175, 0, cz)), Vector((0.036, 0.038, 0.044)), xf=xf, bevel=0.004)

    # 4 forward guidance canards (ochre-tipped) + 4 larger swept rear stabilizer fins
    for k in range(4):
        a = k * (math.pi * 0.5)
        xf = Euler((0, 0, a), "XYZ").to_matrix().to_4x4()
        pb.add_fin("mat_hull_titanium", 0.154, 0.315, 0.15, 0.28, 0.12, 0.19, 0.018, xf=xf)
        pb.add_fin("mat_catwalk_gold", 0.275, 0.318, 0.128, 0.205, 0.120, 0.190, 0.020, xf=xf)
        pb.add_fin("mat_hull_titanium", 0.152, 0.425, -0.48, -0.22, -0.53, -0.36, 0.024, xf=xf)
        pb.add_box("mat_accent_team", Vector((0.26, 0, -0.34)), Vector((0.12, 0.030, 0.028)), xf=xf)

    # Ribbed machined thruster nozzle bell + glowing engine throat (z = -0.64 .. -0.47)
    pb.add_cylinder("mat_dark_steel", Vector((0, 0, -0.51)), 0.132, 0.155, 0.08, segs=22)
    pb.add_cylinder("mat_dome_frame", Vector((0, 0, -0.59)), 0.168, 0.118, 0.12, segs=22)
    pb.add_torus("mat_dark_steel", Vector((0, 0, -0.635)), 0.166, 0.014, major_segs=22, minor_segs=6)
    pb.add_cylinder("mat_3_emissive", Vector((0, 0, -0.61)), 0.112, 0.095, 0.06, segs=18)

    pb.build_object(parent=root)
    return root


# =============================================================================
# 4. VULCAN IRONWORKS — STEALTH GUIDED HOMING MISSILE (3E)
# =============================================================================
def build_missile_ironworks(mats: dict):
    root = _make_root("MissileIronworksRoot")
    pb = PartBuilder("Mesh", mats)

    # Smoked glass optical seeker nose + glowing targeting lens + sharp stealth tip
    pb.add_dome("mat_dome_glass", Vector((0, 0, 0.36)), 0.158, z_scale=1.80, segs=16, rings=8, cap_open=False)
    pb.add_cylinder("mat_dark_steel", Vector((0, 0, 0.42)), 0.098, 0.082, 0.12, segs=12, smooth=False)
    pb.add_dome("mat_3_emissive", Vector((0, 0, 0.47)), 0.075, z_scale=0.88, segs=14, rings=5, cap_open=False)
    pb.add_cylinder("mat_citadel_armor", Vector((0, 0, 0.64)), 0.048, 0.010, 0.08, segs=8, smooth=False)

    # Faceted octagonal dark-gunmetal stealth fuselage + bolted collars + glowing plasma containment rings
    oct_rot = Euler((0, 0, math.pi / 8.0), "XYZ")
    pb.add_cylinder("mat_citadel_armor", Vector((0, 0, 0.18)), 0.168, 0.162, 0.36, segs=8, rot=oct_rot, smooth=False)
    pb.add_frustum_ring("mat_dark_steel", 0.33, 0.37, 0.13, 0.174, 0.13, 0.170, segs=8,
                        xf=oct_rot.to_matrix().to_4x4(), smooth=False)
    pb.add_cylinder("mat_3_emissive", Vector((0, 0, -0.02)), 0.170, 0.170, 0.042, segs=16)
    pb.add_cylinder("mat_citadel_armor", Vector((0, 0, -0.26)), 0.164, 0.168, 0.44, segs=8, rot=oct_rot, smooth=False)
    for rz in (0.12, -0.16, -0.44):
        pb.add_torus("mat_dome_frame", Vector((0, 0, rz)), 0.172, 0.012, major_segs=16, minor_segs=6)

    # Twin armored external plasma conduits with recessed glowing core slits & clamp collars
    for k in range(2):
        a = k * math.pi + math.pi * 0.25
        xf = Euler((0, 0, a), "XYZ").to_matrix().to_4x4()
        pb.add_box("mat_dark_steel", Vector((0.182, 0, -0.10)), Vector((0.044, 0.048, 0.68)), xf=xf, bevel=0.006)
        pb.add_box("mat_3_emissive", Vector((0.204, 0, -0.10)), Vector((0.014, 0.022, 0.56)), xf=xf)
        for cz in (-0.34, 0.0, 0.22):
            pb.add_box("mat_dome_frame", Vector((0.180, 0, cz)), Vector((0.052, 0.064, 0.040)), xf=xf, bevel=0.004)

    # 4 angular stealth forward canards + 4 large swept-back stealth tail fins + hinge actuators
    for k in range(4):
        a = k * (math.pi * 0.5)
        xf = Euler((0, 0, a), "XYZ").to_matrix().to_4x4()
        pb.add_box("mat_dark_steel", Vector((0.166, 0, 0.21)), Vector((0.036, 0.036, 0.12)), xf=xf, bevel=0.004)
        pb.add_fin("mat_citadel_armor", 0.158, 0.325, 0.14, 0.28, 0.10, 0.18, 0.022, xf=xf)
        pb.add_box("mat_dark_steel", Vector((0.168, 0, -0.35)), Vector((0.044, 0.046, 0.22)), xf=xf, bevel=0.005)
        pb.add_fin("mat_citadel_armor", 0.154, 0.445, -0.49, -0.20, -0.55, -0.37, 0.026, xf=xf)
        pb.add_box("mat_dome_frame", Vector((0.28, 0, -0.36)), Vector((0.13, 0.032, 0.026)), xf=xf, bevel=0.004)
        pb.add_box("mat_accent_team", Vector((0.32, 0, -0.42)), Vector((0.09, 0.030, 0.022)), xf=xf)

    # Heavy dark-steel stepped thruster nozzle bell + 8 exhaust louvers + glowing engine throat
    pb.add_cylinder("mat_dark_steel", Vector((0, 0, -0.52)), 0.136, 0.160, 0.08, segs=16, smooth=False)
    pb.add_cylinder("mat_citadel_armor", Vector((0, 0, -0.60)), 0.174, 0.122, 0.12, segs=16, smooth=False)
    for k in range(8):
        a = k * (math.pi * 0.25)
        xf = Euler((0, 0, a), "XYZ").to_matrix().to_4x4()
        pb.add_box("mat_dome_frame", Vector((0.156, 0, -0.60)), Vector((0.024, 0.022, 0.105)),
                   rot=Euler((0, math.radians(-18), 0), "XYZ"), xf=xf, bevel=0.003)
    pb.add_cylinder("mat_3_emissive", Vector((0, 0, -0.62)), 0.114, 0.095, 0.06, segs=16)

    pb.build_object(parent=root)
    return root


# =============================================================================
# 5. SOLSTICE BIOSPHERE — SOLAR SPIKE CONTAINMENT ORB (3E)
# =============================================================================
def build_spike_biosphere(mats: dict):
    root = _make_root("SpikeBiosphereRoot")
    pb = PartBuilder("Mesh", mats)

    # Blazing crystalline core suspended inside smoked frosted glass containment orb
    pb.add_dome("mat_3_emissive", Vector((0, 0, 0)), 0.225, z_scale=1.0, segs=22, rings=10,
                lat_min=-math.pi * 0.5, lat_max=math.pi * 0.5, cap_open=False)
    pb.add_dome("mat_dome_glass", Vector((0, 0, 0)), 0.268, z_scale=1.0, segs=24, rings=12,
                lat_min=-math.pi * 0.5, lat_max=math.pi * 0.5, cap_open=False)

    # 3 orthogonal machined white-titanium & crinkled gold-Kapton containment gimbal rings
    ring_rots = [
        Euler((0, 0, 0), "XYZ"),
        Euler((math.pi * 0.5, 0, 0), "XYZ"),
        Euler((0, math.pi * 0.5, 0), "XYZ"),
    ]
    for rr in ring_rots:
        pb.add_torus("mat_hull_titanium", Vector((0, 0, 0)), 0.375, 0.044, major_segs=32, minor_segs=8, rot=rr)
        pb.add_torus("mat_gold_foil", Vector((0, 0, 0)), 0.388, 0.022, major_segs=32, minor_segs=6, rot=rr)
        pb.add_torus("mat_dome_frame", Vector((0, 0, 0)), 0.342, 0.016, major_segs=32, minor_segs=6, rot=rr)

    # 6 cardinal circular focusing-lens emitter bezels (±X, ±Y, ±Z)
    cardinals = [
        (Vector((0, 0, 1)), Euler((0, 0, 0), "XYZ")),
        (Vector((0, 0, -1)), Euler((math.pi, 0, 0), "XYZ")),
        (Vector((1, 0, 0)), Euler((0, math.pi * 0.5, 0), "XYZ")),
        (Vector((-1, 0, 0)), Euler((0, -math.pi * 0.5, 0), "XYZ")),
        (Vector((0, 1, 0)), Euler((-math.pi * 0.5, 0, 0), "XYZ")),
        (Vector((0, -1, 0)), Euler((math.pi * 0.5, 0, 0), "XYZ")),
    ]
    for axis, rot in cardinals:
        xf = Matrix.Translation(axis * 0.375) @ rot.to_matrix().to_4x4()
        pb.add_cylinder("mat_hull_titanium", Vector((0, 0, 0.02)), 0.135, 0.118, 0.09, segs=18, xf=xf)
        pb.add_frustum_ring("mat_dark_steel", 0.04, 0.08, 0.068, 0.115, 0.065, 0.105, segs=18, xf=xf)
        pb.add_dome("mat_3_emissive", Vector((0, 0, 0.055)), 0.068, z_scale=0.55, segs=14, rings=4, xf=xf, cap_open=False)
        pb.add_dome("mat_dome_glass", Vector((0, 0, 0.060)), 0.075, z_scale=0.62, segs=14, rings=4, xf=xf, cap_open=False)

    # 8 diagonal ribbed radiator heat-sink fin clusters protruding from the octants
    for sx in (-1.0, 1.0):
        for sy in (-1.0, 1.0):
            for sz in (-1.0, 1.0):
                d = Vector((sx, sy, sz)).normalized()
                q = d.to_track_quat("Z", "X")
                xf = Matrix.Translation(d * 0.405) @ q.to_matrix().to_4x4()
                pb.add_box("mat_dark_steel", Vector((0, 0, 0)), Vector((0.085, 0.085, 0.11)), xf=xf, bevel=0.008)
                for fy in (-0.028, 0.0, 0.028):
                    pb.add_box("mat_dome_frame", Vector((0, fy, 0.05)), Vector((0.095, 0.012, 0.085)), xf=xf)

    pb.build_object(parent=root)
    return root


# =============================================================================
# 6. VULCAN IRONWORKS — ARMORED SOLAR SPIKE ORB (3E)
# =============================================================================
def build_spike_ironworks(mats: dict):
    root = _make_root("SpikeIronworksRoot")
    pb = PartBuilder("Mesh", mats)

    # Blazing plasma core suspended inside smoked glass containment shell
    pb.add_dome("mat_3_emissive", Vector((0, 0, 0)), 0.228, z_scale=1.0, segs=20, rings=10,
                lat_min=-math.pi * 0.5, lat_max=math.pi * 0.5, cap_open=False)
    pb.add_dome("mat_dome_glass", Vector((0, 0, 0)), 0.270, z_scale=1.0, segs=20, rings=10,
                lat_min=-math.pi * 0.5, lat_max=math.pi * 0.5, cap_open=False)

    # 3 orthogonal dark-gunmetal beveled armature rings with glowing plasma channels
    ring_rots = [
        Euler((0, 0, 0), "XYZ"),
        Euler((math.pi * 0.5, 0, 0), "XYZ"),
        Euler((0, math.pi * 0.5, 0), "XYZ"),
    ]
    for rr in ring_rots:
        pb.add_torus("mat_citadel_armor", Vector((0, 0, 0)), 0.378, 0.048, major_segs=24, minor_segs=6, rot=rr)
        pb.add_torus("mat_3_emissive", Vector((0, 0, 0)), 0.398, 0.015, major_segs=24, minor_segs=6, rot=rr)
        pb.add_torus("mat_dark_steel", Vector((0, 0, 0)), 0.338, 0.018, major_segs=24, minor_segs=6, rot=rr)

    # 6 cardinal heavy armored focusing apertures
    cardinals = [
        (Vector((0, 0, 1)), Euler((0, 0, 0), "XYZ")),
        (Vector((0, 0, -1)), Euler((math.pi, 0, 0), "XYZ")),
        (Vector((1, 0, 0)), Euler((0, math.pi * 0.5, 0), "XYZ")),
        (Vector((-1, 0, 0)), Euler((0, -math.pi * 0.5, 0), "XYZ")),
        (Vector((0, 1, 0)), Euler((-math.pi * 0.5, 0, 0), "XYZ")),
        (Vector((0, -1, 0)), Euler((math.pi * 0.5, 0, 0), "XYZ")),
    ]
    for axis, rot in cardinals:
        xf = Matrix.Translation(axis * 0.382) @ rot.to_matrix().to_4x4()
        pb.add_cylinder("mat_citadel_armor", Vector((0, 0, 0.02)), 0.140, 0.118, 0.095, segs=8, xf=xf, smooth=False)
        pb.add_frustum_ring("mat_dark_steel", 0.04, 0.085, 0.068, 0.115, 0.062, 0.102, segs=12, xf=xf, smooth=False)
        pb.add_dome("mat_3_emissive", Vector((0, 0, 0.055)), 0.070, z_scale=0.55, segs=12, rings=4, xf=xf, cap_open=False)

    # 8 diagonal angular serrated heat-dissipator fins
    for sx in (-1.0, 1.0):
        for sy in (-1.0, 1.0):
            for sz in (-1.0, 1.0):
                d = Vector((sx, sy, sz)).normalized()
                q = d.to_track_quat("Z", "X")
                xf = Matrix.Translation(d * 0.415) @ q.to_matrix().to_4x4()
                pb.add_box("mat_citadel_armor", Vector((0, 0, 0.02)), Vector((0.09, 0.09, 0.13)), xf=xf, bevel=0.010)
                for fy in (-0.032, 0.0, 0.032):
                    pb.add_box("mat_dome_frame", Vector((0, fy, 0.07)), Vector((0.10, 0.014, 0.095)), xf=xf)

    pb.build_object(parent=root)
    return root


# =============================================================================
# 7. SOLSTICE BIOSPHERE — INDUCTION COIL EMP TORPEDO (3E)
# =============================================================================
def build_emp_biosphere(mats: dict):
    root = _make_root("EmpBiosphereRoot")
    pb = PartBuilder("Mesh", mats)

    # Heavy faceted NASA white-titanium shock-bumper dome nose + gold-Kapton collar (z = +0.26 .. +0.56)
    pb.add_lathe(
        "mat_hull_titanium",
        [(0.238, 0.28), (0.235, 0.36), (0.205, 0.45), (0.145, 0.51), (0.105, 0.53)],
        segs=24, uv_scale=1.0,
    )
    pb.add_cylinder("mat_dark_steel", Vector((0, 0, 0.53)), 0.110, 0.095, 0.055, segs=18)
    pb.add_torus("mat_dome_frame", Vector((0, 0, 0.535)), 0.098, 0.014, major_segs=18, minor_segs=6)
    for k in range(6):
        a = k * (math.pi / 3.0)
        xf = Euler((0, 0, a), "XYZ").to_matrix().to_4x4()
        pb.add_box("mat_dark_steel", Vector((0.205, 0, 0.41)), Vector((0.045, 0.036, 0.20)),
                   rot=Euler((0, math.radians(-26), 0), "XYZ"), xf=xf, bevel=0.006)
    pb.add_cylinder("mat_gold_foil", Vector((0, 0, 0.24)), 0.235, 0.238, 0.10, segs=24, uv_scale=1.4)

    # Fore & aft heavy copper-gold induction coil banks sandwiching central blazing plasma chamber
    for cz in (0.165, 0.125, 0.085, -0.155, -0.195, -0.235):
        pb.add_torus("mat_catwalk_gold", Vector((0, 0, cz)), 0.228, 0.022, major_segs=26, minor_segs=8)
    pb.add_cylinder("mat_dark_steel", Vector((0, 0, 0.125)), 0.205, 0.205, 0.12, segs=22)
    pb.add_cylinder("mat_dark_steel", Vector((0, 0, -0.195)), 0.205, 0.205, 0.12, segs=22)

    # Central glowing plasma capacitor chamber behind frosted glass (z = -0.14 .. +0.07)
    pb.add_cylinder("mat_dome_glass", Vector((0, 0, -0.035)), 0.202, 0.202, 0.21, segs=24)
    pb.add_cylinder("mat_3_emissive", Vector((0, 0, -0.035)), 0.155, 0.155, 0.19, segs=20)
    pb.add_torus("mat_3_emissive", Vector((0, 0, -0.035)), 0.175, 0.018, major_segs=22, minor_segs=6)
    for k in range(4):
        a = k * (math.pi * 0.5) + math.pi * 0.25
        xf = Euler((0, 0, a), "XYZ").to_matrix().to_4x4()
        pb.add_strut("mat_dome_frame", Vector((0.235, 0, -0.26)), Vector((0.235, 0, 0.22)), 0.014, 0.014, segs=8, xf=xf)

    # Rear tail drum + 4 angled radial EMP discharge prongs / stabilizer fins (z = -0.54 .. -0.25)
    pb.add_cylinder("mat_gold_foil", Vector((0, 0, -0.295)), 0.224, 0.224, 0.08, segs=24, uv_scale=1.4)
    pb.add_cylinder("mat_hull_titanium", Vector((0, 0, -0.40)), 0.195, 0.222, 0.15, segs=24)
    pb.add_cylinder("mat_dark_steel", Vector((0, 0, -0.50)), 0.145, 0.185, 0.08, segs=20)
    pb.add_cylinder("mat_3_emissive", Vector((0, 0, -0.535)), 0.095, 0.090, 0.03, segs=16)
    for k in range(4):
        a = k * (math.pi * 0.5)
        xf = Euler((0, 0, a), "XYZ").to_matrix().to_4x4()
        pb.add_fin("mat_hull_titanium", 0.195, 0.415, -0.46, -0.28, -0.52, -0.38, 0.034, xf=xf)
        pb.add_box("mat_3_emissive", Vector((0.405, 0, -0.45)), Vector((0.032, 0.022, 0.11)), xf=xf)

    pb.build_object(parent=root)
    return root


# =============================================================================
# 8. VULCAN IRONWORKS — ARMORED INDUCTION EMP WARHEAD (3E)
# =============================================================================
def build_emp_ironworks(mats: dict):
    root = _make_root("EmpIronworksRoot")
    pb = PartBuilder("Mesh", mats)
    oct_rot = Euler((0, 0, math.pi / 8.0), "XYZ")

    # Heavy beveled dark-gunmetal octagonal impact nose bumper
    pb.add_lathe(
        "mat_citadel_armor",
        [(0.244, 0.28), (0.240, 0.36), (0.205, 0.46), (0.140, 0.52), (0.105, 0.54)],
        segs=8, rot=oct_rot, smooth=False, uv_scale=0.9,
    )
    pb.add_cylinder("mat_dark_steel", Vector((0, 0, 0.535)), 0.115, 0.095, 0.06, segs=8, rot=oct_rot, smooth=False)
    for k in range(4):
        a = k * (math.pi * 0.5)
        xf = Euler((0, 0, a), "XYZ").to_matrix().to_4x4()
        pb.add_box("mat_dome_frame", Vector((0.215, 0, 0.40)), Vector((0.048, 0.042, 0.21)),
                   rot=Euler((0, math.radians(-24), 0), "XYZ"), xf=xf, bevel=0.006)

    # Twin banks of 4 heavy metallic induction coil rings sandwiching blazing plasma capacitor core
    for cz in (0.20, 0.155, 0.11, 0.065, -0.145, -0.19, -0.235, -0.28):
        pb.add_torus("mat_dome_frame", Vector((0, 0, cz)), 0.232, 0.020, major_segs=22, minor_segs=8)
    pb.add_cylinder("mat_dark_steel", Vector((0, 0, 0.13)), 0.208, 0.208, 0.17, segs=16, smooth=False)
    pb.add_cylinder("mat_dark_steel", Vector((0, 0, -0.21)), 0.208, 0.208, 0.17, segs=16, smooth=False)

    # Recessed central blazing plasma pulse chamber
    pb.add_cylinder("mat_dome_glass", Vector((0, 0, -0.04)), 0.204, 0.204, 0.20, segs=20)
    pb.add_cylinder("mat_3_emissive", Vector((0, 0, -0.04)), 0.160, 0.160, 0.18, segs=18)
    for k in range(4):
        a = k * (math.pi * 0.5) + math.pi * 0.25
        xf = Euler((0, 0, a), "XYZ").to_matrix().to_4x4()
        pb.add_box("mat_citadel_armor", Vector((0.242, 0, -0.04)), Vector((0.036, 0.044, 0.52)), xf=xf, bevel=0.006)
        pb.add_box("mat_accent_team", Vector((0.260, 0, -0.04)), Vector((0.012, 0.020, 0.20)), xf=xf)

    # Rear armored drum + 4 heavy angled EMP discharge prongs
    pb.add_cylinder("mat_citadel_armor", Vector((0, 0, -0.40)), 0.198, 0.228, 0.20, segs=8, rot=oct_rot, smooth=False)
    pb.add_cylinder("mat_dark_steel", Vector((0, 0, -0.51)), 0.148, 0.188, 0.08, segs=12, smooth=False)
    pb.add_cylinder("mat_3_emissive", Vector((0, 0, -0.545)), 0.100, 0.090, 0.03, segs=14)
    for k in range(4):
        a = k * (math.pi * 0.5)
        xf = Euler((0, 0, a), "XYZ").to_matrix().to_4x4()
        pb.add_fin("mat_citadel_armor", 0.198, 0.435, -0.47, -0.28, -0.54, -0.39, 0.038, xf=xf)
        pb.add_box("mat_3_emissive", Vector((0.422, 0, -0.46)), Vector((0.034, 0.024, 0.12)), xf=xf)

    pb.build_object(parent=root)
    return root


def _tilted(fn):
    def _wrap(mats: dict):
        r = fn(mats)
        r.location = Vector((0, 0, 0.56))
        r.rotation_euler = Euler((math.radians(52), 0.0, math.radians(22)), "XYZ")
        return r
    return _wrap


def main():
    builders = [
        ("cluster_biosphere", build_cluster_biosphere, False),
        ("missile_biosphere", build_missile_biosphere, False),
        ("spike_biosphere", build_spike_biosphere, False),
        ("emp_biosphere", build_emp_biosphere, False),
        ("cluster_ironworks", build_cluster_ironworks, True),
        ("missile_ironworks", build_missile_ironworks, True),
        ("spike_ironworks", build_spike_ironworks, True),
        ("emp_ironworks", build_emp_ironworks, True),
    ]
    for stem, build_fn, is_iron in builders:
        clear_scene()
        mats = create_ironworks_materials() if is_iron else create_biosphere_materials()
        build_fn(mats)
        export_glb_and_blend(stem)

    if RENDER_PREVIEWS:
        preview_builders = [(stem, _tilted(fn), is_iron) for stem, fn, is_iron in builders]
        out_png = os.path.join(PREVIEW_DIR, "hero_wave3_sheet.png")
        render_contact_sheet(preview_builders, out_png, cols=4, spacing=1.85, cam_height=3.6, cam_dist=7.2, res_x=1800, res_y=960, samples=28)


if __name__ == "__main__":
    main()
