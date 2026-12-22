"""
Blender 5.0 hard-surface generator for Lunar Lieutenant:
  Solstice Biosphere (Hub #1) Anti-Air Battery:
    assets/models/antiair_biosphere.{blend,glb}

Reuses existing 512x512 PBR textures from assets/textures/lunar_hub/
(hull_albedo.png, hull_normal.png, hull_roughness.png) without overwriting them.

Coordinate convention:
  - Blender Z-up; export_yup=True maps Blender (+X, +Y, +Z) -> Godot (+X, -Z, +Y).
  - Turret front & barrels face Blender -Y (-> Godot +Z), pitched +32 deg upward.
  - AnimTurret origin sits at (0, 0, 0.38) (-> Godot (0, 0.38, 0)) for clean 360 deg swivel.

Run via:
  "C:\Program Files\Blender Foundation\Blender 5.0\blender.exe" --background --python tools/build_antiair_model.py -- --render-previews
"""

import math
import os
import sys
import bpy
import bmesh
from mathutils import Vector, Matrix, Euler


SCRIPT_DIR = os.path.dirname(os.path.abspath(__file__))
PROJECT_DIR = os.path.dirname(SCRIPT_DIR)
MODELS_DIR = os.path.join(PROJECT_DIR, "assets", "models")
TEX_DIR = os.path.join(PROJECT_DIR, "assets", "textures", "lunar_hub")
PREVIEW_DIR = os.path.join(MODELS_DIR, "previews")

ARGV = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
RENDER_PREVIEWS = "--render-previews" in ARGV

os.makedirs(MODELS_DIR, exist_ok=True)
if RENDER_PREVIEWS:
    os.makedirs(PREVIEW_DIR, exist_ok=True)


# =============================================================================
# SCENE & MATERIAL HELPERS
# =============================================================================

def clear_scene():
    bpy.ops.wm.read_factory_settings(use_empty=True)


def _load_tex_node(nodes, filepath: str, non_color: bool = False):
    img = bpy.data.images.load(filepath, check_existing=True)
    img.colorspace_settings.name = "Non-Color" if non_color else "sRGB"
    tex = nodes.new("ShaderNodeTexImage")
    tex.image = img
    return tex


def create_materials() -> dict:
    hull_alb = os.path.join(TEX_DIR, "hull_albedo.png")
    hull_nrm = os.path.join(TEX_DIR, "hull_normal.png")
    hull_rgh = os.path.join(TEX_DIR, "hull_roughness.png")
    for p in (hull_alb, hull_nrm, hull_rgh):
        if not os.path.isfile(p):
            raise FileNotFoundError(f"Required lunar_hub texture missing: {p}")

    mats = {}

    def make_pbr(name, base_col, metallic, roughness, tex_albedo=None, tex_normal=None,
                 tex_rough=None, normal_strength=1.0, emission_col=None, emission_strength=0.0,
                 coat_weight=0.0, coat_rough=0.1):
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

        mats[name] = m
        return m

    make_pbr(
        "mat_hull_titanium",
        base_col=(0.92, 0.93, 0.95),
        metallic=0.38,
        roughness=0.40,
        tex_albedo=hull_alb,
        tex_normal=hull_nrm,
        tex_rough=hull_rgh,
        normal_strength=0.95,
    )
    make_pbr(
        "mat_dome_frame",
        base_col=(0.56, 0.59, 0.64),
        metallic=0.84,
        roughness=0.28,
        tex_normal=hull_nrm,
        normal_strength=0.35,
    )
    make_pbr(
        "mat_dark_steel",
        base_col=(0.15, 0.16, 0.19),
        metallic=0.76,
        roughness=0.42,
        tex_normal=hull_nrm,
        normal_strength=0.50,
    )
    make_pbr(
        "mat_accent_team",
        base_col=(0.52, 0.24, 0.92),
        metallic=0.45,
        roughness=0.26,
    )
    make_pbr(
        "mat_3_emissive",
        base_col=(0.58, 0.22, 1.0),
        metallic=0.10,
        roughness=0.12,
        emission_col=(0.60, 0.20, 1.0),
        emission_strength=2.2,
        coat_weight=0.5,
        coat_rough=0.1,
    )
    return mats


# =============================================================================
# PART BUILDER (MULTI-MATERIAL BMESH WITH CYLINDRICAL / BOX UVS & TANGENT HYGIENE)
# =============================================================================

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

    def _tag_and_box_uv(self, faces, mat_index: int, uv_scale: float = 0.75):
        for f in faces:
            f.material_index = mat_index
            f.smooth = False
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
                    len_scale: float = 0.65, smooth_sides: bool = True, circ_tiles: float = 2.0):
        for f in faces:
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
                rot: Euler = None, bevel: float = 0.0, segments: int = 1, uv_scale: float = 0.9,
                smooth_bevel: bool = False):
        sx, sy, sz = size.x, size.y, size.z
        local_xf = Matrix.Translation(center) @ (rot.to_matrix().to_4x4() if rot else Matrix.Identity(4))
        full_xf = (xf @ local_xf) if xf is not None else local_xf
        scale_mat = Matrix.Diagonal((sx, sy, sz, 1.0))
        res = bmesh.ops.create_cube(self.bm, size=1.0, matrix=scale_mat)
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
            new_verts = {v for v in (set(verts) | set(bev.get("verts", []))) if v.is_valid}
            faces = [f for f in self.bm.faces if f.is_valid and all(v in new_verts for v in f.verts)]
            verts = list(new_verts)

        bmesh.ops.transform(self.bm, matrix=full_xf, verts=verts)
        for f in faces:
            f.normal_update()
        mi = self._get_mat_index(mat_name)
        self._tag_and_box_uv(faces, mi, uv_scale=uv_scale)
        if smooth_bevel and bevel > 0.0:
            for f in faces:
                f.smooth = True

    def add_cylinder(self, mat_name: str, center: Vector, r1: float, r2: float, height: float,
                     segs: int = 24, xf: Matrix = None, rot: Euler = None, cap_ends: bool = True,
                     smooth: bool = True, uv_scale: float = 0.85, circ_tiles: float = 2.0):
        local_xf = Matrix.Translation(center) @ (rot.to_matrix().to_4x4() if rot else Matrix.Identity(4))
        full_xf = (xf @ local_xf) if xf is not None else local_xf
        res = bmesh.ops.create_cone(
            self.bm,
            cap_ends=cap_ends,
            cap_tris=False,
            segments=segs,
            radius1=r1,
            radius2=r2,
            depth=height,
            matrix=full_xf,
        )
        vert_set = set(res["verts"])
        faces = [f for f in self.bm.faces if all(v in vert_set for v in f.verts)]
        for f in faces:
            f.normal_update()
        mi = self._get_mat_index(mat_name)
        self._tag_cyl_uv(faces, mi, full_xf.inverted(), radius_ref=max(r1, r2), len_scale=uv_scale,
                         smooth_sides=smooth, circ_tiles=circ_tiles)

    def add_frustum_ring(self, mat_name: str, z_bot: float, z_top: float, r_in_b: float, r_out_b: float,
                         r_in_t: float, r_out_t: float, segs: int = 36, xf: Matrix = None,
                         smooth: bool = True, uv_scale: float = 0.85, circ_tiles: float = 2.0):
        """Creates a closed hollow ring/collar whose profile can taper from bottom to top."""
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
            faces.append(self.bm.faces.new((v_ob[i], v_ob[j], v_ot[j], v_ot[i])))  # outer
            faces.append(self.bm.faces.new((v_it[i], v_it[j], v_ib[j], v_ib[i])))  # inner
            faces.append(self.bm.faces.new((v_ot[i], v_ot[j], v_it[j], v_it[i])))  # top
            faces.append(self.bm.faces.new((v_ib[i], v_ib[j], v_ob[j], v_ob[i])))  # bottom
        bmesh.ops.recalc_face_normals(self.bm, faces=faces)
        mi = self._get_mat_index(mat_name)
        self._tag_cyl_uv(faces, mi, inv_xf, radius_ref=max(r_out_b, r_out_t), len_scale=uv_scale,
                         smooth_sides=smooth, circ_tiles=circ_tiles)

    def add_strut(self, mat_name: str, p0: Vector, p1: Vector, r0: float, r1: float = None,
                  segs: int = 12, xf: Matrix = None, cap_ends: bool = True, smooth: bool = True):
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
            self.bm,
            cap_ends=cap_ends,
            cap_tris=False,
            segments=segs,
            radius1=r0,
            radius2=r1,
            depth=length,
            matrix=full_xf,
        )
        vert_set = set(res["verts"])
        faces = [f for f in self.bm.faces if all(v in vert_set for v in f.verts)]
        for f in faces:
            f.normal_update()
        mi = self._get_mat_index(mat_name)
        self._tag_cyl_uv(faces, mi, full_xf.inverted(), radius_ref=max(r0, r1), len_scale=1.2,
                         smooth_sides=smooth, circ_tiles=1.0)

    def add_torus(self, mat_name: str, center: Vector, major_r: float, minor_r: float,
                  major_segs: int = 32, minor_segs: int = 8, xf: Matrix = None, rot: Euler = None):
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
                pt = full_xf @ Vector((ca * rr, sa * rr, sb * minor_r))
                ring.append(self.bm.verts.new(pt))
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

    def build_object(self, parent=None, location: Vector = None):
        bmesh.ops.recalc_face_normals(self.bm, faces=list(self.bm.faces))
        bmesh.ops.triangulate(self.bm, faces=list(self.bm.faces))
        mesh = bpy.data.meshes.new(self.name)
        self.bm.to_mesh(mesh)
        self.bm.free()

        for mname in self.mat_order:
            mesh.materials.append(self.mats[mname])

        tri_count = len(mesh.polygons)
        print(f"[ANTIAIR] Built {self.name:<14} tris={tri_count:6d} mats={len(self.mat_order)}")

        obj = bpy.data.objects.new(self.name, mesh)
        if location is not None:
            obj.location = location
        bpy.context.scene.collection.objects.link(obj)
        if parent is not None:
            obj.parent = parent
        return obj


# =============================================================================
# ANTI-AIR MODEL CONSTRUCTION (SOLSTICE BIOSPHERE / HUB #1)
# =============================================================================

TURRET_PIVOT_Z = 0.38
GUN_PITCH_DEG = 32.0
POD_X = 0.48
POD_Z_LOCAL = 0.40  # Guarantees ample clearance above base deck at full 360 deg swivel


def build_base_plinth(pb: PartBuilder):
    """Static circular armored base plinth (R ~ 0.94, anchor pads R ~ 1.04, skirt z=-0.15..0.38)."""
    # 1. Lower dark-steel foundation skirt buried to z = -0.15 for crater-slope seating
    pb.add_cylinder("mat_dark_steel", Vector((0, 0, -0.04)), 0.98, 0.94, 0.22, segs=36, uv_scale=0.65, circ_tiles=3.0)
    pb.add_frustum_ring("mat_dark_steel", 0.04, 0.08, 0.80, 0.96, 0.80, 0.94, segs=36, uv_scale=0.75)

    # 2. Four heavy angled stabilizer anchor feet / ground pads (R ~ 1.04)
    for k in range(4):
        ang = math.radians(45.0 + k * 90.0)
        ca, sa = math.cos(ang), math.sin(ang)
        xf = Matrix.Translation(Vector((0, 0, 0))) @ Euler((0, 0, ang), "XYZ").to_matrix().to_4x4()
        # Ground pad buried below lunar surface
        pb.add_box("mat_dark_steel", Vector((0.97, 0.0, -0.065)), Vector((0.26, 0.28, 0.17)), xf=xf, bevel=0.018)
        # Beveled vertical clamp buttress straddling the team accent band
        pb.add_box("mat_dark_steel", Vector((0.90, 0.0, 0.145)), Vector((0.16, 0.20, 0.24)), xf=xf, bevel=0.016)
        pb.add_box("mat_dome_frame", Vector((0.935, 0.0, 0.155)), Vector((0.06, 0.10, 0.15)), xf=xf, bevel=0.008)
        # Side bolt ears
        for sy in (-0.115, 0.115):
            pb.add_box("mat_dome_frame", Vector((0.94, sy, 0.025)), Vector((0.10, 0.04, 0.06)), xf=xf, bevel=0.005)
        # Slanted gusset cap
        pb.add_box("mat_hull_titanium", Vector((0.86, 0.0, 0.275)), Vector((0.16, 0.15, 0.065)),
                   xf=xf, rot=Euler((0, math.radians(24), 0), "XYZ"), bevel=0.010)

    # 3. Recessed team-colored lower identification ring (matches concept art purple band)
    pb.add_cylinder("mat_accent_team", Vector((0, 0, 0.135)), 0.895, 0.895, 0.165, segs=36, uv_scale=0.8, circ_tiles=3.0)
    # Thin emissive collar strip tucked at base of upper titanium overhang
    pb.add_frustum_ring("mat_3_emissive", 0.205, 0.222, 0.86, 0.902, 0.86, 0.902, segs=36)
    # Vertical dark-steel seam pilasters breaking up the accent ring cleanly
    for k in range(8):
        if k % 2 == 1:
            continue
        ang = math.radians(k * 45.0)
        xf = Euler((0, 0, ang), "XYZ").to_matrix().to_4x4()
        pb.add_box("mat_dark_steel", Vector((0.89, 0.0, 0.135)), Vector((0.06, 0.06, 0.17)), xf=xf, bevel=0.006)
        pb.add_box("mat_dome_frame", Vector((0.915, 0.0, 0.135)), Vector((0.03, 0.026, 0.11)), xf=xf, bevel=0.004)

    # 4. Front (-Y) power conduit socket collar matching concept art energy tube entry
    c_xf = Euler((0, 0, math.radians(-90.0)), "XYZ").to_matrix().to_4x4()  # local +X points to world -Y
    pb.add_box("mat_dark_steel", Vector((0.92, 0.0, 0.115)), Vector((0.26, 0.30, 0.24)), xf=c_xf, bevel=0.018)
    pb.add_box("mat_hull_titanium", Vector((0.89, 0.0, 0.24)), Vector((0.22, 0.26, 0.07)), xf=c_xf, bevel=0.012)
    pb.add_box("mat_dome_frame", Vector((1.03, 0.0, 0.105)), Vector((0.08, 0.20, 0.16)), xf=c_xf, bevel=0.010)
    pb.add_box("mat_dark_steel", Vector((1.06, 0.0, 0.095)), Vector((0.05, 0.13, 0.10)), xf=c_xf, bevel=0.005)
    pb.add_box("mat_3_emissive", Vector((1.065, 0.0, 0.095)), Vector((0.02, 0.09, 0.045)), xf=c_xf)
    pb.add_box("mat_accent_team", Vector((0.97, 0.0, 0.20)), Vector((0.14, 0.19, 0.032)), xf=c_xf, bevel=0.004)

    # 5. Upper beveled NASA white-grey titanium collar ring (R = 0.925 -> 0.72, z = 0.21..0.335)
    pb.add_frustum_ring("mat_hull_titanium", 0.21, 0.265, 0.68, 0.925, 0.68, 0.915, segs=36, uv_scale=0.68, circ_tiles=3.0)
    pb.add_frustum_ring("mat_hull_titanium", 0.265, 0.332, 0.64, 0.915, 0.62, 0.735, segs=36, uv_scale=0.68, circ_tiles=3.0)
    pb.add_frustum_ring("mat_dome_frame", 0.206, 0.220, 0.89, 0.935, 0.89, 0.935, segs=36, uv_scale=0.8)

    # 8 radial structural bevel ribs & machined rim fasteners on the upper collar
    for k in range(8):
        ang = math.radians(k * 45.0)
        xf = Euler((0, 0, ang), "XYZ").to_matrix().to_4x4()
        pb.add_box("mat_dome_frame", Vector((0.825, 0.0, 0.292)), Vector((0.20, 0.055, 0.048)),
                   xf=xf, rot=Euler((0, math.radians(20), 0), "XYZ"), bevel=0.007)
        # Rim fasteners flanking each rib
        for oy in (-0.08, 0.08):
            pb.add_cylinder("mat_dome_frame", Vector((0.875, oy, 0.275)), 0.014, 0.014, 0.025,
                            segs=8, xf=xf, rot=Euler((0, math.radians(18), 0), "XYZ"))

    # 6. Stepped inner dark-steel slewing bearing raceway & ring gear collar (top at z = 0.38)
    pb.add_cylinder("mat_dark_steel", Vector((0, 0, 0.335)), 0.69, 0.65, 0.08, segs=36, uv_scale=0.8)
    pb.add_frustum_ring("mat_dome_frame", 0.335, 0.362, 0.56, 0.645, 0.55, 0.625, segs=36, uv_scale=0.9)
    # Recessed ring gear teeth peeking inside raceway rim
    for k in range(24):
        ang = 2.0 * math.pi * k / 24.0
        xf = Euler((0, 0, ang), "XYZ").to_matrix().to_4x4()
        pb.add_box("mat_dark_steel", Vector((0.57, 0.0, 0.362)), Vector((0.045, 0.055, 0.035)), xf=xf, bevel=0.004)
    # Subtle glowing bearing seam
    pb.add_torus("mat_3_emissive", Vector((0, 0, 0.365)), 0.535, 0.012, major_segs=36, minor_segs=6)
    pb.add_cylinder("mat_dark_steel", Vector((0, 0, 0.365)), 0.525, 0.515, 0.03, segs=32)


def build_rotary_gun_pod(pb: PartBuilder, side_sign: float):
    """
    Builds one flanking rotary flak/autocannon pod in AnimTurret local space.
    Pivot sits at (side_sign * POD_X, 0.0, POD_Z_LOCAL), facing -Y and pitched +GUN_PITCH_DEG.
    """
    # Local pod frame: +Z axis points along the barrel forward direction (-Y rotated up by pitch)
    # Start with +Z pointing to -Y (rotate X by +90 deg), then pitch upward toward +Z (rotate X by -pitch)
    pitch_rad = math.radians(GUN_PITCH_DEG)
    pod_rot = Euler((math.radians(90.0) - pitch_rad, 0.0, 0.0), "XYZ")
    pod_xf = Matrix.Translation(Vector((side_sign * POD_X, 0.0, POD_Z_LOCAL))) @ pod_rot.to_matrix().to_4x4()

    # 1. Rear stepped recoil / ammo drum end-cap (local z = -0.32 .. -0.14)
    pb.add_cylinder("mat_dark_steel", Vector((0, 0, -0.22)), 0.185, 0.205, 0.16, segs=24, xf=pod_xf, circ_tiles=2.0)
    pb.add_cylinder("mat_dome_frame", Vector((0, 0, -0.31)), 0.135, 0.165, 0.055, segs=20, xf=pod_xf, circ_tiles=2.0)
    pb.add_cylinder("mat_dark_steel", Vector((0, 0, -0.342)), 0.085, 0.105, 0.038, segs=16, xf=pod_xf)
    pb.add_torus("mat_dome_frame", Vector((0, 0, -0.295)), 0.155, 0.014, major_segs=24, minor_segs=6, xf=pod_xf)
    # Perimeter bolts on rear drum
    for k in range(8):
        a = k * (math.pi * 0.25)
        pb.add_cylinder("mat_dome_frame", Vector((math.cos(a) * 0.168, math.sin(a) * 0.168, -0.28)),
                        0.013, 0.013, 0.03, segs=6, xf=pod_xf)

    # 2. Main armored cylindrical NASA titanium receiver shroud (local z = -0.15 .. +0.30)
    pb.add_cylinder("mat_hull_titanium", Vector((0, 0, 0.075)), 0.215, 0.208, 0.45, segs=24, xf=pod_xf, uv_scale=0.95, circ_tiles=2.0)
    # Clamping rings at rear and front of receiver
    pb.add_frustum_ring("mat_dark_steel", -0.165, -0.115, 0.19, 0.226, 0.19, 0.226, segs=24, xf=pod_xf)
    pb.add_frustum_ring("mat_dome_frame", 0.275, 0.315, 0.185, 0.224, 0.185, 0.218, segs=24, xf=pod_xf)

    # Chamfered longitudinal armor ribs wrapping the receiver (top, outer, bottom, inner trunnion cheek)
    for ang_deg in (0, 90, 180, 270):
        ra = math.radians(ang_deg)
        rxf = pod_xf @ Euler((0, 0, ra), "XYZ").to_matrix().to_4x4()
        pb.add_box("mat_hull_titanium", Vector((0.208, 0.0, 0.075)), Vector((0.048, 0.095, 0.38)),
                   xf=rxf, bevel=0.010)
    # Diagonal chamfer fairing panels on upper-outer and lower-outer quarters
    for ang_deg in (45, 135, 225, 315):
        ra = math.radians(ang_deg)
        rxf = pod_xf @ Euler((0, 0, ra), "XYZ").to_matrix().to_4x4()
        pb.add_box("mat_dark_steel", Vector((0.205, 0.0, 0.075)), Vector((0.026, 0.055, 0.32)),
                   xf=rxf, bevel=0.005)

    # Dorsal team accent stripe & thin status LED slit on outer-top shoulder (visible from high 3/4 view)
    # In pod_xf: local +X is world +X, local +Y is world upward-back normal of the barrel!
    pb.add_box("mat_accent_team", Vector((0.0, 0.222, 0.08)), Vector((0.075, 0.024, 0.26)), xf=pod_xf, bevel=0.005)
    pb.add_box("mat_3_emissive", Vector((0.0, 0.236, 0.10)), Vector((0.028, 0.014, 0.16)), xf=pod_xf)
    # Side trunnion collar plate facing inward toward central fire-control block
    in_xf = pod_xf @ Euler((0, 0, math.pi if side_sign > 0 else 0.0), "XYZ").to_matrix().to_4x4()
    pb.add_cylinder("mat_dark_steel", Vector((0.22, 0.0, 0.02)), 0.115, 0.115, 0.07,
                    segs=16, xf=in_xf, rot=Euler((0, math.radians(90), 0), "XYZ"))

    # 3. Ribbed forward cooling collar / fluted barrel shroud (local z = 0.30 .. 0.49)
    pb.add_cylinder("mat_dark_steel", Vector((0, 0, 0.39)), 0.178, 0.162, 0.18, segs=20, xf=pod_xf, circ_tiles=2.0)
    for k in range(3):
        rz = 0.335 + k * 0.052
        rr = 0.194 - k * 0.006
        pb.add_frustum_ring("mat_dome_frame", rz - 0.016, rz + 0.016, 0.145, rr, 0.145, rr, segs=20, xf=pod_xf)
    # Cooling shroud radial flutes
    for k in range(12):
        a = k * (2.0 * math.pi / 12.0)
        fxf = pod_xf @ Euler((0, 0, a), "XYZ").to_matrix().to_4x4()
        pb.add_box("mat_dark_steel", Vector((0.176, 0.0, 0.395)), Vector((0.028, 0.022, 0.15)), xf=fxf, bevel=0.003)

    # Front muzzle plate closing the cooling collar cleanly
    pb.add_cylinder("mat_dark_steel", Vector((0, 0, 0.485)), 0.155, 0.148, 0.028, segs=20, xf=pod_xf)

    # 4. 6-barrel rotary flak cluster extending from local z = 0.47 to z = 1.12 (~0.65u past collar)
    ring_r = 0.088
    barrel_r = 0.024
    for k in range(6):
        a = k * (math.pi / 3.0) + math.pi / 6.0
        bx = math.cos(a) * ring_r
        by = math.sin(a) * ring_r
        # Main barrel tube
        pb.add_cylinder("mat_dark_steel", Vector((bx, by, 0.785)), barrel_r, barrel_r * 0.94, 0.63,
                        segs=12, xf=pod_xf, smooth=True, uv_scale=1.2)
        # Chamfered muzzle brake tip
        pb.add_cylinder("mat_dome_frame", Vector((bx, by, 1.095)), barrel_r * 1.12, barrel_r * 1.04, 0.068,
                        segs=12, xf=pod_xf, smooth=True)
        # Dark recessed bore lip
        pb.add_cylinder("mat_dark_steel", Vector((bx, by, 1.132)), barrel_r * 0.88, barrel_r * 0.72, 0.018,
                        segs=12, xf=pod_xf, smooth=True)
    # Central rotary drive spindle
    pb.add_cylinder("mat_dome_frame", Vector((0, 0, 0.75)), 0.032, 0.026, 0.56, segs=12, xf=pod_xf)

    # Two machined barrel clamp rings (mid-barrel and near-muzzle)
    for cz, thick in ((0.76, 0.055), (1.00, 0.062)):
        pb.add_frustum_ring("mat_dome_frame", cz - thick * 0.5, cz + thick * 0.5, 0.055, 0.132, 0.055, 0.132,
                            segs=20, xf=pod_xf, smooth=True)
        pb.add_torus("mat_dark_steel", Vector((0, 0, cz)), 0.132, 0.008, major_segs=20, minor_segs=6, xf=pod_xf)


def build_turret_head(pb: PartBuilder):
    """Articulated turret assembly in local space relative to (0, 0, TURRET_PIVOT_Z), facing Blender -Y."""
    # 1. Circular dark-steel slewing pedestal neck rotating inside the base bearing ring
    pb.add_cylinder("mat_dark_steel", Vector((0, 0, 0.045)), 0.46, 0.43, 0.13, segs=32, uv_scale=0.9)
    pb.add_frustum_ring("mat_hull_titanium", 0.05, 0.13, 0.34, 0.45, 0.32, 0.40, segs=32, uv_scale=0.8)
    pb.add_frustum_ring("mat_dome_frame", 0.125, 0.155, 0.28, 0.405, 0.28, 0.39, segs=28)

    # Lower yoke cradle base plate supporting central sensor core & trunnions
    pb.add_box("mat_dark_steel", Vector((0.0, 0.02, 0.185)), Vector((0.56, 0.58, 0.11)), bevel=0.022)
    pb.add_box("mat_dome_frame", Vector((0.0, 0.02, 0.215)), Vector((0.48, 0.52, 0.045)), bevel=0.010)

    # 2. Central armored fire-control & sensor core (faceted NASA titanium housing)
    pb.add_box("mat_dark_steel", Vector((0.0, 0.04, 0.38)), Vector((0.38, 0.58, 0.34)), bevel=0.025)
    # Main upper titanium cowl angled forward slightly like the concept art
    pb.add_box("mat_hull_titanium", Vector((0.0, 0.03, 0.43)), Vector((0.34, 0.52, 0.30)), bevel=0.042, segments=2, smooth_bevel=True)
    # Sloped top crest deck
    pb.add_box("mat_hull_titanium", Vector((0.0, -0.02, 0.57)), Vector((0.28, 0.40, 0.09)),
               rot=Euler((math.radians(8.0), 0.0, 0.0), "XYZ"), bevel=0.020)
    # Dorsal team accent crest panel + thin emissive tracker strip (matches purple top crest in concept art)
    pb.add_box("mat_accent_team", Vector((0.0, 0.00, 0.618)), Vector((0.18, 0.26, 0.028)),
               rot=Euler((math.radians(8.0), 0.0, 0.0), "XYZ"), bevel=0.006)
    pb.add_box("mat_3_emissive", Vector((0.0, -0.03, 0.632)), Vector((0.065, 0.14, 0.016)),
               rot=Euler((math.radians(8.0), 0.0, 0.0), "XYZ"))
    # Side armor cheek fairings
    for sx in (-1.0, 1.0):
        pb.add_box("mat_hull_titanium", Vector((sx * 0.195, 0.04, 0.39)), Vector((0.06, 0.42, 0.25)), bevel=0.014)
        pb.add_box("mat_dome_frame", Vector((sx * 0.215, -0.06, 0.36)), Vector((0.035, 0.16, 0.10)), bevel=0.006)

    # Front (-Y) recessed electro-optical fire-control sensor pod
    pb.add_box("mat_dark_steel", Vector((0.0, -0.255, 0.42)), Vector((0.26, 0.11, 0.20)), bevel=0.016)
    pb.add_box("mat_dome_frame", Vector((0.0, -0.29, 0.425)), Vector((0.22, 0.06, 0.16)), bevel=0.010)
    # Dual sensor lenses (primary tracking optic + secondary laser rangefinder)
    pb.add_cylinder("mat_dark_steel", Vector((-0.045, -0.32, 0.425)), 0.056, 0.048, 0.045,
                    segs=16, rot=Euler((math.radians(90), 0, 0), "XYZ"))
    pb.add_cylinder("mat_3_emissive", Vector((-0.045, -0.34, 0.425)), 0.038, 0.038, 0.018,
                    segs=16, rot=Euler((math.radians(90), 0, 0), "XYZ"))
    pb.add_cylinder("mat_dark_steel", Vector((0.062, -0.32, 0.435)), 0.032, 0.028, 0.04,
                    segs=12, rot=Euler((math.radians(90), 0, 0), "XYZ"))
    pb.add_cylinder("mat_3_emissive", Vector((0.062, -0.338, 0.435)), 0.020, 0.020, 0.015,
                    segs=12, rot=Euler((math.radians(90), 0, 0), "XYZ"))

    # Rear (+Y) armored backpack with louvered cooling vents & compact whip antenna
    pb.add_box("mat_dark_steel", Vector((0.0, 0.31, 0.39)), Vector((0.30, 0.14, 0.24)), bevel=0.018)
    for k in range(4):
        vz = 0.31 + k * 0.048
        pb.add_box("mat_dome_frame", Vector((0.0, 0.382, vz)), Vector((0.22, 0.022, 0.018)),
                   rot=Euler((math.radians(-22), 0, 0), "XYZ"), bevel=0.003)
    pb.add_box("mat_3_emissive", Vector((0.0, 0.375, 0.495)), Vector((0.12, 0.018, 0.022)))
    # Compact radar telemetry mast on rear-left corner
    pb.add_cylinder("mat_dark_steel", Vector((-0.11, 0.22, 0.59)), 0.024, 0.018, 0.08, segs=10)
    pb.add_strut("mat_dome_frame", Vector((-0.11, 0.22, 0.62)), Vector((-0.11, 0.22, 0.88)), 0.008, 0.004, segs=8)
    pb.add_cylinder("mat_3_emissive", Vector((-0.11, 0.22, 0.885)), 0.012, 0.012, 0.018, segs=8)

    # 3. Heavy transverse trunnion axle & elevation hydraulic actuators spanning to x = +-POD_X
    pb.add_cylinder("mat_dark_steel", Vector((0.0, 0.0, POD_Z_LOCAL)), 0.105, 0.105, POD_X * 1.92,
                    segs=20, rot=Euler((0, math.radians(90), 0), "XYZ"))
    pb.add_cylinder("mat_dome_frame", Vector((0.0, 0.0, POD_Z_LOCAL)), 0.128, 0.128, 0.62,
                    segs=20, rot=Euler((0, math.radians(90), 0), "XYZ"))
    for sx in (-1.0, 1.0):
        # Armored collar housing bridging core to pod
        pb.add_box("mat_dark_steel", Vector((sx * 0.295, 0.0, POD_Z_LOCAL)), Vector((0.12, 0.24, 0.21)), bevel=0.016)
        pb.add_cylinder("mat_dome_frame", Vector((sx * 0.34, 0.0, POD_Z_LOCAL)), 0.095, 0.095, 0.05,
                        segs=16, rot=Euler((0, math.radians(90), 0), "XYZ"))
        # Hydraulic elevation actuator piston from lower yoke to forward pod underside
        p_base = Vector((sx * 0.27, -0.18, 0.20))
        p_mid = Vector((sx * 0.35, -0.22, 0.31))
        p_top = Vector((sx * 0.42, -0.25, 0.41))
        pb.add_strut("mat_dark_steel", p_base, p_mid, 0.032, 0.030, segs=10)
        pb.add_strut("mat_dome_frame", p_mid, p_top, 0.019, 0.019, segs=10)

    # 4. Twin flanking rotary flak/autocannon pods
    build_rotary_gun_pod(pb, -1.0)
    build_rotary_gun_pod(pb, +1.0)


def build_antiair(mats: dict):
    root = bpy.data.objects.new("AntiAirRoot", None)
    bpy.context.scene.collection.objects.link(root)

    pb_base = PartBuilder("Mesh", mats)
    build_base_plinth(pb_base)
    pb_base.build_object(parent=root)

    pb_turret = PartBuilder("AnimTurret", mats)
    build_turret_head(pb_turret)
    pb_turret.build_object(parent=root, location=Vector((0.0, 0.0, TURRET_PIVOT_Z)))
    return root


# =============================================================================
# EXPORT & CYCLES PREVIEW RENDERING
# =============================================================================

def export_model(blend_path: str, glb_path: str):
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
    print(f"[ANTIAIR] Exported {blend_path} & {glb_path}")


def render_preview(out_png: str, cam_loc: Vector, target: Vector):
    scene = bpy.context.scene
    # Temporary ground plane & lights (created after export so they are not saved into GLB)
    temp_objs = []
    bpy.ops.mesh.primitive_plane_add(size=14.0, location=(0.0, 0.0, 0.0))
    ground = bpy.context.active_object
    gmat = bpy.data.materials.new("tmp_regolith")
    gmat.use_nodes = True
    bsdf = gmat.node_tree.nodes.get("Principled BSDF")
    if bsdf:
        bsdf.inputs["Base Color"].default_value = (0.28, 0.29, 0.31, 1.0)
        bsdf.inputs["Roughness"].default_value = 0.92
    ground.data.materials.append(gmat)
    temp_objs.append(ground)

    sun_data = bpy.data.lights.new("Sun", type="SUN")
    sun_data.energy = 4.5
    sun_data.color = (1.0, 0.98, 0.95)
    sun_obj = bpy.data.objects.new("Sun", sun_data)
    scene.collection.objects.link(sun_obj)
    sun_obj.rotation_euler = Euler((math.radians(50), math.radians(15), math.radians(-38)), "XYZ")
    temp_objs.append(sun_obj)

    fill_data = bpy.data.lights.new("Fill", type="AREA")
    fill_data.energy = 24.0
    fill_data.size = 4.0
    fill_data.color = (0.70, 0.80, 1.0)
    fill_obj = bpy.data.objects.new("Fill", fill_data)
    scene.collection.objects.link(fill_obj)
    fill_obj.location = Vector((-3.5, -2.5, 3.2))
    fill_obj.rotation_euler = (target - fill_obj.location).to_track_quat("-Z", "Y").to_euler()
    temp_objs.append(fill_obj)

    rim_data = bpy.data.lights.new("Rim", type="AREA")
    rim_data.energy = 16.0
    rim_data.size = 3.0
    rim_data.color = (0.85, 0.88, 1.0)
    rim_obj = bpy.data.objects.new("Rim", rim_data)
    scene.collection.objects.link(rim_obj)
    rim_obj.location = Vector((3.2, 3.0, 2.8))
    rim_obj.rotation_euler = (target - rim_obj.location).to_track_quat("-Z", "Y").to_euler()
    temp_objs.append(rim_obj)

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
    cam_obj.location = cam_loc
    cam_obj.rotation_euler = (target - cam_loc).to_track_quat("-Z", "Y").to_euler()
    scene.camera = cam_obj
    temp_objs.append(cam_obj)

    scene.render.engine = "CYCLES"
    scene.cycles.device = "CPU"
    scene.cycles.samples = 36
    scene.cycles.use_denoising = True
    scene.render.resolution_x = 960
    scene.render.resolution_y = 640
    scene.render.image_settings.file_format = "PNG"
    scene.render.filepath = out_png
    scene.view_settings.view_transform = "AgX"

    bpy.ops.render.render(write_still=True)
    print(f"[ANTIAIR] Rendered preview: {out_png}")

    for obj in temp_objs:
        bpy.data.objects.remove(obj, do_unlink=True)


def main():
    clear_scene()
    mats = create_materials()
    build_antiair(mats)
    export_model(
        os.path.join(MODELS_DIR, "antiair_biosphere.blend"),
        os.path.join(MODELS_DIR, "antiair_biosphere.glb"),
    )
    if RENDER_PREVIEWS:
        render_preview(
            os.path.join(PREVIEW_DIR, "antiair_biosphere_hero.png"),
            cam_loc=Vector((2.1, -2.9, 2.05)),
            target=Vector((0.0, -0.05, 0.56)),
        )
        # Rotate turret 140 deg to verify unobstructed rear/side swivel silhouette
        turret = bpy.data.objects.get("AnimTurret")
        if turret:
            turret.rotation_euler = Euler((0.0, 0.0, math.radians(140.0)), "XYZ")
        render_preview(
            os.path.join(PREVIEW_DIR, "antiair_biosphere_rear.png"),
            cam_loc=Vector((2.3, -2.8, 1.95)),
            target=Vector((0.0, 0.0, 0.56)),
        )
    print("[ANTIAIR] Build complete!")


if __name__ == "__main__":
    main()
