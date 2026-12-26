"""
Hero-Grade Wave 1 Infrastructure & Economy Models (Blender 5.0):
  1. assets/models/collector_biosphere.{blend,glb}       (Solstice Biosphere Floating Pool Collector)
  2. assets/models/collector_ironworks.{blend,glb}       (Vulcan Ironworks Floating Pool Collector)
  3. assets/models/collector_geo_biosphere.{blend,glb}   (Solstice Biosphere Geothermal Vent Collector)
  4. assets/models/collector_geo_ironworks.{blend,glb}   (Vulcan Ironworks Geothermal Vent Collector)
  5. assets/models/drone_bay_biosphere.{blend,glb}       (Solstice Biosphere Repair Drone Bay)

Every model follows the 3-tier detail budget (primary silhouette + secondary mechanical
sub-assemblies + tertiary greebles: pipes, bolt flanges, louver fins, handrails, dishes, ladders)
faithfully matching our Wave 1 3/4 isometric concept blueprints.

Run via:
  "C:\Program Files\Blender Foundation\Blender 5.0\blender.exe" --background --python tools/build_hero_wave1_infra.py -- --render-previews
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
    export_glb_and_blend, render_contact_sheet,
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


def _add_handrail_ring(pb: PartBuilder, radius: float, z_deck: float, rail_h: float = 0.14,
                       posts: int = 16, mat: str = "mat_catwalk_gold"):
    # Deck grating ring
    pb.add_frustum_ring("mat_dark_steel", z_deck - 0.028, z_deck, radius - 0.13, radius + 0.02, radius - 0.13, radius + 0.02, segs=36)
    pb.add_torus(mat, Vector((0, 0, z_deck)), radius + 0.012, 0.015, major_segs=36, minor_segs=6)
    pb.add_torus(mat, Vector((0, 0, z_deck + rail_h)), radius + 0.012, 0.012, major_segs=36, minor_segs=6)
    pb.add_torus(mat, Vector((0, 0, z_deck + rail_h * 0.52)), radius + 0.012, 0.008, major_segs=36, minor_segs=6)
    for k in range(posts):
        a = k * (2.0 * math.pi / posts)
        p0 = Vector((math.cos(a) * (radius + 0.012), math.sin(a) * (radius + 0.012), z_deck - 0.01))
        p1 = Vector((math.cos(a) * (radius + 0.012), math.sin(a) * (radius + 0.012), z_deck + rail_h + 0.01))
        pb.add_strut(mat, p0, p1, 0.009, 0.009, segs=6)


def _add_mini_dish(pb: PartBuilder, mount_pos: Vector, yaw: float, pitch: float, radius: float = 0.15):
    xf = Matrix.Translation(mount_pos) @ Euler((0, 0, yaw), "XYZ").to_matrix().to_4x4()
    pb.add_strut("mat_dome_frame", Vector((0, 0, 0)), Vector((0.10, 0, 0.06)), 0.016, 0.014, segs=8, xf=xf)
    d_xf = xf @ Matrix.Translation(Vector((0.12, 0, 0.08))) @ Euler((0, pitch, 0), "XYZ").to_matrix().to_4x4()
    pb.add_dome("mat_hull_titanium", Vector((0, 0, 0)), radius, z_scale=0.35, segs=18, rings=5,
                lat_min=0.0, lat_max=math.pi * 0.48, xf=d_xf, rot=Euler((math.pi, 0, 0), "XYZ"), cap_open=False)
    pb.add_torus("mat_dome_frame", Vector((0, 0, 0)), radius * 0.99, 0.011, major_segs=18, minor_segs=6, xf=d_xf)
    pb.add_cylinder("mat_dark_steel", Vector((0, 0, -0.055)), radius * 0.34, radius * 0.24, 0.05, segs=12, xf=d_xf)
    # Tripod feed horn
    tip = Vector((0, 0, radius * 0.62))
    for k in range(3):
        a = k * (2.0 * math.pi / 3.0)
        base = Vector((math.cos(a) * radius * 0.72, math.sin(a) * radius * 0.72, 0.01))
        pb.add_strut("mat_dome_frame", base, tip, 0.006, 0.005, segs=6, xf=d_xf)
    pb.add_cylinder("mat_3_emissive", tip, 0.022, 0.012, 0.036, segs=10, xf=d_xf)


# =============================================================================
# 1. SOLSTICE BIOSPHERE — FLOATING ENERGY POOL COLLECTOR
# =============================================================================
def build_collector_biosphere(mats: dict):
    root = _make_root("CollectorBiosphereRoot")
    pb = PartBuilder("Mesh", mats)

    # Central submerged intake bell & buoyant steel collar (sits well into liquid/terrain)
    pb.add_cylinder("mat_dark_steel", Vector((0, 0, -0.06)), 0.68, 0.60, 0.24, segs=32, uv_scale=0.7)
    pb.add_frustum_ring("mat_hull_titanium", 0.04, 0.26, 0.44, 0.62, 0.44, 0.58, segs=32, uv_scale=0.75)

    # 4 radial pressurized NASA white-titanium buoyancy pontoons (cruciform floating rig)
    for k in range(4):
        ang = k * (math.pi * 0.5)
        xf = Euler((0, 0, ang), "XYZ").to_matrix().to_4x4()
        # Main horizontal cylindrical pontoon pod extending from r=0.45 to r=1.18
        pb.add_cylinder("mat_hull_titanium", Vector((0.82, 0.0, 0.14)), 0.20, 0.20, 0.72, segs=24,
                        rot=Euler((0, math.pi * 0.5, 0), "XYZ"), xf=xf, uv_scale=0.85, circ_tiles=2.0)
        # Hemispherical pontoon nose cap + dark rubberized bumper ring
        pb.add_dome("mat_hull_titanium", Vector((1.18, 0.0, 0.14)), 0.20, z_scale=0.72, segs=20, rings=6,
                    rot=Euler((0, math.pi * 0.5, 0), "XYZ"), xf=xf, cap_open=False)
        pb.add_torus("mat_dark_steel", Vector((1.15, 0.0, 0.14)), 0.205, 0.022, major_segs=20, minor_segs=6,
                     rot=Euler((0, math.pi * 0.5, 0), "XYZ"), xf=xf)
        # Twin clamp strap bands & side buoyancy side-pods
        for rx in (0.64, 0.96):
            pb.add_cylinder("mat_dome_frame", Vector((rx, 0.0, 0.14)), 0.214, 0.214, 0.055, segs=24,
                            rot=Euler((0, math.pi * 0.5, 0), "XYZ"), xf=xf)
            pb.add_box("mat_accent_team", Vector((rx, 0.0, 0.345)), Vector((0.065, 0.14, 0.026)), xf=xf, bevel=0.004)
        # Lower keel stabilizer fin under pontoon
        pb.add_box("mat_dark_steel", Vector((0.82, 0.0, -0.04)), Vector((0.58, 0.12, 0.12)), xf=xf, bevel=0.012)
        # Top intake manifold box + curved transfer pipe up into central column
        pb.add_box("mat_hull_titanium", Vector((0.68, 0.0, 0.35)), Vector((0.24, 0.24, 0.16)), xf=xf, bevel=0.016, segments=2)
        pb.add_box("mat_dark_steel", Vector((0.88, 0.0, 0.31)), Vector((0.14, 0.16, 0.10)), xf=xf, bevel=0.008)
        for py in (-0.08, 0.08):
            pb.add_strut("mat_dome_frame", Vector((0.72, py, 0.40)), Vector((0.46, py, 0.56)), 0.022, 0.020, segs=10, xf=xf)
            pb.add_cylinder("mat_dark_steel", Vector((0.59, py, 0.48)), 0.030, 0.030, 0.04, segs=10,
                            rot=Euler((0, math.radians(-58), 0), "XYZ"), xf=xf)

    # Lower siphon base deck & ochre-yellow circular catwalk ring with full handrails (z = 0.54)
    pb.add_cylinder("mat_hull_titanium", Vector((0, 0, 0.42)), 0.56, 0.52, 0.24, segs=32, uv_scale=0.8)
    pb.add_frustum_ring("mat_dark_steel", 0.52, 0.58, 0.36, 0.54, 0.36, 0.54, segs=32)
    _add_handrail_ring(pb, 0.68, 0.55, rail_h=0.16, posts=16, mat="mat_catwalk_gold")
    # 8 angled catwalk support brackets from pontoons/hub to catwalk underside
    for k in range(8):
        a = k * (math.pi * 0.25)
        xf = Euler((0, 0, a), "XYZ").to_matrix().to_4x4()
        pb.add_strut("mat_dark_steel", Vector((0.50, 0.0, 0.38)), Vector((0.67, 0.0, 0.54)), 0.016, 0.016, segs=8, xf=xf)

    # Central tall frosted-glass glowing energy siphon chamber (z = 0.58 .. 1.24)
    pb.add_cylinder("mat_dome_glass", Vector((0, 0, 0.90)), 0.33, 0.33, 0.64, segs=28, uv_scale=1.0)
    pb.add_cylinder("mat_3_emissive", Vector((0, 0, 0.90)), 0.22, 0.22, 0.60, segs=24)
    # 4 vertical metallic containment ribs + horizontal retainer hoops around glass chamber
    for z_ring in (0.64, 0.90, 1.16):
        pb.add_torus("mat_dome_frame", Vector((0, 0, z_ring)), 0.345, 0.016, major_segs=28, minor_segs=6)
    for k in range(4):
        ang = k * (math.pi * 0.5) + math.pi * 0.25
        xf = Euler((0, 0, ang), "XYZ").to_matrix().to_4x4()
        # Tall vertical radiator heat-sink fin tower flanking the siphon chamber
        pb.add_box("mat_hull_titanium", Vector((0.40, 0.0, 0.98)), Vector((0.14, 0.22, 0.84)), xf=xf, bevel=0.014, segments=2)
        _add_radiator_bank(pb, Vector((0.47, 0.0, 0.96)), 0.19, 0.68, 0.06, fins=5, xf=xf)
        pb.add_box("mat_accent_team", Vector((0.39, 0.0, 1.38)), Vector((0.12, 0.16, 0.045)), xf=xf, bevel=0.005)
        # External braided conduit tube
        pb.add_strut("mat_dark_steel", Vector((0.42, 0.11, 0.56)), Vector((0.42, 0.11, 1.38)), 0.016, 0.016, segs=8, xf=xf)

    # Upper Kapton gold MLI thermal wrap collar + white-titanium pressure cap dome (z = 1.22 .. 1.66)
    pb.add_cylinder("mat_gold_foil", Vector((0, 0, 1.30)), 0.40, 0.40, 0.22, segs=28, uv_scale=1.1, circ_tiles=3.0)
    pb.add_frustum_ring("mat_dome_frame", 1.18, 1.22, 0.34, 0.42, 0.34, 0.42, segs=28)
    pb.add_frustum_ring("mat_dome_frame", 1.39, 1.43, 0.34, 0.42, 0.34, 0.42, segs=28)
    pb.add_cylinder("mat_hull_titanium", Vector((0, 0, 1.50)), 0.41, 0.36, 0.16, segs=28, uv_scale=0.8)
    pb.add_cylinder("mat_dark_steel", Vector((0, 0, 1.60)), 0.26, 0.22, 0.06, segs=24)
    pb.add_torus("mat_dome_frame", Vector((0, 0, 1.62)), 0.22, 0.016, major_segs=24, minor_segs=6)
    pb.add_cylinder("mat_3_emissive", Vector((0, 0, 1.64)), 0.11, 0.09, 0.04, segs=18)

    # Side telemetry parabolic dish + twin whip antennas on upper crown
    _add_mini_dish(pb, Vector((0.34, -0.18, 1.48)), yaw=-0.55, pitch=math.radians(52), radius=0.15)
    pb.add_strut("mat_dome_frame", Vector((-0.24, 0.16, 1.56)), Vector((-0.24, 0.16, 1.94)), 0.009, 0.004, segs=6)
    pb.add_strut("mat_dome_frame", Vector((-0.16, 0.22, 1.56)), Vector((-0.16, 0.22, 1.82)), 0.007, 0.003, segs=6)
    pb.add_cylinder("mat_3_emissive", Vector((-0.24, 0.16, 1.95)), 0.016, 0.016, 0.024, segs=8)

    pb.build_object(parent=root)

    # AnimSpinner: rotating internal plasma condenser helix inside the frosted glass chamber!
    sp = PartBuilder("AnimSpinner", mats)
    sp.add_cylinder("mat_dark_steel", Vector((0, 0, 0.0)), 0.075, 0.075, 0.56, segs=14)
    for k in range(3):
        a = k * (2.0 * math.pi / 3.0)
        xf = Euler((0, 0, a), "XYZ").to_matrix().to_4x4()
        sp.add_box("mat_3_emissive", Vector((0.15, 0.0, 0.0)), Vector((0.055, 0.032, 0.48)), xf=xf, bevel=0.006)
        sp.add_strut("mat_dome_frame", Vector((0.07, 0.0, -0.20)), Vector((0.17, 0.0, 0.20)), 0.014, 0.014, segs=8, xf=xf)
    sp.build_object(parent=root, location=Vector((0, 0, 0.90)))

    return root


# =============================================================================
# 2. VULCAN IRONWORKS — FLOATING ENERGY POOL COLLECTOR
# =============================================================================
def build_collector_ironworks(mats: dict):
    root = _make_root("CollectorIronworksRoot")
    pb = PartBuilder("Mesh", mats)

    # Wide heavy beveled dark-gunmetal hexagonal floating chassis (sunk skirt to z=-0.16)
    pb.add_cylinder("mat_dark_steel", Vector((0, 0, -0.06)), 1.04, 0.96, 0.22, segs=6,
                    rot=Euler((0, 0, math.pi / 6.0), "XYZ"), uv_scale=0.65)
    pb.add_cylinder("mat_citadel_armor", Vector((0, 0, 0.16)), 1.06, 0.94, 0.28, segs=6,
                    rot=Euler((0, 0, math.pi / 6.0), "XYZ"), uv_scale=0.72)
    pb.add_cylinder("mat_citadel_armor", Vector((0, 0, 0.44)), 0.94, 0.66, 0.30, segs=6,
                    rot=Euler((0, 0, math.pi / 6.0), "XYZ"), uv_scale=0.72)
    # Recessed top reactor collar framing the open plasma turbine well
    pb.add_frustum_ring("mat_dark_steel", 0.56, 0.68, 0.38, 0.64, 0.38, 0.58, segs=24)
    pb.add_frustum_ring("mat_citadel_armor", 0.60, 0.72, 0.42, 0.58, 0.40, 0.54, segs=12)
    pb.add_frustum_ring("mat_3_emissive", 0.52, 0.60, 0.34, 0.41, 0.34, 0.41, segs=24)
    pb.add_cylinder("mat_3_emissive", Vector((0, 0, 0.48)), 0.36, 0.36, 0.08, segs=24)

    # 6 sloped armored flank plates with recessed louver grilles, grab bars & intake pipes
    for k in range(6):
        ang = k * (math.pi / 3.0)
        xf = Euler((0, 0, ang), "XYZ").to_matrix().to_4x4()
        # Sloped louver armor cassette
        pb.add_box("mat_citadel_armor", Vector((0.76, 0.0, 0.36)), Vector((0.18, 0.42, 0.26)),
                   rot=Euler((0, math.radians(-32), 0), "XYZ"), xf=xf, bevel=0.015, segments=2)
        _add_radiator_bank(pb, Vector((0.83, 0.0, 0.38)), 0.26, 0.16, 0.05, fins=6,
                           xf=xf @ Matrix.Translation(Vector((0, 0, 0))) @ Euler((0, math.radians(-32), 0), "XYZ").to_matrix().to_4x4())
        # Lower armored grab bar & recessed team stripe
        pb.add_strut("mat_dome_frame", Vector((0.94, -0.16, 0.16)), Vector((0.94, 0.16, 0.16)), 0.016, 0.016, segs=8, xf=xf)
        for gy in (-0.16, 0.16):
            pb.add_strut("mat_dark_steel", Vector((0.86, gy, 0.16)), Vector((0.94, gy, 0.16)), 0.018, 0.018, segs=8, xf=xf)
        pb.add_box("mat_accent_team", Vector((0.89, 0.0, 0.08)), Vector((0.04, 0.32, 0.038)), xf=xf, bevel=0.004)
        # Twin curved upper intake manifold pipes feeding into the central vortex rim
        for py in (-0.09, 0.09):
            pb.add_strut("mat_dark_steel", Vector((0.68, py, 0.56)), Vector((0.52, py, 0.69)), 0.028, 0.024, segs=10, xf=xf)
            pb.add_cylinder("mat_dome_frame", Vector((0.55, py, 0.67)), 0.036, 0.036, 0.035, segs=10,
                            rot=Euler((0, math.radians(-50), 0), "XYZ"), xf=xf)

    # 4 heavy articulated diagonal armored stabilizer outrigger legs gripping craters/pools
    for k in range(4):
        ang = k * (math.pi * 0.5) + math.pi * 0.25
        xf = Euler((0, 0, ang), "XYZ").to_matrix().to_4x4()
        # Upper sloped armored leg shoulder buttress
        pb.add_tapered_prism(
            "mat_citadel_armor",
            Vector((0.66, 0.0, 0.28)), Vector((0.56, 0.0, 0.64)), 0.30, 0.24,
            Vector((1.08, 0.0, 0.12)), Vector((0.96, 0.0, 0.42)), 0.24, 0.20,
            Vector((0, 1, 0)), xf=xf, bevel=0.016, segments=2,
        )
        # Twin heavy hydraulic piston cylinders recessed on the leg back
        for py in (-0.06, 0.06):
            pb.add_strut("mat_dark_steel", Vector((0.68, py, 0.58)), Vector((1.02, py, 0.36)), 0.026, 0.024, segs=10, xf=xf)
            pb.add_strut("mat_dome_frame", Vector((0.86, py, 0.46)), Vector((1.10, py, 0.28)), 0.016, 0.016, segs=10, xf=xf)
        # Articulated knee joint & downward foot strut
        pb.add_box("mat_citadel_armor", Vector((1.08, 0.0, 0.14)), Vector((0.22, 0.24, 0.28)),
                   rot=Euler((0, math.radians(18), 0), "XYZ"), xf=xf, bevel=0.014, segments=2)
        pb.add_cylinder("mat_dark_steel", Vector((1.04, 0.0, 0.26)), 0.048, 0.048, 0.28, segs=12,
                        rot=Euler((math.pi * 0.5, 0, 0), "XYZ"), xf=xf)
        # Heavy wide industrial foot pad + anchor claw toes
        pb.add_box("mat_dark_steel", Vector((1.16, 0.0, -0.06)), Vector((0.28, 0.32, 0.18)), xf=xf, bevel=0.014, segments=2)
        pb.add_box("mat_3_emissive", Vector((0.98, 0.0, 0.26)), Vector((0.03, 0.14, 0.03)), xf=xf)

    pb.build_object(parent=root)

    # AnimSpinner: rotating 8-blade industrial plasma intake impeller inside the top vortex well!
    sp = PartBuilder("AnimSpinner", mats)
    sp.add_cylinder("mat_dark_steel", Vector((0, 0, 0.0)), 0.11, 0.08, 0.12, segs=16)
    sp.add_cylinder("mat_3_emissive", Vector((0, 0, 0.065)), 0.06, 0.04, 0.03, segs=12)
    for k in range(8):
        a = k * (math.pi * 0.25)
        xf = Euler((0, 0, a), "XYZ").to_matrix().to_4x4()
        sp.add_box("mat_dome_frame", Vector((0.21, 0.0, 0.01)), Vector((0.22, 0.048, 0.022)),
                   rot=Euler((math.radians(28), 0, 0), "XYZ"), xf=xf, bevel=0.004)
    sp.build_object(parent=root, location=Vector((0, 0, 0.56)))

    return root


# =============================================================================
# 3. SOLSTICE BIOSPHERE — GEOTHERMAL VENT COLLECTOR
# =============================================================================
def build_collector_geo_biosphere(mats: dict):
    root = _make_root("CollectorGeoBiosphereRoot")
    pb = PartBuilder("Mesh", mats)

    # 4 splayed heavy NASA aerospace tripod-style landing legs straddling the glowing geothermal fissure
    for k in range(4):
        ang = k * (math.pi * 0.5) + math.pi * 0.25
        xf = Euler((0, 0, ang), "XYZ").to_matrix().to_4x4()
        # Upper hip mounting collar on spherical boiler
        pb.add_box("mat_hull_titanium", Vector((0.60, 0.0, 0.54)), Vector((0.20, 0.22, 0.22)),
                   rot=Euler((0, math.radians(-24), 0), "XYZ"), xf=xf, bevel=0.014, segments=2)
        # Main splayed leg beam + twin parallel hydraulic shock dampers
        pb.add_strut("mat_hull_titanium", Vector((0.62, 0.0, 0.50)), Vector((1.06, 0.0, 0.02)), 0.075, 0.062, segs=12, xf=xf)
        for py in (-0.072, 0.072):
            pb.add_strut("mat_dark_steel", Vector((0.62, py, 0.58)), Vector((0.92, py, 0.24)), 0.026, 0.022, segs=8, xf=xf)
            pb.add_strut("mat_dome_frame", Vector((0.80, py, 0.37)), Vector((1.02, py, 0.12)), 0.016, 0.016, segs=8, xf=xf)
        # Wide square anchor footpad sinking below z=0
        pb.add_box("mat_dark_steel", Vector((1.08, 0.0, -0.06)), Vector((0.26, 0.28, 0.16)), xf=xf, bevel=0.012, segments=2)
        pb.add_box("mat_dome_frame", Vector((1.08, 0.0, 0.03)), Vector((0.18, 0.20, 0.04)), xf=xf, bevel=0.006)
        pb.add_box("mat_accent_team", Vector((0.84, 0.0, 0.28)), Vector((0.08, 0.15, 0.032)),
                   rot=Euler((0, math.radians(44), 0), "XYZ"), xf=xf, bevel=0.004)

    # Central spherical NASA white-titanium geothermal pressure boiler dome (center z = 0.88, R = 0.66)
    pb.add_dome("mat_hull_titanium", Vector((0, 0, 0.88)), 0.66, z_scale=0.92, segs=32, rings=14,
                lat_min=-math.pi * 0.44, lat_max=math.pi * 0.50, cap_open=True)
    # Wide crinkled gold-Kapton equatorial thermal blanket band around lower belly
    pb.add_dome("mat_gold_foil", Vector((0, 0, 0.88)), 0.675, z_scale=0.92, segs=32, rings=5,
                lat_min=-math.pi * 0.22, lat_max=-math.pi * 0.02, cap_open=False)
    # Structural meridian weld ribs & equatorial clamping flanges
    pb.add_torus("mat_dome_frame", Vector((0, 0, 0.86)), 0.678, 0.020, major_segs=32, minor_segs=8)
    pb.add_torus("mat_dark_steel", Vector((0, 0, 0.68)), 0.642, 0.022, major_segs=32, minor_segs=8)
    # Glowing underside thermal intake funnel over the geothermal fissure
    pb.add_cylinder("mat_dark_steel", Vector((0, 0, 0.36)), 0.34, 0.44, 0.24, segs=24)
    pb.add_cylinder("mat_3_emissive", Vector((0, 0, 0.26)), 0.28, 0.24, 0.08, segs=20)
    # Top polar pressure hatch cap + beacon
    pb.add_cylinder("mat_dome_frame", Vector((0, 0, 1.49)), 0.26, 0.24, 0.06, segs=24)
    pb.add_cylinder("mat_dark_steel", Vector((0, 0, 1.53)), 0.18, 0.16, 0.04, segs=20)
    pb.add_cylinder("mat_3_emissive", Vector((0, 0, 1.56)), 0.075, 0.075, 0.03, segs=16)

    # Ochre-yellow external high-pressure steam pipe manifolds, junction boxes & radiator fin banks
    for k in range(4):
        ang = k * (math.pi * 0.5)
        xf = Euler((0, 0, ang), "XYZ").to_matrix().to_4x4()
        if k in (0, 2):
            # Side heat-exchanger radiator fin banks + curved yellow steam pipes
            _add_radiator_bank(pb, Vector((0.68, 0.0, 0.90)), 0.36, 0.26, 0.12, fins=7, xf=xf)
            pb.add_strut("mat_catwalk_gold", Vector((0.58, 0.18, 0.92)), Vector((0.66, 0.18, 1.18)), 0.032, 0.032, segs=10, xf=xf)
            pb.add_strut("mat_catwalk_gold", Vector((0.66, 0.18, 1.18)), Vector((0.40, 0.14, 1.38)), 0.032, 0.032, segs=10, xf=xf)
            pb.add_cylinder("mat_dome_frame", Vector((0.66, 0.18, 1.18)), 0.044, 0.044, 0.04, segs=10, xf=xf)
        else:
            # Front/back telemetry valve box + pressure manifold pipe
            pb.add_box("mat_hull_titanium", Vector((0.67, 0.0, 0.94)), Vector((0.12, 0.28, 0.18)), xf=xf, bevel=0.012, segments=2)
            pb.add_box("mat_3_emissive", Vector((0.735, -0.06, 0.96)), Vector((0.018, 0.065, 0.045)), xf=xf)
            pb.add_box("mat_accent_team", Vector((0.735, 0.06, 0.96)), Vector((0.018, 0.065, 0.045)), xf=xf)
            pb.add_strut("mat_catwalk_gold", Vector((0.66, 0.0, 1.04)), Vector((0.46, 0.0, 1.34)), 0.030, 0.030, segs=10, xf=xf)

    # Front (-Y) maintenance ladder dropping cleanly from belly to regolith
    lad_xf = Euler((0, 0, -math.pi * 0.5), "XYZ").to_matrix().to_4x4()
    for ly in (-0.09, 0.09):
        pb.add_strut("mat_dome_frame", Vector((0.62, ly, 0.02)), Vector((0.62, ly, 0.72)), 0.012, 0.012, segs=6, xf=lad_xf)
    for rz in (0.12, 0.24, 0.36, 0.48, 0.60):
        pb.add_strut("mat_dome_frame", Vector((0.62, -0.09, rz)), Vector((0.62, 0.09, rz)), 0.009, 0.009, segs=6, xf=lad_xf)

    # Twin stepped vertical steam exhaust stacks at rear (+Y)
    for sx, sy, sh in ((-0.20, 0.34, 0.46), (-0.05, 0.40, 0.34)):
        pb.add_cylinder("mat_dark_steel", Vector((sx, sy, 1.40 + sh * 0.5)), 0.062, 0.054, sh, segs=14)
        pb.add_cylinder("mat_dome_frame", Vector((sx, sy, 1.40 + sh - 0.04)), 0.072, 0.072, 0.05, segs=14)

    pb.build_object(parent=root)

    # AnimPiston: central geothermal pressure valve core pulsing vertically
    pi = PartBuilder("AnimPiston", mats)
    pi.add_cylinder("mat_dark_steel", Vector((0, 0, 0.0)), 0.14, 0.12, 0.28, segs=16)
    pi.add_torus("mat_3_emissive", Vector((0, 0, -0.08)), 0.16, 0.022, major_segs=18, minor_segs=6)
    pi.build_object(parent=root, location=Vector((0, 0, 0.32)))

    return root


# =============================================================================
# 4. VULCAN IRONWORKS — GEOTHERMAL VENT COLLECTOR
# =============================================================================
def build_collector_geo_ironworks(mats: dict):
    root = _make_root("CollectorGeoIronworksRoot")
    pb = PartBuilder("Mesh", mats)

    # Heavy beveled octagonal dark-gunmetal armored pressure hood hovering over the fissure (z = 0.56 .. 1.42)
    pb.add_cylinder("mat_citadel_armor", Vector((0, 0, 0.96)), 0.78, 0.78, 0.44, segs=8,
                    rot=Euler((0, 0, math.pi / 8.0), "XYZ"), smooth=False, uv_scale=0.72)
    pb.add_cylinder("mat_citadel_armor", Vector((0, 0, 1.28)), 0.78, 0.58, 0.22, segs=8,
                    rot=Euler((0, 0, math.pi / 8.0), "XYZ"), smooth=False, uv_scale=0.72)
    pb.add_cylinder("mat_dark_steel", Vector((0, 0, 0.64)), 0.66, 0.76, 0.20, segs=8,
                    rot=Euler((0, 0, math.pi / 8.0), "XYZ"), smooth=False, uv_scale=0.72)

    # Top recessed glowing thermal furnace crown
    pb.add_frustum_ring("mat_citadel_armor", 1.36, 1.46, 0.24, 0.44, 0.24, 0.40, segs=8)
    pb.add_frustum_ring("mat_dark_steel", 1.32, 1.42, 0.22, 0.28, 0.22, 0.28, segs=20)
    pb.add_cylinder("mat_3_emissive", Vector((0, 0, 1.35)), 0.23, 0.23, 0.06, segs=20)

    # 8 heavy armored vertical corner ribs + cardinal radiator fin grilles & recessed glowing pressure gauges
    for k in range(8):
        ang = k * (math.pi * 0.25)
        xf = Euler((0, 0, ang), "XYZ").to_matrix().to_4x4()
        if k % 2 == 0:
            # Cardinal face: armored cooling radiator louver block + twin glowing pressure gauges below
            _add_radiator_bank(pb, Vector((0.74, 0.0, 0.96)), 0.34, 0.26, 0.11, fins=8, xf=xf)
            pb.add_box("mat_dark_steel", Vector((0.72, 0.0, 0.72)), Vector((0.12, 0.32, 0.14)), xf=xf, bevel=0.008)
            for gy in (-0.085, 0.085):
                pb.add_cylinder("mat_dome_frame", Vector((0.785, gy, 0.72)), 0.046, 0.046, 0.026, segs=12,
                                rot=Euler((0, math.pi * 0.5, 0), "XYZ"), xf=xf)
                pb.add_cylinder("mat_3_emissive", Vector((0.796, gy, 0.72)), 0.032, 0.032, 0.018, segs=12,
                                rot=Euler((0, math.pi * 0.5, 0), "XYZ"), xf=xf)
            # Upper roof baffle plate
            pb.add_box("mat_citadel_armor", Vector((0.64, 0.0, 1.28)), Vector((0.22, 0.30, 0.09)),
                       rot=Euler((0, math.radians(-34), 0), "XYZ"), xf=xf, bevel=0.010, segments=2)
        else:
            # Diagonal face: heavy chamfered buttress spine + massive telescoping hydraulic leg down to ground
            pb.add_tapered_prism(
                "mat_citadel_armor",
                Vector((0.66, 0.0, 0.62)), Vector((0.66, 0.0, 1.24)), 0.22, 0.18,
                Vector((0.84, 0.0, 0.66)), Vector((0.76, 0.0, 1.18)), 0.18, 0.14,
                Vector((0, 1, 0)), xf=xf, bevel=0.014, segments=2,
            )
            pb.add_box("mat_accent_team", Vector((0.81, 0.0, 0.92)), Vector((0.025, 0.06, 0.26)), xf=xf)
            # Massive telescoping hydraulic piston leg + secondary stabilizer strut
            pb.add_strut("mat_citadel_armor", Vector((0.66, 0.0, 0.68)), Vector((0.92, 0.0, 0.30)), 0.092, 0.086, segs=12, xf=xf)
            pb.add_strut("mat_dome_frame", Vector((0.86, 0.0, 0.39)), Vector((1.06, 0.0, 0.02)), 0.062, 0.058, segs=12, xf=xf)
            pb.add_strut("mat_dark_steel", Vector((0.52, 0.0, 0.56)), Vector((0.98, 0.0, 0.12)), 0.032, 0.030, segs=8, xf=xf)
            # Heavy beveled square steel footplate buried below z=0
            pb.add_box("mat_citadel_armor", Vector((1.08, 0.0, -0.06)), Vector((0.30, 0.32, 0.16)), xf=xf, bevel=0.016, segments=2)
            pb.add_box("mat_dark_steel", Vector((1.08, 0.0, 0.04)), Vector((0.20, 0.22, 0.06)), xf=xf, bevel=0.008)

    # Central downward geothermal drill / thermal siphon shaft beneath the armored hood
    pb.add_cylinder("mat_dark_steel", Vector((0, 0, 0.42)), 0.24, 0.34, 0.30, segs=16)
    for k in range(4):
        ang = k * (math.pi * 0.5)
        xf = Euler((0, 0, ang), "XYZ").to_matrix().to_4x4()
        pb.add_strut("mat_dome_frame", Vector((0.22, 0.0, 0.56)), Vector((0.18, 0.0, 0.22)), 0.022, 0.020, segs=8, xf=xf)

    pb.build_object(parent=root)

    # AnimPiston: heavy armored thermal rammer / drill nozzle pulsing into the vent
    pi = PartBuilder("AnimPiston", mats)
    pi.add_cylinder("mat_dark_steel", Vector((0, 0, 0.0)), 0.14, 0.18, 0.32, segs=12)
    pi.add_cylinder("mat_3_emissive", Vector((0, 0, -0.14)), 0.12, 0.08, 0.10, segs=12)
    pi.build_object(parent=root, location=Vector((0, 0, 0.24)))

    return root


# =============================================================================
# 5. SOLSTICE BIOSPHERE — REPAIR DRONE BAY (RIVALS DRONEBAY IRONWORKS!)
# =============================================================================
def _add_mini_spider_drone(pb: PartBuilder, pos: Vector, yaw: float):
    """Adds a detailed parked mini spider repair drone right on the Biosphere landing deck."""
    xf = Matrix.Translation(pos) @ Euler((0, 0, yaw), "XYZ").to_matrix().to_4x4()
    pb.add_cylinder("mat_dark_steel", Vector((0, 0, 0.055)), 0.072, 0.068, 0.032, segs=12, xf=xf)
    pb.add_dome("mat_dome_glass", Vector((0, 0, 0.068)), 0.068, z_scale=0.82, segs=14, rings=5, xf=xf, cap_open=False)
    pb.add_dome("mat_3_emissive", Vector((0, 0, 0.068)), 0.042, z_scale=0.75, segs=10, rings=4, xf=xf, cap_open=False)
    # Twin rear micro-jetpack nozzles
    for sy in (-0.036, 0.036):
        pb.add_cylinder("mat_hull_titanium", Vector((-0.072, sy, 0.095)), 0.022, 0.018, 0.055, segs=10,
                        rot=Euler((0, math.radians(-58), 0), "XYZ"), xf=xf)
    # 6 articulated spider legs gripping deck
    for side in (-1.0, 1.0):
        for lx, ly in ((0.04, 0.07), (0.0, 0.085), (-0.045, 0.07)):
            knee = Vector((lx * 1.45, side * (ly + 0.045), 0.082))
            foot = Vector((lx * 1.85, side * (ly + 0.075), 0.005))
            pb.add_strut("mat_dome_frame", Vector((lx, side * 0.055, 0.055)), knee, 0.008, 0.007, segs=6, xf=xf)
            pb.add_strut("mat_dark_steel", knee, foot, 0.007, 0.004, segs=6, xf=xf)


def _add_gantry_crane(pb: PartBuilder, base_pos: Vector, yaw: float):
    """Articulated ochre-yellow & white NASA robotic maintenance crane arm."""
    xf = Matrix.Translation(base_pos) @ Euler((0, 0, yaw), "XYZ").to_matrix().to_4x4()
    pb.add_cylinder("mat_dark_steel", Vector((0, 0, 0.04)), 0.105, 0.095, 0.08, segs=14, xf=xf)
    pb.add_box("mat_hull_titanium", Vector((0, 0, 0.13)), Vector((0.12, 0.12, 0.11)), xf=xf, bevel=0.010)
    # Lower boom angled up and slightly inward
    p0 = Vector((0.0, 0.0, 0.16))
    p1 = Vector((0.14, 0.0, 0.44))
    pb.add_strut("mat_catwalk_gold", p0, p1, 0.032, 0.028, segs=8, xf=xf)
    pb.add_strut("mat_dome_frame", Vector((0.04, 0.0, 0.14)), Vector((0.14, 0.0, 0.34)), 0.014, 0.014, segs=8, xf=xf)
    # Elbow joint & forearm reaching toward central dome/pad
    pb.add_cylinder("mat_dark_steel", p1, 0.042, 0.042, 0.09, segs=10,
                    rot=Euler((math.pi * 0.5, 0, 0), "XYZ"), xf=xf)
    p2 = Vector((0.36, 0.0, 0.34))
    pb.add_strut("mat_catwalk_gold", p1, p2, 0.024, 0.020, segs=8, xf=xf)
    pb.add_box("mat_dark_steel", p2, Vector((0.06, 0.075, 0.055)), xf=xf, bevel=0.006)
    # Twin manipulator pincers + glowing welder tip
    for py in (-0.028, 0.028):
        pb.add_strut("mat_dome_frame", p2 + Vector((0.02, py, -0.01)), p2 + Vector((0.07, py * 0.5, -0.06)), 0.007, 0.005, segs=6, xf=xf)
    pb.add_cylinder("mat_3_emissive", p2 + Vector((0.04, 0, -0.03)), 0.014, 0.014, 0.025, segs=8, xf=xf)


def build_drone_bay_biosphere(mats: dict):
    root = _make_root("DroneBayBiosphereRoot")
    pb = PartBuilder("Mesh", mats)

    # Wide low-profile circular white-titanium landing pad (R = 1.24, buried skirt to z = -0.16)
    pb.add_cylinder("mat_dark_steel", Vector((0, 0, -0.06)), 1.28, 1.22, 0.22, segs=36, uv_scale=0.65)
    pb.add_cylinder("mat_hull_titanium", Vector((0, 0, 0.14)), 1.24, 1.14, 0.20, segs=36, uv_scale=0.68, circ_tiles=4.0)
    # Recessed dark-steel hexagonal landing apron surface (z = 0.24)
    pb.add_cylinder("mat_dark_steel", Vector((0, 0, 0.245)), 0.98, 0.98, 0.03, segs=36, uv_scale=0.9)
    pb.add_frustum_ring("mat_hull_titanium", 0.22, 0.28, 0.96, 1.15, 0.96, 1.12, segs=36, uv_scale=0.75)
    pb.add_frustum_ring("mat_accent_team", 0.245, 0.262, 0.88, 0.93, 0.88, 0.93, segs=36)

    # Front (-Y) sloped egress launch ramp with ochre-yellow guardrails & guide stripe
    r_xf = Euler((0, 0, -math.pi * 0.5), "XYZ").to_matrix().to_4x4()
    pb.add_box("mat_dark_steel", Vector((1.08, 0.0, 0.12)), Vector((0.46, 0.42, 0.08)),
               rot=Euler((0, math.radians(24), 0), "XYZ"), xf=r_xf, bevel=0.008)
    pb.add_box("mat_catwalk_gold", Vector((1.08, 0.0, 0.165)), Vector((0.40, 0.045, 0.012)),
               rot=Euler((0, math.radians(24), 0), "XYZ"), xf=r_xf)
    for ry in (-0.21, 0.21):
        pb.add_box("mat_hull_titanium", Vector((1.06, ry, 0.16)), Vector((0.46, 0.065, 0.12)),
                   rot=Euler((0, math.radians(24), 0), "XYZ"), xf=r_xf, bevel=0.008)
        pb.add_strut("mat_catwalk_gold", Vector((0.86, ry, 0.28)), Vector((1.26, ry, 0.10)), 0.014, 0.014, segs=8, xf=r_xf)

    # 3 crinkled gold-Kapton rectangular thermal storage/equipment pods around perimeter rim (clear of -90 ramp & +90 rack)
    for ang_deg in (338.0, 148.0, 212.0):
        xf = Euler((0, 0, math.radians(ang_deg)), "XYZ").to_matrix().to_4x4()
        pb.add_box("mat_gold_foil", Vector((1.05, 0.0, 0.28)), Vector((0.28, 0.44, 0.24)), xf=xf, bevel=0.018, segments=2)
        pb.add_box("mat_dome_frame", Vector((1.05, 0.0, 0.405)), Vector((0.24, 0.40, 0.025)), xf=xf, bevel=0.004)
        for sy in (-0.18, 0.18):
            pb.add_box("mat_dark_steel", Vector((1.19, sy, 0.24)), Vector((0.04, 0.055, 0.20)), xf=xf, bevel=0.005)
        pb.add_box("mat_3_emissive", Vector((1.195, 0.0, 0.32)), Vector((0.018, 0.14, 0.032)), xf=xf)

    # Central frosted smoked-glass geodesic drone hangar dome (offset slightly rear +Y = 0.08, R = 0.44)
    dome_c = Vector((0.0, 0.08, 0.26))
    pb.add_cylinder("mat_hull_titanium", dome_c + Vector((0, 0, 0.06)), 0.48, 0.46, 0.12, segs=28)
    pb.add_torus("mat_dome_frame", dome_c + Vector((0, 0, 0.12)), 0.465, 0.022, major_segs=28, minor_segs=6)
    pb.add_dome("mat_dome_glass", dome_c + Vector((0, 0, 0.12)), 0.44, z_scale=0.84, segs=24, rings=8, cap_open=False)
    pb.add_dome("mat_3_emissive", dome_c + Vector((0, 0, 0.12)), 0.26, z_scale=0.72, segs=18, rings=6, cap_open=False)
    # Geodesic lattice meridian struts over dome
    for k in range(8):
        a = k * (math.pi * 0.25)
        for ri in range(4):
            lat0 = (ri / 4.0) * math.pi * 0.48
            lat1 = ((ri + 1) / 4.0) * math.pi * 0.48
            p0 = dome_c + Vector((math.cos(a) * math.cos(lat0) * 0.448, math.sin(a) * math.cos(lat0) * 0.448, 0.12 + math.sin(lat0) * 0.448 * 0.84))
            p1 = dome_c + Vector((math.cos(a) * math.cos(lat1) * 0.448, math.sin(a) * math.cos(lat1) * 0.448, 0.12 + math.sin(lat1) * 0.448 * 0.84))
            pb.add_strut("mat_dome_frame", p0, p1, 0.011, 0.011, segs=6)
    for lat in (math.radians(24), math.radians(52)):
        pb.add_torus("mat_dome_frame", dome_c + Vector((0, 0, 0.12 + math.sin(lat) * 0.448 * 0.84)),
                     math.cos(lat) * 0.448, 0.011, major_segs=24, minor_segs=6)
    # Front hangar airlock shutter portal facing the launch ramp
    pb.add_box("mat_hull_titanium", dome_c + Vector((0, -0.44, 0.15)), Vector((0.30, 0.14, 0.24)), bevel=0.014, segments=2)
    pb.add_box("mat_dark_steel", dome_c + Vector((0, -0.50, 0.14)), Vector((0.20, 0.05, 0.18)), bevel=0.006)
    pb.add_box("mat_3_emissive", dome_c + Vector((0, -0.52, 0.25)), Vector((0.22, 0.02, 0.028)))

    # Rear spare battery canister rack (6 upright vertical canisters + manifold bar)
    rack_c = Vector((0.0, 0.72, 0.26))
    pb.add_box("mat_dark_steel", rack_c + Vector((0, 0, 0.04)), Vector((0.52, 0.22, 0.08)), bevel=0.008)
    for ix in (-0.18, -0.06, 0.06, 0.18):
        pb.add_cylinder("mat_hull_titanium", rack_c + Vector((ix, 0, 0.18)), 0.048, 0.048, 0.22, segs=12)
        pb.add_cylinder("mat_3_emissive", rack_c + Vector((ix, 0, 0.29)), 0.036, 0.036, 0.024, segs=12)

    # Twin articulated ochre-yellow robotic gantry crane arms flanking the landing apron
    _add_gantry_crane(pb, Vector((-0.68, 0.18, 0.25)), yaw=-0.35)
    _add_gantry_crane(pb, Vector((0.68, 0.18, 0.25)), yaw=math.pi + 0.35)

    # 2 parked mini spider repair drones staged right on the landing deck!
    _add_mini_spider_drone(pb, Vector((-0.44, -0.46, 0.26)), yaw=-0.85)
    _add_mini_spider_drone(pb, Vector((0.46, -0.40, 0.26)), yaw=-2.15)

    # Telemetry mast & beacon
    pb.add_strut("mat_dome_frame", Vector((0.44, 0.68, 0.26)), Vector((0.44, 0.68, 0.92)), 0.012, 0.006, segs=6)
    pb.add_cylinder("mat_3_emissive", Vector((0.44, 0.68, 0.94)), 0.020, 0.020, 0.030, segs=8)

    pb.build_object(parent=root)

    # AnimSpinner: rotating internal drone fabricator core ring inside the frosted hangar dome
    sp = PartBuilder("AnimSpinner", mats)
    sp.add_torus("mat_3_emissive", Vector((0, 0, 0)), 0.20, 0.022, major_segs=18, minor_segs=6)
    for k in range(3):
        a = k * (2.0 * math.pi / 3.0)
        xf = Euler((0, 0, a), "XYZ").to_matrix().to_4x4()
        sp.add_box("mat_dome_frame", Vector((0.18, 0, 0.06)), Vector((0.08, 0.03, 0.14)), xf=xf, bevel=0.004)
    sp.build_object(parent=root, location=Vector((0.0, 0.08, 0.42)))

    return root


def main():
    builders = [
        ("collector_biosphere", build_collector_biosphere, False),
        ("collector_ironworks", build_collector_ironworks, True),
        ("collector_geo_biosphere", build_collector_geo_biosphere, False),
        ("collector_geo_ironworks", build_collector_geo_ironworks, True),
        ("drone_bay_biosphere", build_drone_bay_biosphere, False),
    ]
    for stem, build_fn, is_iron in builders:
        clear_scene()
        mats = create_ironworks_materials() if is_iron else create_biosphere_materials()
        build_fn(mats)
        export_glb_and_blend(stem)

    if RENDER_PREVIEWS:
        out_png = os.path.join(PREVIEW_DIR, "hero_wave1_sheet.png")
        render_contact_sheet(builders, out_png, cols=3, spacing=3.1, cam_height=5.2, cam_dist=10.0, res_x=1600, res_y=1000, samples=28)


if __name__ == "__main__":
    main()
