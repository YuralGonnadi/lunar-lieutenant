"""
Blender 5.0 procedural hard-surface generator for Lunar Lieutenant:
  1. Solstice Biosphere Command Core: assets/models/core_biosphere_geodesic.{blend,glb}
  2. Auxiliary Outpost Hub (simpler): assets/models/hub_outpost_geodesic.{blend,glb}
  3. Procedural 512x512 PBR textures in assets/textures/lunar_hub/
     (weathered titanium hull plating + crinkled gold Kapton MLI foil)
  4. Preview renders for visual inspection (when --render-previews is passed)

Run via:
  "C:\Program Files\Blender Foundation\Blender 5.0\blender.exe" --background --python tools/build_lunar_hub_models.py -- --render-previews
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
TEX_DIR = os.path.join(PROJECT_DIR, "assets", "textures", "lunar_hub")
PREVIEW_DIR = os.path.join(PROJECT_DIR, "assets", "models", "previews")

ARGV = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
RENDER_PREVIEWS = "--render-previews" in ARGV

os.makedirs(MODELS_DIR, exist_ok=True)
os.makedirs(TEX_DIR, exist_ok=True)
if RENDER_PREVIEWS:
    os.makedirs(PREVIEW_DIR, exist_ok=True)


# =============================================================================
# 1. PROCEDURAL PBR TEXTURE GENERATION (NUMPY + BLENDER IMAGE SAVER)
# =============================================================================

def _save_rgba_png(arr_rgba: np.ndarray, filepath: str, is_non_color: bool = False) -> str:
    """Saves an HxWx4 float32 [0..1] array to PNG via Blender's native image API."""
    h, w, _ = arr_rgba.shape
    img = bpy.data.images.new("tmp_tex", width=w, height=h, alpha=True, float_buffer=False)
    img.colorspace_settings.name = "Non-Color" if is_non_color else "sRGB"
    # Blender expects bottom-up flat RGBA float buffer
    flat = np.clip(arr_rgba[::-1, :, :], 0.0, 1.0).astype(np.float32).ravel()
    img.pixels.foreach_set(flat)
    img.filepath_raw = filepath
    img.file_format = "PNG"
    img.save()
    bpy.data.images.remove(img)
    return filepath


def _height_to_normal(height_map: np.ndarray, strength: float = 2.0) -> np.ndarray:
    """Converts a tileable HxW float height field into an OpenGL tangent-space normal RGBA map."""
    dx = (np.roll(height_map, -1, axis=1) - np.roll(height_map, 1, axis=1)) * 0.5 * strength
    dy = (np.roll(height_map, -1, axis=0) - np.roll(height_map, 1, axis=0)) * 0.5 * strength
    nx = -dx
    ny = dy  # OpenGL +Y up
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
        v00 = grid[iy0, ix0]
        v10 = grid[iy0, ix1]
        v01 = grid[iy1, ix0]
        v11 = grid[iy1, ix1]
        val = (v00 * (1 - tx) + v10 * tx) * (1 - ty) + (v01 * (1 - tx) + v11 * tx) * ty
        out += val * amp
        norm += amp
        amp *= 0.5
        freq = min(size, freq * 2)
    return out / max(norm, 1e-6)


def generate_pbr_textures() -> dict:
    """Generates weathered NASA titanium hull plating + crinkled gold Kapton MLI foil textures."""
    sz = 512
    paths = {}

    # --- A. Weathered Titanium/Composite Spacecraft Hull Plating ---
    fbm_grime = _tileable_fbm(sz, 8, 5, seed=101)
    fbm_fine = _tileable_fbm(sz, 32, 3, seed=202)

    yy, xx = np.mgrid[0:sz, 0:sz]
    u = xx.astype(np.float32) / sz
    v = yy.astype(np.float32) / sz

    # Crisp modular spacecraft panel grid (4x4 main panels + sub-seams)
    px = (u * 4.0) % 1.0
    py = (v * 4.0) % 1.0
    seam_x = np.minimum(px, 1.0 - px)
    seam_y = np.minimum(py, 1.0 - py)
    seam = np.clip(1.0 - np.minimum(seam_x, seam_y) / 0.018, 0.0, 1.0)

    # Secondary micro-panel seam
    spx = (u * 8.0) % 1.0
    spy = (v * 8.0) % 1.0
    sub_seam = np.clip(1.0 - np.minimum(np.minimum(spx, 1.0 - spx), np.minimum(spy, 1.0 - spy)) / 0.012, 0.0, 1.0) * 0.45

    # Per-panel tonal variation (realistic aerospace composite/aluminum-lithium sheets)
    rng_p = np.random.default_rng(303)
    panel_tone_grid = rng_p.uniform(-0.045, 0.045, (4, 4)).astype(np.float32)
    panel_tone = panel_tone_grid[(yy * 4 // sz) % 4, (xx * 4 // sz) % 4]

    # Subtle fasteners / rivets near panel corners
    rx = np.minimum(np.abs(px - 0.055), np.abs(px - 0.945))
    ry = np.minimum(np.abs(py - 0.055), np.abs(py - 0.945))
    rivet_dist = np.sqrt(rx * rx + ry * ry)
    rivets = np.clip(1.0 - rivet_dist / 0.015, 0.0, 1.0)

    # Brushed metal micro-grain
    brushed = _tileable_fbm(sz, 16, 2, seed=404) * 0.5 + np.roll(fbm_fine, 3, axis=1) * 0.5

    # Height for normal map
    hull_h = (0.55 - seam * 0.42 - sub_seam * 0.22 + rivets * 0.16 + fbm_fine * 0.06 + brushed * 0.03)

    # Albedo: clean weathered NASA off-white / lunar-grey titanium with seam grime
    grime_mask = np.clip((fbm_grime - 0.35) * 1.4, 0.0, 1.0)
    base_val = 0.78 + panel_tone - seam * 0.32 - sub_seam * 0.14 - grime_mask * 0.14 - rivets * 0.08 + (brushed - 0.5) * 0.04
    base_val = np.clip(base_val, 0.15, 0.94)
    hull_albedo = np.zeros((sz, sz, 4), dtype=np.float32)
    hull_albedo[:, :, 0] = base_val * 0.99
    hull_albedo[:, :, 1] = base_val * 0.995
    hull_albedo[:, :, 2] = np.clip(base_val * 1.015, 0.0, 1.0)
    hull_albedo[:, :, 3] = 1.0

    # Roughness: semi-matte painted composite/titanium with shinier panel centers and dusty seams
    rough_val = np.clip(0.38 + grime_mask * 0.22 + seam * 0.32 + (fbm_fine - 0.5) * 0.10 - panel_tone * 0.6, 0.18, 0.88)
    hull_rough = np.zeros((sz, sz, 4), dtype=np.float32)
    hull_rough[:, :, 0] = rough_val
    hull_rough[:, :, 1] = rough_val
    hull_rough[:, :, 2] = rough_val
    hull_rough[:, :, 3] = 1.0

    hull_norm = _height_to_normal(hull_h, strength=2.6)

    paths["hull_albedo"] = _save_rgba_png(hull_albedo, os.path.join(TEX_DIR, "hull_albedo.png"), False)
    paths["hull_normal"] = _save_rgba_png(hull_norm, os.path.join(TEX_DIR, "hull_normal.png"), True)
    paths["hull_roughness"] = _save_rgba_png(hull_rough, os.path.join(TEX_DIR, "hull_roughness.png"), True)

    # --- B. Crinkled Gold Kapton MLI Thermal Foil ---
    # Generate faceted Voronoi-like crinkle ridges by taking |fbm - 0.5| sharp folds across multiple scales
    f1 = _tileable_fbm(sz, 10, 3, seed=505)
    f2 = _tileable_fbm(sz, 22, 3, seed=606)
    f3 = _tileable_fbm(sz, 44, 2, seed=707)
    crinkle1 = 1.0 - np.abs(f1 * 2.0 - 1.0)
    crinkle2 = 1.0 - np.abs(f2 * 2.0 - 1.0)
    crinkle3 = 1.0 - np.abs(f3 * 2.0 - 1.0)
    foil_h = crinkle1 * 0.52 + crinkle2 * 0.32 + crinkle3 * 0.16
    # Subtle quilted thermal blanket border seam
    fx_q = (u * 2.0) % 1.0
    fy_q = (v * 2.0) % 1.0
    q_seam = np.clip(1.0 - np.minimum(np.minimum(fx_q, 1.0 - fx_q), np.minimum(fy_q, 1.0 - fy_q)) / 0.028, 0.0, 1.0)
    foil_h = foil_h * (1.0 - q_seam * 0.45)

    foil_norm = _height_to_normal(foil_h, strength=5.8)

    # Rich Kapton gold-amber metallic albedo
    foil_shade = np.clip(0.84 + (foil_h - 0.5) * 0.34 - q_seam * 0.28, 0.35, 1.0)
    foil_albedo = np.zeros((sz, sz, 4), dtype=np.float32)
    foil_albedo[:, :, 0] = np.clip(foil_shade * 0.96, 0.0, 1.0)
    foil_albedo[:, :, 1] = np.clip(foil_shade * 0.72, 0.0, 1.0)
    foil_albedo[:, :, 2] = np.clip(foil_shade * 0.20, 0.0, 1.0)
    foil_albedo[:, :, 3] = 1.0

    # High-sheen gold foil with slightly rougher crease troughs
    foil_r = np.clip(0.24 + (1.0 - foil_h) * 0.22 + q_seam * 0.25, 0.14, 0.65)
    foil_rough = np.zeros((sz, sz, 4), dtype=np.float32)
    foil_rough[:, :, 0] = foil_r
    foil_rough[:, :, 1] = foil_r
    foil_rough[:, :, 2] = foil_r
    foil_rough[:, :, 3] = 1.0

    paths["gold_albedo"] = _save_rgba_png(foil_albedo, os.path.join(TEX_DIR, "gold_foil_albedo.png"), False)
    paths["gold_normal"] = _save_rgba_png(foil_norm, os.path.join(TEX_DIR, "gold_foil_normal.png"), True)
    paths["gold_roughness"] = _save_rgba_png(foil_rough, os.path.join(TEX_DIR, "gold_foil_roughness.png"), True)

    return paths


# =============================================================================
# 2. BLENDER SCENE & PBR MATERIAL LIBRARY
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
    Creates named PBR materials that map cleanly into glTF 2.0 AND Godot UnitVisual.gd:
      - mat_hull_titanium : Realistic weathered NASA white-grey hull plating (stays neutral)
      - mat_gold_foil     : Crinkled Kapton gold MLI thermal blankets (stays gold)
      - mat_dome_frame    : Brushed titanium-steel geodesic lattice & clamps
      - mat_dark_steel    : Heavy dark gunmetal foundation, airlocks, bellows, trusses
      - mat_catwalk_gold  : Painted industrial ochre-yellow catwalks & crane markings
      - mat_dome_glass    : Translucent reflective geodesic canopy glass
      - mat_accent_team   : Team-colored livery accent trim stripes (tinted by UnitVisual.gd)
      - mat_3_emissive    : Glowing interior reactor/biolab & beacon lights (tinted by UnitVisual.gd)
    """
    mats = {}

    def make_pbr(name, base_col, metallic, roughness, tex_albedo=None, tex_normal=None, tex_rough=None,
                 normal_strength=1.0, alpha=1.0, emission_col=None, emission_strength=0.0,
                 coat_weight=0.0, coat_rough=0.1, blend_alpha=False):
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

        mats[name] = m
        return m

    make_pbr(
        "mat_hull_titanium",
        base_col=(0.92, 0.93, 0.95),
        metallic=0.38,
        roughness=0.40,
        tex_albedo=tex_paths["hull_albedo"],
        tex_normal=tex_paths["hull_normal"],
        tex_rough=tex_paths["hull_roughness"],
        normal_strength=0.95,
    )
    make_pbr(
        "mat_gold_foil",
        base_col=(1.0, 1.0, 1.0),
        metallic=0.90,
        roughness=0.26,
        tex_albedo=tex_paths["gold_albedo"],
        tex_normal=tex_paths["gold_normal"],
        tex_rough=tex_paths["gold_roughness"],
        normal_strength=1.45,
        coat_weight=0.35,
        coat_rough=0.18,
    )
    make_pbr(
        "mat_dome_frame",
        base_col=(0.56, 0.59, 0.64),
        metallic=0.84,
        roughness=0.28,
        tex_normal=tex_paths["hull_normal"],
        normal_strength=0.35,
    )
    make_pbr(
        "mat_dark_steel",
        base_col=(0.14, 0.15, 0.18),
        metallic=0.76,
        roughness=0.44,
        tex_normal=tex_paths["hull_normal"],
        normal_strength=0.55,
    )
    make_pbr(
        "mat_catwalk_gold",
        base_col=(0.74, 0.56, 0.18),
        metallic=0.52,
        roughness=0.38,
    )
    make_pbr(
        "mat_dome_glass",
        base_col=(0.05, 0.05, 0.11),
        metallic=0.22,
        roughness=0.04,
        alpha=0.40,
        coat_weight=1.0,
        coat_rough=0.03,
        blend_alpha=True,
    )
    make_pbr(
        "mat_accent_team",
        base_col=(0.56, 0.24, 0.94),
        metallic=0.45,
        roughness=0.26,
    )
    # Default preview glow matches reference deep violet; UnitVisual.gd overrides dynamically to player team color!
    make_pbr(
        "mat_3_emissive",
        base_col=(0.56, 0.18, 1.0),
        metallic=0.10,
        roughness=0.12,
        emission_col=(0.58, 0.16, 1.0),
        emission_strength=2.4,
        coat_weight=0.5,
        coat_rough=0.1,
    )
    return mats


# =============================================================================
# 3. BMESH HARD-SURFACE BUILDER HELPERS (BLENDER Z-UP -> GLTF AUTO Y-UP!)
# =============================================================================

class PartBuilder:
    """Accumulates cleanly shaded, UV-mapped, multi-material geometry into a Blender Mesh object."""

    def __init__(self, name: str, mats: dict):
        self.name = name
        self.mats = mats
        self.mat_names = list(mats.keys())
        self.mat_index = {n: i for i, n in enumerate(self.mat_names)}
        self.bm = bmesh.new()
        self.uv_layer = self.bm.loops.layers.uv.new("UVMap")

    def _finish_new_geom(self, geom_verts, mat_name: str, smooth: bool = False, uv_scale: float = 1.0):
        m_idx = self.mat_index[mat_name]
        vset = set(geom_verts)
        faces = [f for f in self.bm.faces if all(v in vset for v in f.verts)]
        for f in faces:
            f.material_index = m_idx
            f.smooth = smooth
            # Clean box-projected UVs for consistent seamless PBR texel density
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
        self._finish_new_geom(verts, mat_name, smooth=smooth, uv_scale=uv_scale)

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
            # Bevel rim edges connecting side quads to cap ngons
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
        faces = self._finish_new_geom(verts, mat_name, smooth=smooth, uv_scale=uv_scale)
        # Apply clean cylindrical UV wrap in cylinder's local frame so aerospace panel seams stay aligned!
        r_avg = max((r_bot + r_top) * 0.5, 0.05)
        circum = 2.0 * math.pi * r_avg
        for f in faces:
            local_n = (inv_mat.to_3x3() @ f.normal).normalized()
            if abs(local_n.z) < 0.72:
                # Cylindrical side face: unwrap around local Z axis (fix seam wrap per face)
                angs = []
                for loop in f.loops:
                    lc = inv_mat @ loop.vert.co
                    angs.append(math.atan2(lc.y, lc.x))
                if max(angs) - min(angs) > math.pi:
                    angs = [a + 2.0 * math.pi if a < 0.0 else a for a in angs]
                for loop, a in zip(f.loops, angs):
                    lc = inv_mat @ loop.vert.co
                    u = (a / (2.0 * math.pi)) * circum * uv_scale
                    v = (lc.z + height * 0.5) * uv_scale
                    loop[self.uv_layer].uv = (u, v)
            else:
                for loop in f.loops:
                    lc = inv_mat @ loop.vert.co
                    loop[self.uv_layer].uv = (lc.x * uv_scale, lc.y * uv_scale)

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
        self._finish_new_geom(res["verts"], mat_name, smooth=smooth, uv_scale=uv_scale)

    def add_sphere(self, mat_name: str, center: Vector, radius: float, scale: Vector = None,
                   subdiv: int = 2, smooth: bool = True, uv_scale: float = 1.5):
        mat = Matrix.Translation(center)
        if scale is not None:
            mat = mat @ Matrix.Diagonal((scale.x, scale.y, scale.z, 1.0))
        res = bmesh.ops.create_icosphere(self.bm, subdivisions=subdiv, radius=radius, matrix=mat)
        self._finish_new_geom(res["verts"], mat_name, smooth=smooth, uv_scale=uv_scale)

    def add_ring(self, mat_name: str, center: Vector, r_major: float, r_minor: float,
                 major_segs: int = 36, minor_segs: int = 8, rot: Euler = None, smooth: bool = True,
                 uv_scale: float = 1.6):
        """Builds a solid closed torus ring centered at `center` in XY plane."""
        mat = Matrix.Translation(center)
        if rot is not None:
            mat = mat @ rot.to_matrix().to_4x4()
        rings = []
        new_verts = []
        for i in range(major_segs):
            a = 2.0 * math.pi * i / major_segs
            ca, sa = math.cos(a), math.sin(a)
            ring = []
            for j in range(minor_segs):
                b = 2.0 * math.pi * j / minor_segs
                cb, sb = math.cos(b), math.sin(b)
                rr = r_major + r_minor * cb
                co = mat @ Vector((rr * ca, rr * sa, r_minor * sb))
                v = self.bm.verts.new(co)
                ring.append(v)
                new_verts.append(v)
            rings.append(ring)
        for i in range(major_segs):
            r0 = rings[i]
            r1 = rings[(i + 1) % major_segs]
            for j in range(minor_segs):
                jn = (j + 1) % minor_segs
                self.bm.faces.new((r0[j], r1[j], r1[jn], r0[jn]))
        self._finish_new_geom(new_verts, mat_name, smooth=smooth, uv_scale=uv_scale)

    def add_geodesic_dome(self, center: Vector, radius: float, height_scale: float,
                          subdiv: int, strut_radius: float, glass_inset: float = 0.014,
                          base_clip_z: float = 0.0):
        """
        Builds a true triangulated geodesic dome with a razor-flat circular equator cut:
          - Faceted reflective glass shell (`mat_dome_glass`)
          - Machined metallic triangular strut lattice (`mat_dome_frame`)
          - Vertex hub gusset caps at every lattice intersection (`mat_dome_frame`)
        """
        tmp = bmesh.new()
        bmesh.ops.create_icosphere(tmp, subdivisions=subdiv, radius=1.0)
        for v in tmp.verts:
            v.co = v.co.normalized()

        # Snap vertices very close to equator cleanly onto Z=0 first to avoid tiny slivers on bisect
        for v in tmp.verts:
            if abs(v.co.z) < 0.055:
                v.co.z = 0.0
                xy_len = math.hypot(v.co.x, v.co.y)
                if xy_len > 1e-5:
                    v.co.x /= xy_len
                    v.co.y /= xy_len

        # Exact mathematical hemisphere slice along Z = base_clip_z -> flush circular rim at every subdiv!
        geom_all = list(tmp.verts) + list(tmp.edges) + list(tmp.faces)
        bmesh.ops.bisect_plane(
            tmp, geom=geom_all, dist=1e-4,
            plane_co=Vector((0.0, 0.0, base_clip_z)),
            plane_no=Vector((0.0, 0.0, 1.0)),
            clear_inner=True, clear_outer=False
        )
        # Triangulate any clipped quads at the equator so every glass pane & strut stays purely triangular!
        bmesh.ops.triangulate(tmp, faces=list(tmp.faces))
        tmp.verts.ensure_lookup_table()
        tmp.faces.ensure_lookup_table()
        for idx, v in enumerate(tmp.verts):
            v.index = idx

        # Re-normalize vertices on the dome surface (equator stays Z=0)
        for v in tmp.verts:
            if v.co.z <= base_clip_z + 1e-3:
                v.co.z = 0.0
                xy_len = math.hypot(v.co.x, v.co.y)
                if xy_len > 1e-5:
                    v.co.x /= xy_len
                    v.co.y /= xy_len
            else:
                v.co = v.co.normalized()

        keep_faces = list(tmp.faces)

        # 1. Build translucent glass canopy triangles recessed slightly behind the strut cage
        glass_verts_map = {}
        glass_new_verts = []
        for f in keep_faces:
            fverts = []
            for v in f.verts:
                if v.index not in glass_verts_map:
                    r_g = radius - glass_inset
                    co = center + Vector((v.co.x * r_g, v.co.y * r_g, max(0.0, v.co.z) * r_g * height_scale))
                    nv = self.bm.verts.new(co)
                    glass_verts_map[v.index] = nv
                    glass_new_verts.append(nv)
                fverts.append(glass_verts_map[v.index])
            try:
                self.bm.faces.new(fverts)
            except ValueError:
                pass
        # Keep glass triangles crisply faceted (smooth=False) so geodesic glass panes catch distinct specular highlights!
        self._finish_new_geom(glass_new_verts, "mat_dome_glass", smooth=False, uv_scale=1.5)

        # 2. Extract all unique edges and vertex positions for the metallic geodesic lattice
        unique_edges = set()
        used_verts = {}
        for f in keep_faces:
            for v in f.verts:
                if v.index not in used_verts:
                    used_verts[v.index] = center + Vector((v.co.x * radius, v.co.y * radius, max(0.0, v.co.z) * radius * height_scale))
            for e in f.edges:
                a, b = e.verts[0].index, e.verts[1].index
                if a > b:
                    a, b = b, a
                unique_edges.add((a, b))

        for a, b in unique_edges:
            if (used_verts[a] - used_verts[b]).length > 0.025:
                self.add_strut("mat_dome_frame", used_verts[a], used_verts[b], strut_radius, strut_radius, segs=6, smooth=False, uv_scale=2.2)

        # Vertex hub gusset discs at each geodesic node
        for _, vpos in used_verts.items():
            n = (vpos - center).normalized()
            quat = Vector((0.0, 0.0, 1.0)).rotation_difference(n)
            mat = Matrix.Translation(vpos) @ quat.to_matrix().to_4x4()
            res = bmesh.ops.create_cone(
                self.bm, cap_ends=True, cap_tris=False, segments=6,
                radius1=strut_radius * 1.44, radius2=strut_radius * 1.20, depth=strut_radius * 1.5, matrix=mat
            )
            self._finish_new_geom(res["verts"], "mat_dome_frame", smooth=False, uv_scale=2.0)

        tmp.free()

    def build_object(self, parent=None):
        bmesh.ops.recalc_face_normals(self.bm, faces=self.bm.faces)
        # Triangulate cleanly so Blender glTF exporter computes exact MikkTSpace tangents for normal maps!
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
# 4. MODULAR LUNAR ARCHITECTURE SUB-ASSEMBLIES (Z-UP IN BLENDER)
# =============================================================================

def add_radial_habitat_module(pb: PartBuilder, angle_rad: float, r_start: float, r_end: float,
                              radius: float, z_center: float, rib_count: int = 3, detailed: bool = True):
    """
    Builds one radial pressurized cylindrical habitat module pointing outward at `angle_rad`:
      - Ribbed docking bellows collar into the dome foundation
      - Cylindrical titanium pressure vessel + raised structural clamping rings
      - Dorsal utility conduit spine & flank team-color accent stripes
      - Pressurized rectangular airlock vestibule with recessed doorway & lunar entry stairs
      - Grounded undercarriage cradle legs extending below Z=0 for slope seating
    """
    dir_xy = Vector((math.cos(angle_rad), math.sin(angle_rad), 0.0))
    tan_xy = Vector((-math.sin(angle_rad), math.cos(angle_rad), 0.0))
    # Rotate local +Z along radial dir_xy; Euler Z rotation aligns local +Y/+X consistently
    # For cylinder along dir_xy: local +Z = dir_xy
    cyl_rot = Euler((0.0, math.pi * 0.5, angle_rad), "XYZ")
    box_rot = Euler((0.0, 0.0, angle_rad), "XYZ")

    body_len = r_end - r_start
    r_mid = (r_start + r_end) * 0.5

    # 1. Grounded armored cradle legs (extends down to Z = -0.15 so it sits flush on uneven craters)
    for frac in (0.28, 0.72):
        rc = r_start + body_len * frac
        leg_h = z_center + 0.14
        pb.add_box("mat_dark_steel", dir_xy * rc + Vector((0, 0, leg_h * 0.5 - 0.14)),
                   Vector((0.11, radius * 1.55, leg_h)), rot=box_rot, bevel=0.012)
        # Side skid pads
        for side in (-1.0, 1.0):
            pb.add_box("mat_dome_frame",
                       dir_xy * rc + tan_xy * (side * radius * 0.78) + Vector((0, 0, 0.025)),
                       Vector((0.14, 0.08, 0.06)), rot=box_rot, bevel=0.008)

    # 2. Dark accordion docking bellows collar joining the module to the central dome collar
    bellows_len = 0.11
    for b_i in range(3):
        rb = r_start + 0.02 + b_i * 0.032
        pb.add_cylinder("mat_dark_steel", dir_xy * rb + Vector((0, 0, z_center)),
                        radius * 0.96, radius * 0.96, 0.024, segs=20, rot=cyl_rot, smooth=True, uv_scale=2.0)

    # 3. Main pressurized cylindrical hull (weathered white-grey NASA titanium)
    hull_r0 = r_start + bellows_len * 0.7
    hull_r1 = r_end - 0.05
    hull_len = hull_r1 - hull_r0
    hull_mid = (hull_r0 + hull_r1) * 0.5
    pb.add_cylinder("mat_hull_titanium", dir_xy * hull_mid + Vector((0, 0, z_center)),
                    radius, radius, hull_len, segs=24, rot=cyl_rot, smooth=True, uv_scale=2.2, bevel_caps=0.015)

    # Raised structural clamping ribs + dark gasket grooves
    for i in range(rib_count):
        t = float(i + 1) / float(rib_count + 1)
        rr = hull_r0 + hull_len * t
        pb.add_cylinder("mat_dome_frame", dir_xy * rr + Vector((0, 0, z_center)),
                        radius * 1.065, radius * 1.065, 0.042, segs=24, rot=cyl_rot, smooth=True, uv_scale=2.4, bevel_caps=0.008)
        pb.add_cylinder("mat_dark_steel", dir_xy * (rr - 0.026) + Vector((0, 0, z_center)),
                        radius * 1.02, radius * 1.02, 0.014, segs=24, rot=cyl_rot, smooth=True)
        pb.add_cylinder("mat_dark_steel", dir_xy * (rr + 0.026) + Vector((0, 0, z_center)),
                        radius * 1.02, radius * 1.02, 0.014, segs=24, rot=cyl_rot, smooth=True)

    # End bulkhead flange ring
    pb.add_cylinder("mat_dome_frame", dir_xy * hull_r1 + Vector((0, 0, z_center)),
                    radius * 1.05, radius * 0.96, 0.065, segs=24, rot=cyl_rot, smooth=True, bevel_caps=0.01)

    # 4. Dorsal umbilical spine + gold accent hatch + subtle team stripe along module flanks
    pb.add_box("mat_dome_frame", dir_xy * hull_mid + Vector((0, 0, z_center + radius * 0.98)),
               Vector((hull_len * 0.86, radius * 0.34, 0.045)), rot=box_rot, bevel=0.008)
    pb.add_box("mat_dark_steel", dir_xy * hull_mid + Vector((0, 0, z_center + radius * 1.04)),
               Vector((hull_len * 0.72, radius * 0.14, 0.028)), rot=box_rot, bevel=0.005)

    for side in (-1.0, 1.0):
        # Subtle team-colored identification stripe along the mid-side
        pb.add_box("mat_accent_team",
                   dir_xy * hull_mid + tan_xy * (side * radius * 0.99) + Vector((0, 0, z_center + radius * 0.14)),
                   Vector((hull_len * 0.74, 0.018, 0.026)), rot=box_rot)
        # Small dark viewport windows / radiator louvers
        if detailed:
            for wf in (0.32, 0.68):
                rw = hull_r0 + hull_len * wf
                pb.add_box("mat_dark_steel",
                           dir_xy * rw + tan_xy * (side * radius * 0.96) + Vector((0, 0, z_center - radius * 0.14)),
                           Vector((0.095, 0.032, 0.055)), rot=box_rot, bevel=0.005)
                # Tiny warm/team indicator LED above viewport
                pb.add_box("mat_3_emissive",
                           dir_xy * rw + tan_xy * (side * radius * 1.01) + Vector((0, 0, z_center + radius * 0.32)),
                           Vector((0.036, 0.012, 0.014)), rot=box_rot)

    # 5. Outer Pressurized Airlock Vestibule + Recessed Doorway + Entry Steps
    air_w = radius * 1.18
    air_h = radius * 1.24
    air_d = 0.13 if detailed else 0.10
    air_r = r_end + air_d * 0.25
    pb.add_box("mat_hull_titanium", dir_xy * air_r + Vector((0, 0, air_h * 0.5 + 0.01)),
               Vector((air_d, air_w, air_h)), rot=box_rot, bevel=0.016, uv_scale=2.2)
    # Protective brow hood over airlock hatch
    pb.add_box("mat_dome_frame", dir_xy * (air_r + air_d * 0.28) + Vector((0, 0, air_h + 0.02)),
               Vector((air_d * 0.9, air_w * 1.06, 0.036)), rot=box_rot, bevel=0.006)
    # Recessed dark airlock door
    pb.add_box("mat_dark_steel", dir_xy * (air_r + air_d * 0.42) + Vector((0, 0, air_h * 0.46 + 0.02)),
               Vector((0.04, air_w * 0.58, air_h * 0.66)), rot=box_rot, bevel=0.005)
    # Subtle team status light bar above airlock door
    pb.add_box("mat_3_emissive", dir_xy * (air_r + air_d * 0.50) + Vector((0, 0, air_h * 0.87)),
               Vector((0.014, air_w * 0.36, 0.016)), rot=box_rot)
    # Stepped lunar egress stairs / porch ramp
    for step_i in range(3 if detailed else 2):
        sr = air_r + air_d * 0.58 + step_i * 0.042
        sh = 0.065 - step_i * 0.022
        pb.add_box("mat_dome_frame", dir_xy * sr + Vector((0, 0, sh * 0.5 - 0.02)),
                   Vector((0.046, air_w * 0.72, sh + 0.04)), rot=box_rot, bevel=0.004)


def add_gold_foil_collar_bay(pb: PartBuilder, angle_rad: float, r_collar: float, z_bot: float, z_top: float, arc_width: float):
    """Adds a recessed dark armored bay filled with crinkled gold Kapton MLI thermal foil."""
    dir_xy = Vector((math.cos(angle_rad), math.sin(angle_rad), 0.0))
    box_rot = Euler((0.0, 0.0, angle_rad), "XYZ")
    z_mid = (z_bot + z_top) * 0.5
    h = z_top - z_bot

    # Dark structural frame surround
    pb.add_box("mat_dark_steel", dir_xy * (r_collar - 0.01) + Vector((0, 0, z_mid)),
               Vector((0.09, arc_width + 0.04, h + 0.035)), rot=box_rot, bevel=0.01)
    # Bulging crinkled gold thermal blanket pillow inside frame
    pb.add_box("mat_gold_foil", dir_xy * (r_collar + 0.028) + Vector((0, 0, z_mid)),
               Vector((0.055, arc_width * 0.88, h * 0.82)), rot=box_rot, bevel=0.016, smooth=True, uv_scale=2.8)


def add_lattice_crane(pb: PartBuilder, base_pos: Vector, yaw_rad: float):
    """Right-side articulated jib crane / cargo hoist matching the reference image."""
    rot_z = Euler((0.0, 0.0, yaw_rad), "XYZ")
    fwd = Vector((math.cos(yaw_rad), math.sin(yaw_rad), 0.0))
    side = Vector((-math.sin(yaw_rad), math.cos(yaw_rad), 0.0))

    # Pedestal foundation
    pb.add_box("mat_dark_steel", base_pos + Vector((0, 0, 0.02)), Vector((0.20, 0.20, 0.24)), rot=rot_z, bevel=0.012)
    pb.add_cylinder("mat_catwalk_gold", base_pos + Vector((0, 0, 0.17)), 0.075, 0.068, 0.08, segs=12, smooth=True)

    # Vertical lattice mast (4 corner chords + diagonal braces)
    mast_h = 0.62
    hw = 0.038
    corners_b = [base_pos + fwd * (sx * hw) + side * (sy * hw) + Vector((0, 0, 0.18)) for sx in (-1, 1) for sy in (-1, 1)]
    corners_t = [p + Vector((0, 0, mast_h)) for p in corners_b]
    for b, t in zip(corners_b, corners_t):
        pb.add_strut("mat_dome_frame", b, t, 0.011, 0.010, segs=6)
    # Cross-bracing rungs
    for k in range(5):
        z0 = 0.22 + k * 0.11
        z1 = z0 + 0.11
        for i in range(4):
            j = (i + 1) % 4
            p0 = Vector((corners_b[i].x, corners_b[i].y, z0))
            p1 = Vector((corners_b[j].x, corners_b[j].y, z1))
            pb.add_strut("mat_catwalk_gold", p0, p1, 0.006, 0.006, segs=4)

    # Slew turret head + counterweight
    top_c = base_pos + Vector((0, 0, 0.18 + mast_h))
    pb.add_box("mat_dark_steel", top_c, Vector((0.12, 0.10, 0.08)), rot=rot_z, bevel=0.01)
    pb.add_box("mat_catwalk_gold", top_c - fwd * 0.12 + Vector((0, 0, 0.01)), Vector((0.12, 0.09, 0.075)), rot=rot_z, bevel=0.01)

    # Horizontal/slightly-angled jib boom truss extending outward
    boom_len = 0.56
    boom_tip = top_c + fwd * boom_len + Vector((0, 0, 0.08))
    p_apex = top_c + Vector((0, 0, 0.14))
    pb.add_strut("mat_dome_frame", top_c + side * 0.032, boom_tip + side * 0.018, 0.010, 0.008, segs=6)
    pb.add_strut("mat_dome_frame", top_c - side * 0.032, boom_tip - side * 0.018, 0.010, 0.008, segs=6)
    pb.add_strut("mat_dome_frame", p_apex, boom_tip + Vector((0, 0, 0.025)), 0.009, 0.007, segs=6)
    pb.add_strut("mat_catwalk_gold", p_apex, top_c - fwd * 0.14 + Vector((0, 0, 0.04)), 0.007, 0.007, segs=4)

    # Hoist trolley, cable & suspended grapple hook
    hook_top = top_c + fwd * (boom_len * 0.86) + Vector((0, 0, 0.055))
    hook_bot = hook_top - Vector((0, 0, 0.28))
    pb.add_box("mat_catwalk_gold", hook_top, Vector((0.055, 0.05, 0.04)), rot=rot_z, bevel=0.005)
    pb.add_strut("mat_dark_steel", hook_top, hook_bot, 0.0045, 0.0045, segs=4)
    pb.add_sphere("mat_dark_steel", hook_bot, 0.024, subdiv=1)


def add_parabolic_dish(pb: PartBuilder, mount_pos: Vector, aim_dir: Vector, radius: float = 0.095):
    """Builds a sleek concave satellite dish reflector + tripod feed horn pointing along `aim_dir`."""
    d = aim_dir.normalized()
    quat = Vector((0.0, 0.0, 1.0)).rotation_difference(d)
    rot_e = quat.to_euler("XYZ")
    # Thin parabolic bowl (outer bevel rim + shallow dish frustum)
    pb.add_cylinder("mat_hull_titanium", mount_pos + d * (radius * 0.14),
                    radius * 0.28, radius, radius * 0.24, segs=18, rot=rot_e, smooth=True, uv_scale=2.2)
    pb.add_ring("mat_dome_frame", mount_pos + d * (radius * 0.26), radius * 0.99, radius * 0.075,
                major_segs=18, minor_segs=6, rot=rot_e, smooth=True)
    # Central feed horn receiver tip + 3 slim tripod struts
    tip = mount_pos + d * (radius * 0.72)
    pb.add_sphere("mat_dark_steel", tip, radius * 0.14, subdiv=1)
    right = d.cross(Vector((0, 0, 1)))
    if right.length < 1e-4:
        right = Vector((1, 0, 0))
    right.normalize()
    up = right.cross(d).normalized()
    for k in range(3):
        a = 2.0 * math.pi * k / 3.0
        rim_pt = mount_pos + d * (radius * 0.25) + (right * math.cos(a) + up * math.sin(a)) * (radius * 0.88)
        pb.add_strut("mat_dark_steel", rim_pt, tip, radius * 0.032, radius * 0.025, segs=4)


def add_comms_tower(pb: PartBuilder, base_pos: Vector, height: float, heavy: bool = True, yaw_rad: float = 0.0):
    """Builds a realistic NASA deep-space lattice telemetry/comms tower."""
    rot_z = Euler((0.0, 0.0, yaw_rad), "XYZ")
    fwd = Vector((math.cos(yaw_rad), math.sin(yaw_rad), 0.0))
    side = Vector((-math.sin(yaw_rad), math.cos(yaw_rad), 0.0))
    aim_up = (fwd * 0.85 + Vector((0.0, 0.0, 0.52))).normalized()

    pb.add_box("mat_dark_steel", base_pos + Vector((0, 0, 0.04)),
               Vector((0.20 if heavy else 0.13, 0.20 if heavy else 0.13, 0.22)), rot=rot_z, bevel=0.012)

    if heavy:
        hw0, hw1 = 0.068, 0.040
        cb = [base_pos + fwd * (sx * hw0) + side * (sy * hw0) + Vector((0, 0, 0.12)) for sx in (-1, 1) for sy in (-1, 1)]
        ct = [base_pos + fwd * (sx * hw1) + side * (sy * hw1) + Vector((0, 0, height * 0.74)) for sx in (-1, 1) for sy in (-1, 1)]
        for b, t in zip(cb, ct):
            pb.add_strut("mat_dome_frame", b, t, 0.012, 0.009, segs=6)
        steps = 6
        for k in range(steps):
            t0, t1 = k / steps, (k + 1) / steps
            for i in range(4):
                j = (i + 1) % 4
                p0 = cb[i].lerp(ct[i], t0)
                p1 = cb[j].lerp(ct[j], t1)
                pb.add_strut("mat_dark_steel", p0, p1, 0.006, 0.006, segs=4)
        # Equipment cabinet & relay platform near top
        plat_z = height * 0.74
        pb.add_box("mat_hull_titanium", base_pos + Vector((0, 0, plat_z)), Vector((0.14, 0.12, 0.095)), rot=rot_z, bevel=0.01)
        # Real parabolic comms dish mounted on front of tower
        add_parabolic_dish(pb, base_pos + fwd * 0.075 + Vector((0, 0, plat_z + 0.01)), aim_up, radius=0.115)
        # Tall slender spire + team beacon tip
        pb.add_strut("mat_dome_frame", base_pos + Vector((0, 0, plat_z + 0.04)),
                     base_pos + Vector((0, 0, height)), 0.014, 0.005, segs=8)
        pb.add_sphere("mat_3_emissive", base_pos + Vector((0, 0, height + 0.01)), 0.018, subdiv=1)
    else:
        # Slim telemetry mast with parabolic dish & whip antennas
        pb.add_strut("mat_dome_frame", base_pos + Vector((0, 0, 0.10)),
                     base_pos + Vector((0, 0, height * 0.85)), 0.024, 0.013, segs=8, smooth=True)
        pb.add_strut("mat_dome_frame", base_pos + Vector((0, 0, height * 0.84)),
                     base_pos + Vector((0, 0, height)), 0.010, 0.004, segs=6)
        pb.add_box("mat_dark_steel", base_pos + Vector((0, 0, height * 0.66)), Vector((0.075, 0.075, 0.065)), rot=rot_z, bevel=0.008)
        add_parabolic_dish(pb, base_pos + fwd * 0.045 + Vector((0, 0, height * 0.68)), aim_up, radius=0.082)
        pb.add_sphere("mat_3_emissive", base_pos + Vector((0, 0, height + 0.008)), 0.015, subdiv=1)


def add_storage_tank_pair(pb: PartBuilder, base_pos: Vector, yaw_rad: float):
    """Twin vertical cryo/propellant tanks tucked between left-side modules."""
    rot_z = Euler((0.0, 0.0, yaw_rad), "XYZ")
    side = Vector((-math.sin(yaw_rad), math.cos(yaw_rad), 0.0))
    pb.add_box("mat_dark_steel", base_pos + Vector((0, 0, 0.01)), Vector((0.20, 0.36, 0.14)), rot=rot_z, bevel=0.01)
    for s in (-0.095, 0.095):
        tp = base_pos + side * s
        pb.add_cylinder("mat_hull_titanium", tp + Vector((0, 0, 0.19)), 0.074, 0.074, 0.24, segs=16, smooth=True, uv_scale=2.4)
        pb.add_sphere("mat_hull_titanium", tp + Vector((0, 0, 0.31)), 0.074, scale=Vector((1, 1, 0.55)), subdiv=2)
        pb.add_cylinder("mat_dome_frame", tp + Vector((0, 0, 0.14)), 0.080, 0.080, 0.020, segs=16, smooth=True)
        pb.add_cylinder("mat_dome_frame", tp + Vector((0, 0, 0.25)), 0.080, 0.080, 0.020, segs=16, smooth=True)
    # Cross-manifold pipe on top
    pb.add_strut("mat_catwalk_gold", base_pos - side * 0.095 + Vector((0, 0, 0.34)),
                 base_pos + side * 0.095 + Vector((0, 0, 0.34)), 0.011, 0.011, segs=6)


def add_intermodule_catwalk(pb: PartBuilder, ang_a: float, ang_b: float, r_mid: float, z_deck: float):
    """Elevated industrial yellow-gold catwalk bridge with safety handrails connecting two adjacent modules."""
    pa = Vector((math.cos(ang_a) * r_mid, math.sin(ang_a) * r_mid, z_deck))
    pb_pt = Vector((math.cos(ang_b) * r_mid, math.sin(ang_b) * r_mid, z_deck))
    span = pb_pt - pa
    span_len = span.length
    if span_len < 0.05:
        return
    mid = (pa + pb_pt) * 0.5
    yaw = math.atan2(span.y, span.x)
    rot_z = Euler((0.0, 0.0, yaw), "XYZ")
    perp = Vector((-math.sin(yaw), math.cos(yaw), 0.0))

    # Grate deck & yellow side beams
    pb.add_box("mat_dark_steel", mid, Vector((span_len * 0.84, 0.095, 0.022)), rot=rot_z, bevel=0.004)
    for s in (-1.0, 1.0):
        offset = perp * (s * 0.052)
        # Side girder
        pb.add_box("mat_catwalk_gold", mid + offset, Vector((span_len * 0.84, 0.014, 0.032)), rot=rot_z)
        # Handrail top & mid bars
        p0 = pa.lerp(pb_pt, 0.09) + offset
        p1 = pa.lerp(pb_pt, 0.91) + offset
        pb.add_strut("mat_catwalk_gold", p0 + Vector((0, 0, 0.095)), p1 + Vector((0, 0, 0.095)), 0.006, 0.006, segs=4)
        pb.add_strut("mat_catwalk_gold", p0 + Vector((0, 0, 0.050)), p1 + Vector((0, 0, 0.050)), 0.0045, 0.0045, segs=4)
        # Vertical stanchions
        for sf in (0.12, 0.38, 0.62, 0.88):
            sp = pa.lerp(pb_pt, sf) + offset
            pb.add_strut("mat_catwalk_gold", sp, sp + Vector((0, 0, 0.098)), 0.0055, 0.0055, segs=4)

    # Support legs down to regolith
    for sf in (0.28, 0.72):
        sp = pa.lerp(pb_pt, sf)
        pb.add_strut("mat_dark_steel", sp - Vector((0, 0, z_deck + 0.12)), sp, 0.012, 0.011, segs=6)


def add_dome_interior_chamber(pb_static: PartBuilder, pb_spinner: PartBuilder, dome_z0: float, dome_r: float, detailed: bool = True):
    """
    Populates the interior visible through the translucent geodesic glass dome:
      - Static armored lab deck floor, radial glowing conduit ribs, structural bulkheads & inner core pillar
      - Animated `AnimSpinner` (pivoted at (0,0,0) in its own object, placed at dome_z0 + dome_r * 0.36):
        slowly rotating crystalline/energy containment ring + luminous energy nodes!
    """
    # Interior deck floor
    pb_static.add_cylinder("mat_dark_steel", Vector((0, 0, dome_z0 - 0.01)), dome_r * 0.96, dome_r * 0.96, 0.06, segs=24, smooth=True)
    # Concentric luminous floor energy ring
    pb_static.add_ring("mat_3_emissive", Vector((0, 0, dome_z0 + 0.035)), dome_r * 0.62, dome_r * 0.042, major_segs=28, minor_segs=6)
    pb_static.add_ring("mat_dark_steel", Vector((0, 0, dome_z0 + 0.05)), dome_r * 0.44, dome_r * 0.035, major_segs=24, minor_segs=6)

    # Central glowing core column / biolab heart (framed inside dark architectural superstructure for deep contrast!)
    core_h = dome_r * 0.64
    pb_static.add_cylinder("mat_dark_steel", Vector((0, 0, dome_z0 + core_h * 0.18)),
                           dome_r * 0.30, dome_r * 0.25, core_h * 0.36, segs=12, smooth=False)
    pb_static.add_cylinder("mat_3_emissive", Vector((0, 0, dome_z0 + core_h * 0.52)),
                           dome_r * 0.17, dome_r * 0.13, core_h * 0.58, segs=16, smooth=True)
    pb_static.add_sphere("mat_3_emissive", Vector((0, 0, dome_z0 + core_h * 0.86)),
                         dome_r * 0.17, scale=Vector((1.0, 1.0, 0.75)), subdiv=2)
    pb_static.add_ring("mat_dark_steel", Vector((0, 0, dome_z0 + core_h * 0.56)), dome_r * 0.23, dome_r * 0.035, major_segs=18, minor_segs=6)
    # Dark structural rib cage & inner laboratory bulkheads so interior reads as dense sci-fi machinery!
    for k in range(6 if detailed else 4):
        a = 2.0 * math.pi * k / (6 if detailed else 4)
        d = Vector((math.cos(a), math.sin(a), 0.0))
        pb_static.add_strut("mat_dark_steel", d * (dome_r * 0.80) + Vector((0, 0, dome_z0 + 0.03)),
                            d * (dome_r * 0.22) + Vector((0, 0, dome_z0 + core_h * 0.82)), 0.026, 0.018, segs=6)
        if detailed:
            # Radial armored lab consoles + recessed glowing bio-panels around interior perimeter
            pb_static.add_box("mat_dark_steel", d * (dome_r * 0.64) + Vector((0, 0, dome_z0 + 0.14)),
                              Vector((dome_r * 0.28, dome_r * 0.20, 0.24)), rot=Euler((0, 0, a), "XYZ"), bevel=0.015)
            pb_static.add_box("mat_3_emissive", d * (dome_r * 0.58) + Vector((0, 0, dome_z0 + 0.26)),
                              Vector((dome_r * 0.14, dome_r * 0.11, 0.042)), rot=Euler((0, 0, a), "XYZ"))

    # Animated inner orbital ring + glowing emitters (in AnimSpinner local space!)
    sp_r = dome_r * 0.44
    pb_spinner.add_ring("mat_dome_frame", Vector((0, 0, 0)), sp_r, 0.020, major_segs=24, minor_segs=6)
    pb_spinner.add_ring("mat_3_emissive", Vector((0, 0, 0.025)), sp_r * 0.84, 0.018, major_segs=24, minor_segs=6)
    n_nodes = 6 if detailed else 4
    for k in range(n_nodes):
        a = 2.0 * math.pi * k / n_nodes
        d = Vector((math.cos(a), math.sin(a), 0.0))
        pb_spinner.add_box("mat_dome_frame", d * sp_r, Vector((0.06, 0.04, 0.06)), rot=Euler((0, 0, a), "XYZ"), bevel=0.006)
        pb_spinner.add_sphere("mat_3_emissive", d * (sp_r * 1.10) + Vector((0, 0, 0.04)), 0.034 if detailed else 0.026, subdiv=1)


# =============================================================================
# 5. HERO BUILDERS: COMMAND CORE (BASE HUB) & AUXILIARY HUB (SIMPLER OUTPOST)
# =============================================================================

def build_core_biosphere_geodesic(mats: dict) -> bpy.types.Object:
    """
    Full 7-module Lunar Geodesic Command Base (Solstice Biosphere Core):
      - Footprint radius ~1.88u, Dome apex ~1.12u, Rear Comms Tower ~1.78u
      - 7 radial pressurized habitat modules (front-center + 6 radiating, rear bay for comms tower)
      - 7 crinkled gold MLI thermal foil bays on the armored collar
      - Frequency-3 geodesic dome with beveled titanium lattice, translucent glass & rich glowing interior
      - Right jib crane, left cryo tank pair, front elevated gold catwalks, 3 comms masts
    """
    root = bpy.data.objects.new("CoreBiosphereGeodesic", None)
    bpy.context.scene.collection.objects.link(root)

    pb_body = PartBuilder("Mesh", mats)
    pb_spin = PartBuilder("AnimSpinner", mats)

    dome_r = 0.86
    dome_z0 = 0.30

    # 1. Heavy grounded foundation collar (extends to Z = -0.18 so it never floats on slopes)
    pb_body.add_cylinder("mat_dark_steel", Vector((0, 0, 0.02)), 1.06, 0.99, 0.40, segs=28, smooth=False, bevel_caps=0.02)
    pb_body.add_cylinder("mat_hull_titanium", Vector((0, 0, 0.25)), 0.97, 0.93, 0.12, segs=28, smooth=True, bevel_caps=0.015, uv_scale=1.6)
    # Machined geodesic dome base ring + inner seating flange
    pb_body.add_ring("mat_dome_frame", Vector((0, 0, dome_z0)), dome_r + 0.02, 0.038, major_segs=36, minor_segs=8)
    pb_body.add_ring("mat_accent_team", Vector((0, 0, dome_z0 - 0.045)), dome_r + 0.065, 0.016, major_segs=36, minor_segs=6)

    # 2. Central Geodesic Dome (freq-3 icosphere lattice + translucent glass + glowing lab interior)
    pb_body.add_geodesic_dome(Vector((0, 0, dome_z0)), radius=dome_r, height_scale=0.92, subdiv=3, strut_radius=0.020, glass_inset=0.015)
    add_dome_interior_chamber(pb_body, pb_spin, dome_z0=dome_z0, dome_r=dome_r, detailed=True)

    # 3. Seven radial pressurized habitat modules (k=0 points to -Y in Blender = +Z front in Godot!)
    # Note: Blender glTF export maps Blender (+X, +Y, +Z) -> Godot (+X, -Z, +Y).
    # So Blender -Y = Godot +Z (front camera-facing side!).
    n_mods = 7
    mod_angles = [(-math.pi * 0.5) + k * (2.0 * math.pi / n_mods) for k in range(n_mods)]
    for k, ang in enumerate(mod_angles):
        # Subtle organic length variation (front & side modules full length, rear pair slightly snugger)
        r_end = 1.68 if k not in (3, 4) else 1.56
        add_radial_habitat_module(pb_body, ang, r_start=0.84, r_end=r_end, radius=0.225, z_center=0.23, rib_count=3, detailed=True)

    # 4. Seven crinkled gold Kapton MLI thermal foil bays nestled between every pair of modules
    for k in range(n_mods):
        mid_ang = mod_angles[k] + (math.pi / n_mods)
        add_gold_foil_collar_bay(pb_body, mid_ang, r_collar=0.955, z_bot=0.05, z_top=0.26, arc_width=0.31)

    # 5. Perimeter Surface Greebles matching the reference image!
    # Right side (between k=1 front-right and k=2 right): Articulated Jib Crane
    crane_ang = mod_angles[1] + (math.pi / n_mods) + 0.08
    crane_pos = Vector((math.cos(crane_ang) * 1.38, math.sin(crane_ang) * 1.38, 0.0))
    add_lattice_crane(pb_body, crane_pos, yaw_rad=crane_ang - 0.35)

    # Left side (between k=5 left and k=6 front-left): Pair of vertical cryo storage tanks
    tank_ang = mod_angles[5] + (math.pi / n_mods)
    tank_pos = Vector((math.cos(tank_ang) * 1.30, math.sin(tank_ang) * 1.30, 0.0))
    add_storage_tank_pair(pb_body, tank_pos, yaw_rad=tank_ang)

    # Elevated yellow-gold industrial catwalk bridges linking front bays (low enough to showcase gold MLI panels!)
    add_intermodule_catwalk(pb_body, mod_angles[0] + 0.18, mod_angles[1] - 0.18, r_mid=1.34, z_deck=0.12)
    add_intermodule_catwalk(pb_body, mod_angles[6] + 0.18, mod_angles[0] - 0.18, r_mid=1.32, z_deck=0.10)
    add_intermodule_catwalk(pb_body, mod_angles[1] + 0.20, mod_angles[2] - 0.20, r_mid=1.24, z_deck=0.14)

    # 3 Communications & Telemetry Antenna Masts:
    # (a) Tall heavy lattice tower at rear-right (between k=3 and k=4, shifted slightly right like reference!)
    rear_r_ang = math.pi * 0.5 - 0.22
    add_comms_tower(pb_body, Vector((math.cos(rear_r_ang) * 1.12, math.sin(rear_r_ang) * 1.12, 0.0)),
                    height=1.74, heavy=True, yaw_rad=-math.pi * 0.35)
    # (b) Medium telemetry mast at rear-left
    rear_l_ang = math.pi * 0.5 + 0.42
    add_comms_tower(pb_body, Vector((math.cos(rear_l_ang) * 1.10, math.sin(rear_l_ang) * 1.10, 0.0)),
                    height=1.38, heavy=False, yaw_rad=-math.pi * 0.65)
    # (c) Compact sensor/radar mast on the left bay
    left_m_ang = mod_angles[5] + 0.04
    add_comms_tower(pb_body, Vector((math.cos(left_m_ang) * 1.32, math.sin(left_m_ang) * 1.32, 0.38)),
                    height=0.72, heavy=False, yaw_rad=-math.pi * 0.5)

    pb_body.build_object(parent=root)
    spin_obj = pb_spin.build_object(parent=root)
    spin_obj.location = Vector((0.0, 0.0, dome_z0 + dome_r * 0.38))
    return root


def build_hub_outpost_geodesic(mats: dict) -> bpy.types.Object:
    """
    Simpler Non-Base Auxiliary Hub (Outpost Geodesic Hub):
      - Compact footprint radius ~1.22u, Dome apex ~0.78u, Single compact comms mast ~1.18u
      - 4 radial pressurized habitat modules (shorter, 2 ribs each, clean airlocks)
      - 4 crinkled gold Kapton MLI thermal foil bays on the foundation collar
      - Smaller frequency-2 geodesic dome with translucent glass + glowing inner reactor (`AnimSpinner`)
      - Clean low-clutter silhouette (no crane, no tank farm, no catwalks) so it reads distinctly from Command Core!
    """
    root = bpy.data.objects.new("HubOutpostGeodesic", None)
    bpy.context.scene.collection.objects.link(root)

    pb_body = PartBuilder("Mesh", mats)
    pb_spin = PartBuilder("AnimSpinner", mats)

    dome_r = 0.56
    dome_z0 = 0.24

    # 1. Compact grounded foundation collar (extends down to Z = -0.15)
    pb_body.add_cylinder("mat_dark_steel", Vector((0, 0, 0.02)), 0.70, 0.65, 0.34, segs=24, smooth=False, bevel_caps=0.018)
    pb_body.add_cylinder("mat_hull_titanium", Vector((0, 0, 0.20)), 0.64, 0.61, 0.095, segs=24, smooth=True, bevel_caps=0.012, uv_scale=1.8)
    pb_body.add_ring("mat_dome_frame", Vector((0, 0, dome_z0)), dome_r + 0.016, 0.030, major_segs=30, minor_segs=8)
    pb_body.add_ring("mat_accent_team", Vector((0, 0, dome_z0 - 0.036)), dome_r + 0.052, 0.014, major_segs=30, minor_segs=6)

    # 2. Simpler Frequency-2 Geodesic Dome + Glowing Interior
    pb_body.add_geodesic_dome(Vector((0, 0, dome_z0)), radius=dome_r, height_scale=0.92, subdiv=2, strut_radius=0.019, glass_inset=0.014)
    add_dome_interior_chamber(pb_body, pb_spin, dome_z0=dome_z0, dome_r=dome_r, detailed=False)

    # 3. Four radial pressurized habitat modules at diagonals (45, 135, 225, 315 deg)
    n_mods = 4
    mod_angles = [math.pi * 0.25 + k * (math.pi * 0.5) for k in range(n_mods)]
    for ang in mod_angles:
        add_radial_habitat_module(pb_body, ang, r_start=0.53, r_end=1.10, radius=0.175, z_center=0.185, rib_count=2, detailed=False)

    # 4. Four crinkled gold MLI thermal foil bays between the 4 modules
    for k in range(n_mods):
        mid_ang = mod_angles[k] + (math.pi * 0.25)
        add_gold_foil_collar_bay(pb_body, mid_ang, r_collar=0.635, z_bot=0.04, z_top=0.21, arc_width=0.30)

    # 5. Single compact rear comms/telemetry mast + low umbilical pipes on sides
    add_comms_tower(pb_body, Vector((0.0, 0.72, 0.0)), height=1.14, heavy=False, yaw_rad=-math.pi * 0.45)

    for s_ang in (0.0, math.pi):
        p_in = Vector((math.cos(s_ang) * 0.66, math.sin(s_ang) * 0.66, 0.06))
        p_out = Vector((math.cos(s_ang) * 0.80, math.sin(s_ang) * 0.80, 0.04))
        pb_body.add_box("mat_dark_steel", p_out, Vector((0.12, 0.16, 0.11)), rot=Euler((0, 0, s_ang), "XYZ"), bevel=0.01)
        pb_body.add_strut("mat_catwalk_gold", p_in + Vector((0, 0, 0.04)), p_out + Vector((0, 0, 0.04)), 0.012, 0.012, segs=6)

    pb_body.build_object(parent=root)
    spin_obj = pb_spin.build_object(parent=root)
    spin_obj.location = Vector((0.0, 0.0, dome_z0 + dome_r * 0.38))
    return root


# =============================================================================
# 6. EXPORT (.BLEND + .GLB) & OPTIONAL LUNAR STUDIO PREVIEW RENDERS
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
    print(f"[LUNAR_HUB] Exported {blend_path} & {glb_path}")


def render_lunar_preview(out_png: str, cam_dist: float, cam_height: float, target_z: float):
    """Renders a crisp lunar-regolith-lit preview PNG via Blender Cycles CPU / EEVEE for visual verification."""
    scene = bpy.context.scene
    # Add temporary lunar regolith ground plane for context (not exported!)
    bpy.ops.mesh.primitive_plane_add(size=18.0, location=(0.0, 0.0, 0.0))
    ground = bpy.context.active_object
    gmat = bpy.data.materials.new("tmp_lunar_regolith")
    gmat.use_nodes = True
    bsdf = gmat.node_tree.nodes.get("Principled BSDF")
    if bsdf:
        bsdf.inputs["Base Color"].default_value = (0.28, 0.29, 0.31, 1.0)
        bsdf.inputs["Roughness"].default_value = 0.92
    ground.data.materials.append(gmat)

    # Strong raking lunar sunlight + cool space fill + interior purple glow
    sun_data = bpy.data.lights.new("Sun", type="SUN")
    sun_data.energy = 4.5
    sun_data.color = (1.0, 0.98, 0.95)
    sun_obj = bpy.data.objects.new("Sun", sun_data)
    scene.collection.objects.link(sun_obj)
    sun_obj.rotation_euler = Euler((math.radians(52), math.radians(15), math.radians(-38)), "XYZ")

    fill_data = bpy.data.lights.new("Fill", type="AREA")
    fill_data.energy = 28.0
    fill_data.size = 5.0
    fill_data.color = (0.68, 0.78, 1.0)
    fill_obj = bpy.data.objects.new("Fill", fill_data)
    scene.collection.objects.link(fill_obj)
    fill_obj.location = Vector((-4.5, -3.5, 4.0))
    fill_obj.rotation_euler = (Vector((0, 0, target_z)) - fill_obj.location).to_track_quat("-Z", "Y").to_euler()

    core_light_data = bpy.data.lights.new("DomeGlow", type="POINT")
    core_light_data.energy = 14.0
    core_light_data.color = (0.68, 0.28, 1.0)
    core_light_data.shadow_soft_size = 0.35
    core_light_obj = bpy.data.objects.new("DomeGlow", core_light_data)
    scene.collection.objects.link(core_light_obj)
    core_light_obj.location = Vector((0.0, 0.0, target_z + 0.25))

    # World background: deep lunar black sky with slight ambient bounce
    world = bpy.data.worlds.new("LunarWorld")
    scene.world = world
    world.use_nodes = True
    bg = world.node_tree.nodes.get("Background")
    if bg:
        bg.inputs["Color"].default_value = (0.04, 0.045, 0.06, 1.0)
        bg.inputs["Strength"].default_value = 0.6

    # Camera matching reference 3/4 high angle looking from -Y (front)
    cam_data = bpy.data.cameras.new("PreviewCam")
    cam_data.lens = 48.0
    cam_obj = bpy.data.objects.new("PreviewCam", cam_data)
    scene.collection.objects.link(cam_obj)
    cam_obj.location = Vector((cam_dist * 0.14, -cam_dist, cam_height))
    cam_obj.rotation_euler = (Vector((0.0, 0.0, target_z)) - cam_obj.location).to_track_quat("-Z", "Y").to_euler()
    scene.camera = cam_obj

    # Use Cycles CPU with fast denoising (100% reliable headless in Blender 5.0 without OpenGL context!)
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
    print(f"[LUNAR_HUB] Rendered preview: {out_png}")


def main():
    clear_scene()
    print("[LUNAR_HUB] Generating 512x512 procedural PBR textures...")
    tex_paths = generate_pbr_textures()

    # 1. Build & Export Full Command Base Hub (Solstice Biosphere)
    clear_scene()
    mats_core = create_materials(tex_paths)
    build_core_biosphere_geodesic(mats_core)
    export_model(
        os.path.join(MODELS_DIR, "core_biosphere_geodesic.blend"),
        os.path.join(MODELS_DIR, "core_biosphere_geodesic.glb"),
    )
    if RENDER_PREVIEWS:
        render_lunar_preview(os.path.join(PREVIEW_DIR, "core_biosphere_geodesic.png"), cam_dist=5.2, cam_height=3.45, target_z=0.42)

    # 2. Build & Export Simpler Non-Base Auxiliary Hub
    clear_scene()
    mats_hub = create_materials(tex_paths)
    build_hub_outpost_geodesic(mats_hub)
    export_model(
        os.path.join(MODELS_DIR, "hub_outpost_geodesic.blend"),
        os.path.join(MODELS_DIR, "hub_outpost_geodesic.glb"),
    )
    if RENDER_PREVIEWS:
        render_lunar_preview(os.path.join(PREVIEW_DIR, "hub_outpost_geodesic.png"), cam_dist=3.3, cam_height=2.35, target_z=0.35)

    print("[LUNAR_HUB] All models built successfully!")


if __name__ == "__main__":
    main()
