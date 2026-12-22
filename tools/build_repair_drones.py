"""
Hero Repair Drone Package for Hub 1 (Solstice Biosphere) & Hub 2 (Vulcan Ironworks):
  1. assets/models/repair_biosphere.{blend,glb}  (Geodesic Dome Spider Repair Drone + twin cylindrical dorsal jetpacks)
  2. assets/models/repair_ironworks.{blend,glb}  (Angular Stealth Spider Repair Drone + twin trapezoidal dorsal jetpacks)

Both models are sized to 0.5x default tower footprint (R ~ 0.48u, height ~ 0.48u),
face forward along Blender -Y (Godot +Z), and split articulated sub-meshes:
  - Mesh          : chassis / dome / carapace + dorsal jetpacks + twin front pincer arms
  - LegSetA       : Front-Left & Rear-Right heavy spider legs (alternating crawl gait)
  - LegSetB       : Front-Right & Rear-Left heavy spider legs (alternating crawl gait)
  - JetpackFlames : Twin plasma exhaust thruster cones (toggled on in Jetpack Flight Mode)

Run via:
  "C:\Program Files\Blender Foundation\Blender 5.0\blender.exe" --background --python tools/build_repair_drones.py -- --render-previews
"""

import math
import os
import sys
import bpy
import bmesh
from mathutils import Vector, Matrix, Euler

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from ll_blender_kit import (
    PartBuilder, PREVIEW_DIR, clear_scene,
    create_biosphere_materials, create_ironworks_materials,
    export_glb_and_blend, render_closeup_preview,
)

ARGV = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
RENDER_PREVIEWS = "--render-previews" in ARGV

# 0.5x default tower footprint (tower R ~ 0.94 -> drone R ~ 0.48)
DRONE_SCALE = 0.48


def _make_root(name: str):
    r = bpy.data.objects.new(name, None)
    bpy.context.scene.collection.objects.link(r)
    return r


def _scale_obj(obj, s: float):
    obj.data.transform(Matrix.Scale(s, 4))


def _add_geodesic_dome(pb: PartBuilder, center: Vector, radius: float, z_scale: float = 0.85,
                       subdivisions: int = 2, strut_r: float = 0.017):
    """Frosted geodesic glass dome shell + crisp triangulated metallic geodesic frame."""
    bm = bmesh.new()
    bmesh.ops.create_icosphere(bm, subdivisions=subdivisions, radius=radius)
    for v in bm.verts:
        v.co.z *= z_scale
    verts_by_idx = {v.index: v.co.copy() for v in bm.verts}
    edges = []
    for e in bm.edges:
        p0 = verts_by_idx[e.verts[0].index]
        p1 = verts_by_idx[e.verts[1].index]
        if p0.z >= -0.02 and p1.z >= -0.02:
            edges.append((p0, p1))
    bm.free()

    pb.add_dome("mat_dome_glass", center, radius * 0.985, z_scale=z_scale, segs=24, rings=10, lat_min=0.0)
    for p0, p1 in edges:
        a = center + Vector((p0.x, p0.y, max(0.0, p0.z)))
        b = center + Vector((p1.x, p1.y, max(0.0, p1.z)))
        if (b - a).length > 0.02:
            pb.add_strut("mat_dome_frame", a, b, strut_r, strut_r, segs=6)


def _add_pincer_arm(pb: PartBuilder, side: float, armor_mat: str, hip_pos: Vector):
    """Slender articulated front repair/welding manipulator arm reaching forward (-Y) & downward."""
    elbow = hip_pos + Vector((side * 0.08, -0.22, -0.04))
    wrist = hip_pos + Vector((side * 0.03, -0.40, -0.15))

    pb.add_cylinder("mat_dark_steel", hip_pos, 0.048, 0.048, 0.075, segs=10,
                    rot=Euler((0, math.pi * 0.5, 0), "XYZ"), smooth=False)
    pb.add_strut(armor_mat, hip_pos, elbow, 0.036, 0.030, segs=8)
    pb.add_dome("mat_dark_steel", elbow, 0.044, 1.0, segs=10, rings=5, lat_min=-math.pi * 0.5)
    pb.add_strut("mat_dome_frame", elbow, wrist, 0.026, 0.020, segs=8)
    pb.add_cylinder("mat_dark_steel", wrist, 0.034, 0.030, 0.06, segs=10,
                    rot=Euler((math.pi * 0.5, 0, 0), "XYZ"), smooth=False)

    # Twin small curved welding pincer claws + micro-arc tip
    for cs in (-1.0, 1.0):
        c0 = wrist + Vector((cs * 0.022, -0.02, -0.005))
        c1 = wrist + Vector((cs * 0.045, -0.08, -0.025))
        c2 = wrist + Vector((cs * 0.016, -0.13, -0.040))
        pb.add_strut("mat_dome_frame", c0, c1, 0.013, 0.011, segs=6)
        pb.add_strut("mat_dark_steel", c1, c2, 0.011, 0.007, segs=6)
    pb.add_dome("mat_3_emissive", wrist + Vector((0.0, -0.055, -0.015)), 0.018, 1.0, segs=8, rings=4, lat_min=-math.pi * 0.5)


def _add_spider_leg(pb: PartBuilder, ang: float, is_iron: bool, hip_r: float = 0.50, hip_z: float = 0.34):
    """Heavy curved 3-segment spider walker leg (Biosphere NASA titanium OR Ironworks angular stealth)."""
    xf = Euler((0, 0, ang), "XYZ").to_matrix().to_4x4()
    armor_mat = "mat_citadel_armor" if is_iron else "mat_hull_titanium"

    hip_p = Vector((hip_r, 0.0, hip_z))
    knee_p = Vector((hip_r + 0.36, 0.0, hip_z + 0.16))
    mid_p = Vector((hip_r + 0.50, 0.0, 0.16))
    foot_p = Vector((hip_r + 0.52, 0.0, -0.03))

    # 1. Bolted hip swivel housing
    pb.add_cylinder("mat_dark_steel", hip_p + Vector((-0.02, 0.0, 0.0)), 0.088, 0.078, 0.13, segs=12,
                    xf=xf, rot=Euler((0, math.pi * 0.5, 0), "XYZ"), smooth=False)
    pb.add_cylinder("mat_dome_frame", hip_p + Vector((0.04, 0.0, 0.0)), 0.055, 0.055, 0.13, segs=10,
                    xf=xf, rot=Euler((math.pi * 0.5, 0, 0), "XYZ"), smooth=False)

    # 2. Arched armored upper femur + under-slung hydraulic piston
    fem_mid = (hip_p + knee_p) * 0.5
    fem_dir = (knee_p - hip_p).normalized()
    fem_pitch = -math.atan2(fem_dir.z, fem_dir.x)
    pb.add_box(armor_mat, fem_mid + Vector((0.0, 0.0, 0.018)), Vector((0.39, 0.115, 0.105)),
               xf=xf, rot=Euler((0, fem_pitch, 0), "XYZ"), bevel=0.014 if not is_iron else 0.010, segments=2, uv_scale=1.1)
    pb.add_box("mat_dark_steel", fem_mid + Vector((0.0, 0.0, -0.022)), Vector((0.32, 0.132, 0.062)),
               xf=xf, rot=Euler((0, fem_pitch, 0), "XYZ"), bevel=0.008)
    pb.add_strut("mat_dome_frame", hip_p + Vector((0.03, 0.0, -0.06)), knee_p + Vector((-0.04, 0.0, -0.075)), 0.017, 0.014, segs=8, xf=xf)

    # 3. Heavy mechanical knee joint drum + angular knee armor guard
    pb.add_cylinder("mat_dark_steel", knee_p, 0.082, 0.082, 0.155, segs=12,
                    xf=xf, rot=Euler((math.pi * 0.5, 0, 0), "XYZ"), smooth=False)
    pb.add_cylinder("mat_dome_frame", knee_p, 0.046, 0.046, 0.180, segs=10,
                    xf=xf, rot=Euler((math.pi * 0.5, 0, 0), "XYZ"), smooth=False)
    if is_iron:
        # Sharp predatory angular knee plate with glowing slit
        pb.add_box("mat_citadel_armor", knee_p + Vector((0.055, 0.0, 0.035)), Vector((0.12, 0.11, 0.08)),
                   xf=xf, rot=Euler((0, math.radians(34), 0), "XYZ"), bevel=0.008)
        pb.add_box("mat_3_emissive", knee_p + Vector((0.095, 0.0, -0.02)), Vector((0.025, 0.042, 0.065)),
                   xf=xf, rot=Euler((0, math.radians(15), 0), "XYZ"))
    else:
        pb.add_box("mat_accent_team", knee_p + Vector((0.045, 0.0, 0.038)), Vector((0.055, 0.065, 0.028)), xf=xf, bevel=0.003)

    # 4. Tapered lower tibia blade segment + shock rod + pointed articulated claw tip
    tib_mid = (knee_p + mid_p) * 0.5
    tib_dir = (mid_p - knee_p).normalized()
    tib_pitch = -math.atan2(tib_dir.z, tib_dir.x)
    pb.add_box(armor_mat, tib_mid, Vector((0.36, 0.095, 0.110)),
               xf=xf, rot=Euler((0, tib_pitch, 0), "XYZ"), bevel=0.012, segments=2, uv_scale=1.1)
    pb.add_strut("mat_dark_steel", knee_p + Vector((-0.03, 0.0, -0.03)), mid_p + Vector((-0.03, 0.0, 0.0)), 0.038, 0.028, segs=8, xf=xf)
    # Tapered sharp lunar claw foot reaching cleanly to z = -0.03
    pb.add_strut("mat_dark_steel", mid_p, foot_p, 0.048, 0.022, segs=8, xf=xf)
    pb.add_strut("mat_dome_frame", mid_p + Vector((0.028, 0.0, 0.02)), foot_p + Vector((0.014, 0.0, 0.04)), 0.018, 0.010, segs=6, xf=xf)


def _add_jetpack_flame(pb: PartBuilder, nozzle_pos: Vector, exhaust_dir: Vector, length: float = 0.55, radius: float = 0.095):
    """Adds a layered glowing plasma jetpack flame cone pointing along exhaust_dir."""
    rot = exhaust_dir.normalized().to_track_quat("Z", "Y").to_euler()
    # Outer plasma plume cone
    p_outer = nozzle_pos + exhaust_dir.normalized() * (length * 0.52)
    pb.add_cylinder("mat_3_emissive", p_outer, radius, radius * 0.10, length, segs=14, rot=rot)
    # Tight bright inner plasma core jet
    p_inner = nozzle_pos + exhaust_dir.normalized() * (length * 0.30)
    pb.add_cylinder("mat_3_emissive", p_inner, radius * 0.58, radius * 0.14, length * 0.56, segs=12, rot=rot)


# =============================================================================
# 1. SOLSTICE BIOSPHERE REPAIR DRONE (Geodesic Dome + Twin Cylindrical Jetpacks)
# =============================================================================

def build_repair_biosphere(mats: dict):
    root = _make_root("RepairBiosphereRoot")
    pb_b = PartBuilder("Mesh", mats)

    # 1. Compact elevated circular NASA titanium chassis collar (z = 0.22..0.48, R = 0.52)
    pb_b.add_cylinder("mat_dark_steel", Vector((0, 0, 0.25)), 0.38, 0.50, 0.12, segs=20, smooth=False)
    pb_b.add_cylinder("mat_hull_titanium", Vector((0, 0, 0.38)), 0.52, 0.53, 0.16, segs=20, uv_scale=0.9)
    pb_b.add_frustum_ring("mat_dome_frame", 0.44, 0.495, 0.44, 0.55, 0.43, 0.53, segs=20)
    pb_b.add_cylinder("mat_accent_team", Vector((0, 0, 0.32)), 0.515, 0.515, 0.036, segs=20)
    # Underside repair emitter lens
    pb_b.add_cylinder("mat_3_emissive", Vector((0, 0, 0.18)), 0.14, 0.10, 0.03, segs=14)

    # 3 front circular optical sensor eyes facing -Y (Godot +Z, exact match to concept art!)
    for ex, ey, er in ((0.0, -0.53, 0.058), (-0.15, -0.50, 0.044), (0.15, -0.50, 0.044)):
        e_rot = Euler((math.pi * 0.5, 0.0, math.atan2(ex, -ey)), "XYZ")
        pb_b.add_cylinder("mat_dark_steel", Vector((ex, ey, 0.36)), er * 1.25, er * 1.15, 0.055, segs=12, rot=e_rot, smooth=False)
        pb_b.add_dome("mat_3_emissive", Vector((ex, ey - 0.022, 0.36)), er * 0.85, 0.7, segs=12, rings=5, rot=e_rot)

    # 2. Signature Frosted Geodesic Energy Dome + Luminous Inner Nanobot Core (z = 0.47..0.92, R = 0.49)
    pb_b.add_dome("mat_3_emissive", Vector((0, -0.02, 0.50)), 0.28, z_scale=0.82, segs=16, rings=6)
    pb_b.add_torus("mat_dome_frame", Vector((0, -0.02, 0.62)), 0.32, 0.016, major_segs=18, minor_segs=6,
                   rot=Euler((math.radians(32), 0, 0), "XYZ"))
    _add_geodesic_dome(pb_b, Vector((0, -0.02, 0.47)), radius=0.49, z_scale=0.86, subdivisions=2, strut_r=0.0155)

    # 3. Twin Cylindrical Rear-Dorsal Aerospace Jetpack Thruster Pods (mounted at +Y rear behind dome!)
    # Central yoke bridge connecting twin booster cylinders
    pb_b.add_box("mat_dark_steel", Vector((0.0, 0.38, 0.62)), Vector((0.36, 0.16, 0.12)), bevel=0.012, segments=2)
    pb_b.add_box("mat_hull_titanium", Vector((0.0, 0.36, 0.69)), Vector((0.26, 0.12, 0.06)), bevel=0.008)

    jet_dir = Vector((0.0, 0.90, -0.44)).normalized()  # Exhaust points backward (+Y) and slightly downward (-Z)
    jet_rot = jet_dir.to_track_quat("Z", "Y").to_euler()
    nozzle_positions = []
    for sx in (-0.23, 0.23):
        pod_c = Vector((sx, 0.44, 0.65))
        # Main cylindrical white-titanium rocket booster housing + gold thermal band
        pb_b.add_cylinder("mat_hull_titanium", pod_c, 0.145, 0.135, 0.36, segs=18, rot=jet_rot, uv_scale=1.1)
        pb_b.add_cylinder("mat_gold_foil", pod_c - jet_dir * 0.04, 0.150, 0.150, 0.07, segs=18, rot=jet_rot)
        pb_b.add_cylinder("mat_dark_steel", pod_c - jet_dir * 0.18, 0.125, 0.145, 0.07, segs=16, rot=jet_rot)
        pb_b.add_dome("mat_dome_frame", pod_c - jet_dir * 0.21, 0.115, 0.55, segs=16, rings=5, rot=Euler((-math.radians(116), 0, 0), "XYZ"))
        # Flared dark-steel thruster bell nozzle + glowing plasma throat
        noz_p = pod_c + jet_dir * 0.21
        pb_b.add_cylinder("mat_dark_steel", noz_p, 0.115, 0.145, 0.12, segs=16, rot=jet_rot, smooth=False)
        pb_b.add_cylinder("mat_3_emissive", noz_p + jet_dir * 0.045, 0.095, 0.105, 0.04, segs=14, rot=jet_rot)
        nozzle_positions.append(noz_p + jet_dir * 0.05)

    # 4. Twin Front Articulated Welding / Pincer Manipulator Arms (-Y nose)
    for side in (-1.0, 1.0):
        _add_pincer_arm(pb_b, side, "mat_hull_titanium", Vector((side * 0.20, -0.44, 0.26)))

    body_obj = pb_b.build_object(parent=root)
    _scale_obj(body_obj, DRONE_SCALE)

    # 5. Articulated Alternating Leg Pairs (4 heavy spider legs: FL/RR in LegSetA, FR/RL in LegSetB)
    # Front-Left = -142°, Front-Right = -38°, Rear-Left = +145°, Rear-Right = +35° (recall -90° = -Y front!)
    pb_la = PartBuilder("LegSetA", mats)
    for ang in (math.radians(-140.0), math.radians(36.0)):
        _add_spider_leg(pb_la, ang, is_iron=False, hip_r=0.49, hip_z=0.35)
    la_obj = pb_la.build_object(parent=root)
    _scale_obj(la_obj, DRONE_SCALE)

    pb_lb = PartBuilder("LegSetB", mats)
    for ang in (math.radians(-40.0), math.radians(144.0)):
        _add_spider_leg(pb_lb, ang, is_iron=False, hip_r=0.49, hip_z=0.35)
    lb_obj = pb_lb.build_object(parent=root)
    _scale_obj(lb_obj, DRONE_SCALE)

    # 6. Toggleable Twin Jetpack Plasma Exhaust Flames (shown when flying over gaps!)
    pb_jf = PartBuilder("JetpackFlames", mats)
    for np in nozzle_positions:
        _add_jetpack_flame(pb_jf, np, jet_dir, length=0.58, radius=0.098)
    jf_obj = pb_jf.build_object(parent=root)
    _scale_obj(jf_obj, DRONE_SCALE)

    return root


# =============================================================================
# 2. VULCAN IRONWORKS REPAIR DRONE (Angular Stealth Carapace + Twin Nacelle Jetpacks)
# =============================================================================

def build_repair_ironworks(mats: dict):
    root = _make_root("RepairIronworksRoot")
    pb_b = PartBuilder("Mesh", mats)

    # 1. Low-slung faceted angular stealth carapace (dark charcoal citadel armor, faces -Y -> Godot +Z)
    # Underside mechanical chassis belly
    pb_b.add_box("mat_dark_steel", Vector((0.0, 0.02, 0.27)), Vector((0.70, 0.84, 0.16)), bevel=0.022, segments=2)
    # Main faceted diamond/hexagonal stealth hull sloping toward pointed -Y nose
    pb_b.add_tapered_prism(
        "mat_citadel_armor",
        Vector((0.0, 0.24, 0.64)), Vector((0.0, 0.26, 0.30)), 0.72, 0.90,
        Vector((0.0, -0.62, 0.40)), Vector((0.0, -0.58, 0.24)), 0.26, 0.42,
        Vector((1.0, 0.0, 0.0)), bevel=0.024, segments=2, uv_scale=0.9,
    )
    # Sloped rear tail armor taper (+Y)
    pb_b.add_tapered_prism(
        "mat_citadel_armor",
        Vector((0.0, 0.24, 0.64)), Vector((0.0, 0.26, 0.30)), 0.72, 0.90,
        Vector((0.0, 0.64, 0.52)), Vector((0.0, 0.60, 0.30)), 0.50, 0.62,
        Vector((1.0, 0.0, 0.0)), bevel=0.022, segments=2, uv_scale=0.9,
    )
    # Raised dorsal spine ridge plate & dark sensor bevels
    pb_b.add_box("mat_dark_steel", Vector((0.0, 0.04, 0.60)), Vector((0.30, 0.56, 0.07)),
                 rot=Euler((math.radians(14), 0, 0), "XYZ"), bevel=0.010, segments=2)
    pb_b.add_box("mat_citadel_armor", Vector((0.0, 0.06, 0.635)), Vector((0.22, 0.46, 0.05)),
                 rot=Euler((math.radians(14), 0, 0), "XYZ"), bevel=0.008, segments=2)

    # Front stealth optic cowl + twin recessed glowing eyes + sharp cheek incision slits (-Y nose)
    pb_b.add_box("mat_dark_steel", Vector((0.0, -0.58, 0.31)), Vector((0.32, 0.14, 0.13)), bevel=0.012, segments=2)
    for sx in (-0.085, 0.085):
        pb_b.add_dome("mat_3_emissive", Vector((sx, -0.65, 0.31)), 0.036, 0.75, segs=10, rings=4,
                      rot=Euler((math.pi * 0.5, 0, 0), "XYZ"))
    # Sharp glowing stealth cheek slits & dorsal angular incisions (matches concept art!)
    for side in (-1.0, 1.0):
        pb_b.add_box("mat_3_emissive", Vector((side * 0.26, -0.34, 0.36)), Vector((0.022, 0.24, 0.022)),
                     rot=Euler((math.radians(14), 0, side * math.radians(-22)), "XYZ"))
        pb_b.add_box("mat_3_emissive", Vector((side * 0.16, -0.22, 0.53)), Vector((0.020, 0.16, 0.020)),
                     rot=Euler((math.radians(16), 0, side * math.radians(-14)), "XYZ"))
        pb_b.add_box("mat_accent_team", Vector((side * 0.42, 0.10, 0.40)), Vector((0.035, 0.36, 0.035)), bevel=0.004)

    # 2. Twin Angular Armored Rear-Dorsal Jetpack Nacelles (+Y flanks)
    jet_dir = Vector((0.0, 0.92, -0.39)).normalized()
    jet_rot = jet_dir.to_track_quat("Z", "Y").to_euler()
    nozzle_positions = []
    for sx in (-0.30, 0.30):
        nac_c = Vector((sx, 0.44, 0.62))
        # Faceted angular armored thruster duct housing
        pb_b.add_box("mat_citadel_armor", nac_c, Vector((0.26, 0.46, 0.22)),
                     rot=Euler((math.radians(-22), 0, 0), "XYZ"), bevel=0.018, segments=2, uv_scale=1.0)
        # Front louvered air intake grille on each nacelle
        pb_b.add_box("mat_dark_steel", nac_c + Vector((0.0, -0.22, 0.085)), Vector((0.20, 0.05, 0.15)),
                     rot=Euler((math.radians(-22), 0, 0), "XYZ"), bevel=0.006)
        for rz in (-0.035, 0.0, 0.035):
            pb_b.add_box("mat_dome_frame", nac_c + Vector((0.0, -0.242, 0.085 + rz)), Vector((0.17, 0.02, 0.016)),
                         rot=Euler((math.radians(-22), 0, 0), "XYZ"))
        # Rear rectangular armored exhaust nozzle + glowing thruster throat
        noz_p = nac_c + jet_dir * 0.24
        pb_b.add_box("mat_dark_steel", noz_p, Vector((0.22, 0.10, 0.17)),
                     rot=Euler((math.radians(-22), 0, 0), "XYZ"), bevel=0.010)
        pb_b.add_box("mat_3_emissive", noz_p + jet_dir * 0.04, Vector((0.16, 0.04, 0.11)),
                     rot=Euler((math.radians(-22), 0, 0), "XYZ"))
        nozzle_positions.append(noz_p + jet_dir * 0.05)

    # 3. Twin Front Articulated Welding / Pincer Manipulator Arms (-Y nose)
    for side in (-1.0, 1.0):
        _add_pincer_arm(pb_b, side, "mat_citadel_armor", Vector((side * 0.20, -0.44, 0.25)))

    body_obj = pb_b.build_object(parent=root)
    _scale_obj(body_obj, DRONE_SCALE)

    # 4. Articulated Alternating Leg Pairs (4 angular armored spider legs)
    pb_la = PartBuilder("LegSetA", mats)
    for ang in (math.radians(-140.0), math.radians(36.0)):
        _add_spider_leg(pb_la, ang, is_iron=True, hip_r=0.45, hip_z=0.34)
    la_obj = pb_la.build_object(parent=root)
    _scale_obj(la_obj, DRONE_SCALE)

    pb_lb = PartBuilder("LegSetB", mats)
    for ang in (math.radians(-40.0), math.radians(144.0)):
        _add_spider_leg(pb_lb, ang, is_iron=True, hip_r=0.45, hip_z=0.34)
    lb_obj = pb_lb.build_object(parent=root)
    _scale_obj(lb_obj, DRONE_SCALE)

    # 5. Toggleable Twin Jetpack Plasma Exhaust Flames
    pb_jf = PartBuilder("JetpackFlames", mats)
    for np in nozzle_positions:
        _add_jetpack_flame(pb_jf, np, jet_dir, length=0.60, radius=0.095)
    jf_obj = pb_jf.build_object(parent=root)
    _scale_obj(jf_obj, DRONE_SCALE)

    return root


# =============================================================================
# MAIN EXPORT & OPTIONAL CYCLES PREVIEW
# =============================================================================

def main():
    assets = [
        ("repair_biosphere", build_repair_biosphere, False,
         Vector((2.10, -2.50, 1.55)) * DRONE_SCALE, Vector((0.0, 0.0, 0.42 * DRONE_SCALE))),
        ("repair_ironworks", build_repair_ironworks, True,
         Vector((2.10, -2.50, 1.55)) * DRONE_SCALE, Vector((0.0, 0.0, 0.42 * DRONE_SCALE))),
    ]
    for stem, builder, is_iron, cloc, tgt in assets:
        clear_scene()
        mats = create_ironworks_materials() if is_iron else create_biosphere_materials()
        builder(mats)
        export_glb_and_blend(stem)
        if RENDER_PREVIEWS:
            out_png = os.path.join(PREVIEW_DIR, f"{stem}_preview.png")
            render_closeup_preview(stem, builder, is_iron, out_png, cam_loc=cloc, target=tgt, res_x=640, res_y=640, samples=24)


if __name__ == "__main__":
    main()
