"""
Hero-Grade Wave 4 Heavy & Exotic Ordnance (Blender 5.0):
  1. assets/models/tsar_biosphere.{blend,glb}      (Solstice Biosphere Thermonuclear Bunker-Buster)
  2. assets/models/tsar_ironworks.{blend,glb}      (Vulcan Ironworks Armored Bunker-Buster)
  3. assets/models/virus_biosphere.{blend,glb}     (Solstice Biosphere Cyber-Nanophage Penetrator Dart)
  4. assets/models/virus_ironworks.{blend,glb}     (Vulcan Ironworks Stealth Viral Injector Spear)
  5. assets/models/leech_biosphere.{blend,glb}     (Solstice Biosphere Parasitic Siphon Limpet Drone)
  6. assets/models/leech_ironworks.{blend,glb}     (Vulcan Ironworks Armored Siphon Spider Limpet)
  7. assets/models/reclaim_biosphere.{blend,glb}   (Solstice Biosphere Salvage Deconstructor Beacon)
  8. assets/models/reclaim_ironworks.{blend,glb}   (Vulcan Ironworks Armored Salvage Beacon)

Every model implements the 3-tier detail budget faithful to Concept Sheet 6.

Run via:
  "C:\Program Files\Blender Foundation\Blender 5.0\blender.exe" --background --python tools/build_hero_wave4_exotic.py -- --render-previews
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
# 1. SOLSTICE BIOSPHERE — TSAR BUNKER-BUSTER WARHEAD (7E, nose +Z)
# =============================================================================
def build_tsar_biosphere(mats: dict):
    root = _make_root("TsarBiosphereRoot")
    pb = PartBuilder("Mesh", mats)

    # Heavy fluted NASA bunker-buster penetrator nosecone (z = +0.28 .. +0.72)
    pb.add_lathe(
        "mat_hull_titanium",
        [(0.295, 0.28), (0.290, 0.38), (0.245, 0.50), (0.155, 0.62), (0.092, 0.66)],
        segs=28, uv_scale=0.85,
    )
    pb.add_lathe("mat_dark_steel", [(0.115, 0.63), (0.070, 0.69), (0.015, 0.74)], segs=20)
    # 12 longitudinal dark-steel penetrator shock ribs around the nosecone
    for k in range(12):
        a = k * (math.pi / 6.0)
        xf = Euler((0, 0, a), "XYZ").to_matrix().to_4x4()
        pb.add_strut("mat_dark_steel", Vector((0.255, 0, 0.44)), Vector((0.105, 0, 0.65)), 0.014, 0.010, segs=6, xf=xf)
    pb.add_frustum_ring("mat_dome_frame", 0.26, 0.31, 0.26, 0.312, 0.26, 0.308, segs=28)

    # Massive crinkled gold-Kapton thermonuclear containment barrel (z = -0.28 .. +0.28)
    pb.add_cylinder("mat_gold_foil", Vector((0, 0, 0.0)), 0.302, 0.302, 0.54, segs=28, uv_scale=1.2, circ_tiles=3.0)
    for rz in (-0.25, 0.25):
        pb.add_frustum_ring("mat_hull_titanium", rz - 0.035, rz + 0.035, 0.26, 0.320, 0.26, 0.320, segs=28)
        pb.add_torus("mat_dark_steel", Vector((0, 0, rz)), 0.322, 0.014, major_segs=28, minor_segs=6)
    # 4 recessed glowing containment core slits framed in heavy titanium brackets
    for k in range(4):
        a = k * (math.pi * 0.5) + math.pi * 0.25
        xf = Euler((0, 0, a), "XYZ").to_matrix().to_4x4()
        pb.add_box("mat_dark_steel", Vector((0.296, 0, 0.0)), Vector((0.055, 0.12, 0.42)), xf=xf, bevel=0.008)
        pb.add_box("mat_3_emissive", Vector((0.318, 0, 0.0)), Vector((0.022, 0.068, 0.34)), xf=xf)
        pb.add_box("mat_dome_glass", Vector((0.324, 0, 0.0)), Vector((0.014, 0.082, 0.36)), xf=xf)
        # Heavy longitudinal clamp rib between windows
        rxf = Euler((0, 0, k * math.pi * 0.5), "XYZ").to_matrix().to_4x4()
        pb.add_box("mat_hull_titanium", Vector((0.306, 0, 0.0)), Vector((0.044, 0.068, 0.58)), xf=rxf, bevel=0.008)
        pb.add_box("mat_accent_team", Vector((0.330, 0, 0.0)), Vector((0.012, 0.028, 0.26)), xf=rxf)

    # Aft motor casing + 4 heavy swept fins + TRIPLE rocket booster nozzle cluster (z = -0.68 .. -0.26)
    pb.add_cylinder("mat_hull_titanium", Vector((0, 0, -0.40)), 0.255, 0.296, 0.26, segs=28, uv_scale=0.9)
    pb.add_cylinder("mat_dark_steel", Vector((0, 0, -0.54)), 0.235, 0.255, 0.08, segs=24)
    for k in range(4):
        a = k * (math.pi * 0.5)
        xf = Euler((0, 0, a), "XYZ").to_matrix().to_4x4()
        pb.add_box("mat_dark_steel", Vector((0.280, 0, -0.40)), Vector((0.056, 0.056, 0.22)), xf=xf, bevel=0.006)
        pb.add_fin("mat_hull_titanium", 0.255, 0.535, -0.53, -0.27, -0.61, -0.42, 0.036, xf=xf)
        pb.add_fin("mat_catwalk_gold", 0.455, 0.538, -0.59, -0.40, -0.61, -0.42, 0.040, xf=xf)
    # 3 clustered heavy thruster bells at 120 deg
    for k in range(3):
        a = k * (2.0 * math.pi / 3.0)
        nx, ny = math.cos(a) * 0.115, math.sin(a) * 0.115
        pb.add_cylinder("mat_dome_frame", Vector((nx, ny, -0.62)), 0.105, 0.072, 0.14, segs=18)
        pb.add_torus("mat_dark_steel", Vector((nx, ny, -0.68)), 0.105, 0.012, major_segs=16, minor_segs=6)
        pb.add_cylinder("mat_3_emissive", Vector((nx, ny, -0.65)), 0.068, 0.055, 0.06, segs=14)

    pb.build_object(parent=root)
    return root


# =============================================================================
# 2. VULCAN IRONWORKS — ARMORED TSAR BUNKER-BUSTER (7E, nose +Z)
# =============================================================================
def build_tsar_ironworks(mats: dict):
    root = _make_root("TsarIronworksRoot")
    pb = PartBuilder("Mesh", mats)
    oct_rot = Euler((0, 0, math.pi / 8.0), "XYZ")

    # Brutal dark-gunmetal fluted armor-piercing penetrator cone (z = +0.28 .. +0.74)
    pb.add_lathe(
        "mat_citadel_armor",
        [(0.305, 0.28), (0.298, 0.39), (0.245, 0.52), (0.145, 0.64), (0.090, 0.68)],
        segs=8, rot=oct_rot, smooth=False, uv_scale=0.85,
    )
    pb.add_lathe("mat_dark_steel", [(0.118, 0.65), (0.065, 0.71), (0.012, 0.76)], segs=8, rot=oct_rot, smooth=False)
    for k in range(8):
        a = k * (math.pi * 0.25)
        xf = Euler((0, 0, a), "XYZ").to_matrix().to_4x4()
        pb.add_strut("mat_dome_frame", Vector((0.265, 0, 0.44)), Vector((0.108, 0, 0.66)), 0.018, 0.012, segs=6, xf=xf)

    # Heavy octagonal armored thermonuclear drum + 4 blazing containment slits
    pb.add_cylinder("mat_citadel_armor", Vector((0, 0, 0.0)), 0.312, 0.312, 0.56, segs=8, rot=oct_rot, smooth=False)
    for rz in (-0.25, 0.25):
        pb.add_frustum_ring("mat_dark_steel", rz - 0.04, rz + 0.04, 0.26, 0.335, 0.26, 0.335, segs=8,
                            xf=oct_rot.to_matrix().to_4x4(), smooth=False)
    for k in range(4):
        a = k * (math.pi * 0.5) + math.pi * 0.25
        xf = Euler((0, 0, a), "XYZ").to_matrix().to_4x4()
        pb.add_box("mat_dark_steel", Vector((0.302, 0, 0.0)), Vector((0.065, 0.135, 0.44)), xf=xf, bevel=0.010)
        pb.add_box("mat_3_emissive", Vector((0.326, 0, 0.0)), Vector((0.022, 0.072, 0.36)), xf=xf)
        pb.add_box("mat_dome_glass", Vector((0.332, 0, 0.0)), Vector((0.014, 0.088, 0.38)), xf=xf)
        rxf = Euler((0, 0, k * math.pi * 0.5), "XYZ").to_matrix().to_4x4()
        pb.add_box("mat_citadel_armor", Vector((0.316, 0, 0.0)), Vector((0.056, 0.082, 0.60)), xf=rxf, bevel=0.010)
        pb.add_box("mat_accent_team", Vector((0.344, 0, 0.0)), Vector((0.014, 0.032, 0.28)), xf=rxf)

    # Aft stealth tail + 4 colossal swept armor fins + triple booster cluster
    pb.add_cylinder("mat_citadel_armor", Vector((0, 0, -0.41)), 0.258, 0.305, 0.28, segs=8, rot=oct_rot, smooth=False)
    for k in range(4):
        a = k * (math.pi * 0.5)
        xf = Euler((0, 0, a), "XYZ").to_matrix().to_4x4()
        pb.add_box("mat_dark_steel", Vector((0.288, 0, -0.41)), Vector((0.062, 0.064, 0.24)), xf=xf, bevel=0.008)
        pb.add_fin("mat_citadel_armor", 0.258, 0.555, -0.55, -0.26, -0.64, -0.43, 0.040, xf=xf)
        pb.add_box("mat_dome_frame", Vector((0.38, 0, -0.46)), Vector((0.18, 0.048, 0.032)), xf=xf, bevel=0.005)
    for k in range(3):
        a = k * (2.0 * math.pi / 3.0)
        nx, ny = math.cos(a) * 0.118, math.sin(a) * 0.118
        pb.add_cylinder("mat_dark_steel", Vector((nx, ny, -0.63)), 0.110, 0.076, 0.15, segs=12, smooth=False)
        pb.add_cylinder("mat_3_emissive", Vector((nx, ny, -0.66)), 0.072, 0.056, 0.06, segs=12)

    pb.build_object(parent=root)
    return root


# =============================================================================
# 3. SOLSTICE BIOSPHERE — CYBER VIRUS PENETRATOR DART (7E, nose +Z)
# =============================================================================
def build_virus_biosphere(mats: dict):
    root = _make_root("VirusBiosphereRoot")
    pb = PartBuilder("Mesh", mats)

    # Long needle-sharp cyber-injector spike + tapered NASA white-titanium nosecone (z = +0.20 .. +0.72)
    pb.add_cylinder("mat_dome_frame", Vector((0, 0, 0.62)), 0.022, 0.004, 0.22, segs=12)
    pb.add_lathe("mat_hull_titanium", [(0.145, 0.20), (0.132, 0.34), (0.075, 0.48), (0.028, 0.54)], segs=22)
    pb.add_frustum_ring("mat_dark_steel", 0.18, 0.22, 0.11, 0.156, 0.11, 0.154, segs=22)

    # Exposed central segmented glowing nanophage data-injection vial (z = -0.24 .. +0.18)
    pb.add_cylinder("mat_dome_glass", Vector((0, 0, -0.03)), 0.125, 0.125, 0.42, segs=20)
    pb.add_cylinder("mat_dark_steel", Vector((0, 0, -0.03)), 0.048, 0.048, 0.44, segs=14)
    for vz in (-0.17, -0.10, -0.03, 0.04, 0.11):
        pb.add_cylinder("mat_3_emissive", Vector((0, 0, vz)), 0.102, 0.102, 0.046, segs=18)

    # 3 titanium vial-guard rails + 3 articulated swept folding mechanical grapple barbs at 120 deg
    for k in range(3):
        a = k * (2.0 * math.pi / 3.0)
        xf = Euler((0, 0, a), "XYZ").to_matrix().to_4x4()
        pb.add_strut("mat_hull_titanium", Vector((0.146, 0, -0.25)), Vector((0.146, 0, 0.20)), 0.016, 0.016, segs=8, xf=xf)
        # Articulated grappling barb hinged at the fore collar
        pb.add_box("mat_dark_steel", Vector((0.158, 0, 0.20)), Vector((0.048, 0.044, 0.068)), xf=xf, bevel=0.006)
        pb.add_strut("mat_dome_frame", Vector((0.172, 0, 0.21)), Vector((0.285, 0, 0.05)), 0.018, 0.012, segs=6, xf=xf)
        pb.add_strut("mat_hull_titanium", Vector((0.285, 0, 0.05)), Vector((0.245, 0, -0.09)), 0.012, 0.005, segs=6, xf=xf)
        pb.add_strut("mat_catwalk_gold", Vector((0.155, 0, 0.12)), Vector((0.245, 0, 0.08)), 0.009, 0.008, segs=6, xf=xf)

    # Rear telemetry housing + 3 compact swept fins + 3 long trailing telemetry whip antennae
    pb.add_cylinder("mat_hull_titanium", Vector((0, 0, -0.36)), 0.135, 0.148, 0.24, segs=22)
    pb.add_cylinder("mat_dark_steel", Vector((0, 0, -0.50)), 0.105, 0.130, 0.06, segs=18)
    pb.add_cylinder("mat_3_emissive", Vector((0, 0, -0.535)), 0.065, 0.058, 0.026, segs=14)
    for k in range(3):
        a = k * (2.0 * math.pi / 3.0) + math.pi / 3.0
        xf = Euler((0, 0, a), "XYZ").to_matrix().to_4x4()
        pb.add_fin("mat_hull_titanium", 0.130, 0.305, -0.47, -0.26, -0.52, -0.37, 0.020, xf=xf)
        pb.add_fin("mat_catwalk_gold", 0.265, 0.308, -0.50, -0.36, -0.52, -0.37, 0.022, xf=xf)
        # Trailing telemetry whip antenna
        pb.add_strut("mat_dome_frame", Vector((0.095, 0, -0.49)), Vector((0.155, 0, -0.74)), 0.008, 0.003, segs=6, xf=xf)

    pb.build_object(parent=root)
    return root


# =============================================================================
# 4. VULCAN IRONWORKS — STEALTH VIRAL INJECTOR SPEAR (7E, nose +Z)
# =============================================================================
def build_virus_ironworks(mats: dict):
    root = _make_root("VirusIronworksRoot")
    pb = PartBuilder("Mesh", mats)

    # Hardened dark-steel injector needle + angular 6-sided stealth spearhead
    pb.add_cylinder("mat_dome_frame", Vector((0, 0, 0.63)), 0.024, 0.003, 0.24, segs=8, smooth=False)
    pb.add_lathe("mat_citadel_armor", [(0.150, 0.20), (0.136, 0.35), (0.076, 0.49), (0.028, 0.55)], segs=6, smooth=False)
    pb.add_frustum_ring("mat_dark_steel", 0.18, 0.22, 0.11, 0.162, 0.11, 0.158, segs=6, smooth=False)

    # Armored cage enclosing 5 blazing viral charge cells
    pb.add_cylinder("mat_dome_glass", Vector((0, 0, -0.03)), 0.128, 0.128, 0.42, segs=18)
    pb.add_cylinder("mat_dark_steel", Vector((0, 0, -0.03)), 0.050, 0.050, 0.44, segs=12)
    for vz in (-0.17, -0.10, -0.03, 0.04, 0.11):
        pb.add_cylinder("mat_3_emissive", Vector((0, 0, vz)), 0.106, 0.106, 0.048, segs=14)

    # 3 jagged dark-gunmetal grapple claws + armored cage spines
    for k in range(3):
        a = k * (2.0 * math.pi / 3.0)
        xf = Euler((0, 0, a), "XYZ").to_matrix().to_4x4()
        pb.add_box("mat_citadel_armor", Vector((0.150, 0, -0.03)), Vector((0.036, 0.040, 0.46)), xf=xf, bevel=0.005)
        pb.add_box("mat_dark_steel", Vector((0.164, 0, 0.20)), Vector((0.052, 0.048, 0.072)), xf=xf, bevel=0.006)
        pb.add_strut("mat_citadel_armor", Vector((0.178, 0, 0.21)), Vector((0.305, 0, 0.04)), 0.022, 0.014, segs=6, xf=xf)
        pb.add_strut("mat_dome_frame", Vector((0.305, 0, 0.04)), Vector((0.255, 0, -0.11)), 0.014, 0.005, segs=6, xf=xf)

    # Rear stealth telemetry body + 3 sharp swept fins + 3 trailing spikes
    pb.add_cylinder("mat_citadel_armor", Vector((0, 0, -0.36)), 0.138, 0.152, 0.24, segs=6, smooth=False)
    pb.add_cylinder("mat_dark_steel", Vector((0, 0, -0.50)), 0.108, 0.134, 0.06, segs=12, smooth=False)
    pb.add_cylinder("mat_3_emissive", Vector((0, 0, -0.535)), 0.068, 0.060, 0.028, segs=12)
    for k in range(3):
        a = k * (2.0 * math.pi / 3.0) + math.pi / 3.0
        xf = Euler((0, 0, a), "XYZ").to_matrix().to_4x4()
        pb.add_fin("mat_citadel_armor", 0.132, 0.320, -0.48, -0.25, -0.54, -0.38, 0.024, xf=xf)
        pb.add_strut("mat_dome_frame", Vector((0.098, 0, -0.49)), Vector((0.165, 0, -0.75)), 0.009, 0.003, segs=6, xf=xf)

    pb.build_object(parent=root)
    return root


# =============================================================================
# 5. SOLSTICE BIOSPHERE — PARASITIC SIPHON LEECH LIMPET (7E, upright +Z, front -Y)
# =============================================================================
def _add_leech_legs(pb: PartBuilder, hull_mat: str, trim_mat: str):
    """4 articulated heavy spider clamping legs gripping underneath the leech carapace."""
    leg_configs = [
        (-0.22, -0.20, -0.48, -0.42, -0.56, -0.48),
        (0.22, -0.20, 0.48, -0.42, 0.56, -0.48),
        (-0.22, 0.20, -0.48, 0.40, -0.56, 0.46),
        (0.22, 0.20, 0.48, 0.40, 0.56, 0.46),
    ]
    for hx, hy, kx, ky, fx, fy in leg_configs:
        hip = Vector((hx, hy, 0.24))
        knee = Vector((kx, ky, 0.32))
        foot = Vector((fx, fy, 0.02))
        pb.add_dome("mat_dark_steel", hip, 0.052, z_scale=1.0, segs=10, rings=4, lat_min=-math.pi * 0.5, lat_max=math.pi * 0.5, cap_open=False)
        pb.add_strut(hull_mat, hip, knee, 0.042, 0.036, segs=8)
        pb.add_dome("mat_dark_steel", knee, 0.048, z_scale=1.0, segs=10, rings=4, lat_min=-math.pi * 0.5, lat_max=math.pi * 0.5, cap_open=False)
        pb.add_strut(hull_mat, knee, foot, 0.036, 0.026, segs=8)
        pb.add_strut("mat_dome_frame", hip + Vector((0, 0, -0.04)), (knee + foot) * 0.5, 0.014, 0.014, segs=6)
        pb.add_box("mat_dark_steel", foot + Vector((0, 0, -0.02)), Vector((0.11, 0.11, 0.06)), bevel=0.008)
        pb.add_box(trim_mat, (knee + foot) * 0.5 + Vector((0, 0, 0.02)), Vector((0.055, 0.055, 0.03)), bevel=0.004)


def build_leech_biosphere(mats: dict):
    root = _make_root("LeechBiosphereRoot")
    pb = PartBuilder("Mesh", mats)

    # Armored white-titanium & gold-Kapton beetle carapace (front -Y, rear +Y)
    pb.add_box("mat_dark_steel", Vector((0, 0.0, 0.22)), Vector((0.46, 0.62, 0.14)), bevel=0.024, segments=2)
    pb.add_tapered_prism(
        "mat_hull_titanium",
        Vector((0.0, -0.38, 0.24)), Vector((0.0, -0.32, 0.36)), 0.34, 0.24,
        Vector((0.0, 0.36, 0.26)), Vector((0.0, 0.32, 0.44)), 0.54, 0.42,
        Vector((1.0, 0.0, 0.0)), bevel=0.024, segments=2,
    )
    # Crinkled gold-Kapton thermal cheek panels + ochre-yellow clamp straps
    for sx in (-1.0, 1.0):
        pb.add_box("mat_gold_foil", Vector((sx * 0.22, -0.06, 0.33)), Vector((0.12, 0.34, 0.12)),
                   rot=Euler((0, sx * math.radians(24), sx * math.radians(-12)), "XYZ"), bevel=0.012)
        pb.add_box("mat_catwalk_gold", Vector((sx * 0.16, 0.04, 0.41)), Vector((0.055, 0.14, 0.036)), bevel=0.004)

    # Front optical sensor eye + twin articulated mechanical clamping mandibles (-Y)
    pb.add_box("mat_dark_steel", Vector((0, -0.38, 0.26)), Vector((0.18, 0.12, 0.10)), bevel=0.010)
    pb.add_cylinder("mat_3_emissive", Vector((0, -0.44, 0.26)), 0.042, 0.042, 0.03, segs=12,
                    rot=Euler((math.pi * 0.5, 0, 0), "XYZ"))
    for sx in (-1.0, 1.0):
        pb.add_strut("mat_dome_frame", Vector((sx * 0.10, -0.36, 0.22)), Vector((sx * 0.18, -0.50, 0.16)), 0.022, 0.016, segs=6)
        pb.add_strut("mat_dark_steel", Vector((sx * 0.18, -0.50, 0.16)), Vector((sx * 0.08, -0.58, 0.12)), 0.016, 0.008, segs=6)

    # Dorsal tilted frosted-glass + blazing glowing plasma siphon reservoir tank
    t_xf = Matrix.Translation(Vector((0.0, 0.14, 0.50))) @ Euler((math.radians(74), 0, 0), "XYZ").to_matrix().to_4x4()
    pb.add_cylinder("mat_dome_glass", Vector((0, 0, 0)), 0.135, 0.135, 0.42, segs=22, xf=t_xf)
    pb.add_cylinder("mat_3_emissive", Vector((0, 0, 0)), 0.098, 0.098, 0.36, segs=18, xf=t_xf)
    for tz in (-0.21, 0.21):
        pb.add_cylinder("mat_dark_steel", Vector((0, 0, tz)), 0.148, 0.142, 0.075, segs=20, xf=t_xf)
    for tz in (-0.09, 0.09):
        pb.add_torus("mat_dome_frame", Vector((0, 0, tz)), 0.142, 0.012, major_segs=20, minor_segs=6, xf=t_xf)

    # Twin segmented energy-tap conduit tendrils trailing cleanly from the rear (+Y)
    for sx, dz in ((-1.0, 0.04), (1.0, -0.02)):
        p0 = Vector((sx * 0.12, 0.34, 0.46 + dz))
        p1 = Vector((sx * 0.24, 0.52, 0.42 + dz))
        p2 = Vector((sx * 0.34, 0.68, 0.48 + dz))
        pb.add_strut("mat_dark_steel", p0, p1, 0.022, 0.018, segs=8)
        pb.add_strut("mat_dome_frame", p1, p2, 0.018, 0.014, segs=8)
        pb.add_dome("mat_3_emissive", p2, 0.024, z_scale=1.0, segs=10, rings=4, lat_min=-math.pi * 0.5, lat_max=math.pi * 0.5, cap_open=False)

    # 4 heavy articulated clamping spider legs
    _add_leech_legs(pb, "mat_hull_titanium", "mat_catwalk_gold")
    pb.build_object(parent=root)

    # AnimSpinner: rotating internal siphon vortex ring inside/beneath the carapace
    sp = PartBuilder("AnimSpinner", mats)
    sp.add_torus("mat_3_emissive", Vector((0, 0, 0)), 0.14, 0.020, major_segs=18, minor_segs=6)
    sp.build_object(parent=root, location=Vector((0, 0.0, 0.16)))
    return root


# =============================================================================
# 6. VULCAN IRONWORKS — ARMORED SIPHON SPIDER LEECH (7E, upright +Z, front -Y)
# =============================================================================
def build_leech_ironworks(mats: dict):
    root = _make_root("LeechIronworksRoot")
    pb = PartBuilder("Mesh", mats)

    # Heavy beveled dark-gunmetal stealth carapace
    pb.add_box("mat_dark_steel", Vector((0, 0.0, 0.22)), Vector((0.48, 0.64, 0.15)), bevel=0.026, segments=2)
    pb.add_tapered_prism(
        "mat_citadel_armor",
        Vector((0.0, -0.40, 0.23)), Vector((0.0, -0.32, 0.38)), 0.36, 0.24,
        Vector((0.0, 0.38, 0.25)), Vector((0.0, 0.34, 0.46)), 0.58, 0.44,
        Vector((1.0, 0.0, 0.0)), bevel=0.024, segments=2,
    )
    for sx in (-1.0, 1.0):
        pb.add_box("mat_citadel_armor", Vector((sx * 0.24, -0.06, 0.34)), Vector((0.12, 0.36, 0.13)),
                   rot=Euler((0, sx * math.radians(26), sx * math.radians(-12)), "XYZ"), bevel=0.014)
        pb.add_box("mat_accent_team", Vector((sx * 0.20, 0.06, 0.43)), Vector((0.036, 0.18, 0.024)))

    # Front stealth sensor slit + serrated steel clamping mandibles
    pb.add_box("mat_dark_steel", Vector((0, -0.40, 0.26)), Vector((0.20, 0.12, 0.11)), bevel=0.010)
    pb.add_box("mat_3_emissive", Vector((0, -0.46, 0.26)), Vector((0.12, 0.024, 0.036)))
    for sx in (-1.0, 1.0):
        pb.add_strut("mat_citadel_armor", Vector((sx * 0.11, -0.38, 0.22)), Vector((sx * 0.20, -0.52, 0.15)), 0.026, 0.018, segs=6)
        pb.add_strut("mat_dome_frame", Vector((sx * 0.20, -0.52, 0.15)), Vector((sx * 0.08, -0.60, 0.11)), 0.018, 0.008, segs=6)

    # Dorsal armored cradle holding glowing plasma siphon reservoir cylinder
    t_xf = Matrix.Translation(Vector((0.0, 0.14, 0.52))) @ Euler((math.radians(74), 0, 0), "XYZ").to_matrix().to_4x4()
    pb.add_cylinder("mat_dome_glass", Vector((0, 0, 0)), 0.138, 0.138, 0.42, segs=18, xf=t_xf)
    pb.add_cylinder("mat_3_emissive", Vector((0, 0, 0)), 0.100, 0.100, 0.36, segs=16, xf=t_xf)
    for tz in (-0.21, 0.21):
        pb.add_cylinder("mat_citadel_armor", Vector((0, 0, tz)), 0.154, 0.146, 0.08, segs=12, xf=t_xf, smooth=False)
    for tz in (-0.09, 0.09):
        pb.add_torus("mat_dark_steel", Vector((0, 0, tz)), 0.148, 0.014, major_segs=16, minor_segs=6, xf=t_xf)

    # Twin armored rear flex-tendrils
    for sx, dz in ((-1.0, 0.04), (1.0, -0.02)):
        p0 = Vector((sx * 0.13, 0.36, 0.48 + dz))
        p1 = Vector((sx * 0.26, 0.54, 0.43 + dz))
        p2 = Vector((sx * 0.36, 0.70, 0.49 + dz))
        pb.add_strut("mat_dark_steel", p0, p1, 0.024, 0.020, segs=6)
        pb.add_strut("mat_dome_frame", p1, p2, 0.020, 0.014, segs=6)
        pb.add_dome("mat_3_emissive", p2, 0.024, z_scale=1.0, segs=10, rings=4, lat_min=-math.pi * 0.5, lat_max=math.pi * 0.5, cap_open=False)

    _add_leech_legs(pb, "mat_citadel_armor", "mat_dome_frame")
    pb.build_object(parent=root)

    sp = PartBuilder("AnimSpinner", mats)
    sp.add_torus("mat_3_emissive", Vector((0, 0, 0)), 0.145, 0.022, major_segs=16, minor_segs=6)
    sp.build_object(parent=root, location=Vector((0, 0.0, 0.16)))
    return root


# =============================================================================
# 7. SOLSTICE BIOSPHERE — SALVAGE RECLAIM BEACON (3E, upright +Z)
# =============================================================================
def build_reclaim_biosphere(mats: dict):
    root = _make_root("ReclaimBiosphereRoot")
    pb = PartBuilder("Mesh", mats)
    hex_rot = Euler((0, 0, math.pi / 6.0), "XYZ")

    # Hexagonal beveled NASA white-titanium salvage canister body (z = 0.36 .. 0.86)
    pb.add_cylinder("mat_hull_titanium", Vector((0, 0, 0.62)), 0.33, 0.33, 0.46, segs=6, rot=hex_rot, smooth=False, uv_scale=0.9)
    pb.add_cylinder("mat_hull_titanium", Vector((0, 0, 0.88)), 0.33, 0.26, 0.08, segs=6, rot=hex_rot, smooth=False)
    pb.add_cylinder("mat_dark_steel", Vector((0, 0, 0.36)), 0.24, 0.32, 0.09, segs=6, rot=hex_rot, smooth=False)
    pb.add_cylinder("mat_catwalk_gold", Vector((0, 0, 0.42)), 0.338, 0.338, 0.036, segs=6, rot=hex_rot, smooth=False)

    # 3 crinkled gold-Kapton cylindrical capacitor side packs + 3 splayed folding tripod legs
    for k in range(3):
        a_pack = k * (2.0 * math.pi / 3.0) + math.pi / 3.0
        pxf = Euler((0, 0, a_pack), "XYZ").to_matrix().to_4x4()
        pb.add_cylinder("mat_gold_foil", Vector((0.31, 0, 0.62)), 0.095, 0.095, 0.30, segs=16, xf=pxf, uv_scale=1.5)
        for cz in (0.48, 0.76):
            pb.add_cylinder("mat_dark_steel", Vector((0.31, 0, cz)), 0.102, 0.102, 0.042, segs=16, xf=pxf)
            pb.add_box("mat_dome_frame", Vector((0.28, 0, cz)), Vector((0.12, 0.18, 0.032)), xf=pxf, bevel=0.004)

        # Splayed heavy tripod landing leg + hydraulic damper at alternating facets
        a_leg = k * (2.0 * math.pi / 3.0)
        lxf = Euler((0, 0, a_leg), "XYZ").to_matrix().to_4x4()
        pb.add_box("mat_dark_steel", Vector((0.26, 0, 0.36)), Vector((0.14, 0.12, 0.11)), xf=lxf, bevel=0.008)
        pb.add_strut("mat_hull_titanium", Vector((0.26, 0, 0.35)), Vector((0.46, 0, 0.02)), 0.048, 0.040, segs=8, xf=lxf)
        pb.add_strut("mat_dome_frame", Vector((0.20, 0, 0.30)), Vector((0.40, 0, 0.08)), 0.018, 0.016, segs=6, xf=lxf)
        pb.add_box("mat_catwalk_gold", Vector((0.38, 0, 0.17)), Vector((0.055, 0.09, 0.032)),
                   rot=Euler((0, math.radians(32), 0), "XYZ"), xf=lxf)
        pb.add_box("mat_dark_steel", Vector((0.48, 0, -0.02)), Vector((0.16, 0.16, 0.07)), xf=lxf, bevel=0.008)

    # Underside glowing salvage deconstructor beam emitter bell (z = 0.22 .. 0.34)
    pb.add_cylinder("mat_dark_steel", Vector((0, 0, 0.29)), 0.13, 0.17, 0.09, segs=18)
    pb.add_dome("mat_3_emissive", Vector((0, 0, 0.24)), 0.115, z_scale=0.85, segs=16, rings=5,
                rot=Euler((math.pi, 0, 0), "XYZ"), cap_open=False)
    pb.add_dome("mat_dome_glass", Vector((0, 0, 0.245)), 0.130, z_scale=0.92, segs=16, rings=5,
                rot=Euler((math.pi, 0, 0), "XYZ"), cap_open=False)

    # Top stepped cap + glowing beacon mast + secondary whip antenna (z = 0.90 .. 1.24)
    pb.add_cylinder("mat_dome_frame", Vector((0, 0, 0.93)), 0.16, 0.14, 0.05, segs=18)
    pb.add_strut("mat_dome_frame", Vector((0.08, 0.06, 0.94)), Vector((0.08, 0.06, 1.20)), 0.014, 0.009, segs=8)
    pb.add_cylinder("mat_3_emissive", Vector((0.08, 0.06, 1.22)), 0.024, 0.024, 0.055, segs=10)
    pb.add_strut("mat_dome_frame", Vector((-0.06, 0.08, 0.94)), Vector((-0.06, 0.08, 1.12)), 0.008, 0.004, segs=6)

    pb.build_object(parent=root)

    # AnimSpinner: rotating salvage emitter focus ring around the downward lens
    sp = PartBuilder("AnimSpinner", mats)
    sp.add_torus("mat_3_emissive", Vector((0, 0, 0)), 0.165, 0.018, major_segs=18, minor_segs=6)
    for k in range(3):
        a = k * (2.0 * math.pi / 3.0)
        xf = Euler((0, 0, a), "XYZ").to_matrix().to_4x4()
        sp.add_box("mat_dome_frame", Vector((0.165, 0, 0.0)), Vector((0.05, 0.03, 0.06)), xf=xf, bevel=0.004)
    sp.build_object(parent=root, location=Vector((0, 0, 0.25)))
    return root


# =============================================================================
# 8. VULCAN IRONWORKS — ARMORED SALVAGE RECLAIM BEACON (3E, upright +Z)
# =============================================================================
def build_reclaim_ironworks(mats: dict):
    root = _make_root("ReclaimIronworksRoot")
    pb = PartBuilder("Mesh", mats)
    hex_rot = Euler((0, 0, math.pi / 6.0), "XYZ")

    # Heavy beveled dark-gunmetal octagonal salvage beacon housing (z = 0.36 .. 0.88)
    pb.add_cylinder("mat_citadel_armor", Vector((0, 0, 0.62)), 0.34, 0.34, 0.48, segs=6, rot=hex_rot, smooth=False)
    pb.add_cylinder("mat_citadel_armor", Vector((0, 0, 0.89)), 0.34, 0.25, 0.09, segs=6, rot=hex_rot, smooth=False)
    pb.add_cylinder("mat_dark_steel", Vector((0, 0, 0.36)), 0.24, 0.33, 0.09, segs=6, rot=hex_rot, smooth=False)

    # 3 armored side capacitor pods + 3 recessed glowing vertical charge slits + 3 splayed heavy tripod legs
    for k in range(3):
        a_pack = k * (2.0 * math.pi / 3.0) + math.pi / 3.0
        pxf = Euler((0, 0, a_pack), "XYZ").to_matrix().to_4x4()
        pb.add_box("mat_citadel_armor", Vector((0.32, 0, 0.62)), Vector((0.14, 0.20, 0.36)), xf=pxf, bevel=0.014, segments=2)
        pb.add_box("mat_dome_frame", Vector((0.39, 0, 0.62)), Vector((0.025, 0.14, 0.28)), xf=pxf, bevel=0.004)

        a_leg = k * (2.0 * math.pi / 3.0)
        lxf = Euler((0, 0, a_leg), "XYZ").to_matrix().to_4x4()
        # Recessed vertical glowing charge slit on this facet
        pb.add_box("mat_dark_steel", Vector((0.30, 0, 0.62)), Vector((0.06, 0.10, 0.28)), xf=lxf, bevel=0.006)
        pb.add_box("mat_3_emissive", Vector((0.332, 0, 0.62)), Vector((0.018, 0.044, 0.20)), xf=lxf)
        # Heavy splayed armored tripod stabilizer leg
        pb.add_box("mat_dark_steel", Vector((0.26, 0, 0.36)), Vector((0.15, 0.14, 0.12)), xf=lxf, bevel=0.010)
        pb.add_strut("mat_citadel_armor", Vector((0.26, 0, 0.35)), Vector((0.48, 0, 0.02)), 0.054, 0.044, segs=6, xf=lxf, smooth=False)
        pb.add_strut("mat_dome_frame", Vector((0.20, 0, 0.30)), Vector((0.42, 0, 0.08)), 0.020, 0.018, segs=6, xf=lxf)
        pb.add_box("mat_dark_steel", Vector((0.50, 0, -0.02)), Vector((0.18, 0.18, 0.08)), xf=lxf, bevel=0.010)

    # Underside glowing salvage emitter bell
    pb.add_cylinder("mat_dark_steel", Vector((0, 0, 0.29)), 0.14, 0.18, 0.09, segs=12, smooth=False)
    pb.add_dome("mat_3_emissive", Vector((0, 0, 0.24)), 0.118, z_scale=0.85, segs=14, rings=5,
                rot=Euler((math.pi, 0, 0), "XYZ"), cap_open=False)
    pb.add_dome("mat_dome_glass", Vector((0, 0, 0.245)), 0.132, z_scale=0.92, segs=14, rings=5,
                rot=Euler((math.pi, 0, 0), "XYZ"), cap_open=False)

    # Top armored cap + antenna mast
    pb.add_cylinder("mat_dark_steel", Vector((0, 0, 0.94)), 0.17, 0.14, 0.06, segs=8, smooth=False)
    pb.add_strut("mat_dome_frame", Vector((0.08, 0.06, 0.95)), Vector((0.08, 0.06, 1.22)), 0.016, 0.009, segs=6)
    pb.add_cylinder("mat_3_emissive", Vector((0.08, 0.06, 1.24)), 0.024, 0.024, 0.055, segs=8)
    pb.add_strut("mat_dome_frame", Vector((-0.06, 0.08, 0.95)), Vector((-0.06, 0.08, 1.13)), 0.009, 0.004, segs=6)

    pb.build_object(parent=root)

    sp = PartBuilder("AnimSpinner", mats)
    sp.add_torus("mat_3_emissive", Vector((0, 0, 0)), 0.17, 0.020, major_segs=16, minor_segs=6)
    for k in range(3):
        a = k * (2.0 * math.pi / 3.0)
        xf = Euler((0, 0, a), "XYZ").to_matrix().to_4x4()
        sp.add_box("mat_citadel_armor", Vector((0.17, 0, 0.0)), Vector((0.055, 0.036, 0.065)), xf=xf, bevel=0.005)
    sp.build_object(parent=root, location=Vector((0, 0, 0.25)))
    return root


def _tilted(fn):
    def _wrap(mats: dict):
        r = fn(mats)
        r.location = Vector((0, 0, 0.56))
        r.rotation_euler = Euler((math.radians(52), 0.0, math.radians(24)), "XYZ")
        return r
    return _wrap


def main():
    builders = [
        ("tsar_biosphere", build_tsar_biosphere, False),
        ("virus_biosphere", build_virus_biosphere, False),
        ("leech_biosphere", build_leech_biosphere, False),
        ("reclaim_biosphere", build_reclaim_biosphere, False),
        ("tsar_ironworks", build_tsar_ironworks, True),
        ("virus_ironworks", build_virus_ironworks, True),
        ("leech_ironworks", build_leech_ironworks, True),
        ("reclaim_ironworks", build_reclaim_ironworks, True),
    ]
    for stem, build_fn, is_iron in builders:
        clear_scene()
        mats = create_ironworks_materials() if is_iron else create_biosphere_materials()
        build_fn(mats)
        export_glb_and_blend(stem)

    if RENDER_PREVIEWS:
        preview_builders = []
        for stem, fn, is_iron in builders:
            pfn = _tilted(fn) if (stem.startswith("tsar") or stem.startswith("virus")) else fn
            preview_builders.append((stem, pfn, is_iron))
        out_png = os.path.join(PREVIEW_DIR, "hero_wave4_sheet.png")
        render_contact_sheet(preview_builders, out_png, cols=4, spacing=2.0, cam_height=4.0, cam_dist=7.8, res_x=1800, res_y=960, samples=28)


if __name__ == "__main__":
    main()
