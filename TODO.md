# Lunar Lieutenant — Polish & Feature Backlog

- [ ] **Hotseat Fog-of-War Turn Transition Screen**: Add an interstitial "HAND CONTROLS TO [PLAYER]" cover screen between Hotseat human turns before switching `sim.set_viewer_player(cur_turn)` so players don't accidentally see each other's bases during handoff.

- [ ] **10E Redundancy Hub & 1E Connection Line**:
  - **10E Redundancy Hub**: Acts as a secondary starting/root hub (`CommandCore`-class power root). Everything connected to an alive Redundancy Hub survives if the main starting hub (Command Core) or another upstream hub is destroyed, and it powers its own connected subgraph.
  - **1E Connection Line**: Launched from a Redundancy Hub toward friendly hubs or other buildings. On hit, creates a persistent redundant conduit link from that Redundancy Hub to the target hub/building — any building whose power path reaches a live Redundancy Hub stays powered and is not destroyed when the main hub dies.
  - **Planned Implementation**: Replace single-parent `parentId` power-tree assumptions in `gdext/sim/GameState.cpp::recomputeTetherConnectivity()` with a multi-edge power graph (`extraTetherLinks` / adjacency list) running BFS from all alive power roots (`CommandCore` + `RedundancyHub`s). Render redundant links in `scripts/VfxManager.gd` and add 10E tier support in `data/units.json` / `scripts/HUDController.gd`.

- [ ] **Damage-Scaled Building Smoke & Fire VFX**:
  - Emit rising smoke plumes (and subtle ember/fire glow at critical HP) out of damaged buildings scaled smoothly by damage severity (`1.0 - hp / max_hp`): clean at full HP, light wispy smoke when lightly damaged, denser dark billowing smoke + sparks below 50% HP, heavy burning smoke/embers at 1 HP.
  - Clears automatically as buildings are repaired by Repair Drones or Repair Drone Bays.
  - **Planned Implementation**: Add lightweight pooled `GPUParticles3D` (or shared `MultiMesh` smoke billboard emitter in `scripts/VfxManager.gd` / `scripts/UnitVisual.gd` driven by `_c_hp_ratio`, zero shadow cost for 4K 120FPS+).
