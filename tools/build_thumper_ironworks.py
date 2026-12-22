"""
Hub 2 (Vulcan Ironworks) Hero Seismic Thumper Package:
  assets/models/thumper_ironworks.{blend,glb}
    - Mesh: dark gunmetal beveled octagonal anchor plinth with 4 articulated hydraulic stabilizer claws,
            3-ring glowing plasma waist manifold, central clear-glass plasma containment core with internal arcs,
            4 heavy chamfered armored gantry pillars with hazard plates, inner plasma tubes & curved power cables,
            and a faceted 4-pronged angular emitter crown with top plasma lightning arcs.
    - AnimPiston: heavy dark-steel seismic impact rammer anvil + hydraulic shaft inside the central core.

Run via:
  "C:\Program Files\Blender Foundation\Blender 5.0\blender.exe" --background --python tools/build_thumper_ironworks.py -- --render-previews
"""

import math
import os
import sys
import bpy
from mathutils import Vector, Euler

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from ll_blender_kit import (
    PartBuilder, PREVIEW_DIR, clear_scene,
    create_ironworks_materials, export_glb_and_blend, render_closeup_preview,
)

ARGV = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
RENDER_PREVIEWS = "--render-previews" in ARGV


def _make_root(name: str):
    r = bpy.data.objects.new(name, None)
    bpy.context.scene.collection.objects.link(r)
    return r


def _add_hazard_plate(pb: PartBuilder, pos: Vector, size: Vector, xf, stripes: int = 3):
    """Adds a subtle metallic team-accent / dark-steel hazard stripe plate."""
    pb.add_box("mat_accent_team", pos, size, xf=xf, bevel=0.002)
    step = size.y / max(stripes, 1)
    for i in range(stripes):
        sy = -0.5 * size.y + (i + 0.5) * step
        pb.add_box(
            "mat_dark_steel",
            Vector((pos.x + size.x * 0.35, pos.y + sy, pos.z)),
            Vector((size.x * 0.6, step * 0.44, size.z * 1.04)),
            xf=xf,
        )


def _ensure_extra_mats(mats: dict) -> dict:
    if "mat_dome_frame" not in mats:
        m = bpy.data.materials.new("mat_dome_frame")
        m.use_nodes = True
        bsdf = m.node_tree.nodes.get("Principled BSDF")
        if bsdf:
            bsdf.inputs["Base Color"].default_value = (0.34, 0.36, 0.40, 1.0)
            bsdf.inputs["Metallic"].default_value = 0.85
            bsdf.inputs["Roughness"].default_value = 0.28
        mats["mat_dome_frame"] = m
    if "mat_dome_glass" not in mats:
        m = bpy.data.materials.new("mat_dome_glass")
        m.use_nodes = True
        bsdf = m.node_tree.nodes.get("Principled BSDF")
        if bsdf:
            bsdf.inputs["Base Color"].default_value = (0.72, 0.65, 0.95, 1.0)
            bsdf.inputs["Roughness"].default_value = 0.08
            bsdf.inputs["Alpha"].default_value = 0.28
        mats["mat_dome_glass"] = m
    return mats


def build_thumper_ironworks(mats: dict):
    mats = _ensure_extra_mats(mats)
    root = _make_root("ThumperIronworksRoot")
    pb = PartBuilder("Mesh", mats)

    # =========================================================================
    # 1. HEAVY OCTAGONAL BEVELED ANCHOR PLINTH (z = -0.50 .. -0.22)
    # =========================================================================
    # Deep foundation skirt for crater-slope seating
    pb.add_cylinder("mat_dark_steel", Vector((0, 0, -0.485)), 0.43, 0.41, 0.11, segs=8,
                    rot=Euler((0, 0, math.pi / 8.0), "XYZ"))
    # Main beveled octagonal stealth armor plinth
    pb.add_cylinder("mat_citadel_armor", Vector((0, 0, -0.375)), 0.44, 0.41, 0.13, segs=8,
                    rot=Euler((0, 0, math.pi / 8.0), "XYZ"), uv_scale=0.85)
    # Stepped upper collar deck
    pb.add_cylinder("mat_citadel_armor", Vector((0, 0, -0.285)), 0.36, 0.33, 0.065, segs=8,
                    rot=Euler((0, 0, math.pi / 8.0), "XYZ"), uv_scale=0.85)
    pb.add_frustum_ring("mat_dark_steel", -0.265, -0.235, 0.24, 0.325, 0.24, 0.315, segs=16)

    # 4 cardinal base access stairs, cooling louvers & hazard plates
    for k in range(4):
        ang = k * (math.pi * 0.5)
        xf = Euler((0, 0, ang), "XYZ").to_matrix().to_4x4()
        # Stepped access louver block on cardinal face
        pb.add_box("mat_dark_steel", Vector((0.405, 0.0, -0.405)), Vector((0.085, 0.115, 0.11)), xf=xf, bevel=0.006)
        for sz in (-0.435, -0.405, -0.375):
            pb.add_box("mat_citadel_armor", Vector((0.445, 0.0, sz)), Vector((0.024, 0.082, 0.016)), xf=xf)
        # Recessed vent ribs on upper plinth deck
        for vy in (-0.09, 0.09):
            pb.add_box("mat_dark_steel", Vector((0.335, vy, -0.305)), Vector((0.065, 0.058, 0.042)), xf=xf, bevel=0.004)
        _add_hazard_plate(pb, Vector((0.375, 0.0, -0.325)), Vector((0.014, 0.11, 0.036)), xf=xf, stripes=3)

    # 4 heavy articulated hydraulic stabilizer claws on diagonal corners (45, 135, 225, 315 deg)
    for k in range(4):
        ang = k * (math.pi * 0.5) + math.pi * 0.25
        xf = Euler((0, 0, ang), "XYZ").to_matrix().to_4x4()
        # Armored hydraulic socket housing on plinth corner
        pb.add_box("mat_citadel_armor", Vector((0.385, 0.0, -0.355)), Vector((0.105, 0.135, 0.11)), xf=xf, bevel=0.008)
        # Twin telescoping hydraulic actuator pistons
        for py in (-0.036, 0.036):
            pb.add_strut("mat_dark_steel", Vector((0.39, py, -0.345)), Vector((0.505, py, -0.375)), 0.020, 0.018, segs=10, xf=xf)
            pb.add_strut("mat_dome_frame", Vector((0.46, py, -0.363)), Vector((0.545, py, -0.385)), 0.013, 0.013, segs=10, xf=xf)
        # Heavy hinged knee block
        pb.add_box("mat_citadel_armor", Vector((0.555, 0.0, -0.395)), Vector((0.095, 0.098, 0.088)), xf=xf, bevel=0.008)
        pb.add_cylinder("mat_dark_steel", Vector((0.555, 0.0, -0.395)), 0.024, 0.024, 0.118, segs=10,
                        rot=Euler((math.pi * 0.5, 0, 0), "XYZ"), xf=xf)
        # Angled lower stabilizer leg gripping down into lunar regolith
        pb.add_box("mat_citadel_armor", Vector((0.615, 0.0, -0.465)), Vector((0.125, 0.072, 0.068)),
                   rot=Euler((0, math.radians(48), 0), "XYZ"), xf=xf, bevel=0.006)
        pb.add_box("mat_dark_steel", Vector((0.645, 0.0, -0.515)), Vector((0.085, 0.096, 0.048)), xf=xf, bevel=0.006)
        # Twin gripping claw toes extending to z = -0.55 for crater seating
        for ty in (-0.034, 0.034):
            pb.add_box("mat_citadel_armor", Vector((0.688, ty, -0.532)), Vector((0.068, 0.026, 0.036)), xf=xf, bevel=0.004)

    # =========================================================================
    # 2. 3-RING GLOWING PLASMA WAIST MANIFOLD (z = -0.23 .. -0.06)
    # =========================================================================
    pb.add_cylinder("mat_dark_steel", Vector((0, 0, -0.145)), 0.245, 0.245, 0.18, segs=24)
    for wz in (-0.200, -0.148, -0.096):
        pb.add_torus("mat_3_emissive", Vector((0, 0, wz)), 0.268, 0.017, major_segs=32, minor_segs=8)
    # 4 heavy armored waist manifold clamps on diagonal axes
    for k in range(4):
        ang = k * (math.pi * 0.5) + math.pi * 0.25
        xf = Euler((0, 0, ang), "XYZ").to_matrix().to_4x4()
        pb.add_box("mat_citadel_armor", Vector((0.275, 0.0, -0.148)), Vector((0.068, 0.078, 0.175)), xf=xf, bevel=0.008)
        pb.add_box("mat_dark_steel", Vector((0.305, 0.0, -0.148)), Vector((0.024, 0.046, 0.145)), xf=xf, bevel=0.004)
        pb.add_box("mat_accent_team", Vector((0.316, 0.0, -0.148)), Vector((0.010, 0.024, 0.095)), xf=xf)

    # =========================================================================
    # 3. CENTRAL PLASMA CONTAINMENT CORE & 4-PILLAR ARMORED GANTRY (z = -0.06 .. +0.34)
    # =========================================================================
    # Lower & upper containment collars
    pb.add_frustum_ring("mat_dark_steel", -0.075, -0.045, 0.16, 0.255, 0.16, 0.245, segs=24)
    pb.add_frustum_ring("mat_dark_steel", 0.235, 0.265, 0.16, 0.245, 0.16, 0.255, segs=24)
    # Central glowing plasma column + internal jagged energy arcs
    pb.add_cylinder("mat_3_emissive", Vector((0, 0, 0.095)), 0.075, 0.075, 0.28, segs=18)
    for k in range(4):
        ang = k * (math.pi * 0.5) + math.pi * 0.25
        xf = Euler((0, 0, ang), "XYZ").to_matrix().to_4x4()
        p0 = Vector((0.075, 0.0, -0.02))
        p1 = Vector((0.125, 0.028, 0.06))
        p2 = Vector((0.095, -0.025, 0.15))
        p3 = Vector((0.075, 0.0, 0.22))
        pb.add_strut("mat_3_emissive", p0, p1, 0.011, 0.009, segs=6, xf=xf)
        pb.add_strut("mat_3_emissive", p1, p2, 0.009, 0.010, segs=6, xf=xf)
        pb.add_strut("mat_3_emissive", p2, p3, 0.010, 0.009, segs=6, xf=xf)
    # Clear glossy containment glass cylinder around the plasma core
    pb.add_cylinder("mat_dome_glass", Vector((0, 0, 0.095)), 0.172, 0.172, 0.285, segs=24)

    # 4 heavy chamfered armored gantry pillars on cardinal axes (0, 90, 180, 270 deg)
    for k in range(4):
        ang = k * (math.pi * 0.5)
        xf = Euler((0, 0, ang), "XYZ").to_matrix().to_4x4()
        # Lower pillar foot gripping the octagonal plinth
        pb.add_box("mat_citadel_armor", Vector((0.315, 0.0, -0.235)), Vector((0.115, 0.105, 0.13)), xf=xf, bevel=0.008)
        # Vertical main armored gantry column
        pb.add_box("mat_citadel_armor", Vector((0.325, 0.0, 0.055)), Vector((0.098, 0.092, 0.46)), xf=xf, bevel=0.009, segments=2)
        # Outer chamfered spine rib + hazard stripe plate
        pb.add_box("mat_dark_steel", Vector((0.372, 0.0, 0.055)), Vector((0.026, 0.052, 0.36)), xf=xf, bevel=0.004)
        _add_hazard_plate(pb, Vector((0.384, 0.0, -0.015)), Vector((0.010, 0.044, 0.12)), xf=xf, stripes=4)
        # Upper angled shoulder elbow arching inward toward the crown deck
        pb.add_box("mat_citadel_armor", Vector((0.265, 0.0, 0.315)), Vector((0.145, 0.092, 0.088)),
                   rot=Euler((0, math.radians(-32), 0), "XYZ"), xf=xf, bevel=0.008)
        # Inner glowing vertical plasma stabilizer conduit tucked inside each gantry pillar
        pb.add_cylinder("mat_3_emissive", Vector((0.245, 0.0, 0.085)), 0.016, 0.016, 0.25, segs=10, xf=xf)
        pb.add_box("mat_dark_steel", Vector((0.245, 0.0, 0.215)), Vector((0.046, 0.046, 0.036)), xf=xf, bevel=0.004)
        pb.add_box("mat_dark_steel", Vector((0.245, 0.0, -0.045)), Vector((0.046, 0.046, 0.036)), xf=xf, bevel=0.004)

    # Octagonal upper gantry ring frame joining all 4 pillars (z = 0.28..0.35)
    pb.add_frustum_ring("mat_citadel_armor", 0.275, 0.345, 0.165, 0.265, 0.165, 0.255, segs=8,
                        xf=Euler((0, 0, math.pi / 8.0), "XYZ").to_matrix().to_4x4())
    # 4 curved power cables looping between the upper gantry deck and the core shoulder
    for k in range(4):
        ang = k * (math.pi * 0.5) + math.pi * 0.25
        xf = Euler((0, 0, ang), "XYZ").to_matrix().to_4x4()
        c0 = Vector((0.245, -0.075, 0.295))
        c1 = Vector((0.275, 0.0, 0.215))
        c2 = Vector((0.245, 0.075, 0.295))
        pb.add_strut("mat_dark_steel", c0, c1, 0.013, 0.013, segs=8, xf=xf)
        pb.add_strut("mat_dark_steel", c1, c2, 0.013, 0.013, segs=8, xf=xf)

    # =========================================================================
    # 4. ANGULAR 4-PRONGED EMITTER CROWN & TOP PLASMA ARCS (z = +0.34 .. +0.72)
    # =========================================================================
    # 8 diagonal hydraulic struts supporting the emitter crown
    for k in range(8):
        ang = k * (math.pi * 0.25) + math.pi * 0.125
        xf = Euler((0, 0, ang), "XYZ").to_matrix().to_4x4()
        pb.add_strut("mat_dome_frame", Vector((0.215, 0.0, 0.335)), Vector((0.165, 0.0, 0.425)), 0.014, 0.012, segs=8, xf=xf)

    # Faceted octagonal emitter crown housing
    pb.add_cylinder("mat_citadel_armor", Vector((0, 0, 0.455)), 0.205, 0.245, 0.085, segs=8,
                    rot=Euler((0, 0, math.pi / 8.0), "XYZ"), uv_scale=0.85)
    pb.add_cylinder("mat_citadel_armor", Vector((0, 0, 0.535)), 0.245, 0.185, 0.078, segs=8,
                    rot=Euler((0, 0, math.pi / 8.0), "XYZ"), uv_scale=0.85)
    pb.add_cylinder("mat_dark_steel", Vector((0, 0, 0.578)), 0.135, 0.125, 0.026, segs=16)
    # Glowing central emitter aperture
    pb.add_cylinder("mat_3_emissive", Vector((0, 0, 0.594)), 0.095, 0.082, 0.018, segs=16)

    # 4 heavy sloped beveled emitter prongs focusing the top seismic plasma arc
    for k in range(4):
        ang = k * (math.pi * 0.5) + math.pi * 0.25
        xf = Euler((0, 0, ang), "XYZ").to_matrix().to_4x4()
        # Lower prong armored housing
        pb.add_box("mat_citadel_armor", Vector((0.185, 0.0, 0.545)), Vector((0.088, 0.076, 0.135)),
                   rot=Euler((0, math.radians(-12), 0), "XYZ"), xf=xf, bevel=0.007)
        # Upper inward-tapered emitter prong blade
        pb.add_box("mat_citadel_armor", Vector((0.145, 0.0, 0.655)), Vector((0.068, 0.058, 0.135)),
                   rot=Euler((0, math.radians(-24), 0), "XYZ"), xf=xf, bevel=0.006)
        # Inward-facing glowing plasma focus strip on each prong
        pb.add_box("mat_3_emissive", Vector((0.112, 0.0, 0.655)), Vector((0.016, 0.026, 0.105)),
                   rot=Euler((0, math.radians(-24), 0), "XYZ"), xf=xf)
        # Jagged plasma lightning arcs bridging from prong tips into central apex
        p0 = Vector((0.108, 0.0, 0.695))
        p1 = Vector((0.058, 0.022, 0.682))
        p2 = Vector((0.0, 0.0, 0.665))
        pb.add_strut("mat_3_emissive", p0, p1, 0.009, 0.008, segs=6, xf=xf)
        pb.add_strut("mat_3_emissive", p1, p2, 0.008, 0.009, segs=6, xf=xf)

    # Bright central apex plasma spark knot
    pb.add_dome("mat_3_emissive", Vector((0, 0, 0.655)), 0.028, 1.0, segs=10, rings=5)

    pb.build_object(parent=root)

    # =========================================================================
    # 5. HEAVY SEISMIC IMPACT RAMMER ANVIL FOOT (AnimPiston, strokes +-0.14 along Z -> Godot Y)
    # =========================================================================
    pb_p = PartBuilder("AnimPiston", mats)
    pb_p.add_cylinder("mat_dark_steel", Vector((0, 0, -0.26)), 0.135, 0.125, 0.34, segs=16)
    pb_p.add_cylinder("mat_citadel_armor", Vector((0, 0, -0.465)), 0.245, 0.235, 0.125, segs=8,
                      rot=Euler((0, 0, math.pi / 8.0), "XYZ"), uv_scale=0.85)
    pb_p.add_cylinder("mat_3_emissive", Vector((0, 0, -0.532)), 0.145, 0.130, 0.018, segs=16)
    pb_p.build_object(parent=root, location=Vector((0.0, 0.0, 0.0)))

    return root


def _build_preview_lifted(mats: dict):
    r = build_thumper_ironworks(mats)
    r.location = Vector((0.0, 0.0, 0.50))
    return r


def main():
    clear_scene()
    mats = create_ironworks_materials()
    build_thumper_ironworks(mats)
    export_glb_and_blend("thumper_ironworks")
    if RENDER_PREVIEWS:
        out_png = os.path.join(PREVIEW_DIR, "thumper_ironworks_preview.png")
        render_closeup_preview(
            "thumper_ironworks", _build_preview_lifted, True, out_png,
            cam_loc=Vector((1.75, -2.05, 1.45)), target=Vector((0.0, 0.0, 0.56)),
            res_x=640, res_y=640, samples=24,
        )


if __name__ == "__main__":
    main()
