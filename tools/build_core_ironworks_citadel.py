"""
Blender 5.0 procedural hard-surface generator for Lunar Lieutenant:
  Vulcan Ironworks Command Core ("Fortified Octagonal Bastion"):
    - assets/models/core_ironworks_citadel.{blend,glb}
    - assets/textures/lunar_citadel/citadel_{albedo,normal,roughness}.png (512x512 seamless PBR)
    - Optional Cycles preview render (--render-previews)

Follows .agents/skills/lunar-3d-modeling/SKILL.md conventions:
  - Triangulated MikkTSpace tangents, grounded skirt (z = -0.18), no baked ground ring
  - Realistic weathered dark charcoal/gunmetal armor (`mat_citadel_armor`, `mat_dark_steel`, `mat_dome_frame`)
  - Team-tinted emissive central reactor well, twin upper visor slits, hangar glows (`mat_3_emissive`)
    and subtle trim accents (`mat_accent_team`)

Run via:
  "C:\Program Files\Blender Foundation\Blender 5.0\blender.exe" --background --python tools/build_core_ironworks_citadel.py -- --render-previews
"""

import math
import os
import sys
import bpy
import bmesh
from mathutils import Vector, Matrix, Euler
import numpy as np


# =============================================================================
# PATHS & CLI ARGS
# =============================================================================
SCRIPT_DIR = os.path.dirname(os.path.abspath(__file__))
PROJECT_DIR = os.path.dirname(SCRIPT_DIR)
MODELS_DIR = os.path.join(PROJECT_DIR, "assets", "models")
TEX_DIR = os.path.join(PROJECT_DIR, "assets", "textures", "lunar_citadel")
PREVIEW_DIR = os.path.join(PROJECT_DIR, "assets", "models", "previews")

ARGV = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
RENDER_PREVIEWS = "--render-previews" in ARGV

os.makedirs(MODELS_DIR, exist_ok=True)
os.makedirs(TEX_DIR, exist_ok=True)
if RENDER_PREVIEWS:
    os.makedirs(PREVIEW_DIR, exist_ok=True)


# =============================================================================
# 1. PROCEDURAL 512x512 DARK ARMORED CITADEL PBR TEXTURES
# =============================================================================

def _save_rgba_png(arr_rgba: np.ndarray, filepath: str, is_non_color: bool = False) -> str:
    h, w, _ = arr_rgba.shape
    img = bpy.data.images.new("tmp_cit_tex", width=w, height=h, alpha=True, float_buffer=False)
    img.colorspace_settings.name = "Non-Color" if is_non_color else "sRGB"
    flat = np.clip(arr_rgba[::-1, :, :], 0.0, 1.0).astype(np.float32).ravel()
    img.pixels.foreach_set(flat)
    img.filepath_raw = filepath
    img.file_format = "PNG"
    img.save()
    bpy.data.images.remove(img)
    return filepath


def _height_to_normal(height_map: np.ndarray, strength: float = 2.4) -> np.ndarray:
    dx = (np.roll(height_map, -1, axis=1) - np.roll(height_map, 1, axis=1)) * 0.5 * strength
    dy = (np.roll(height_map, -1, axis=0) - np.roll(height_map, 1, axis=0)) * 0.5 * strength
    nx = -dx
    ny = dy
    nz = np.ones_like(height_map)
    inv_len = 1.0 / np.sqrt(nx * nx + ny * ny + nz * nz + 1e-8)
    out = np.zeros((height_map.shape[0], height_map.shape[1], 4), dtype=np.float32)
    out[:, :, 0] = nx * inv_len * 0.5 + 0.5
    out[:, :, 1] = ny * inv_len * 0.5 + 0.5
    out[:, :, 2] = nz * inv_len * 0.5 + 0.5
    out[:, :, 3] = 1.0
    return out


def _tileable_fbm(size: int, base_freq: int, octaves: int, seed: int) -> np.ndarray:
    rng = np.random.default_rng(seed)
    out = np.zeros((size, size), dtype=np.float32)
    amp = 0.5
    freq = base_freq
    norm = 0.0
    yy, xx = np.mgrid[0:size, 0:size].astype(np.float32) / float(size)
    for _ in range(octaves):
        grid = rng.random((freq, freq), dtype=np.float32)
        fx = xx * freq
        fy = yy * freq
        ix0 = np.floor(fx).astype(np.int32) % freq
        iy0 = np.floor(fy).astype(np.int32) % freq
        ix1 = (ix0 + 1) % freq
        iy1 = (iy0 + 1) % freq
        tx = fx - np.floor(fx)
        ty = fy - np.floor(fy)
        tx = tx * tx * (3.0 - 2.0 * tx)
        ty = ty * ty * (3.0 - 2.0 * ty)
        val = (
            (grid[iy0, ix0] * (1 - tx) + grid[iy0, ix1] * tx) * (1 - ty)
            + (grid[iy1, ix0] * (1 - tx) + grid[iy1, ix1] * tx) * ty
        )
        out += val * amp
        norm += amp
        amp *= 0.5
        freq = min(size, freq * 2)
    return out / max(norm, 1e-6)


def generate_citadel_textures() -> dict:
    """Generates heavy weathered charcoal/gunmetal military armor plating PBR maps."""
    sz = 512
    fbm_wear = _tileable_fbm(sz, 8, 5, seed=811)
    fbm_fine = _tileable_fbm(sz, 32, 3, seed=919)
    fbm_scuff = _tileable_fbm(sz, 16, 4, seed=733)

    yy, xx = np.mgrid[0:sz, 0:sz]
    u = xx.astype(np.float32) / sz
    v = yy.astype(np.float32) / sz

    # Heavy interlocking armored slab grid (3x3 main slabs + 6x6 sub-plates)
    px = (u * 3.0) % 1.0
    py = (v * 3.0) % 1.0
    seam_d = np.minimum(np.minimum(px, 1.0 - px), np.minimum(py, 1.0 - py))
    seam = np.clip(1.0 - seam_d / 0.022, 0.0, 1.0)
    # Subtle beveled bright edge-wear highlight right next to each slab seam
    edge_hi = np.clip(1.0 - np.abs(seam_d - 0.032) / 0.018, 0.0, 1.0) * (0.4 + 0.6 * fbm_scuff)

    spx = (u * 6.0) % 1.0
    spy = (v * 6.0) % 1.0
    sub_d = np.minimum(np.minimum(spx, 1.0 - spx), np.minimum(spy, 1.0 - spy))
    sub_seam = np.clip(1.0 - sub_d / 0.014, 0.0, 1.0) * 0.55

    # Per-slab dark graphite value variation
    rng_p = np.random.default_rng(412)
    slab_grid = rng_p.uniform(-0.04, 0.04, (3, 3)).astype(np.float32)
    slab_tone = slab_grid[(yy * 3 // sz) % 3, (xx * 3 // sz) % 3]

    # Recessed armor bolts near slab corners
    bx = np.minimum(np.abs(px - 0.075), np.abs(px - 0.925))
    by = np.minimum(np.abs(py - 0.075), np.abs(py - 0.925))
    bolts = np.clip(1.0 - np.sqrt(bx * bx + by * by) / 0.018, 0.0, 1.0)

    # Height map -> crisp normal map
    h_map = 0.58 - seam * 0.48 - sub_seam * 0.24 - bolts * 0.20 + fbm_fine * 0.07 + fbm_scuff * 0.04

    # Albedo: tactical dark gunmetal-slate with dusty crevices & faint brushed metallic edge wear
    dust = np.clip((fbm_wear - 0.42) * 1.4, 0.0, 1.0)
    val = 0.30 + slab_tone - seam * 0.16 - sub_seam * 0.08 - bolts * 0.09 + edge_hi * 0.07 + dust * 0.06 + (fbm_fine - 0.5) * 0.04
    val = np.clip(val, 0.08, 0.55)
    albedo = np.zeros((sz, sz, 4), dtype=np.float32)
    albedo[:, :, 0] = val * 0.97
    albedo[:, :, 1] = val * 0.985
    albedo[:, :, 2] = np.clip(val * 1.03, 0.0, 1.0)  # subtle cool tungsten cast
    albedo[:, :, 3] = 1.0

    # Roughness: satin-matte forged armor plates with dusty crevices and shinier worn edges
    r_val = np.clip(0.42 + dust * 0.20 + seam * 0.28 - edge_hi * 0.16 + (fbm_fine - 0.5) * 0.10, 0.22, 0.86)
    rough = np.zeros((sz, sz, 4), dtype=np.float32)
    rough[:, :, 0] = r_val
    rough[:, :, 1] = r_val
    rough[:, :, 2] = r_val
    rough[:, :, 3] = 1.0

    norm = _height_to_normal(h_map, strength=3.0)

    return {
        "albedo": _save_rgba_png(albedo, os.path.join(TEX_DIR, "citadel_albedo.png"), False),
        "normal": _save_rgba_png(norm, os.path.join(TEX_DIR, "citadel_normal.png"), True),
        "roughness": _save_rgba_png(rough, os.path.join(TEX_DIR, "citadel_roughness.png"), True),
    }


# =============================================================================
# 2. BLENDER SCENE & MATERIALS
# =============================================================================

def clear_scene():
    bpy.ops.wm.read_factory_settings(use_empty=True)


def _load_tex_node(nodes, filepath: str, non_color: bool = False):
    img = bpy.data.images.load(filepath, check_existing=True)
    img.colorspace_settings.name = "Non-Color" if non_color else "sRGB"
    tex = nodes.new("ShaderNodeTexImage")
    tex.image = img
    return tex


def create_materials(tex_paths: dict) -> dict:
    """
    Named materials mapped cleanly into Godot UnitVisual.gd:
      - mat_citadel_armor : Heavy weathered dark charcoal-gunmetal armor slabs (neutral realistic)
      - mat_dark_steel    : Deep recessed mechanical bays, grilles, inner reactor baffles
      - mat_dome_frame    : Brushed machined titanium-steel hydraulic rods, trim flanges, masts
      - mat_accent_team   : Thin team-colored accent bars on buttress knuckles & hangar brows
      - mat_3_emissive    : Central plasma reactor well, dual upper visor slits & hangar lights
    """
    mats = {}

    def make_pbr(name, base_col, metallic, roughness, tex_albedo=None, tex_normal=None, tex_rough=None,
                 normal_strength=1.0, emission_col=None, emission_strength=0.0,
                 coat_weight=0.0, coat_rough=0.15):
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
        "mat_citadel_armor",
        base_col=(0.94, 0.96, 1.0),
        metallic=0.62,
        roughness=0.44,
        tex_albedo=tex_paths["albedo"],
        tex_normal=tex_paths["normal"],
        tex_rough=tex_paths["roughness"],
        normal_strength=1.05,
    )
    make_pbr(
        "mat_dark_steel",
        base_col=(0.13, 0.14, 0.17),
        metallic=0.76,
        roughness=0.46,
        tex_normal=tex_paths["normal"],
        normal_strength=0.55,
    )
    make_pbr(
        "mat_dome_frame",
        base_col=(0.50, 0.53, 0.58),
        metallic=0.84,
        roughness=0.30,
        tex_normal=tex_paths["normal"],
        normal_strength=0.35,
    )
    make_pbr(
        "mat_accent_team",
        base_col=(0.56, 0.24, 0.96),
        metallic=0.48,
        roughness=0.28,
    )
    make_pbr(
        "mat_3_emissive",
        base_col=(0.66, 0.26, 1.0),
        metallic=0.12,
        roughness=0.10,
        emission_col=(0.64, 0.22, 1.0),
        emission_strength=3.4,
        coat_weight=0.5,
        coat_rough=0.08,
    )
    return mats


# =============================================================================
# 3. BMESH HARD-SURFACE BUILDER (TRIANGULATED + CLEAN BOX/CYLINDRICAL UVS)
# =============================================================================

class PartBuilder:
    def __init__(self, name: str, mats: dict):
        self.name = name
        self.mats = mats
        self.mat_names = list(mats.keys())
        self.mat_index = {n: i for i, n in enumerate(self.mat_names)}
        self.bm = bmesh.new()
        self.uv_layer = self.bm.loops.layers.uv.new("UVMap")

    def _finish_faces(self, geom_verts, mat_name: str, smooth: bool = False, uv_scale: float = 1.4):
        m_idx = self.mat_index[mat_name]
        vset = set(geom_verts)
        faces = [f for f in self.bm.faces if all(v in vset for v in f.verts)]
        for f in faces:
            f.material_index = m_idx
            f.smooth = smooth
            n = f.normal
            ax, ay, az = abs(n.x), abs(n.y), abs(n.z)
            for loop in f.loops:
                co = loop.vert.co
                if az >= ax and az >= ay:
                    u, v = co.x * uv_scale, co.y * uv_scale
                elif ax >= ay and ax >= az:
                    u, v = co.y * uv_scale, co.z * uv_scale
                else:
                    u, v = co.x * uv_scale, co.z * uv_scale
                loop[self.uv_layer].uv = (u, v)
        return faces

    def add_box(self, mat_name: str, center: Vector, size: Vector, rot: Euler = None,
                bevel: float = 0.0, smooth: bool = False, uv_scale: float = 1.4):
        mat = Matrix.Translation(center)
        if rot is not None:
            mat = mat @ rot.to_matrix().to_4x4()
        mat = mat @ Matrix.Diagonal((size.x, size.y, size.z, 1.0))
        res = bmesh.ops.create_cube(self.bm, size=1.0, matrix=mat)
        verts = res["verts"]
        if bevel > 0.0:
            vset = set(verts)
            edges = [e for e in self.bm.edges if e.verts[0] in vset and e.verts[1] in vset]
            bev = bmesh.ops.bevel(
                self.bm, geom=edges, offset=bevel, offset_type="OFFSET",
                segments=2, profile=0.5, affect="EDGES", clamp_overlap=True
            )
            verts = list(set(verts) | set(bev["verts"]))
        self._finish_faces(verts, mat_name, smooth=smooth, uv_scale=uv_scale)

    def add_tapered_slab(self, mat_name: str, p0_bot: Vector, p0_top: Vector, p1_bot: Vector, p1_top: Vector,
                         w0_bot: float, w0_top: float, w1_bot: float, w1_top: float,
                         tangent: Vector, bevel: float = 0.0, uv_scale: float = 1.4):
        """
        Builds a sloped, tapered armored hull wedge / glacis / buttress beam from inner cross-section (0)
        to outer cross-section (1) with optional edge bevels!
        """
        t = tangent.normalized()
        pts = [
            p0_bot - t * (w0_bot * 0.5),  # 0: inner-bot-L
            p0_bot + t * (w0_bot * 0.5),  # 1: inner-bot-R
            p0_top + t * (w0_top * 0.5),  # 2: inner-top-R
            p0_top - t * (w0_top * 0.5),  # 3: inner-top-L
            p1_bot - t * (w1_bot * 0.5),  # 4: outer-bot-L
            p1_bot + t * (w1_bot * 0.5),  # 5: outer-bot-R
            p1_top + t * (w1_top * 0.5),  # 6: outer-top-R
            p1_top - t * (w1_top * 0.5),  # 7: outer-top-L
        ]
        vs = [self.bm.verts.new(p) for p in pts]
        quads = [
            (vs[0], vs[3], vs[2], vs[1]),  # inner end
            (vs[4], vs[5], vs[6], vs[7]),  # outer end
            (vs[3], vs[7], vs[6], vs[2]),  # top sloped face
            (vs[0], vs[1], vs[5], vs[4]),  # bottom face
            (vs[0], vs[4], vs[7], vs[3]),  # left flank
            (vs[1], vs[2], vs[6], vs[5]),  # right flank
        ]
        for q in quads:
            self.bm.faces.new(q)
        verts = list(vs)
        if bevel > 0.0:
            vset = set(verts)
            edges = [e for e in self.bm.edges if e.verts[0] in vset and e.verts[1] in vset]
            bev = bmesh.ops.bevel(
                self.bm, geom=edges, offset=bevel, offset_type="OFFSET",
                segments=2, profile=0.5, affect="EDGES", clamp_overlap=True
            )
            verts = list(set(verts) | set(bev["verts"]))
        self._finish_faces(verts, mat_name, smooth=False, uv_scale=uv_scale)

    def add_cylinder(self, mat_name: str, center: Vector, r_bot: float, r_top: float, height: float,
                     segs: int = 24, rot: Euler = None, cap_ends: bool = True, smooth: bool = True,
                     uv_scale: float = 1.5, bevel_caps: float = 0.0):
        mat = Matrix.Translation(center)
        if rot is not None:
            mat = mat @ rot.to_matrix().to_4x4()
        inv_mat = mat.inverted()
        res = bmesh.ops.create_cone(
            self.bm, cap_ends=cap_ends, cap_tris=False, segments=segs,
            radius1=r_bot, radius2=r_top, depth=height, matrix=mat
        )
        verts = res["verts"]
        if bevel_caps > 0.0 and cap_ends:
            vset = set(verts)
            edges = [
                e for e in self.bm.edges
                if e.verts[0] in vset and e.verts[1] in vset
                and len(e.link_faces) == 2
                and (len(e.link_faces[0].verts) > 4 or len(e.link_faces[1].verts) > 4)
            ]
            if edges:
                bev = bmesh.ops.bevel(
                    self.bm, geom=edges, offset=bevel_caps, offset_type="OFFSET",
                    segments=2, profile=0.5, affect="EDGES", clamp_overlap=True
                )
                verts = list(set(verts) | set(bev["verts"]))
        faces = self._finish_faces(verts, mat_name, smooth=smooth, uv_scale=uv_scale)
        r_avg = max((r_bot + r_top) * 0.5, 0.05)
        circum = 2.0 * math.pi * r_avg
        for f in faces:
            local_n = (inv_mat.to_3x3() @ f.normal).normalized()
            if abs(local_n.z) < 0.72:
                angs = []
                for loop in f.loops:
                    lc = inv_mat @ loop.vert.co
                    angs.append(math.atan2(lc.y, lc.x))
                if max(angs) - min(angs) > math.pi:
                    angs = [a + 2.0 * math.pi if a < 0.0 else a for a in angs]
                for loop, a in zip(f.loops, angs):
                    lc = inv_mat @ loop.vert.co
                    loop[self.uv_layer].uv = ((a / (2.0 * math.pi)) * circum * uv_scale, (lc.z + height * 0.5) * uv_scale)

    def add_hollow_ring(self, mat_name: str, z_bot: float, z_top: float,
                        r_in_bot: float, r_out_bot: float, r_in_top: float, r_out_top: float,
                        segs: int = 16, rot_z: float = 0.0, smooth: bool = False, uv_scale: float = 1.5):
        """Builds a solid closed annular armored collar / parapet wall around the central reactor well."""
        v_ib, v_ob, v_it, v_ot = [], [], [], []
        for s in range(segs):
            a = rot_z + 2.0 * math.pi * s / segs
            ca, sa = math.cos(a), math.sin(a)
            v_ib.append(self.bm.verts.new(Vector((ca * r_in_bot, sa * r_in_bot, z_bot))))
            v_ob.append(self.bm.verts.new(Vector((ca * r_out_bot, sa * r_out_bot, z_bot))))
            v_it.append(self.bm.verts.new(Vector((ca * r_in_top, sa * r_in_top, z_top))))
            v_ot.append(self.bm.verts.new(Vector((ca * r_out_top, sa * r_out_top, z_top))))
        for s in range(segs):
            sn = (s + 1) % segs
            self.bm.faces.new((v_ob[s], v_ob[sn], v_ot[sn], v_ot[s]))  # outer wall
            self.bm.faces.new((v_ib[sn], v_ib[s], v_it[s], v_it[sn]))  # inner wall
            self.bm.faces.new((v_ot[s], v_ot[sn], v_it[sn], v_it[s]))  # top rim
            self.bm.faces.new((v_ib[s], v_ib[sn], v_ob[sn], v_ob[s]))  # bottom face
        self._finish_faces(v_ib + v_ob + v_it + v_ot, mat_name, smooth=smooth, uv_scale=uv_scale)

    def add_strut(self, mat_name: str, p0: Vector, p1: Vector, r0: float, r1: float = None,
                  segs: int = 6, smooth: bool = False, uv_scale: float = 2.0):
        if r1 is None:
            r1 = r0
        d = p1 - p0
        length = d.length
        if length < 1e-5:
            return
        mid = (p0 + p1) * 0.5
        quat = Vector((0.0, 0.0, 1.0)).rotation_difference(d.normalized())
        mat = Matrix.Translation(mid) @ quat.to_matrix().to_4x4()
        res = bmesh.ops.create_cone(
            self.bm, cap_ends=True, cap_tris=False, segments=segs,
            radius1=r0, radius2=r1, depth=length, matrix=mat
        )
        self._finish_faces(res["verts"], mat_name, smooth=smooth, uv_scale=uv_scale)

    def add_sphere(self, mat_name: str, center: Vector, radius: float, scale: Vector = None,
                   subdiv: int = 2, smooth: bool = True, uv_scale: float = 1.5):
        mat = Matrix.Translation(center)
        if scale is not None:
            mat = mat @ Matrix.Diagonal((scale.x, scale.y, scale.z, 1.0))
        res = bmesh.ops.create_icosphere(self.bm, subdivisions=subdiv, radius=radius, matrix=mat)
        self._finish_faces(res["verts"], mat_name, smooth=smooth, uv_scale=uv_scale)

    def build_object(self, parent=None):
        bmesh.ops.recalc_face_normals(self.bm, faces=self.bm.faces)
        bmesh.ops.triangulate(self.bm, faces=list(self.bm.faces))
        mesh = bpy.data.meshes.new(self.name + "_Mesh")
        self.bm.to_mesh(mesh)
        self.bm.free()
        for mname in self.mat_names:
            mesh.materials.append(self.mats[mname])
        obj = bpy.data.objects.new(self.name, mesh)
        bpy.context.scene.collection.objects.link(obj)
        if parent is not None:
            obj.parent = parent
        return obj


# =============================================================================
# 4. VULCAN IRONWORKS FORTIFIED OCTAGONAL CITADEL BUILDER
# =============================================================================

def add_buttress_rib(pb: PartBuilder, angle_rad: float):
    """
    One of the 8 massive sloped radial buttress ribs sweeping from the central reactor parapet
    down to a grounded armored claw foot with recessed dual hydraulic actuator rams!
    """
    d = Vector((math.cos(angle_rad), math.sin(angle_rad), 0.0))
    t = Vector((-math.sin(angle_rad), math.cos(angle_rad), 0.0))
    rot_z = Euler((0.0, 0.0, angle_rad), "XYZ")

    # 1. Upper shoulder knuckle climbing UP and clamping over the central reactor parapet lip (r = 0.47 -> 0.92)
    pb.add_tapered_slab(
        "mat_citadel_armor",
        d * 0.48 + Vector((0, 0, 0.78)), d * 0.48 + Vector((0, 0, 0.96)),
        d * 0.92 + Vector((0, 0, 0.60)), d * 0.92 + Vector((0, 0, 0.79)),
        w0_bot=0.18, w0_top=0.14, w1_bot=0.27, w1_top=0.21,
        tangent=t, bevel=0.015, uv_scale=1.6
    )
    # Recessed glowing slot running down the angled upper knuckle spine
    pb.add_tapered_slab(
        "mat_dark_steel",
        d * 0.58 + Vector((0, 0, 0.89)), d * 0.58 + Vector((0, 0, 0.94)),
        d * 0.87 + Vector((0, 0, 0.76)), d * 0.87 + Vector((0, 0, 0.815)),
        w0_bot=0.09, w0_top=0.08, w1_bot=0.10, w1_top=0.09,
        tangent=t, bevel=0.005
    )
    pb.add_tapered_slab(
        "mat_3_emissive",
        d * 0.62 + Vector((0, 0, 0.905)), d * 0.62 + Vector((0, 0, 0.935)),
        d * 0.84 + Vector((0, 0, 0.78)), d * 0.84 + Vector((0, 0, 0.81)),
        w0_bot=0.052, w0_top=0.048, w1_bot=0.058, w1_top=0.054,
        tangent=t
    )

    # 2. Main heavy sloped buttress spine (r = 0.86 -> 1.66)
    pb.add_tapered_slab(
        "mat_citadel_armor",
        d * 0.86 + Vector((0, 0, 0.34)), d * 0.86 + Vector((0, 0, 0.76)),
        d * 1.68 + Vector((0, 0, -0.14)), d * 1.68 + Vector((0, 0, 0.24)),
        w0_bot=0.30, w0_top=0.22, w1_bot=0.38, w1_top=0.28,
        tangent=t, bevel=0.018, uv_scale=1.5
    )
    # Raised central dorsal armor plate ridge running down the spine
    pb.add_tapered_slab(
        "mat_dome_frame",
        d * 0.94 + Vector((0, 0, 0.70)), d * 0.94 + Vector((0, 0, 0.745)),
        d * 1.48 + Vector((0, 0, 0.33)), d * 1.48 + Vector((0, 0, 0.375)),
        w0_bot=0.14, w0_top=0.11, w1_bot=0.16, w1_top=0.125,
        tangent=t, bevel=0.008, uv_scale=1.8
    )

    # 3. Outer armored anchor claw foot with recessed mechanical bay + dual hydraulic rams (r = 1.50 -> 1.84)
    # Left & right claw cheeks flanking the recessed hydraulic trench
    for side in (-1.0, 1.0):
        c_off = t * (side * 0.13)
        pb.add_tapered_slab(
            "mat_citadel_armor",
            d * 1.48 + c_off + Vector((0, 0, -0.16)), d * 1.48 + c_off + Vector((0, 0, 0.35)),
            d * 1.82 + c_off + Vector((0, 0, -0.16)), d * 1.82 + c_off + Vector((0, 0, 0.11)),
            w0_bot=0.095, w0_top=0.075, w1_bot=0.095, w1_top=0.072,
            tangent=t, bevel=0.010, uv_scale=1.8
        )
        # Grounded foot pad extending below Z = 0
        pb.add_box(
            "mat_dark_steel",
            d * 1.79 + c_off + Vector((0, 0, -0.05)),
            Vector((0.18, 0.085, 0.22)), rot=rot_z, bevel=0.010
        )
    # Dark recessed floor inside claw trench
    pb.add_tapered_slab(
        "mat_dark_steel",
        d * 1.48 + Vector((0, 0, -0.16)), d * 1.48 + Vector((0, 0, 0.18)),
        d * 1.80 + Vector((0, 0, -0.16)), d * 1.80 + Vector((0, 0, 0.04)),
        w0_bot=0.18, w0_top=0.18, w1_bot=0.18, w1_top=0.18,
        tangent=t
    )
    # Twin machined steel hydraulic pistons plunging inside the outer claw trench!
    for side in (-0.045, 0.045):
        p_hi = d * 1.49 + t * side + Vector((0, 0, 0.28))
        p_lo = d * 1.77 + t * side + Vector((0, 0, 0.045))
        p_mid = p_hi.lerp(p_lo, 0.48)
        pb.add_strut("mat_dark_steel", p_hi, p_mid, 0.028, 0.026, segs=8, smooth=True)
        pb.add_strut("mat_dome_frame", p_mid, p_lo, 0.017, 0.016, segs=8, smooth=True)
    # Front crossbar toe anchor
    pb.add_box("mat_dome_frame", d * 1.80 + Vector((0, 0, 0.045)), Vector((0.06, 0.22, 0.05)), rot=rot_z, bevel=0.008)


def add_fortified_bay_wedge(pb: PartBuilder, angle_rad: float):
    """
    One of the 8 armored octagonal glacis bays nestled between adjacent buttress ribs:
      - Sloped armored wedge hull extending down to Z = -0.18
      - Mid-slope recessed dark vent bay with glowing louver slits (`mat_3_emissive`)
      - Lower armored hangar/vehicle portal with recessed glowing ceiling & extending armored ramp!
    """
    d = Vector((math.cos(angle_rad), math.sin(angle_rad), 0.0))
    t = Vector((-math.sin(angle_rad), math.cos(angle_rad), 0.0))
    rot_z = Euler((0.0, 0.0, angle_rad), "XYZ")

    # 1. Main sloped armored glacis wedge (r = 0.88 -> 1.56)
    pb.add_tapered_slab(
        "mat_citadel_armor",
        d * 0.86 + Vector((0, 0, -0.18)), d * 0.86 + Vector((0, 0, 0.62)),
        d * 1.56 + Vector((0, 0, -0.18)), d * 1.56 + Vector((0, 0, 0.26)),
        w0_bot=0.68, w0_top=0.60, w1_bot=1.18, w1_top=0.96,
        tangent=t, bevel=0.016, uv_scale=1.35
    )

    # 2. Mid-slope armored cooling/sensor louver housing sitting cleanly proud of the glacis slope (r = 0.98 -> 1.24)
    pb.add_tapered_slab(
        "mat_dark_steel",
        d * 0.97 + Vector((0, 0, 0.52)), d * 0.97 + Vector((0, 0, 0.635)),
        d * 1.24 + Vector((0, 0, 0.40)), d * 1.24 + Vector((0, 0, 0.495)),
        w0_bot=0.42, w0_top=0.40, w1_bot=0.50, w1_top=0.46,
        tangent=t, bevel=0.008
    )
    # Recessed glowing energy vent strip visible right underneath the overhanging louver brow
    pb.add_tapered_slab(
        "mat_3_emissive",
        d * 1.07 + Vector((0, 0, 0.505)), d * 1.07 + Vector((0, 0, 0.555)),
        d * 1.255 + Vector((0, 0, 0.415)), d * 1.255 + Vector((0, 0, 0.465)),
        w0_bot=0.34, w0_top=0.33, w1_bot=0.40, w1_top=0.39,
        tangent=t
    )
    # Protective overhanging armored louver hood above the vent
    pb.add_tapered_slab(
        "mat_citadel_armor",
        d * 0.94 + Vector((0, 0, 0.60)), d * 0.94 + Vector((0, 0, 0.655)),
        d * 1.19 + Vector((0, 0, 0.485)), d * 1.19 + Vector((0, 0, 0.535)),
        w0_bot=0.46, w0_top=0.42, w1_bot=0.54, w1_top=0.49,
        tangent=t, bevel=0.010, uv_scale=1.6
    )

    # 3. Lower Armored Hangar Bay Portal + Flanking Jambs + Extending Lunar Vehicle Ramp!
    # Heavy portal arch header & side jamb walls
    pb.add_box("mat_citadel_armor", d * 1.54 + Vector((0, 0, 0.245)), Vector((0.20, 0.58, 0.085)), rot=rot_z, bevel=0.012, uv_scale=1.7)
    pb.add_box("mat_accent_team", d * 1.635 + Vector((0, 0, 0.255)), Vector((0.022, 0.36, 0.020)), rot=rot_z)
    for side in (-1.0, 1.0):
        pb.add_box("mat_citadel_armor", d * 1.54 + t * (side * 0.255) + Vector((0, 0, 0.04)),
                   Vector((0.22, 0.095, 0.36)), rot=rot_z, bevel=0.012, uv_scale=1.7)
    # Deep recessed dark hangar doorway + glowing portal ceiling & inner bay light strip visible from tactical view!
    pb.add_box("mat_dark_steel", d * 1.56 + Vector((0, 0, 0.115)), Vector((0.12, 0.40, 0.21)), rot=rot_z)
    pb.add_box("mat_3_emissive", d * 1.61 + Vector((0, 0, 0.185)), Vector((0.045, 0.34, 0.042)), rot=rot_z)
    pb.add_box("mat_3_emissive", d * 1.60 + Vector((0, 0, 0.105)), Vector((0.032, 0.26, 0.058)), rot=rot_z)

    # Armored vehicle egress ramp / runway apron extending out from the hangar onto the regolith!
    pb.add_tapered_slab(
        "mat_citadel_armor",
        d * 1.48 + Vector((0, 0, -0.14)), d * 1.48 + Vector((0, 0, 0.055)),
        d * 1.88 + Vector((0, 0, -0.14)), d * 1.88 + Vector((0, 0, 0.012)),
        w0_bot=0.40, w0_top=0.36, w1_bot=0.42, w1_top=0.38,
        tangent=t, bevel=0.008, uv_scale=1.6
    )
    # Raised dark traction side-curbs along the ramp
    for side in (-1.0, 1.0):
        pb.add_tapered_slab(
            "mat_dark_steel",
            d * 1.50 + t * (side * 0.19) + Vector((0, 0, 0.02)), d * 1.50 + t * (side * 0.19) + Vector((0, 0, 0.075)),
            d * 1.87 + t * (side * 0.20) + Vector((0, 0, -0.02)), d * 1.87 + t * (side * 0.20) + Vector((0, 0, 0.032)),
            w0_bot=0.04, w0_top=0.032, w1_bot=0.04, w1_top=0.032,
            tangent=t, bevel=0.004
        )


def add_tactical_antenna_mast(pb: PartBuilder, base_pos: Vector, height: float, yaw_rad: float):
    """Slim armored tactical comms / telemetry spire rising cleanly from the upper citadel shoulders."""
    rot_z = Euler((0.0, 0.0, yaw_rad), "XYZ")
    fwd = Vector((math.cos(yaw_rad), math.sin(yaw_rad), 0.0))
    pb.add_box("mat_dark_steel", base_pos + Vector((0, 0, 0.03)), Vector((0.09, 0.09, 0.10)), rot=rot_z, bevel=0.008)
    pb.add_strut("mat_dome_frame", base_pos + Vector((0, 0, 0.06)), base_pos + Vector((0, 0, height * 0.72)), 0.020, 0.011, segs=6)
    pb.add_strut("mat_dome_frame", base_pos + Vector((0, 0, height * 0.70)), base_pos + Vector((0, 0, height)), 0.010, 0.004, segs=6)
    # Small secondary whip rod + sensor box
    pb.add_strut("mat_dark_steel", base_pos + fwd * 0.03 + Vector((0, 0, 0.08)),
                 base_pos + fwd * 0.03 + Vector((0, 0, height * 0.56)), 0.009, 0.005, segs=4)
    pb.add_box("mat_citadel_armor", base_pos + fwd * 0.015 + Vector((0, 0, height * 0.44)), Vector((0.055, 0.045, 0.075)), rot=rot_z, bevel=0.005)
    pb.add_sphere("mat_3_emissive", base_pos + Vector((0, 0, height + 0.008)), 0.014, subdiv=1)


def build_core_ironworks_citadel(mats: dict) -> bpy.types.Object:
    """
    Full Vulcan Ironworks Fortified Octagonal Bastion:
      - Footprint radius ~1.88u, crown parapet height ~0.92u, masts to ~1.52u
      - Grounded foundation core extending to Z = -0.18
      - 8 massive sloped radial buttresses with recessed dual hydraulic claw feet
      - 8 sloped glacis armor bays with mid-slope glowing louver vents & lower hangar ramps
      - Tiered upper command drum with dual horizontal glowing visor bands
      - Deep circular recessed central plasma reactor well + animated `AnimSpinner` inner containment turbine
      - 4 slim tactical comms/sensor masts on upper rear & flank shoulders
    """
    root = bpy.data.objects.new("CoreIronworksCitadel", None)
    bpy.context.scene.collection.objects.link(root)

    pb_body = PartBuilder("Mesh", mats)
    pb_spin = PartBuilder("AnimSpinner", mats)

    oct_rot = math.pi / 8.0

    # 1. Solid grounded central bunker core & foundation skirt (Z = -0.18 .. 0.52, kept cleanly below the open reactor well!)
    pb_body.add_cylinder("mat_dark_steel", Vector((0, 0, 0.17)), 1.48, 1.08, 0.70, segs=16,
                         rot=Euler((0, 0, oct_rot), "XYZ"), smooth=False)

    # 2. Tiered Upper Command Drum (r = 0.68..0.92, z = 0.54..0.84) with DUAL horizontal glowing visor strips!
    # Lower dark visor recess + glowing team-colored energy band #1 (hollow so central reactor well stays wide open!)
    pb_body.add_hollow_ring("mat_dark_steel", 0.54, 0.69, 0.50, 0.90, 0.50, 0.86, segs=24, smooth=True)
    pb_body.add_hollow_ring("mat_3_emissive", 0.605, 0.655, 0.85, 0.896, 0.84, 0.884, segs=24, smooth=True)
    # Armored mid-belt divider collar (hollow!)
    pb_body.add_hollow_ring("mat_citadel_armor", 0.68, 0.75, 0.50, 0.875, 0.50, 0.835, segs=16, rot_z=oct_rot, smooth=False, uv_scale=1.6)
    # Upper visor recess + glowing team-colored energy band #2 (hollow!)
    pb_body.add_hollow_ring("mat_dark_steel", 0.74, 0.82, 0.50, 0.82, 0.50, 0.78, segs=24, smooth=True)
    pb_body.add_hollow_ring("mat_3_emissive", 0.755, 0.795, 0.77, 0.818, 0.76, 0.805, segs=24, smooth=True)

    # Vertical armored mullion ribs breaking up the horizontal visor strips into crisp industrial viewports
    for k in range(24):
        a = 2.0 * math.pi * k / 24.0
        d = Vector((math.cos(a), math.sin(a), 0.0))
        pb_body.add_box("mat_dark_steel", d * 0.865 + Vector((0, 0, 0.70)),
                        Vector((0.055, 0.028, 0.22)), rot=Euler((0, 0, a), "XYZ"))

    # 3. Heavy Armored Summit Crown Parapet framing the Deep Recessed Reactor Well (r = 0.50..0.78, z = 0.78..0.93)
    pb_body.add_hollow_ring(
        "mat_citadel_armor", z_bot=0.78, z_top=0.92,
        r_in_bot=0.52, r_out_bot=0.79, r_in_top=0.50, r_out_top=0.69,
        segs=16, rot_z=oct_rot, smooth=False, uv_scale=1.6
    )
    # Inner chamfered dark armored rim lip & deep containment pit down to reactor floor
    pb_body.add_hollow_ring(
        "mat_dark_steel", z_bot=0.54, z_top=0.90,
        r_in_bot=0.48, r_out_bot=0.54, r_in_top=0.50, r_out_top=0.54,
        segs=24, smooth=True
    )
    # Deep reactor floor & bright central radiant plasma heart (`mat_3_emissive`)!
    pb_body.add_cylinder("mat_dark_steel", Vector((0, 0, 0.56)), 0.50, 0.50, 0.05, segs=24, smooth=True)
    pb_body.add_cylinder("mat_3_emissive", Vector((0, 0, 0.65)), 0.25, 0.22, 0.14, segs=24, smooth=True)
    pb_body.add_sphere("mat_3_emissive", Vector((0, 0, 0.72)), 0.24, scale=Vector((1.0, 1.0, 0.42)), subdiv=2)
    # Secondary outer glowing plasma ring inside the deep recessed reactor pit
    pb_body.add_hollow_ring(
        "mat_3_emissive", z_bot=0.59, z_top=0.64,
        r_in_bot=0.35, r_out_bot=0.45, r_in_top=0.36, r_out_top=0.44,
        segs=24, smooth=True
    )
    # 8 radial dark containment baffle teeth pointing into the plasma well
    for k in range(8):
        a = oct_rot + k * (math.pi * 0.25)
        d = Vector((math.cos(a), math.sin(a), 0.0))
        pb_body.add_box("mat_dome_frame", d * 0.44 + Vector((0, 0, 0.80)),
                        Vector((0.15, 0.055, 0.12)), rot=Euler((0, 0, a), "XYZ"), bevel=0.008)

    # 4. Eight Massive Sloped Radial Buttress Ribs (22.5 + k*45 deg -> pairs flank dead-front hangar at -Y!)
    for k in range(8):
        ang = (-math.pi * 0.5) + oct_rot + k * (math.pi * 0.25)
        add_buttress_rib(pb_body, ang)

    # 5. Eight Fortified Octagonal Glacis Bays with Louver Vents & Extending Hangar Ramps (k*45 deg -> dead front at -Y!)
    for k in range(8):
        ang = (-math.pi * 0.5) + k * (math.pi * 0.25)
        add_fortified_bay_wedge(pb_body, ang)

    # 6. Four Slim Tactical Comms / Telemetry Antenna Masts on the rear & flank upper shoulders
    mast_specs = [
        (math.pi * 0.5 + 0.34, 0.96, 0.58, 0.64),   # rear-left tall mast
        (math.pi * 0.5 + 0.68, 1.06, 0.50, 0.56),   # left-rear secondary mast
        (math.pi * 0.5 - 0.52, 1.00, 0.56, 0.62),   # rear-right tall mast
        (-0.18,                1.14, 0.44, 0.46),   # right-flank compact sensor spire
    ]
    for m_ang, m_rad, m_z, m_h in mast_specs:
        base_p = Vector((math.cos(m_ang) * m_rad, math.sin(m_ang) * m_rad, m_z))
        add_tactical_antenna_mast(pb_body, base_p, height=m_h, yaw_rad=m_ang)

    # 7. Animated Inner Reactor Containment Turbine (`AnimSpinner`, sits inside the recessed central well!)
    pb_spin.add_hollow_ring(
        "mat_dark_steel", z_bot=-0.025, z_top=0.035,
        r_in_bot=0.27, r_out_bot=0.33, r_in_top=0.28, r_out_top=0.32,
        segs=18, smooth=False
    )
    for k in range(6):
        a = k * (math.pi / 3.0)
        d = Vector((math.cos(a), math.sin(a), 0.0))
        pb_spin.add_box("mat_dome_frame", d * 0.30 + Vector((0, 0, 0.01)),
                        Vector((0.09, 0.036, 0.055)), rot=Euler((0, 0, a), "XYZ"), bevel=0.005)
        pb_spin.add_box("mat_3_emissive", d * 0.255 + Vector((0, 0, 0.018)),
                        Vector((0.030, 0.022, 0.028)), rot=Euler((0, 0, a), "XYZ"))

    pb_body.build_object(parent=root)
    spin_obj = pb_spin.build_object(parent=root)
    spin_obj.location = Vector((0.0, 0.0, 0.73))
    return root


def add_hub_buttress_rib(pb: PartBuilder, angle_rad: float):
    """Compact field-deployed radial buttress arm (4 total on HubIronworks) with single hydraulic claw foot."""
    d = Vector((math.cos(angle_rad), math.sin(angle_rad), 0.0))
    t = Vector((-math.sin(angle_rad), math.cos(angle_rad), 0.0))
    rot_z = Euler((0.0, 0.0, angle_rad), "XYZ")

    # 1. Upper shoulder knuckle clamping over the compact central plasma well rim (r = 0.30 -> 0.58)
    pb.add_tapered_slab(
        "mat_citadel_armor",
        d * 0.31 + Vector((0, 0, 0.54)), d * 0.31 + Vector((0, 0, 0.70)),
        d * 0.60 + Vector((0, 0, 0.41)), d * 0.60 + Vector((0, 0, 0.57)),
        w0_bot=0.14, w0_top=0.11, w1_bot=0.22, w1_top=0.16,
        tangent=t, bevel=0.012, uv_scale=1.7
    )
    # Recessed glowing slot in knuckle spine
    pb.add_tapered_slab(
        "mat_dark_steel",
        d * 0.38 + Vector((0, 0, 0.635)), d * 0.38 + Vector((0, 0, 0.675)),
        d * 0.57 + Vector((0, 0, 0.545)), d * 0.57 + Vector((0, 0, 0.585)),
        w0_bot=0.068, w0_top=0.060, w1_bot=0.078, w1_top=0.070,
        tangent=t, bevel=0.004
    )
    pb.add_tapered_slab(
        "mat_3_emissive",
        d * 0.40 + Vector((0, 0, 0.648)), d * 0.40 + Vector((0, 0, 0.672)),
        d * 0.55 + Vector((0, 0, 0.56)), d * 0.55 + Vector((0, 0, 0.582)),
        w0_bot=0.038, w0_top=0.035, w1_bot=0.044, w1_top=0.040,
        tangent=t
    )

    # 2. Main sloped buttress spine (r = 0.56 -> 1.10)
    pb.add_tapered_slab(
        "mat_citadel_armor",
        d * 0.56 + Vector((0, 0, 0.22)), d * 0.56 + Vector((0, 0, 0.55)),
        d * 1.12 + Vector((0, 0, -0.14)), d * 1.12 + Vector((0, 0, 0.18)),
        w0_bot=0.24, w0_top=0.17, w1_bot=0.30, w1_top=0.22,
        tangent=t, bevel=0.014, uv_scale=1.6
    )
    # Dorsal machined steel armor ridge
    pb.add_tapered_slab(
        "mat_dome_frame",
        d * 0.62 + Vector((0, 0, 0.50)), d * 0.62 + Vector((0, 0, 0.535)),
        d * 0.98 + Vector((0, 0, 0.25)), d * 0.98 + Vector((0, 0, 0.285)),
        w0_bot=0.11, w0_top=0.085, w1_bot=0.13, w1_top=0.10,
        tangent=t, bevel=0.006, uv_scale=1.9
    )

    # 3. Grounded armored anchor claw foot with single central hydraulic actuator ram (r = 0.98 -> 1.24)
    for side in (-1.0, 1.0):
        c_off = t * (side * 0.105)
        pb.add_tapered_slab(
            "mat_citadel_armor",
            d * 0.98 + c_off + Vector((0, 0, -0.15)), d * 0.98 + c_off + Vector((0, 0, 0.26)),
            d * 1.22 + c_off + Vector((0, 0, -0.15)), d * 1.22 + c_off + Vector((0, 0, 0.085)),
            w0_bot=0.080, w0_top=0.062, w1_bot=0.080, w1_top=0.060,
            tangent=t, bevel=0.009, uv_scale=1.9
        )
        pb.add_box(
            "mat_dark_steel",
            d * 1.20 + c_off + Vector((0, 0, -0.045)),
            Vector((0.14, 0.072, 0.20)), rot=rot_z, bevel=0.008
        )
    pb.add_tapered_slab(
        "mat_dark_steel",
        d * 0.98 + Vector((0, 0, -0.15)), d * 0.98 + Vector((0, 0, 0.13)),
        d * 1.21 + Vector((0, 0, -0.15)), d * 1.21 + Vector((0, 0, 0.03)),
        w0_bot=0.14, w0_top=0.14, w1_bot=0.14, w1_top=0.14,
        tangent=t
    )
    # Single heavy central hydraulic piston inside claw recess
    p_hi = d * 0.99 + Vector((0, 0, 0.21))
    p_lo = d * 1.19 + Vector((0, 0, 0.038))
    p_mid = p_hi.lerp(p_lo, 0.50)
    pb.add_strut("mat_dark_steel", p_hi, p_mid, 0.030, 0.028, segs=8, smooth=True)
    pb.add_strut("mat_dome_frame", p_mid, p_lo, 0.019, 0.018, segs=8, smooth=True)
    pb.add_box("mat_dome_frame", d * 1.21 + Vector((0, 0, 0.036)), Vector((0.05, 0.18, 0.042)), rot=rot_z, bevel=0.006)


def add_hub_bay_wedge(pb: PartBuilder, angle_rad: float):
    """Compact sloped armor bay (4 total on HubIronworks) with glowing intake louver & tether port collar."""
    d = Vector((math.cos(angle_rad), math.sin(angle_rad), 0.0))
    t = Vector((-math.sin(angle_rad), math.cos(angle_rad), 0.0))
    rot_z = Euler((0.0, 0.0, angle_rad), "XYZ")

    # Main sloped armored wedge (r = 0.56 -> 1.04)
    pb.add_tapered_slab(
        "mat_citadel_armor",
        d * 0.55 + Vector((0, 0, -0.16)), d * 0.55 + Vector((0, 0, 0.44)),
        d * 1.04 + Vector((0, 0, -0.16)), d * 1.04 + Vector((0, 0, 0.18)),
        w0_bot=0.62, w0_top=0.52, w1_bot=0.98, w1_top=0.78,
        tangent=t, bevel=0.014, uv_scale=1.5
    )

    # Compact mid-slope glowing intake louver beneath armored brow
    pb.add_tapered_slab(
        "mat_dark_steel",
        d * 0.64 + Vector((0, 0, 0.36)), d * 0.64 + Vector((0, 0, 0.45)),
        d * 0.85 + Vector((0, 0, 0.27)), d * 0.85 + Vector((0, 0, 0.35)),
        w0_bot=0.34, w0_top=0.32, w1_bot=0.40, w1_top=0.38,
        tangent=t, bevel=0.006
    )
    pb.add_tapered_slab(
        "mat_3_emissive",
        d * 0.72 + Vector((0, 0, 0.35)), d * 0.72 + Vector((0, 0, 0.395)),
        d * 0.865 + Vector((0, 0, 0.28)), d * 0.865 + Vector((0, 0, 0.325)),
        w0_bot=0.28, w0_top=0.27, w1_bot=0.32, w1_top=0.31,
        tangent=t
    )
    pb.add_tapered_slab(
        "mat_citadel_armor",
        d * 0.61 + Vector((0, 0, 0.42)), d * 0.61 + Vector((0, 0, 0.465)),
        d * 0.81 + Vector((0, 0, 0.335)), d * 0.81 + Vector((0, 0, 0.38)),
        w0_bot=0.38, w0_top=0.34, w1_bot=0.44, w1_top=0.40,
        tangent=t, bevel=0.008, uv_scale=1.7
    )

    # Compact conduit docking port & armored threshold bumper (cleaner & leaner than Core's wide hangar ramps!)
    pb.add_box("mat_citadel_armor", d * 1.04 + Vector((0, 0, 0.145)), Vector((0.15, 0.42, 0.10)), rot=rot_z, bevel=0.010, uv_scale=1.8)
    pb.add_box("mat_accent_team", d * 1.115 + Vector((0, 0, 0.16)), Vector((0.020, 0.26, 0.018)), rot=rot_z)
    pb.add_box("mat_dark_steel", d * 1.07 + Vector((0, 0, 0.06)), Vector((0.12, 0.28, 0.13)), rot=rot_z, bevel=0.006)
    pb.add_box("mat_3_emissive", d * 1.125 + Vector((0, 0, 0.095)), Vector((0.025, 0.20, 0.032)), rot=rot_z)
    pb.add_box("mat_dark_steel", d * 1.14 + Vector((0, 0, -0.05)), Vector((0.14, 0.34, 0.16)), rot=rot_z, bevel=0.008)


def build_hub_ironworks_citadel(mats: dict) -> bpy.types.Object:
    """
    Simpler Field-Deployed Secondary Hub for Vulcan Ironworks (`HubIronworks.tscn`):
      - Footprint radius ~1.24u, crown height ~0.68u, 2 compact comms masts to ~1.06u
      - 4 heavy sloped diagonal buttress arms with single hydraulic claw feet
      - 4 compact sloped armor bays with glowing intake louvers & conduit docking ports
      - Single glowing upper visor band + compact recessed central plasma relay well + 4-vane `AnimSpinner`
    """
    root = bpy.data.objects.new("HubIronworksCitadel", None)
    bpy.context.scene.collection.objects.link(root)

    pb_body = PartBuilder("Mesh", mats)
    pb_spin = PartBuilder("AnimSpinner", mats)

    oct_rot = math.pi / 8.0

    # 1. Grounded armored core foundation (Z = -0.16 .. 0.38, cleanly below the open relay well)
    pb_body.add_cylinder("mat_dark_steel", Vector((0, 0, 0.11)), 0.96, 0.68, 0.54, segs=12,
                         rot=Euler((0, 0, oct_rot), "XYZ"), smooth=False)

    # 2. Single-band Upper Command Collar with glowing visor slit (simpler than Core's dual stacked bands!)
    pb_body.add_hollow_ring("mat_dark_steel", 0.38, 0.56, 0.32, 0.60, 0.32, 0.55, segs=20, smooth=True)
    pb_body.add_hollow_ring("mat_3_emissive", 0.455, 0.505, 0.54, 0.595, 0.53, 0.582, segs=20, smooth=True)
    for k in range(16):
        a = 2.0 * math.pi * k / 16.0
        d = Vector((math.cos(a), math.sin(a), 0.0))
        pb_body.add_box("mat_dark_steel", d * 0.575 + Vector((0, 0, 0.48)),
                        Vector((0.045, 0.026, 0.14)), rot=Euler((0, 0, a), "XYZ"))

    # 3. Compact Summit Crown Parapet & Recessed Central Plasma Relay Well (r = 0.31..0.52, z = 0.54..0.67)
    pb_body.add_hollow_ring(
        "mat_citadel_armor", z_bot=0.54, z_top=0.67,
        r_in_bot=0.33, r_out_bot=0.55, r_in_top=0.31, r_out_top=0.46,
        segs=12, rot_z=math.pi / 12.0, smooth=False, uv_scale=1.7
    )
    pb_body.add_hollow_ring(
        "mat_dark_steel", z_bot=0.39, z_top=0.65,
        r_in_bot=0.30, r_out_bot=0.35, r_in_top=0.31, r_out_top=0.35,
        segs=20, smooth=True
    )
    # Recessed glowing plasma heart inside relay well
    pb_body.add_cylinder("mat_dark_steel", Vector((0, 0, 0.41)), 0.31, 0.31, 0.04, segs=20, smooth=True)
    pb_body.add_cylinder("mat_3_emissive", Vector((0, 0, 0.48)), 0.17, 0.14, 0.11, segs=20, smooth=True)
    pb_body.add_sphere("mat_3_emissive", Vector((0, 0, 0.535)), 0.16, scale=Vector((1.0, 1.0, 0.45)), subdiv=2)
    pb_body.add_hollow_ring(
        "mat_3_emissive", z_bot=0.435, z_top=0.470,
        r_in_bot=0.22, r_out_bot=0.28, r_in_top=0.225, r_out_top=0.275,
        segs=20, smooth=True
    )
    # 4 radial containment teeth
    for k in range(4):
        a = math.pi * 0.25 + k * (math.pi * 0.5)
        d = Vector((math.cos(a), math.sin(a), 0.0))
        pb_body.add_box("mat_dome_frame", d * 0.28 + Vector((0, 0, 0.585)),
                        Vector((0.11, 0.048, 0.095)), rot=Euler((0, 0, a), "XYZ"), bevel=0.006)

    # 4. Four Heavy Diagonal Buttress Arms + Four Cardinal Armor Bays
    for k in range(4):
        add_hub_buttress_rib(pb_body, math.pi * 0.25 + k * (math.pi * 0.5))
        add_hub_bay_wedge(pb_body, (-math.pi * 0.5) + k * (math.pi * 0.5))

    # 5. Two Compact Rear Shoulder Telemetry Spires
    for m_ang, m_rad, m_z, m_h in [
        (math.pi * 0.5 + 0.42, 0.62, 0.42, 0.56),
        (math.pi * 0.5 - 0.48, 0.64, 0.40, 0.48),
    ]:
        add_tactical_antenna_mast(pb_body, Vector((math.cos(m_ang) * m_rad, math.sin(m_ang) * m_rad, m_z)), height=m_h, yaw_rad=m_ang)

    # 6. Compact 4-Vane Inner Reactor Rotor (`AnimSpinner`)
    pb_spin.add_hollow_ring(
        "mat_dark_steel", z_bot=-0.02, z_top=0.028,
        r_in_bot=0.18, r_out_bot=0.225, r_in_top=0.185, r_out_top=0.22,
        segs=16, smooth=False
    )
    for k in range(4):
        a = k * (math.pi * 0.5)
        d = Vector((math.cos(a), math.sin(a), 0.0))
        pb_spin.add_box("mat_dome_frame", d * 0.205 + Vector((0, 0, 0.008)),
                        Vector((0.072, 0.032, 0.044)), rot=Euler((0, 0, a), "XYZ"), bevel=0.004)
        pb_spin.add_box("mat_3_emissive", d * 0.172 + Vector((0, 0, 0.014)),
                        Vector((0.024, 0.018, 0.024)), rot=Euler((0, 0, a), "XYZ"))

    pb_body.build_object(parent=root)
    spin_obj = pb_spin.build_object(parent=root)
    spin_obj.location = Vector((0.0, 0.0, 0.54))
    return root


# =============================================================================
# 5. EXPORT & CYCLES PREVIEW RENDER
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
    print(f"[IRONWORKS_CITADEL] Exported {blend_path} & {glb_path}")


def render_preview(out_png: str, cam_pos: Vector = None, target_z: float = 0.30, well_z: float = 0.96, well_e: float = 12.0):
    scene = bpy.context.scene
    bpy.ops.mesh.primitive_plane_add(size=18.0, location=(0.0, 0.0, 0.0))
    ground = bpy.context.active_object
    gmat = bpy.data.materials.new("tmp_lunar_regolith")
    gmat.use_nodes = True
    bsdf = gmat.node_tree.nodes.get("Principled BSDF")
    if bsdf:
        bsdf.inputs["Base Color"].default_value = (0.30, 0.31, 0.33, 1.0)
        bsdf.inputs["Roughness"].default_value = 0.92
    ground.data.materials.append(gmat)

    sun_data = bpy.data.lights.new("Sun", type="SUN")
    sun_data.energy = 4.6
    sun_data.color = (1.0, 0.98, 0.95)
    sun_obj = bpy.data.objects.new("Sun", sun_data)
    scene.collection.objects.link(sun_obj)
    sun_obj.rotation_euler = Euler((math.radians(52), math.radians(15), math.radians(-38)), "XYZ")

    fill_data = bpy.data.lights.new("Fill", type="AREA")
    fill_data.energy = 32.0
    fill_data.size = 5.0
    fill_data.color = (0.72, 0.80, 1.0)
    fill_obj = bpy.data.objects.new("Fill", fill_data)
    scene.collection.objects.link(fill_obj)
    fill_obj.location = Vector((-4.5, -3.5, 4.0))
    fill_obj.rotation_euler = (Vector((0, 0, target_z)) - fill_obj.location).to_track_quat("-Z", "Y").to_euler()

    well_light = bpy.data.lights.new("ReactorWellLight", type="POINT")
    well_light.energy = well_e
    well_light.color = (0.64, 0.22, 1.0)
    well_light.shadow_soft_size = 0.22
    well_obj = bpy.data.objects.new("ReactorWellLight", well_light)
    scene.collection.objects.link(well_obj)
    well_obj.location = Vector((0.0, 0.0, well_z))

    world = bpy.data.worlds.new("LunarWorld")
    scene.world = world
    world.use_nodes = True
    bg = world.node_tree.nodes.get("Background")
    if bg:
        bg.inputs["Color"].default_value = (0.05, 0.055, 0.07, 1.0)
        bg.inputs["Strength"].default_value = 0.7

    cam_data = bpy.data.cameras.new("PreviewCam")
    cam_data.lens = 50.0
    cam_obj = bpy.data.objects.new("PreviewCam", cam_data)
    scene.collection.objects.link(cam_obj)
    cam_obj.location = cam_pos if cam_pos is not None else Vector((0.18, -5.6, 3.45))
    cam_obj.rotation_euler = (Vector((0.0, 0.0, target_z)) - cam_obj.location).to_track_quat("-Z", "Y").to_euler()
    scene.camera = cam_obj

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
    print(f"[IRONWORKS_CITADEL] Rendered preview: {out_png}")


def main():
    clear_scene()
    print("[IRONWORKS_CITADEL] Generating 512x512 dark armor PBR textures...")
    tex_paths = generate_citadel_textures()

    # 1. Command Base Core (8-buttress Fortified Citadel)
    clear_scene()
    mats = create_materials(tex_paths)
    build_core_ironworks_citadel(mats)
    export_model(
        os.path.join(MODELS_DIR, "core_ironworks_citadel.blend"),
        os.path.join(MODELS_DIR, "core_ironworks_citadel.glb"),
    )
    if RENDER_PREVIEWS:
        render_preview(os.path.join(PREVIEW_DIR, "core_ironworks_citadel.png"))

    # 2. Secondary Outpost Hub (4-buttress Compact Relay Bunker)
    clear_scene()
    mats_hub = create_materials(tex_paths)
    build_hub_ironworks_citadel(mats_hub)
    export_model(
        os.path.join(MODELS_DIR, "hub_ironworks_citadel.blend"),
        os.path.join(MODELS_DIR, "hub_ironworks_citadel.glb"),
    )
    if RENDER_PREVIEWS:
        render_preview(
            os.path.join(PREVIEW_DIR, "hub_ironworks_citadel.png"),
            cam_pos=Vector((0.14, -3.7, 2.35)),
            target_z=0.24,
            well_z=0.74,
            well_e=8.5,
        )
    print("[IRONWORKS_CITADEL] Done!")


if __name__ == "__main__":
    main()
