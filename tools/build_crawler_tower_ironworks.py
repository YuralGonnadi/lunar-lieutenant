"""
Hub 2 (Vulcan Ironworks) Hero Crawler & Tower Package:
  1. assets/models/tower_ironworks.{blend,glb}   (01. TOWER: 4 splayed fortress buttresses + tapered armored monolith spire with vertical glowing slits + side ECM/sensor pods + rotating curved gridded phased-array radar bar & twin whips)
  2. assets/models/crawler_ironworks.{blend,glb} (03. CRAWLER: 0.25x scale quad-track armored moon-tank + sloped glacis with headlights & glowing incisions + rear twin whips + low-profile faceted octagonal cannon turret)

Run via:
  "C:\Program Files\Blender Foundation\Blender 5.0\blender.exe" --background --python tools/build_crawler_tower_ironworks.py -- --render-previews
"""

import math
import os
import sys
import bpy
from mathutils import Vector, Matrix, Euler

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from ll_blender_kit import (
    PartBuilder, PREVIEW_DIR, clear_scene, create_ironworks_materials,
    export_glb_and_blend, render_closeup_preview,
)

ARGV = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
RENDER_PREVIEWS = "--render-previews" in ARGV

CRAWLER_SCALE = 0.25


def _make_root(name: str):
    r = bpy.data.objects.new(name, None)
    bpy.context.scene.collection.objects.link(r)
    return r


# =============================================================================
# 1. VULCAN IRONWORKS SURVEILLANCE MONOLITH TOWER (01. TOWER)
# =============================================================================

def build_tower_ironworks(mats: dict):
    root = _make_root("TowerIronworksRoot")
    pb_b = PartBuilder("Mesh", mats)

    oct_rot = Euler((0, 0, math.pi / 8.0), "XYZ")
    oct_xf = oct_rot.to_matrix().to_4x4()

    # 1. Grounded octagonal fortress base drum (buried cleanly to z = -0.17)
    pb_b.add_cylinder("mat_dark_steel", Vector((0, 0, -0.04)), 0.78, 0.72, 0.26, segs=8, rot=oct_rot, smooth=False, uv_scale=0.75)
    pb_b.add_cylinder("mat_citadel_armor", Vector((0, 0, 0.22)), 0.68, 0.58, 0.34, segs=8, rot=oct_rot, smooth=False, uv_scale=0.8)

    # 2. Tall tapered sloped octagonal monolith spire (z = 0.36..1.42)
    pb_b.add_cylinder("mat_citadel_armor", Vector((0, 0, 0.89)), 0.58, 0.35, 1.06, segs=8, rot=oct_rot, smooth=False, uv_scale=0.85)
    # Upper waist collar ring between spire & observation head
    pb_b.add_cylinder("mat_dark_steel", Vector((0, 0, 1.41)), 0.39, 0.38, 0.10, segs=8, rot=oct_rot, smooth=False)
    pb_b.add_frustum_ring("mat_dome_frame", 1.375, 1.405, 0.33, 0.40, 0.33, 0.39, segs=8, xf=oct_xf, smooth=False)

    # 3. Four sweeping heavy armored triangular buttress legs at 45°, 135°, 225°, 315°
    for k in range(4):
        d_ang = k * (math.pi * 0.5) + math.pi * 0.25
        dxf = Euler((0, 0, d_ang), "XYZ").to_matrix().to_4x4()

        # Buried heavy dark-steel splayed foot pad (reaches R ~ 1.02, buried to z = -0.16)
        pb_b.add_box("mat_dark_steel", Vector((0.88, 0.0, -0.05)), Vector((0.36, 0.28, 0.22)), xf=dxf, bevel=0.014, segments=2)
        pb_b.add_box("mat_citadel_armor", Vector((0.92, 0.0, 0.06)), Vector((0.28, 0.22, 0.08)), xf=dxf, bevel=0.010, segments=2)

        # Sweeping sloped fortress buttress spine climbing from foot up to lower spire shoulder
        pb_b.add_tapered_prism(
            "mat_citadel_armor",
            Vector((0.46, 0.0, 0.46)), Vector((0.50, 0.0, 0.64)), 0.19, 0.14,
            Vector((0.94, 0.0, 0.03)), Vector((0.90, 0.0, 0.14)), 0.23, 0.17,
            Vector((0.0, 1.0, 0.0)), xf=dxf, bevel=0.014, segments=2, uv_scale=0.9,
        )
        # Stepped brushed-steel armor rib along buttress crest
        pb_b.add_strut("mat_dome_frame", Vector((0.52, 0.0, 0.58)), Vector((0.92, 0.0, 0.12)), 0.038, 0.032, segs=6, xf=dxf)
        # Side dark-steel reinforcement gussets flanking each buttress
        for sy in (-0.115, 0.115):
            pb_b.add_box("mat_dark_steel", Vector((0.72, sy, 0.18)), Vector((0.32, 0.045, 0.26)),
                         xf=dxf, rot=Euler((0, math.radians(38), 0), "XYZ"), bevel=0.006)

        # Raised diagonal corner armor ridge climbing all the way up the monolith spire
        pb_b.add_strut("mat_dark_steel", Vector((0.54, 0.0, 0.52)), Vector((0.35, 0.0, 1.40)), 0.052, 0.036, segs=6, xf=dxf)
        pb_b.add_strut("mat_citadel_armor", Vector((0.56, 0.0, 0.54)), Vector((0.36, 0.0, 1.38)), 0.032, 0.024, segs=6, xf=dxf)

    # 4. Cardinal faces (0°, 90°, 180°, 270°): lower arched glowing bay + tall vertical recessed spire energy channels
    for k in range(4):
        ang = k * (math.pi * 0.5)
        xf = Euler((0, 0, ang), "XYZ").to_matrix().to_4x4()

        # Lower recessed glowing bay window between buttress legs (z = 0.08..0.38)
        pb_b.add_box("mat_dark_steel", Vector((0.59, 0.0, 0.22)), Vector((0.09, 0.26, 0.27)),
                     xf=xf, rot=Euler((0, math.radians(-10), 0), "XYZ"), bevel=0.010, segments=2)
        pb_b.add_box("mat_3_emissive", Vector((0.632, 0.0, 0.22)), Vector((0.024, 0.17, 0.18)),
                     xf=xf, rot=Euler((0, math.radians(-10), 0), "XYZ"))
        pb_b.add_box("mat_accent_team", Vector((0.618, 0.0, 0.35)), Vector((0.05, 0.20, 0.03)),
                     xf=xf, rot=Euler((0, math.radians(-10), 0), "XYZ"))

        # Tall vertical recessed glowing viewport slit climbing the sloped spire (z = 0.52..1.32)
        spire_pitch = math.radians(-12.2)
        pb_b.add_box("mat_dark_steel", Vector((0.445, 0.0, 0.92)), Vector((0.075, 0.18, 0.78)),
                     xf=xf, rot=Euler((0, spire_pitch, 0), "XYZ"), bevel=0.010, segments=2)
        pb_b.add_box("mat_3_emissive", Vector((0.480, 0.0, 0.92)), Vector((0.024, 0.095, 0.68)),
                     xf=xf, rot=Euler((0, spire_pitch, 0), "XYZ"))
        for sy in (-0.072, 0.072):
            pb_b.add_box("mat_dome_frame", Vector((0.478, sy, 0.92)), Vector((0.032, 0.024, 0.74)),
                         xf=xf, rot=Euler((0, spire_pitch, 0), "XYZ"), bevel=0.004)

    # 5. Armored Observation / Sensor Head Block (z = 1.44..1.90)
    pb_b.add_cylinder("mat_citadel_armor", Vector((0, 0, 1.66)), 0.36, 0.31, 0.44, segs=8, rot=oct_rot, smooth=False, uv_scale=0.9)
    # Recessed horizontal mid-belt + vertical glowing sensor slits on head faces
    pb_b.add_cylinder("mat_dark_steel", Vector((0, 0, 1.66)), 0.345, 0.335, 0.10, segs=8, rot=oct_rot, smooth=False)
    for k in range(4):
        ang = k * (math.pi * 0.5)
        xf = Euler((0, 0, ang), "XYZ").to_matrix().to_4x4()
        pb_b.add_box("mat_dark_steel", Vector((0.325, 0.0, 1.75)), Vector((0.06, 0.15, 0.12)), xf=xf, bevel=0.006)
        pb_b.add_box("mat_3_emissive", Vector((0.352, 0.0, 1.75)), Vector((0.018, 0.09, 0.06)), xf=xf)
        pb_b.add_box("mat_3_emissive", Vector((0.342, 0.0, 1.56)), Vector((0.018, 0.10, 0.026)), xf=xf)

    # Asymmetrical industrial ECM & directional sensor pods mounted to sides of observation head (matches concept art!)
    # Left (-X): Curved armored ECM reflector wing on yoke bracket
    pb_b.add_strut("mat_dark_steel", Vector((-0.28, 0.0, 1.64)), Vector((-0.46, 0.0, 1.64)), 0.045, 0.038, segs=8)
    pb_b.add_box("mat_citadel_armor", Vector((-0.51, 0.0, 1.64)), Vector((0.08, 0.28, 0.24)),
                 rot=Euler((0, math.radians(-16), 0), "XYZ"), bevel=0.014, segments=2)
    pb_b.add_box("mat_dome_frame", Vector((-0.545, 0.0, 1.64)), Vector((0.025, 0.22, 0.18)),
                 rot=Euler((0, math.radians(-16), 0), "XYZ"), bevel=0.005)
    pb_b.add_box("mat_accent_team", Vector((-0.47, 0.0, 1.77)), Vector((0.06, 0.18, 0.03)), bevel=0.004)

    # Right (+X): Heavy beveled rectangular sensor array pod with brushed face plate
    pb_b.add_box("mat_dark_steel", Vector((0.40, 0.0, 1.61)), Vector((0.18, 0.24, 0.18)), bevel=0.012, segments=2)
    pb_b.add_box("mat_citadel_armor", Vector((0.46, 0.0, 1.62)), Vector((0.10, 0.30, 0.15)), bevel=0.012, segments=2)
    pb_b.add_box("mat_dome_frame", Vector((0.505, 0.0, 1.62)), Vector((0.028, 0.24, 0.10)), bevel=0.004)
    pb_b.add_box("mat_3_emissive", Vector((0.518, 0.0, 1.62)), Vector((0.012, 0.16, 0.022)))

    # Stepped beveled upper roof deck & turret ring collar (z = 1.86..1.95)
    pb_b.add_cylinder("mat_dark_steel", Vector((0, 0, 1.90)), 0.30, 0.24, 0.09, segs=8, rot=oct_rot, smooth=False)
    pb_b.add_torus("mat_3_emissive", Vector((0, 0, 1.92)), 0.245, 0.011, major_segs=24, minor_segs=6)

    pb_b.build_object(parent=root)

    # 6. Rotating Wide Curved Rectangular Phased-Array Radar Bar + Twin Comms Whips (AnimSpinner at z = 1.94, faces -Y -> Godot +Z)
    pb_s = PartBuilder("AnimSpinner", mats)

    # Heavy rotary turret neck + elevation yoke
    pb_s.add_cylinder("mat_dark_steel", Vector((0, 0, 0.06)), 0.19, 0.16, 0.12, segs=12, smooth=False)
    pb_s.add_box("mat_citadel_armor", Vector((0.0, 0.04, 0.17)), Vector((0.24, 0.26, 0.16)), bevel=0.014, segments=2)
    pb_s.add_box("mat_dark_steel", Vector((0.0, -0.06, 0.22)), Vector((0.20, 0.16, 0.14)), bevel=0.010)

    # Central faceted emitter pod at center of radar bar
    pitch_xf = Matrix.Translation(Vector((0.0, -0.05, 0.32))) @ Euler((math.radians(-10.0), 0.0, 0.0), "XYZ").to_matrix().to_4x4()
    pb_s.add_box("mat_citadel_armor", Vector((0.0, -0.01, 0.0)), Vector((0.22, 0.15, 0.24)), xf=pitch_xf, bevel=0.014, segments=2)
    pb_s.add_box("mat_dome_frame", Vector((0.0, -0.088, 0.0)), Vector((0.15, 0.025, 0.17)), xf=pitch_xf, bevel=0.005)
    pb_s.add_box("mat_3_emissive", Vector((0.0, -0.102, 0.0)), Vector((0.09, 0.014, 0.035)), xf=pitch_xf)

    # Left & Right curved/angled gridded phased-array radar bar wings (exact concept art silhouette!)
    for side in (-1.0, 1.0):
        wing_yaw = math.radians(side * 12.0)  # Slight swept-back dihedral curve
        wxf = pitch_xf @ Matrix.Translation(Vector((side * 0.31, 0.02, 0.0))) @ Euler((0.0, 0.0, wing_yaw), "XYZ").to_matrix().to_4x4()

        # Armored outer backing housing & thick rim frame
        pb_s.add_box("mat_dark_steel", Vector((0.0, 0.025, 0.0)), Vector((0.46, 0.065, 0.28)), xf=wxf, bevel=0.012, segments=2)
        pb_s.add_box("mat_citadel_armor", Vector((0.0, 0.055, 0.0)), Vector((0.42, 0.04, 0.23)), xf=wxf, bevel=0.010, segments=2)
        # Recessed brushed-steel phased-array reflector surface
        pb_s.add_box("mat_dome_frame", Vector((0.0, -0.012, 0.0)), Vector((0.42, 0.018, 0.24)), xf=wxf, bevel=0.004)

        # Crisp raised horizontal & vertical metal grid ribs across the phased-array face
        for gz in (-0.075, 0.0, 0.075):
            pb_s.add_box("mat_dark_steel", Vector((0.0, -0.024, gz)), Vector((0.43, 0.016, 0.014)), xf=wxf)
        for gx in (-0.15, -0.05, 0.05, 0.15):
            pb_s.add_box("mat_dark_steel", Vector((gx, -0.024, 0.0)), Vector((0.014, 0.016, 0.25)), xf=wxf)

        # Outer wing cap trim + subtle team accent stripe on back
        pb_s.add_box("mat_accent_team", Vector((0.0, 0.078, 0.0)), Vector((0.28, 0.018, 0.045)), xf=wxf)

    # Twin vertical comms whip antennas rising behind the radar bar (+Y rear)
    pb_s.add_strut("mat_dome_frame", Vector((-0.07, 0.14, 0.16)), Vector((-0.07, 0.14, 0.78)), 0.014, 0.007, segs=8)
    pb_s.add_dome("mat_3_emissive", Vector((-0.07, 0.14, 0.79)), 0.025, z_scale=1.2, segs=10, rings=5, lat_min=-math.pi * 0.5)
    pb_s.add_strut("mat_dome_frame", Vector((0.05, 0.15, 0.16)), Vector((0.05, 0.15, 0.62)), 0.012, 0.006, segs=8)
    pb_s.add_cylinder("mat_dark_steel", Vector((0.05, 0.15, 0.62)), 0.014, 0.014, 0.03, segs=8)

    pb_s.build_object(parent=root, location=Vector((0.0, 0.0, 1.94)))
    return root


# =============================================================================
# 2. VULCAN IRONWORKS QUAD-TRACK ARMORED TANK CRAWLER (03. CRAWLER, 0.25x scale)
# =============================================================================

def _add_track_pod(pb: PartBuilder, side_x: float, end_y: float):
    """Builds one heavy sloped armored quad-track caterpillar pod at (side_x, end_y)."""
    # side_x: -0.66 (left) or +0.66 (right)
    # end_y:  -0.46 (front, -Y) or +0.46 (rear, +Y)
    # Outer end slopes upward toward the outer tip (-Y for front, +Y for rear) like Halo Scorpion / concept art!
    is_front = end_y < 0.0
    dir_y = -1.0 if is_front else 1.0  # Direction toward outer tip of vehicle
    out_x = 1.0 if side_x > 0.0 else -1.0

    # Local pod transform: pod center at (side_x, end_y, 0.0), local +Y points toward outer tip!
    pod_rot_z = math.pi if is_front else 0.0
    xf = Matrix.Translation(Vector((side_x, end_y, 0.0))) @ Euler((0.0, 0.0, pod_rot_z), "XYZ").to_matrix().to_4x4()
    # Note: in pod local space, +Y is outer tip, -Y is inner (toward chassis waist).
    # Wait: rotation by pi around Z flips X too, so let's handle outer side explicitly without flipping X!
    xf = Matrix.Translation(Vector((side_x, end_y, 0.0)))

    # Key profile points in (y_off, z) along the track loop (y_off * dir_y goes toward outer tip):
    # Inner bottom ground wheel:  y = -0.22 * dir_y, z = 0.09
    # Mid bottom ground wheel:    y = +0.02 * dir_y, z = 0.09
    # Outer bottom ground wheel:  y = +0.24 * dir_y, z = 0.11
    # Raised outer drive sprocket:y = +0.34 * dir_y, z = 0.25
    # Raised inner idler sprocket:y = -0.26 * dir_y, z = 0.29

    # 1. Core dark-steel caterpillar track volume (buried to z = -0.04 so it anchors cleanly on lunar slopes)
    pb.add_box("mat_dark_steel", Vector((0.0, 0.02 * dir_y, 0.13)), Vector((0.28, 0.56, 0.32)), xf=xf, bevel=0.032, segments=2)
    # Sloped outer nose wedge of track belt
    pb.add_box("mat_dark_steel", Vector((0.0, 0.28 * dir_y, 0.19)), Vector((0.28, 0.22, 0.22)),
               xf=xf, rot=Euler((dir_y * math.radians(-32.0), 0.0, 0.0), "XYZ"), bevel=0.024, segments=2)
    # Sloped inner high sprocket wedge
    pb.add_box("mat_dark_steel", Vector((0.0, -0.22 * dir_y, 0.21)), Vector((0.28, 0.20, 0.24)),
               xf=xf, rot=Euler((dir_y * math.radians(22.0), 0.0, 0.0), "XYZ"), bevel=0.022, segments=2)

    # 2. Raised ribbed tread grouser cleats marching across the top, front ramp, and rear ramp!
    # Top run cleats (7 cleats)
    for ti in range(7):
        ty = (-0.24 + ti * 0.095) * dir_y
        tz = 0.305 - ti * 0.004
        pb.add_box("mat_dome_frame", Vector((0.0, ty, tz)), Vector((0.295, 0.042, 0.028)), xf=xf, bevel=0.005)
    # Outer sloped nose cleats (4 cleats)
    for ti in range(4):
        frac = ti / 3.0
        ty = (0.33 + frac * 0.07) * dir_y
        tz = 0.25 - frac * 0.15
        pb.add_box("mat_dome_frame", Vector((0.0, ty, tz)), Vector((0.295, 0.032, 0.040)),
                   xf=xf, rot=Euler((dir_y * math.radians(-28.0), 0.0, 0.0), "XYZ"), bevel=0.004)
    # Inner sloped rear cleats (3 cleats)
    for ti in range(3):
        frac = ti / 2.0
        ty = (-0.29 - frac * 0.04) * dir_y
        tz = 0.26 - frac * 0.14
        pb.add_box("mat_dome_frame", Vector((0.0, ty, tz)), Vector((0.295, 0.030, 0.038)),
                   xf=xf, rot=Euler((dir_y * math.radians(20.0), 0.0, 0.0), "XYZ"), bevel=0.004)

    # 3. Exposed outer roadwheels + drive sprocket drums + side armored hub plate
    wheel_specs = [
        (-0.22 * dir_y, 0.11, 0.088),
        (0.01 * dir_y,  0.11, 0.088),
        (0.22 * dir_y,  0.12, 0.082),
        (0.30 * dir_y,  0.22, 0.075),
        (-0.22 * dir_y, 0.24, 0.080),
    ]
    for wy, wz, wr in wheel_specs:
        pb.add_cylinder("mat_dark_steel", Vector((out_x * 0.125, wy, wz)), wr, wr, 0.06, segs=12,
                        xf=xf, rot=Euler((0.0, math.pi * 0.5, 0.0), "XYZ"), smooth=False)
        pb.add_cylinder("mat_dome_frame", Vector((out_x * 0.152, wy, wz)), wr * 0.45, wr * 0.45, 0.028, segs=10,
                        xf=xf, rot=Euler((0.0, math.pi * 0.5, 0.0), "XYZ"), smooth=False)

    # 4. Armored inner-side fender fairing & heavy cylindrical suspension axle into hull
    pb.add_box("mat_citadel_armor", Vector((-out_x * 0.12, 0.02 * dir_y, 0.24)), Vector((0.10, 0.48, 0.17)), xf=xf, bevel=0.014, segments=2)
    pb.add_box("mat_accent_team", Vector((out_x * 0.142, 0.02 * dir_y, 0.255)), Vector((0.022, 0.22, 0.036)), xf=xf)
    pb.add_cylinder("mat_dark_steel", Vector((-out_x * 0.22, 0.0, 0.22)), 0.085, 0.085, 0.28, segs=12,
                    xf=xf, rot=Euler((0.0, math.pi * 0.5, 0.0), "XYZ"), smooth=False)


def build_crawler_ironworks(mats: dict):
    root = _make_root("CrawlerIronworksRoot")
    pb_b = PartBuilder("Mesh", mats)

    # 1. Four independent heavy armored quad-track pods (FL, FR, RL, RR)
    for sx in (-0.64, 0.64):
        for ey in (-0.48, 0.46):
            _add_track_pod(pb_b, sx, ey)

    # 2. Low-slung faceted brutalist armored tank hull (faces -Y -> Godot +Z)
    # Lower armored belly pan
    pb_b.add_box("mat_dark_steel", Vector((0.0, 0.0, 0.22)), Vector((0.88, 1.24, 0.18)), bevel=0.024, segments=2)
    # Main upper faceted armored chassis deck
    pb_b.add_box("mat_citadel_armor", Vector((0.0, 0.04, 0.37)), Vector((0.94, 1.18, 0.22)), bevel=0.035, segments=2, uv_scale=0.9)

    # Sloped angular front glacis plate (-Y nose, matches concept art!)
    pb_b.add_tapered_prism(
        "mat_citadel_armor",
        Vector((0.0, -0.34, 0.48)), Vector((0.0, -0.34, 0.24)), 0.86, 0.88,
        Vector((0.0, -0.82, 0.32)), Vector((0.0, -0.80, 0.18)), 0.62, 0.66,
        Vector((1.0, 0.0, 0.0)), bevel=0.022, segments=2, uv_scale=0.95,
    )
    # Central recessed front glacis intake louver vent
    pb_b.add_box("mat_dark_steel", Vector((0.0, -0.60, 0.41)), Vector((0.28, 0.24, 0.07)),
                 rot=Euler((math.radians(19.0), 0.0, 0.0), "XYZ"), bevel=0.008)
    for gi in range(3):
        pb_b.add_box("mat_dome_frame", Vector((0.0, -0.53 - gi * 0.065, 0.445 - gi * 0.022)), Vector((0.23, 0.028, 0.022)),
                     rot=Euler((math.radians(19.0), 0.0, 0.0), "XYZ"))

    # Twin recessed front armored headlights with glowing optics (-Y nose bumper)
    pb_b.add_box("mat_dark_steel", Vector((0.0, -0.80, 0.24)), Vector((0.60, 0.10, 0.11)), bevel=0.012)
    for sx in (-0.21, 0.21):
        pb_b.add_box("mat_dark_steel", Vector((sx, -0.84, 0.24)), Vector((0.14, 0.05, 0.07)), bevel=0.006)
        pb_b.add_box("mat_3_emissive", Vector((sx, -0.865, 0.24)), Vector((0.095, 0.018, 0.036)))

    # Glowing incised energy trim strips on left & right front glacis cheeks (matching concept art!)
    for sx in (-1.0, 1.0):
        pb_b.add_box("mat_3_emissive", Vector((sx * 0.32, -0.56, 0.415)), Vector((0.035, 0.28, 0.022)),
                     rot=Euler((math.radians(19.0), 0.0, sx * math.radians(-16.0)), "XYZ"))
        pb_b.add_box("mat_accent_team", Vector((sx * 0.45, 0.04, 0.44)), Vector((0.05, 0.56, 0.045)), bevel=0.005)

    # Raised rear armored engine deck (+Y) with cooling louvers, rear taillight bar, & twin comms whip antennas
    pb_b.add_box("mat_citadel_armor", Vector((0.0, 0.48, 0.44)), Vector((0.80, 0.44, 0.18)), bevel=0.024, segments=2)
    pb_b.add_box("mat_dark_steel", Vector((0.0, 0.69, 0.37)), Vector((0.62, 0.08, 0.16)), bevel=0.010)
    pb_b.add_box("mat_3_emissive", Vector((0.0, 0.732, 0.38)), Vector((0.42, 0.018, 0.038)))
    for sx in (-0.24, 0.24):
        pb_b.add_box("mat_dark_steel", Vector((sx, 0.52, 0.53)), Vector((0.20, 0.24, 0.035)), bevel=0.005)
        pb_b.add_strut("mat_dome_frame", Vector((sx * 1.18, 0.58, 0.52)), Vector((sx * 1.24, 0.62, 1.04)), 0.014, 0.007, segs=6)

    # Turret ring collar deck (z = 0.48..0.58)
    pb_b.add_cylinder("mat_dark_steel", Vector((0.0, 0.04, 0.52)), 0.41, 0.38, 0.10, segs=12, smooth=False)

    body_obj = pb_b.build_object(parent=root)
    body_obj.data.transform(Matrix.Scale(CRAWLER_SCALE, 4))

    # 3. Low-Profile Faceted Octagonal Tank Turret + Coaxial Main Cannon (AnimSpinner at z = 0.56 * CRAWLER_SCALE, faces -Y -> Godot +Z)
    pb_s = PartBuilder("AnimSpinner", mats)
    oct_rot = Euler((0, 0, math.pi / 8.0), "XYZ")

    # Main sloped octagonal turret body
    pb_s.add_cylinder("mat_citadel_armor", Vector((0.0, 0.02, 0.11)), 0.42, 0.27, 0.22, segs=8, rot=oct_rot, smooth=False, uv_scale=1.0)
    pb_s.add_cylinder("mat_dark_steel", Vector((0.0, 0.02, 0.225)), 0.25, 0.21, 0.045, segs=8, rot=oct_rot, smooth=False)

    # Rear bustle ammo rack + side glowing visor slits & team accent cheek plates
    pb_s.add_box("mat_citadel_armor", Vector((0.0, 0.26, 0.11)), Vector((0.40, 0.24, 0.15)), bevel=0.016, segments=2)
    pb_s.add_box("mat_dark_steel", Vector((0.0, 0.37, 0.11)), Vector((0.30, 0.05, 0.10)), bevel=0.006)
    for sx in (-1.0, 1.0):
        pb_s.add_box("mat_dark_steel", Vector((sx * 0.34, -0.04, 0.11)), Vector((0.06, 0.22, 0.09)),
                     rot=Euler((0.0, 0.0, sx * math.radians(18.0)), "XYZ"), bevel=0.006)
        pb_s.add_box("mat_3_emissive", Vector((sx * 0.365, -0.05, 0.11)), Vector((0.022, 0.14, 0.032)),
                     rot=Euler((0.0, 0.0, sx * math.radians(18.0)), "XYZ"))
        pb_s.add_box("mat_accent_team", Vector((sx * 0.24, 0.16, 0.18)), Vector((0.05, 0.16, 0.032)), bevel=0.004)

    # Commander cupola hatch & optic periscope on roof
    pb_s.add_cylinder("mat_citadel_armor", Vector((-0.09, 0.06, 0.255)), 0.10, 0.085, 0.055, segs=8, smooth=False)
    pb_s.add_box("mat_dome_frame", Vector((0.10, -0.02, 0.255)), Vector((0.09, 0.11, 0.055)), bevel=0.006)
    pb_s.add_box("mat_3_emissive", Vector((0.10, -0.075, 0.255)), Vector((0.055, 0.016, 0.028)))

    # Armored front gun mantlet & heavy main cannon barrel extending along -Y (Godot +Z)
    pb_s.add_box("mat_dark_steel", Vector((0.0, -0.34, 0.115)), Vector((0.24, 0.22, 0.14)), bevel=0.014, segments=2)
    pb_s.add_box("mat_citadel_armor", Vector((0.0, -0.44, 0.12)), Vector((0.14, 0.20, 0.11)), bevel=0.010, segments=2)
    # Tapered cannon barrel + fume extractor sleeve + slotted muzzle brake
    pb_s.add_strut("mat_dark_steel", Vector((0.0, -0.46, 0.12)), Vector((0.0, -0.94, 0.145)), 0.044, 0.032, segs=12)
    pb_s.add_strut("mat_dome_frame", Vector((0.0, -0.58, 0.126)), Vector((0.0, -0.74, 0.135)), 0.052, 0.048, segs=12)
    pb_s.add_strut("mat_citadel_armor", Vector((0.0, -0.91, 0.143)), Vector((0.0, -1.00, 0.148)), 0.046, 0.044, segs=10)
    pb_s.add_box("mat_3_emissive", Vector((0.0, -0.955, 0.146)), Vector((0.095, 0.026, 0.026)))

    spin_obj = pb_s.build_object(parent=root, location=Vector((0.0, 0.04 * CRAWLER_SCALE, 0.56 * CRAWLER_SCALE)))
    spin_obj.data.transform(Matrix.Scale(CRAWLER_SCALE, 4))
    return root


# =============================================================================
# MAIN EXPORT & OPTIONAL CYCLES PREVIEW
# =============================================================================

def main():
    assets = [
        ("tower_ironworks",   build_tower_ironworks,   Vector((2.75, -3.55, 2.35)), Vector((0.0, 0.0, 1.15))),
        ("crawler_ironworks", build_crawler_ironworks, Vector((2.35, -2.85, 1.85)) * CRAWLER_SCALE, Vector((0.0, 0.0, 0.42 * CRAWLER_SCALE))),
    ]
    for stem, builder, cloc, tgt in assets:
        clear_scene()
        mats = create_ironworks_materials()
        builder(mats)
        export_glb_and_blend(stem)
        if RENDER_PREVIEWS:
            out_png = os.path.join(PREVIEW_DIR, f"{stem}_preview.png")
            render_closeup_preview(stem, builder, True, out_png, cam_loc=cloc, target=tgt, res_x=640, res_y=640, samples=24)


if __name__ == "__main__":
    main()
