# Concept: Geodesic Habitat (candidate model)

Status: **catalogued, not built.** Role not yet assigned (candidates: faction command core, or large hub).
Reference: [geodesic_habitat_reference.jpg](geodesic_habitat_reference.jpg)

## Design (from reference)
- Central **geodesic glass dome** on a low armored ring base. Triangular lattice frame, dark steel struts.
- **Six radial pressure modules** (horizontal capsule tanks) around the dome, each with hatches, panel seams, yellow/black hazard trim and access doors.
- Connecting **walkways/ramps** between modules and base ring.
- Props: **lattice antenna masts** (2–3 on module roofs), a **small jib crane** on one module, **barrels/canisters**, small cylindrical tank, gold wall plates on the base ring.
- Ground footprint ring (reference shows a thin circle marker).

## Added color (requested)
Reference is mostly grey + purple. Proposed additions, keeping player livery on the main accents:
| Part | Color |
|---|---|
| Dome glass | Tinted by owner livery color, with an emissive inner core glow (reference purple becomes the livery color) |
| Dome struts | Gunmetal with thin emissive edge lines in livery color |
| Pressure modules | Alternating brushed steel and livery-color armor bands (one band per module) |
| Hazard trim, hatches, crane | Safety orange / yellow (stronger saturation than the reference) |
| Base ring plates | Brass/gold, kept from the reference, slightly brighter |
| Window slits / hatch lights | Warm amber for contrast with the cool dome glow |
| Antenna tips | Pulsing red beacon |

## Animation / function hooks (user wants parts that "do something")
- Dome inner core pulses (energy output feel).
- Antenna beacons blink; crane jib slowly swings.
- Each module could stand for a function (e.g. one vents steam, one has a rotating radar) so details read as working equipment, not engravings.

## Build notes
- Follow existing pipeline: procedural builder in `tools/build_arraymeshes.gd` style, material surface names `mat_0_livery..mat_5_ceramic`, AnimSpinner / AnimPiston pivots, match gameplay footprint of the chosen role.
- Use real UVs and tangents from the start (see HD sandbox lessons).
- Geodesic dome: icosphere subdivision (frequency 2–3), struts as thin prisms, glass as separate emissive surface.
- Not yet assigned a gameplay role, so no stats; decide role before building.
- Naming: `snake_case` keys per planned convention.
