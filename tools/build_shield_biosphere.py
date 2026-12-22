"""
Hub 1 (Solstice Biosphere) Hero Shield Generator Package:
  1. assets/models/shield_biosphere.{blend,glb}       (Central projector pad + rotating spire)
  2. assets/models/shield_coil_biosphere.{blend,glb}  (Perimeter Emitter Coil Tower, faces -Y -> Godot +Z)
  3. assets/models/shield_geodesic_dome.{blend,glb}   (Unit-radius R=1.0 barycentric icosphere dome)

Run via:
  "C:\Program Files\Blender Foundation\Blender 5.0\blender.exe" --background --python tools/build_shield_biosphere.py -- --render-previews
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

ARGV = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
RENDER_PREVIEWS = "--render-previews" in ARGV


def _make_root(name: str):
    r = bpy.data.objects.new(name, None)
    bpy.context.scene.collection.objects.link(r)
    return r


# =============================================================================
# 1. CENTRAL HERO SHIELD GENERATOR PAD + ROTATING EMITTER SPIRE
# =============================================================================

def build_shield_generator_biosphere(mats: dict):
    root = _make_root("ShieldBiosphereRoot")
    pb_b = PartBuilder("Mesh", mats)
    # Bold circular foundation ring matching concept art (6 legs, stepped front conduit block)
    add_biosphere_base(pb_b, radius=1.00, top_z=0.34, legs=6, has_conduit=True)

    # Recessed stepped projector well + 6 radial brushed-steel busbars feeding center
    pb_b.add_cylinder("mat_dark_steel", Vector((0, 0, 0.355)), 0.48, 0.40, 0.17, segs=32)
    pb_b.add_frustum_ring("mat_dome_frame", 0.42, 0.455, 0.28, 0.39, 0.28, 0.38, segs=28)
    pb_b.add_cylinder("mat_3_emissive", Vector((0, 0, 0.445)), 0.26, 0.26, 0.045, segs=28)
    pb_b.add_torus("mat_3_emissive", Vector((0, 0, 0.345)), 0.56, 0.014, major_segs=32, minor_segs=6)
    for k in range(6):
        bxf = Euler((0, 0, k * (math.pi / 3.0)), "XYZ").to_matrix().to_4x4()
        pb_b.add_box("mat_dome_frame", Vector((0.55, 0, 0.335)), Vector((0.32, 0.048, 0.036)), xf=bxf, bevel=0.005)
        pb_b.add_box("mat_dark_steel", Vector((0.70, 0, 0.345)), Vector((0.08, 0.10, 0.05)), xf=bxf, bevel=0.006)

    # 3 compact gold Kapton MLI capacitor pods tucked cleanly around the inner projector well
    for k in range(3):
        ang = k * (2.0 * math.pi / 3.0) + math.pi / 6.0
        xf = Euler((0, 0, ang), "XYZ").to_matrix().to_4x4()
        pb_b.add_cylinder("mat_gold_foil", Vector((0.58, 0.0, 0.44)), 0.125, 0.125, 0.22, segs=20, xf=xf)
        for cz in (0.35, 0.53):
            pb_b.add_frustum_ring("mat_dark_steel", cz - 0.016, cz + 0.016, 0.10, 0.145, 0.10, 0.145, segs=20, xf=xf)
        pb_b.add_cylinder("mat_hull_titanium", Vector((0.58, 0.0, 0.565)), 0.132, 0.095, 0.065, segs=20, xf=xf)
        pb_b.add_strut("mat_dome_frame", Vector((0.50, 0, 0.52)), Vector((0.38, 0, 0.44)), 0.020, 0.016, segs=8, xf=xf)

    # 6 sleek low-profile field-focusing collar posts around inner rim (reads richly when EMP-disabled)
    for k in range(6):
        ang = k * (math.pi / 3.0)
        xf = Euler((0, 0, ang), "XYZ").to_matrix().to_4x4()
        pb_b.add_box("mat_dark_steel", Vector((0.76, 0, 0.41)), Vector((0.14, 0.13, 0.16)), xf=xf, bevel=0.012, segments=2)
        pb_b.add_box("mat_hull_titanium", Vector((0.73, 0, 0.51)), Vector((0.12, 0.10, 0.10)),
                     xf=xf, rot=Euler((0, math.radians(-22), 0), "XYZ"), bevel=0.010)
        pb_b.add_box("mat_accent_team", Vector((0.81, 0, 0.43)), Vector((0.028, 0.08, 0.10)), xf=xf)
        pb_b.add_box("mat_3_emissive", Vector((0.68, 0, 0.53)), Vector((0.032, 0.055, 0.055)),
                     xf=xf, rot=Euler((0, math.radians(-22), 0), "XYZ"))

    pb_b.build_object(parent=root)

    # Rotating central plasma projector core + frosted-glass shell + 3 emitter fins + apex spire
    pb_s = PartBuilder("AnimSpinner", mats)
    pb_s.add_dome("mat_3_emissive", Vector((0, 0, 0.0)), 0.15, 1.0, segs=18, rings=8, lat_min=-math.pi * 0.5, lat_max=math.pi * 0.5)
    pb_s.add_dome("mat_dome_glass", Vector((0, 0, 0.0)), 0.23, 1.0, segs=22, rings=10, lat_min=-math.pi * 0.5, lat_max=math.pi * 0.5)
    pb_s.add_torus("mat_dome_frame", Vector((0, 0, 0.0)), 0.34, 0.030, major_segs=28, minor_segs=8)
    pb_s.add_torus("mat_3_emissive", Vector((0, 0, 0.0)), 0.30, 0.016, major_segs=28, minor_segs=6,
                   rot=Euler((math.radians(52), 0, 0), "XYZ"))
    for k in range(3):
        ang = k * (2.0 * math.pi / 3.0)
        xf = Euler((0, 0, ang), "XYZ").to_matrix().to_4x4()
        pb_s.add_tapered_prism(
            "mat_hull_titanium",
            Vector((0.26, 0, -0.14)), Vector((0.36, 0, -0.10)), 0.075, 0.055,
            Vector((0.18, 0, 0.30)), Vector((0.24, 0, 0.28)), 0.055, 0.040,
            Vector((0, 1, 0)), xf=xf, bevel=0.008, segments=2,
        )
        pb_s.add_box("mat_dome_frame", Vector((0.32, 0, 0.08)), Vector((0.04, 0.05, 0.26)),
                     xf=xf, rot=Euler((0, math.radians(-16), 0), "XYZ"), bevel=0.005)
        pb_s.add_cylinder("mat_3_emissive", Vector((0.20, 0, 0.33)), 0.035, 0.025, 0.06, segs=10, xf=xf)

    # Slender apex transmitter spire with luminous orb tip (echoing concept art apex node)
    pb_s.add_cylinder("mat_dark_steel", Vector((0, 0, 0.30)), 0.11, 0.06, 0.12, segs=16)
    pb_s.add_strut("mat_dome_frame", Vector((0, 0, 0.34)), Vector((0, 0, 0.96)), 0.026, 0.012, segs=10)
    pb_s.add_torus("mat_dome_frame", Vector((0, 0, 0.62)), 0.095, 0.014, major_segs=18, minor_segs=6)
    pb_s.add_dome("mat_3_emissive", Vector((0, 0, 0.98)), 0.058, 1.0, segs=14, rings=6, lat_min=-math.pi * 0.5, lat_max=math.pi * 0.5)

    pb_s.build_object(parent=root, location=Vector((0.0, 0.0, 0.64)))
    return root


# =============================================================================
# 2. PERIMETER EMITTER COIL TOWER (Faces -Y -> Godot +Z inward toward dome!)
# =============================================================================

def build_shield_coil_biosphere(mats: dict):
    root = _make_root("ShieldCoilBiosphereRoot")
    pb = PartBuilder("Mesh", mats)

    # 1. Deeply buried dark-steel anchored lunar mounting foot (z=-0.24..0.08) + 4 anchor claws
    pb.add_cylinder("mat_dark_steel", Vector((0, 0, -0.08)), 0.36, 0.32, 0.32, segs=24)
    pb.add_frustum_ring("mat_hull_titanium", 0.04, 0.11, 0.22, 0.33, 0.22, 0.30, segs=24)
    for k in range(4):
        ang = k * (math.pi * 0.5) + math.pi * 0.25
        xf = Euler((0, 0, ang), "XYZ").to_matrix().to_4x4()
        pb.add_box("mat_dark_steel", Vector((0.33, 0, -0.06)), Vector((0.14, 0.12, 0.28)), xf=xf, bevel=0.012, segments=2)
        pb.add_box("mat_dome_frame", Vector((0.36, 0, 0.06)), Vector((0.08, 0.07, 0.05)), xf=xf, bevel=0.005)
        pb.add_cylinder("mat_dark_steel", Vector((0.38, 0, 0.085)), 0.014, 0.014, 0.02, segs=6, xf=xf)

    # 2. Ribbed cylindrical inductor column wrapped in 7 stacked glowing energy coil rings
    pb.add_cylinder("mat_dark_steel", Vector((0, 0, 0.44)), 0.185, 0.185, 0.72, segs=20)
    for i in range(7):
        cz = 0.17 + i * 0.095
        pb.add_torus("mat_3_emissive", Vector((0, 0, cz)), 0.225, 0.024, major_segs=24, minor_segs=8)
        pb.add_frustum_ring("mat_dark_steel", cz + 0.028, cz + 0.064, 0.17, 0.258, 0.17, 0.258, segs=24)
    # 3 vertical brushed-steel busbar ribs bracing the coil stack
    for k in range(3):
        ang = k * (2.0 * math.pi / 3.0) + math.pi * 0.5  # back & two front-sides, clear of -Y arch
        xf = Euler((0, 0, ang), "XYZ").to_matrix().to_4x4()
        pb.add_box("mat_dome_frame", Vector((0.258, 0, 0.46)), Vector((0.036, 0.044, 0.70)), xf=xf, bevel=0.005)
        pb.add_box("mat_accent_team", Vector((0.278, 0, 0.46)), Vector((0.014, 0.022, 0.54)), xf=xf)

    # 3. Domed dark-steel + titanium top cap + brushed insulator neck
    pb.add_cylinder("mat_dark_steel", Vector((0, 0, 0.85)), 0.26, 0.23, 0.10, segs=24)
    pb.add_cylinder("mat_hull_titanium", Vector((0, 0, 0.92)), 0.23, 0.17, 0.07, segs=24)
    pb.add_cylinder("mat_dome_frame", Vector((0, 0, 0.98)), 0.11, 0.09, 0.08, segs=18)

    # 4. Inward-curving glowing plasma feed conduit arching toward -Y (Godot +Z into dome rim!)
    arch_pts = [
        Vector((0.0, 0.0, 1.00)),
        Vector((0.0, -0.09, 1.08)),
        Vector((0.0, -0.22, 1.09)),
        Vector((0.0, -0.34, 1.01)),
        Vector((0.0, -0.44, 0.86)),
    ]
    for i in range(len(arch_pts) - 1):
        pb.add_strut("mat_3_emissive", arch_pts[i], arch_pts[i + 1], 0.036, 0.032, segs=12)
        if i == 1 or i == 2:
            pb.add_dome("mat_dome_frame", arch_pts[i], 0.046, 1.0, segs=12, rings=5, lat_min=-math.pi * 0.5, lat_max=math.pi * 0.5)
    # Feed nozzle collar aimed straight inward at the shield dome wall
    pb.add_cylinder("mat_dark_steel", arch_pts[-1], 0.056, 0.048, 0.08, segs=14,
                    rot=Euler((math.radians(52), 0, 0), "XYZ"))
    pb.add_cylinder("mat_3_emissive", arch_pts[-1] + Vector((0, -0.035, -0.03)), 0.036, 0.030, 0.03, segs=12,
                    rot=Euler((math.radians(52), 0, 0), "XYZ"))

    pb.build_object(parent=root)
    return root


# =============================================================================
# 3. UNIT-RADIUS GEODESIC TRIANGULATED DOME (Exact Barycentric UVs per Triangle)
# =============================================================================

def build_shield_geodesic_dome(mats: dict):
    root = _make_root("ShieldGeodesicDomeRoot")
    bm = bmesh.new()
    bmesh.ops.create_icosphere(bm, subdivisions=3, radius=1.0)
    # Bisect flush at z = -0.18, KEEPING the upper hemisphere (z >= -0.18)!
    geom = list(bm.verts) + list(bm.edges) + list(bm.faces)
    bmesh.ops.bisect_plane(
        bm, geom=geom, plane_co=Vector((0, 0, -0.18)), plane_no=Vector((0, 0, 1)),
        clear_inner=True, clear_outer=False,
    )
    bmesh.ops.triangulate(bm, faces=list(bm.faces))
    bm.faces.ensure_lookup_table()

    # Deterministic sequential panel IDs for all valid triangular faces
    tri_faces = [f for f in bm.faces if f.is_valid and len(f.verts) == 3]
    if len(tri_faces) > 256:
        raise RuntimeError(f"Expected <= 256 geodesic dome panels, got {len(tri_faces)}")
    face_to_id = {f: idx for idx, f in enumerate(tri_faces)}

    panel_entries = []
    # Build a fresh bmesh with SPLIT vertices per triangle for crisp barycentric UVMap + panel-id UVMap2
    bm_out = bmesh.new()
    uv_layer = bm_out.loops.layers.uv.new("UVMap")
    uv2_layer = bm_out.loops.layers.uv.new("UVMap2")
    bary_uvs = ((1.0, 0.0), (0.0, 1.0), (0.0, 0.0))

    for pid, f in enumerate(tri_faces):
        # Compute exact edge-adjacent neighbor IDs (padded with -1)
        nbs = []
        for e in f.edges:
            found_nb = -1
            for lf in e.link_faces:
                if lf != f and lf in face_to_id:
                    found_nb = face_to_id[lf]
                    break
            nbs.append(found_nb)
        while len(nbs) < 3:
            nbs.append(-1)
        nbs = nbs[:3]
        is_base_rim = any(v.co.z <= -0.12 for v in f.verts) or (-1 in nbs)

        # Convert Blender Z-up (bx, by, bz) -> Godot Y-up (bx, bz, -by) matching glTF export_yup=True
        g_verts = [Vector((v.co.x, v.co.z, -v.co.y)) for v in f.verts]
        g_center = (g_verts[0] + g_verts[1] + g_verts[2]) / 3.0
        panel_entries.append((g_verts[0], g_verts[1], g_verts[2], g_center, nbs, is_base_rim))

        vs = [bm_out.verts.new(v.co.copy()) for v in f.verts]
        nf = bm_out.faces.new(vs)
        nf.smooth = False  # Flat facet normals give crisp triangular glass specular glint!
        u2 = (float(pid) + 0.5) / 256.0
        for loop, uv in zip(nf.loops, bary_uvs):
            loop[uv_layer].uv = uv
            loop[uv2_layer].uv = (u2, 0.5)
    bm.free()

    # Export matching deterministic C++20 topology header for gdext/sim/
    header_path = os.path.normpath(os.path.join(
        os.path.dirname(os.path.abspath(__file__)), "..", "gdext", "sim", "ShieldDomePanels.h"
    ))
    os.makedirs(os.path.dirname(header_path), exist_ok=True)
    lines = [
        "#pragma once",
        "// Auto-generated by tools/build_shield_biosphere.py (build_shield_geodesic_dome).",
        "// Coordinates converted from Blender Z-up to Godot Y-up (bx, bz, -by).",
        "#include <cstdint>",
        "",
        "namespace ll {",
        "",
        f"constexpr int SHIELD_PANEL_COUNT = {len(panel_entries)};",
        "constexpr int SHIELD_PANEL_MAX_HP = 3;",
        "constexpr int SHIELD_PANEL_REGEN_TURNS = 3;",
        "",
        "struct ShieldPanelTopo {",
        "    float v0[3];",
        "    float v1[3];",
        "    float v2[3];",
        "    float center[3];",
        "    int16_t neighbors[3];",
        "    bool isBaseRim;",
        "};",
        "",
        "inline constexpr ShieldPanelTopo SHIELD_DOME_PANELS[SHIELD_PANEL_COUNT] = {",
    ]
    for v0, v1, v2, ctr, nbs, rim in panel_entries:
        def _fmt3(v):
            return f"{{{v.x:.6f}f, {v.y:.6f}f, {v.z:.6f}f}}"
        lines.append(
            f"    {{{_fmt3(v0)}, {_fmt3(v1)}, {_fmt3(v2)}, {_fmt3(ctr)}, {{{nbs[0]}, {nbs[1]}, {nbs[2]}}}, {'true' if rim else 'false'}}},"
        )
    lines.append("};")
    lines.append("")
    lines.append("} // namespace ll")
    lines.append("")
    with open(header_path, "w", encoding="utf-8", newline="\n") as hf:
        hf.write("\n".join(lines))
    print(f"[SHIELD_V2] Wrote {header_path} ({len(panel_entries)} panels)")

    bmesh.ops.recalc_face_normals(bm_out, faces=list(bm_out.faces))
    zs = [v.co.z for v in bm_out.verts]
    mesh = bpy.data.meshes.new("ShieldDome")
    bm_out.to_mesh(mesh)
    bm_out.free()
    mesh.materials.append(mats["mat_dome_glass"])
    print(f"[SHIELD_V2] Built ShieldDome   tris={len(mesh.polygons):6d} z_range=[{min(zs):.3f}, {max(zs):.3f}]")
    obj = bpy.data.objects.new("ShieldDome", mesh)
    bpy.context.scene.collection.objects.link(obj)
    obj.parent = root
    return root


def main():
    # 1. Central generator
    clear_scene()
    mats = create_biosphere_materials()
    build_shield_generator_biosphere(mats)
    export_glb_and_blend("shield_biosphere")

    # 2. Perimeter coil tower
    clear_scene()
    mats = create_biosphere_materials()
    build_shield_coil_biosphere(mats)
    export_glb_and_blend("shield_coil_biosphere")

    # 3. Geodesic triangulated energy dome
    clear_scene()
    mats = create_biosphere_materials()
    build_shield_geodesic_dome(mats)
    export_glb_and_blend("shield_geodesic_dome")

    if RENDER_PREVIEWS:
        render_closeup_preview("shield_biosphere_v2", build_shield_generator_biosphere, False,
                               os.path.join(PREVIEW_DIR, "hero_shield_v2_gen.png"),
                               cam_loc=Vector((2.1, -2.85, 2.05)), target=Vector((0.0, 0.0, 0.62)))
        render_closeup_preview("shield_coil_biosphere", build_shield_coil_biosphere, False,
                               os.path.join(PREVIEW_DIR, "hero_shield_v2_coil.png"),
                               cam_loc=Vector((1.25, -1.65, 1.15)), target=Vector((0.0, -0.08, 0.48)))
    print("[SHIELD_V2] All 3 Biosphere shield assets built!")


if __name__ == "__main__":
    main()
