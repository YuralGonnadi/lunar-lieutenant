"""
Hub 2 (Vulcan Ironworks) Hero Shield Generator Package:
  1. assets/models/shield_ironworks.{blend,glb}       (Armored octagonal plinth + 4-sided pyramid truss + rotating crystal core)
  2. assets/models/shield_pylon_ironworks.{blend,glb} (Angular triangular buttress-pylon, faces -Y -> Godot +Z inward)

Reuses the shared unit-radius geodesic dome: assets/meshes/shield_geodesic_dome.tres
with shaders/shield_geodesic_dome.gdshader (material mat_shield_dome_ironworks.tres).

Run via:
  "C:\Program Files\Blender Foundation\Blender 5.0\blender.exe" --background --python tools/build_shield_ironworks.py -- --render-previews
"""

import math
import os
import sys
import bpy
import bmesh
from mathutils import Vector, Matrix, Euler

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from ll_blender_kit import (
    PartBuilder, PREVIEW_DIR, _make_pbr, add_ironworks_base, clear_scene,
    create_ironworks_materials, export_glb_and_blend, render_closeup_preview,
)

ARGV = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
RENDER_PREVIEWS = "--render-previews" in ARGV


def _make_root(name: str):
    r = bpy.data.objects.new(name, None)
    bpy.context.scene.collection.objects.link(r)
    return r


def _add_tri_panel(pb: PartBuilder, mat_name: str, p0: Vector, p1: Vector, p2: Vector,
                   thickness: float = 0.036, xf: Matrix = None, uv_scale: float = 1.0):
    """Adds a clean solid triangular slab between p0, p1, p2 extruded along face normal."""
    n = (p1 - p0).cross(p2 - p0)
    if n.length < 1e-6:
        return
    n.normalize()
    ht = thickness * 0.5
    off = n * ht
    front = [p0 + off, p1 + off, p2 + off]
    back = [p0 - off, p1 - off, p2 - off]
    if xf is not None:
        front = [xf @ p for p in front]
        back = [xf @ p for p in back]
    vf = [pb.bm.verts.new(p) for p in front]
    vb = [pb.bm.verts.new(p) for p in back]
    faces = [
        pb.bm.faces.new((vf[0], vf[1], vf[2])),
        pb.bm.faces.new((vb[2], vb[1], vb[0])),
        pb.bm.faces.new((vf[0], vb[0], vb[1], vf[1])),
        pb.bm.faces.new((vf[1], vb[1], vb[2], vf[2])),
        pb.bm.faces.new((vf[2], vb[2], vb[0], vf[0])),
    ]
    bmesh.ops.recalc_face_normals(pb.bm, faces=faces)
    mi = pb._get_mat_index(mat_name)
    pb._tag_box_uv(faces, mi, uv_scale=uv_scale, smooth=False)


def _add_octa_diamond(pb: PartBuilder, mat_name: str, center: Vector, rx: float, ry: float, rz: float,
                      xf: Matrix = None, rot: Euler = None, uv_scale: float = 1.2):
    """Adds a crisp faceted octahedral energy diamond crystal."""
    local_xf = Matrix.Translation(center) @ (rot.to_matrix().to_4x4() if rot else Matrix.Identity(4))
    full_xf = (xf @ local_xf) if xf is not None else local_xf
    pts = [
        Vector((0.0, 0.0, rz)),
        Vector((0.0, 0.0, -rz)),
        Vector((rx, 0.0, 0.0)),
        Vector((0.0, ry, 0.0)),
        Vector((-rx, 0.0, 0.0)),
        Vector((0.0, -ry, 0.0)),
    ]
    vs = [pb.bm.verts.new(full_xf @ p) for p in pts]
    tris = [
        (0, 2, 3), (0, 3, 4), (0, 4, 5), (0, 5, 2),
        (1, 3, 2), (1, 4, 3), (1, 5, 4), (1, 2, 5),
    ]
    faces = [pb.bm.faces.new([vs[i] for i in t]) for t in tris]
    bmesh.ops.recalc_face_normals(pb.bm, faces=faces)
    mi = pb._get_mat_index(mat_name)
    pb._tag_box_uv(faces, mi, uv_scale=uv_scale, smooth=False)


# =============================================================================
# 1. CENTRAL IRONWORKS HERO SHIELD GENERATOR (OCTAGONAL PLINTH + PYRAMID TRUSS)
# =============================================================================

def build_shield_generator_ironworks(mats: dict):
    if "mat_dome_glass" not in mats:
        mats = dict(mats)
        mats["mat_dome_glass"] = _make_pbr(
            "mat_dome_glass", (0.24, 0.14, 0.08), 0.15, 0.18,
            emission_col=(1.0, 0.54, 0.12), emission_strength=0.85,
            coat_weight=0.95, coat_rough=0.05,
        )
    root = _make_root("ShieldIronworksRoot")
    pb_b = PartBuilder("Mesh", mats)

    # 1. Armored octagonal charcoal fortress plinth (buried to z=-0.17)
    add_ironworks_base(pb_b, radius=1.02, top_z=0.36, buttresses=8)

    # 2. Heavy stepped front (-Y) power conduit intake housing matching concept art
    c_xf = Euler((0, 0, -math.pi * 0.5), "XYZ").to_matrix().to_4x4()
    pb_b.add_box("mat_citadel_armor", Vector((1.03, 0.0, 0.14)), Vector((0.32, 0.42, 0.34)),
                 xf=c_xf, bevel=0.020, segments=2, uv_scale=0.80)
    pb_b.add_box("mat_dark_steel", Vector((1.10, 0.0, 0.12)), Vector((0.22, 0.34, 0.28)),
                 xf=c_xf, bevel=0.015, segments=2)
    pb_b.add_box("mat_dome_frame", Vector((1.16, 0.0, 0.13)), Vector((0.08, 0.30, 0.24)),
                 xf=c_xf, bevel=0.010, segments=2)
    pb_b.add_cylinder("mat_dark_steel", Vector((1.18, 0.0, 0.13)), 0.115, 0.105, 0.10, segs=20,
                      xf=c_xf, rot=Euler((0, math.pi * 0.5, 0), "XYZ"), smooth=False)
    pb_b.add_torus("mat_dome_frame", Vector((1.215, 0.0, 0.13)), 0.095, 0.016, major_segs=20, minor_segs=8,
                   xf=c_xf, rot=Euler((0, math.pi * 0.5, 0), "XYZ"))
    pb_b.add_cylinder("mat_3_emissive", Vector((1.225, 0.0, 0.13)), 0.076, 0.076, 0.032, segs=18,
                      xf=c_xf, rot=Euler((0, math.pi * 0.5, 0), "XYZ"))
    pb_b.add_box("mat_accent_team", Vector((1.06, 0.0, 0.28)), Vector((0.18, 0.26, 0.036)),
                 xf=c_xf, bevel=0.005)
    # Side gusset clamps flanking intake socket
    for sy in (-0.21, 0.21):
        pb_b.add_box("mat_citadel_armor", Vector((1.01, sy, 0.10)), Vector((0.22, 0.06, 0.22)),
                     xf=c_xf, bevel=0.008)
        pb_b.add_cylinder("mat_dome_frame", Vector((1.06, sy, 0.215)), 0.016, 0.016, 0.025, segs=6, xf=c_xf)

    # 3. Sunken octagonal/square beveled projector collar & recessed energy basin
    oct_rot = Euler((0, 0, math.pi / 8.0), "XYZ")
    pb_b.add_frustum_ring("mat_citadel_armor", 0.32, 0.44, 0.48, 0.66, 0.44, 0.58,
                          segs=4, xf=Euler((0, 0, math.pi * 0.25), "XYZ").to_matrix().to_4x4(),
                          smooth=False, uv_scale=0.80)
    pb_b.add_frustum_ring("mat_dome_frame", 0.415, 0.455, 0.425, 0.505, 0.415, 0.485,
                          segs=4, xf=Euler((0, 0, math.pi * 0.25), "XYZ").to_matrix().to_4x4(),
                          smooth=False)
    pb_b.add_cylinder("mat_dark_steel", Vector((0, 0, 0.35)), 0.52, 0.48, 0.08, segs=8, rot=oct_rot, smooth=False)
    pb_b.add_cylinder("mat_3_emissive", Vector((0, 0, 0.388)), 0.34, 0.32, 0.028, segs=4,
                      rot=Euler((0, 0, math.pi * 0.25), "XYZ"), smooth=False)

    # 4 armored corner conduits + glowing diagonal busbars feeding pyramid feet
    for k in range(4):
        ang = k * (math.pi * 0.5) + math.pi * 0.25
        xf = Euler((0, 0, ang), "XYZ").to_matrix().to_4x4()
        pb_b.add_box("mat_dark_steel", Vector((0.68, 0.0, 0.355)), Vector((0.28, 0.14, 0.07)),
                     xf=xf, bevel=0.008)
        pb_b.add_box("mat_3_emissive", Vector((0.65, 0.0, 0.385)), Vector((0.22, 0.042, 0.022)), xf=xf)
        # Anchor bracket pad under each pyramid leg
        pb_b.add_box("mat_dark_steel", Vector((0.58, 0.0, 0.38)), Vector((0.18, 0.20, 0.10)),
                     xf=xf, bevel=0.012, segments=2)
        pb_b.add_box("mat_accent_team", Vector((0.655, 0.0, 0.39)), Vector((0.036, 0.12, 0.055)),
                     xf=xf, bevel=0.004)
        for sy in (-0.085, 0.085):
            pb_b.add_cylinder("mat_dome_frame", Vector((0.61, sy, 0.435)), 0.015, 0.015, 0.024, segs=6, xf=xf)

    # 4. Outer low armored curb rail around upper deck with 4 corner heat-sink louvers
    for k in range(4):
        ang = k * (math.pi * 0.5)
        xf = Euler((0, 0, ang), "XYZ").to_matrix().to_4x4()
        pb_b.add_box("mat_citadel_armor", Vector((0.62, 0.0, 0.39)), Vector((0.10, 0.52, 0.08)),
                     xf=xf, bevel=0.010, segments=2)
        pb_b.add_box("mat_dark_steel", Vector((0.66, 0.0, 0.39)), Vector((0.04, 0.34, 0.046)), xf=xf)
        pb_b.add_box("mat_3_emissive", Vector((0.675, 0.0, 0.39)), Vector((0.016, 0.28, 0.020)), xf=xf)

    # 5. Four-sided armored pyramid truss cage (z=0.38..1.24)
    r_base = 0.58
    r_top = 0.135
    z_base = 0.38
    z_top = 1.15

    # Corner ridge ribs + brushed outer ridge spines
    for k in range(4):
        ang = k * (math.pi * 0.5) + math.pi * 0.25
        xf = Euler((0, 0, ang), "XYZ").to_matrix().to_4x4()
        p_b_in = Vector((r_base - 0.10, 0.0, z_base))
        p_b_out = Vector((r_base + 0.04, 0.0, z_base + 0.06))
        p_t_in = Vector((r_top - 0.04, 0.0, z_top - 0.05))
        p_t_out = Vector((r_top + 0.03, 0.0, z_top))
        pb_b.add_tapered_prism(
            "mat_citadel_armor",
            p_b_in, p_b_out, 0.145, 0.115,
            p_t_in, p_t_out, 0.095, 0.072,
            Vector((0.0, 1.0, 0.0)), xf=xf, bevel=0.012, segments=2, uv_scale=0.85,
        )
        # Brushed steel spine rail running up outer corner edge
        pb_b.add_strut("mat_dome_frame", Vector((r_base + 0.05, 0.0, z_base + 0.06)),
                       Vector((r_top + 0.035, 0.0, z_top)), 0.024, 0.018, segs=8, xf=xf)
        # Mid-height riveted collar clamp on each diagonal leg
        mid_r = (r_base + r_top) * 0.5 + 0.015
        mid_z = (z_base + z_top) * 0.5
        pb_b.add_box("mat_dark_steel", Vector((mid_r, 0.0, mid_z)), Vector((0.10, 0.13, 0.065)),
                     xf=xf, rot=Euler((0, math.radians(-30), 0), "XYZ"), bevel=0.008)
        pb_b.add_box("mat_accent_team", Vector((mid_r + 0.042, 0.0, mid_z)), Vector((0.02, 0.082, 0.034)),
                     xf=xf, rot=Euler((0, math.radians(-30), 0), "XYZ"))

    # 4 recessed triangular aperture frames, frosted glass panels, & emissive vertical slits
    f_r_b = r_base * math.cos(math.pi * 0.25)  # ~0.41
    f_r_t = r_top * math.cos(math.pi * 0.25)   # ~0.095
    f_w_b = f_r_b * 0.88
    f_w_t = f_r_t * 0.86
    for k in range(4):
        ang = k * (math.pi * 0.5)
        xf = Euler((0, 0, ang), "XYZ").to_matrix().to_4x4()
        # Horizontal lower armored cross-beam & dark inner sill
        pb_b.add_box("mat_citadel_armor", Vector((f_r_b + 0.01, 0.0, z_base + 0.075)),
                     Vector((0.095, f_w_b * 2.02, 0.075)), xf=xf, bevel=0.009)
        pb_b.add_box("mat_dome_frame", Vector((f_r_b + 0.055, 0.0, z_base + 0.085)),
                     Vector((0.024, f_w_b * 1.72, 0.030)), xf=xf, bevel=0.004)
        # Upper horizontal tie-bar framing the glowing window top
        pb_b.add_box("mat_dark_steel", Vector((f_r_t + 0.05, 0.0, z_top - 0.14)),
                     Vector((0.065, f_w_t * 2.4 + 0.10, 0.05)), xf=xf, bevel=0.006)
        # Recessed frosted-glass triangular pane tucked slightly inside the ribs
        g_p0 = Vector((f_r_b - 0.036, -f_w_b + 0.02, z_base + 0.10))
        g_p1 = Vector((f_r_b - 0.036,  f_w_b - 0.02, z_base + 0.10))
        g_p2 = Vector((f_r_t - 0.018,  0.0,          z_top - 0.07))
        _add_tri_panel(pb_b, "mat_dome_glass", g_p0, g_p1, g_p2, thickness=0.026, xf=xf, uv_scale=1.1)
        # Vertical emissive energy core slit bar glowing behind the frosted glass center
        pb_b.add_strut("mat_3_emissive",
                       Vector((f_r_b - 0.095, 0.0, z_base + 0.14)),
                       Vector((f_r_t - 0.065, 0.0, z_top - 0.16)),
                       0.026, 0.014, segs=8, xf=xf)
        # Delicate central vertical truss mullion sitting cleanly IN FRONT of the glass
        pb_b.add_strut("mat_dome_frame",
                       Vector((f_r_b + 0.008, 0.0, z_base + 0.10)),
                       Vector((f_r_t + 0.016, 0.0, z_top - 0.08)),
                       0.014, 0.010, segs=6, xf=xf)

    # 6. Armored apex emitter crown & luminous crystal peak (z=1.13..1.30)
    pb_b.add_cylinder("mat_dark_steel", Vector((0, 0, 1.155)), 0.19, 0.14, 0.09, segs=4,
                      rot=Euler((0, 0, math.pi * 0.25), "XYZ"), smooth=False)
    pb_b.add_frustum_ring("mat_dome_frame", 1.14, 1.19, 0.11, 0.195, 0.09, 0.16,
                          segs=4, xf=Euler((0, 0, math.pi * 0.25), "XYZ").to_matrix().to_4x4(), smooth=False)
    pb_b.add_cylinder("mat_citadel_armor", Vector((0, 0, 1.215)), 0.115, 0.068, 0.065, segs=4,
                      rot=Euler((0, 0, math.pi * 0.25), "XYZ"), smooth=False)
    _add_octa_diamond(pb_b, "mat_3_emissive", Vector((0, 0, 1.285)), 0.062, 0.062, 0.095)

    pb_b.build_object(parent=root)

    # 7. Internal rotating energy prism core (AnimSpinner at z=0.68)
    pb_s = PartBuilder("AnimSpinner", mats)
    _add_octa_diamond(pb_s, "mat_3_emissive", Vector((0, 0, 0.0)), 0.135, 0.135, 0.24)
    pb_s.add_torus("mat_dome_frame", Vector((0, 0, -0.02)), 0.20, 0.022, major_segs=16, minor_segs=6)
    pb_s.add_torus("mat_3_emissive", Vector((0, 0, 0.0)), 0.175, 0.013, major_segs=16, minor_segs=6,
                   rot=Euler((math.radians(48), math.radians(18), 0), "XYZ"))
    for k in range(4):
        ang = k * (math.pi * 0.5)
        xf = Euler((0, 0, ang), "XYZ").to_matrix().to_4x4()
        pb_s.add_box("mat_dark_steel", Vector((0.18, 0.0, -0.02)), Vector((0.055, 0.032, 0.14)), xf=xf, bevel=0.004)
        pb_s.add_box("mat_3_emissive", Vector((0.205, 0.0, -0.02)), Vector((0.016, 0.018, 0.10)), xf=xf)

    pb_s.build_object(parent=root, location=Vector((0.0, 0.0, 0.68)))
    return root


# =============================================================================
# 2. PERIMETER TRIANGULAR ARMORED BUTTRESS-PYLON (Faces -Y -> Godot +Z inward)
# =============================================================================

def build_shield_pylon_ironworks(mats: dict):
    root = _make_root("ShieldPylonIronworksRoot")
    pb = PartBuilder("Mesh", mats)

    # 1. Deeply buried wide trapezoidal armored anchor footing (z=-0.24..0.06)
    pb.add_box("mat_dark_steel", Vector((0.0, 0.02, -0.09)), Vector((0.84, 0.72, 0.30)),
               bevel=0.022, segments=2, uv_scale=0.80)
    pb.add_box("mat_citadel_armor", Vector((0.0, 0.0, 0.05)), Vector((0.78, 0.62, 0.10)),
               bevel=0.014, segments=2, uv_scale=0.85)
    # 4 heavy bolted anchor lugs locking into the regolith
    for sx in (-0.34, 0.34):
        for sy in (-0.28, 0.28):
            pb.add_box("mat_dark_steel", Vector((sx, sy, -0.05)), Vector((0.18, 0.18, 0.26)),
                       bevel=0.012, segments=2)
            pb.add_box("mat_dome_frame", Vector((sx, sy, 0.09)), Vector((0.12, 0.12, 0.045)), bevel=0.006)
            pb.add_cylinder("mat_dark_steel", Vector((sx, sy, 0.12)), 0.022, 0.022, 0.026, segs=6)

    # 2. Brutalist angular triangular armored buttress wedge leaning inward toward -Y
    # Outer sloped triangular armor core spine (thick wedge tapering sharply to apex at z=1.10, y=-0.22)
    pb.add_tapered_prism(
        "mat_citadel_armor",
        Vector((0.0, -0.24, 0.04)), Vector((0.0, 0.30, 0.04)), 0.76, 0.64,
        Vector((0.0, -0.22, 1.06)), Vector((0.0, -0.04, 1.06)), 0.16, 0.14,
        Vector((1.0, 0.0, 0.0)), bevel=0.018, segments=2, uv_scale=0.85,
    )

    # Crisp beveled left & right sloped triangular armor cheek ribs
    for side in (-1.0, 1.0):
        pb.add_tapered_prism(
            "mat_dome_frame",
            Vector((side * 0.37, -0.25, 0.05)), Vector((side * 0.31, 0.29, 0.05)), 0.095, 0.085,
            Vector((side * 0.085, -0.22, 1.07)), Vector((side * 0.065, -0.03, 1.07)), 0.062, 0.055,
            Vector((1.0, 0.0, 0.0)), bevel=0.008, segments=2,
        )
        # Outer diagonal brushed ridge rail matching sharp silhouette highlights in concept art
        pb.add_strut("mat_dome_frame", Vector((side * 0.35, 0.31, 0.06)),
                     Vector((side * 0.075, -0.01, 1.07)), 0.026, 0.018, segs=8)
        pb.add_strut("mat_dome_frame", Vector((side * 0.39, -0.25, 0.06)),
                     Vector((side * 0.085, -0.22, 1.07)), 0.024, 0.018, segs=8)
        # Lower bolted gusset fin stabilizing each triangular corner
        pb.add_fin("mat_dark_steel", 0.34, 0.48, 0.0, 0.26, -0.08, 0.08, 0.08,
                   xf=Euler((0, 0, 0.0 if side > 0 else math.pi), "XYZ").to_matrix().to_4x4())

    # 3. Deeply recessed dark-steel triangular core bays + glowing diamond emitter on BOTH faces!
    # Outward (+Y) sloped face: base y=+0.30, z=0.14 -> apex y=-0.02, z=0.98
    out_p0 = Vector((-0.24, 0.31, 0.14))
    out_p1 = Vector(( 0.24, 0.31, 0.14))
    out_p2 = Vector(( 0.00, -0.01, 0.96))
    _add_tri_panel(pb, "mat_dark_steel", out_p0, out_p1, out_p2, thickness=0.055, uv_scale=1.0)
    # Recessed lower team accent bar on outward (+Y) face
    pb.add_box("mat_accent_team", Vector((0.0, 0.33, 0.145)), Vector((0.36, 0.030, 0.044)),
               rot=Euler((math.radians(-21), 0, 0), "XYZ"), bevel=0.004)
    # Luminous faceted diamond crystal core embedded cleanly on outward triangular bay
    out_nrm = Vector((0.0, 0.933, 0.358))  # perpendicular to sloped outward face (-21 deg)
    out_mid = Vector((0.0, 0.228, 0.42))
    out_face_rot = Euler((math.radians(-21), 0, 0), "XYZ")
    _add_octa_diamond(pb, "mat_dark_steel", out_mid + out_nrm * 0.018, 0.118, 0.038, 0.158, rot=out_face_rot)
    _add_octa_diamond(pb, "mat_3_emissive", out_mid + out_nrm * 0.055, 0.072, 0.048, 0.108, rot=out_face_rot)
    # Dark containment corner prongs framing the diamond cleanly on left/right edges
    for side in (-1.0, 1.0):
        pb.add_strut("mat_dome_frame", Vector((side * 0.12, 0.275, 0.34)),
                     Vector((side * 0.055, 0.205, 0.56)), 0.014, 0.010, segs=6)

    # Inward (-Y) face (faces straight into the geodesic dome wall!)
    in_p0 = Vector(( 0.26, -0.255, 0.14))
    in_p1 = Vector((-0.26, -0.255, 0.14))
    in_p2 = Vector(( 0.00, -0.23,  0.94))
    _add_tri_panel(pb, "mat_dark_steel", in_p0, in_p1, in_p2, thickness=0.055, uv_scale=1.0)
    pb.add_box("mat_accent_team", Vector((0.0, -0.285, 0.145)), Vector((0.38, 0.030, 0.044)), bevel=0.004)
    in_mid = Vector((0.0, -0.275, 0.42))
    pb.add_cylinder("mat_dark_steel", in_mid, 0.115, 0.085, 0.075,
                    segs=4, rot=Euler((math.radians(-90), 0, math.pi * 0.25), "XYZ"), smooth=False)
    _add_octa_diamond(pb, "mat_3_emissive", in_mid + Vector((0, -0.04, 0.0)), 0.074, 0.068, 0.11)
    for side in (-1.0, 1.0):
        pb.add_strut("mat_dome_frame", Vector((side * 0.115, -0.29, 0.34)),
                     Vector((side * 0.048, -0.285, 0.56)), 0.014, 0.010, segs=6)

    # 4. Inward apex lattice emitter nozzle (-Y side, z~1.00..1.14) anchoring dome mesh
    pb.add_box("mat_dark_steel", Vector((0.0, -0.14, 1.09)), Vector((0.18, 0.24, 0.10)),
               bevel=0.010, segments=2)
    pb.add_cylinder("mat_dome_frame", Vector((0.0, -0.27, 1.05)), 0.068, 0.052, 0.11, segs=12,
                    rot=Euler((math.radians(68), 0, 0), "XYZ"), smooth=False)
    _add_octa_diamond(pb, "mat_3_emissive", Vector((0.0, -0.325, 1.03)), 0.042, 0.055, 0.042,
                      rot=Euler((math.radians(-22), 0, 0), "XYZ"))
    # Small top lattice node cap
    _add_octa_diamond(pb, "mat_3_emissive", Vector((0.0, -0.14, 1.17)), 0.036, 0.036, 0.048)

    pb.build_object(parent=root)
    return root


def main():
    # 1. Central Ironworks shield generator
    clear_scene()
    mats = create_ironworks_materials()
    build_shield_generator_ironworks(mats)
    export_glb_and_blend("shield_ironworks")

    # 2. Perimeter triangular buttress-pylon
    clear_scene()
    mats = create_ironworks_materials()
    build_shield_pylon_ironworks(mats)
    export_glb_and_blend("shield_pylon_ironworks")

    if RENDER_PREVIEWS:
        render_closeup_preview(
            "shield_ironworks_v2", build_shield_generator_ironworks, True,
            os.path.join(PREVIEW_DIR, "hero_shield_ironworks_gen.png"),
            cam_loc=Vector((2.55, -3.45, 2.30)), target=Vector((0.0, 0.0, 0.56)),
        )
        render_closeup_preview(
            "shield_pylon_ironworks", build_shield_pylon_ironworks, True,
            os.path.join(PREVIEW_DIR, "hero_shield_ironworks_pylon.png"),
            cam_loc=Vector((1.65, 2.45, 1.45)), target=Vector((0.0, -0.02, 0.56)),
        )
    print("[SHIELD_IW_V2] All Ironworks shield assets built!")


if __name__ == "__main__":
    main()
