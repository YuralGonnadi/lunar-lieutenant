"""
Shared Blender 5.0 hard-surface modeling toolkit for Lunar Lieutenant.
Provides:
  - Biosphere (NASA aerospace white titanium + gold Kapton + frosted glass) material set
  - Ironworks (dark charcoal citadel armor + heavy steel + recessed furnace glow) material set
  - PartBuilder with safe bmesh beveling, cylindrical/box UVs, domes, lathes, swept fins,
    rings, struts, tori, and mandatory triangulation before to_mesh() for clean glTF tangents.
  - Reusable architectural base plinths (add_biosphere_base, add_ironworks_base).
  - export_glb_and_blend(stem_name) writing assets/models/<stem_name>.{blend,glb}.
  - render_contact_sheet(entries, out_png) for Cycles CPU batch visual verification.
"""

import math
import os
import bpy
import bmesh
from mathutils import Vector, Matrix, Euler


SCRIPT_DIR = os.path.dirname(os.path.abspath(__file__))
PROJECT_DIR = os.path.dirname(SCRIPT_DIR)
MODELS_DIR = os.path.join(PROJECT_DIR, "assets", "models")
TEX_HUB_DIR = os.path.join(PROJECT_DIR, "assets", "textures", "lunar_hub")
TEX_CIT_DIR = os.path.join(PROJECT_DIR, "assets", "textures", "lunar_citadel")
PREVIEW_DIR = os.path.join(MODELS_DIR, "previews")

os.makedirs(MODELS_DIR, exist_ok=True)
os.makedirs(PREVIEW_DIR, exist_ok=True)


def clear_scene():
    bpy.ops.wm.read_factory_settings(use_empty=True)


def _load_tex_node(nodes, filepath: str, non_color: bool = False):
    img = bpy.data.images.load(filepath, check_existing=True)
    img.colorspace_settings.name = "Non-Color" if non_color else "sRGB"
    tex = nodes.new("ShaderNodeTexImage")
    tex.image = img
    return tex


def _make_pbr(name, base_col, metallic, roughness, tex_albedo=None, tex_normal=None,
              tex_rough=None, normal_strength=1.0, alpha=1.0, emission_col=None,
              emission_strength=0.0, coat_weight=0.0, coat_rough=0.1, blend_alpha=False):
    m = bpy.data.materials.new(name)
    m.use_nodes = True
    nt = m.node_tree
    nodes = nt.nodes
    links = nt.links
    nodes.clear()

    out = nodes.new("ShaderNodeOutputMaterial")
    bsdf = nodes.new("ShaderNodeBsdfPrincipled")
    links.new(bsdf.outputs["BSDF"], out.inputs["Surface"])

    bsdf.inputs["Base Color"].default_value = (*base_col, 1.0)
    bsdf.inputs["Metallic"].default_value = metallic
    bsdf.inputs["Roughness"].default_value = roughness
    bsdf.inputs["Alpha"].default_value = alpha
    if "Coat Weight" in bsdf.inputs:
        bsdf.inputs["Coat Weight"].default_value = coat_weight
        bsdf.inputs["Coat Roughness"].default_value = coat_rough
    if emission_col is not None and emission_strength > 0.0:
        bsdf.inputs["Emission Color"].default_value = (*emission_col, 1.0)
        bsdf.inputs["Emission Strength"].default_value = emission_strength

    if tex_albedo:
        t_alb = _load_tex_node(nodes, tex_albedo, non_color=False)
        if base_col != (1.0, 1.0, 1.0):
            mix = nodes.new("ShaderNodeMix")
            mix.data_type = "RGBA"
            mix.blend_type = "MULTIPLY"
            mix.inputs["Factor"].default_value = 1.0
            mix.inputs[6].default_value = (*base_col, 1.0)
            links.new(t_alb.outputs["Color"], mix.inputs[7])
            links.new(mix.outputs[2], bsdf.inputs["Base Color"])
        else:
            links.new(t_alb.outputs["Color"], bsdf.inputs["Base Color"])

    if tex_rough:
        t_r = _load_tex_node(nodes, tex_rough, non_color=True)
        links.new(t_r.outputs["Color"], bsdf.inputs["Roughness"])

    if tex_normal:
        t_n = _load_tex_node(nodes, tex_normal, non_color=True)
        nmap = nodes.new("ShaderNodeNormalMap")
        nmap.inputs["Strength"].default_value = normal_strength
        links.new(t_n.outputs["Color"], nmap.inputs["Color"])
        links.new(nmap.outputs["Normal"], bsdf.inputs["Normal"])

    if blend_alpha:
        if hasattr(m, "blend_method"):
            m.blend_method = "BLEND"
        if hasattr(m, "surface_render_method"):
            m.surface_render_method = "BLENDED"
    return m


def create_biosphere_materials() -> dict:
    hull_alb = os.path.join(TEX_HUB_DIR, "hull_albedo.png")
    hull_nrm = os.path.join(TEX_HUB_DIR, "hull_normal.png")
    hull_rgh = os.path.join(TEX_HUB_DIR, "hull_roughness.png")
    gold_alb = os.path.join(TEX_HUB_DIR, "gold_foil_albedo.png")
    gold_nrm = os.path.join(TEX_HUB_DIR, "gold_foil_normal.png")
    gold_rgh = os.path.join(TEX_HUB_DIR, "gold_foil_roughness.png")
    return {
        "mat_hull_titanium": _make_pbr(
            "mat_hull_titanium", (0.92, 0.93, 0.95), 0.38, 0.40,
            tex_albedo=hull_alb, tex_normal=hull_nrm, tex_rough=hull_rgh, normal_strength=0.95,
        ),
        "mat_gold_foil": _make_pbr(
            "mat_gold_foil", (1.0, 1.0, 1.0), 0.90, 0.26,
            tex_albedo=gold_alb, tex_normal=gold_nrm, tex_rough=gold_rgh,
            normal_strength=1.45, coat_weight=0.35, coat_rough=0.18,
        ),
        "mat_dome_frame": _make_pbr(
            "mat_dome_frame", (0.56, 0.59, 0.64), 0.84, 0.28,
            tex_normal=hull_nrm, normal_strength=0.35,
        ),
        "mat_dark_steel": _make_pbr(
            "mat_dark_steel", (0.15, 0.16, 0.19), 0.76, 0.42,
            tex_normal=hull_nrm, normal_strength=0.50,
        ),
        "mat_catwalk_gold": _make_pbr(
            "mat_catwalk_gold", (0.74, 0.56, 0.18), 0.52, 0.38,
        ),
        "mat_dome_glass": _make_pbr(
            "mat_dome_glass", (0.16, 0.10, 0.26), 0.15, 0.18,
            emission_col=(0.56, 0.24, 1.0), emission_strength=0.65,
            coat_weight=0.95, coat_rough=0.05,
        ),
        "mat_accent_team": _make_pbr(
            "mat_accent_team", (0.52, 0.24, 0.92), 0.45, 0.26,
        ),
        "mat_3_emissive": _make_pbr(
            "mat_3_emissive", (0.58, 0.22, 1.0), 0.10, 0.12,
            emission_col=(0.60, 0.20, 1.0), emission_strength=2.2,
            coat_weight=0.5, coat_rough=0.1,
        ),
    }


def create_ironworks_materials() -> dict:
    cit_alb = os.path.join(TEX_CIT_DIR, "citadel_albedo.png")
    cit_nrm = os.path.join(TEX_CIT_DIR, "citadel_normal.png")
    cit_rgh = os.path.join(TEX_CIT_DIR, "citadel_roughness.png")
    hull_nrm = os.path.join(TEX_HUB_DIR, "hull_normal.png")
    return {
        "mat_citadel_armor": _make_pbr(
            "mat_citadel_armor", (0.94, 0.96, 1.0), 0.62, 0.44,
            tex_albedo=cit_alb, tex_normal=cit_nrm, tex_rough=cit_rgh, normal_strength=1.05,
        ),
        "mat_dark_steel": _make_pbr(
            "mat_dark_steel", (0.13, 0.14, 0.17), 0.78, 0.42,
            tex_normal=hull_nrm, normal_strength=0.48,
        ),
        "mat_dome_frame": _make_pbr(
            "mat_dome_frame", (0.52, 0.55, 0.60), 0.84, 0.28,
            tex_normal=hull_nrm, normal_strength=0.32,
        ),
        "mat_dome_glass": _make_pbr(
            "mat_dome_glass", (0.16, 0.10, 0.24), 0.15, 0.18,
            emission_col=(0.95, 0.50, 0.14), emission_strength=0.65,
            coat_weight=0.95, coat_rough=0.05,
        ),
        "mat_accent_team": _make_pbr(
            "mat_accent_team", (0.96, 0.52, 0.12), 0.45, 0.26,
        ),
        "mat_3_emissive": _make_pbr(
            "mat_3_emissive", (1.0, 0.58, 0.14), 0.10, 0.12,
            emission_col=(1.0, 0.54, 0.10), emission_strength=2.5,
            coat_weight=0.5, coat_rough=0.1,
        ),
    }


class PartBuilder:
    def __init__(self, name: str, mats: dict):
        self.name = name
        self.mats = mats
        self.mat_order = []
        self.mat_idx = {}
        self.bm = bmesh.new()
        self.uv_layer = self.bm.loops.layers.uv.new("UVMap")

    def _get_mat_index(self, mat_name: str) -> int:
        if mat_name not in self.mat_idx:
            self.mat_idx[mat_name] = len(self.mat_order)
            self.mat_order.append(mat_name)
        return self.mat_idx[mat_name]

    def _tag_box_uv(self, faces, mat_index: int, uv_scale: float = 0.85, smooth: bool = False):
        for f in faces:
            if not f.is_valid:
                continue
            f.material_index = mat_index
            f.smooth = smooth
            n = f.normal
            ax, ay, az = abs(n.x), abs(n.y), abs(n.z)
            for loop in f.loops:
                co = loop.vert.co
                if az >= ax and az >= ay:
                    u, v = co.x * uv_scale, co.y * uv_scale
                elif ax >= ay:
                    u, v = co.y * uv_scale, co.z * uv_scale
                else:
                    u, v = co.x * uv_scale, co.z * uv_scale
                loop[self.uv_layer].uv = (u, v)

    def _tag_cyl_uv(self, faces, mat_index: int, inv_xf: Matrix, radius_ref: float = 1.0,
                    len_scale: float = 0.75, smooth_sides: bool = True, circ_tiles: float = 2.0):
        for f in faces:
            if not f.is_valid:
                continue
            f.material_index = mat_index
            ln = (inv_xf.to_3x3() @ f.normal).normalized()
            is_cap = abs(ln.z) > 0.72
            f.smooth = smooth_sides and not is_cap
            if is_cap:
                for loop in f.loops:
                    lco = inv_xf @ loop.vert.co
                    loop[self.uv_layer].uv = (lco.x * len_scale, lco.y * len_scale)
            else:
                angs = []
                for loop in f.loops:
                    lco = inv_xf @ loop.vert.co
                    angs.append(math.atan2(lco.y, lco.x))
                if not angs:
                    continue
                a_ref = angs[0]
                for loop, a in zip(f.loops, angs):
                    lco = inv_xf @ loop.vert.co
                    da = a - a_ref
                    if da > math.pi:
                        da -= 2.0 * math.pi
                    elif da < -math.pi:
                        da += 2.0 * math.pi
                    u = ((a_ref + da) / (2.0 * math.pi) + 0.5) * circ_tiles * max(0.35, radius_ref)
                    v = lco.z * len_scale
                    loop[self.uv_layer].uv = (u, v)

    def add_box(self, mat_name: str, center: Vector, size: Vector, xf: Matrix = None,
                rot: Euler = None, bevel: float = 0.0, segments: int = 1,
                uv_scale: float = 0.9, smooth_bevel: bool = False):
        sx, sy, sz = size.x, size.y, size.z
        local_xf = Matrix.Translation(center) @ (rot.to_matrix().to_4x4() if rot else Matrix.Identity(4))
        full_xf = (xf @ local_xf) if xf is not None else local_xf
        res = bmesh.ops.create_cube(self.bm, size=1.0, matrix=Matrix.Diagonal((sx, sy, sz, 1.0)))
        verts = res["verts"]
        vert_set = set(verts)
        edges = [e for e in self.bm.edges if e.verts[0] in vert_set and e.verts[1] in vert_set]
        faces = [f for f in self.bm.faces if all(v in vert_set for v in f.verts)]

        if bevel > 0.0:
            bev = bmesh.ops.bevel(
                self.bm,
                geom=edges,
                offset=min(bevel, min(sx, sy, sz) * 0.42),
                offset_type="OFFSET",
                segments=segments,
                profile=0.5,
                affect="EDGES",
                clamp_overlap=True,
            )
            new_verts = {v for v in (vert_set | set(bev.get("verts", []))) if v.is_valid}
            faces = [f for f in self.bm.faces if f.is_valid and all(v in new_verts for v in f.verts)]
            verts = list(new_verts)

        bmesh.ops.transform(self.bm, matrix=full_xf, verts=verts)
        for f in faces:
            if f.is_valid:
                f.normal_update()
        mi = self._get_mat_index(mat_name)
        self._tag_box_uv(faces, mi, uv_scale=uv_scale, smooth=(smooth_bevel and bevel > 0.0))

    def add_cylinder(self, mat_name: str, center: Vector, r1: float, r2: float, height: float,
                     segs: int = 24, xf: Matrix = None, rot: Euler = None, cap_ends: bool = True,
                     smooth: bool = True, uv_scale: float = 0.85, circ_tiles: float = 2.0):
        local_xf = Matrix.Translation(center) @ (rot.to_matrix().to_4x4() if rot else Matrix.Identity(4))
        full_xf = (xf @ local_xf) if xf is not None else local_xf
        res = bmesh.ops.create_cone(
            self.bm, cap_ends=cap_ends, cap_tris=False, segments=segs,
            radius1=r1, radius2=r2, depth=height, matrix=full_xf,
        )
        vert_set = set(res["verts"])
        faces = [f for f in self.bm.faces if all(v in vert_set for v in f.verts)]
        for f in faces:
            f.normal_update()
        mi = self._get_mat_index(mat_name)
        self._tag_cyl_uv(faces, mi, full_xf.inverted(), radius_ref=max(r1, r2),
                         len_scale=uv_scale, smooth_sides=smooth, circ_tiles=circ_tiles)

    def add_frustum_ring(self, mat_name: str, z_bot: float, z_top: float, r_in_b: float, r_out_b: float,
                         r_in_t: float, r_out_t: float, segs: int = 32, xf: Matrix = None,
                         smooth: bool = True, uv_scale: float = 0.85, circ_tiles: float = 2.0):
        full_xf = xf if xf is not None else Matrix.Identity(4)
        inv_xf = full_xf.inverted()
        v_ib, v_ob, v_it, v_ot = [], [], [], []
        for i in range(segs):
            a = 2.0 * math.pi * i / segs
            ca, sa = math.cos(a), math.sin(a)
            v_ib.append(self.bm.verts.new(full_xf @ Vector((ca * r_in_b, sa * r_in_b, z_bot))))
            v_ob.append(self.bm.verts.new(full_xf @ Vector((ca * r_out_b, sa * r_out_b, z_bot))))
            v_it.append(self.bm.verts.new(full_xf @ Vector((ca * r_in_t, sa * r_in_t, z_top))))
            v_ot.append(self.bm.verts.new(full_xf @ Vector((ca * r_out_t, sa * r_out_t, z_top))))
        faces = []
        for i in range(segs):
            j = (i + 1) % segs
            faces.append(self.bm.faces.new((v_ob[i], v_ob[j], v_ot[j], v_ot[i])))
            faces.append(self.bm.faces.new((v_it[i], v_it[j], v_ib[j], v_ib[i])))
            faces.append(self.bm.faces.new((v_ot[i], v_ot[j], v_it[j], v_it[i])))
            faces.append(self.bm.faces.new((v_ib[i], v_ib[j], v_ob[j], v_ob[i])))
        bmesh.ops.recalc_face_normals(self.bm, faces=faces)
        mi = self._get_mat_index(mat_name)
        self._tag_cyl_uv(faces, mi, inv_xf, radius_ref=max(r_out_b, r_out_t),
                         len_scale=uv_scale, smooth_sides=smooth, circ_tiles=circ_tiles)

    def add_strut(self, mat_name: str, p0: Vector, p1: Vector, r0: float, r1: float = None,
                  segs: int = 10, xf: Matrix = None, cap_ends: bool = True, smooth: bool = True):
        if r1 is None:
            r1 = r0
        d = p1 - p0
        length = d.length
        if length < 1e-5:
            return
        mid = (p0 + p1) * 0.5
        quat = d.normalized().to_track_quat("Z", "X")
        local_xf = Matrix.Translation(mid) @ quat.to_matrix().to_4x4()
        full_xf = (xf @ local_xf) if xf is not None else local_xf
        res = bmesh.ops.create_cone(
            self.bm, cap_ends=cap_ends, cap_tris=False, segments=segs,
            radius1=r0, radius2=r1, depth=length, matrix=full_xf,
        )
        vert_set = set(res["verts"])
        faces = [f for f in self.bm.faces if all(v in vert_set for v in f.verts)]
        for f in faces:
            f.normal_update()
        mi = self._get_mat_index(mat_name)
        self._tag_cyl_uv(faces, mi, full_xf.inverted(), radius_ref=max(r0, r1),
                         len_scale=1.1, smooth_sides=smooth, circ_tiles=1.0)

    def add_torus(self, mat_name: str, center: Vector, major_r: float, minor_r: float,
                  major_segs: int = 28, minor_segs: int = 8, xf: Matrix = None, rot: Euler = None):
        local_xf = Matrix.Translation(center) @ (rot.to_matrix().to_4x4() if rot else Matrix.Identity(4))
        full_xf = (xf @ local_xf) if xf is not None else local_xf
        rings = []
        for i in range(major_segs):
            a = 2.0 * math.pi * i / major_segs
            ca, sa = math.cos(a), math.sin(a)
            ring = []
            for j in range(minor_segs):
                b = 2.0 * math.pi * j / minor_segs
                cb, sb = math.cos(b), math.sin(b)
                rr = major_r + cb * minor_r
                ring.append(self.bm.verts.new(full_xf @ Vector((ca * rr, sa * rr, sb * minor_r))))
            rings.append(ring)
        faces = []
        for i in range(major_segs):
            ni = (i + 1) % major_segs
            for j in range(minor_segs):
                nj = (j + 1) % minor_segs
                faces.append(self.bm.faces.new((rings[i][j], rings[ni][j], rings[ni][nj], rings[i][nj])))
        bmesh.ops.recalc_face_normals(self.bm, faces=faces)
        mi = self._get_mat_index(mat_name)
        for f in faces:
            f.material_index = mi
            f.smooth = True
            for loop in f.loops:
                loop[self.uv_layer].uv = (loop.vert.co.x, loop.vert.co.y)

    def add_dome(self, mat_name: str, center: Vector, radius: float, z_scale: float = 1.0,
                 segs: int = 24, rings: int = 10, lat_min: float = 0.0, lat_max: float = math.pi * 0.5,
                 xf: Matrix = None, rot: Euler = None, smooth: bool = True, cap_open: bool = True):
        """Creates a smooth UV-mapped sphere/hemisphere/dome band around local +Z."""
        local_xf = Matrix.Translation(center) @ (rot.to_matrix().to_4x4() if rot else Matrix.Identity(4))
        full_xf = (xf @ local_xf) if xf is not None else local_xf
        ring_verts = []
        for r in range(rings + 1):
            t = r / float(rings)
            lat = lat_min + (lat_max - lat_min) * t
            cz = math.sin(lat) * radius * z_scale
            cr = math.cos(lat) * radius
            if cr < 1e-4:
                cr = 0.0005
            row = []
            for s in range(segs):
                ang = 2.0 * math.pi * s / segs
                pt = full_xf @ Vector((math.cos(ang) * cr, math.sin(ang) * cr, cz))
                row.append(self.bm.verts.new(pt))
            ring_verts.append(row)
        faces = []
        for r in range(rings):
            for s in range(segs):
                ns = (s + 1) % segs
                faces.append(self.bm.faces.new((
                    ring_verts[r][s], ring_verts[r][ns],
                    ring_verts[r + 1][ns], ring_verts[r + 1][s],
                )))
        if cap_open:
            if abs(math.cos(lat_min)) > 0.02:
                faces.append(self.bm.faces.new(list(reversed(ring_verts[0]))))
            if abs(math.cos(lat_max)) > 0.02:
                faces.append(self.bm.faces.new(ring_verts[-1]))
        bmesh.ops.recalc_face_normals(self.bm, faces=faces)
        mi = self._get_mat_index(mat_name)
        inv_xf = full_xf.inverted()
        self._tag_cyl_uv(faces, mi, inv_xf, radius_ref=radius, len_scale=0.9, smooth_sides=smooth, circ_tiles=2.0)

    def add_lathe(self, mat_name: str, profile_rz: list, segs: int = 20, xf: Matrix = None,
                  rot: Euler = None, center: Vector = None, smooth: bool = True,
                  cap_bottom: bool = True, cap_top: bool = True, uv_scale: float = 0.9):
        """Revolves a list of (radius, z) points around local +Z."""
        local_xf = (Matrix.Translation(center) if center else Matrix.Identity(4)) @ (
            rot.to_matrix().to_4x4() if rot else Matrix.Identity(4)
        )
        full_xf = (xf @ local_xf) if xf is not None else local_xf
        rings = []
        for r, z in profile_rz:
            rr = max(0.001, r)
            row = []
            for s in range(segs):
                a = 2.0 * math.pi * s / segs
                row.append(self.bm.verts.new(full_xf @ Vector((math.cos(a) * rr, math.sin(a) * rr, z))))
            rings.append(row)
        faces = []
        for i in range(len(rings) - 1):
            for s in range(segs):
                ns = (s + 1) % segs
                faces.append(self.bm.faces.new((rings[i][s], rings[i][ns], rings[i + 1][ns], rings[i + 1][s])))
        if cap_bottom and profile_rz[0][0] > 0.005:
            faces.append(self.bm.faces.new(list(reversed(rings[0]))))
        if cap_top and profile_rz[-1][0] > 0.005:
            faces.append(self.bm.faces.new(rings[-1]))
        bmesh.ops.recalc_face_normals(self.bm, faces=faces)
        mi = self._get_mat_index(mat_name)
        max_r = max(p[0] for p in profile_rz)
        self._tag_cyl_uv(faces, mi, full_xf.inverted(), radius_ref=max_r, len_scale=uv_scale, smooth_sides=smooth, circ_tiles=2.0)

    def add_fin(self, mat_name: str, r_in: float, r_out: float, z_in_bot: float, z_in_top: float,
                z_out_bot: float, z_out_top: float, thickness: float, xf: Matrix = None, rot: Euler = None):
        """Adds a swept trapezoidal stabilizer fin extending along local +X, height along +Z."""
        local_xf = rot.to_matrix().to_4x4() if rot else Matrix.Identity(4)
        full_xf = (xf @ local_xf) if xf is not None else local_xf
        hy = thickness * 0.5
        pts = [
            Vector((r_in, -hy, z_in_bot)),
            Vector((r_out, -hy, z_out_bot)),
            Vector((r_out, -hy, z_out_top)),
            Vector((r_in, -hy, z_in_top)),
            Vector((r_in, +hy, z_in_bot)),
            Vector((r_out, +hy, z_out_bot)),
            Vector((r_out, +hy, z_out_top)),
            Vector((r_in, +hy, z_in_top)),
        ]
        vs = [self.bm.verts.new(full_xf @ p) for p in pts]
        quads = [
            (0, 1, 2, 3), (7, 6, 5, 4),
            (0, 4, 5, 1), (1, 5, 6, 2),
            (2, 6, 7, 3), (3, 7, 4, 0),
        ]
        faces = [self.bm.faces.new([vs[i] for i in q]) for q in quads]
        bmesh.ops.recalc_face_normals(self.bm, faces=faces)
        mi = self._get_mat_index(mat_name)
        self._tag_box_uv(faces, mi, uv_scale=1.2)

    def add_tapered_prism(self, mat_name: str, p0_bot: Vector, p0_top: Vector, w0_bot: float, w0_top: float,
                          p1_bot: Vector, p1_top: Vector, w1_bot: float, w1_top: float, tangent: Vector,
                          xf: Matrix = None, bevel: float = 0.0, segments: int = 2, uv_scale: float = 0.85):
        """Sloped trapezoidal beveled armor prism from cross-section 0 to cross-section 1."""
        t = tangent.normalized()
        pts = [
            p0_bot - t * (w0_bot * 0.5),
            p0_bot + t * (w0_bot * 0.5),
            p0_top + t * (w0_top * 0.5),
            p0_top - t * (w0_top * 0.5),
            p1_bot - t * (w1_bot * 0.5),
            p1_bot + t * (w1_bot * 0.5),
            p1_top + t * (w1_top * 0.5),
            p1_top - t * (w1_top * 0.5),
        ]
        vs = [self.bm.verts.new(p) for p in pts]
        quads = [
            (0, 3, 2, 1), (4, 5, 6, 7),
            (3, 7, 6, 2), (0, 1, 5, 4),
            (0, 4, 7, 3), (1, 2, 6, 5),
        ]
        faces = [self.bm.faces.new([vs[i] for i in q]) for q in quads]
        vert_set = set(vs)
        verts = list(vs)
        if bevel > 0.0:
            edges = [e for e in self.bm.edges if e.verts[0] in vert_set and e.verts[1] in vert_set]
            bev = bmesh.ops.bevel(
                self.bm, geom=edges, offset=bevel, offset_type="OFFSET",
                segments=segments, profile=0.5, affect="EDGES", clamp_overlap=True,
            )
            new_verts = {v for v in (vert_set | set(bev.get("verts", []))) if v.is_valid}
            faces = [f for f in self.bm.faces if f.is_valid and all(v in new_verts for v in f.verts)]
            verts = list(new_verts)
        if xf is not None:
            bmesh.ops.transform(self.bm, matrix=xf, verts=verts)
        for f in faces:
            if f.is_valid:
                f.normal_update()
        bmesh.ops.recalc_face_normals(self.bm, faces=faces)
        mi = self._get_mat_index(mat_name)
        self._tag_box_uv(faces, mi, uv_scale=uv_scale)

    def build_object(self, parent=None, location: Vector = None):
        bmesh.ops.recalc_face_normals(self.bm, faces=list(self.bm.faces))
        bmesh.ops.triangulate(self.bm, faces=list(self.bm.faces))
        mesh = bpy.data.meshes.new(self.name)
        self.bm.to_mesh(mesh)
        self.bm.free()
        for mname in self.mat_order:
            mesh.materials.append(self.mats[mname])
        tri_count = len(mesh.polygons)
        print(f"[BLENDER_KIT] Built {self.name:<14} tris={tri_count:6d} mats={len(self.mat_order)}")
        obj = bpy.data.objects.new(self.name, mesh)
        if location is not None:
            obj.location = location
        bpy.context.scene.collection.objects.link(obj)
        if parent is not None:
            obj.parent = parent
        return obj


# =============================================================================
# REUSABLE FACTION BASE PLINTHS
# =============================================================================

def add_biosphere_base(pb: PartBuilder, radius: float = 0.94, top_z: float = 0.38,
                       legs: int = 4, has_conduit: bool = True, oct_mode: bool = False):
    """Hero-detail NASA Solstice Biosphere circular plinth matching AntiAir (buried to z=-0.15)."""
    segs = 8 if oct_mode else 36
    r = radius
    # 1. Buried lower dark-steel foundation skirt + stepped rim ring
    pb.add_cylinder("mat_dark_steel", Vector((0, 0, -0.04)), r * 1.045, r * 1.00, 0.22, segs=segs, uv_scale=0.65, circ_tiles=3.0)
    pb.add_frustum_ring("mat_dark_steel", top_z * 0.10, top_z * 0.21, r * 0.85, r * 1.02, r * 0.85, r * 1.00, segs=segs, uv_scale=0.75)

    # 2. Recessed team-colored lower identification ring + thin emissive overhang under-lip
    pb.add_cylinder("mat_accent_team", Vector((0, 0, top_z * 0.36)), r * 0.952, r * 0.952, top_z * 0.43, segs=segs, uv_scale=0.8, circ_tiles=3.0)
    pb.add_frustum_ring("mat_3_emissive", top_z * 0.54, top_z * 0.585, r * 0.915, r * 0.960, r * 0.915, r * 0.960, segs=segs)

    # 3. Stabilizer anchor feet + clamp buttresses + twin bolted ears + slanted gusset caps
    for k in range(legs):
        ang = (math.pi * 0.25 if legs == 4 else 0.0) + k * (2.0 * math.pi / legs)
        xf = Euler((0, 0, ang), "XYZ").to_matrix().to_4x4()
        pb.add_box("mat_dark_steel", Vector((r * 1.032, 0.0, -0.065)), Vector((r * 0.275, r * 0.30, 0.17)), xf=xf, bevel=0.016, segments=2)
        pb.add_box("mat_dark_steel", Vector((r * 0.958, 0.0, top_z * 0.38)), Vector((r * 0.17, r * 0.21, top_z * 0.63)), xf=xf, bevel=0.015, segments=2)
        pb.add_box("mat_dome_frame", Vector((r * 0.995, 0.0, top_z * 0.41)), Vector((r * 0.062, r * 0.105, top_z * 0.40)), xf=xf, bevel=0.008)
        for sy in (-r * 0.122, r * 0.122):
            pb.add_box("mat_dome_frame", Vector((r * 1.00, sy, top_z * 0.065)), Vector((r * 0.105, 0.042, 0.062)), xf=xf, bevel=0.005)
            pb.add_cylinder("mat_dark_steel", Vector((r * 1.03, sy, top_z * 0.095)), 0.014, 0.014, 0.025, segs=6, xf=xf)
        pb.add_box("mat_hull_titanium", Vector((r * 0.915, 0.0, top_z * 0.725)), Vector((r * 0.17, r * 0.16, top_z * 0.17)),
                   xf=xf, rot=Euler((0, math.radians(24), 0), "XYZ"), bevel=0.010, segments=2)

    # Vertical seam pilasters breaking up the lower team band cleanly
    for k in range(4):
        ang = k * (math.pi * 0.5)
        xf = Euler((0, 0, ang), "XYZ").to_matrix().to_4x4()
        pb.add_box("mat_dark_steel", Vector((r * 0.948, 0.0, top_z * 0.36)), Vector((0.064, 0.064, top_z * 0.45)), xf=xf, bevel=0.006)
        pb.add_box("mat_dome_frame", Vector((r * 0.974, 0.0, top_z * 0.36)), Vector((0.032, 0.028, top_z * 0.29)), xf=xf, bevel=0.004)

    # 4. Five-part stepped front (-Y) power conduit socket collar
    if has_conduit:
        c_xf = Euler((0, 0, -math.pi * 0.5), "XYZ").to_matrix().to_4x4()
        pb.add_box("mat_dark_steel", Vector((r * 0.978, 0.0, top_z * 0.30)), Vector((0.26, 0.30, top_z * 0.63)), xf=c_xf, bevel=0.018, segments=2)
        pb.add_box("mat_hull_titanium", Vector((r * 0.948, 0.0, top_z * 0.63)), Vector((0.22, 0.26, 0.072)), xf=c_xf, bevel=0.012, segments=2)
        pb.add_box("mat_dome_frame", Vector((r * 1.095, 0.0, top_z * 0.28)), Vector((0.08, 0.20, top_z * 0.42)), xf=c_xf, bevel=0.010)
        pb.add_box("mat_dark_steel", Vector((r * 1.128, 0.0, top_z * 0.25)), Vector((0.05, 0.13, top_z * 0.26)), xf=c_xf, bevel=0.005)
        pb.add_box("mat_3_emissive", Vector((r * 1.135, 0.0, top_z * 0.25)), Vector((0.02, 0.09, 0.042)), xf=c_xf)
        pb.add_box("mat_accent_team", Vector((r * 1.032, 0.0, top_z * 0.525)), Vector((0.14, 0.19, 0.032)), xf=c_xf, bevel=0.004)

    # 5. Two-tier beveled NASA white-grey titanium upper collar ring
    pb.add_frustum_ring("mat_hull_titanium", top_z * 0.555, top_z * 0.70, r * 0.72, r * 0.985, r * 0.72, r * 0.975, segs=segs, uv_scale=0.68, circ_tiles=3.0)
    pb.add_frustum_ring("mat_hull_titanium", top_z * 0.70, top_z * 0.875, r * 0.68, r * 0.975, r * 0.66, r * 0.78, segs=segs, uv_scale=0.68, circ_tiles=3.0)
    pb.add_frustum_ring("mat_dome_frame", top_z * 0.542, top_z * 0.58, r * 0.946, r * 0.995, r * 0.946, r * 0.995, segs=segs, uv_scale=0.8)

    # 8 radial structural ribs flanked by 16 machined rim fasteners (2 per rib)
    for k in range(8):
        ang = k * (math.pi * 0.25)
        xf = Euler((0, 0, ang), "XYZ").to_matrix().to_4x4()
        pb.add_box("mat_dome_frame", Vector((r * 0.878, 0.0, top_z * 0.77)), Vector((r * 0.21, 0.058, 0.048)),
                   xf=xf, rot=Euler((0, math.radians(20), 0), "XYZ"), bevel=0.007)
        for oy in (-r * 0.085, r * 0.085):
            pb.add_cylinder("mat_dome_frame", Vector((r * 0.930, oy, top_z * 0.725)), 0.014, 0.014, 0.026,
                            segs=8, xf=xf, rot=Euler((0, math.radians(18), 0), "XYZ"))

    # 6. Stepped inner dark-steel slewing bearing raceway + brushed gear collar + 24 ring-gear teeth
    pb.add_cylinder("mat_dark_steel", Vector((0, 0, top_z * 0.88)), r * 0.735, r * 0.69, top_z * 0.21, segs=segs, uv_scale=0.8)
    pb.add_frustum_ring("mat_dome_frame", top_z * 0.88, top_z * 0.955, r * 0.595, r * 0.685, r * 0.585, r * 0.665, segs=segs, uv_scale=0.9)
    for k in range(24):
        ang = 2.0 * math.pi * k / 24.0
        xf = Euler((0, 0, ang), "XYZ").to_matrix().to_4x4()
        pb.add_box("mat_dark_steel", Vector((r * 0.606, 0.0, top_z * 0.955)), Vector((0.046, 0.056, 0.036)), xf=xf, bevel=0.004)
    pb.add_torus("mat_3_emissive", Vector((0, 0, top_z * 0.962)), r * 0.568, 0.012, major_segs=36, minor_segs=6)
    pb.add_cylinder("mat_dark_steel", Vector((0, 0, top_z * 0.962)), r * 0.558, r * 0.548, 0.032, segs=32)


def add_ironworks_base(pb: PartBuilder, radius: float = 0.98, top_z: float = 0.38, buttresses: int = 8):
    """Hero-detail Vulcan Ironworks octagonal charcoal fortress plinth (buried to z=-0.16)."""
    r = radius
    oct_rot = Euler((0, 0, math.pi / 8.0), "XYZ")
    # 1. Heavy buried armored foundation slab + dual-tier sloped fortress apron
    pb.add_cylinder("mat_dark_steel", Vector((0, 0, -0.05)), r * 1.075, r * 1.03, 0.24, segs=16, smooth=False, uv_scale=0.65)
    pb.add_cylinder("mat_citadel_armor", Vector((0, 0, top_z * 0.34)), r * 1.015, r * 0.935, top_z * 0.56, segs=8, rot=oct_rot, smooth=False, uv_scale=0.72)
    pb.add_cylinder("mat_citadel_armor", Vector((0, 0, top_z * 0.70)), r * 0.92, r * 0.76, top_z * 0.42, segs=8, rot=oct_rot, smooth=False, uv_scale=0.72)
    pb.add_frustum_ring("mat_dome_frame", top_z * 0.54, top_z * 0.60, r * 0.87, r * 0.95, r * 0.86, r * 0.94,
                        segs=8, xf=oct_rot.to_matrix().to_4x4(), smooth=False)

    # 2. 8 beveled tapered trapezoidal armor buttresses + spine rails + bolted anchor lugs
    for k in range(buttresses):
        ang = k * (2.0 * math.pi / buttresses)
        xf = Euler((0, 0, ang), "XYZ").to_matrix().to_4x4()
        # Anchor shoe buried below lunar surface
        pb.add_box("mat_dark_steel", Vector((r * 1.045, 0.0, -0.055)), Vector((r * 0.24, r * 0.24, 0.19)), xf=xf, bevel=0.014, segments=2)
        for sy in (-r * 0.105, r * 0.105):
            pb.add_box("mat_dome_frame", Vector((r * 1.02, sy, top_z * 0.08)), Vector((0.09, 0.036, 0.06)), xf=xf, bevel=0.004)
            pb.add_cylinder("mat_dark_steel", Vector((r * 1.04, sy, top_z * 0.11)), 0.014, 0.014, 0.025, segs=6, xf=xf)
        # Main sloped trapezoidal armor rib
        pb.add_tapered_prism(
            "mat_citadel_armor",
            Vector((r * 0.68, 0.0, top_z * 0.64)), Vector((r * 0.68, 0.0, top_z * 0.88)), r * 0.17, r * 0.125,
            Vector((r * 1.02, 0.0, 0.02)), Vector((r * 0.98, 0.0, top_z * 0.36)), r * 0.21, r * 0.155,
            Vector((0.0, 1.0, 0.0)), xf=xf, bevel=0.014, segments=2, uv_scale=0.80,
        )
        # Brushed steel spine rail along buttress ridge
        pb.add_box("mat_dome_frame", Vector((r * 0.84, 0.0, top_z * 0.62)), Vector((r * 0.28, 0.046, 0.042)),
                   xf=xf, rot=Euler((0, math.radians(36), 0), "XYZ"), bevel=0.006)
        pb.add_cylinder("mat_dome_frame", Vector((r * 0.72, 0.0, top_z * 0.83)), 0.018, 0.018, 0.03, segs=6, xf=xf)

        # 3. Recessed dual-louver armored radiator bay between every buttress pair
        vang = ang + math.pi / buttresses
        vxf = Euler((0, 0, vang), "XYZ").to_matrix().to_4x4()
        pb.add_box("mat_dark_steel", Vector((r * 0.915, 0.0, top_z * 0.37)), Vector((0.12, r * 0.31, top_z * 0.30)), xf=vxf, bevel=0.010)
        pb.add_box("mat_3_emissive", Vector((r * 0.952, 0.0, top_z * 0.37)), Vector((0.024, r * 0.22, top_z * 0.10)), xf=vxf)
        for lz in (top_z * 0.32, top_z * 0.42):
            pb.add_box("mat_dome_frame", Vector((r * 0.972, 0.0, lz)), Vector((0.034, r * 0.25, 0.020)),
                       xf=vxf, rot=Euler((0, math.radians(-22), 0), "XYZ"), bevel=0.003)
        if k % 2 == 0:
            pb.add_box("mat_dark_steel", Vector((r * 0.91, 0.0, top_z * 0.62)), Vector((0.072, r * 0.24, 0.055)), xf=vxf, bevel=0.006)
            pb.add_box("mat_accent_team", Vector((r * 0.938, 0.0, top_z * 0.62)), Vector((0.032, r * 0.18, 0.030)), xf=vxf, bevel=0.003)

    # 4. Stepped dark-steel turntable raceway + brushed parapet + 24 ring-gear teeth
    pb.add_cylinder("mat_dark_steel", Vector((0, 0, top_z * 0.87)), r * 0.72, r * 0.66, top_z * 0.26, segs=24, smooth=False, uv_scale=0.8)
    pb.add_frustum_ring("mat_dome_frame", top_z * 0.87, top_z * 0.955, r * 0.565, r * 0.66, r * 0.555, r * 0.64, segs=24, smooth=False)
    for k in range(24):
        ang = 2.0 * math.pi * k / 24.0
        xf = Euler((0, 0, ang), "XYZ").to_matrix().to_4x4()
        pb.add_box("mat_dark_steel", Vector((r * 0.578, 0.0, top_z * 0.955)), Vector((0.046, 0.054, 0.036)), xf=xf, bevel=0.004)
    pb.add_torus("mat_3_emissive", Vector((0, 0, top_z * 0.962)), r * 0.542, 0.013, major_segs=32, minor_segs=6)
    pb.add_cylinder("mat_dark_steel", Vector((0, 0, top_z * 0.962)), r * 0.532, r * 0.522, 0.032, segs=24, smooth=False)


# =============================================================================
# EXPORT & CONTACT-SHEET CYCLES PREVIEW
# =============================================================================

def export_glb_and_blend(stem_name: str):
    blend_path = os.path.join(MODELS_DIR, f"{stem_name}.blend")
    glb_path = os.path.join(MODELS_DIR, f"{stem_name}.glb")
    bpy.ops.wm.save_as_mainfile(filepath=blend_path)
    bpy.ops.export_scene.gltf(
        filepath=glb_path,
        export_format="GLB",
        use_selection=False,
        export_apply=True,
        export_yup=True,
        export_texcoords=True,
        export_normals=True,
        export_tangents=True,
        export_materials="EXPORT",
        export_image_format="AUTO",
    )
    print(f"[BLENDER_KIT] Exported {stem_name}.{{blend,glb}}")


def render_contact_sheet(builders: list, out_png: str, cols: int = 4, spacing: float = 2.8,
                         cam_height: float = 6.2, cam_dist: float = 11.2, res_x: int = 1600, res_y: int = 900,
                         samples: int = 24):
    """
    Rebuilds all listed (stem_name, build_fn) items side-by-side in one clean Cycles scene
    and renders a single crisp contact sheet PNG for rapid visual inspection.
    """
    clear_scene()
    bio_mats = create_biosphere_materials()
    iron_mats = create_ironworks_materials()

    n = len(builders)
    rows = max(1, (n + cols - 1) // cols)
    for idx, (stem, fn, is_iron) in enumerate(builders):
        r = idx // cols
        c = idx % cols
        ox = (c - (cols - 1) * 0.5) * spacing
        oy = ((rows - 1) * 0.5 - r) * spacing
        root = fn(iron_mats if is_iron else bio_mats)
        root.location = Vector((ox, oy, 0.0))

    scene = bpy.context.scene
    bpy.ops.mesh.primitive_plane_add(size=max(cols, rows) * spacing * 2.8, location=(0, 0, 0))
    ground = bpy.context.active_object
    gmat = bpy.data.materials.new("tmp_regolith")
    gmat.use_nodes = True
    bsdf = gmat.node_tree.nodes.get("Principled BSDF")
    if bsdf:
        bsdf.inputs["Base Color"].default_value = (0.24, 0.25, 0.27, 1.0)
        bsdf.inputs["Roughness"].default_value = 0.92
    ground.data.materials.append(gmat)

    sun_data = bpy.data.lights.new("Sun", type="SUN")
    sun_data.energy = 4.6
    sun_data.color = (1.0, 0.98, 0.95)
    sun_obj = bpy.data.objects.new("Sun", sun_data)
    scene.collection.objects.link(sun_obj)
    sun_obj.rotation_euler = Euler((math.radians(48), math.radians(16), math.radians(-35)), "XYZ")

    fill_data = bpy.data.lights.new("Fill", type="AREA")
    fill_data.energy = 85.0
    fill_data.size = 12.0
    fill_data.color = (0.72, 0.80, 1.0)
    fill_obj = bpy.data.objects.new("Fill", fill_data)
    scene.collection.objects.link(fill_obj)
    fill_obj.location = Vector((-6.0, -5.0, 9.0))
    fill_obj.rotation_euler = (Vector((0, 0, 0.5)) - fill_obj.location).to_track_quat("-Z", "Y").to_euler()

    world = bpy.data.worlds.new("LunarWorld")
    scene.world = world
    world.use_nodes = True
    bg = world.node_tree.nodes.get("Background")
    if bg:
        bg.inputs["Color"].default_value = (0.04, 0.045, 0.06, 1.0)
        bg.inputs["Strength"].default_value = 0.65

    cam_data = bpy.data.cameras.new("PreviewCam")
    cam_data.lens = 42.0
    cam_obj = bpy.data.objects.new("PreviewCam", cam_data)
    scene.collection.objects.link(cam_obj)
    cam_obj.location = Vector((0.4, -cam_dist, cam_height))
    cam_obj.rotation_euler = (Vector((0.0, 0.0, 0.48)) - cam_obj.location).to_track_quat("-Z", "Y").to_euler()
    scene.camera = cam_obj

    scene.render.engine = "CYCLES"
    scene.cycles.device = "CPU"
    scene.cycles.samples = samples
    scene.cycles.use_denoising = True
    scene.render.resolution_x = res_x
    scene.render.resolution_y = res_y
    scene.render.image_settings.file_format = "PNG"
    scene.render.filepath = out_png
    scene.view_settings.view_transform = "AgX"

    bpy.ops.render.render(write_still=True)
    print(f"[BLENDER_KIT] Rendered contact sheet: {out_png}")


def render_closeup_preview(stem: str, build_fn, is_iron: bool, out_png: str,
                           cam_loc: Vector = None, target: Vector = None,
                           res_x: int = 960, res_y: int = 640, samples: int = 36):
    """High-resolution close-up Cycles preview for inspecting hero engineering detail."""
    clear_scene()
    mats = create_ironworks_materials() if is_iron else create_biosphere_materials()
    build_fn(mats)
    scene = bpy.context.scene
    tgt = target if target is not None else Vector((0.0, -0.05, 0.56))
    cloc = cam_loc if cam_loc is not None else Vector((2.15, -2.95, 2.05))

    bpy.ops.mesh.primitive_plane_add(size=14.0, location=(0, 0, 0))
    ground = bpy.context.active_object
    gmat = bpy.data.materials.new("tmp_regolith")
    gmat.use_nodes = True
    bsdf = gmat.node_tree.nodes.get("Principled BSDF")
    if bsdf:
        bsdf.inputs["Base Color"].default_value = (0.26, 0.27, 0.29, 1.0)
        bsdf.inputs["Roughness"].default_value = 0.92
    ground.data.materials.append(gmat)

    sun_data = bpy.data.lights.new("Sun", type="SUN")
    sun_data.energy = 4.5
    sun_data.color = (1.0, 0.98, 0.95)
    sun_obj = bpy.data.objects.new("Sun", sun_data)
    scene.collection.objects.link(sun_obj)
    sun_obj.rotation_euler = Euler((math.radians(50), math.radians(15), math.radians(-38)), "XYZ")

    fill_data = bpy.data.lights.new("Fill", type="AREA")
    fill_data.energy = 26.0
    fill_data.size = 4.5
    fill_data.color = (0.70, 0.80, 1.0)
    fill_obj = bpy.data.objects.new("Fill", fill_data)
    scene.collection.objects.link(fill_obj)
    fill_obj.location = Vector((-3.5, -2.5, 3.2))
    fill_obj.rotation_euler = (tgt - fill_obj.location).to_track_quat("-Z", "Y").to_euler()

    rim_data = bpy.data.lights.new("Rim", type="AREA")
    rim_data.energy = 16.0
    rim_data.size = 3.0
    rim_data.color = (0.85, 0.88, 1.0)
    rim_obj = bpy.data.objects.new("Rim", rim_data)
    scene.collection.objects.link(rim_obj)
    rim_obj.location = Vector((3.2, 3.0, 2.8))
    rim_obj.rotation_euler = (tgt - rim_obj.location).to_track_quat("-Z", "Y").to_euler()

    world = bpy.data.worlds.new("LunarWorld")
    scene.world = world
    world.use_nodes = True
    bg = world.node_tree.nodes.get("Background")
    if bg:
        bg.inputs["Color"].default_value = (0.04, 0.045, 0.06, 1.0)
        bg.inputs["Strength"].default_value = 0.65

    cam_data = bpy.data.cameras.new("PreviewCam")
    cam_data.lens = 50.0
    cam_obj = bpy.data.objects.new("PreviewCam", cam_data)
    scene.collection.objects.link(cam_obj)
    cam_obj.location = cloc
    cam_obj.rotation_euler = (tgt - cloc).to_track_quat("-Z", "Y").to_euler()
    scene.camera = cam_obj

    scene.render.engine = "CYCLES"
    scene.cycles.device = "CPU"
    scene.cycles.samples = samples
    scene.cycles.use_denoising = True
    scene.render.resolution_x = res_x
    scene.render.resolution_y = res_y
    scene.render.image_settings.file_format = "PNG"
    scene.render.filepath = out_png
    scene.view_settings.view_transform = "AgX"

    bpy.ops.render.render(write_still=True)
    print(f"[BLENDER_KIT] Rendered closeup {stem}: {out_png}")


def run_batch(models: list, contact_sheet_name: str = None, render_previews: bool = False,
              cols: int = 4, spacing: float = 2.8, cam_height: float = 6.0, cam_dist: float = 11.2):
    """Exports every (stem_name, build_fn, is_ironworks) model individually, then optionally renders a contact sheet."""
    for stem, fn, is_iron in models:
        clear_scene()
        mats = create_ironworks_materials() if is_iron else create_biosphere_materials()
        fn(mats)
        export_glb_and_blend(stem)
    if render_previews and contact_sheet_name:
        render_contact_sheet(
            models, os.path.join(PREVIEW_DIR, contact_sheet_name),
            cols=cols, spacing=spacing, cam_height=cam_height, cam_dist=cam_dist,
        )
