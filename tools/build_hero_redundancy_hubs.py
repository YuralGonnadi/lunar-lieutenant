"""
Hero-Grade Wave 5 — 10E REDUNDANCY HUB CITADELS (Blender 5.0):
  1. assets/models/redundancy_hub_biosphere.{blend,glb}
     - Solstice Biosphere 10E Redundancy Hub Citadel (R ~ 1.78u, ~24k-36k tris)
     - Twin-tier NASA white-titanium bulkhead drum on 4 splayed hydraulic anchor legs,
       3 tall crinkled gold-Kapton pressurized backup capacitor silos, dual ochre-yellow
       catwalk galleries + cantilevered balcony + vertical access ladder, snaking purple
       external power bus conduits, central frosted-glass geodesic backup reactor dome
       with AnimSpinner core, and elevated Connection-Line Cable-Reel Launcher AnimTurret.
  2. assets/models/redundancy_hub_ironworks.{blend,glb}
     - Vulcan Ironworks 10E Redundancy Hub Citadel (R ~ 1.80u, ~20k-32k tris)
     - Starburst octagonal beveled dark-gunmetal fortress plinth ringed by 8 heavy circular
       power-conduit junction sockets, 4 colossal sloped beveled fortress buttress arches
       with louver cooling vents & glowing inner plasma channels, recessed open dual-ring
       fusion backup chamber with 24 shutter ribs & AnimSpinner core, crowned by a heavy
       industrial cable-winch truss Connection-Line tether launcher AnimTurret.

Faithfully built to Concept Sheet 4 (redundancy_hubs_10e_concept_sheet_1798051993900.jpg).

Run via:
  "C:\Program Files\Blender Foundation\Blender 5.0\blender.exe" --background --python tools/build_hero_redundancy_hubs.py -- --render-previews
"""

import math
import os
import sys
import bpy
from mathutils import Vector, Euler, Matrix

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from ll_blender_kit import (
    PartBuilder, PREVIEW_DIR, clear_scene,
    create_biosphere_materials, create_ironworks_materials,
    export_glb_and_blend, render_contact_sheet, render_closeup_preview,
)

ARGV = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
RENDER_PREVIEWS = "--render-previews" in ARGV


def _make_root(name: str):
    r = bpy.data.objects.new(name, None)
    bpy.context.scene.collection.objects.link(r)
    return r


def _add_radiator_bank(pb: PartBuilder, center: Vector, width: float, height: float, depth: float,
                       fins: int, xf: Matrix, frame_mat: str = "mat_dark_steel", fin_mat: str = "mat_dome_frame"):
    pb.add_box(frame_mat, center, Vector((depth, width, height)), xf=xf, bevel=0.008)
    step = (width * 0.84) / max(fins, 1)
    for i in range(fins):
        fy = -0.42 * width + (i + 0.5) * step
        pb.add_box(fin_mat, Vector((center.x + depth * 0.25, center.y + fy, center.z)),
                   Vector((depth * 0.72, step * 0.42, height * 0.86)), xf=xf)


def _add_handrail_arc(pb: PartBuilder, radius: float, z_deck: float, rail_h: float,
                      a_start: float, a_end: float, segs: int = 24, mat: str = "mat_catwalk_gold"):
    """Adds a segmented catwalk handrail along a circular arc (skips gaps for ladders/balconies)."""
    prev = None
    for i in range(segs + 1):
        t = i / float(segs)
        a = a_start + (a_end - a_start) * t
        pt = Vector((math.cos(a) * radius, math.sin(a) * radius, z_deck))
        if prev is not None:
            pb.add_strut(mat, prev + Vector((0, 0, rail_h)), pt + Vector((0, 0, rail_h)), 0.012, 0.012, segs=6)
            pb.add_strut(mat, prev + Vector((0, 0, rail_h * 0.52)), pt + Vector((0, 0, rail_h * 0.52)), 0.008, 0.008, segs=6)
            pb.add_strut(mat, prev, pt, 0.014, 0.014, segs=6)
        if i % 2 == 0 or i == segs:
            pb.add_strut(mat, pt - Vector((0, 0, 0.01)), pt + Vector((0, 0, rail_h + 0.01)), 0.009, 0.009, segs=6)
        prev = pt


def _add_geodesic_dome_lattice(pb: PartBuilder, center: Vector, radius: float, z_scale: float = 0.90):
    """True triangulated geodesic dome lattice + opaque frosted smoked-glass shell."""
    pb.add_dome("mat_dome_glass", center, radius, z_scale=z_scale, segs=32, rings=12, cap_open=False)
    pb.add_torus("mat_dome_frame", center, radius * 1.01, 0.026, major_segs=32, minor_segs=8)
    # 4 latitude rings with triangulated diagonal geodesic struts
    lats = [0.0, math.radians(24), math.radians(48), math.radians(70), math.radians(88)]
    counts = [16, 16, 12, 8, 1]
    ring_pts = []
    for lat, n in zip(lats, counts):
        r_lat = math.cos(lat) * (radius + 0.012)
        z_lat = math.sin(lat) * (radius + 0.012) * z_scale
        if n == 1:
            ring_pts.append([center + Vector((0, 0, z_lat))])
        else:
            offset = (math.pi / n) if (n == 12) else 0.0
            pts = [center + Vector((math.cos(2.0 * math.pi * k / n + offset) * r_lat,
                                    math.sin(2.0 * math.pi * k / n + offset) * r_lat, z_lat)) for k in range(n)]
            ring_pts.append(pts)
            for k in range(n):
                pb.add_strut("mat_dome_frame", pts[k], pts[(k + 1) % n], 0.013, 0.013, segs=6)
                pb.add_dome("mat_dark_steel", pts[k], 0.020, z_scale=1.0, segs=8, rings=3,
                            lat_min=-math.pi * 0.5, lat_max=math.pi * 0.5, cap_open=False)
    # Connect adjacent latitude rings into triangles
    for li in range(len(ring_pts) - 1):
        low = ring_pts[li]
        high = ring_pts[li + 1]
        if len(high) == 1:
            for p in low:
                pb.add_strut("mat_dome_frame", p, high[0], 0.012, 0.012, segs=6)
        else:
            for i, p in enumerate(low):
                a_p = math.atan2(p.y - center.y, p.x - center.x)
                # Connect to 2 nearest upper ring vertices for geodesic triangulation
                ranked = sorted(high, key=lambda q: (q - p).length_squared)
                for q in ranked[:2]:
                    pb.add_strut("mat_dome_frame", p, q, 0.012, 0.012, segs=6)
    pb.add_cylinder("mat_dome_frame", center + Vector((0, 0, radius * z_scale + 0.02)), 0.085, 0.068, 0.045, segs=14)
    pb.add_cylinder("mat_3_emissive", center + Vector((0, 0, radius * z_scale + 0.048)), 0.045, 0.038, 0.024, segs=12)


# =============================================================================
# 1. SOLSTICE BIOSPHERE — 10E REDUNDANCY HUB CITADEL
# =============================================================================
def build_redundancy_hub_biosphere(mats: dict):
    root = _make_root("RedundancyHubBiosphereRoot")
    pb = PartBuilder("Mesh", mats)

    # --- A. LOWER FOUNDATION & TWIN-TIER WHITE-TITANIUM PRESSURE BULKHEAD DRUM ---
    # Deep buried dark-steel foundation skirt (z = -0.18 .. 0.14)
    pb.add_cylinder("mat_dark_steel", Vector((0, 0, -0.04)), 1.34, 1.26, 0.28, segs=40, uv_scale=0.6)
    # Main wide circular NASA white-titanium lower hull drum (R = 1.24, z = 0.08 .. 0.78)
    pb.add_cylinder("mat_hull_titanium", Vector((0, 0, 0.43)), 1.25, 1.22, 0.70, segs=40, uv_scale=0.65, circ_tiles=5.0)
    # Horizontal machined collar weld seams & lower dark-steel kick band
    pb.add_frustum_ring("mat_dark_steel", 0.06, 0.14, 1.18, 1.28, 1.18, 1.27, segs=40)
    pb.add_frustum_ring("mat_dome_frame", 0.40, 0.44, 1.20, 1.265, 1.20, 1.265, segs=40)
    pb.add_frustum_ring("mat_hull_titanium", 0.74, 0.80, 1.05, 1.27, 1.05, 1.26, segs=40)
    pb.add_frustum_ring("mat_dark_steel", 0.78, 0.82, 0.90, 1.24, 0.90, 1.24, segs=40)

    # Vertical seam pilasters, recessed circular bolted access hatches & glowing conduit runs around lower hull
    for k in range(12):
        a = k * (math.pi / 6.0)
        xf = Euler((0, 0, a), "XYZ").to_matrix().to_4x4()
        pb.add_box("mat_dome_frame", Vector((1.245, 0.0, 0.43)), Vector((0.036, 0.052, 0.66)), xf=xf, bevel=0.005)
        if k % 2 == 1:
            pb.add_cylinder("mat_dark_steel", Vector((1.245, 0.0, 0.56)), 0.095, 0.095, 0.04, segs=14,
                            rot=Euler((0, math.pi * 0.5, 0), "XYZ"), xf=xf)
            pb.add_cylinder("mat_dome_frame", Vector((1.262, 0.0, 0.56)), 0.072, 0.072, 0.025, segs=14,
                            rot=Euler((0, math.pi * 0.5, 0), "XYZ"), xf=xf)
            pb.add_box("mat_accent_team", Vector((1.252, 0.0, 0.24)), Vector((0.022, 0.24, 0.036)), xf=xf)

    # Snaking purple redundant external power conduits wrapping the lower hull & upper collar
    for z_pipe, rad_p in ((0.20, 1.285), (0.31, 1.285)):
        pb.add_torus("mat_3_emissive", Vector((0, 0, z_pipe)), rad_p, 0.020, major_segs=40, minor_segs=6)
        for k in range(16):
            a = k * (math.pi / 8.0)
            xf = Euler((0, 0, a), "XYZ").to_matrix().to_4x4()
            pb.add_box("mat_dark_steel", Vector((rad_p - 0.01, 0, z_pipe)), Vector((0.055, 0.042, 0.062)), xf=xf, bevel=0.005)

    # --- B. 4 SPLAYED HEAVY HYDRAULIC ANCHOR LEGS (R -> 1.82u) ---
    for k in range(4):
        a = k * (math.pi * 0.5) + math.pi * 0.25
        xf = Euler((0, 0, a), "XYZ").to_matrix().to_4x4()
        # Massive hip bulkhead housing protruding from lower drum
        pb.add_box("mat_hull_titanium", Vector((1.22, 0.0, 0.42)), Vector((0.36, 0.44, 0.62)), xf=xf, bevel=0.022, segments=2)
        pb.add_box("mat_dark_steel", Vector((1.38, 0.0, 0.36)), Vector((0.18, 0.32, 0.38)), xf=xf, bevel=0.014, segments=2)
        # Main splayed chamfered titanium leg beam
        pb.add_tapered_prism(
            "mat_hull_titanium",
            Vector((1.26, 0.0, 0.22)), Vector((1.26, 0.0, 0.52)), 0.32, 0.28,
            Vector((1.72, 0.0, -0.02)), Vector((1.68, 0.0, 0.20)), 0.26, 0.22,
            Vector((0, 1, 0)), xf=xf, bevel=0.016, segments=2,
        )
        # Twin parallel hydraulic damper cylinders flanking leg top
        for py in (-0.125, 0.125):
            pb.add_strut("mat_dark_steel", Vector((1.24, py, 0.62)), Vector((1.54, py, 0.32)), 0.036, 0.032, segs=10, xf=xf)
            pb.add_strut("mat_dome_frame", Vector((1.44, py, 0.42)), Vector((1.68, py, 0.18)), 0.022, 0.022, segs=10, xf=xf)
        # Articulated ankle axle & wide heavy bolted anchor footpad buried to z=-0.16
        pb.add_cylinder("mat_dark_steel", Vector((1.66, 0.0, 0.10)), 0.068, 0.068, 0.36, segs=12,
                        rot=Euler((math.pi * 0.5, 0, 0), "XYZ"), xf=xf)
        pb.add_box("mat_dark_steel", Vector((1.76, 0.0, -0.07)), Vector((0.40, 0.44, 0.20)), xf=xf, bevel=0.018, segments=2)
        pb.add_box("mat_dome_frame", Vector((1.76, 0.0, 0.04)), Vector((0.28, 0.32, 0.05)), xf=xf, bevel=0.008)
        pb.add_box("mat_3_emissive", Vector((1.52, 0.0, 0.28)), Vector((0.04, 0.14, 0.032)), xf=xf)

    # --- C. 3 TALL CRINKLED GOLD-KAPTON PRESSURIZED BACKUP CAPACITOR SILOS ---
    silo_angles = [math.radians(-78), math.radians(192), math.radians(18)]
    for ang in silo_angles:
        xf = Euler((0, 0, ang), "XYZ").to_matrix().to_4x4()
        sr = 1.06
        # Curved white-titanium bulkhead bay pedestal underneath each silo
        pb.add_cylinder("mat_hull_titanium", Vector((sr, 0.0, 0.42)), 0.40, 0.40, 0.72, segs=24, xf=xf, uv_scale=0.75)
        pb.add_frustum_ring("mat_dark_steel", 0.74, 0.80, 0.30, 0.42, 0.30, 0.41, segs=24,
                            xf=xf @ Matrix.Translation(Vector((sr, 0, 0))))
        # Tall crinkled gold-Kapton thermal blanket capacitor silo (z = 0.80 .. 1.62)
        pb.add_cylinder("mat_gold_foil", Vector((sr, 0.0, 1.20)), 0.355, 0.355, 0.80, segs=28, xf=xf, uv_scale=1.15, circ_tiles=3.0)
        # 3 brushed-steel horizontal clamp hoops & 4 vertical stiffener ribs
        for hz in (0.90, 1.20, 1.50):
            pb.add_torus("mat_dome_frame", Vector((sr, 0.0, hz)), 0.365, 0.016, major_segs=26, minor_segs=6, xf=xf)
        for rk in range(4):
            ra = rk * (math.pi * 0.5)
            rx = sr + math.cos(ra) * 0.362
            ry = math.sin(ra) * 0.362
            pb.add_strut("mat_dome_frame", Vector((rx, ry, 0.80)), Vector((rx, ry, 1.60)), 0.015, 0.015, segs=6, xf=xf)
        # White-titanium domed pressure cap + top valve collar + radiator louver vents
        pb.add_cylinder("mat_hull_titanium", Vector((sr, 0.0, 1.64)), 0.370, 0.340, 0.14, segs=26, xf=xf)
        pb.add_dome("mat_hull_titanium", Vector((sr, 0.0, 1.71)), 0.340, z_scale=0.38, segs=24, rings=6, xf=xf, cap_open=False)
        pb.add_cylinder("mat_dark_steel", Vector((sr, 0.0, 1.84)), 0.145, 0.130, 0.06, segs=16, xf=xf)
        pb.add_torus("mat_dome_frame", Vector((sr, 0.0, 1.86)), 0.130, 0.014, major_segs=16, minor_segs=6, xf=xf)
        pb.add_cylinder("mat_3_emissive", Vector((sr, 0.0, 1.87)), 0.055, 0.050, 0.025, segs=12, xf=xf)
        # Ochre-yellow silo rim railing
        pb.add_torus("mat_catwalk_gold", Vector((sr, 0.0, 0.86)), 0.425, 0.011, major_segs=24, minor_segs=6, xf=xf)
        # Vertical glowing status bar on lower pedestal
        pb.add_box("mat_3_emissive", Vector((sr + 0.405, 0.0, 0.42)), Vector((0.020, 0.055, 0.30)), xf=xf)

    # --- D. UPPER COLLAR, EQUIPMENT CRATES, DUAL OCHRE CATWALKS, BALCONY & LADDER ---
    pb.add_cylinder("mat_hull_titanium", Vector((0, 0, 1.04)), 0.90, 0.88, 0.50, segs=36, uv_scale=0.72, circ_tiles=4.0)
    pb.add_frustum_ring("mat_dark_steel", 1.24, 1.32, 0.66, 0.92, 0.66, 0.90, segs=36)
    pb.add_torus("mat_3_emissive", Vector((0, 0, 1.04)), 0.905, 0.018, major_segs=36, minor_segs=6)

    # Dense equipment boxes & cooling radiator banks seated on the lower gallery deck around the inner collar
    for deg in (-140, -25, 65, 145):
        xf = Euler((0, 0, math.radians(deg)), "XYZ").to_matrix().to_4x4()
        pb.add_box("mat_hull_titanium", Vector((0.98, 0.0, 0.94)), Vector((0.26, 0.32, 0.24)), xf=xf, bevel=0.014, segments=2)
        _add_radiator_bank(pb, Vector((1.11, 0.0, 0.94)), 0.24, 0.16, 0.05, fins=6, xf=xf)
        pb.add_box("mat_dark_steel", Vector((0.98, 0.0, 1.07)), Vector((0.20, 0.24, 0.04)), xf=xf, bevel=0.005)

    # Lower perimeter ochre-yellow handrail gallery (z = 0.82)
    _add_handrail_arc(pb, 1.24, 0.82, 0.15, math.radians(-58), math.radians(-2), segs=10)
    _add_handrail_arc(pb, 1.24, 0.82, 0.15, math.radians(38), math.radians(172), segs=20)
    _add_handrail_arc(pb, 1.24, 0.82, 0.15, math.radians(212), math.radians(262), segs=10)

    # Upper dome circular ochre-yellow catwalk deck & handrails (z = 1.30)
    pb.add_frustum_ring("mat_dark_steel", 1.27, 1.31, 0.72, 0.98, 0.72, 0.98, segs=36)
    _add_handrail_arc(pb, 0.98, 1.31, 0.16, math.radians(-24), math.radians(318), segs=34)

    # Cantilevered front-right ochre-yellow landing balcony + vertical access ladder descending to regolith!
    bal_ang = math.radians(-30)
    bxf = Euler((0, 0, bal_ang), "XYZ").to_matrix().to_4x4()
    pb.add_box("mat_dark_steel", Vector((1.12, 0.0, 1.29)), Vector((0.40, 0.34, 0.045)), xf=bxf, bevel=0.006)
    for sy in (-0.16, 0.16):
        pb.add_strut("mat_catwalk_gold", Vector((0.88, sy, 1.06)), Vector((1.30, sy, 1.28)), 0.016, 0.016, segs=6, xf=bxf)
        pb.add_strut("mat_catwalk_gold", Vector((0.96, sy, 1.47)), Vector((1.32, sy, 1.47)), 0.012, 0.012, segs=6, xf=bxf)
        pb.add_strut("mat_catwalk_gold", Vector((1.32, sy, 1.30)), Vector((1.32, sy, 1.48)), 0.011, 0.011, segs=6, xf=bxf)
    pb.add_strut("mat_catwalk_gold", Vector((1.32, -0.16, 1.47)), Vector((1.32, 0.16, 1.47)), 0.012, 0.012, segs=6, xf=bxf)
    # Full vertical safety ladder from upper balcony down through lower deck to ground
    for ly in (-0.09, 0.09):
        pb.add_strut("mat_catwalk_gold", Vector((1.30, ly, 0.02)), Vector((1.30, ly, 1.32)), 0.013, 0.013, segs=6, xf=bxf)
    for rz_i in range(11):
        rz = 0.12 + rz_i * 0.115
        pb.add_strut("mat_dome_frame", Vector((1.30, -0.09, rz)), Vector((1.30, 0.09, rz)), 0.009, 0.009, segs=6, xf=bxf)

    # --- E. CENTRAL FROSTED SMOKED-GLASS GEODESIC BACKUP REACTOR DOME (z = 1.32 .. 1.98) ---
    _add_geodesic_dome_lattice(pb, Vector((0, 0, 1.32)), 0.72, z_scale=0.88)

    # --- F. ELEVATED BASTION PEDESTAL FOR CONNECTION-LINE LAUNCHER TURRET (rear-left, 118 deg) ---
    t_ang = math.radians(118)
    tx, ty = math.cos(t_ang) * 0.96, math.sin(t_ang) * 0.96
    pb.add_cylinder("mat_hull_titanium", Vector((tx, ty, 1.04)), 0.36, 0.34, 1.48, segs=24, uv_scale=0.8)
    pb.add_frustum_ring("mat_dark_steel", 1.72, 1.80, 0.24, 0.38, 0.24, 0.36, segs=24)
    pb.add_torus("mat_catwalk_gold", Vector((tx, ty, 1.84)), 0.39, 0.011, major_segs=24, minor_segs=6)
    for k in range(8):
        a = k * (math.pi * 0.25)
        px = tx + math.cos(a) * 0.39
        py = ty + math.sin(a) * 0.39
        pb.add_strut("mat_catwalk_gold", Vector((px, py, 1.74)), Vector((px, py, 1.85)), 0.008, 0.008, segs=6)

    pb.build_object(parent=root)

    # --- G. ANIMSPINNER: INTERNAL PULSING BACKUP FUSION CORE INSIDE GEODESIC DOME ---
    sp = PartBuilder("AnimSpinner", mats)
    sp.add_dome("mat_3_emissive", Vector((0, 0, 0.14)), 0.30, z_scale=0.95, segs=20, rings=8, cap_open=False)
    sp.add_torus("mat_3_emissive", Vector((0, 0, 0.16)), 0.42, 0.026, major_segs=24, minor_segs=6)
    for k in range(4):
        a = k * (math.pi * 0.5)
        xf = Euler((0, 0, a), "XYZ").to_matrix().to_4x4()
        sp.add_strut("mat_dome_frame", Vector((0.18, 0, -0.02)), Vector((0.36, 0, 0.32)), 0.018, 0.014, segs=6, xf=xf)
    sp.build_object(parent=root, location=Vector((0, 0, 1.38)))

    # --- H. ANIMTURRET: CONNECTION-LINE CABLE-REEL LAUNCHER TURRET ---
    tr = PartBuilder("AnimTurret", mats)
    # Rotary turret base & armored twin-cheek gun cradle (pointing -Y forward!)
    tr.add_cylinder("mat_dark_steel", Vector((0, 0, 0.06)), 0.26, 0.24, 0.12, segs=20)
    tr.add_box("mat_hull_titanium", Vector((0, 0.02, 0.24)), Vector((0.34, 0.40, 0.26)), bevel=0.018, segments=2)
    for sx in (-0.17, 0.17):
        tr.add_box("mat_hull_titanium", Vector((sx, -0.04, 0.36)), Vector((0.08, 0.34, 0.28)), bevel=0.012, segments=2)
        tr.add_box("mat_accent_team", Vector((sx * 1.24, -0.04, 0.34)), Vector((0.018, 0.22, 0.045)))
    # Large wound dark-steel Connection-Line cable spool/winch reel at turret breech!
    tr.add_cylinder("mat_dark_steel", Vector((0, 0.06, 0.44)), 0.155, 0.155, 0.24, segs=20,
                    rot=Euler((0, math.pi * 0.5, 0), "XYZ"))
    for wx in (-0.12, 0.12):
        tr.add_cylinder("mat_dome_frame", Vector((wx, 0.06, 0.44)), 0.185, 0.185, 0.028, segs=22,
                        rot=Euler((0, math.pi * 0.5, 0), "XYZ"))
    for wx in (-0.08, -0.04, 0.0, 0.04, 0.08):
        tr.add_torus("mat_dome_frame", Vector((wx, 0.06, 0.44)), 0.158, 0.011, major_segs=18, minor_segs=6,
                     rot=Euler((0, math.pi * 0.5, 0), "XYZ"))
    # Twin-rail electromagnetic Connection-Line tether launcher barrel extending forward (-Y)
    b_xf = Matrix.Translation(Vector((0, -0.24, 0.46))) @ Euler((math.radians(18), 0, 0), "XYZ").to_matrix().to_4x4()
    tr.add_box("mat_hull_titanium", Vector((0, -0.28, 0.0)), Vector((0.18, 0.68, 0.14)), xf=b_xf, bevel=0.012, segments=2)
    for rx in (-0.085, 0.085):
        tr.add_box("mat_dome_frame", Vector((rx, -0.34, 0.04)), Vector((0.042, 0.78, 0.075)), xf=b_xf, bevel=0.006)
    tr.add_box("mat_3_emissive", Vector((0, -0.36, 0.04)), Vector((0.042, 0.70, 0.032)), xf=b_xf)
    tr.add_box("mat_dark_steel", Vector((0, -0.70, 0.02)), Vector((0.20, 0.10, 0.15)), xf=b_xf, bevel=0.008)
    tr.build_object(parent=root, location=Vector((tx, ty, 1.78)))

    return root


# =============================================================================
# 2. VULCAN IRONWORKS — 10E REDUNDANCY HUB CITADEL
# =============================================================================
def build_redundancy_hub_ironworks(mats: dict):
    root = _make_root("RedundancyHubIronworksRoot")
    pb = PartBuilder("Mesh", mats)
    oct_rot = Euler((0, 0, math.pi / 8.0), "XYZ")

    # --- A. STARBURST OCTAGONAL BEVELED CITADEL PLINTH & 8 POWER-CONDUIT JUNCTION SOCKETS ---
    pb.add_cylinder("mat_dark_steel", Vector((0, 0, -0.06)), 1.74, 1.66, 0.26, segs=8, rot=oct_rot, smooth=False)
    pb.add_cylinder("mat_citadel_armor", Vector((0, 0, 0.18)), 1.66, 1.46, 0.34, segs=8, rot=oct_rot, smooth=False, uv_scale=0.62)
    pb.add_cylinder("mat_citadel_armor", Vector((0, 0, 0.42)), 1.42, 1.24, 0.18, segs=8, rot=oct_rot, smooth=False, uv_scale=0.65)
    pb.add_frustum_ring("mat_dark_steel", 0.46, 0.56, 0.74, 1.26, 0.74, 1.22, segs=16, smooth=False)

    # 8 heavy radial armored plinth toes + 8 circular power-conduit junction ports around perimeter!
    for k in range(8):
        a = k * (math.pi * 0.25)
        xf = Euler((0, 0, a), "XYZ").to_matrix().to_4x4()
        # Stepped armored plinth toe block
        pb.add_box("mat_citadel_armor", Vector((1.58, 0.0, 0.06)), Vector((0.40, 0.44, 0.34)), xf=xf, bevel=0.020, segments=2)
        pb.add_box("mat_dark_steel", Vector((1.72, 0.0, -0.06)), Vector((0.24, 0.36, 0.18)), xf=xf, bevel=0.012)
        # Heavy recessed circular armored power-conduit junction port nestled on each facet between toes!
        p_ang = a + math.pi / 8.0
        pxf = Euler((0, 0, p_ang), "XYZ").to_matrix().to_4x4()
        pb.add_box("mat_citadel_armor", Vector((1.48, 0.0, 0.22)), Vector((0.26, 0.42, 0.32)), xf=pxf, bevel=0.016, segments=2)
        # Circular conduit socket barrel protruding radially
        pb.add_cylinder("mat_citadel_armor", Vector((1.62, 0.0, 0.21)), 0.185, 0.165, 0.16, segs=20,
                        rot=Euler((0, math.pi * 0.5, 0), "XYZ"), xf=pxf)
        pb.add_frustum_ring("mat_dark_steel", 1.66, 1.74, 0.095, 0.162, 0.090, 0.148, segs=20,
                            xf=pxf @ Euler((0, math.pi * 0.5, 0), "XYZ").to_matrix().to_4x4())
        pb.add_torus("mat_dome_frame", Vector((1.71, 0.0, 0.21)), 0.125, 0.014, major_segs=18, minor_segs=6,
                     rot=Euler((0, math.pi * 0.5, 0), "XYZ"), xf=pxf)
        pb.add_cylinder("mat_dark_steel", Vector((1.64, 0.0, 0.21)), 0.092, 0.092, 0.08, segs=14,
                        rot=Euler((0, math.pi * 0.5, 0), "XYZ"), xf=pxf)
        pb.add_torus("mat_3_emissive", Vector((1.69, 0.0, 0.21)), 0.086, 0.011, major_segs=16, minor_segs=6,
                     rot=Euler((0, math.pi * 0.5, 0), "XYZ"), xf=pxf)

    # --- B. 4 COLOSSAL BEVELED FORTRESS BUTTRESS ARCHES WITH LOUVER VENTS & GLOWING CHANNELS ---
    for k in range(4):
        a = k * (math.pi * 0.5) + math.pi * 0.25
        xf = Euler((0, 0, a), "XYZ").to_matrix().to_4x4()
        # Lower inclined fortress leg pillar (r = 1.42 -> 1.12, z = 0.24 -> 1.06)
        pb.add_tapered_prism(
            "mat_citadel_armor",
            Vector((1.00, 0.0, 0.34)), Vector((0.86, 0.0, 1.10)), 0.54, 0.48,
            Vector((1.48, 0.0, 0.20)), Vector((1.24, 0.0, 1.02)), 0.58, 0.46,
            Vector((0, 1, 0)), xf=xf, bevel=0.024, segments=2, uv_scale=0.68,
        )
        # Upper angled shoulder arch converging to top fortress crown (z = 1.00 -> 1.62)
        pb.add_tapered_prism(
            "mat_citadel_armor",
            Vector((0.84, 0.0, 1.02)), Vector((0.62, 0.0, 1.58)), 0.48, 0.40,
            Vector((1.22, 0.0, 0.98)), Vector((0.92, 0.0, 1.54)), 0.46, 0.38,
            Vector((0, 1, 0)), xf=xf, bevel=0.024, segments=2, uv_scale=0.68,
        )
        # Dense stepped horizontal cooling louver vents proud along the outer spine of every buttress
        for i in range(9):
            t = i / 8.0
            lx = 1.48 - t * 0.24
            lz = 0.34 + t * 0.72
            pb.add_box("mat_dark_steel", Vector((lx, 0.0, lz)), Vector((0.09, 0.28, 0.044)),
                       rot=Euler((0, math.radians(-18), 0), "XYZ"), xf=xf, bevel=0.005)
            pb.add_box("mat_dome_frame", Vector((lx + 0.036, 0.0, lz)), Vector((0.034, 0.24, 0.022)),
                       rot=Euler((0, math.radians(-18), 0), "XYZ"), xf=xf)
        # Upper shoulder accent badge & heavy bolted spine cap
        pb.add_box("mat_dome_frame", Vector((1.05, 0.0, 1.32)), Vector((0.12, 0.30, 0.34)),
                   rot=Euler((0, math.radians(-30), 0), "XYZ"), xf=xf, bevel=0.010)
        pb.add_box("mat_accent_team", Vector((1.10, 0.0, 1.36)), Vector((0.024, 0.16, 0.045)),
                   rot=Euler((0, math.radians(-30), 0), "XYZ"), xf=xf)
        # Razor-sharp recessed glowing plasma edge trim strips framing the inner arch opening!
        for sy in (-0.23, 0.23):
            pb.add_strut("mat_3_emissive", Vector((1.06, sy, 0.48)), Vector((0.96, sy, 1.04)), 0.018, 0.018, segs=6, xf=xf)
            pb.add_strut("mat_3_emissive", Vector((0.96, sy, 1.04)), Vector((0.76, sy, 1.42)), 0.018, 0.018, segs=6, xf=xf)

    # --- C. OPEN RECESSED DUAL-RING FUSION CHAMBER WITH 24 SHUTTER RIBS ---
    # Lower & upper armored reactor well collars with 24 machined vertical cooling shutter ribs
    pb.add_frustum_ring("mat_dark_steel", 0.48, 0.66, 0.44, 0.82, 0.46, 0.78, segs=24)
    pb.add_frustum_ring("mat_dark_steel", 1.28, 1.48, 0.46, 0.78, 0.44, 0.80, segs=24)
    for k in range(24):
        a = k * (2.0 * math.pi / 24.0)
        xf = Euler((0, 0, a), "XYZ").to_matrix().to_4x4()
        pb.add_box("mat_citadel_armor", Vector((0.76, 0.0, 0.59)), Vector((0.14, 0.052, 0.22)), xf=xf, bevel=0.006)
        pb.add_box("mat_citadel_armor", Vector((0.76, 0.0, 1.38)), Vector((0.14, 0.052, 0.22)), xf=xf, bevel=0.006)
    # Recessed inner dark core shroud + dual blazing horizontal fusion emitter rings (both cleanly visible!)
    pb.add_cylinder("mat_dark_steel", Vector((0, 0, 0.96)), 0.34, 0.34, 0.88, segs=24)
    for rz in (0.76, 1.10):
        pb.add_torus("mat_3_emissive", Vector((0, 0, rz)), 0.50, 0.044, major_segs=32, minor_segs=10)
        pb.add_torus("mat_dome_glass", Vector((0, 0, rz)), 0.53, 0.050, major_segs=28, minor_segs=8)
        pb.add_frustum_ring("mat_dome_frame", rz - 0.055, rz - 0.02, 0.44, 0.58, 0.44, 0.56, segs=24)
        pb.add_frustum_ring("mat_dome_frame", rz + 0.02, rz + 0.055, 0.44, 0.56, 0.44, 0.58, segs=24)
    # Central frosted plasma column connecting the two fusion rings
    pb.add_cylinder("mat_dome_glass", Vector((0, 0, 0.93)), 0.44, 0.44, 0.38, segs=24)
    pb.add_cylinder("mat_3_emissive", Vector((0, 0, 0.93)), 0.28, 0.28, 0.44, segs=20)

    # Top heavy armored fortress roof collar & turntable bearing raceway (z = 1.48 .. 1.66)
    pb.add_cylinder("mat_citadel_armor", Vector((0, 0, 1.54)), 0.88, 0.78, 0.16, segs=8, rot=oct_rot, smooth=False)
    pb.add_frustum_ring("mat_dark_steel", 1.58, 1.66, 0.48, 0.72, 0.48, 0.68, segs=24)
    pb.add_torus("mat_3_emissive", Vector((0, 0, 1.64)), 0.56, 0.015, major_segs=28, minor_segs=6)
    for k in range(16):
        a = k * (math.pi / 8.0)
        xf = Euler((0, 0, a), "XYZ").to_matrix().to_4x4()
        pb.add_box("mat_dome_frame", Vector((0.68, 0.0, 1.62)), Vector((0.06, 0.065, 0.055)), xf=xf, bevel=0.005)

    pb.build_object(parent=root)

    # --- D. ANIMSPINNER: COUNTER-ROTATING INTERNAL FUSION CORE INDUCTOR ---
    sp = PartBuilder("AnimSpinner", mats)
    sp.add_torus("mat_3_emissive", Vector((0, 0, 0.0)), 0.36, 0.032, major_segs=24, minor_segs=8)
    for k in range(6):
        a = k * (math.pi / 3.0)
        xf = Euler((0, 0, a), "XYZ").to_matrix().to_4x4()
        sp.add_box("mat_dome_frame", Vector((0.36, 0, 0.0)), Vector((0.08, 0.045, 0.28)), xf=xf, bevel=0.005)
    sp.build_object(parent=root, location=Vector((0, 0, 0.96)))

    # --- E. ANIMTURRET: HEAVY CABLE-WINCH TRUSS CONNECTION-LINE LAUNCHER GANTRY ---
    tr = PartBuilder("AnimTurret", mats)
    # Heavy octagonal rotary turret housing & twin cheek stanchions
    tr.add_cylinder("mat_dark_steel", Vector((0, 0, 0.06)), 0.46, 0.44, 0.12, segs=16, smooth=False)
    tr.add_box("mat_citadel_armor", Vector((0, 0.04, 0.18)), Vector((0.56, 0.62, 0.18)), bevel=0.018, segments=2)
    for sx in (-0.22, 0.22):
        tr.add_box("mat_citadel_armor", Vector((sx, 0.08, 0.36)), Vector((0.11, 0.42, 0.30)), bevel=0.014, segments=2)
        tr.add_cylinder("mat_dome_frame", Vector((sx * 1.15, 0.14, 0.42)), 0.11, 0.11, 0.05, segs=16,
                        rot=Euler((0, math.pi * 0.5, 0), "XYZ"))
    # Massive grooved steel Connection-Line cable-drum winch reel spanning the cheeks!
    tr.add_cylinder("mat_dark_steel", Vector((0, 0.14, 0.42)), 0.165, 0.165, 0.34, segs=20,
                    rot=Euler((0, math.pi * 0.5, 0), "XYZ"))
    for wx in (-0.16, 0.16):
        tr.add_cylinder("mat_citadel_armor", Vector((wx, 0.14, 0.42)), 0.215, 0.215, 0.036, segs=20,
                        rot=Euler((0, math.pi * 0.5, 0), "XYZ"))
    for wx in (-0.11, -0.055, 0.0, 0.055, 0.11):
        tr.add_torus("mat_dome_frame", Vector((wx, 0.14, 0.42)), 0.170, 0.014, major_segs=18, minor_segs=6,
                     rot=Euler((0, math.pi * 0.5, 0), "XYZ"))

    # Long angled industrial A-frame steel truss gantry boom extending forward (-Y) & upward
    for sx in (-0.14, 0.14):
        p_bot0 = Vector((sx, 0.04, 0.34))
        p_bot1 = Vector((sx * 0.72, -0.92, 0.64))
        p_top0 = Vector((sx, 0.10, 0.52))
        p_top1 = Vector((sx * 0.72, -0.88, 0.78))
        tr.add_strut("mat_citadel_armor", p_bot0, p_bot1, 0.036, 0.030, segs=8)
        tr.add_strut("mat_citadel_armor", p_top0, p_top1, 0.030, 0.026, segs=8)
        # Diagonal truss X-lacing along both boom sides
        for i in range(4):
            t0, t1 = i / 4.0, (i + 1) / 4.0
            a0 = p_bot0.lerp(p_bot1, t0)
            a1 = p_bot0.lerp(p_bot1, t1)
            b0 = p_top0.lerp(p_top1, t0)
            b1 = p_top0.lerp(p_top1, t1)
            tr.add_strut("mat_dome_frame", a0, b1, 0.014, 0.014, segs=6)
            tr.add_strut("mat_dome_frame", b0, a1, 0.014, 0.014, segs=6)
    # Cross-beams tying left & right trusses + glowing rail core inside boom
    for t in (0.25, 0.55, 0.85, 1.0):
        bl = Vector((-0.14, 0.04, 0.34)).lerp(Vector((-0.10, -0.92, 0.64)), t)
        br = Vector((0.14, 0.04, 0.34)).lerp(Vector((0.10, -0.92, 0.64)), t)
        tl = Vector((-0.14, 0.10, 0.52)).lerp(Vector((-0.10, -0.88, 0.78)), t)
        tr_p = Vector((0.14, 0.10, 0.52)).lerp(Vector((0.10, -0.88, 0.78)), t)
        tr.add_strut("mat_dark_steel", bl, br, 0.018, 0.018, segs=6)
        tr.add_strut("mat_dark_steel", tl, tr_p, 0.016, 0.016, segs=6)
    tr.add_strut("mat_3_emissive", Vector((0, 0.0, 0.44)), Vector((0, -0.86, 0.71)), 0.016, 0.014, segs=6)

    # Pulley sheave wheel at boom tip + suspended heavy tether grapnel plug/hook
    tip = Vector((0, -0.92, 0.71))
    tr.add_cylinder("mat_dome_frame", tip, 0.095, 0.095, 0.08, segs=16, rot=Euler((0, math.pi * 0.5, 0), "XYZ"))
    tr.add_strut("mat_dome_frame", Vector((0, 0.14, 0.57)), tip + Vector((0, 0, 0.08)), 0.012, 0.012, segs=6)
    tr.add_strut("mat_dome_frame", tip + Vector((0, -0.04, -0.02)), tip + Vector((0, -0.04, -0.34)), 0.012, 0.012, segs=6)
    tr.add_cylinder("mat_citadel_armor", tip + Vector((0, -0.04, -0.38)), 0.068, 0.052, 0.12, segs=12, smooth=False)
    tr.add_torus("mat_3_emissive", tip + Vector((0, -0.04, -0.42)), 0.058, 0.012, major_segs=14, minor_segs=6)
    tr.build_object(parent=root, location=Vector((0, 0, 1.64)))

    return root


def main():
    builders = [
        ("redundancy_hub_biosphere", build_redundancy_hub_biosphere, False),
        ("redundancy_hub_ironworks", build_redundancy_hub_ironworks, True),
    ]
    for stem, build_fn, is_iron in builders:
        clear_scene()
        mats = create_ironworks_materials() if is_iron else create_biosphere_materials()
        build_fn(mats)
        export_glb_and_blend(stem)

    if RENDER_PREVIEWS:
        out_sheet = os.path.join(PREVIEW_DIR, "hero_redundancy_hubs_sheet.png")
        render_contact_sheet(builders, out_sheet, cols=2, spacing=4.2, cam_height=4.8, cam_dist=8.6, res_x=1600, res_y=900, samples=36)
        render_closeup_preview(
            "redundancy_hub_biosphere", build_redundancy_hub_biosphere, False,
            os.path.join(PREVIEW_DIR, "redundancy_hub_biosphere_closeup.png"),
            cam_loc=Vector((2.85, -3.55, 2.75)), target=Vector((0.0, 0.0, 0.95)),
            res_x=960, res_y=720, samples=36,
        )
        render_closeup_preview(
            "redundancy_hub_ironworks", build_redundancy_hub_ironworks, True,
            os.path.join(PREVIEW_DIR, "redundancy_hub_ironworks_closeup.png"),
            cam_loc=Vector((2.85, -3.55, 2.75)), target=Vector((0.0, 0.0, 0.98)),
            res_x=960, res_y=720, samples=36,
        )


if __name__ == "__main__":
    main()
