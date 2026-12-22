"""
Hub 1 (Solstice Biosphere) Hero Crawler, Tower, and Pylon Package:
  1. assets/models/crawler.{blend,glb} (03. CRAWLER: 6-legged lunar spider walker + frosted geodesic energy dome + twin-barrel top micro-turret)
  2. assets/models/tower.{blend,glb}   (01. TOWER: 4-buttress comms bunker + tapered X-braced open steel lattice mast + side relay dishes + rotating primary dish & beacon)
  3. assets/models/pylon.{blend,glb}   (02. PYLON: armored capacitor plinth + power cable bundles + copper-wound Tesla column + 4 glowing toroid rings + plasma sphere & twin insulator horns)

Run via:
  "C:\Program Files\Blender Foundation\Blender 5.0\blender.exe" --background --python tools/build_biosphere_utility_models.py -- --render-previews
"""

import math
import os
import sys
import bpy
import bmesh
from mathutils import Vector, Matrix, Euler

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from ll_blender_kit import (
    PartBuilder, PREVIEW_DIR, add_biosphere_base, clear_scene,
    create_biosphere_materials, export_glb_and_blend, render_closeup_preview,
)

CRAWLER_SCALE = 0.25

ARGV = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
RENDER_PREVIEWS = "--render-previews" in ARGV


def _make_root(name: str):
    r = bpy.data.objects.new(name, None)
    bpy.context.scene.collection.objects.link(r)
    return r


def _add_geodesic_dome(pb: PartBuilder, center: Vector, radius: float, z_scale: float = 0.88,
                       subdivisions: int = 2, strut_r: float = 0.015):
    """Builds a flush-cut opaque frosted geodesic glass hemisphere + crisp brushed steel geodesic strut cage."""
    tmp = bmesh.new()
    bmesh.ops.create_icosphere(tmp, subdivisions=subdivisions, radius=radius)
    # Flush equatorial bisect at z=0
    geom = list(tmp.verts) + list(tmp.edges) + list(tmp.faces)
    bmesh.ops.bisect_plane(
        tmp, geom=geom,
        plane_co=Vector((0.0, 0.0, 0.0)),
        plane_no=Vector((0.0, 0.0, 1.0)),
        clear_inner=True, clear_outer=False,
    )
    bmesh.ops.triangulate(tmp, faces=list(tmp.faces))

    # Extract glass faces (scaled along Z and translated to center) into pb with mat_dome_glass
    v_map = {}
    glass_faces = []
    for v in tmp.verts:
        co = Vector((v.co.x, v.co.y, max(0.0, v.co.z) * z_scale)) + center
        v_map[v.index] = pb.bm.verts.new(co)
    for f in tmp.faces:
        try:
            nf = pb.bm.faces.new([v_map[v.index] for v in f.verts])
            glass_faces.append(nf)
        except ValueError:
            pass
    bmesh.ops.recalc_face_normals(pb.bm, faces=glass_faces)
    mi_glass = pb._get_mat_index("mat_dome_glass")
    for f in glass_faces:
        f.material_index = mi_glass
        f.smooth = True
        for loop in f.loops:
            p = loop.vert.co - center
            ang = math.atan2(p.y, p.x)
            loop[pb.uv_layer].uv = (ang / (2.0 * math.pi) + 0.5, p.z / max(radius * z_scale, 0.1))

    # Add crisp brushed steel geodesic lattice struts along every upper-hemisphere edge
    r_frame = 1.012
    for e in tmp.edges:
        p0 = e.verts[0].co
        p1 = e.verts[1].co
        w0 = Vector((p0.x * r_frame, p0.y * r_frame, max(0.0, p0.z) * z_scale * r_frame)) + center
        w1 = Vector((p1.x * r_frame, p1.y * r_frame, max(0.0, p1.z) * z_scale * r_frame)) + center
        if (w1 - w0).length > 0.025:
            pb.add_strut("mat_dome_frame", w0, w1, strut_r, strut_r, segs=6, cap_ends=False, smooth=False)

    # Flush clamping ring collar around dome equator
    pb.add_torus("mat_dome_frame", center + Vector((0.0, 0.0, 0.01)), radius * 1.005, strut_r * 1.45, major_segs=32, minor_segs=6)
    tmp.free()


def _add_parabolic_dish(pb: PartBuilder, center: Vector, radius: float, depth: float,
                        xf: Matrix = None, rot: Euler = None, segs: int = 24,
                        feed_len: float = 0.36, with_tripod: bool = True):
    """Builds a realistic concave NASA parabolic radar/relay dish facing local +Z with rear ribs and tripod feed horn."""
    local_xf = Matrix.Translation(center) @ (rot.to_matrix().to_4x4() if rot else Matrix.Identity(4))
    full_xf = (xf @ local_xf) if xf is not None else local_xf

    # Dish shell via revolved concave parabolic profile (front concave face + rear convex backing)
    steps = 6
    thick = max(0.018, radius * 0.075)
    profile = []
    # Outer rear center -> rim -> inner concave rim -> inner center
    profile.append((0.025, -thick))
    for i in range(1, steps + 1):
        t = i / float(steps)
        r = radius * t
        z = depth * (t * t)
        profile.append((r, z - thick * (1.0 - 0.35 * t)))
    profile.append((radius * 1.02, depth + thick * 0.15))
    for i in range(steps, 0, -1):
        t = i / float(steps)
        r = radius * t
        z = depth * (t * t)
        profile.append((r * 0.985, z))
    profile.append((0.020, 0.01))

    pb.add_lathe("mat_hull_titanium", profile, segs=segs, xf=full_xf, smooth=True, cap_bottom=True, cap_top=True, uv_scale=1.1)
    # Brushed steel rim bezel ring
    pb.add_torus("mat_dome_frame", Vector((0.0, 0.0, depth)), radius * 1.005, thick * 0.45, major_segs=segs, minor_segs=6, xf=full_xf)
    # Rear structural backing hub & 4 radial reinforcement ribs
    pb.add_cylinder("mat_dark_steel", Vector((0.0, 0.0, -thick * 1.4)), radius * 0.34, radius * 0.28, thick * 2.0, segs=16, xf=full_xf, smooth=False)
    for k in range(4):
        ang = k * (math.pi * 0.5)
        rxf = full_xf @ Euler((0, 0, ang), "XYZ").to_matrix().to_4x4()
        pb.add_strut("mat_dome_frame", Vector((radius * 0.18, 0.0, -thick * 0.9)),
                     Vector((radius * 0.88, 0.0, depth * 0.72 - thick * 0.6)), thick * 0.42, thick * 0.30, segs=6, xf=rxf)

    # Central focal feed boom & glowing receiver tip
    tip_p = Vector((0.0, 0.0, feed_len))
    pb.add_strut("mat_dome_frame", Vector((0.0, 0.0, 0.0)), tip_p, max(0.012, radius * 0.048), max(0.010, radius * 0.036), segs=8, xf=full_xf)
    pb.add_cylinder("mat_dark_steel", tip_p, radius * 0.11, radius * 0.08, radius * 0.14, segs=12, xf=full_xf)
    pb.add_cylinder("mat_3_emissive", tip_p + Vector((0.0, 0.0, radius * 0.05)), radius * 0.06, radius * 0.04, radius * 0.05, segs=10, xf=full_xf)

    if with_tripod:
        for k in range(3):
            ang = k * (2.0 * math.pi / 3.0) + math.pi / 6.0
            base_p = Vector((math.cos(ang) * radius * 0.76, math.sin(ang) * radius * 0.76, depth * 0.58))
            pb.add_strut("mat_dome_frame", base_p, tip_p - Vector((0.0, 0.0, radius * 0.03)), 0.0085, 0.0075, segs=6, xf=full_xf)


# =============================================================================
# 1. BIOSPHERE CRAWLER (03. CRAWLER — 6-legged hexapod dome walker + top micro-turret)
# =============================================================================

def _add_crawler_leg(pb: PartBuilder, ang: float, chassis_r: float = 0.64, hip_z: float = 0.40):
    """Builds a heavy articulated mechanical spider walker leg anchored solidly into the regolith."""
    xf = Euler((0, 0, ang), "XYZ").to_matrix().to_4x4()

    hip_p = Vector((chassis_r, 0.0, hip_z))
    knee_p = Vector((chassis_r + 0.34, 0.0, hip_z + 0.17))
    ankle_p = Vector((chassis_r + 0.44, 0.0, 0.09))
    foot_p = Vector((chassis_r + 0.45, 0.0, 0.01))

    # 1. Bolted hip swivel socket & shoulder knuckle
    pb.add_cylinder("mat_dark_steel", hip_p + Vector((-0.03, 0.0, 0.0)), 0.10, 0.09, 0.14, segs=14,
                    xf=xf, rot=Euler((0, math.pi * 0.5, 0), "XYZ"), smooth=False)
    pb.add_cylinder("mat_dome_frame", hip_p + Vector((0.04, 0.0, 0.0)), 0.065, 0.065, 0.14, segs=12,
                    xf=xf, rot=Euler((math.pi * 0.5, 0, 0), "XYZ"), smooth=False)

    # 2. Upper femur armored leg segment + under-slung hydraulic actuator
    femur_mid = (hip_p + knee_p) * 0.5
    femur_dir = (knee_p - hip_p).normalized()
    femur_pitch = -math.atan2(femur_dir.z, femur_dir.x)
    pb.add_box("mat_hull_titanium", femur_mid + Vector((0.0, 0.0, 0.015)), Vector((0.36, 0.125, 0.11)),
               xf=xf, rot=Euler((0, femur_pitch, 0), "XYZ"), bevel=0.014, segments=2, uv_scale=1.1)
    pb.add_box("mat_dark_steel", femur_mid + Vector((0.0, 0.0, -0.025)), Vector((0.30, 0.142, 0.065)),
               xf=xf, rot=Euler((0, femur_pitch, 0), "XYZ"), bevel=0.008)
    pb.add_strut("mat_dome_frame", hip_p + Vector((0.02, 0.0, -0.07)), knee_p + Vector((-0.05, 0.0, -0.08)), 0.018, 0.016, segs=8, xf=xf)

    # 3. Heavy circular bolted knee hinge drum
    pb.add_cylinder("mat_dark_steel", knee_p, 0.088, 0.088, 0.175, segs=14,
                    xf=xf, rot=Euler((math.pi * 0.5, 0, 0), "XYZ"), smooth=False)
    pb.add_cylinder("mat_dome_frame", knee_p, 0.052, 0.052, 0.205, segs=12,
                    xf=xf, rot=Euler((math.pi * 0.5, 0, 0), "XYZ"), smooth=False)
    pb.add_box("mat_accent_team", knee_p + Vector((0.05, 0.0, 0.04)), Vector((0.06, 0.07, 0.032)), xf=xf, bevel=0.003)

    # 4. Lower tibia armored leg segment + twin shock piston rods
    tibia_mid = (knee_p + ankle_p) * 0.5
    tibia_dir = (ankle_p - knee_p).normalized()
    tibia_pitch = -math.atan2(tibia_dir.z, tibia_dir.x)
    pb.add_box("mat_hull_titanium", tibia_mid, Vector((0.46, 0.115, 0.125)),
               xf=xf, rot=Euler((0, tibia_pitch, 0), "XYZ"), bevel=0.014, segments=2, uv_scale=1.1)
    pb.add_box("mat_dark_steel", tibia_mid + Vector((-0.04, 0.0, 0.0)), Vector((0.38, 0.132, 0.075)),
               xf=xf, rot=Euler((0, tibia_pitch, 0), "XYZ"), bevel=0.008)
    for sy in (-0.062, 0.062):
        pb.add_strut("mat_dome_frame", knee_p + Vector((0.04, sy, -0.06)), ankle_p + Vector((0.03, sy * 0.8, 0.04)), 0.015, 0.014, segs=6, xf=xf)

    # 5. Ankle gimbal knuckle & wide 3-toed splayed lunar footpad (buried cleanly to z = -0.08)
    pb.add_cylinder("mat_dark_steel", ankle_p, 0.064, 0.064, 0.135, segs=12,
                    xf=xf, rot=Euler((math.pi * 0.5, 0, 0), "XYZ"), smooth=False)
    pb.add_box("mat_dark_steel", foot_p + Vector((0.0, 0.0, -0.03)), Vector((0.18, 0.18, 0.10)), xf=xf, bevel=0.010, segments=2)
    # 3 splayed articulated lunar traction toes
    for t_ang in (0.0, math.radians(125.0), math.radians(-125.0)):
        txf = xf @ Matrix.Translation(foot_p) @ Euler((0, 0, t_ang), "XYZ").to_matrix().to_4x4()
        pb.add_box("mat_dark_steel", Vector((0.11, 0.0, -0.035)), Vector((0.14, 0.075, 0.085)), xf=txf, bevel=0.008)
        pb.add_box("mat_dome_frame", Vector((0.10, 0.0, 0.012)), Vector((0.09, 0.055, 0.022)), xf=txf, bevel=0.003)


def build_crawler_biosphere(mats: dict):
    root = _make_root("CrawlerRoot")
    pb_b = PartBuilder("Mesh", mats)

    # 1. Elevated armored 12-sided aerospace hull chassis (z = 0.22..0.55, R ~ 0.68)
    hull_rot = Euler((0, 0, math.pi / 12.0), "XYZ")
    hull_xf = hull_rot.to_matrix().to_4x4()
    pb_b.add_cylinder("mat_dark_steel", Vector((0, 0, 0.26)), 0.52, 0.64, 0.14, segs=12, rot=hull_rot, smooth=False, uv_scale=0.8)
    pb_b.add_cylinder("mat_hull_titanium", Vector((0, 0, 0.41)), 0.67, 0.68, 0.20, segs=12, rot=hull_rot, smooth=False, uv_scale=0.85)
    pb_b.add_frustum_ring("mat_dome_frame", 0.495, 0.555, 0.58, 0.70, 0.56, 0.68, segs=12, xf=hull_xf, smooth=False)
    # Recessed lower team accent band + dark underside reactor sump
    pb_b.add_cylinder("mat_accent_team", Vector((0, 0, 0.34)), 0.665, 0.665, 0.042, segs=12, rot=hull_rot, smooth=False)
    pb_b.add_cylinder("mat_dark_steel", Vector((0, 0, 0.18)), 0.38, 0.46, 0.08, segs=12, rot=hull_rot, smooth=False)
    pb_b.add_cylinder("mat_3_emissive", Vector((0, 0, 0.135)), 0.16, 0.12, 0.03, segs=12)

    # Front (-Y) armored sensor/hatch module & rear (+Y) thermal radiator pack (matches concept art!)
    f_xf = Euler((0, 0, -math.pi * 0.5), "XYZ").to_matrix().to_4x4()
    pb_b.add_box("mat_hull_titanium", Vector((0.68, 0.0, 0.38)), Vector((0.18, 0.28, 0.24)), xf=f_xf, bevel=0.014, segments=2)
    pb_b.add_box("mat_dark_steel", Vector((0.755, 0.0, 0.38)), Vector((0.06, 0.20, 0.16)), xf=f_xf, bevel=0.008)
    pb_b.add_box("mat_dome_frame", Vector((0.78, 0.0, 0.41)), Vector((0.025, 0.15, 0.045)), xf=f_xf, bevel=0.003)
    pb_b.add_box("mat_3_emissive", Vector((0.785, 0.0, 0.34)), Vector((0.018, 0.12, 0.028)), xf=f_xf)

    r_xf = Euler((0, 0, math.pi * 0.5), "XYZ").to_matrix().to_4x4()
    pb_b.add_box("mat_dark_steel", Vector((0.66, 0.0, 0.39)), Vector((0.16, 0.30, 0.20)), xf=r_xf, bevel=0.012, segments=2)
    pb_b.add_box("mat_gold_foil", Vector((0.72, 0.0, 0.39)), Vector((0.06, 0.22, 0.13)), xf=r_xf, bevel=0.006)

    # 2. Signature Biosphere Opaque Frosted Geodesic Energy Dome (z = 0.53..1.05, R = 0.61)
    # Recessed internal luminous energy core visible softly through the frosted dome glass
    pb_b.add_dome("mat_3_emissive", Vector((0, 0, 0.55)), 0.38, z_scale=0.80, segs=18, rings=6)
    _add_geodesic_dome(pb_b, Vector((0, 0, 0.535)), radius=0.615, z_scale=0.82, subdivisions=2, strut_r=0.0155)
    # Crown turret mounting collar ring at dome apex (z = 1.00..1.06)
    pb_b.add_cylinder("mat_dark_steel", Vector((0, 0, 1.025)), 0.175, 0.155, 0.075, segs=16, smooth=False)
    pb_b.add_torus("mat_dome_frame", Vector((0, 0, 1.055)), 0.155, 0.015, major_segs=18, minor_segs=6)

    # 3. Six Heavy Articulated Mechanical Spider Legs (hexapod layout flanking front sensor hatch at -Y)
    leg_angles = [
        math.radians(-122.0), math.radians(-58.0),
        math.radians(0.0),    math.radians(180.0),
        math.radians(58.0),   math.radians(122.0),
    ]
    for ang in leg_angles:
        _add_crawler_leg(pb_b, ang, chassis_r=0.63, hip_z=0.39)

    body_obj = pb_b.build_object(parent=root)
    body_obj.data.transform(Matrix.Scale(CRAWLER_SCALE, 4))

    # 4. Top-Mounted Twin-Barrel Scouting Micro-Turret (AnimSpinner at z = 1.06 * CRAWLER_SCALE, faces -Y -> Godot +Z!)
    pb_s = PartBuilder("AnimSpinner", mats)
    pb_s.add_cylinder("mat_dark_steel", Vector((0, 0, 0.025)), 0.145, 0.135, 0.055, segs=16, smooth=False)
    pb_s.add_box("mat_hull_titanium", Vector((0.0, 0.03, 0.105)), Vector((0.24, 0.28, 0.135)), bevel=0.016, segments=2, uv_scale=1.2)
    pb_s.add_box("mat_dark_steel", Vector((0.0, 0.07, 0.175)), Vector((0.18, 0.18, 0.045)), bevel=0.008)
    pb_s.add_box("mat_accent_team", Vector((0.0, 0.165, 0.11)), Vector((0.14, 0.022, 0.048)), bevel=0.003)
    # Front sensor visor & twin light autocannon barrels extending along -Y
    pb_s.add_box("mat_3_emissive", Vector((0.0, -0.112, 0.125)), Vector((0.11, 0.018, 0.032)))
    for sx in (-0.062, 0.062):
        pb_s.add_box("mat_dark_steel", Vector((sx, -0.11, 0.095)), Vector((0.052, 0.08, 0.056)), bevel=0.005)
        pb_s.add_strut("mat_dome_frame", Vector((sx, -0.13, 0.095)), Vector((sx, -0.36, 0.115)), 0.018, 0.014, segs=10)
        pb_s.add_strut("mat_dark_steel", Vector((sx, -0.34, 0.113)), Vector((sx, -0.39, 0.118)), 0.021, 0.020, segs=10)

    spin_obj = pb_s.build_object(parent=root, location=Vector((0.0, 0.0, 1.06 * CRAWLER_SCALE)))
    spin_obj.data.transform(Matrix.Scale(CRAWLER_SCALE, 4))
    return root


# =============================================================================
# 2. BIOSPHERE TOWER (01. TOWER — Open lattice radio mast + side dishes + rotating primary radar)
# =============================================================================

def build_tower_biosphere(mats: dict):
    root = _make_root("TowerRoot")
    pb_b = PartBuilder("Mesh", mats)

    # 1. Heavy grounded octagonal comms bunker base + 4 corner buttress stairs/trusses (z = -0.17..0.42)
    oct_rot = Euler((0, 0, math.pi / 8.0), "XYZ")
    oct_xf = oct_rot.to_matrix().to_4x4()
    pb_b.add_cylinder("mat_dark_steel", Vector((0, 0, -0.05)), 0.90, 0.86, 0.24, segs=8, rot=oct_rot, smooth=False, uv_scale=0.7)
    pb_b.add_cylinder("mat_hull_titanium", Vector((0, 0, 0.19)), 0.82, 0.75, 0.36, segs=8, rot=oct_rot, smooth=False, uv_scale=0.8)
    pb_b.add_cylinder("mat_dark_steel", Vector((0, 0, 0.39)), 0.76, 0.71, 0.07, segs=8, rot=oct_rot, smooth=False)
    pb_b.add_frustum_ring("mat_dome_frame", 0.38, 0.435, 0.62, 0.74, 0.62, 0.72, segs=8, xf=oct_xf, smooth=False)

    # Front (-Y) recessed access hatch & side power/telemetry bays
    for k in range(4):
        ang = k * (math.pi * 0.5)
        fxf = Euler((0, 0, ang), "XYZ").to_matrix().to_4x4()
        pb_b.add_box("mat_dark_steel", Vector((0.76, 0.0, 0.17)), Vector((0.12, 0.34, 0.28)), xf=fxf, bevel=0.010)
        if k == 3:
            # Front (-Y) ribbed crew equipment hatch door
            for hz in (0.09, 0.15, 0.21, 0.27):
                pb_b.add_box("mat_dome_frame", Vector((0.815, 0.0, hz)), Vector((0.025, 0.24, 0.026)), xf=fxf, bevel=0.003)
        else:
            pb_b.add_box("mat_accent_team", Vector((0.815, 0.0, 0.22)), Vector((0.024, 0.22, 0.055)), xf=fxf, bevel=0.003)
            pb_b.add_box("mat_3_emissive", Vector((0.815, 0.0, 0.13)), Vector((0.020, 0.16, 0.026)), xf=fxf)

    # 4 heavy diagonal corner stabilizer buttresses with ladder rungs (matches concept art!)
    for k in range(4):
        ang = k * (math.pi * 0.5) + math.pi * 0.25
        cxf = Euler((0, 0, ang), "XYZ").to_matrix().to_4x4()
        # Buried corner anchor shoe
        pb_b.add_box("mat_dark_steel", Vector((0.96, 0.0, -0.05)), Vector((0.26, 0.24, 0.22)), xf=cxf, bevel=0.014, segments=2)
        pb_b.add_box("mat_dome_frame", Vector((0.94, 0.0, 0.075)), Vector((0.18, 0.18, 0.04)), xf=cxf, bevel=0.005)
        # Twin sloped steel truss rails bracing the bunker corner
        for sy in (-0.072, 0.072):
            pb_b.add_strut("mat_dome_frame", Vector((0.93, sy, 0.07)), Vector((0.56, sy * 0.85, 0.44)), 0.022, 0.020, segs=6, xf=cxf)
        for rt in (0.20, 0.42, 0.64, 0.84):
            rx = 0.93 + rt * (0.56 - 0.93)
            rz = 0.07 + rt * (0.44 - 0.07)
            pb_b.add_strut("mat_dark_steel", Vector((rx, -0.068, rz)), Vector((rx, 0.068, rz)), 0.012, 0.012, segs=6, xf=cxf)

    # 2. Tall Tapered 4-Sided Open Steel Lattice Radio Mast (z = 0.41..1.72)
    z_bot = 0.41
    z_top = 1.72
    r_bot = 0.40
    r_top = 0.20
    n_tiers = 5

    def _corner(t_norm: float, k_idx: int) -> Vector:
        r = r_bot + (r_top - r_bot) * t_norm
        z = z_bot + (z_top - z_bot) * t_norm
        ang = k_idx * (math.pi * 0.5) + math.pi * 0.25
        return Vector((math.cos(ang) * r, math.sin(ang) * r, z))

    # 4 continuous tapered steel corner legs
    for k in range(4):
        pb_b.add_strut("mat_dark_steel", _corner(0.0, k), _corner(1.0, k), 0.042, 0.028, segs=8, smooth=False)
        pb_b.add_strut("mat_dome_frame", _corner(0.0, k) * 1.03, _corner(1.0, k) * 1.03, 0.018, 0.014, segs=6, smooth=False)

    # 5 tiers of crisp horizontal girts + X-bracing diagonals on all 4 faces
    for ti in range(n_tiers):
        t0 = ti / float(n_tiers)
        t1 = (ti + 1) / float(n_tiers)
        for k in range(4):
            nk = (k + 1) % 4
            p00 = _corner(t0, k)
            p01 = _corner(t0, nk)
            p10 = _corner(t1, k)
            p11 = _corner(t1, nk)
            # Horizontal top girt for this tier
            pb_b.add_strut("mat_dark_steel", p10, p11, 0.020, 0.020, segs=6)
            # X-brace diagonals
            pb_b.add_strut("mat_dome_frame", p00, p11, 0.013, 0.013, segs=6)
            pb_b.add_strut("mat_dome_frame", p01, p10, 0.013, 0.013, segs=6)

    # Internal vertical armored signal waveguide riser column up the center of the lattice
    pb_b.add_cylinder("mat_dark_steel", Vector((0, 0, (z_bot + z_top) * 0.5)), 0.068, 0.052, z_top - z_bot, segs=12)
    pb_b.add_cylinder("mat_gold_foil", Vector((0, 0, 0.85)), 0.078, 0.072, 0.34, segs=12)

    # 3. Twin Side-Mounted Parabolic Relay Dishes on upper lattice outriggers (z = 1.36, -X & +X)
    for side in (-1.0, 1.0):
        arm_y = 0.0
        arm_z = 1.36
        pb_b.add_strut("mat_dark_steel", Vector((side * 0.14, arm_y, arm_z)), Vector((side * 0.44, arm_y, arm_z)), 0.030, 0.026, segs=8)
        pb_b.add_strut("mat_dome_frame", Vector((side * 0.24, arm_y, arm_z - 0.16)), Vector((side * 0.42, arm_y, arm_z)), 0.015, 0.014, segs=6)
        # Outward-facing concave parabolic relay dish (local +Z aligned with side * +X)
        dish_rot = Euler((0.0, side * math.radians(82.0), 0.0), "XYZ")
        _add_parabolic_dish(pb_b, Vector((side * 0.46, 0.0, arm_z)), radius=0.25, depth=0.08,
                            rot=dish_rot, segs=20, feed_len=0.18, with_tripod=True)

    # 4. Upper Octagonal Cap Deck & Turret Bearing Collar (z = 1.70..1.82)
    pb_b.add_cylinder("mat_hull_titanium", Vector((0, 0, 1.74)), 0.34, 0.36, 0.085, segs=8, rot=oct_rot, smooth=False)
    pb_b.add_frustum_ring("mat_dome_frame", 1.755, 1.80, 0.29, 0.36, 0.29, 0.35, segs=8, xf=oct_xf, smooth=False)
    pb_b.add_torus("mat_3_emissive", Vector((0, 0, 1.795)), 0.27, 0.012, major_segs=24, minor_segs=6)
    pb_b.add_cylinder("mat_dark_steel", Vector((0, 0, 1.80)), 0.25, 0.22, 0.05, segs=16)

    pb_b.build_object(parent=root)

    # 5. Rotating Primary Parabolic Radar Dish + Counterweight Optic + Beacon Mast (AnimSpinner at z = 1.82, faces -Y -> Godot +Z!)
    pb_s = PartBuilder("AnimSpinner", mats)
    # Swivel pedestal & twin gimbal yoke arms
    pb_s.add_cylinder("mat_dark_steel", Vector((0, 0, 0.06)), 0.16, 0.13, 0.14, segs=16, smooth=False)
    for sx in (-0.11, 0.11):
        pb_s.add_box("mat_hull_titanium", Vector((sx, 0.02, 0.19)), Vector((0.055, 0.14, 0.20)), bevel=0.008)
        pb_s.add_cylinder("mat_dome_frame", Vector((sx * 1.25, 0.02, 0.25)), 0.042, 0.042, 0.04, segs=12,
                          rot=Euler((0, math.pi * 0.5, 0), "XYZ"))
    # Rear counterweight electronics drum + glowing spotlight optic lens facing -Y
    pb_s.add_box("mat_dark_steel", Vector((0.0, 0.16, 0.24)), Vector((0.18, 0.22, 0.15)), bevel=0.012, segments=2)
    pb_s.add_box("mat_accent_team", Vector((0.0, 0.27, 0.24)), Vector((0.12, 0.022, 0.065)), bevel=0.003)
    pb_s.add_cylinder("mat_dark_steel", Vector((-0.14, 0.10, 0.26)), 0.056, 0.056, 0.12, segs=14,
                      rot=Euler((math.pi * 0.5, 0.0, 0.0), "XYZ"))
    pb_s.add_cylinder("mat_3_emissive", Vector((-0.14, 0.035, 0.26)), 0.042, 0.042, 0.022, segs=12,
                      rot=Euler((math.pi * 0.5, 0.0, 0.0), "XYZ"))

    # Large primary concave NASA radar dish tilted upward ~20° facing Blender -Y (-> Godot +Z)!
    # Check: rot_x(+70 deg) @ (0, 0, 1) = (0, -sin(70), cos(70)) = (0, -0.94, +0.34) -> faces -Y, pitched UP 20°!
    main_dish_rot = Euler((math.radians(70.0), 0.0, 0.0), "XYZ")
    _add_parabolic_dish(pb_s, Vector((0.0, -0.08, 0.34)), radius=0.40, depth=0.135,
                        rot=main_dish_rot, segs=28, feed_len=0.34, with_tripod=True)

    # Tall slender aviation whip antenna mast with glowing beacon tip on rear counterweight
    pb_s.add_strut("mat_dome_frame", Vector((-0.11, 0.20, 0.30)), Vector((-0.11, 0.20, 0.92)), 0.012, 0.006, segs=8)
    pb_s.add_dome("mat_3_emissive", Vector((-0.11, 0.20, 0.93)), 0.026, z_scale=1.2, segs=10, rings=5, lat_min=-math.pi * 0.5)

    pb_s.build_object(parent=root, location=Vector((0.0, 0.0, 1.82)))
    return root


# =============================================================================
# 3. BIOSPHERE PYLON (02. PYLON — Tesla capacitor plinth + copper coil + 4 plasma rings + orb & horns)
# =============================================================================

def build_pylon_biosphere(mats: dict):
    root = _make_root("PylonRoot")
    pb_b = PartBuilder("Mesh", mats)

    # 1. Unified Solstice Biosphere Circular White-Titanium Foundation Plinth (matches Shield / Anti-Air / Defense / Offense)
    add_biosphere_base(pb_b, radius=0.96, top_z=0.38, legs=4, has_conduit=True)

    # Sleek Biosphere inner recessed dark-steel reactor socket + glowing energy seam + brushed collar
    pb_b.add_cylinder("mat_dark_steel", Vector((0, 0, 0.39)), 0.66, 0.56, 0.12, segs=32, uv_scale=0.75)
    pb_b.add_torus("mat_3_emissive", Vector((0, 0, 0.375)), 0.62, 0.014, major_segs=32, minor_segs=6)
    pb_b.add_frustum_ring("mat_hull_titanium", 0.41, 0.51, 0.31, 0.52, 0.28, 0.42, segs=32, uv_scale=0.75)
    pb_b.add_frustum_ring("mat_dome_frame", 0.49, 0.54, 0.24, 0.41, 0.23, 0.38, segs=28)

    # 4 compact gold-Kapton MLI capacitor cells at diagonal slots (signature Hub 1 visual language!)
    for k in range(4):
        d_ang = k * (math.pi * 0.5) + math.pi * 0.25
        dxf = Euler((0, 0, d_ang), "XYZ").to_matrix().to_4x4()
        pb_b.add_cylinder("mat_gold_foil", Vector((0.57, 0.0, 0.45)), 0.11, 0.11, 0.20, segs=18, xf=dxf)
        for cz in (0.37, 0.52):
            pb_b.add_frustum_ring("mat_dark_steel", cz - 0.014, cz + 0.014, 0.09, 0.128, 0.09, 0.128, segs=18, xf=dxf)
        pb_b.add_cylinder("mat_hull_titanium", Vector((0.57, 0.0, 0.56)), 0.116, 0.082, 0.055, segs=18, xf=dxf)
        pb_b.add_strut("mat_dome_frame", Vector((0.49, 0.0, 0.51)), Vector((0.34, 0.0, 0.48)), 0.018, 0.015, segs=8, xf=dxf)

    # 4 sleek beveled white-titanium coil-mounting buttress fins at cardinal axes bracing the Tesla column
    for k in range(4):
        ang = k * (math.pi * 0.5)
        xf = Euler((0, 0, ang), "XYZ").to_matrix().to_4x4()
        pb_b.add_tapered_prism(
            "mat_hull_titanium",
            Vector((0.30, 0.0, 0.42)), Vector((0.32, 0.0, 0.56)), 0.11, 0.09,
            Vector((0.72, 0.0, 0.34)), Vector((0.68, 0.0, 0.44)), 0.15, 0.12,
            Vector((0.0, 1.0, 0.0)), xf=xf, bevel=0.010, segments=2, uv_scale=0.9,
        )
        pb_b.add_box("mat_accent_team", Vector((0.52, 0.0, 0.48)), Vector((0.18, 0.048, 0.028)),
                     xf=xf, rot=Euler((0, math.radians(18), 0), "XYZ"), bevel=0.003)
        pb_b.add_box("mat_dark_steel", Vector((0.71, 0.0, 0.37)), Vector((0.09, 0.12, 0.08)), xf=xf, bevel=0.008)

    # 2. Central Copper-Wound Tesla Primary Column (z = 0.52..1.36)
    pb_b.add_cylinder("mat_dark_steel", Vector((0, 0, 0.94)), 0.165, 0.145, 0.86, segs=20)
    # 14 stacked gleaming copper-gold induction coil windings
    for wi in range(14):
        wz = 0.56 + wi * 0.056
        wr = 0.205 - wi * 0.0022
        pb_b.add_torus("mat_gold_foil", Vector((0, 0, wz)), wr, 0.024, major_segs=24, minor_segs=8)

    # 3. Four Graduated Glowing Concentric Plasma Toroid Rings + Brushed-Steel Standoffs (z = 0.64..1.24)
    ring_specs = [
        (0.64, 0.49),
        (0.84, 0.43),
        (1.04, 0.37),
        (1.24, 0.31),
    ]
    for rz, rr in ring_specs:
        # Glowing team-colored plasma toroid ring with brushed steel inner core band
        pb_b.add_torus("mat_3_emissive", Vector((0, 0, rz)), rr, 0.028, major_segs=32, minor_segs=10)
        pb_b.add_torus("mat_dome_frame", Vector((0, 0, rz)), rr - 0.018, 0.012, major_segs=28, minor_segs=6)
        # 4 slender dark-steel standoff arms anchoring each ring to the central column
        for k in range(4):
            ang = k * (math.pi * 0.5)
            sxf = Euler((0, 0, ang), "XYZ").to_matrix().to_4x4()
            pb_b.add_strut("mat_dark_steel", Vector((0.18, 0.0, rz - 0.015)), Vector((rr - 0.02, 0.0, rz)), 0.014, 0.011, segs=6, xf=sxf)

    # 4. Crown Emitter Cradle Cup + Twin Outward-Angled Ceramic-Insulator Spark Horns (z = 1.32..1.86)
    pb_b.add_cylinder("mat_dark_steel", Vector((0, 0, 1.36)), 0.24, 0.28, 0.12, segs=20, smooth=False)
    pb_b.add_frustum_ring("mat_dome_frame", 1.36, 1.45, 0.21, 0.29, 0.24, 0.31, segs=20)
    # 4 curved brushed-steel cradle prongs cupping the floating plasma sphere
    for k in range(4):
        ang = k * (math.pi * 0.5) + math.pi * 0.25
        pxf = Euler((0, 0, ang), "XYZ").to_matrix().to_4x4()
        pb_b.add_strut("mat_dome_frame", Vector((0.24, 0.0, 1.40)), Vector((0.30, 0.0, 1.54)), 0.022, 0.016, segs=8, xf=pxf)

    # Twin angled ceramic-insulator discharge horns on left (-X) & right (+X) flanking the plasma orb!
    for side in (-1.0, 1.0):
        base_h = Vector((side * 0.23, 0.0, 1.44))
        tip_h = Vector((side * 0.39, 0.0, 1.82))
        pb_b.add_strut("mat_dark_steel", base_h, tip_h, 0.022, 0.014, segs=10)
        # 5 stacked ribbed ceramic insulator discs along each horn
        horn_dir = (tip_h - base_h).normalized()
        horn_rot = horn_dir.to_track_quat("Z", "X").to_euler()
        for di in range(5):
            dt = 0.18 + di * 0.155
            dp = base_h.lerp(tip_h, dt)
            dr = 0.056 - di * 0.005
            pb_b.add_cylinder("mat_hull_titanium", dp, dr, dr * 0.92, 0.024, segs=14, rot=horn_rot, smooth=False)
        # Luminous discharge corona sphere at each horn tip
        pb_b.add_dome("mat_3_emissive", tip_h + horn_dir * 0.03, 0.044, z_scale=1.0, segs=12, rings=6, lat_min=-math.pi * 0.5)

    pb_b.build_object(parent=root)

    # 5. Rotating Luminous Plasma Orb & Energy Gyro Ring (AnimSpinner at z = 1.54)
    pb_s = PartBuilder("AnimSpinner", mats)
    # Bright core sphere inside frosted pulsing plasma glass outer shell
    pb_s.add_dome("mat_3_emissive", Vector((0, 0, 0.0)), 0.145, z_scale=1.0, segs=18, rings=8, lat_min=-math.pi * 0.5)
    pb_s.add_dome("mat_dome_glass", Vector((0, 0, 0.0)), 0.225, z_scale=1.0, segs=22, rings=10, lat_min=-math.pi * 0.5)
    # Tilted fast-spinning magnetic containment arc rings hugging the orb
    pb_s.add_torus("mat_3_emissive", Vector((0, 0, 0.0)), 0.245, 0.012, major_segs=24, minor_segs=6,
                   rot=Euler((math.radians(38), math.radians(22), 0.0), "XYZ"))
    pb_s.add_torus("mat_dome_frame", Vector((0, 0, 0.0)), 0.255, 0.010, major_segs=24, minor_segs=6,
                   rot=Euler((math.radians(-42), math.radians(30), 0.0), "XYZ"))

    pb_s.build_object(parent=root, location=Vector((0.0, 0.0, 1.54)))
    return root


# =============================================================================
# MAIN EXPORT & OPTIONAL CYCLES PREVIEW
# =============================================================================

def main():
    assets = [
        ("crawler", build_crawler_biosphere, Vector((2.20, -2.70, 1.85)) * CRAWLER_SCALE, Vector((0.0, 0.0, 0.52 * CRAWLER_SCALE))),
        ("tower",   build_tower_biosphere,   Vector((2.75, -3.55, 2.35)), Vector((0.0, 0.0, 1.15))),
        ("pylon",   build_pylon_biosphere,   Vector((2.45, -3.15, 2.10)), Vector((0.0, 0.0, 0.92))),
    ]
    for stem, builder, cloc, tgt in assets:
        clear_scene()
        mats = create_biosphere_materials()
        builder(mats)
        export_glb_and_blend(stem)
        if RENDER_PREVIEWS:
            out_png = os.path.join(PREVIEW_DIR, f"{stem}_preview.png")
            render_closeup_preview(stem, builder, False, out_png, cam_loc=cloc, target=tgt, res_x=640, res_y=640, samples=24)


if __name__ == "__main__":
    main()
