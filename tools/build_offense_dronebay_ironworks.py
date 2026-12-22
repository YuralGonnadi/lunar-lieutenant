"""
Hub 2 (Vulcan Ironworks) Hero Offense & Repair Station (Drone Bay) Package:
  1. assets/models/cannon_ironworks.{blend,glb}    (06. OFFENSE / LAUNCHER: octagonal sloped-window bastion + 360° quad-barrel artillery turret)
  2. assets/models/drone_bay_ironworks.{blend,glb} (07. REPAIR STATION: armored repair pad, twin sloped ramps, glowing ring, 4 articulated gantry cranes + hovering repair drone)

Run via:
  "C:\Program Files\Blender Foundation\Blender 5.0\blender.exe" --background --python tools/build_offense_dronebay_ironworks.py -- --render-previews
"""

import math
import os
import sys
import bpy
from mathutils import Vector, Matrix, Euler

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from ll_blender_kit import (
    PartBuilder, PREVIEW_DIR, _make_pbr, clear_scene,
    create_ironworks_materials, export_glb_and_blend, render_closeup_preview,
)

ARGV = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
RENDER_PREVIEWS = "--render-previews" in ARGV


def _make_root(name: str):
    r = bpy.data.objects.new(name, None)
    bpy.context.scene.collection.objects.link(r)
    return r


def _ensure_extra_mats(mats: dict) -> dict:
    mats = dict(mats)
    if "mat_dome_glass" not in mats:
        mats["mat_dome_glass"] = _make_pbr(
            "mat_dome_glass", (0.20, 0.12, 0.28), 0.15, 0.18,
            emission_col=(0.64, 0.26, 1.0), emission_strength=0.95,
            coat_weight=0.95, coat_rough=0.05,
        )
    if "mat_catwalk_gold" not in mats:
        mats["mat_catwalk_gold"] = _make_pbr(
            "mat_catwalk_gold", (0.74, 0.56, 0.18), 0.52, 0.38,
        )
    return mats


# =============================================================================
# 1. IRONWORKS OFFENSE / QUAD-BARREL LAUNCHER (cannon_ironworks)
# =============================================================================

def build_offense_ironworks(mats: dict):
    mats = _ensure_extra_mats(mats)
    root = _make_root("OffenseIronworksRoot")
    pb_b = PartBuilder("Mesh", mats)

    # 1. Heavy buried octagonal foundation & sloped charcoal bastion plinth (R ~ 1.08, z = -0.17..0.40)
    oct_rot = Euler((0, 0, math.pi / 8.0), "XYZ")
    oct_xf = oct_rot.to_matrix().to_4x4()

    # Buried dark steel skirt so unit never floats on steep crater rims
    pb_b.add_cylinder("mat_dark_steel", Vector((0, 0, -0.055)), 1.12, 1.07, 0.23, segs=8, rot=oct_rot, smooth=False, uv_scale=0.65)
    # Main sloped octagonal bastion body (broad flare matching concept art)
    pb_b.add_cylinder("mat_citadel_armor", Vector((0, 0, 0.185)), 1.05, 0.72, 0.36, segs=8, rot=oct_rot, smooth=False, uv_scale=0.72)
    # Crisp upper octagonal deck cap & brushed perimeter trim ring
    pb_b.add_cylinder("mat_citadel_armor", Vector((0, 0, 0.375)), 0.74, 0.69, 0.06, segs=8, rot=oct_rot, smooth=False, uv_scale=0.75)
    pb_b.add_frustum_ring("mat_dome_frame", 0.355, 0.395, 0.62, 0.73, 0.61, 0.71, segs=8, xf=oct_xf, smooth=False)

    # 8 flared heavy radial corner buttresses + 8 recessed sloped glowing armor bays between them
    for k in range(8):
        # Corner buttress sits on each octagon vertex (ang = k * 45 + 22.5 deg)
        c_ang = k * (math.pi * 0.25) + (math.pi / 8.0)
        cxf = Euler((0, 0, c_ang), "XYZ").to_matrix().to_4x4()

        # Buried corner anchor foot + bolted bracket
        pb_b.add_box("mat_dark_steel", Vector((1.05, 0.0, -0.04)), Vector((0.24, 0.22, 0.22)), xf=cxf, bevel=0.014, segments=2)
        pb_b.add_box("mat_dome_frame", Vector((1.03, 0.0, 0.08)), Vector((0.14, 0.14, 0.04)), xf=cxf, bevel=0.005)
        # Flared sloped trapezoidal corner rib
        pb_b.add_tapered_prism(
            "mat_citadel_armor",
            Vector((0.66, 0.0, 0.22)), Vector((0.68, 0.0, 0.40)), 0.18, 0.13,
            Vector((1.08, 0.0, 0.01)), Vector((1.00, 0.0, 0.19)), 0.22, 0.15,
            Vector((0.0, 1.0, 0.0)), xf=cxf, bevel=0.014, segments=2, uv_scale=0.80,
        )
        # Brushed steel spine bar riding flush along the buttress ridge
        pb_b.add_box("mat_dome_frame", Vector((0.86, 0.0, 0.278)), Vector((0.28, 0.042, 0.034)),
                     xf=cxf, rot=Euler((0, math.radians(27), 0), "XYZ"), bevel=0.005)
        pb_b.add_cylinder("mat_dome_frame", Vector((0.72, 0.0, 0.39)), 0.018, 0.018, 0.028, segs=6, xf=cxf)

        # Flat octagonal face bay (ang = k * 45 deg): recessed glowing frosted window panel OR conduit intake
        f_ang = k * (math.pi * 0.25)
        fxf = Euler((0, 0, f_ang), "XYZ").to_matrix().to_4x4()
        slope_rot = Euler((0, math.radians(-42), 0), "XYZ")

        if k == 2:
            # Rear (+Y) power conduit intake bay with horizontal louvers & conduit socket
            pb_b.add_box("mat_citadel_armor", Vector((0.92, 0.0, 0.14)), Vector((0.28, 0.40, 0.30)), xf=fxf, bevel=0.016, segments=2)
            pb_b.add_box("mat_dark_steel", Vector((0.98, 0.0, 0.13)), Vector((0.18, 0.30, 0.22)), xf=fxf, bevel=0.010)
            pb_b.add_cylinder("mat_dome_frame", Vector((1.05, 0.0, 0.13)), 0.095, 0.088, 0.07, segs=18,
                              xf=fxf, rot=Euler((0, math.pi * 0.5, 0), "XYZ"), smooth=False)
            pb_b.add_cylinder("mat_3_emissive", Vector((1.07, 0.0, 0.13)), 0.064, 0.064, 0.028, segs=16,
                              xf=fxf, rot=Euler((0, math.pi * 0.5, 0), "XYZ"))
            pb_b.add_box("mat_accent_team", Vector((0.92, 0.0, 0.28)), Vector((0.14, 0.24, 0.032)), xf=fxf, bevel=0.004)
        elif k == 6:
            # Front (-Y) heavy armored inspection hatch with horizontal glowing visor slit (matches concept art front face!)
            pb_b.add_box("mat_dark_steel", Vector((0.83, 0.0, 0.19)), Vector((0.14, 0.38, 0.28)), xf=fxf, rot=slope_rot, bevel=0.010)
            pb_b.add_box("mat_dome_frame", Vector((0.86, 0.0, 0.20)), Vector((0.08, 0.34, 0.24)), xf=fxf, rot=slope_rot, bevel=0.006)
            pb_b.add_box("mat_dome_glass", Vector((0.88, 0.0, 0.22)), Vector((0.045, 0.26, 0.11)), xf=fxf, rot=slope_rot, bevel=0.004)
            pb_b.add_box("mat_3_emissive", Vector((0.865, 0.0, 0.22)), Vector((0.025, 0.22, 0.065)), xf=fxf, rot=slope_rot)
            # Lower stepped steel blast apron lip
            pb_b.add_box("mat_citadel_armor", Vector((0.96, 0.0, 0.045)), Vector((0.16, 0.36, 0.10)), xf=fxf, bevel=0.008)
        else:
            # 6 signature sloped recessed glowing trapezoidal power windows (matches concept art!)
            pb_b.add_box("mat_dark_steel", Vector((0.81, 0.0, 0.195)), Vector((0.12, 0.34, 0.30)), xf=fxf, rot=slope_rot, bevel=0.010)
            pb_b.add_box("mat_dome_frame", Vector((0.84, 0.0, 0.20)), Vector((0.065, 0.30, 0.26)), xf=fxf, rot=slope_rot, bevel=0.005)
            pb_b.add_box("mat_dome_glass", Vector((0.862, 0.0, 0.205)), Vector((0.036, 0.22, 0.19)), xf=fxf, rot=slope_rot, bevel=0.004)
            pb_b.add_box("mat_3_emissive", Vector((0.848, 0.0, 0.205)), Vector((0.022, 0.16, 0.14)), xf=fxf, rot=slope_rot)
            # Small armored sill bar at base of each window
            pb_b.add_box("mat_dark_steel", Vector((0.96, 0.0, 0.055)), Vector((0.12, 0.28, 0.07)), xf=fxf, bevel=0.006)

    # 2. Recessed circular heavy slewing turret bearing raceway (z = 0.38..0.45)
    pb_b.add_cylinder("mat_dark_steel", Vector((0, 0, 0.405)), 0.62, 0.59, 0.07, segs=32, uv_scale=0.8)
    pb_b.add_frustum_ring("mat_citadel_armor", 0.39, 0.455, 0.51, 0.60, 0.50, 0.57, segs=32, uv_scale=0.85)
    pb_b.add_frustum_ring("mat_dome_frame", 0.435, 0.462, 0.495, 0.545, 0.495, 0.535, segs=32, uv_scale=0.9)
    for k in range(24):
        ang = 2.0 * math.pi * k / 24.0
        txf = Euler((0, 0, ang), "XYZ").to_matrix().to_4x4()
        pb_b.add_box("mat_dark_steel", Vector((0.49, 0.0, 0.442)), Vector((0.038, 0.044, 0.032)), xf=txf, bevel=0.003)
    pb_b.add_torus("mat_3_emissive", Vector((0, 0, 0.445)), 0.465, 0.011, major_segs=32, minor_segs=6)

    pb_b.build_object(parent=root)

    # 3. Full 360-degree Swiveling Heavy Quad-Barrel Launcher Turret (AnimTurret at z = 0.44, faces -Y -> Godot +Z)
    pb_t = PartBuilder("AnimTurret", mats)

    # Turret slewing base deck plate (sits cleanly inside bearing collar at local z = 0.0..0.06)
    pb_t.add_cylinder("mat_dark_steel", Vector((0, 0, 0.03)), 0.47, 0.46, 0.07, segs=28, uv_scale=0.85)
    pb_t.add_cylinder("mat_citadel_armor", Vector((0, 0, 0.075)), 0.44, 0.41, 0.05, segs=16, smooth=False, uv_scale=0.85)

    # Twin heavy angular sloped trunnion cheek stanchions flanking the breech & barrel yoke
    for side in (-1.0, 1.0):
        # Main sloped armored trunnion cheek (thick fortress slab tapering gracefully toward top pivot)
        pb_t.add_tapered_prism(
            "mat_citadel_armor",
            Vector((side * 0.285, -0.18, 0.06)), Vector((side * 0.285, 0.34, 0.06)), 0.16, 0.16,
            Vector((side * 0.275, -0.02, 0.56)), Vector((side * 0.275, 0.34, 0.54)), 0.125, 0.125,
            Vector((1.0, 0.0, 0.0)), bevel=0.014, segments=2, uv_scale=0.85,
        )
        # Outer diagonal reinforcement rib & brushed steel upper bevel rail
        pb_t.add_box("mat_dark_steel", Vector((side * 0.362, 0.09, 0.24)), Vector((0.048, 0.36, 0.22)),
                     rot=Euler((math.radians(14), 0, 0), "XYZ"), bevel=0.008)
        pb_t.add_box("mat_dome_frame", Vector((side * 0.28, 0.16, 0.555)), Vector((0.085, 0.34, 0.036)), bevel=0.006)
        # Circular machined side trunnion pivot hub + bolted flange
        pb_t.add_cylinder("mat_dome_frame", Vector((side * 0.355, 0.08, 0.38)), 0.105, 0.092, 0.06, segs=18,
                          rot=Euler((0, math.pi * 0.5, 0), "XYZ"), smooth=False)
        pb_t.add_cylinder("mat_dark_steel", Vector((side * 0.382, 0.08, 0.38)), 0.056, 0.056, 0.036, segs=12,
                          rot=Euler((0, math.pi * 0.5, 0), "XYZ"), smooth=False)
        # Team identification stripe along outer cheek armor
        pb_t.add_box("mat_accent_team", Vector((side * 0.384, 0.11, 0.25)), Vector((0.018, 0.22, 0.046)), bevel=0.003)
        # Hydraulic elevation actuator strut connecting turret deck to rear underside of cradle
        pb_t.add_strut("mat_dark_steel", Vector((side * 0.165, -0.24, 0.09)), Vector((side * 0.165, -0.14, 0.28)), 0.036, 0.034, segs=10)
        pb_t.add_strut("mat_dome_frame", Vector((side * 0.165, -0.14, 0.28)), Vector((side * 0.165, -0.08, 0.40)), 0.022, 0.022, segs=10)

    # Heavy Rear Breech Block & Counterweight Bustle (between cheeks, tilted slightly with elevation!)
    pitch_rad = math.radians(23.0)
    # Pivot centered at (0, 0.08, 0.38): Blender -Y pitched UP (+Z) is rotation around +X by -pitch_rad!
    # Check: rot_x(-a) @ (0, -1, 0) = (0, -cos(a), +sin(a)) -> forward -Y pitches UP +Z!
    gun_xf = Matrix.Translation(Vector((0.0, 0.08, 0.38))) @ Euler((-pitch_rad, 0.0, 0.0), "XYZ").to_matrix().to_4x4()

    # Main armored breech housing & stepped rear autoloader bustle
    pb_t.add_box("mat_citadel_armor", Vector((0.0, 0.14, 0.02)), Vector((0.40, 0.56, 0.38)), xf=gun_xf, bevel=0.022, segments=2, uv_scale=0.80)
    pb_t.add_box("mat_dark_steel", Vector((0.0, 0.34, 0.00)), Vector((0.36, 0.22, 0.30)), xf=gun_xf, bevel=0.016, segments=2)
    # Sloped upper armored hood & twin dorsal spine rails
    pb_t.add_box("mat_citadel_armor", Vector((0.0, 0.08, 0.215)), Vector((0.34, 0.46, 0.095)), xf=gun_xf, bevel=0.016, segments=2)
    for sx in (-0.115, 0.115):
        pb_t.add_box("mat_dome_frame", Vector((sx, 0.10, 0.27)), Vector((0.045, 0.42, 0.032)), xf=gun_xf, bevel=0.005)
        # Overhead hydraulic recoil feed conduits bridging from upper hood to barrel clamp (matches copper/steel bars in concept!)
        pb_t.add_strut("mat_catwalk_gold", Vector((sx, -0.06, 0.265)), Vector((sx, -0.34, 0.215)), 0.016, 0.016, segs=8, xf=gun_xf)
        pb_t.add_box("mat_dark_steel", Vector((sx, -0.18, 0.245)), Vector((0.042, 0.045, 0.042)), xf=gun_xf, bevel=0.004)
    # Rear glowing charge core status bar + armored cooling louvers on bustle back (+Y)
    pb_t.add_box("mat_3_emissive", Vector((0.0, 0.448, 0.04)), Vector((0.22, 0.022, 0.055)), xf=gun_xf)
    for lz in (-0.08, -0.02):
        pb_t.add_box("mat_dome_frame", Vector((0.0, 0.445, lz)), Vector((0.26, 0.026, 0.022)), xf=gun_xf, bevel=0.003)
    # Top laser rangefinder / ballistic targeting optic pod
    pb_t.add_box("mat_dark_steel", Vector((0.0, -0.06, 0.295)), Vector((0.14, 0.16, 0.08)), xf=gun_xf, bevel=0.008)
    pb_t.add_box("mat_3_emissive", Vector((0.0, -0.142, 0.295)), Vector((0.085, 0.018, 0.036)), xf=gun_xf)

    # Signature 2x2 Quad-Barrel Heavy Artillery Launcher Cluster (extending forward along -Y!)
    # Heavy ribbed octagonal/beveled barrel shroud & mid-barrel clamp collar gripping all 4 tubes
    pb_t.add_box("mat_dark_steel", Vector((0.0, -0.24, 0.01)), Vector((0.40, 0.28, 0.36)), xf=gun_xf, bevel=0.032, segments=2)
    pb_t.add_box("mat_citadel_armor", Vector((0.0, -0.38, 0.01)), Vector((0.39, 0.14, 0.37)), xf=gun_xf, bevel=0.038, segments=2)
    pb_t.add_box("mat_dome_frame", Vector((0.0, -0.46, 0.01)), Vector((0.405, 0.055, 0.385)), xf=gun_xf, bevel=0.024, segments=2)
    # Forward muzzle clamp ring collar locking the 4 barrels near the tips
    pb_t.add_box("mat_dark_steel", Vector((0.0, -0.78, 0.01)), Vector((0.365, 0.095, 0.355)), xf=gun_xf, bevel=0.032, segments=2)
    pb_t.add_box("mat_dome_frame", Vector((0.0, -0.78, 0.01)), Vector((0.378, 0.032, 0.368)), xf=gun_xf, bevel=0.016, segments=2)
    # Subtle glowing plasma accelerator strips tucked cleanly along left & right flanks of the barrel cradle
    for sx in (-0.198, 0.198):
        pb_t.add_box("mat_3_emissive", Vector((sx, -0.58, 0.01)), Vector((0.018, 0.28, 0.032)), xf=gun_xf)
        pb_t.add_box("mat_accent_team", Vector((sx, -0.38, 0.01)), Vector((0.022, 0.10, 0.08)), xf=gun_xf, bevel=0.004)

    # 4 heavy hollow-bored thick-walled cylindrical barrels in crisp 2x2 quad cluster!
    # Barrel axis runs along -Y -> rotate local +Z by +90 deg around X so +Z aligns with -Y!
    # Check: rot_x(+pi/2) @ (0, 0, 1) = (0, -1, 0) -> local +Z points forward along -Y!
    barrel_rot = Euler((math.pi * 0.5, 0.0, 0.0), "XYZ").to_matrix().to_4x4()
    quad_offsets = [
        (-0.096,  0.102),
        ( 0.096,  0.102),
        (-0.096, -0.088),
        ( 0.096, -0.088),
    ]
    for bx, bz in quad_offsets:
        b_xf = gun_xf @ Matrix.Translation(Vector((bx, -0.14, bz))) @ barrel_rot
        # Rear thick barrel sleeve (z=0.0..0.46 along -Y)
        pb_t.add_frustum_ring("mat_dark_steel", 0.0, 0.46, 0.056, 0.092, 0.056, 0.088, segs=20, xf=b_xf, smooth=True, uv_scale=0.9)
        # Forward fluted barrel tube (z=0.46..0.82 along -Y)
        pb_t.add_frustum_ring("mat_citadel_armor", 0.46, 0.80, 0.056, 0.084, 0.056, 0.080, segs=20, xf=b_xf, smooth=True, uv_scale=0.9)
        # Brushed steel machined muzzle crown ring (hollow thick-walled rim!)
        pb_t.add_frustum_ring("mat_dome_frame", 0.79, 0.865, 0.058, 0.088, 0.062, 0.086, segs=20, xf=b_xf, smooth=True, uv_scale=1.0)
        # Deeply recessed dark bore back-plug inside each barrel (so hollow muzzles read dark and crisp!)
        pb_t.add_cylinder("mat_dark_steel", Vector((0.0, 0.0, 0.56)), 0.058, 0.058, 0.04, segs=16, xf=b_xf, smooth=False)

    pb_t.build_object(parent=root, location=Vector((0.0, 0.0, 0.44)))
    return root


# =============================================================================
# 2. IRONWORKS REPAIR STATION / DRONE BAY (drone_bay_ironworks)
# =============================================================================

def _add_robotic_gantry_arm(pb: PartBuilder, base_ang: float, pad_r: float = 0.84, deck_z: float = 0.27, reach_r: float = 0.34):
    """Builds a detailed articulated Ironworks industrial repair crane arm reaching inward over the center pad."""
    xf = Euler((0, 0, base_ang), "XYZ").to_matrix().to_4x4()

    # 1. Heavy bolted armored pedestal & swivel turret collar at perimeter
    pb.add_box("mat_dark_steel", Vector((pad_r, 0.0, deck_z + 0.045)), Vector((0.26, 0.26, 0.12)), xf=xf, bevel=0.014, segments=2)
    pb.add_box("mat_citadel_armor", Vector((pad_r + 0.02, 0.0, deck_z + 0.12)), Vector((0.22, 0.22, 0.10)), xf=xf, bevel=0.012, segments=2)
    pb.add_box("mat_accent_team", Vector((pad_r + 0.125, 0.0, deck_z + 0.11)), Vector((0.022, 0.13, 0.042)), xf=xf, bevel=0.003)
    pb.add_cylinder("mat_dome_frame", Vector((pad_r, 0.0, deck_z + 0.19)), 0.088, 0.082, 0.06, segs=14, xf=xf, smooth=False)

    # 2. Twin heavy vertical/angled A-frame lower gantry columns rising from pedestal (z = 0.46 -> 0.98)
    shoulder_p = Vector((pad_r, 0.0, deck_z + 0.22))
    elbow_p = Vector((pad_r + 0.04, 0.0, deck_z + 0.70))
    for sy in (-0.068, 0.068):
        pb.add_strut("mat_citadel_armor", shoulder_p + Vector((0.0, sy, 0.0)), elbow_p + Vector((0.0, sy * 0.85, 0.0)), 0.036, 0.032, segs=8, xf=xf, smooth=False)
        # Rear bracing diagonal tension rod
        pb.add_strut("mat_dark_steel", Vector((pad_r + 0.12, sy, deck_z + 0.12)), elbow_p + Vector((0.04, sy * 0.85, -0.10)), 0.018, 0.016, segs=6, xf=xf)
    # Cross-brace plate & hydraulic lift piston between the twin columns
    pb.add_box("mat_dark_steel", Vector((pad_r + 0.02, 0.0, deck_z + 0.44)), Vector((0.075, 0.15, 0.06)), xf=xf, bevel=0.006)
    pb.add_strut("mat_dark_steel", Vector((pad_r - 0.07, 0.0, deck_z + 0.22)), Vector((pad_r - 0.05, 0.0, deck_z + 0.46)), 0.030, 0.028, segs=10, xf=xf)
    pb.add_strut("mat_dome_frame", Vector((pad_r - 0.05, 0.0, deck_z + 0.46)), Vector((pad_r - 0.03, 0.0, deck_z + 0.62)), 0.018, 0.018, segs=10, xf=xf)

    # Heavy elbow hinge joint drum & brushed axle caps
    pb.add_cylinder("mat_dark_steel", elbow_p, 0.062, 0.062, 0.19, segs=14, xf=xf, rot=Euler((math.pi * 0.5, 0.0, 0.0), "XYZ"), smooth=False)
    pb.add_cylinder("mat_dome_frame", elbow_p, 0.036, 0.036, 0.225, segs=12, xf=xf, rot=Euler((math.pi * 0.5, 0.0, 0.0), "XYZ"), smooth=False)

    # 3. Articulated upper forearm boom reaching inward over the center repair ring (clears hovering drone bob!)
    wrist_p = Vector((reach_r, 0.0, deck_z + 0.63))
    pb.add_strut("mat_citadel_armor", elbow_p + Vector((-0.02, 0.0, 0.01)), wrist_p, 0.046, 0.034, segs=8, xf=xf, smooth=False)
    # Overhead steel reinforcement spine & forearm hydraulic actuator
    pb.add_strut("mat_dome_frame", elbow_p + Vector((0.0, 0.0, 0.065)), wrist_p + Vector((0.04, 0.0, 0.045)), 0.015, 0.013, segs=6, xf=xf)
    pb.add_strut("mat_dark_steel", elbow_p + Vector((-0.04, 0.0, -0.07)), (elbow_p + wrist_p) * 0.5 + Vector((0.0, 0.0, -0.05)), 0.022, 0.020, segs=8, xf=xf)
    pb.add_strut("mat_dome_frame", (elbow_p + wrist_p) * 0.5 + Vector((0.0, 0.0, -0.05)), wrist_p + Vector((0.04, 0.0, -0.03)), 0.013, 0.013, segs=8, xf=xf)

    # 4. Wrist gimbal yoke + downward precision repair welder / nanite emitter head
    pb.add_cylinder("mat_dark_steel", wrist_p, 0.046, 0.046, 0.11, segs=12, xf=xf, rot=Euler((math.pi * 0.5, 0.0, 0.0), "XYZ"), smooth=False)
    nozzle_top = wrist_p + Vector((-0.02, 0.0, -0.04))
    nozzle_tip = wrist_p + Vector((-0.05, 0.0, -0.17))
    pb.add_strut("mat_dark_steel", nozzle_top, nozzle_tip, 0.034, 0.022, segs=10, xf=xf)
    pb.add_torus("mat_dome_frame", (nozzle_top + nozzle_tip) * 0.5, 0.034, 0.008, major_segs=14, minor_segs=6, xf=xf)
    pb.add_cylinder("mat_3_emissive", nozzle_tip, 0.024, 0.014, 0.032, segs=12, xf=xf)


def build_drone_bay_ironworks(mats: dict):
    mats = _ensure_extra_mats(mats)
    root = _make_root("DroneBayIronworksRoot")
    pb_b = PartBuilder("Mesh", mats)

    # 1. Heavy buried hexagonal/octagonal armored repair station deck (R ~ 1.12, z = -0.17..0.28)
    deck_z = 0.27
    oct_rot = Euler((0, 0, math.pi / 8.0), "XYZ")
    oct_xf = oct_rot.to_matrix().to_4x4()

    # Buried dark steel foundation plinth & stepped armored octagon deck
    pb_b.add_cylinder("mat_dark_steel", Vector((0, 0, -0.05)), 1.15, 1.10, 0.24, segs=8, rot=oct_rot, smooth=False, uv_scale=0.65)
    pb_b.add_cylinder("mat_citadel_armor", Vector((0, 0, 0.135)), 1.10, 1.04, 0.25, segs=8, rot=oct_rot, smooth=False, uv_scale=0.72)
    # Dark anti-slip upper service deck inset
    pb_b.add_cylinder("mat_dark_steel", Vector((0, 0, deck_z - 0.005)), 0.94, 0.93, 0.04, segs=8, rot=oct_rot, smooth=False, uv_scale=0.90)

    # Perimeter low armored bumper curb segments + corner anchor shoes + caution amber marker lights
    for k in range(8):
        f_ang = k * (math.pi * 0.25)
        fxf = Euler((0, 0, f_ang), "XYZ").to_matrix().to_4x4()
        c_ang = f_ang + (math.pi / 8.0)
        cxf = Euler((0, 0, c_ang), "XYZ").to_matrix().to_4x4()

        # Corner anchor block buried cleanly into regolith
        pb_b.add_box("mat_dark_steel", Vector((1.09, 0.0, -0.03)), Vector((0.24, 0.22, 0.24)), xf=cxf, bevel=0.014, segments=2)
        pb_b.add_box("mat_citadel_armor", Vector((1.02, 0.0, 0.17)), Vector((0.20, 0.20, 0.22)), xf=cxf, bevel=0.012, segments=2)
        pb_b.add_cylinder("mat_dome_frame", Vector((1.01, 0.0, 0.285)), 0.022, 0.022, 0.026, segs=6, xf=cxf)

        # Two wide sloped armored access ramps on front-left (-135° -> k=5) & front-right (-45° -> k=7) or opposite faces!
        if k in (5, 7):
            # Wide sloped armored ramp extending from deck edge down to z = -0.15
            pb_b.add_tapered_prism(
                "mat_citadel_armor",
                Vector((0.88, 0.0, 0.04)), Vector((0.88, 0.0, deck_z)), 0.56, 0.54,
                Vector((1.38, 0.0, -0.15)), Vector((1.38, 0.0, -0.04)), 0.62, 0.58,
                Vector((0.0, 1.0, 0.0)), xf=fxf, bevel=0.012, segments=2, uv_scale=0.80,
            )
            # Ramp side steel curbs & transverse traction ribs
            for sy in (-0.28, 0.28):
                pb_b.add_strut("mat_dome_frame", Vector((0.88, sy, deck_z + 0.01)), Vector((1.36, sy * 1.04, -0.02)), 0.024, 0.020, segs=6, xf=fxf, smooth=False)
            for rt in (0.20, 0.42, 0.64, 0.84):
                rx = 0.90 + rt * 0.46
                rz = deck_z - rt * 0.295
                pb_b.add_box("mat_dark_steel", Vector((rx, 0.0, rz + 0.012)), Vector((0.036, 0.48, 0.022)),
                             xf=fxf, rot=Euler((0, math.radians(31), 0), "XYZ"), bevel=0.003)
        elif k == 2:
            # Rear (+Y) heavy power conduit intake box
            pb_b.add_box("mat_citadel_armor", Vector((1.02, 0.0, 0.15)), Vector((0.28, 0.40, 0.26)), xf=fxf, bevel=0.015, segments=2)
            pb_b.add_cylinder("mat_dome_frame", Vector((1.15, 0.0, 0.14)), 0.092, 0.086, 0.07, segs=18,
                              xf=fxf, rot=Euler((0, math.pi * 0.5, 0), "XYZ"), smooth=False)
            pb_b.add_cylinder("mat_3_emissive", Vector((1.17, 0.0, 0.14)), 0.062, 0.062, 0.026, segs=16,
                              xf=fxf, rot=Euler((0, math.pi * 0.5, 0), "XYZ"))
        else:
            # Raised armored perimeter curb rail + small industrial caution marker light on apron face
            pb_b.add_box("mat_citadel_armor", Vector((0.97, 0.0, deck_z + 0.02)), Vector((0.12, 0.58, 0.095)), xf=fxf, bevel=0.010, segments=2)
            pb_b.add_box("mat_dome_frame", Vector((0.96, 0.0, deck_z + 0.068)), Vector((0.065, 0.46, 0.022)), xf=fxf, bevel=0.003)
            pb_b.add_box("mat_dark_steel", Vector((1.055, 0.0, 0.11)), Vector((0.06, 0.22, 0.09)), xf=fxf, bevel=0.006)
            pb_b.add_box("mat_catwalk_gold", Vector((1.08, 0.0, 0.11)), Vector((0.022, 0.14, 0.040)), xf=fxf)

    # 2. Central Circular Glowing Diagnostic Pad & Utility Pit (matches concept art!)
    pb_b.add_frustum_ring("mat_dome_frame", deck_z + 0.005, deck_z + 0.032, 0.41, 0.48, 0.42, 0.47, segs=32, uv_scale=0.9)
    pb_b.add_torus("mat_3_emissive", Vector((0, 0, deck_z + 0.022)), 0.395, 0.018, major_segs=36, minor_segs=8)
    # Recessed dark steel center hatch with subtle frosted energy core bar
    pb_b.add_cylinder("mat_citadel_armor", Vector((0, 0, deck_z + 0.012)), 0.36, 0.35, 0.028, segs=28, uv_scale=0.9)
    pb_b.add_box("mat_dark_steel", Vector((0, 0, deck_z + 0.022)), Vector((0.26, 0.38, 0.030)), bevel=0.010, segments=2)
    pb_b.add_box("mat_dome_glass", Vector((0, 0, deck_z + 0.034)), Vector((0.16, 0.26, 0.018)), bevel=0.004)
    pb_b.add_box("mat_3_emissive", Vector((0, 0, deck_z + 0.028)), Vector((0.10, 0.20, 0.012)))

    # Radial glowing deck power conduits feeding the 4 perimeter robotic crane pedestals
    arm_angles = [
        math.radians(15.0),
        math.radians(102.0),
        math.radians(165.0),
        math.radians(-78.0),
    ]
    for ang in arm_angles:
        axf = Euler((0, 0, ang), "XYZ").to_matrix().to_4x4()
        pb_b.add_box("mat_dark_steel", Vector((0.62, 0.0, deck_z + 0.012)), Vector((0.40, 0.11, 0.026)), xf=axf, bevel=0.005)
        pb_b.add_box("mat_3_emissive", Vector((0.62, 0.0, deck_z + 0.022)), Vector((0.36, 0.036, 0.014)), xf=axf)

    # 3. Four Tall Articulated Industrial Robotic Repair Gantry Cranes mounted around the pad!
    for idx, ang in enumerate(arm_angles):
        # Slight organic reach variation so the repair arms feel actively staged around the bay
        reach = 0.33 if (idx % 2 == 0) else 0.42
        _add_robotic_gantry_arm(pb_b, ang, pad_r=0.83, deck_z=deck_z, reach_r=reach)

    # Low rear energy capacitor manifold tucked cleanly between the rear gantry arms
    mxf = Euler((0, 0, math.radians(58.0)), "XYZ").to_matrix().to_4x4()
    pb_b.add_box("mat_dark_steel", Vector((0.76, 0.0, deck_z + 0.10)), Vector((0.20, 0.32, 0.20)), xf=mxf, bevel=0.012, segments=2)
    pb_b.add_box("mat_dome_glass", Vector((0.66, 0.0, deck_z + 0.11)), Vector((0.036, 0.22, 0.11)), xf=mxf, bevel=0.004)
    pb_b.add_box("mat_3_emissive", Vector((0.675, 0.0, deck_z + 0.11)), Vector((0.020, 0.18, 0.075)), xf=mxf)

    pb_b.build_object(parent=root)

    # 4. Hovering Armored Ironworks Repair Drone (AnimSpinner at z = 0.56 — rotates & bobs smoothly inside the gantry bay!)
    pb_s = PartBuilder("AnimSpinner", mats)
    # Angular faceted charcoal drone chassis
    pb_s.add_cylinder("mat_citadel_armor", Vector((0, 0, 0.0)), 0.18, 0.14, 0.11, segs=6, smooth=False, uv_scale=1.1)
    pb_s.add_cylinder("mat_dome_frame", Vector((0, 0, 0.062)), 0.11, 0.075, 0.036, segs=6, smooth=False)
    pb_s.add_cylinder("mat_3_emissive", Vector((0, 0, 0.082)), 0.048, 0.036, 0.020, segs=12)
    # Downward glowing repair emitter lens & twin precision manipulator pincers
    pb_s.add_cylinder("mat_dark_steel", Vector((0, 0, -0.07)), 0.075, 0.055, 0.05, segs=12)
    pb_s.add_cylinder("mat_3_emissive", Vector((0, 0, -0.098)), 0.048, 0.028, 0.022, segs=12)
    # 4 outward ducted thruster nacelles
    for k in range(4):
        ang = k * (math.pi * 0.5) + math.pi * 0.25
        txf = Euler((0, 0, ang), "XYZ").to_matrix().to_4x4()
        pb_s.add_strut("mat_dark_steel", Vector((0.12, 0.0, 0.0)), Vector((0.23, 0.0, -0.01)), 0.020, 0.018, segs=6, xf=txf)
        pb_s.add_frustum_ring("mat_citadel_armor", -0.045, 0.025, 0.048, 0.068, 0.048, 0.065, segs=14,
                              xf=txf @ Matrix.Translation(Vector((0.26, 0.0, 0.0))), smooth=False)
        pb_s.add_cylinder("mat_3_emissive", Vector((0.26, 0.0, -0.02)), 0.040, 0.040, 0.016, segs=12, xf=txf)
        pb_s.add_box("mat_accent_team", Vector((0.325, 0.0, -0.01)), Vector((0.018, 0.042, 0.026)), xf=txf)

    pb_s.build_object(parent=root, location=Vector((0.0, 0.0, 0.56)))
    return root


# =============================================================================
# MAIN EXPORT & OPTIONAL CYCLES PREVIEW
# =============================================================================

def main():
    assets = [
        ("cannon_ironworks", build_offense_ironworks, Vector((2.25, -2.85, 2.05)), Vector((0.0, -0.05, 0.56))),
        ("drone_bay_ironworks", build_drone_bay_ironworks, Vector((2.45, -2.95, 2.25)), Vector((0.0, 0.0, 0.44))),
    ]
    for stem, builder, cloc, tgt in assets:
        clear_scene()
        mats = _ensure_extra_mats(create_ironworks_materials())
        builder(mats)
        export_glb_and_blend(stem)
        if RENDER_PREVIEWS:
            out_png = os.path.join(PREVIEW_DIR, f"{stem}_preview.png")
            render_closeup_preview(stem, builder, True, out_png, cam_loc=cloc, target=tgt, res_x=720, res_y=720, samples=28)


if __name__ == "__main__":
    main()
