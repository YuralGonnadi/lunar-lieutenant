"""
Hero-Grade Redesign Pass (Blender 5.0) faithfully matching Concept Sheet
`lunar_lieutenant_units_sheet_v2_1798054461982.jpg`:
  1. assets/models/emp_biosphere.{blend,glb}         (3-Pronged Wide Tesla-Ring EMP Disc — zero Bomb silhouette!)
  2. assets/models/collector_biosphere.{blend,glb}   (6-Pump Transparent-Glass Reciprocating Pool Harvester)
  3. assets/models/collector_ironworks.{blend,glb}   (Hexagonal Armored Collector + 6 Side Hydraulic Pumps)
  4. assets/models/balloon_ironworks.{blend,glb}     (Massive High-Altitude Armored War-Zeppelin Aerostat)
  5. assets/models/virus_biosphere.{blend,glb}       (Split-Fairing Delivery Rocket `Mesh` + Ejecting `VirusBug`)
  6. assets/models/virus_ironworks.{blend,glb}       (Stealth Split-Fairing Rocket `Mesh` + Ejecting `VirusBug`)

Run via:
  "C:\Program Files\Blender Foundation\Blender 5.0\blender.exe" --background --python tools/build_hero_redesigns.py -- --render-previews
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
# 1. SOLSTICE BIOSPHERE — WIDE 3-PRONGED TESLA-RING EMP GENERATOR (3E)
# =============================================================================
def build_emp_biosphere(mats: dict):
    """Wide horizontal concentric Tesla-ring gyroscope disc (ZERO bomb/bullet silhouette!)."""
    root = _make_root("EmpBiosphereRoot")
    pb = PartBuilder("Mesh", mats)

    # Central blazing plasma lightning core orb suspended inside dark-steel inner gimbal collar
    pb.add_dome("mat_3_emissive", Vector((0, 0, 0.0)), 0.165, z_scale=1.0, segs=22, rings=10,
                lat_min=-math.pi * 0.5, lat_max=math.pi * 0.5, cap_open=False)
    pb.add_dome("mat_dome_glass", Vector((0, 0, 0.0)), 0.210, z_scale=1.0, segs=24, rings=10,
                lat_min=-math.pi * 0.5, lat_max=math.pi * 0.5, cap_open=False)
    pb.add_torus("mat_dark_steel", Vector((0, 0, 0.0)), 0.235, 0.022, major_segs=28, minor_segs=8)
    pb.add_torus("mat_dome_frame", Vector((0, 0, 0.0)), 0.235, 0.014, major_segs=28, minor_segs=6,
                 rot=Euler((math.pi * 0.5, 0, 0), "XYZ"))

    # Exposed copper-gold helical Tesla induction coil ring spanning all 3 sectors (R = 0.365)
    pb.add_torus("mat_dark_steel", Vector((0, 0, 0.0)), 0.365, 0.056, major_segs=36, minor_segs=8)
    for k in range(42):
        a = k * (2.0 * math.pi / 42.0)
        cx, cy = math.cos(a) * 0.365, math.sin(a) * 0.365
        xf = Matrix.Translation(Vector((cx, cy, 0.0))) @ Euler((0, 0, a), "XYZ").to_matrix().to_4x4()
        pb.add_torus("mat_catwalk_gold", Vector((0, 0, 0)), 0.068, 0.015, major_segs=12, minor_segs=6,
                     rot=Euler((math.pi * 0.5, 0, 0), "XYZ"), xf=xf)

    # Outer wide beveled NASA white-titanium gyroscope stabilizer ring (R = 0.48 .. 0.60)
    pb.add_frustum_ring("mat_hull_titanium", -0.055, 0.055, 0.465, 0.595, 0.465, 0.595, segs=36, uv_scale=0.8)
    pb.add_torus("mat_dome_frame", Vector((0, 0, 0.056)), 0.530, 0.014, major_segs=36, minor_segs=6)
    pb.add_torus("mat_dome_frame", Vector((0, 0, -0.056)), 0.530, 0.014, major_segs=36, minor_segs=6)
    pb.add_torus("mat_3_emissive", Vector((0, 0, 0.0)), 0.602, 0.012, major_segs=36, minor_segs=6)

    # 3 splayed white-titanium + gold-Kapton capacitor bridge arms at 120 deg with twin forked discharge prongs!
    for k in range(3):
        a = k * (2.0 * math.pi / 3.0) + math.pi / 6.0
        xf = Euler((0, 0, a), "XYZ").to_matrix().to_4x4()
        # Inner core mounting emitter pin
        pb.add_strut("mat_dome_frame", Vector((0.20, 0, 0)), Vector((0.30, 0, 0)), 0.030, 0.024, segs=10, xf=xf)
        pb.add_cylinder("mat_3_emissive", Vector((0.21, 0, 0)), 0.036, 0.036, 0.04, segs=12,
                        rot=Euler((0, math.pi * 0.5, 0), "XYZ"), xf=xf)
        # Heavy radial white-titanium arm spanning from inner ring across Tesla coil to outer rim
        pb.add_box("mat_hull_titanium", Vector((0.46, 0, 0.0)), Vector((0.40, 0.155, 0.145)), xf=xf, bevel=0.014, segments=2)
        # Crinkled gold-Kapton thermal capacitor inlay on top & bottom of each arm
        pb.add_box("mat_gold_foil", Vector((0.46, 0, 0.072)), Vector((0.24, 0.105, 0.028)), xf=xf, bevel=0.005)
        pb.add_box("mat_gold_foil", Vector((0.46, 0, -0.072)), Vector((0.24, 0.105, 0.028)), xf=xf, bevel=0.005)
        pb.add_box("mat_accent_team", Vector((0.33, 0, 0.078)), Vector((0.055, 0.125, 0.018)), xf=xf)
        # Heavy dark-steel outer discharge yoke + twin forked electromagnetic emitter prongs!
        pb.add_box("mat_dark_steel", Vector((0.66, 0, 0.0)), Vector((0.12, 0.145, 0.12)), xf=xf, bevel=0.010)
        for sy in (-0.052, 0.052):
            pb.add_strut("mat_dome_frame", Vector((0.70, sy, 0.0)), Vector((0.83, sy * 1.15, 0.0)), 0.018, 0.014, segs=8, xf=xf)
            pb.add_strut("mat_dome_frame", Vector((0.83, sy * 1.15, 0.0)), Vector((0.91, sy * 0.65, 0.0)), 0.014, 0.008, segs=8, xf=xf)
            pb.add_dome("mat_3_emissive", Vector((0.91, sy * 0.65, 0.0)), 0.018, z_scale=1.0, segs=8, rings=4,
                        lat_min=-math.pi * 0.5, lat_max=math.pi * 0.5, xf=xf, cap_open=False)

    # Outer rim divider ribs halfway between the 3 arms
    for k in range(3):
        a = k * (2.0 * math.pi / 3.0) + math.pi * 0.5
        xf = Euler((0, 0, a), "XYZ").to_matrix().to_4x4()
        pb.add_box("mat_catwalk_gold", Vector((0.53, 0, 0.0)), Vector((0.145, 0.045, 0.125)), xf=xf, bevel=0.006)

    pb.build_object(parent=root)
    return root


# =============================================================================
# 2. SOLSTICE BIOSPHERE — 6-PUMP VISIBLE-FUNCTION ENERGY POOL COLLECTOR (7E)
# =============================================================================
def build_collector_biosphere(mats: dict):
    """Unmistakable 6-pump lunar energy pool harvester with glass pump tubes & reciprocating pistons!"""
    root = _make_root("CollectorBiosphereRoot")
    pb = PartBuilder("Mesh", mats)

    # 1. Wide submerged glowing intake collar & buoyant steel foundation ring (dips to z=-0.16)
    pb.add_frustum_ring("mat_dark_steel", -0.15, 0.08, 0.72, 1.16, 0.72, 1.12, segs=36, uv_scale=0.65)
    pb.add_torus("mat_dome_frame", Vector((0, 0, 0.08)), 1.11, 0.022, major_segs=36, minor_segs=6)
    # Central glowing energy siphon vortex intake column rising from the pool beneath the manifold
    pb.add_cylinder("mat_3_emissive", Vector((0, 0, 0.16)), 0.24, 0.18, 0.42, segs=24)
    pb.add_cylinder("mat_dome_glass", Vector((0, 0, 0.18)), 0.30, 0.26, 0.40, segs=24)

    # 2. Central pressurized white-titanium & crinkled gold-Kapton manifold collector drum (z = 0.36 .. 1.04)
    pb.add_cylinder("mat_dark_steel", Vector((0, 0, 0.36)), 0.54, 0.58, 0.12, segs=30)
    pb.add_cylinder("mat_hull_titanium", Vector((0, 0, 0.66)), 0.58, 0.56, 0.50, segs=30, uv_scale=0.72, circ_tiles=3.0)
    pb.add_cylinder("mat_gold_foil", Vector((0, 0, 0.68)), 0.592, 0.592, 0.28, segs=30, uv_scale=1.2, circ_tiles=4.0)
    pb.add_frustum_ring("mat_hull_titanium", 0.90, 1.08, 0.34, 0.56, 0.34, 0.46, segs=30)
    pb.add_frustum_ring("mat_dark_steel", 0.96, 1.10, 0.30, 0.38, 0.30, 0.36, segs=24)
    pb.add_torus("mat_catwalk_gold", Vector((0, 0, 0.91)), 0.565, 0.018, major_segs=30, minor_segs=6)

    # 3. 6 MASSIVE EXTERNAL VERTICAL FROSTED-GLASS HYDRAULIC PUMP CYLINDERS + CURVED YELLOW PIPES
    for k in range(6):
        a = k * (math.pi / 3.0)
        xf = Euler((0, 0, a), "XYZ").to_matrix().to_4x4()
        pr = 0.88
        # Structural bridge strut tying pump cylinder to central manifold
        pb.add_box("mat_hull_titanium", Vector((0.68, 0, 0.54)), Vector((0.28, 0.14, 0.14)), xf=xf, bevel=0.010)
        pb.add_box("mat_dark_steel", Vector((0.68, 0, 0.18)), Vector((0.36, 0.16, 0.12)), xf=xf, bevel=0.010)

        # Submerged lower pump intake manifold base + twin curved ochre-yellow pool suction elbows!
        pb.add_cylinder("mat_dark_steel", Vector((pr, 0, 0.08)), 0.195, 0.185, 0.16, segs=20, xf=xf)
        pb.add_cylinder("mat_hull_titanium", Vector((pr, 0, 0.18)), 0.185, 0.180, 0.07, segs=20, xf=xf)
        for sy in (-0.12, 0.12):
            pb.add_strut("mat_catwalk_gold", Vector((pr + 0.04, sy, 0.12)), Vector((pr + 0.18, sy * 1.4, -0.02)), 0.028, 0.026, segs=8, xf=xf)
            pb.add_cylinder("mat_dome_frame", Vector((pr + 0.18, sy * 1.4, -0.04)), 0.042, 0.042, 0.06, segs=10, xf=xf)

        # Tall vertical frosted-glass pump barrel (z = 0.20 .. 0.90) with 3 steel guard rods & glowing fluid column!
        pb.add_cylinder("mat_dome_glass", Vector((pr, 0, 0.55)), 0.158, 0.158, 0.68, segs=22, xf=xf)
        pb.add_cylinder("mat_3_emissive", Vector((pr, 0, 0.36)), 0.118, 0.118, 0.28, segs=18, xf=xf)
        for rk in range(3):
            ra = rk * (2.0 * math.pi / 3.0)
            rx = pr + math.cos(ra) * 0.172
            ry = math.sin(ra) * 0.172
            pb.add_strut("mat_dome_frame", Vector((rx, ry, 0.18)), Vector((rx, ry, 0.92)), 0.011, 0.011, segs=6, xf=xf)
        pb.add_torus("mat_dome_frame", Vector((pr, 0, 0.55)), 0.168, 0.011, major_segs=20, minor_segs=6, xf=xf)

        # White-titanium pump cylinder cap + pressurized arched ochre-yellow transfer pipe into central drum!
        pb.add_cylinder("mat_hull_titanium", Vector((pr, 0, 0.94)), 0.180, 0.165, 0.11, segs=20, xf=xf)
        pb.add_dome("mat_hull_titanium", Vector((pr, 0, 0.99)), 0.162, z_scale=0.45, segs=18, rings=5, xf=xf, cap_open=False)
        # 3-segment arched ochre-yellow discharge manifold pipe from pump top into central collector crown!
        p0 = Vector((pr, 0, 1.04))
        p1 = Vector((pr - 0.06, 0, 1.18))
        p2 = Vector((0.52, 0, 1.18))
        p3 = Vector((0.46, 0, 1.02))
        pb.add_strut("mat_catwalk_gold", p0, p1, 0.044, 0.044, segs=10, xf=xf)
        pb.add_strut("mat_catwalk_gold", p1, p2, 0.044, 0.044, segs=10, xf=xf)
        pb.add_strut("mat_catwalk_gold", p2, p3, 0.044, 0.044, segs=10, xf=xf)
        for pj in (p1, p2):
            pb.add_dome("mat_dome_frame", pj, 0.056, z_scale=1.0, segs=10, rings=4,
                        lat_min=-math.pi * 0.5, lat_max=math.pi * 0.5, xf=xf, cap_open=False)
        pb.add_box("mat_accent_team", Vector((pr + 0.175, 0, 0.94)), Vector((0.024, 0.09, 0.036)), xf=xf)

    pb.build_object(parent=root)

    # 4. ANIMSPINNER: Top central 12-blade rotary intake turbine visibly drawing energy upward!
    sp = PartBuilder("AnimSpinner", mats)
    sp.add_cylinder("mat_dark_steel", Vector((0, 0, 0.0)), 0.095, 0.075, 0.10, segs=16)
    sp.add_cylinder("mat_3_emissive", Vector((0, 0, 0.055)), 0.055, 0.042, 0.03, segs=12)
    for k in range(12):
        a = k * (math.pi / 6.0)
        xf = Euler((0, 0, a), "XYZ").to_matrix().to_4x4()
        sp.add_box("mat_dome_frame", Vector((0.19, 0, 0.0)), Vector((0.20, 0.040, 0.018)),
                   rot=Euler((math.radians(32), 0, 0), "XYZ"), xf=xf, bevel=0.003)
    sp.build_object(parent=root, location=Vector((0, 0, 1.02)))

    # 5. ANIMPISTON: 6 reciprocating hydraulic pump plungers + glowing fluid surge rings inside the glass tubes!
    pi = PartBuilder("AnimPiston", mats)
    for k in range(6):
        a = k * (math.pi / 3.0)
        px, py = math.cos(a) * 0.88, math.sin(a) * 0.88
        pi.add_cylinder("mat_dome_frame", Vector((px, py, 0.16)), 0.032, 0.032, 0.34, segs=10)
        pi.add_cylinder("mat_dark_steel", Vector((px, py, 0.0)), 0.128, 0.128, 0.075, segs=16)
        pi.add_torus("mat_3_emissive", Vector((px, py, -0.02)), 0.132, 0.022, major_segs=18, minor_segs=6)
    pi.build_object(parent=root, location=Vector((0, 0, 0.56)))
    return root


# =============================================================================
# 3. VULCAN IRONWORKS — HEXAGONAL COLLECTOR WITH 6 HEAVY SIDE HYDRAULIC PUMPS (7E)
# =============================================================================
def build_collector_ironworks(mats: dict):
    """Keeps the heavy beveled hexagonal fortress vortex rig AND adds 6 unmistakable side pumps!"""
    root = _make_root("CollectorIronworksRoot")
    pb = PartBuilder("Mesh", mats)
    hex_rot = Euler((0, 0, math.pi / 6.0), "XYZ")

    # 1. Heavy beveled dark-gunmetal hexagonal floating fortress chassis (sunk skirt to z=-0.16)
    pb.add_cylinder("mat_dark_steel", Vector((0, 0, -0.06)), 0.92, 0.86, 0.22, segs=6, rot=hex_rot, smooth=False)
    pb.add_cylinder("mat_citadel_armor", Vector((0, 0, 0.18)), 0.90, 0.84, 0.28, segs=6, rot=hex_rot, smooth=False, uv_scale=0.70)
    pb.add_cylinder("mat_citadel_armor", Vector((0, 0, 0.44)), 0.84, 0.66, 0.26, segs=6, rot=hex_rot, smooth=False, uv_scale=0.70)

    # Central open glowing plasma vortex well (signature Ironworks Collector core!)
    pb.add_frustum_ring("mat_dark_steel", 0.54, 0.66, 0.38, 0.64, 0.38, 0.58, segs=24)
    pb.add_frustum_ring("mat_citadel_armor", 0.58, 0.72, 0.42, 0.58, 0.40, 0.54, segs=12, smooth=False)
    pb.add_frustum_ring("mat_3_emissive", 0.50, 0.58, 0.34, 0.42, 0.34, 0.42, segs=24)
    pb.add_cylinder("mat_3_emissive", Vector((0, 0, 0.46)), 0.36, 0.36, 0.08, segs=24)
    # Recessed lower armor plating vents on all 6 faces
    for k in range(6):
        a = k * (math.pi / 3.0) + math.pi / 6.0
        xf = Euler((0, 0, a), "XYZ").to_matrix().to_4x4()
        pb.add_box("mat_dark_steel", Vector((0.78, 0, 0.24)), Vector((0.08, 0.32, 0.16)), xf=xf, bevel=0.008)
        pb.add_box("mat_accent_team", Vector((0.825, 0, 0.16)), Vector((0.02, 0.24, 0.032)), xf=xf)

    # 2. 6 MASSIVE BOLTED SIDE HYDRAULIC PUMP ASSEMBLIES WITH GLOWING SIGHT-GLASSES & PIPES!
    for k in range(6):
        a = k * (math.pi / 3.0)
        xf = Euler((0, 0, a), "XYZ").to_matrix().to_4x4()
        pr = 1.02
        # Heavy bolted mounting bracket linking side pump to hexagonal hull corner
        pb.add_box("mat_citadel_armor", Vector((0.84, 0, 0.38)), Vector((0.28, 0.24, 0.28)), xf=xf, bevel=0.014, segments=2)
        # Submerged heavy dark-steel suction shaft dipping deep into the pool (z = -0.18 .. 0.24)
        pb.add_cylinder("mat_dark_steel", Vector((pr, 0, 0.02)), 0.135, 0.155, 0.42, segs=16, xf=xf)
        pb.add_frustum_ring("mat_dome_frame", -0.10, -0.02, 0.11, 0.165, 0.11, 0.165, segs=16,
                            xf=xf @ Matrix.Translation(Vector((pr, 0, 0))))
        # Main heavy cylindrical dark-gunmetal side pump cylinder (z = 0.22 .. 0.78)
        pb.add_cylinder("mat_citadel_armor", Vector((pr, 0, 0.50)), 0.185, 0.185, 0.52, segs=16, xf=xf, smooth=False)
        for fz in (0.26, 0.74):
            pb.add_cylinder("mat_dome_frame", Vector((pr, 0, fz)), 0.205, 0.205, 0.065, segs=16, xf=xf, smooth=False)
        # Prominent vertical glowing fluid sight-glass gauge on the outer side of every pump!
        pb.add_box("mat_dark_steel", Vector((pr + 0.175, 0, 0.50)), Vector((0.065, 0.115, 0.38)), xf=xf, bevel=0.008)
        pb.add_cylinder("mat_dome_glass", Vector((pr + 0.195, 0, 0.50)), 0.042, 0.042, 0.32, segs=12, xf=xf)
        pb.add_cylinder("mat_3_emissive", Vector((pr + 0.190, 0, 0.50)), 0.026, 0.026, 0.28, segs=10, xf=xf)
        # Heavy curved articulated armored pressure pipe arching from pump top straight into central vortex rim!
        p0 = Vector((pr, 0, 0.78))
        p1 = Vector((pr - 0.04, 0, 0.96))
        p2 = Vector((0.62, 0, 0.94))
        p3 = Vector((0.52, 0, 0.70))
        pb.add_strut("mat_dark_steel", p0, p1, 0.052, 0.050, segs=10, xf=xf)
        pb.add_strut("mat_dome_frame", p1, p2, 0.046, 0.046, segs=10, xf=xf)
        pb.add_strut("mat_dark_steel", p2, p3, 0.046, 0.042, segs=10, xf=xf)
        for pj in (p1, p2):
            pb.add_cylinder("mat_citadel_armor", pj, 0.068, 0.068, 0.09, segs=12,
                            rot=Euler((math.pi * 0.5, 0, 0), "XYZ"), xf=xf)

    pb.build_object(parent=root)

    # 3. ANIMSPINNER: Rotating 8-blade central industrial plasma vortex impeller
    sp = PartBuilder("AnimSpinner", mats)
    sp.add_cylinder("mat_dark_steel", Vector((0, 0, 0.0)), 0.11, 0.08, 0.12, segs=16)
    sp.add_cylinder("mat_3_emissive", Vector((0, 0, 0.065)), 0.06, 0.04, 0.03, segs=12)
    for k in range(8):
        a = k * (math.pi * 0.25)
        xf = Euler((0, 0, a), "XYZ").to_matrix().to_4x4()
        sp.add_box("mat_dome_frame", Vector((0.21, 0.0, 0.01)), Vector((0.22, 0.048, 0.022)),
                   rot=Euler((math.radians(28), 0, 0), "XYZ"), xf=xf, bevel=0.004)
    sp.build_object(parent=root, location=Vector((0, 0, 0.56)))

    # 4. ANIMPISTON: 6 heavy reciprocating steel pump collars & actuator rams pumping along the side cylinders!
    pi = PartBuilder("AnimPiston", mats)
    for k in range(6):
        a = k * (math.pi / 3.0)
        xf = Euler((0, 0, a), "XYZ").to_matrix().to_4x4()
        pr = 1.02
        pi.add_torus("mat_dome_frame", Vector((pr, 0, 0.0)), 0.205, 0.026, major_segs=16, minor_segs=6, xf=xf)
        pi.add_strut("mat_dome_frame", Vector((pr - 0.12, 0, 0.0)), Vector((pr - 0.12, 0, 0.24)), 0.024, 0.024, segs=8, xf=xf)
        pi.add_box("mat_3_emissive", Vector((pr + 0.215, 0, 0.0)), Vector((0.020, 0.060, 0.055)), xf=xf)
    pi.build_object(parent=root, location=Vector((0, 0, 0.52)))
    return root


# =============================================================================
# 4. VULCAN IRONWORKS — MASSIVE HIGH-ALTITUDE ARMORED WAR-ZEPPELIN AEROSTAT (3E)
# =============================================================================
def build_balloon_ironworks(mats: dict):
    """Imposing, tall, voluminous military rigid-dirigible war-zeppelin (ZERO sand-speeder look!)."""
    root = _make_root("BalloonIronworksRoot")
    pb = PartBuilder("Mesh", mats)
    # Front faces -Y (Godot +Z). Big tall airship hull centered at z = 1.12!
    zc = 1.12
    rot_airship = Euler((math.pi * 0.5, 0, 0), "XYZ")  # lathe +Z -> -Y (nose!)

    # 1. MASSIVE RIBBED ARMORED RIGID-DIRIGIBLE ENVELOPE (length 2.36u, radius 0.56u -> 1.12u tall!)
    pb.add_lathe(
        "mat_citadel_armor",
        [
            (0.14, 1.16), (0.28, 1.04), (0.42, 0.86), (0.51, 0.62), (0.56, 0.30),
            (0.57, 0.00), (0.55, -0.34), (0.48, -0.68), (0.36, -0.94), (0.20, -1.14),
        ],
        segs=16, center=Vector((0, 0, zc)), rot=rot_airship, smooth=False, uv_scale=0.68,
    )
    # Bolted armored nose mooring cap & stern tail cone
    pb.add_dome("mat_dark_steel", Vector((0, -1.14, zc)), 0.175, z_scale=0.68, segs=16, rings=5, rot=rot_airship, cap_open=False)
    pb.add_torus("mat_dome_frame", Vector((0, -1.10, zc)), 0.195, 0.020, major_segs=16, minor_segs=6, rot=rot_airship)
    pb.add_cylinder("mat_dark_steel", Vector((0, 1.16, zc)), 0.19, 0.12, 0.16, segs=14, rot=rot_airship, smooth=False)
    pb.add_cylinder("mat_3_emissive", Vector((0, 1.24, zc)), 0.095, 0.080, 0.04, segs=14, rot=rot_airship)

    # 5 heavy external brushed-steel & dark-steel structural meridian hoop ribs circling the gasbag
    for ry, rr in ((-0.74, 0.475), (-0.36, 0.562), (0.04, 0.580), (0.42, 0.542), (0.78, 0.440)):
        pb.add_torus("mat_dome_frame", Vector((0, ry, zc)), rr, 0.022, major_segs=16, minor_segs=6, rot=rot_airship)
        if abs(ry) < 0.5:
            pb.add_torus("mat_3_emissive", Vector((0, ry, zc)), rr + 0.008, 0.010, major_segs=16, minor_segs=6, rot=rot_airship)

    # 4 lengthwise glowing plasma thermal-buoyancy channel ribs (top, bottom, port, starboard)
    for k in range(4):
        a = k * (math.pi * 0.5)
        xf = Matrix.Translation(Vector((0, 0, zc))) @ Euler((0, a, 0), "XYZ").to_matrix().to_4x4()
        for seg_y0, r0, seg_y1, r1 in ((-0.86, 0.42, -0.36, 0.56), (-0.36, 0.56, 0.36, 0.56), (0.36, 0.56, 0.86, 0.41)):
            pb.add_strut("mat_dark_steel", Vector((r0, seg_y0, 0)), Vector((r1, seg_y1, 0)), 0.032, 0.032, segs=6, xf=xf)
            pb.add_strut("mat_3_emissive", Vector((r0 + 0.018, seg_y0, 0)), Vector((r1 + 0.018, seg_y1, 0)), 0.015, 0.015, segs=6, xf=xf)

    # 2. 4 HUGE CRUCIFORM SWEPT ARMORED TAIL RUDDER & ELEVATOR FINS (unmistakable airship tail!)
    for k in range(4):
        a = k * (math.pi * 0.5)
        fxf = Matrix.Translation(Vector((0, 0.0, zc))) @ Euler((0, a, 0), "XYZ").to_matrix().to_4x4()
        pb.add_fin("mat_citadel_armor", 0.28, 0.84, -1.10, -0.56, -1.16, -0.84, 0.048, xf=fxf, rot=rot_airship)
        pb.add_fin("mat_dome_frame", 0.72, 0.86, -1.14, -0.82, -1.16, -0.86, 0.054, xf=fxf, rot=rot_airship)
        pb.add_box("mat_accent_team", Vector((0.64, 0.94, 0.0)), Vector((0.18, 0.14, 0.058)), xf=fxf)

    # 3. TWIN SIDE OUTRIGGER DUCTED-FAN TURBO-PROP ENGINE NACELLES (x = ±0.82)
    for sx in (-1.0, 1.0):
        # Heavy armored stub wing outrigger pylon
        pb.add_box("mat_citadel_armor", Vector((sx * 0.64, 0.08, zc - 0.10)), Vector((0.36, 0.24, 0.09)), bevel=0.012)
        pb.add_strut("mat_dome_frame", Vector((sx * 0.48, 0.08, zc - 0.34)), Vector((sx * 0.80, 0.08, zc - 0.14)), 0.022, 0.020, segs=6)
        # Heavy armored cylindrical ducted-fan turbo-prop engine pod
        nac = Vector((sx * 0.84, 0.08, zc - 0.10))
        pb.add_cylinder("mat_citadel_armor", nac, 0.185, 0.175, 0.48, segs=16, rot=rot_airship, smooth=False)
        pb.add_frustum_ring("mat_dark_steel", -0.26, -0.18, 0.125, 0.195, 0.125, 0.185, segs=16,
                            xf=Matrix.Translation(nac) @ rot_airship.to_matrix().to_4x4())
        pb.add_torus("mat_3_emissive", nac + Vector((0, -0.21, 0)), 0.145, 0.015, major_segs=16, minor_segs=6, rot=rot_airship)
        pb.add_cylinder("mat_3_emissive", nac + Vector((0, 0.25, 0)), 0.115, 0.095, 0.05, segs=14, rot=rot_airship)
        # Turbofan spinner hub + 6 intake blades
        pb.add_cylinder("mat_dome_frame", nac + Vector((0, -0.18, 0)), 0.048, 0.025, 0.08, segs=10, rot=rot_airship)
        for bk in range(6):
            ba = bk * (math.pi / 3.0)
            bxf = Matrix.Translation(nac + Vector((0, -0.18, 0))) @ Euler((0, ba, 0), "XYZ").to_matrix().to_4x4()
            pb.add_box("mat_dome_frame", Vector((0.085, 0, 0)), Vector((0.10, 0.018, 0.026)), xf=bxf)

    # 4. UNDERSLUNG ARMORED VENTRAL SURVEILLANCE & COMMAND GONDOLA (z = 0.28 .. 0.56)
    g_c = Vector((0.0, -0.14, 0.44))
    for sx in (-0.18, 0.18):
        for sy in (-0.28, 0.28):
            pb.add_strut("mat_dark_steel", Vector((sx * 1.35, sy - 0.10, zc - 0.48)), g_c + Vector((sx, sy, 0.10)), 0.024, 0.022, segs=6)
    pb.add_tapered_prism(
        "mat_citadel_armor",
        g_c + Vector((0, -0.46, -0.12)), g_c + Vector((0, -0.40, 0.12)), 0.26, 0.34,
        g_c + Vector((0, 0.42, -0.12)), g_c + Vector((0, 0.38, 0.12)), 0.36, 0.42,
        Vector((1, 0, 0)), bevel=0.018, segments=2,
    )
    # Forward heavy armored telephoto reconnaissance optics + glowing side telemetry slits
    pb.add_cylinder("mat_dark_steel", g_c + Vector((0, -0.48, -0.02)), 0.105, 0.095, 0.14, segs=16, rot=rot_airship)
    pb.add_dome("mat_dome_glass", g_c + Vector((0, -0.54, -0.02)), 0.082, z_scale=0.55, segs=14, rings=5, rot=rot_airship, cap_open=False)
    pb.add_cylinder("mat_3_emissive", g_c + Vector((0, -0.52, -0.02)), 0.062, 0.062, 0.04, segs=14, rot=rot_airship)
    for sx in (-0.195, 0.195):
        pb.add_box("mat_3_emissive", g_c + Vector((sx, -0.06, 0.02)), Vector((0.020, 0.34, 0.036)))

    pb.build_object(parent=root)

    # 5. ANIMSPINNER: Rotating ventral surveillance radar dish underneath the armored gondola!
    sp = PartBuilder("AnimSpinner", mats)
    sp.add_cylinder("mat_dark_steel", Vector((0, 0, 0)), 0.075, 0.065, 0.08, segs=12)
    d_xf = Matrix.Translation(Vector((0, -0.05, -0.07))) @ Euler((math.radians(126), 0, 0), "XYZ").to_matrix().to_4x4()
    sp.add_dome("mat_citadel_armor", Vector((0, 0, 0)), 0.165, z_scale=0.38, segs=16, rings=5, xf=d_xf, cap_open=False)
    sp.add_torus("mat_dome_frame", Vector((0, 0, 0)), 0.165, 0.012, major_segs=16, minor_segs=6, xf=d_xf)
    sp.add_strut("mat_dome_frame", Vector((0, 0, 0)), Vector((0, 0, -0.10)), 0.010, 0.008, segs=6, xf=d_xf)
    sp.add_cylinder("mat_3_emissive", Vector((0, 0, -0.11)), 0.026, 0.020, 0.03, segs=10, xf=d_xf)
    sp.build_object(parent=root, location=Vector((0.0, 0.12, 0.28)))
    return root


# =============================================================================
# 5 & 6. VIRUS DELIVERY ROCKET (`Mesh`) + EJECTING 6-LEGGED CYBER-BUG (`VirusBug`)
# =============================================================================
def _build_virus_pair(mats: dict, is_iron: bool):
    root = _make_root("VirusIronworksRoot" if is_iron else "VirusBiosphereRoot")
    hull_mat = "mat_citadel_armor" if is_iron else "mat_hull_titanium"
    trim_mat = "mat_dome_frame" if is_iron else "mat_catwalk_gold"
    wrap_mat = "mat_dark_steel" if is_iron else "mat_gold_foil"

    # --- PART A: OUTER JETTISONING 3-PETAL ROCKET FAIRING (`Mesh`, nose along +Z) ---
    # Sleek closed-seam 3-petal aerospace/stealth delivery rocket fairing enclosing the stowed bug!
    pb = PartBuilder("Mesh", mats)
    pb.add_frustum_ring("mat_dark_steel", -0.54, -0.40, 0.13, 0.225, 0.14, 0.245, segs=18)
    pb.add_cylinder("mat_3_emissive", Vector((0, 0, -0.55)), 0.115, 0.105, 0.04, segs=14)
    # 3 curved clamshell fairing petals converging into a sleek rocket nosecone (z = -0.44 .. +0.68)
    for k in range(3):
        a = k * (2.0 * math.pi / 3.0)
        xf = Euler((0, 0, a), "XYZ").to_matrix().to_4x4()
        pb.add_tapered_prism(
            hull_mat,
            Vector((0.235, 0, -0.44)), Vector((0.255, 0, 0.18)), 0.24, 0.26,
            Vector((0.205, 0, -0.44)), Vector((0.215, 0, 0.18)), 0.20, 0.22,
            Vector((0, 1, 0)), xf=xf, bevel=0.012, segments=2,
        )
        pb.add_tapered_prism(
            hull_mat,
            Vector((0.255, 0, 0.18)), Vector((0.055, 0, 0.68)), 0.26, 0.055,
            Vector((0.215, 0, 0.18)), Vector((0.030, 0, 0.66)), 0.22, 0.038,
            Vector((0, 1, 0)), xf=xf, bevel=0.010, segments=2,
        )
        pb.add_box(wrap_mat, Vector((0.202, 0, -0.04)), Vector((0.022, 0.18, 0.48)), xf=xf)
        pb.add_box(trim_mat, Vector((0.256, 0, 0.05)), Vector((0.024, 0.23, 0.072)), xf=xf, bevel=0.004)
        pb.add_box("mat_accent_team", Vector((0.250, 0, -0.26)), Vector((0.022, 0.20, 0.060)), xf=xf)
        pb.add_fin(hull_mat, 0.225, 0.455, -0.50, -0.20, -0.56, -0.35, 0.026, xf=xf)
        pb.add_fin(trim_mat, 0.400, 0.460, -0.54, -0.34, -0.56, -0.35, 0.030, xf=xf)
    pb.build_object(parent=root)

    # --- PART B: NESTED 6-LEGGED CYBER-INFECTING ROBOTIC BUG (`VirusBug`) ---
    # Oriented upright along +Z, front facing -Y (Godot +Z) so when jettisoned it skitters/dives
    # nose-first along the flight path and hacks right into struck buildings!
    bug = PartBuilder("VirusBug", mats)
    # Armored cyber-arachnid thorax & abdomen carapace
    bug.add_tapered_prism(
        hull_mat,
        Vector((0.0, -0.26, -0.04)), Vector((0.0, -0.22, 0.08)), 0.14, 0.10,
        Vector((0.0, 0.24, -0.05)), Vector((0.0, 0.20, 0.12)), 0.22, 0.18,
        Vector((1.0, 0.0, 0.0)), bevel=0.016, segments=2,
    )
    bug.add_box("mat_dark_steel", Vector((0, 0.0, -0.06)), Vector((0.20, 0.44, 0.08)), bevel=0.010)
    # Blazing dorsal frosted-glass viral payload dome on the bug's back!
    bug.add_dome("mat_3_emissive", Vector((0, 0.06, 0.08)), 0.115, z_scale=0.85, segs=18, rings=6, cap_open=False)
    bug.add_dome("mat_dome_glass", Vector((0, 0.06, 0.08)), 0.135, z_scale=0.92, segs=18, rings=6, cap_open=False)
    bug.add_torus("mat_dome_frame", Vector((0, 0.06, 0.085)), 0.138, 0.012, major_segs=18, minor_segs=6)

    # Front cyber-head: twin glowing optic sensors + razor-sharp needle data-injector proboscis (-Y)
    bug.add_box("mat_dark_steel", Vector((0, -0.28, 0.01)), Vector((0.12, 0.10, 0.09)), bevel=0.008)
    for sx in (-0.036, 0.036):
        bug.add_dome("mat_3_emissive", Vector((sx, -0.33, 0.025)), 0.022, z_scale=0.8, segs=10, rings=4,
                     rot=Euler((math.pi * 0.5, 0, 0), "XYZ"), cap_open=False)
        # Front serrated cyber-mandible pincers
        bug.add_strut("mat_dome_frame", Vector((sx * 1.4, -0.30, -0.02)), Vector((sx * 2.2, -0.42, -0.05)), 0.012, 0.007, segs=6)
    # Long needle data-injector proboscis spear for hacking into building circuits!
    bug.add_strut("mat_dome_frame", Vector((0, -0.32, 0.0)), Vector((0, -0.54, -0.04)), 0.014, 0.003, segs=8)

    # 6 sharp articulated spider-hacking legs (3 left, 3 right) gripping outward & downward!
    for side in (-1.0, 1.0):
        for hy, ky, fy in ((-0.14, -0.24, -0.30), (0.02, 0.02, 0.02), (0.16, 0.26, 0.34)):
            hip = Vector((side * 0.10, hy, -0.02))
            knee = Vector((side * 0.28, ky, 0.07))
            foot = Vector((side * 0.34, fy, -0.18))
            bug.add_dome("mat_dark_steel", hip, 0.028, z_scale=1.0, segs=8, rings=3,
                         lat_min=-math.pi * 0.5, lat_max=math.pi * 0.5, cap_open=False)
            bug.add_strut(hull_mat, hip, knee, 0.022, 0.018, segs=6)
            bug.add_dome("mat_dark_steel", knee, 0.024, z_scale=1.0, segs=8, rings=3,
                         lat_min=-math.pi * 0.5, lat_max=math.pi * 0.5, cap_open=False)
            bug.add_strut("mat_dome_frame", knee, foot, 0.018, 0.006, segs=6)
    bug.build_object(parent=root, location=Vector((0, 0, 0.0)))
    return root


def build_virus_biosphere(mats: dict):
    return _build_virus_pair(mats, is_iron=False)


def build_virus_ironworks(mats: dict):
    return _build_virus_pair(mats, is_iron=True)


def _lift_preview(fn, z_off=0.55, rot_e=Euler((0, 0, 0), "XYZ")):
    def _wrap(mats: dict):
        r = fn(mats)
        for c in r.children:
            c.location = c.location + Vector((0, 0, z_off))
            c.rotation_euler = rot_e
        return r
    return _wrap


def main():
    builders = [
        ("emp_biosphere", build_emp_biosphere, False),
        ("collector_biosphere", build_collector_biosphere, False),
        ("virus_biosphere", build_virus_biosphere, False),
        ("collector_ironworks", build_collector_ironworks, True),
        ("balloon_ironworks", build_balloon_ironworks, True),
        ("virus_ironworks", build_virus_ironworks, True),
    ]
    for stem, build_fn, is_iron in builders:
        clear_scene()
        mats = create_ironworks_materials() if is_iron else create_biosphere_materials()
        build_fn(mats)
        export_glb_and_blend(stem)

    if RENDER_PREVIEWS:
        def _virus_exploded(fn):
            def _wrap(mats: dict):
                r = fn(mats)
                for c in r.children:
                    if c.name == "Mesh":
                        c.location = Vector((0, 0.55, 0.72))
                        c.rotation_euler = Euler((math.radians(72), 0, math.radians(24)), "XYZ")
                    elif c.name == "VirusBug":
                        c.location = Vector((0, -0.35, 0.42))
                        c.rotation_euler = Euler((0, 0, math.radians(24)), "XYZ")
                return r
            return _wrap

        preview_builders = [
            ("emp_biosphere", _lift_preview(build_emp_biosphere, 0.35, Euler((math.radians(18), 0, 0), "XYZ")), False),
            ("collector_biosphere", build_collector_biosphere, False),
            ("virus_biosphere", _virus_exploded(build_virus_biosphere), False),
            ("collector_ironworks", build_collector_ironworks, True),
            ("balloon_ironworks", build_balloon_ironworks, True),
            ("virus_ironworks", _virus_exploded(build_virus_ironworks), True),
        ]
        out_png = os.path.join(PREVIEW_DIR, "hero_redesigns_sheet.png")
        render_contact_sheet(preview_builders, out_png, cols=3, spacing=3.2, cam_height=4.8, cam_dist=9.8, res_x=1800, res_y=1080, samples=30)


if __name__ == "__main__":
    main()
