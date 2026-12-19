#include "GameState.h"
#include "../core/JsonMini.h"
#include <algorithm>
#include <cmath>
#include <queue>
#include <unordered_set>

namespace ll {

void GameState::startMatch(const MatchConfig& cfg) {
    config = cfg;
    if (!cfg.customMapPath.empty() && terrain.loadMap(cfg.customMapPath)) {
        terrain.resetDamage();
    } else {
        terrain.generate(cfg.seed, cfg.biomeId, cfg.worldSize, "", cfg.mapType, cfg.geothermalVents);
    }

    players.clear();
    entities.clear();
    projectiles.clear();
    explosions.clear();
    beams.clear();
    particles.clear();
    flareZones.clear();
    burningTethers.clear();
    pendingAudio.clear();
    weather = WeatherState{};
    {
        XorShift64 wRng(static_cast<uint64_t>(cfg.seed) ^ 0x57454154484552ULL);
        weather.nextWeatherGen = 3 + wRng.rangeInt(0, 2); // First cataclysm on gen 3, 4, or 5
    }
    lastEventNotice.clear();

    nextEntityId = 1;
    nextProjId = 1;
    nextCmdSeq = 1;
    roundNumber = 1;
    winnerId = -1;
    winnerTeam = -1;
    phase = Phase::PlayerAim;

    replay.config = cfg;
    replay.commands.clear();

    for (int i = 0; i < 8; ++i) {
        if (cfg.players[i].kind == PlayerKind::Off) continue;
        PlayerState ps;
        ps.id = static_cast<int>(players.size());
        ps.cfg = cfg.players[i];
        ps.energy = STARTING_ENERGY; // Exact 11E start
        ps.pendingReclaim = 0;
        ps.passedRound = false;
        ps.alive = true;
        ps.fog.assign(Terrain::GRID * Terrain::GRID, cfg.fogEnabled ? 0.0f : 1.0f);

        Vec2 sp = terrain.spawnPoints[i % terrain.spawnPoints.size()];
        Entity core;
        core.id = nextEntityId++;
        core.type = UnitType::CommandCore;
        core.ownerId = ps.id;
        core.parentId = -1;
        core.pos = sp;
        core.y = terrain.heightAt(sp.x, sp.y);
        core.yaw = (i * 1.1f);
        core.hp = GameData::instance().unit(UnitType::CommandCore).maxHp;
        core.maxHp = core.hp;
        core.buildAnim = 1.0f;
        core.alive = true;
        ps.coreEntityId = core.id;

        entities.push_back(core);
        players.push_back(std::move(ps));
    }

    if (players.empty()) {
        PlayerState fallback;
        fallback.id = 0;
        fallback.cfg.kind = PlayerKind::Human;
        fallback.energy = STARTING_ENERGY;
        fallback.fog.assign(Terrain::GRID * Terrain::GRID, 1.0f);
        players.push_back(fallback);
    }

    currentTurnPlayer = 0;
    generationLeadPlayer = 0;
    updateWind();
    recomputeAllFog();
    turnClock = config.turnTimeSec > 0 ? static_cast<float>(config.turnTimeSec) : 9999.0f;
    pendingAudio.push_back({"bridge_welcome", "", -1});
}

void GameState::updateWind() {
    if (config.windMode == 0) {
        solarWind = {0.0f, 0.0f};
        return;
    }
    XorShift64 rng(static_cast<uint64_t>(config.seed) ^ (static_cast<uint64_t>(roundNumber) * 0x9E3779B9ULL));
    float ang = rng.range(0.0f, TAU);
    float mag = (config.windMode == 1) ? rng.range(1.2f, 4.2f) : rng.range(4.5f, 9.2f);
    solarWind = {std::cos(ang) * mag, std::sin(ang) * mag};
}

const Entity* GameState::findEntity(int id) const {
    for (const auto& e : entities) {
        if (e.id == id && e.alive) return &e;
    }
    return nullptr;
}

Entity* GameState::findEntityMut(int id) {
    for (auto& e : entities) {
        if (e.id == id && e.alive) return &e;
    }
    return nullptr;
}

int GameState::activeHumanCount() const {
    int c = 0;
    for (const auto& p : players) if (p.alive && p.cfg.kind == PlayerKind::Human) ++c;
    return c;
}

int GameState::firstHumanId() const {
    for (const auto& p : players) if (p.cfg.kind == PlayerKind::Human) return p.id;
    return 0;
}

std::vector<int> GameState::validLaunchers(int playerId) const {
    std::vector<int> out;
    for (const auto& e : entities) {
        if (!e.alive || e.ownerId != playerId || e.empTurns > 0 || e.virusTurns > 0) continue;
        if (GameData::instance().unit(e.type).isLauncher) out.push_back(e.id);
    }
    return out;
}

bool GameState::canLaunchUnit(int playerId, int launcherId, UnitType t, std::string* outErr) const {
    if (phase != Phase::PlayerAim || playerId != currentTurnPlayer) {
        if (outErr) *outErr = "Not your turn";
        return false;
    }
    if (playerId < 0 || playerId >= static_cast<int>(players.size()) || !players[playerId].alive) {
        if (outErr) *outErr = "Inactive commander";
        return false;
    }
    const auto* e = findEntity(launcherId);
    if (!e || e->ownerId != playerId || !GameData::instance().unit(e->type).isLauncher) {
        if (outErr) *outErr = "Select an active Hub or Bridge";
        return false;
    }
    if (e->empTurns > 0 || e->virusTurns > 0) {
        if (outErr) *outErr = e->virusTurns > 0 ? "Launcher offline (Virus)" : "Launcher offline (EMP)";
        return false;
    }
    const UnitDef& lDef = GameData::instance().unit(e->type);
    const UnitDef& def = GameData::instance().unit(t);
    if (t == UnitType::CommandCore) {
        if (outErr) *outErr = "Cannot build Command Hub";
        return false;
    }
    if (def.cost == 5 && !config.enable5eUnits) {
        if (outErr) *outErr = "5E playtest units disabled";
        return false;
    }
    // Weapons-only hubs (Offense Hub, Siege Mortar Hub) can ONLY launch weapons
    if (!lDef.canBuildStructures && !def.isWeapon) {
        if (outErr) *outErr = lDef.name + " can only launch weapons";
        return false;
    }
    if (players[playerId].energy < def.cost) {
        if (outErr) *outErr = "Insufficient Energy (need " + std::to_string(def.cost) + ")";
        return false;
    }
    return true;
}

Vec3 GameState::computeLaunchVelocity(int launcherId, float aimAngleRad, float power01, UnitType payloadType) const {
    const auto* e = findEntity(launcherId);
    float rangeMax = 26.0f;
    if (e) rangeMax = GameData::instance().unit(e->type).launchRange;
    const UnitDef& pDef = GameData::instance().unit(payloadType);
    float p = clampf(power01, 0.12f, 1.0f);

    // Custom weight per item (lighter items fly further, heavier structures fly shorter);
    // Flare engages its rocket thruster to fly 75% further in the exact same flight time!
    bool isFlare = (payloadType == UnitType::Flare);
    float weightMult = isFlare ? 1.0f : (1.0f / std::max(0.45f, pDef.weight));
    float baseTargetDist = lerpf(3.8f, rangeMax * weightMult, p);

    bool isMortar = (e && e->type == UnitType::MortarHub);
    float baseElev = isMortar ? 1.05f : (PI * 0.25f); // 60 deg steep mortar arc vs 45 deg standard
    float maxElev  = isMortar ? 1.32f : 1.26f;
    float elevRad  = baseElev;
    if (e && payloadType != UnitType::BunkerBuster) {
        float launchY = e->y + 1.3f;
        float dirX = std::cos(aimAngleRad);
        float dirZ = std::sin(aimAngleRad);
        static constexpr float sampleDists[5] = {1.8f, 3.4f, 5.2f, 7.5f, 10.0f};
        float maxWallSlope = 0.0f;
        for (float d : sampleDists) {
            float sx = wrapCoord(e->pos.x + dirX * d, terrain.worldSize);
            float sz = wrapCoord(e->pos.y + dirZ * d, terrain.worldSize);
            float sh = terrain.heightAt(sx, sz);
            float slope = (sh + 0.70f - launchY) / d;
            if (slope > maxWallSlope) maxWallSlope = slope;
        }
        float wallFactor = smoothstep(0.45f, 1.85f, maxWallSlope);
        float desiredWallElev = std::max(baseElev, std::atan(std::max(0.0f, maxWallSlope) * 1.28f) + 0.14f);
        float elevFromWall = lerpf(baseElev, desiredWallElev, wallFactor);
        float elevFromDepth = baseElev + smoothstep(-0.5f, -4.5f, e->y) * 0.36f;
        elevRad = clampf(std::max(elevFromWall, elevFromDepth), baseElev, maxElev);
    }

    float sin2e = std::max(0.32f, std::sin(2.0f * elevRad));
    float targetDist = isMortar ? baseTargetDist : (baseTargetDist * lerpf(1.0f, sin2e, 0.55f));
    float speed = std::sqrt(targetDist * GRAVITY / sin2e);
    float horiz = speed * std::cos(elevRad) * (isFlare ? 1.75f : 1.0f);
    float vert  = speed * std::sin(elevRad);
    return {std::cos(aimAngleRad) * horiz, vert, std::sin(aimAngleRad) * horiz};
}

std::vector<Vec3> GameState::previewArc(int launcherId, float aimAngleRad, float power01, int steps, UnitType payloadType) const {
    std::vector<Vec3> pts;
    const auto* e = findEntity(launcherId);
    if (!e) return pts;
    Vec3 vel = computeLaunchVelocity(launcherId, aimAngleRad, power01, payloadType);
    Vec3 relPos{e->pos.x, e->y + 1.25f, e->pos.y};
    float totalT = (2.0f * vel.y) / GRAVITY + 0.65f;
    float dt = totalT / static_cast<float>(steps);
    pts.reserve(steps + 1);
    pts.push_back(relPos);
    for (int i = 0; i < steps; ++i) {
        vel.y -= GRAVITY * dt;
        relPos += vel * dt;
        float h = terrain.heightAt(relPos.x, relPos.z);
        bool overBridge = isSupportedByBridge({relPos.x, relPos.z});
        const bool isStruct = !GameData::instance().unit(payloadType).isWeapon &&
                              payloadType != UnitType::Repair && payloadType != UnitType::Reclaim &&
                              payloadType != UnitType::Flare && payloadType != UnitType::Thumper &&
                              payloadType != UnitType::Mine;
        if (terrain.isUnderwater(relPos.x, relPos.z)) {
            if (payloadType == UnitType::Bridge || (!isStruct && !overBridge)) {
                h = std::max(h, terrain.liquidSurfaceAt(relPos.x, relPos.z));
            } else if (overBridge && payloadType != UnitType::Scout && payloadType != UnitType::BunkerBuster) {
                h = std::max(h, terrain.liquidSurfaceAt(relPos.x, relPos.z) + 0.18f);
            }
        } else if (isStruct && payloadType != UnitType::Bridge && payloadType != UnitType::Scout &&
                   payloadType != UnitType::BunkerBuster && overBridge) {
            h = std::max(h, terrain.liquidSurfaceAt(relPos.x, relPos.z) + 0.18f);
        }
        if (relPos.y <= h && i > 2) {
            relPos.y = h;
            pts.push_back(relPos);
            break;
        }
        pts.push_back(relPos);
    }
    return pts;
}

static float distPtSeg2D(Vec2 p, Vec2 a, Vec2 b) {
    Vec2 ab = b - a;
    float l2 = ab.lenSq();
    if (l2 < 1e-6f) return (p - a).len();
    float t = clampf(dot(p - a, ab) / l2, 0.0f, 1.0f);
    return (p - (a + ab * t)).len();
}

static bool segsIntersectOrClose2D(Vec2 a, Vec2 b, Vec2 c, Vec2 d, float minClearance) {
    auto ccw = [](Vec2 u, Vec2 v, Vec2 w) {
        return (v.x - u.x) * (w.y - u.y) - (v.y - u.y) * (w.x - u.x);
    };
    float d1 = ccw(c, d, a), d2 = ccw(c, d, b);
    float d3 = ccw(a, b, c), d4 = ccw(a, b, d);
    if (((d1 > 0 && d2 < 0) || (d1 < 0 && d2 > 0)) &&
        ((d3 > 0 && d4 < 0) || (d3 < 0 && d4 > 0))) {
        return true;
    }
    if (distPtSeg2D(c, a, b) < minClearance || distPtSeg2D(d, a, b) < minClearance ||
        distPtSeg2D(a, c, d) < minClearance || distPtSeg2D(b, c, d) < minClearance) {
        return true;
    }
    return false;
}

bool GameState::isSupportedByBridge(Vec2 pos) const {
    for (const auto& e : entities) {
        if (e.alive && e.type == UnitType::Bridge) {
            if (wrapDist2D(e.pos, pos, terrain.worldSize) <= 3.2f) return true;
        }
    }
    return false;
}

bool GameState::tetherCrossesWater(Vec2 a, Vec2 b) const {
    float ws = terrain.worldSize;
    Vec2 delta = wrapDelta2D(a, b, ws);
    float segLen = delta.len();
    if (segLen < 1e-4f) return false;
    // Bridges give bounded grace (~6.5u unsupported water vs 3.5u baseline) so
    // shore/bridge gaps forgive slight misses without letting tethers cross huge oceans.
    float maxUnsupportedWater = (isSupportedByBridge(a) || isSupportedByBridge(b)) ? 6.5f : 3.5f;
    const int steps = 48;
    float stepLen = segLen / static_cast<float>(steps);
    float unsupportedWaterLen = 0.0f;
    for (int i = 1; i <= steps; ++i) {
        float t = static_cast<float>(i) / static_cast<float>(steps);
        float px = wrapCoord(a.x + delta.x * t, ws);
        float pz = wrapCoord(a.y + delta.y * t, ws);
        if (terrain.waterDepthAt(px, pz) > 0.14f && !isSupportedByBridge({px, pz})) {
            unsupportedWaterLen += stepLen;
            if (unsupportedWaterLen > maxUnsupportedWater) return true;
        }
    }
    return false;
}

bool GameState::wouldCordCross(int launcherId, Vec2 destPos, std::string* outReason) const {
    const Entity* launcher = findEntity(launcherId);
    if (!launcher || !launcher->alive) {
        if (outReason) *outReason = "No active launcher";
        return true;
    }
    float ws = terrain.worldSize;
    Vec2 B = wrapDelta2D(launcher->pos, destPos, ws);
    float bLen = B.len();
    if (bLen < 0.25f) {
        if (outReason) *outReason = "Destination too close";
        return true;
    }
    float maxR = GameData::instance().unit(launcher->type).launchRange;
    if (bLen > maxR + 2.2f) {
        if (outReason) *outReason = "Tether overstretched";
        return true;
    }
    if (tetherCrossesWater(launcher->pos, destPos)) {
        if (outReason) *outReason = "Water blocks tether";
        return true;
    }

    for (const auto& e : entities) {
        if (!e.alive || e.parentId < 0) continue;
        const Entity* par = findEntity(e.parentId);
        if (!par || !par->alive) continue;

        if (par->id == launcherId || e.id == launcherId) {
            Vec2 other = (par->id == launcherId)
                ? wrapDelta2D(launcher->pos, e.pos, ws)
                : wrapDelta2D(launcher->pos, par->pos, ws);
            if (other.lenSq() > 0.04f) {
                float cosAng = dot(B.normalized(), other.normalized());
                if (cosAng > 0.970f) {
                    if (outReason) *outReason = "Tether overlaps existing line";
                    return true;
                }
            }
        } else {
            Vec2 midWorld{wrapCoord(launcher->pos.x + B.x * 0.5f, ws),
                          wrapCoord(launcher->pos.y + B.y * 0.5f, ws)};
            Vec2 C = wrapDelta2D(midWorld, par->pos, ws) + B * 0.5f;
            Vec2 D = C + wrapDelta2D(par->pos, e.pos, ws);
            if (segsIntersectOrClose2D({0.0f, 0.0f}, B, C, D, 0.45f)) {
                if (outReason) *outReason = "Tether crossed existing line";
                return true;
            }
        }
    }

    for (const auto& k : entities) {
        if (!k.alive || k.id == launcherId || k.type == UnitType::Scout || k.type == UnitType::Flare || k.type == UnitType::Bridge) continue;
        Vec2 P = wrapDelta2D(launcher->pos, k.pos, ws);
        if (distPtSeg2D(P, {0.0f, 0.0f}, B) < 1.35f) {
            if (outReason) *outReason = "Tether blocked by structure";
            return true;
        }
    }
    return false;
}

AimBlockInfo GameState::checkAimBlock(int launcherId, UnitType t, float aimAngleRad) const {
    AimBlockInfo info;
    const UnitDef& def = GameData::instance().unit(t);
    if (!def.requiresTether) return info;

    const Entity* launcher = findEntity(launcherId);
    if (!launcher || !launcher->alive) {
        info.blocked = true;
        info.reason = "NO ACTIVE LAUNCHER";
        return info;
    }

    float ws = terrain.worldSize;
    float maxR = GameData::instance().unit(launcher->type).launchRange;
    Vec2 dir{std::cos(aimAngleRad), std::sin(aimAngleRad)};
    Vec2 rayEnd = dir * maxR;
    Vec2 midWorld{wrapCoord(launcher->pos.x + rayEnd.x * 0.5f, ws),
                  wrapCoord(launcher->pos.y + rayEnd.y * 0.5f, ws)};

    float bestHardDist = 1e9f;
    float bestWarnDist = 1e9f;

    auto recordCandidate = [&](bool isHardBlock, float dist, Vec2 pt, int entId, const char* reason) {
        if (isHardBlock) {
            if (!info.blocked || dist < bestHardDist) {
                bestHardDist = dist;
                info.blocked = true;
                info.hasCrossing = true;
                info.blockDist = dist;
                info.blockPoint = pt;
                info.blockEntityId = entId;
                info.reason = reason;
            }
        } else if (!info.blocked && dist < bestWarnDist) {
            bestWarnDist = dist;
            info.hasCrossing = true;
            info.blockDist = dist;
            info.blockPoint = pt;
            info.blockEntityId = entId;
            info.reason = reason;
        }
    };

    // 1. Check all existing conduits (adjacent 14 deg clearance + non-adjacent ray intersection)
    for (const auto& e : entities) {
        if (!e.alive || e.parentId < 0) continue;
        const Entity* par = findEntity(e.parentId);
        if (!par || !par->alive) continue;

        if (par->id == launcherId || e.id == launcherId) {
            Vec2 other = (par->id == launcherId)
                ? wrapDelta2D(launcher->pos, e.pos, ws)
                : wrapDelta2D(launcher->pos, par->pos, ws);
            float otherLen = other.len();
            if (otherLen > 0.2f) {
                Vec2 otherDir = other / otherLen;
                float cosAng = dot(dir, otherDir);
                if (cosAng > 0.970f) {
                    float markD = std::min(3.2f, otherLen * 0.65f);
                    Vec2 pt{wrapCoord(launcher->pos.x + otherDir.x * markD, ws),
                            wrapCoord(launcher->pos.y + otherDir.y * markD, ws)};
                    recordCandidate(true, 3.2f, pt, e.id, "BLOCKED BY ENERGY CONDUIT");
                }
            }
        } else {
            Vec2 C = wrapDelta2D(midWorld, par->pos, ws) + rayEnd * 0.5f;
            Vec2 D = C + wrapDelta2D(par->pos, e.pos, ws);
            Vec2 seg = D - C;
            float bestHitT = 1e9f;

            float denom = dir.x * seg.y - dir.y * seg.x;
            if (std::abs(denom) > 1e-5f) {
                float hitT = (C.x * seg.y - C.y * seg.x) / denom;
                float u = (C.x * dir.y - C.y * dir.x) / denom;
                if (hitT >= 0.2f && hitT <= maxR && u >= -0.02f && u <= 1.02f) {
                    bestHitT = std::min(bestHitT, hitT);
                }
            }
            // Endpoint proximity clearance check along ray
            const Vec2 ends[2] = {C, D};
            for (const Vec2& ep : ends) {
                float proj = dot(ep, dir);
                if (proj >= 0.2f && proj <= maxR) {
                    float lat = std::abs(ep.x * dir.y - ep.y * dir.x);
                    if (lat < 0.45f) bestHitT = std::min(bestHitT, proj);
                }
            }
            if (bestHitT <= maxR) {
                Vec2 pt{wrapCoord(launcher->pos.x + dir.x * bestHitT, ws),
                        wrapCoord(launcher->pos.y + dir.y * bestHitT, ws)};
                bool hard = (bestHitT < 5.0f);
                recordCandidate(hard, bestHitT, pt, e.id, "ENERGY CONDUIT IN PATH");
            }
        }
    }

    // 2. Immediate blocking ground structures (skip sky Recon Balloons)
    for (const auto& k : entities) {
        if (!k.alive || k.id == launcherId || k.type == UnitType::Scout || k.type == UnitType::Flare || k.type == UnitType::Bridge) continue;
        Vec2 P = wrapDelta2D(launcher->pos, k.pos, ws);
        float along = dot(P, dir);
        if (along > 0.2f && along < 3.8f) {
            float lateral = std::abs(P.x * dir.y - P.y * dir.x);
            if (lateral < 1.35f) {
                recordCandidate(true, along, k.pos, k.id, "BLOCKED BY STRUCTURE");
            }
        }
    }

    // 3. Blue water crossing warning along tether ray (purple Energy Pools remain valid!)
    Vec2 aimEnd{wrapCoord(launcher->pos.x + dir.x * maxR, ws),
                wrapCoord(launcher->pos.y + dir.y * maxR, ws)};
    if (tetherCrossesWater(launcher->pos, aimEnd)) {
        for (int i = 1; i <= 48; ++i) {
            float dStep = (static_cast<float>(i) / 48.0f) * maxR;
            Vec2 pt{wrapCoord(launcher->pos.x + dir.x * dStep, ws),
                    wrapCoord(launcher->pos.y + dir.y * dStep, ws)};
            if (terrain.waterDepthAt(pt.x, pt.y) > 0.14f && !isSupportedByBridge(pt)) {
                recordCandidate(false, dStep, pt, -1, "WATER BLOCKS TETHER");
                break;
            }
        }
    }

    return info;
}

bool GameState::executeCommand(const TurnCmd& cmd) {
    if (phase != Phase::PlayerAim || cmd.playerId != currentTurnPlayer) return false;
    lastEventNotice.clear();

    if (cmd.kind == TurnCmd::EndTurn) {
        TurnCmd recorded = cmd;
        recorded.seq = nextCmdSeq++;
        replay.commands.push_back(recorded);
        players[cmd.playerId].passedRound = true;
        advanceNextTurn();
        return true;
    }

    if (cmd.kind == TurnCmd::RedeemCapacitor) {
        Entity* cap = findEntityMut(cmd.launcherId);
        if (!cap || cap->ownerId != cmd.playerId || cap->type != UnitType::Capacitor ||
            cap->empTurns > 0 || cap->virusTurns > 0 || cap->storedEnergy <= 0) {
            lastEventNotice = "NO STORED ENERGY TO REDEEM";
            pendingAudio.push_back({"ui_error", "", cmd.playerId});
            return false;
        }
        TurnCmd recorded = cmd;
        recorded.seq = nextCmdSeq++;
        replay.commands.push_back(recorded);
        int gained = cap->storedEnergy;
        cap->storedEnergy = 0;
        cap->hitFlash = 0.8f;
        players[cmd.playerId].energy += gained;
        players[cmd.playerId].stats.energyHarvested += gained;
        spawnParticles({cap->pos.x, cap->y + 0.8f, cap->pos.y}, {0.35f, 0.96f, 1.0f}, 20, 6.0f);
        pendingAudio.push_back({"tether_lock", "", cmd.playerId});
        lastEventNotice = "REDEEMED +" + std::to_string(gained) + "E FROM CAPACITOR";
        advanceNextTurn();
        return true;
    }

    UnitType t = static_cast<UnitType>(clampi(cmd.unitTypeIdx, 1, static_cast<int>(UnitType::Count) - 1));
    std::string err;
    if (!canLaunchUnit(cmd.playerId, cmd.launcherId, t, &err)) {
        lastEventNotice = err;
        pendingAudio.push_back({"ui_error", "", cmd.playerId});
        return false;
    }

    const UnitDef& def = GameData::instance().unit(t);
    if (def.requiresTether) {
        AimBlockInfo blk = checkAimBlock(cmd.launcherId, t, cmd.aimAngleRad);
        if (blk.blocked) {
            lastEventNotice = blk.reason;
            pendingAudio.push_back({"ui_error", "", cmd.playerId});
            return false;
        }
    }

    TurnCmd recorded = cmd;
    recorded.seq = nextCmdSeq++;
    replay.commands.push_back(recorded);

    const Entity* launcher = findEntity(cmd.launcherId);
    players[cmd.playerId].energy -= def.cost;
    players[cmd.playerId].stats.shotsFired += 1;
    if (players[cmd.playerId].energy < 1) {
        players[cmd.playerId].passedRound = true;
    }

    Projectile proj;
    proj.id = nextProjId++;
    proj.type = t;
    proj.ownerId = cmd.playerId;
    proj.launcherId = cmd.launcherId;
    proj.pos = {launcher->pos.x, launcher->y + 1.3f, launcher->pos.y};
    proj.vel = computeLaunchVelocity(cmd.launcherId, cmd.aimAngleRad, cmd.power01, t);
    proj.blastRadius = def.blastRadius;
    proj.damage = def.damage;
    proj.alive = true;
    // Structures & crawlers & mines deploy an entity on landing (Spike is an untethered light orb weapon!)
    proj.createsStructure = (t == UnitType::Bridge || t == UnitType::Mine ||
                             t == UnitType::Flak || t == UnitType::Tower || t == UnitType::Scout ||
                             t == UnitType::Crawler || t == UnitType::Collector || t == UnitType::Shield ||
                             t == UnitType::Cannon || t == UnitType::Hub ||
                             t == UnitType::Pylon || t == UnitType::Capacitor ||
                             t == UnitType::DroneBay || t == UnitType::MortarHub);
    proj.visionMult = (launcher->type == UnitType::MortarHub) ? 2.0f : 1.0f;
    if (t == UnitType::Spike) {
        // Blinding ball of light: 2x normal projectile LoS in flight only
        proj.visionMult = std::max(proj.visionMult, 2.0f);
    }
    if (t == UnitType::BunkerBuster) {
        // Subterranean Tsar launches directly underground and traces an inverse arc up to the surface!
        proj.underground = true;
        proj.risingUp = true;
        proj.pos = {launcher->pos.x, launcher->y - 0.65f, launcher->pos.y};
        proj.vel.y = -std::abs(proj.vel.y);
    } else if (t == UnitType::Flare) {
        float tFlight = (2.0f * std::max(0.1f, proj.vel.y)) / GRAVITY;
        proj.targetXZ = {wrapCoord(proj.pos.x + proj.vel.x * tFlight, terrain.worldSize),
                         wrapCoord(proj.pos.z + proj.vel.z * tFlight, terrain.worldSize)};
    }
    proj.trail.push_back(proj.pos);
    projectiles.push_back(std::move(proj));

    phase = Phase::ProjectileFlight;
    if (t == UnitType::Repair) {
        pendingAudio.push_back({"repair_launch", "", cmd.playerId});
    } else if (def.isWeapon) {
        pendingAudio.push_back({"launch_weapon", "", cmd.playerId});
    } else {
        pendingAudio.push_back({"launch_thump", "", cmd.playerId});
    }
    return true;
}

void GameState::forceEndTurn(int playerId) {
    if (playerId != currentTurnPlayer || phase == Phase::GameOver) return;
    players[playerId].passedRound = true;
    advanceNextTurn();
}

void GameState::step(float dt) {
    dt = clampf(dt, 0.0f, 0.05f);

    if (terrain.waterFlowTimer > 0.0f) {
        terrain.stepWaterFlow(dt, 6);
        terrain.waterFlowTimer = std::max(0.0f, terrain.waterFlowTimer - dt);
        for (size_t i = 0; i < players.size(); ++i) {
            if (players[i].alive) recomputeTetherConnectivity(static_cast<int>(i), -1);
        }
    }

    for (auto& fz : flareZones) fz.age += dt;
    for (auto& bt : burningTethers) bt.age += dt;
    burningTethers.erase(std::remove_if(burningTethers.begin(), burningTethers.end(),
        [](const BurningTether& bt) { return bt.age >= bt.duration; }), burningTethers.end());

    for (auto& e : entities) {
        if (e.buildAnim < 1.0f) e.buildAnim = std::min(1.0f, e.buildAnim + dt * 3.8f);
        if (e.hitFlash > 0.0f) e.hitFlash = std::max(0.0f, e.hitFlash - dt * 3.5f);
        if (e.alive && e.type == UnitType::Scout) {
            e.y = balloonObjectiveYAt(e.pos.x, e.pos.y);
        } else if (e.alive && (e.type == UnitType::Bridge ||
                   (e.type == UnitType::Collector && (e.linkedVentIdx >= 0 || terrain.isInEnergyPool(e.pos.x, e.pos.y))))) {
            e.y = terrain.liquidSurfaceAt(e.pos.x, e.pos.y);
        }
    }
    for (auto& ex : explosions) ex.age += dt;
    explosions.erase(std::remove_if(explosions.begin(), explosions.end(),
        [](const FxExplosion& ex) { return ex.age >= ex.duration; }), explosions.end());
    for (auto& b : beams) b.age += dt;
    beams.erase(std::remove_if(beams.begin(), beams.end(),
        [](const FxBeam& b) { return b.age >= b.duration; }), beams.end());
    for (auto& pt : particles) {
        pt.age += dt;
        pt.vel.y -= GRAVITY * 0.45f * dt;
        pt.pos += pt.vel * dt;
    }
    particles.erase(std::remove_if(particles.begin(), particles.end(),
        [](const FxParticle& p) { return p.age >= p.life; }), particles.end());

    if (phase == Phase::PlayerAim) {
        if (config.turnTimeSec > 0) {
            turnClock -= dt;
            if (turnClock <= 0.0f) {
                turnClock = 0.0f;
                players[currentTurnPlayer].passedRound = true;
                advanceNextTurn();
            }
        }
    } else if (phase == Phase::ProjectileFlight) {
        stepProjectiles(dt);
        recomputeAllFog();
        bool anyAlive = false;
        for (const auto& p : projectiles) if (p.alive) { anyAlive = true; break; }
        if (!anyAlive) {
            projectiles.clear();
            recomputeAllFog();
            checkVictory();
            if (phase != Phase::GameOver) {
                resolveTimer = 0.45f;
                phase = Phase::ResolveDelay;
            }
        }
    } else if (phase == Phase::ResolveDelay) {
        resolveTimer -= dt;
        if (resolveTimer <= 0.0f) {
            advanceNextTurn();
        }
    }
}

void GameState::checkFlakInterception(Projectile& p, std::vector<Projectile>& newlySpawned) {
    if (!p.alive || p.isAaInterceptor || p.underground) return;

    // Avoid firing duplicate AA interceptors at a projectile already being pursued
    for (const auto& existing : projectiles) {
        if (existing.alive && existing.isAaInterceptor && existing.targetProjId == p.id) return;
    }
    for (const auto& existing : newlySpawned) {
        if (existing.alive && existing.isAaInterceptor && existing.targetProjId == p.id) return;
    }

    Vec2 p2{wrapCoord(p.pos.x, terrain.worldSize), wrapCoord(p.pos.z, terrain.worldSize)};
    Entity* bestFlak = nullptr;
    float bestDist = 15.0f;
    for (auto& e : entities) {
        if (!e.alive || e.type != UnitType::Flak || e.empTurns > 0 || e.virusTurns > 0 || e.aaCooldownCycles > 0) continue;
        if (players[e.ownerId].cfg.team == players[p.ownerId].cfg.team) continue;
        float dist = wrapDist2D(e.pos, p2, terrain.worldSize);
        if (dist <= bestDist && p.pos.y > e.y + 0.6f) {
            bestDist = dist;
            bestFlak = &e;
        }
    }
    if (!bestFlak) return;

    bestFlak->aaCooldownCycles = 2; // Down on attacker's next turn (1x), back up on attacker's 2nd turn (2x)!
    bestFlak->aaTriggeredBy = p.ownerId;
    bestFlak->hitFlash = 0.65f;

    // Launch a real high-speed interceptor missile (2x default Bomb launch speed ~17 u/s = 34 u/s)
    // Launches straight up, then curves 90 degrees to intercept the target projectile!
    Projectile aa;
    aa.id = nextProjId++;
    aa.type = UnitType::Flak;
    aa.isAaInterceptor = true;
    aa.targetProjId = p.id;
    aa.ownerId = bestFlak->ownerId;
    aa.launcherId = bestFlak->id;
    aa.pos = {bestFlak->pos.x, bestFlak->y + 1.45f, bestFlak->pos.y};
    aa.aaCruiseSpeed = 34.0f;
    aa.vel = {0.0f, aa.aaCruiseSpeed, 0.0f};
    aa.aaAscendTimer = 0.0f;
    aa.blastRadius = 1.5f;
    aa.damage = 0;
    aa.alive = true;
    aa.createsStructure = false;
    aa.trail.push_back(aa.pos);
    newlySpawned.push_back(std::move(aa));

    spawnParticles({bestFlak->pos.x, bestFlak->y + 1.45f, bestFlak->pos.y}, {1.0f, 0.78f, 0.35f}, 10, 4.8f);
    pendingAudio.push_back({"missile_whoosh", "", bestFlak->ownerId});
}

void GameState::stepProjectiles(float dt) {
    constexpr int SUBS = 3;
    float subDt = dt / SUBS;
    std::vector<Projectile> newlySpawned;

    for (auto& p : projectiles) {
        if (!p.alive) continue;
        for (int s = 0; s < SUBS && p.alive; ++s) {
            p.age += subDt;

            // Anti-Air Interceptor Missile: launches straight up, then curves 90 degrees to intercept its target
            if (p.isAaInterceptor) {
                p.aaAscendTimer += subDt;
                if (p.age >= 2.5f) {
                    p.alive = false;
                    explosions.push_back({p.pos, 1.3f, 0.0f, 0.25f, {1.0f, 0.65f, 0.30f}});
                    break;
                }
                Projectile* tgt = nullptr;
                for (auto& cand : projectiles) {
                    if (cand.alive && cand.id == p.targetProjId) { tgt = &cand; break; }
                }
                if (!tgt) {
                    // Target already hit/detonated (AA was baited) -> harmless mid-air self-destruct
                    if (p.aaAscendTimer >= 0.16f) {
                        p.alive = false;
                        explosions.push_back({p.pos, 1.4f, 0.0f, 0.28f, {1.0f, 0.70f, 0.35f}});
                        spawnParticles(p.pos, {1.0f, 0.75f, 0.40f}, 8, 4.5f);
                        break;
                    }
                    p.pos += p.vel * subDt;
                    p.pos.x = wrapCoord(p.pos.x, terrain.worldSize);
                    p.pos.z = wrapCoord(p.pos.z, terrain.worldSize);
                    continue;
                }

                Vec3 prevPos = p.pos;
                if (p.aaAscendTimer < 0.14f) {
                    // Straight-up vertical launch phase
                    p.vel = {0.0f, p.aaCruiseSpeed, 0.0f};
                } else {
                    // Smooth 90-degree curve into homing intercept
                    Vec3 toTgt{
                        wrapDelta(p.pos.x, tgt->pos.x, terrain.worldSize),
                        tgt->pos.y - p.pos.y,
                        wrapDelta(p.pos.z, tgt->pos.z, terrain.worldSize)
                    };
                    float distNow = toTgt.len();
                    float leadT = clampf((distNow / std::max(1.0f, p.aaCruiseSpeed)) * 0.35f, 0.0f, 0.14f);
                    Vec3 aimDelta = toTgt + tgt->vel * leadT;
                    Vec3 desiredDir = (aimDelta.lenSq() > 1e-6f) ? aimDelta.normalized() : Vec3{0.0f, 1.0f, 0.0f};
                    Vec3 curDir = (p.vel.lenSq() > 1e-6f) ? p.vel.normalized() : Vec3{0.0f, 1.0f, 0.0f};
                    float dDot = clampf(dot(curDir, desiredDir), -1.0f, 1.0f);
                    float ang = std::acos(dDot);
                    float maxTurn = 14.5f * subDt; // ~0.11s for a crisp 90-degree turn
                    Vec3 newDir = desiredDir;
                    if (ang > maxTurn && ang > 1e-4f) {
                        float frac = maxTurn / ang;
                        newDir = (curDir * (1.0f - frac) + desiredDir * frac).normalized();
                    }
                    p.vel = newDir * p.aaCruiseSpeed;
                }

                Vec3 stepMove = p.vel * subDt;
                p.pos += stepMove;
                p.pos.x = wrapCoord(p.pos.x, terrain.worldSize);
                p.pos.z = wrapCoord(p.pos.z, terrain.worldSize);

                // Swept segment-to-point 3D physical intercept check against target
                Vec3 relTgt{
                    wrapDelta(prevPos.x, tgt->pos.x, terrain.worldSize),
                    tgt->pos.y - prevPos.y,
                    wrapDelta(prevPos.z, tgt->pos.z, terrain.worldSize)
                };
                float segLenSq = stepMove.lenSq();
                float projT = (segLenSq > 1e-6f) ? clampf(dot(relTgt, stepMove) / segLenSq, 0.0f, 1.0f) : 0.0f;
                Vec3 closest = stepMove * projT;
                float interceptDist = (relTgt - closest).len();
                if (interceptDist <= 1.25f) {
                    Vec3 hitP = tgt->pos;
                    tgt->alive = false;
                    p.alive = false;
                    explosions.push_back({hitP, 2.4f, 0.0f, 0.45f, {1.0f, 0.55f, 0.2f}});
                    spawnParticles(hitP, {1.0f, 0.7f, 0.3f}, 18, 7.5f);
                    pendingAudio.push_back({"explosion_small", "", p.ownerId});
                    lastEventNotice = "INTERCEPTED BY ANTI-AIR";
                    break;
                }

                if (p.aaAscendTimer >= 0.18f && p.pos.y <= terrain.heightAt(p.pos.x, p.pos.z)) {
                    p.alive = false;
                    explosions.push_back({p.pos, 1.2f, 0.0f, 0.25f, {1.0f, 0.65f, 0.30f}});
                    break;
                }
                continue;
            }

            // Hard anti-softlock failsafe: no non-underground projectile can ever orbit or hang indefinitely!
            if (!p.underground && p.age >= 6.5f) {
                p.alive = false;
                spawnImpact(p, p.pos);
                break;
            }

            // Subterranean Tsar (BunkerBuster): starts underground and follows an inverse arc up to the surface!
            if (p.underground) {
                p.undergroundTimer += subDt;
                // Inverted gravity: dives down deep, bottoms out at midpoint, then arcs UPWARD to breach the surface!
                p.vel.y += GRAVITY * subDt;
                p.pos += p.vel * subDt;
                p.pos.x = wrapCoord(p.pos.x, terrain.worldSize);
                p.pos.z = wrapCoord(p.pos.z, terrain.worldSize);
                float surfH = terrain.heightAt(p.pos.x, p.pos.z);
                if ((p.undergroundTimer >= 0.25f && p.vel.y > 0.0f && p.pos.y >= surfH) || p.undergroundTimer >= 6.5f) {
                    p.pos.y = surfH;
                    p.alive = false;
                    spawnImpact(p, p.pos);
                    break;
                }
                continue;
            }

            // Item #5: Flare Rocket (+75% range, same flight time) -> brief nose-up apex -> mid-air burst into raining ashes/embers
            if (p.type == UnitType::Flare) {
                if (!p.flareHovering) {
                    p.vel.x += solarWind.x * WIND_ACCEL_SCALE * subDt;
                    p.vel.z += solarWind.y * WIND_ACCEL_SCALE * subDt;
                    p.vel.y -= GRAVITY * subDt;
                    p.pos += p.vel * subDt;
                    p.pos.x = wrapCoord(p.pos.x, terrain.worldSize);
                    p.pos.z = wrapCoord(p.pos.z, terrain.worldSize);
                    Vec2 p2{p.pos.x, p.pos.z};
                    if ((p.vel.y <= 0.4f && p.age >= 0.35f) || wrapDist2D(p2, p.targetXZ, terrain.worldSize) <= 1.5f) {
                        p.flareHovering = true;
                        p.flareHoverTimer = 0.0f;
                    }
                } else {
                    p.flareHoverTimer += subDt;
                    p.vel.x = lerpf(p.vel.x, 0.0f, 7.0f * subDt);
                    p.vel.z = lerpf(p.vel.z, 0.0f, 7.0f * subDt);
                    p.vel.y = lerpf(p.vel.y, 0.30f, 8.0f * subDt);
                    p.pos += p.vel * subDt;
                    p.pos.x = wrapCoord(p.pos.x, terrain.worldSize);
                    p.pos.z = wrapCoord(p.pos.z, terrain.worldSize);
                    if (p.flareHoverTimer >= 0.30f) {
                        p.alive = false;
                        Vec2 h2{p.pos.x, p.pos.z};
                        flareZones.push_back({h2, terrain.liquidSurfaceAt(h2.x, h2.y), 20.0f, p.ownerId, 2, 0.0f});
                        explosions.push_back({p.pos, 2.25f, 0.0f, 0.75f, {1.0f, 0.78f, 0.28f}});
                        spawnParticles(p.pos, {1.0f, 0.68f, 0.20f}, 36, 7.5f);
                        pendingAudio.push_back({"ui_deploy", "", p.ownerId});
                        break;
                    }
                }
                continue;
            }

            // Items #6 & #8: Recon Balloon flies further on a natural arc and settles cleanly at objective altitude!
            if (p.type == UnitType::Scout) {
                p.vel.x += solarWind.x * WIND_ACCEL_SCALE * subDt;
                p.vel.z += solarWind.y * WIND_ACCEL_SCALE * subDt;
                p.vel.y -= GRAVITY * subDt;
                p.pos += p.vel * subDt;
                p.pos.x = wrapCoord(p.pos.x, terrain.worldSize);
                p.pos.z = wrapCoord(p.pos.z, terrain.worldSize);
                checkFlakInterception(p, newlySpawned);
                if (!p.alive) break;
                float objY = balloonObjectiveYAt(p.pos.x, p.pos.z);
                if (p.vel.y <= 0.0f && p.pos.y <= objY) {
                    p.pos.y = objY;
                    p.alive = false;
                    spawnImpact(p, p.pos);
                    break;
                }
                continue;
            }

            p.vel.x += solarWind.x * WIND_ACCEL_SCALE * subDt;
            p.vel.z += solarWind.y * WIND_ACCEL_SCALE * subDt;
            p.vel.y -= GRAVITY * subDt;

            // Items #5 & #6: Tesla Pylon smooth inverse-distance magnetic pull within 8.0u (no hard wall, no infinite orbit!)
            p.attractedByPylonId = -1;
            if (!p.createsStructure && (p.type == UnitType::Shell || p.type == UnitType::Missile ||
                                        p.type == UnitType::Virus || p.type == UnitType::Emp ||
                                        p.type == UnitType::Leech || p.type == UnitType::Cluster ||
                                        p.type == UnitType::BunkerBuster || p.type == UnitType::Spike)) {
                Vec2 p2{wrapCoord(p.pos.x, terrain.worldSize), wrapCoord(p.pos.z, terrain.worldSize)};
                float bestPD = 8.0f;
                int bestPyId = -1;
                Vec2 pyDelta{};
                for (const auto& py : entities) {
                    if (!py.alive || py.type != UnitType::Pylon || py.empTurns > 0 || py.virusTurns > 0) continue;
                    float d = wrapDist2D(p2, py.pos, terrain.worldSize);
                    if (d < bestPD && d > 0.25f) {
                        bestPD = d;
                        bestPyId = py.id;
                        pyDelta = wrapDelta2D(p2, py.pos, terrain.worldSize);
                    }
                }
                if (bestPyId > 0) {
                    p.attractedByPylonId = bestPyId;
                    Vec2 pullDir = pyDelta.normalized();
                    float t = clampf(1.0f - bestPD / 8.0f, 0.0f, 1.0f);
                    float pullStrength = 9.0f + 34.0f * t * t;
                    p.vel.x += pullDir.x * pullStrength * subDt;
                    p.vel.z += pullDir.y * pullStrength * subDt;
                    if (bestPD < 3.0f) {
                        p.vel.y -= pullStrength * 0.25f * subDt;
                    }
                    float hSpd = std::sqrt(p.vel.x * p.vel.x + p.vel.z * p.vel.z);
                    if (hSpd > 20.0f) {
                        float sc = 20.0f / hSpd;
                        p.vel.x *= sc;
                        p.vel.z *= sc;
                    }
                }
            }

            // Guided Missile terminal homing in 3D (capped climb & age limit so Missile+Tesla NEVER softlocks!)
            if (p.type == UnitType::Missile && p.attractedByPylonId < 0) {
                Vec2 p2{wrapCoord(p.pos.x, terrain.worldSize), wrapCoord(p.pos.z, terrain.worldSize)};
                float bestScoreD = 1e9f;
                Vec3 steerDir3D{};
                bool foundTarget = false;
                bool targetIsBalloon = false;
                for (const auto& e : entities) {
                    if (!e.alive || e.stealth) continue;
                    if (players[e.ownerId].cfg.team == players[p.ownerId].cfg.team) continue;
                    if (visibilityAt(p.ownerId, e.pos) < 0.3f) continue;

                    Vec2 d2 = wrapDelta2D(p2, e.pos, terrain.worldSize);
                    if (e.type == UnitType::Scout && p.age < 3.2f) {
                        float dy = e.y - p.pos.y;
                        float d3 = std::sqrt(d2.x * d2.x + dy * dy + d2.y * d2.y);
                        if (d3 <= 14.5f && d3 > 0.3f && d3 < bestScoreD) {
                            bestScoreD = d3;
                            steerDir3D = Vec3{d2.x, dy, d2.y}.normalized();
                            foundTarget = true;
                            targetIsBalloon = true;
                        }
                    } else if (e.type != UnitType::Scout && p.vel.y < 1.5f) {
                        float d2Len = d2.len();
                        if (d2Len < 12.0f && d2Len > 0.3f && d2Len < bestScoreD) {
                            bestScoreD = d2Len;
                            steerDir3D = Vec3{d2.x, (e.y + 0.5f) - p.pos.y, d2.y}.normalized();
                            foundTarget = true;
                            targetIsBalloon = false;
                        }
                    }
                }
                if (foundTarget) {
                    if (targetIsBalloon) {
                        float spd = std::max(13.5f, p.vel.len());
                        p.vel.x = lerpf(p.vel.x, steerDir3D.x * spd, 8.0f * subDt);
                        p.vel.y = std::min(8.5f, lerpf(p.vel.y, steerDir3D.y * spd + GRAVITY * 0.16f, 8.0f * subDt));
                        p.vel.z = lerpf(p.vel.z, steerDir3D.z * spd, 8.0f * subDt);
                    } else {
                        Vec2 horizDir = Vec2{steerDir3D.x, steerDir3D.z}.normalized();
                        p.vel.x = lerpf(p.vel.x, horizDir.x * 11.0f, 4.2f * subDt);
                        p.vel.z = lerpf(p.vel.z, horizDir.y * 11.0f, 4.2f * subDt);
                    }
                }
            }

            p.pos += p.vel * subDt;
            p.pos.x = wrapCoord(p.pos.x, terrain.worldSize);
            p.pos.z = wrapCoord(p.pos.z, terrain.worldSize);

            if (p.type == UnitType::Cluster && !p.splitDone && p.vel.y < 0.2f) {
                p.splitDone = true;
                p.alive = false;
                explosions.push_back({p.pos, 2.5f, 0.0f, 0.35f, {1.0f, 0.85f, 0.3f}});
                spawnParticles(p.pos, {1.0f, 0.85f, 0.35f}, 18, 6.0f);
                pendingAudio.push_back({"explosion_small", "", p.ownerId});
                float hSpd = std::hypot(p.vel.x, p.vel.z);
                float baseYaw = (hSpd > 0.05f) ? std::atan2(p.vel.z, p.vel.x) : 0.0f;
                float speedOut = std::max(hSpd, 4.5f);
                const float angleOffsets[3] = {0.0f, -0.78539816f, 0.78539816f}; // 0, -45 deg, +45 deg
                for (int k = 0; k < 3; ++k) {
                    float a = baseYaw + angleOffsets[k];
                    Projectile sub;
                    sub.id = nextProjId++;
                    sub.type = UnitType::Shell;
                    sub.ownerId = p.ownerId;
                    sub.launcherId = p.launcherId;
                    sub.pos = p.pos;
                    sub.vel = {std::cos(a) * speedOut, p.vel.y * 0.7f + 2.2f, std::sin(a) * speedOut};
                    sub.blastRadius = 1.5f;
                    sub.damage = 1;
                    sub.alive = true;
                    sub.isClusterPellet = true;
                    sub.visionMult = p.visionMult;
                    sub.trail.push_back(sub.pos);
                    newlySpawned.push_back(std::move(sub));
                }
                break;
            }

            checkFlakInterception(p, newlySpawned);
            if (!p.alive) break;

            // Enemy Shield 3D dome surface interception: fries BOTH incoming weapons AND thrown buildings!
            // Direct EMP hit into a Shield dome fries the EMP with ZERO damage to the Shield (must land outside dome!)
            {
                Vec2 p2{p.pos.x, p.pos.z};
                for (auto& sh : entities) {
                    if (!sh.alive || sh.type != UnitType::Shield || sh.empTurns > 0 || sh.virusTurns > 0) continue;
                    if (players[sh.ownerId].cfg.team == players[p.ownerId].cfg.team) continue;
                    if (wrapDist2D(sh.pos, p2, terrain.worldSize) <= 10.5f && p.pos.y <= sh.y + 5.2f) {
                        p.alive = false;
                        if (p.createsStructure && GameData::instance().unit(p.type).requiresTether) {
                            if (const Entity* par = findEntity(p.launcherId)) {
                                Vec3 pcol = GameData::instance().colors()[players[p.ownerId].cfg.colorId % 8].emissive;
                                burningTethers.push_back({par->pos, p2, pcol, 0.0f, 0.72f, true, 1.0f});
                            }
                        }
                        explosions.push_back({p.pos, 3.2f, 0.0f, 0.50f, {0.22f, 0.92f, 1.0f}});
                        spawnParticles(p.pos, {0.28f, 0.96f, 1.0f}, 24, 7.5f);
                        pendingAudio.push_back({"shield_hit", "", sh.ownerId});
                        sh.hitFlash = 1.0f;
                        if (p.type == UnitType::Emp) {
                            lastEventNotice = "EMP FRIED BY ENEMY SHIELD";
                        } else {
                            lastEventNotice = "INTERCEPTED BY ENEMY SHIELD";
                            if (!isTreatyActive()) {
                                int drain = p.createsStructure ? 1 : std::min(2, std::max(1, p.damage / 2));
                                sh.hp -= drain;
                                if (sh.hp <= 0) {
                                    sh.alive = false;
                                    recomputeTetherConnectivity(sh.ownerId, p.ownerId);
                                }
                            }
                        }
                        break;
                    }
                }
            }
            if (!p.alive) break;

            // 3D mid-air direct hit against enemy high-altitude Recon Balloons (skipped during Treaty)
            if (!isTreatyActive()) {
                Vec2 p2{p.pos.x, p.pos.z};
                for (auto& e : entities) {
                    if (!e.alive || e.type != UnitType::Scout) continue;
                    if (players[e.ownerId].cfg.team == players[p.ownerId].cfg.team) continue;
                    Vec2 d2 = wrapDelta2D(p2, e.pos, terrain.worldSize);
                    float dy = e.y - p.pos.y;
                    float dist3D = std::sqrt(d2.x * d2.x + dy * dy + d2.y * d2.y);
                    if (dist3D <= 1.65f) {
                        p.alive = false;
                        int hitDmg = std::max(1, p.damage);
                        e.hp -= hitDmg;
                        e.hitFlash = 1.0f;
                        players[p.ownerId].stats.directHits += 1;
                        explosions.push_back({{e.pos.x, e.y, e.pos.y}, 3.6f, 0.0f, 0.65f, {1.0f, 0.68f, 0.24f}});
                        spawnParticles({e.pos.x, e.y, e.pos.y}, {1.0f, 0.72f, 0.28f}, 24, 8.5f);
                        pendingAudio.push_back({"explosion_small", "", p.ownerId});
                        if (e.hp <= 0) {
                            e.alive = false;
                            players[p.ownerId].stats.targetsWrecked += 1;
                            lastEventNotice = "RECON BALLOON SHOT DOWN";
                        }
                        break;
                    }
                }
            }
            if (!p.alive) break;

            float groundH = terrain.heightAt(p.pos.x, p.pos.z);
            bool overBridge = isSupportedByBridge({p.pos.x, p.pos.z});
            if (terrain.isUnderwater(p.pos.x, p.pos.z)) {
                if (p.type == UnitType::Bridge || (!p.createsStructure && !overBridge)) {
                    groundH = std::max(groundH, terrain.liquidSurfaceAt(p.pos.x, p.pos.z));
                } else if (overBridge && p.type != UnitType::Scout && p.type != UnitType::BunkerBuster) {
                    groundH = std::max(groundH, terrain.liquidSurfaceAt(p.pos.x, p.pos.z) + 0.18f);
                }
            } else if (p.createsStructure && p.type != UnitType::Bridge && p.type != UnitType::Scout &&
                       p.type != UnitType::BunkerBuster && overBridge) {
                groundH = std::max(groundH, terrain.liquidSurfaceAt(p.pos.x, p.pos.z) + 0.18f);
            }
            if (p.pos.y <= groundH) {
                p.pos.y = groundH;
                p.alive = false;
                spawnImpact(p, p.pos);
                break;
            }
        }
        if (p.alive) {
            if (p.trail.empty() || wrapDist2D({p.trail.back().x, p.trail.back().z}, {p.pos.x, p.pos.z}, terrain.worldSize) > 0.45f) {
                p.trail.push_back(p.pos);
                if (p.trail.size() > 64) p.trail.erase(p.trail.begin());
            }
        }
    }
    for (auto& n : newlySpawned) projectiles.push_back(std::move(n));
}

int GameState::checkShieldMitigation(int victimOwner, Vec2 hitPos, int rawDmg) {
    if (rawDmg <= 0) return 0;
    for (auto& e : entities) {
        if (!e.alive || e.type != UnitType::Shield || e.empTurns > 0 || e.virusTurns > 0) continue;
        if (players[e.ownerId].cfg.team != players[victimOwner].cfg.team) continue;
        if (wrapDist2D(e.pos, hitPos, terrain.worldSize) <= 10.5f) {
            int absorbed = std::min(rawDmg, std::min(e.hp, 2));
            e.hp -= absorbed;
            e.hitFlash = 1.0f;
            explosions.push_back({{e.pos.x, e.y + 1.0f, e.pos.y}, 10.5f, 0.0f, 0.4f, {0.25f, 0.85f, 1.0f}});
            pendingAudio.push_back({"shield_hit", "", e.ownerId});
            if (e.hp <= 0) {
                e.alive = false;
                recomputeTetherConnectivity(e.ownerId, -1);
            }
            return rawDmg - absorbed;
        }
    }
    return rawDmg;
}

void GameState::handleUtilityImpact(const Projectile& p, Vec2 center) {
    if (p.type == UnitType::Repair) {
        bool repaired = false;
        for (auto& e : entities) {
            if (!e.alive || e.ownerId != p.ownerId) continue;
            if (wrapDist2D(e.pos, center, terrain.worldSize) <= p.blastRadius &&
                (e.hp < e.maxHp || e.virusTurns > 0 || e.leechTurns > 0)) {
                e.hp = std::min(e.maxHp, e.hp + 2);
                e.virusTurns = 0;
                e.leechTurns = 0;
                e.leechOwner = -1;
                e.hitFlash = 0.6f;
                repaired = true;
            }
        }
        explosions.push_back({{center.x, terrain.heightAt(center.x, center.y) + 0.6f, center.y}, p.blastRadius, 0.0f, 0.6f, {0.32f, 0.96f, 0.56f}});
        pendingAudio.push_back({repaired ? "tether_lock" : "ui_deploy", "", p.ownerId});
    } else if (p.type == UnitType::Reclaim) {
        // Dismantle closest friendly non-core structure within radius and refund its remaining Armor
        int targetIdx = -1;
        float bestD = p.blastRadius;
        for (size_t i = 0; i < entities.size(); ++i) {
            const auto& e = entities[i];
            if (!e.alive || e.ownerId != p.ownerId || e.type == UnitType::CommandCore) continue;
            float d = wrapDist2D(e.pos, center, terrain.worldSize);
            if (d <= bestD) { bestD = d; targetIdx = static_cast<int>(i); }
        }
        if (targetIdx >= 0) {
            Entity& target = entities[targetIdx];
            players[p.ownerId].pendingReclaim += std::max(1, target.hp);
            target.alive = false;
            recomputeTetherConnectivity(p.ownerId, -1);
            pendingAudio.push_back({"tether_lock", "", p.ownerId});
        }
        explosions.push_back({{center.x, terrain.heightAt(center.x, center.y) + 0.5f, center.y}, p.blastRadius, 0.0f, 0.55f, {0.98f, 0.82f, 0.28f}});
    }
}

void GameState::spawnImpact(const Projectile& p, Vec3 hitPos) {
    Vec2 h2{hitPos.x, hitPos.z};
    if (p.type == UnitType::Repair || p.type == UnitType::Reclaim) {
        handleUtilityImpact(p, h2);
        return;
    }

    // Flare Shell fallback (normally bursts in mid-air hover -> FlareZone, NEVER spawns an Entity!)
    if (p.type == UnitType::Flare) {
        flareZones.push_back({h2, terrain.liquidSurfaceAt(h2.x, h2.y), 20.0f, p.ownerId, 2, 0.0f});
        explosions.push_back({{h2.x, terrain.liquidSurfaceAt(h2.x, h2.y) + 0.6f, h2.y}, 4.5f, 0.0f, 0.75f, {1.0f, 0.78f, 0.28f}});
        spawnParticles({h2.x, terrain.liquidSurfaceAt(h2.x, h2.y) + 0.6f, h2.y}, {1.0f, 0.72f, 0.22f}, 36, 7.5f);
        pendingAudio.push_back({"ui_deploy", "", p.ownerId});
        return;
    }

    // Seismic Thumper: shallow shockwave tilting terrain, neutralizing enemy mines, & triggering destructive water waves!
    if (p.type == UnitType::Thumper) {
        terrain.deformCrater(h2.x, h2.y, 5.4f, 0.26f);
        // Safely detonate & clear hidden enemy Proximity Mines within 6.0u
        for (auto& m : entities) {
            if (!m.alive || m.type != UnitType::Mine) continue;
            if (players[m.ownerId].cfg.team == players[p.ownerId].cfg.team) continue;
            if (wrapDist2D(m.pos, h2, terrain.worldSize) <= 6.0f) {
                m.alive = false;
                explosions.push_back({{m.pos.x, m.y + 0.4f, m.pos.y}, 2.4f, 0.0f, 0.45f, {1.0f, 0.65f, 0.25f}});
                spawnParticles({m.pos.x, m.y + 0.4f, m.pos.y}, {1.0f, 0.72f, 0.30f}, 12, 5.5f);
            }
        }
        // Trigger finite water surge wave — washes away any non-Scout, non-Flare, non-floating-Collector hit by surge depth > 0.45f!
        terrain.triggerWaterWave(h2.x, h2.y, 6.0f, 1.4f);
        if (!isTreatyActive()) {
            std::unordered_set<int> waveAffected;
            for (auto& e : entities) {
                if (!e.alive || e.type == UnitType::Scout || e.type == UnitType::Flare) continue;
                bool floatingCol = (e.type == UnitType::Collector && (e.linkedVentIdx >= 0 || terrain.isInEnergyPool(e.pos.x, e.pos.y)));
                if (floatingCol) continue;
                if (wrapDist2D(e.pos, h2, terrain.worldSize) <= 11.5f && terrain.waterDepthAt(e.pos.x, e.pos.y) > 0.45f) {
                    e.alive = false;
                    waveAffected.insert(e.ownerId);
                    if (e.ownerId != p.ownerId) players[p.ownerId].stats.targetsWrecked += 1;
                    explosions.push_back({{e.pos.x, terrain.liquidSurfaceAt(e.pos.x, e.pos.y) + 0.4f, e.pos.y}, 3.2f, 0.0f, 0.65f, {0.35f, 0.68f, 1.0f}});
                    spawnParticles({e.pos.x, terrain.liquidSurfaceAt(e.pos.x, e.pos.y) + 0.4f, e.pos.y}, {0.35f, 0.72f, 1.0f}, 20, 7.0f);
                    if (e.type == UnitType::CommandCore) triggerCoreCollapse(e.id, p.ownerId);
                    lastEventNotice = "STRUCTURE WASHED AWAY BY WAVE";
                }
            }
            for (int own : waveAffected) recomputeTetherConnectivity(own, p.ownerId);
        }
        explosions.push_back({hitPos, 3.0f, 0.0f, 0.70f, terrain.isUnderwater(h2.x, h2.y) ? Vec3{0.35f, 0.68f, 1.0f} : Vec3{0.82f, 0.74f, 0.48f}});
        spawnParticles(hitPos, terrain.isUnderwater(h2.x, h2.y) ? Vec3{0.35f, 0.72f, 1.0f} : Vec3{0.85f, 0.78f, 0.55f}, 24, 7.5f);
        pendingAudio.push_back({terrain.isUnderwater(h2.x, h2.y) ? "water_splash" : "explosion_small", "", p.ownerId});
        applyBlastDamage(p.ownerId, h2, 3.0f, 1, false, false);
        return;
    }

    // Proximity Mine: scatters 3 stealth mines (2 dmg each) in a ~2.2u triangle!
    if (p.type == UnitType::Mine) {
        // Check enemy Shield dome first
        for (auto& sh : entities) {
            if (!sh.alive || sh.type != UnitType::Shield || sh.empTurns > 0 || sh.virusTurns > 0) continue;
            if (players[sh.ownerId].cfg.team == players[p.ownerId].cfg.team) continue;
            if (wrapDist2D(sh.pos, h2, terrain.worldSize) <= 10.5f) {
                explosions.push_back({hitPos, 3.2f, 0.0f, 0.50f, {0.22f, 0.92f, 1.0f}});
                spawnParticles(hitPos, {0.28f, 0.96f, 1.0f}, 24, 7.5f);
                pendingAudio.push_back({"shield_hit", "", sh.ownerId});
                lastEventNotice = "INTERCEPTED BY ENEMY SHIELD";
                if (!isTreatyActive()) {
                    sh.hp -= 1;
                    sh.hitFlash = 1.0f;
                    if (sh.hp <= 0) { sh.alive = false; recomputeTetherConnectivity(sh.ownerId, p.ownerId); }
                }
                return;
            }
        }
        int placed = 0;
        const UnitDef& mDef = GameData::instance().unit(UnitType::Mine);
        for (int k = 0; k < 3; ++k) {
            float a = (TAU / 3.0f) * k + 0.35f;
            Vec2 mp{wrapCoord(h2.x + std::cos(a) * 2.2f, terrain.worldSize),
                    wrapCoord(h2.y + std::sin(a) * 2.2f, terrain.worldSize)};
            if (terrain.isUnderwater(mp.x, mp.y)) continue;
            bool blocked = false;
            for (const auto& existing : entities) {
                if (!existing.alive || existing.type == UnitType::Scout || existing.type == UnitType::Flare) continue;
                if (wrapDist2D(existing.pos, mp, terrain.worldSize) < 1.35f) { blocked = true; break; }
            }
            if (blocked) continue;
            Entity m;
            m.id = nextEntityId++;
            m.type = UnitType::Mine;
            m.ownerId = p.ownerId;
            m.parentId = -1;
            m.pos = mp;
            m.y = terrain.heightAt(mp.x, mp.y);
            m.hp = mDef.maxHp;
            m.maxHp = mDef.maxHp;
            m.buildAnim = 0.25f;
            m.stealth = true;
            m.alive = true;
            entities.push_back(m);
            ++placed;
        }
        if (placed > 0) {
            players[p.ownerId].stats.structuresBuilt += 1;
            pendingAudio.push_back({"ui_deploy", "", p.ownerId});
            spawnParticles(hitPos, GameData::instance().colors()[players[p.ownerId].cfg.colorId % 8].emissive, 16, 5.0f);
            checkProximityMines();
        } else {
            explosions.push_back({hitPos, 2.4f, 0.0f, 0.5f, {0.35f, 0.55f, 1.0f}});
            lastEventNotice = "SUBMERGED IN WATER - MINES LOST";
        }
        return;
    }

    if (p.type == UnitType::Spike) {
        handleSpikeImpact(p, hitPos);
        return;
    }

    if (p.createsStructure) {
        const UnitDef& def = GameData::instance().unit(p.type);
        auto emitReverseBurn = [&]() {
            if (!def.requiresTether) return;
            if (const Entity* par = findEntity(p.launcherId)) {
                Vec3 pcol = GameData::instance().colors()[players[p.ownerId].cfg.colorId % 8].emissive;
                burningTethers.push_back({par->pos, h2, pcol, 0.0f, 0.72f, true, 1.0f});
            }
        };

        // Double-check enemy Shield dome: no enemy structure can ever land inside an active enemy Shield!
        for (auto& sh : entities) {
            if (!sh.alive || sh.type != UnitType::Shield || sh.empTurns > 0 || sh.virusTurns > 0) continue;
            if (players[sh.ownerId].cfg.team == players[p.ownerId].cfg.team) continue;
            if (wrapDist2D(sh.pos, h2, terrain.worldSize) <= 10.5f) {
                emitReverseBurn();
                explosions.push_back({hitPos, 3.2f, 0.0f, 0.50f, {0.22f, 0.92f, 1.0f}});
                spawnParticles(hitPos, {0.28f, 0.96f, 1.0f}, 24, 7.5f);
                pendingAudio.push_back({"shield_hit", "", sh.ownerId});
                lastEventNotice = "INTERCEPTED BY ENEMY SHIELD";
                if (!isTreatyActive()) {
                    sh.hp -= 1;
                    sh.hitFlash = 1.0f;
                    if (sh.hp <= 0) {
                        sh.alive = false;
                        recomputeTetherConnectivity(sh.ownerId, p.ownerId);
                    }
                }
                return;
            }
        }

        float groundH = terrain.heightAt(h2.x, h2.y);
        int nearVent = (p.type == UnitType::Collector) ? terrain.nearestVent(h2, 4.5f) : -1;
        bool onBridge = (p.type != UnitType::Bridge) && isSupportedByBridge(h2);

        // Finite-volume liquid water check: submerged ground pods splash & sink (except Balloon, Water Bridge, Bridge-supported pods, or Collector on Energy Pool!)
        if (p.type != UnitType::Scout && p.type != UnitType::Bridge && nearVent < 0 && !onBridge && terrain.isUnderwater(h2.x, h2.y)) {
            emitReverseBurn();
            Vec3 splashPos{h2.x, terrain.liquidSurfaceAt(h2.x, h2.y) + 0.25f, h2.y};
            explosions.push_back({splashPos, 1.6f, 0.0f, 0.65f, {0.35f, 0.55f, 1.0f}});
            spawnParticles(splashPos, {0.35f, 0.55f, 1.0f}, 24, 6.8f);
            lastEventNotice = "SUBMERGED IN WATER - POD LOST";
            pendingAudio.push_back({"water_splash", "", p.ownerId});
            return;
        }

        bool canPlace = (p.type == UnitType::Scout || p.type == UnitType::Bridge || nearVent >= 0 || onBridge) ? true : terrain.isFlatEnough(h2.x, h2.y, 0.56f);
        if (!canPlace && lastEventNotice.empty()) {
            lastEventNotice = "TERRAIN TOO STEEP - DEPLOYMENT FAILED";
        }
        std::string crossReason;
        bool crawlerHitEntity = false;
        for (const auto& existing : entities) {
            if (!existing.alive) continue;
            if ((existing.type == UnitType::Scout) != (p.type == UnitType::Scout)) continue;
            if (existing.type == UnitType::Bridge && p.type != UnitType::Bridge && p.type != UnitType::Crawler) continue; // structures can land on a Bridge platform!
            float contactDist = (p.type == UnitType::Crawler) ? 2.3f : 2.2f;
            if (wrapDist2D(existing.pos, h2, terrain.worldSize) < contactDist) {
                canPlace = false;
                if (p.type == UnitType::Crawler) crawlerHitEntity = true;
                break;
            }
        }
        if (crawlerHitEntity) {
            terrain.deformCrater(h2.x, h2.y, 1.8f, 0.75f);
            explosions.push_back({{h2.x, groundH + 0.5f, h2.y}, 2.75f, 0.0f, 0.75f, {1.0f, 0.52f, 0.2f}});
            spawnParticles({h2.x, groundH + 0.5f, h2.y}, {1.0f, 0.65f, 0.25f}, 24, 8.5f);
            pendingAudio.push_back({"explosion_large", "", p.ownerId});
            applyBlastDamage(p.ownerId, h2, 2.75f, 4, false, false);
            return;
        }
        if (canPlace && def.requiresTether) {
            const Entity* par = findEntity(p.launcherId);
            if (par && tetherCrossesWater(par->pos, h2)) {
                canPlace = false;
                lastEventNotice = "WATER BLOCKS TETHER - DEPLOYMENT FAILED";
                pendingAudio.push_back({"bridge_severed", "", p.ownerId});
            } else if (wouldCordCross(p.launcherId, h2, &crossReason)) {
                canPlace = false;
                lastEventNotice = "TETHER CROSSED - DEPLOYMENT FAILED";
                pendingAudio.push_back({"bridge_severed", "", p.ownerId});
            }
        }
        if (canPlace) {
            Entity ne;
            ne.id = nextEntityId++;
            ne.type = p.type;
            ne.ownerId = p.ownerId;
            ne.parentId = def.requiresTether ? p.launcherId : -1;
            ne.pos = h2;
            if (p.type == UnitType::Crawler) {
                ne.yaw = std::atan2(p.vel.x, p.vel.z);
            }
            if (p.type == UnitType::Scout) {
                ne.y = balloonObjectiveYAt(h2.x, h2.y);
                pendingAudio.push_back({"balloon_open", "", p.ownerId});
            } else if (p.type == UnitType::Bridge) {
                ne.y = std::max(groundH, terrain.liquidSurfaceAt(h2.x, h2.y));
            } else if (p.type == UnitType::Collector) {
                ne.linkedVentIdx = nearVent;
                ne.y = onBridge
                           ? std::max(groundH, terrain.liquidSurfaceAt(h2.x, h2.y)) + 0.18f
                           : ((ne.linkedVentIdx >= 0 || terrain.isInEnergyPool(h2.x, h2.y))
                                  ? terrain.liquidSurfaceAt(h2.x, h2.y)
                                  : groundH);
                if (ne.linkedVentIdx >= 0) pendingAudio.push_back({"bridge_extractor", "", p.ownerId});
            } else {
                ne.y = onBridge ? std::max(groundH, terrain.liquidSurfaceAt(h2.x, h2.y)) + 0.18f : groundH;
            }
            ne.hp = def.maxHp;
            ne.maxHp = def.maxHp;
            ne.buildAnim = 0.05f;
            ne.stealth = (p.type == UnitType::Mine);
            entities.push_back(ne);
            players[p.ownerId].stats.structuresBuilt += 1;
            pendingAudio.push_back({"tether_lock", "", p.ownerId});
            pendingAudio.push_back({"ui_deploy", "", p.ownerId});
            Vec3 fxPos{h2.x, ne.y + 0.4f, h2.y};
            spawnParticles(fxPos, GameData::instance().colors()[players[p.ownerId].cfg.colorId % 8].emissive, 14, 4.5f);
            if (p.type != UnitType::Scout) checkProximityMines();
            return;
        } else {
            emitReverseBurn();
            terrain.deformCrater(h2.x, h2.y, 2.2f, 0.35f);
            explosions.push_back({hitPos, 2.6f, 0.0f, 0.55f, {1.0f, 0.45f, 0.25f}});
            spawnParticles(hitPos, {1.0f, 0.55f, 0.25f}, 18, 6.0f);
            pendingAudio.push_back({"explosion_small", "", p.ownerId});
            return;
        }
    }

    bool isEmp = (p.type == UnitType::Emp);
    bool isVirus = (p.type == UnitType::Virus);
    bool isLeech = (p.type == UnitType::Leech);
    bool isTsar = (p.type == UnitType::BunkerBuster);
    bool isHeavy = (!p.isClusterPellet) && (p.type == UnitType::Missile || p.type == UnitType::Shell || isTsar);

    // Weapons landing in open blue water (away from Bridges or floating structures) splash harmlessly instead of blasting dry craters
    if (terrain.isUnderwater(h2.x, h2.y) && !isSupportedByBridge(h2)) {
        bool directSurfaceUnitHit = false;
        for (const auto& e : entities) {
            if (!e.alive || e.type == UnitType::Scout || e.type == UnitType::Flare) continue;
            if (wrapDist2D(e.pos, h2, terrain.worldSize) <= 1.85f) {
                directSurfaceUnitHit = true;
                break;
            }
        }
        if (!directSurfaceUnitHit) {
            Vec3 splashPos{h2.x, terrain.liquidSurfaceAt(h2.x, h2.y) + 0.25f, h2.y};
            explosions.push_back({splashPos, isHeavy ? 2.4f : 1.7f, 0.0f, 0.65f, {0.35f, 0.65f, 1.0f}});
            spawnParticles(splashPos, {0.42f, 0.78f, 1.0f}, isHeavy ? 32 : 22, isHeavy ? 8.2f : 6.4f);
            terrain.triggerWaterWave(h2.x, h2.y, isHeavy ? 3.2f : 2.0f, isHeavy ? 0.65f : 0.40f);
            pendingAudio.push_back({"water_splash", "", p.ownerId});
            if (!p.isClusterPellet) lastEventNotice = "SHOT LOST IN WATER";
            return;
        }
    }

    if (!isEmp && !isVirus && !isLeech) {
        if (p.isClusterPellet) {
            terrain.deformCrater(h2.x, h2.y, 1.50f, 0.34f);
        } else if (isTsar) {
            terrain.deformCrater(h2.x, h2.y, 3.1f, 1.80f);
        } else {
            terrain.deformCrater(h2.x, h2.y, p.blastRadius * 0.78f, p.type == UnitType::Missile ? 1.55f : 0.96f);
        }
    }

    Vec3 col = isEmp ? Vec3{0.28f, 0.85f, 1.0f}
             : (isVirus ? Vec3{0.58f, 1.0f, 0.28f}
             : (isLeech ? Vec3{0.82f, 0.28f, 1.0f}
             : (isTsar ? Vec3{1.0f, 0.36f, 0.14f} : Vec3{1.0f, 0.62f, 0.18f})));
    explosions.push_back({hitPos, p.blastRadius, 0.0f, isHeavy ? 0.90f : 0.60f, col});
    spawnParticles(hitPos, col, isTsar ? 42 : (isHeavy ? 34 : (p.isClusterPellet ? 14 : 24)), isHeavy ? 10.5f : 7.5f);
    pendingAudio.push_back({isEmp ? "emp_pulse" : (isTsar ? "explosion_core" : (isHeavy ? "explosion_large" : "explosion_small")), "", p.ownerId});

    applyBlastDamage(p.ownerId, h2, p.blastRadius, p.damage, isEmp, isVirus);

    // Siphon Leech latches onto nearest alive enemy Collector or Hub within 4.5u (stealing 2E/gen for 2 gens)
    if (isLeech && !isTreatyActive()) {
        Entity* bestTarget = nullptr;
        float bestScore = 1e9f;
        for (auto& e : entities) {
            if (!e.alive || players[e.ownerId].cfg.team == players[p.ownerId].cfg.team) continue;
            bool validLeechTarget = (e.type == UnitType::Collector || e.type == UnitType::Hub ||
                                     e.type == UnitType::CommandCore || e.type == UnitType::Cannon ||
                                     e.type == UnitType::MortarHub);
            if (!validLeechTarget) continue;
            float d = wrapDist2D(e.pos, h2, terrain.worldSize);
            if (d <= 2.25f) {
                float bias = (e.type == UnitType::Collector || e.type == UnitType::Hub) ? 0.0f : 1.2f;
                if (d + bias < bestScore) { bestScore = d + bias; bestTarget = &e; }
            }
        }
        if (bestTarget) {
            bestTarget->leechTurns = 2;
            bestTarget->leechOwner = p.ownerId;
            bestTarget->hitFlash = 1.0f;
            lastEventNotice = "SIPHON LEECH ATTACHED (2E/GEN)";
        }
    }
}

void GameState::handleSpikeImpact(const Projectile& p, Vec3 hitPos) {
    Vec2 h2{hitPos.x, hitPos.z};
    float ws = terrain.worldSize;
    constexpr float POWER_LINE_HIT_RADIUS = 1.65f;
    const Vec3 flashCol{1.0f, 0.96f, 0.78f};
    const Vec3 arcCol{1.0f, 0.94f, 0.62f};

    auto emitSpikeSurgeBeam = [&](Vec2 aXZ, Vec2 bXZ, float dur) {
        Vec2 delta = wrapDelta2D(aXZ, bXZ, ws);
        float dist = delta.len();
        if (dist < 0.05f || dist > ws * 0.45f) return;
        int segs = clampi(static_cast<int>(std::ceil(dist * 1.15f)), 4, 18);
        Vec2 perp = Vec2{-delta.y, delta.x} / dist;
        Vec3 prev{aXZ.x, terrain.liquidSurfaceAt(aXZ.x, aXZ.y) + 0.58f, aXZ.y};
        for (int i = 1; i <= segs; ++i) {
            float t = static_cast<float>(i) / static_cast<float>(segs);
            float env = std::sin(t * PI);
            float jag = ((i % 2 == 0) ? 1.0f : -1.0f) * std::min(0.42f, dist * 0.06f) * env;
            float wx = wrapCoord(aXZ.x + delta.x * t + perp.x * jag, ws);
            float wz = wrapCoord(aXZ.y + delta.y * t + perp.y * jag, ws);
            float wy = terrain.liquidSurfaceAt(wx, wz) + 0.58f + 0.28f * env;
            Vec3 cur{wx, wy, wz};
            beams.push_back({prev, cur, 0.0f, dur, arcCol});
            prev = cur;
        }
    };

    // 1. Check direct unit hit (closest alive non-Scout, non-Flare entity within blastRadius = 2.20u)
    int hitUnitId = -1;
    float bestUnitDist = p.blastRadius;
    for (const auto& e : entities) {
        if (!e.alive || e.type == UnitType::Scout || e.type == UnitType::Flare) continue;
        float d = wrapDist2D(e.pos, h2, ws);
        if (d <= bestUnitDist) {
            bestUnitDist = d;
            hitUnitId = e.id;
        }
    }

    // Target damage entries: (entityId, damage)
    std::vector<std::pair<int, int>> dmgList;
    bool hitPowerLine = false;

    if (hitUnitId > 0) {
        const Entity* hitEnt = findEntity(hitUnitId);
        if (hitEnt) {
            dmgList.push_back({hitEnt->id, 3});
            Vec2 hitXZ = hitEnt->pos;
            float hitY = hitEnt->y;
            int hitParentId = hitEnt->parentId;

            explosions.push_back({{hitXZ.x, hitY + 0.85f, hitXZ.y}, 3.4f, 0.0f, 0.65f, flashCol});
            spawnParticles({hitXZ.x, hitY + 0.85f, hitXZ.y}, arcCol, 34, 9.5f);

            // 1-hop direct tether neighbors take 2 damage (parent + direct children)
            std::unordered_set<int> added;
            added.insert(hitEnt->id);
            if (hitParentId > 0) {
                if (const Entity* par = findEntity(hitParentId)) {
                    if (added.insert(par->id).second) {
                        dmgList.push_back({par->id, 2});
                        emitSpikeSurgeBeam(hitXZ, par->pos, 0.60f);
                        explosions.push_back({{par->pos.x, par->y + 0.75f, par->pos.y}, 2.1f, 0.0f, 0.50f, arcCol});
                        spawnParticles({par->pos.x, par->y + 0.75f, par->pos.y}, arcCol, 16, 6.5f);
                    }
                }
            }
            for (const auto& ch : entities) {
                if (!ch.alive || ch.parentId != hitEnt->id) continue;
                if (added.insert(ch.id).second) {
                    dmgList.push_back({ch.id, 2});
                    emitSpikeSurgeBeam(hitXZ, ch.pos, 0.60f);
                    explosions.push_back({{ch.pos.x, ch.y + 0.75f, ch.pos.y}, 2.1f, 0.0f, 0.50f, arcCol});
                    spawnParticles({ch.pos.x, ch.y + 0.75f, ch.pos.y}, arcCol, 16, 6.5f);
                }
            }

            terrain.deformCrater(h2.x, h2.y, 1.35f, 0.35f);
            pendingAudio.push_back({"explosion_large", "", p.ownerId});
            if (dmgList.size() > 1) {
                lastEventNotice = "SPIKE SURGE (3 DMG + 2 DMG x" + std::to_string(dmgList.size() - 1) + ")";
            }
        }
    } else {
        // 2. No direct unit hit -> check direct hit on any active power line / tether segment
        int lineEndA = -1;
        int lineEndB = -1;
        float bestLineDist = POWER_LINE_HIT_RADIUS;
        for (const auto& e : entities) {
            if (!e.alive || e.parentId < 0) continue;
            const Entity* par = findEntity(e.parentId);
            if (!par || !par->alive) continue;
            Vec2 seg = wrapDelta2D(par->pos, e.pos, ws);
            Vec2 relHit = wrapDelta2D(par->pos, h2, ws);
            float l2 = seg.lenSq();
            float t = (l2 > 1e-6f) ? clampf(dot(relHit, seg) / l2, 0.0f, 1.0f) : 0.0f;
            Vec2 closest = seg * t;
            float d = (relHit - closest).len();
            if (d <= bestLineDist) {
                bestLineDist = d;
                lineEndA = par->id;
                lineEndB = e.id;
            }
        }

        if (lineEndA > 0 && lineEndB > 0) {
            hitPowerLine = true;
            const Entity* ea = findEntity(lineEndA);
            const Entity* eb = findEntity(lineEndB);
            if (ea && eb) {
                // Power-line hit: 3 damage to BOTH endpoints only (no extra 2-dmg chain)
                dmgList.push_back({ea->id, 3});
                dmgList.push_back({eb->id, 3});
                explosions.push_back({{h2.x, hitPos.y + 0.55f, h2.y}, 3.1f, 0.0f, 0.62f, flashCol});
                spawnParticles({h2.x, hitPos.y + 0.55f, h2.y}, arcCol, 30, 9.0f);
                emitSpikeSurgeBeam(h2, ea->pos, 0.62f);
                emitSpikeSurgeBeam(h2, eb->pos, 0.62f);
                explosions.push_back({{ea->pos.x, ea->y + 0.75f, ea->pos.y}, 2.4f, 0.0f, 0.55f, flashCol});
                explosions.push_back({{eb->pos.x, eb->y + 0.75f, eb->pos.y}, 2.4f, 0.0f, 0.55f, flashCol});
                spawnParticles({ea->pos.x, ea->y + 0.75f, ea->pos.y}, arcCol, 18, 7.2f);
                spawnParticles({eb->pos.x, eb->y + 0.75f, eb->pos.y}, arcCol, 18, 7.2f);
                if (!terrain.isUnderwater(h2.x, h2.y)) {
                    terrain.deformCrater(h2.x, h2.y, 1.25f, 0.28f);
                }
                pendingAudio.push_back({"explosion_large", "", p.ownerId});
                lastEventNotice = "SPIKE STRUCK POWER LINE (3 DMG x2)";
            }
        }
    }

    // 3. Miss: water splash if over open blue water, otherwise blinding flash on ground
    if (dmgList.empty()) {
        if (terrain.isUnderwater(h2.x, h2.y) && !isSupportedByBridge(h2)) {
            Vec3 splashPos{h2.x, terrain.liquidSurfaceAt(h2.x, h2.y) + 0.25f, h2.y};
            explosions.push_back({splashPos, 2.0f, 0.0f, 0.60f, {0.42f, 0.76f, 1.0f}});
            spawnParticles(splashPos, {0.48f, 0.82f, 1.0f}, 24, 7.0f);
            terrain.triggerWaterWave(h2.x, h2.y, 2.2f, 0.45f);
            pendingAudio.push_back({"water_splash", "", p.ownerId});
            lastEventNotice = "SHOT LOST IN WATER";
            return;
        }
        terrain.deformCrater(h2.x, h2.y, 1.20f, 0.25f);
        explosions.push_back({{h2.x, hitPos.y + 0.45f, h2.y}, 2.6f, 0.0f, 0.55f, flashCol});
        spawnParticles({h2.x, hitPos.y + 0.45f, h2.y}, arcCol, 22, 7.5f);
        pendingAudio.push_back({"explosion_small", "", p.ownerId});
        return;
    }

    if (isTreatyActive()) {
        lastEventNotice = "TREATY ACTIVE - NO BUILDING DAMAGE (" + std::to_string(config.treatyRounds - roundNumber + 1) + " GEN LEFT)";
        return;
    }

    // 4. Apply collected Spike damage cleanly (Shield takes full direct/chain dmg without double-mitigation; 4 HP survives 3 dmg with 1 HP)
    bool hitHostile = false;
    std::unordered_set<int> affectedOwners;
    std::vector<Entity> violentDeadHubs;
    std::vector<Entity> violentDeadCrawlers;
    std::vector<Entity> violentDeadCaps;

    for (const auto& entry : dmgList) {
        Entity* e = findEntityMut(entry.first);
        if (!e || !e->alive) continue;
        int rawDmg = entry.second;
        int finalDmg = (e->type == UnitType::Shield) ? rawDmg : checkShieldMitigation(e->ownerId, e->pos, rawDmg);
        if (finalDmg <= 0) continue;

        e->hp -= finalDmg;
        e->hitFlash = 1.0f;
        if (e->ownerId != p.ownerId) {
            hitHostile = true;
            players[p.ownerId].stats.directHits += 1;
        }
        if (e->hp <= 0) {
            e->alive = false;
            affectedOwners.insert(e->ownerId);
            if (e->ownerId != p.ownerId) players[p.ownerId].stats.targetsWrecked += 1;
            if (e->type == UnitType::CommandCore) {
                triggerCoreCollapse(e->id, p.ownerId);
            } else if (e->type == UnitType::Hub || e->type == UnitType::Collector) {
                violentDeadHubs.push_back(*e);
            } else if (e->type == UnitType::Crawler) {
                violentDeadCrawlers.push_back(*e);
            } else if (e->type == UnitType::Capacitor) {
                violentDeadCaps.push_back(*e);
            } else {
                explosions.push_back({{e->pos.x, e->y + 0.8f, e->pos.y}, 3.6f, 0.0f, 0.65f, {1.0f, 0.72f, 0.30f}});
                spawnParticles({e->pos.x, e->y + 0.8f, e->pos.y}, {1.0f, 0.80f, 0.35f}, 18, 7.0f);
            }
        }
    }
    (void)hitPowerLine;

    for (const auto& deadHub : violentDeadHubs) {
        triggerHubExplosion(deadHub, p.ownerId);
        affectedOwners.insert(deadHub.ownerId);
    }
    for (const auto& deadCr : violentDeadCrawlers) {
        terrain.deformCrater(deadCr.pos.x, deadCr.pos.y, 2.0f, 0.75f);
        explosions.push_back({{deadCr.pos.x, deadCr.y + 0.5f, deadCr.pos.y}, 2.75f, 0.0f, 0.75f, {1.0f, 0.52f, 0.2f}});
        spawnParticles({deadCr.pos.x, deadCr.y + 0.5f, deadCr.pos.y}, {1.0f, 0.65f, 0.25f}, 26, 8.5f);
        pendingAudio.push_back({"explosion_large", "", deadCr.ownerId});
        if (!isTreatyActive()) {
            applyBlastDamage(p.ownerId, deadCr.pos, 2.75f, 4, false, false);
        }
    }
    for (const auto& deadCap : violentDeadCaps) {
        float capR = (2.25f + static_cast<float>(deadCap.storedEnergy) * 0.58f) * 2.0f;
        terrain.deformCrater(deadCap.pos.x, deadCap.pos.y, capR * 0.65f, 0.75f + static_cast<float>(deadCap.storedEnergy) * 0.12f);
        explosions.push_back({{deadCap.pos.x, deadCap.y + 0.7f, deadCap.pos.y}, capR, 0.0f, 0.90f, {0.32f, 0.90f, 1.0f}});
        spawnParticles({deadCap.pos.x, deadCap.y + 0.7f, deadCap.pos.y}, {0.38f, 0.92f, 1.0f}, 30, 9.5f);
        pendingAudio.push_back({"explosion_core", "", deadCap.ownerId});
        if (!isTreatyActive()) {
            applyBlastDamage(p.ownerId, deadCap.pos, capR, 3, false, false);
        }
        affectedOwners.insert(deadCap.ownerId);
    }

    for (int own : affectedOwners) {
        recomputeTetherConnectivity(own, p.ownerId);
    }

    if (hitHostile && p.ownerId >= 0 && p.ownerId < static_cast<int>(players.size())) {
        const auto& vp = GameData::instance().factions()[players[p.ownerId].cfg.factionId % 4].voicePrefix;
        pendingAudio.push_back({vp + "_hit", "", p.ownerId});
    }
}

void GameState::triggerHubExplosion(const Entity& hub, int attackerId) {
    // Doubled explosion radii: Powered Collectors explode in 10.50u; Hubs/Cores/Unpowered Collectors in 7.50u!
    Vec2 h2 = hub.pos;
    bool poweredCollector = (hub.type == UnitType::Collector && hub.linkedVentIdx >= 0);
    float blastR = poweredCollector ? 10.50f : 7.50f;
    float craterR = poweredCollector ? 6.8f : 5.6f;
    float craterD = poweredCollector ? 1.55f : 1.35f;
    terrain.deformCrater(h2.x, h2.y, craterR, craterD);
    explosions.push_back({{h2.x, hub.y + 1.0f, h2.y}, blastR, 0.0f, 1.15f, {1.0f, 0.82f, 0.36f}});
    spawnParticles({h2.x, hub.y + 1.0f, h2.y}, {1.0f, 0.65f, 0.22f}, poweredCollector ? 48 : 36, 12.0f);
    pendingAudio.push_back({"explosion_core", "", hub.ownerId});

    if (isTreatyActive()) return;
    for (auto& e : entities) {
        if (!e.alive || e.id == hub.id || e.type == UnitType::Scout || e.type == UnitType::Flare) continue;
        if (wrapDist2D(e.pos, h2, terrain.worldSize) <= blastR) {
            e.hp -= 3;
            e.hitFlash = 1.0f;
            if (e.hp <= 0) {
                e.alive = false;
                if (attackerId >= 0 && e.ownerId != attackerId) players[attackerId].stats.targetsWrecked += 1;
            }
        }
    }
}

void GameState::applyBlastDamage(int attackerId, Vec2 center, float radius, int dmg, bool applyEmp, bool applyVirus) {
    bool hitHostile = false;
    bool treatyBlockedAny = false;
    const bool treatyOn = isTreatyActive();
    std::unordered_set<int> affectedOwners;

    std::vector<Entity> violentDeadHubs;
    std::vector<Entity> violentDeadCrawlers;
    std::vector<Entity> violentDeadCaps;
    for (auto& e : entities) {
        if (!e.alive) continue;
        if (e.type == UnitType::Flare) {
            e.y = terrain.liquidSurfaceAt(e.pos.x, e.pos.y);
            continue; // Orbital flares are invulnerable for their 2-gen duration!
        }
        if (e.type == UnitType::Scout) {
            e.y = balloonObjectiveYAt(e.pos.x, e.pos.y);
            continue; // Ground blasts cannot hit high-altitude sky balloons!
        }
        float gh = terrain.heightAt(e.pos.x, e.pos.y);
        bool onBr = (e.type != UnitType::Bridge) && isSupportedByBridge(e.pos);
        e.y = (e.type == UnitType::Bridge ||
               (e.type == UnitType::Collector && (e.linkedVentIdx >= 0 || terrain.isInEnergyPool(e.pos.x, e.pos.y))))
                  ? std::max(gh, terrain.liquidSurfaceAt(e.pos.x, e.pos.y))
                  : (onBr ? std::max(gh, terrain.liquidSurfaceAt(e.pos.x, e.pos.y)) + 0.18f : gh);
        float d = wrapDist2D(e.pos, center, terrain.worldSize);
        if (d > radius) continue;

        if (treatyOn) {
            treatyBlockedAny = true;
            continue;
        }

        if (applyEmp) {
            if (players[e.ownerId].cfg.team != players[attackerId].cfg.team) {
                e.empTurns = std::max(e.empTurns, 1);
                e.hitFlash = 1.0f;
                hitHostile = true;
            }
            continue;
        }
        int effectiveDmg = dmg;
        if (applyVirus && e.ownerId != attackerId) {
            // Virus shuts down building for 1 turn and deals at most 1 damage ONCE per building!
            e.virusTurns = 1;
            e.hitFlash = 1.0f;
            hitHostile = true;
            if (e.virusDamaged) {
                effectiveDmg = 0;
            } else {
                e.virusDamaged = true;
                effectiveDmg = 1;
            }
        }

        if (effectiveDmg > 0) {
            int finalDmg = checkShieldMitigation(e.ownerId, e.pos, effectiveDmg);
            if (finalDmg > 0) {
                e.hp -= finalDmg;
                e.hitFlash = 1.0f;
                if (attackerId >= 0 && attackerId < static_cast<int>(players.size()) && e.ownerId != attackerId) {
                    hitHostile = true;
                    players[attackerId].stats.directHits += 1;
                }
                if (e.hp <= 0) {
                    e.alive = false;
                    affectedOwners.insert(e.ownerId);
                    if (attackerId >= 0 && attackerId < static_cast<int>(players.size()) && e.ownerId != attackerId) {
                        players[attackerId].stats.targetsWrecked += 1;
                    }
                    if (e.type == UnitType::CommandCore) {
                        triggerCoreCollapse(e.id, attackerId);
                    } else if (e.type == UnitType::Hub || e.type == UnitType::Collector) {
                        violentDeadHubs.push_back(e);
                    } else if (e.type == UnitType::Crawler) {
                        violentDeadCrawlers.push_back(e);
                    } else if (e.type == UnitType::Capacitor) {
                        violentDeadCaps.push_back(e);
                    } else {
                        explosions.push_back({{e.pos.x, e.y + 0.8f, e.pos.y}, 3.6f, 0.0f, 0.65f, {1.0f, 0.6f, 0.25f}});
                        spawnParticles({e.pos.x, e.y + 0.8f, e.pos.y}, {1.0f, 0.7f, 0.3f}, 18, 7.0f);
                    }
                }
            }
        }
    }

    if (treatyBlockedAny) {
        lastEventNotice = "TREATY ACTIVE - NO BUILDING DAMAGE (" + std::to_string(config.treatyRounds - roundNumber + 1) + " GEN LEFT)";
    }

    for (const auto& deadHub : violentDeadHubs) {
        triggerHubExplosion(deadHub, attackerId);
        affectedOwners.insert(deadHub.ownerId);
    }

    for (const auto& deadCr : violentDeadCrawlers) {
        terrain.deformCrater(deadCr.pos.x, deadCr.pos.y, 2.0f, 0.75f);
        explosions.push_back({{deadCr.pos.x, deadCr.y + 0.5f, deadCr.pos.y}, 2.75f, 0.0f, 0.75f, {1.0f, 0.52f, 0.2f}});
        spawnParticles({deadCr.pos.x, deadCr.y + 0.5f, deadCr.pos.y}, {1.0f, 0.65f, 0.25f}, 26, 8.5f);
        pendingAudio.push_back({"explosion_large", "", deadCr.ownerId});
        if (!isTreatyActive()) {
            applyBlastDamage(attackerId >= 0 ? attackerId : deadCr.ownerId, deadCr.pos, 2.75f, 4, false, false);
        }
    }

    for (const auto& deadCap : violentDeadCaps) {
        float capR = (2.25f + static_cast<float>(deadCap.storedEnergy) * 0.58f) * 2.0f;
        terrain.deformCrater(deadCap.pos.x, deadCap.pos.y, capR * 0.65f, 0.75f + static_cast<float>(deadCap.storedEnergy) * 0.12f);
        explosions.push_back({{deadCap.pos.x, deadCap.y + 0.7f, deadCap.pos.y}, capR, 0.0f, 0.90f, {0.32f, 0.90f, 1.0f}});
        spawnParticles({deadCap.pos.x, deadCap.y + 0.7f, deadCap.pos.y}, {0.38f, 0.92f, 1.0f}, 30, 9.5f);
        pendingAudio.push_back({"explosion_core", "", deadCap.ownerId});
        if (!isTreatyActive()) {
            applyBlastDamage(attackerId >= 0 ? attackerId : deadCap.ownerId, deadCap.pos, capR, 3, false, false);
        }
        affectedOwners.insert(deadCap.ownerId);
    }

    for (int own : affectedOwners) {
        recomputeTetherConnectivity(own, attackerId);
    }

    if (hitHostile && attackerId >= 0 && attackerId < static_cast<int>(players.size())) {
        const auto& vp = GameData::instance().factions()[players[attackerId].cfg.factionId % 4].voicePrefix;
        pendingAudio.push_back({vp + "_hit", "", attackerId});
    }
}

void GameState::triggerCoreCollapse(int coreEntityId, int attackerId) {
    for (auto& e : entities) {
        if (e.id == coreEntityId) {
            int own = e.ownerId;
            triggerHubExplosion(e, attackerId);
            for (auto& other : entities) {
                if (other.alive && other.ownerId == own && GameData::instance().unit(other.type).requiresTether) {
                    other.alive = false;
                    explosions.push_back({{other.pos.x, other.y + 0.6f, other.pos.y}, 3.2f, 0.0f, 0.65f, {1.0f, 0.45f, 0.15f}});
                    if (attackerId >= 0 && own != attackerId) players[attackerId].stats.targetsWrecked += 1;
                }
            }
            players[own].alive = false;
            return;
        }
    }
}

void GameState::recomputeTetherConnectivity(int ownerId, int attackerId) {
    Vec3 ownerCol = GameData::instance().colors()[players[ownerId].cfg.colorId % 8].emissive;
    auto findAnyById = [&](int id) -> const Entity* {
        for (const auto& ent : entities) if (ent.id == id) return &ent;
        return nullptr;
    };

    const auto* core = findEntity(players[ownerId].coreEntityId);
    if (!core) {
        for (auto& e : entities) {
            if (e.alive && e.ownerId == ownerId && GameData::instance().unit(e.type).requiresTether) {
                if (const Entity* par = findAnyById(e.parentId)) {
                    burningTethers.push_back({par->pos, e.pos, ownerCol, 0.0f, 0.90f, false, 0.15f});
                }
                e.alive = false;
            }
        }
        players[ownerId].alive = false;
        return;
    }

    // Check for any existing tether severed by newly flooded blue water!
    std::unordered_set<int> floodedSevered;
    for (const auto& e : entities) {
        if (!e.alive || e.ownerId != ownerId || e.parentId < 0) continue;
        if (!GameData::instance().unit(e.type).requiresTether) continue;
        const Entity* par = findEntity(e.parentId);
        if (par && par->alive && tetherCrossesWater(par->pos, e.pos)) {
            floodedSevered.insert(e.id);
            float breakT = 0.5f;
            Vec2 delta = wrapDelta2D(par->pos, e.pos, terrain.worldSize);
            for (int i = 1; i <= 18; ++i) {
                float t = static_cast<float>(i) / 18.0f;
                float px = wrapCoord(par->pos.x + delta.x * t, terrain.worldSize);
                float pz = wrapCoord(par->pos.y + delta.y * t, terrain.worldSize);
                if (terrain.waterDepthAt(px, pz) > 0.14f) { breakT = t; break; }
            }
            burningTethers.push_back({par->pos, e.pos, ownerCol, 0.0f, 0.90f, false, breakT});
        }
    }

    std::unordered_set<int> connected;
    std::queue<int> q;
    connected.insert(core->id);
    q.push(core->id);

    while (!q.empty()) {
        int cur = q.front();
        q.pop();
        for (const auto& e : entities) {
            if (!e.alive || e.ownerId != ownerId) continue;
            if (floodedSevered.count(e.id)) continue;
            if (e.parentId == cur && connected.find(e.id) == connected.end()) {
                connected.insert(e.id);
                q.push(e.id);
            }
        }
    }

    bool anySevered = false;
    int cascadeIdx = 0;
    for (auto& e : entities) {
        if (!e.alive || e.ownerId != ownerId) continue;
        if (!GameData::instance().unit(e.type).requiresTether) continue;
        if (connected.find(e.id) == connected.end()) {
            if (!floodedSevered.count(e.id)) {
                if (const Entity* par = findAnyById(e.parentId)) {
                    float dur = 0.85f + std::min(0.45f, static_cast<float>(cascadeIdx) * 0.10f);
                    burningTethers.push_back({par->pos, e.pos, ownerCol, 0.0f, dur, false, 0.25f});
                }
            }
            ++cascadeIdx;
            e.alive = false;
            anySevered = true;
            if (attackerId >= 0 && attackerId != ownerId) players[attackerId].stats.targetsWrecked += 1;
            explosions.push_back({{e.pos.x, e.y + 0.5f, e.pos.y}, 3.4f, 0.0f, 0.65f, {1.0f, 0.55f, 0.18f}});
            spawnParticles({e.pos.x, e.y + 0.5f, e.pos.y}, {1.0f, 0.7f, 0.2f}, 14, 5.5f);
        }
    }
    if (anySevered) {
        pendingAudio.push_back({"explosion_small", "", ownerId});
        pendingAudio.push_back({"bridge_severed", "", ownerId});
    }
}

void GameState::checkProximityMines() {
    if (isTreatyActive()) return;
    std::vector<int> triggeredIds;
    for (const auto& m : entities) {
        if (!m.alive || m.type != UnitType::Mine) continue;
        for (const auto& other : entities) {
            if (!other.alive || other.id == m.id || other.type == UnitType::Scout || other.type == UnitType::Flare) continue;
            if (players[other.ownerId].cfg.team == players[m.ownerId].cfg.team) continue;
            if (wrapDist2D(m.pos, other.pos, terrain.worldSize) <= 2.25f) {
                triggeredIds.push_back(m.id);
                break;
            }
        }
    }
    for (int id : triggeredIds) {
        auto* m = findEntityMut(id);
        if (!m) continue;
        Vec2 pos = m->pos;
        int owner = m->ownerId;
        float y = m->y;
        m->alive = false;
        explosions.push_back({{pos.x, y + 0.4f, pos.y}, 2.25f, 0.0f, 0.75f, {1.0f, 0.42f, 0.18f}});
        spawnParticles({pos.x, y + 0.4f, pos.y}, {1.0f, 0.55f, 0.2f}, 20, 7.8f);
        pendingAudio.push_back({"explosion_large", "", owner});
        applyBlastDamage(owner, pos, 2.25f, 2, false, false);
    }
}

void GameState::stepCrawlers() {
    if (isTreatyActive()) return;
    // Crawlers march at END OF GENERATION across ALL active players!
    std::vector<int> crawlerIds;
    for (const auto& c : entities) {
        if (c.alive && c.type == UnitType::Crawler && c.empTurns == 0 && c.virusTurns == 0) {
            crawlerIds.push_back(c.id);
        }
    }

    for (int cid : crawlerIds) {
        Entity* c = findEntityMut(cid);
        if (!c || !c->alive) continue;

        // 1. Tesla Pylon magnetic redirection within 8.0u (overrides enemy search!)
        float bestD = 9999.0f;
        Vec2 targetPos{};
        bool found = false;
        float bestPylonD = 8.0f;
        for (const auto& py : entities) {
            if (!py.alive || py.type != UnitType::Pylon || py.empTurns > 0 || py.virusTurns > 0) continue;
            float d = wrapDist2D(c->pos, py.pos, terrain.worldSize);
            if (d <= bestPylonD) {
                bestPylonD = d;
                targetPos = py.pos;
                found = true;
            }
        }

        // 2. Otherwise steer toward nearest visible enemy non-Scout/non-Flare structure
        if (!found) {
            for (const auto& other : entities) {
                if (!other.alive || other.stealth || other.type == UnitType::Scout || other.type == UnitType::Flare) continue;
                if (players[other.ownerId].cfg.team == players[c->ownerId].cfg.team) continue;
                if (visibilityAt(c->ownerId, other.pos) < 0.3f) continue;
                float d = wrapDist2D(c->pos, other.pos, terrain.worldSize);
                if (d < bestD) { bestD = d; targetPos = other.pos; found = true; }
            }
        }

        // Steer strictly forward toward target, or continue along current forward heading in fog
        Vec2 stepVec = found
            ? wrapDelta2D(c->pos, targetPos, terrain.worldSize).normalized()
            : Vec2{std::sin(c->yaw), std::cos(c->yaw)};
        if (stepVec.lenSq() < 1e-4f) stepVec = {0.0f, 1.0f};
        c->yaw = std::atan2(stepVec.x, stepVec.y); // MeshKey::Crawler local +Z is prow/visor front

        constexpr float MAX_MOVE = 8.5f;
        constexpr float SUB_STEP = 0.45f;
        int steps = static_cast<int>(std::ceil(MAX_MOVE / SUB_STEP));
        float stepLen = MAX_MOVE / static_cast<float>(steps);

        bool detonated = false;
        bool submerged = false;
        for (int s = 0; s < steps; ++s) {
            c->pos.x = wrapCoord(c->pos.x + stepVec.x * stepLen, terrain.worldSize);
            c->pos.y = wrapCoord(c->pos.y + stepVec.y * stepLen, terrain.worldSize);
            c->y = terrain.heightAt(c->pos.x, c->pos.y);

            if (terrain.isUnderwater(c->pos.x, c->pos.y)) {
                Vec3 splashPos{c->pos.x, terrain.liquidSurfaceAt(c->pos.x, c->pos.y) + 0.25f, c->pos.y};
                int owner = c->ownerId;
                c->alive = false;
                explosions.push_back({splashPos, 3.0f, 0.0f, 0.60f, {0.35f, 0.55f, 1.0f}});
                spawnParticles(splashPos, {0.35f, 0.55f, 1.0f}, 22, 6.5f);
                lastEventNotice = "CRAWLER SUBMERGED IN WATER";
                pendingAudio.push_back({"explosion_small", "", owner});
                submerged = true;
                break;
            }

            // Explode on contact with ANY alive non-Scout/non-Flare entity (friendly OR enemy!)
            bool hitAnything = false;
            for (const auto& other : entities) {
                if (!other.alive || other.id == c->id || other.type == UnitType::Scout || other.type == UnitType::Flare) continue;
                if (wrapDist2D(c->pos, other.pos, terrain.worldSize) <= 2.3f) {
                    hitAnything = true;
                    break;
                }
            }
            if (hitAnything) {
                Vec2 blastP = c->pos;
                int owner = c->ownerId;
                float by = c->y;
                c->alive = false;
                terrain.deformCrater(blastP.x, blastP.y, 1.8f, 0.75f);
                explosions.push_back({{blastP.x, by + 0.5f, blastP.y}, 2.75f, 0.0f, 0.7f, {1.0f, 0.52f, 0.2f}});
                spawnParticles({blastP.x, by + 0.5f, blastP.y}, {1.0f, 0.65f, 0.25f}, 22, 8.0f);
                pendingAudio.push_back({"explosion_large", "", owner});
                if (!isTreatyActive()) {
                    applyBlastDamage(owner, blastP, 2.75f, 4, false, false); // Classic 4 damage, halved radius!
                }
                detonated = true;
                break;
            }
        }
        if (!detonated && !submerged) {
            pendingAudio.push_back({"crawler_move", "", c->ownerId});
        }
    }
    checkProximityMines();
}

std::vector<int> GameState::generationTurnOrder() const {
    std::vector<int> order;
    int n = static_cast<int>(players.size());
    if (n <= 0) return order;
    int start = clampi(generationLeadPlayer, 0, n - 1);
    for (int i = 0; i < n; ++i) {
        int pid = (start + i) % n;
        if (players[pid].alive) order.push_back(pid);
    }
    return order;
}

void GameState::triggerWeatherEvent(int slotIdx) {
    auto pool = GameData::instance().weatherPoolForBiome(terrain.biomeId);
    if (pool.empty()) return;

    uint64_t wSeed = static_cast<uint64_t>(config.seed)
                   ^ (static_cast<uint64_t>(roundNumber) * 0x9E3779B97F4A7C15ULL)
                   ^ (static_cast<uint64_t>(nextCmdSeq) * 0xBF58476D1CE4E5B9ULL)
                   ^ (static_cast<uint64_t>(slotIdx + 7) * 0x94D049BB133111EBULL);
    XorShift64 rng(wSeed);

    int chosenIdx = 0;
    if (slotIdx >= 0 && slotIdx < static_cast<int>(pool.size())) {
        chosenIdx = slotIdx;
    } else {
        chosenIdx = rng.rangeInt(0, static_cast<int>(pool.size()) - 1);
        if (pool.size() > 1 && pool[static_cast<size_t>(chosenIdx)].id == weather.lastEventId) {
            chosenIdx = (chosenIdx + 1 + rng.rangeInt(0, static_cast<int>(pool.size()) - 2)) % static_cast<int>(pool.size());
        }
    }

    const WeatherEventDef& ev = pool[static_cast<size_t>(chosenIdx)];
    weather.active = true;
    weather.id = ev.id;
    weather.lastEventId = ev.id;
    weather.generation = roundNumber;
    weather.turnsRemaining = 1;
    weather.code = ev.code;
    weather.name = ev.name;
    weather.subtitle = ev.subtitle;
    weather.fxKind = ev.fxKind;
    weather.strikePoints.clear();

    float ws = terrain.worldSize;
    auto isNearAnyCore = [&](Vec2 pos, float safeDist) -> bool {
        for (const auto& e : entities) {
            if (e.alive && e.type == UnitType::CommandCore && wrapDist2D(e.pos, pos, ws) < safeDist) {
                return true;
            }
        }
        return false;
    };

    auto isUnderActiveShield = [&](const Entity& target) -> bool {
        for (const auto& sh : entities) {
            if (!sh.alive || sh.type != UnitType::Shield || sh.empTurns > 0 || sh.virusTurns > 0) continue;
            if (players[sh.ownerId].cfg.team == players[target.ownerId].cfg.team &&
                wrapDist2D(sh.pos, target.pos, ws) <= 10.5f) {
                return true;
            }
        }
        return false;
    };

    if (ev.fxKind == "solar_flare") {
        // High-energy solar wash: +2E bonus to all alive players + 1 HP stress on up to 2 unshielded outer buildings (never kills Core, leaves >=1 HP)
        for (auto& p : players) {
            if (!p.alive) continue;
            p.energy += 2;
            p.stats.energyHarvested += 2;
        }
        if (!isTreatyActive()) {
            std::vector<int> candidates;
            for (const auto& e : entities) {
                if (!e.alive || e.type == UnitType::CommandCore || e.type == UnitType::Scout || e.type == UnitType::Flare) continue;
                if (e.hp <= 1 || isUnderActiveShield(e)) continue;
                candidates.push_back(e.id);
            }
            int hits = std::min(2, static_cast<int>(candidates.size()));
            for (int k = 0; k < hits; ++k) {
                int pick = rng.rangeInt(0, static_cast<int>(candidates.size()) - 1);
                int eid = candidates[static_cast<size_t>(pick)];
                candidates.erase(candidates.begin() + pick);
                if (Entity* target = findEntityMut(eid)) {
                    target->hp = std::max(1, target->hp - 1);
                    target->hitFlash = 1.0f;
                    Vec3 sp{target->pos.x, target->y + 0.8f, target->pos.y};
                    weather.strikePoints.push_back(sp);
                    explosions.push_back({sp, 2.8f, 0.0f, 0.70f, {1.0f, 0.86f, 0.34f}});
                    spawnParticles(sp, {1.0f, 0.88f, 0.42f}, 18, 6.5f);
                }
            }
        }
        while (weather.strikePoints.size() < 2) {
            float sx = rng.range(0.0f, ws);
            float sz = rng.range(0.0f, ws);
            weather.strikePoints.push_back({sx, terrain.liquidSurfaceAt(sx, sz) + 1.0f, sz});
        }
    } else if (ev.fxKind == "meteor_shower") {
        // 3-5 natural meteor/volcanic impacts carving small craters (safe radius around Cores)
        int count = 3 + rng.rangeInt(0, 2);
        for (int k = 0; k < count; ++k) {
            Vec2 spot{rng.range(0.0f, ws), rng.range(0.0f, ws)};
            for (int tries = 0; tries < 18; ++tries) {
                if (!isNearAnyCore(spot, 12.0f)) break;
                spot = {rng.range(0.0f, ws), rng.range(0.0f, ws)};
            }
            float sy = terrain.liquidSurfaceAt(spot.x, spot.y);
            if (!terrain.isUnderwater(spot.x, spot.y)) {
                terrain.deformCrater(spot.x, spot.y, 2.2f, 0.55f);
                sy = terrain.heightAt(spot.x, spot.y);
            }
            Vec3 sp{spot.x, sy + 0.35f, spot.y};
            weather.strikePoints.push_back(sp);
            explosions.push_back({sp, 3.0f, 0.0f, 0.85f, {1.0f, 0.44f, 0.16f}});
            spawnParticles(sp, {1.0f, 0.56f, 0.22f}, 24, 8.8f);
            if (!isTreatyActive()) {
                applyBlastDamage(-1, spot, 2.2f, 2, false, false);
            }
        }
    } else if (ev.fxKind == "storm_squall") {
        // Sharp wind surge + direction shift for the generation
        float ang = rng.range(0.0f, TAU);
        float mag = rng.range(5.8f, 8.8f);
        solarWind = {std::cos(ang) * mag, std::sin(ang) * mag};
        for (int k = 0; k < 3; ++k) {
            float sx = rng.range(0.0f, ws);
            float sz = rng.range(0.0f, ws);
            weather.strikePoints.push_back({sx, terrain.liquidSurfaceAt(sx, sz) + 1.5f, sz});
        }
    } else if (ev.fxKind == "lightning_storm") {
        // 2-3 high-voltage sky-to-ground strikes on high-elevation structures/ridges (1-2 dmg, never instant Core kill)
        int count = 2 + rng.rangeInt(0, 1);
        std::vector<int> usedIds;
        for (int k = 0; k < count; ++k) {
            Entity* target = nullptr;
            float bestY = -1e9f;
            for (auto& e : entities) {
                if (!e.alive || e.type == UnitType::Scout || e.type == UnitType::Flare) continue;
                if (std::find(usedIds.begin(), usedIds.end(), e.id) != usedIds.end()) continue;
                float score = e.y + rng.range(0.0f, 1.8f) + ((e.type == UnitType::CommandCore) ? -3.0f : 0.0f);
                if (score > bestY) { bestY = score; target = &e; }
            }
            Vec3 sp{};
            if (target && rng.nextFloat() < 0.75f) {
                usedIds.push_back(target->id);
                sp = {target->pos.x, target->y + 0.65f, target->pos.y};
                if (!isTreatyActive()) {
                    int dmg = (target->type == UnitType::CommandCore) ? 1 : (1 + rng.rangeInt(0, 1));
                    int finalDmg = checkShieldMitigation(target->ownerId, target->pos, dmg);
                    if (finalDmg > 0) {
                        if (target->type == UnitType::CommandCore) {
                            target->hp = std::max(1, target->hp - finalDmg);
                        } else {
                            target->hp -= finalDmg;
                        }
                        target->hitFlash = 1.0f;
                        if (target->hp <= 0) {
                            target->alive = false;
                            int own = target->ownerId;
                            if (target->type == UnitType::Hub || target->type == UnitType::Collector) {
                                triggerHubExplosion(*target, -1);
                            }
                            recomputeTetherConnectivity(own, -1);
                        }
                    }
                }
            } else {
                float sx = rng.range(0.0f, ws);
                float sz = rng.range(0.0f, ws);
                sp = {sx, terrain.liquidSurfaceAt(sx, sz) + 0.4f, sz};
            }
            weather.strikePoints.push_back(sp);
            beams.push_back({{sp.x, sp.y + 18.0f, sp.z}, sp, 0.0f, 0.65f, {0.72f, 0.90f, 1.0f}});
            explosions.push_back({sp, 2.8f, 0.0f, 0.65f, {0.65f, 0.88f, 1.0f}});
            spawnParticles(sp, {0.76f, 0.94f, 1.0f}, 20, 8.0f);
        }
    } else if (ev.fxKind == "seismic_quake") {
        // Crustal tremor: 1 structural stress damage to up to 2 random non-core structures (hp > 1) + subtle ground ripples
        if (!isTreatyActive()) {
            std::vector<int> candidates;
            for (const auto& e : entities) {
                if (!e.alive || e.type == UnitType::CommandCore || e.type == UnitType::Scout || e.type == UnitType::Flare) continue;
                if (e.hp <= 1) continue;
                candidates.push_back(e.id);
            }
            int hits = std::min(2, static_cast<int>(candidates.size()));
            for (int k = 0; k < hits; ++k) {
                int pick = rng.rangeInt(0, static_cast<int>(candidates.size()) - 1);
                int eid = candidates[static_cast<size_t>(pick)];
                candidates.erase(candidates.begin() + pick);
                if (Entity* target = findEntityMut(eid)) {
                    target->hp = std::max(1, target->hp - 1);
                    target->hitFlash = 0.9f;
                    terrain.deformCrater(target->pos.x, target->pos.y, 2.6f, 0.18f);
                    Vec3 sp{target->pos.x, target->y + 0.3f, target->pos.y};
                    weather.strikePoints.push_back(sp);
                    explosions.push_back({sp, 3.2f, 0.0f, 0.75f, {0.88f, 0.74f, 0.48f}});
                    spawnParticles(sp, {0.84f, 0.72f, 0.50f}, 18, 6.2f);
                }
            }
        }
        while (weather.strikePoints.size() < 3) {
            float sx = rng.range(0.0f, ws);
            float sz = rng.range(0.0f, ws);
            if (!terrain.isUnderwater(sx, sz)) terrain.deformCrater(sx, sz, 2.4f, 0.16f);
            weather.strikePoints.push_back({sx, terrain.liquidSurfaceAt(sx, sz) + 0.25f, sz});
        }
    } else if (ev.fxKind == "cryo_geyser") {
        // Erupts luminous plumes at 2-3 energy vents/pools: +2E bonus to owners with nearby collectors (or all players if none built yet) + 1 dmg near vent
        std::vector<Vec2> eruptSites;
        if (!terrain.vents.empty()) {
            std::vector<int> vIdx(terrain.vents.size());
            for (size_t i = 0; i < vIdx.size(); ++i) vIdx[i] = static_cast<int>(i);
            int count = std::min(3, std::max(2, static_cast<int>(vIdx.size())));
            count = std::min(count, static_cast<int>(vIdx.size()));
            for (int k = 0; k < count; ++k) {
                int pick = rng.rangeInt(0, static_cast<int>(vIdx.size()) - 1);
                eruptSites.push_back(terrain.vents[static_cast<size_t>(vIdx[static_cast<size_t>(pick)])].pos);
                vIdx.erase(vIdx.begin() + pick);
            }
        } else {
            for (int k = 0; k < 2; ++k) eruptSites.push_back({rng.range(0.0f, ws), rng.range(0.0f, ws)});
        }
        std::unordered_set<int> bonusPlayers;
        for (const auto& site : eruptSites) {
            Vec3 sp{site.x, terrain.liquidSurfaceAt(site.x, site.y) + 0.35f, site.y};
            weather.strikePoints.push_back(sp);
            explosions.push_back({sp, 3.4f, 0.0f, 0.90f, {0.42f, 0.92f, 1.0f}});
            spawnParticles(sp, {0.50f, 0.94f, 1.0f}, 24, 9.0f);
            for (auto& e : entities) {
                if (!e.alive || e.type == UnitType::Scout || e.type == UnitType::Flare) continue;
                float d = wrapDist2D(e.pos, site, ws);
                if (e.type == UnitType::Collector && d <= 6.0f) {
                    bonusPlayers.insert(e.ownerId);
                } else if (!isTreatyActive() && e.type != UnitType::Collector && e.type != UnitType::CommandCore && d <= 3.0f) {
                    e.hp = std::max(1, e.hp - 1);
                    e.hitFlash = 0.85f;
                }
            }
        }
        if (bonusPlayers.empty()) {
            for (auto& p : players) {
                if (p.alive) { p.energy += 2; p.stats.energyHarvested += 2; }
            }
        } else {
            for (int pid : bonusPlayers) {
                if (pid >= 0 && pid < static_cast<int>(players.size()) && players[pid].alive) {
                    players[pid].energy += 2;
                    players[pid].stats.energyHarvested += 2;
                }
            }
        }
    }

    lastEventNotice = "CATACLYSM // " + weather.name;
    terrain.waterDirty = true;
}

void GameState::beginNewRound() {
    // 1. End-of-generation Crawler march before next generation starts!
    stepCrawlers();
    checkVictory();
    if (phase == Phase::GameOver) return;

    ++roundNumber;
    updateWind();

    // Cataclysmic Weather lifecycle: expire previous 1-gen event, then trigger on 3-5 gen randomized cadence
    if (weather.active) {
        weather.turnsRemaining -= 1;
        if (weather.turnsRemaining <= 0) {
            weather.active = false;
            weather.strikePoints.clear();
        }
    }
    if (roundNumber >= weather.nextWeatherGen) {
        triggerWeatherEvent(-1);
        XorShift64 wCadRng(static_cast<uint64_t>(config.seed) ^ (static_cast<uint64_t>(roundNumber) * 0x517CC1B727220A95ULL));
        weather.nextWeatherGen = roundNumber + 3 + wCadRng.rangeInt(0, 2); // Next cataclysm in 3-5 generations
    }

    // Rotate generation lead player cleanly to next alive commander
    int nPlayers = static_cast<int>(players.size());
    if (nPlayers > 0) {
        for (int step = 1; step <= nPlayers; ++step) {
            int cand = (generationLeadPlayer + step) % nPlayers;
            if (players[cand].alive) { generationLeadPlayer = cand; break; }
        }
    }

    // Expire 2-gen Orbital Flare Zones (shared illumination)
    for (auto& fz : flareZones) fz.lifeTurns -= 1;
    flareZones.erase(std::remove_if(flareZones.begin(), flareZones.end(),
        [](const FlareZone& fz) { return fz.lifeTurns <= 0; }), flareZones.end());

    // Virus rework: spread 1 hop to untouched connected neighbors (max 1 dmg once, 1 turn disable) & remove from previous building!
    std::vector<int> spreadTargets;
    std::vector<int> clearVirusIds;
    for (const auto& e : entities) {
        if (!e.alive || e.virusTurns <= 0) continue;
        clearVirusIds.push_back(e.id);
        if (e.parentId > 0) {
            if (const Entity* par = findEntity(e.parentId)) {
                if (par->alive && !par->virusDamaged && par->virusTurns == 0) spreadTargets.push_back(par->id);
            }
        }
        for (const auto& ch : entities) {
            if (ch.alive && ch.parentId == e.id && !ch.virusDamaged && ch.virusTurns == 0) {
                spreadTargets.push_back(ch.id);
            }
        }
    }
    for (int cid : clearVirusIds) {
        if (auto* c = findEntityMut(cid)) c->virusTurns = 0;
    }
    std::unordered_set<int> infectedNow;
    for (int tid : spreadTargets) {
        if (infectedNow.count(tid)) continue;
        infectedNow.insert(tid);
        if (auto* t = findEntityMut(tid)) {
            if (!t->alive || t->virusDamaged) continue;
            t->virusTurns = 1;
            t->virusDamaged = true;
            t->hitFlash = 0.85f;
            if (!isTreatyActive()) {
                t->hp -= 1;
                if (t->hp <= 0) {
                    t->alive = false;
                    if (t->type == UnitType::CommandCore) triggerCoreCollapse(t->id, -1);
                    else if (t->type == UnitType::Hub || t->type == UnitType::Collector) triggerHubExplosion(*t, -1);
                }
            }
        }
    }

    if (!infectedNow.empty()) {
        pendingAudio.push_back({"virus_spread", "", -1});
    }

    // Process Siphon Leeches (steal 2E/gen into attacker's bank)
    for (auto& e : entities) {
        if (!e.alive || e.leechTurns <= 0) continue;
        e.leechTurns -= 1;
        int thief = e.leechOwner;
        if (e.leechTurns <= 0) e.leechOwner = -1;
        if (thief >= 0 && thief < nPlayers && players[thief].alive) {
            int drained = std::min(2, players[e.ownerId].energy);
            players[e.ownerId].energy -= drained;
            players[thief].energy += 2;
            players[thief].stats.energyHarvested += 2;
        }
    }

    // Process Repair Drone Bays (+1 HP to one damaged friendly structure within 10u)
    for (const auto& bay : entities) {
        if (!bay.alive || bay.type != UnitType::DroneBay || bay.empTurns > 0 || bay.virusTurns > 0) continue;
        Entity* bestHeal = nullptr;
        float bestD = 10.0f;
        for (auto& ally : entities) {
            if (!ally.alive || ally.ownerId != bay.ownerId || ally.id == bay.id) continue;
            if (ally.type == UnitType::Flare || ally.hp >= ally.maxHp) continue;
            float d = wrapDist2D(bay.pos, ally.pos, terrain.worldSize);
            if (d <= bestD) { bestD = d; bestHeal = &ally; }
        }
        if (bestHeal) {
            bestHeal->hp = std::min(bestHeal->maxHp, bestHeal->hp + 1);
            bestHeal->hitFlash = 0.55f;
            beams.push_back({{bay.pos.x, bay.y + 0.7f, bay.pos.y}, {bestHeal->pos.x, bestHeal->y + 0.7f, bestHeal->pos.y}, 0.0f, 0.45f, {0.28f, 0.96f, 0.55f}});
        }
    }

    for (auto& p : players) {
        if (!p.alive) continue;
        p.passedRound = false;
        int income = p.pendingReclaim + 7; // Guaranteed base +7E per generation regardless of Core EMP/Virus
        p.pendingReclaim = 0;

        for (auto& e : entities) {
            if (!e.alive || e.ownerId != p.id) continue;
            e.interceptBudget = 2;
            bool disabled = (e.empTurns > 0 || e.virusTurns > 0);
            if (e.empTurns > 0) e.empTurns -= 1;
            if (disabled) continue;
            if (e.type == UnitType::Collector) income += (e.linkedVentIdx >= 0) ? 3 : 1;
            else if (e.type == UnitType::Capacitor) e.storedEnergy += 1;
        }
        // Unlimited Energy: no 35E ceiling!
        p.energy += income;
        p.stats.energyHarvested += income;
    }

    for (auto& p : players) {
        if (p.alive) recomputeTetherConnectivity(p.id, -1);
    }
    recomputeAllFog();
    checkVictory();
}

void GameState::beginPlayerTurn(int playerId) {
    currentTurnPlayer = playerId;
    // Exact Anti-Air cooldown: ticks down strictly on the triggering attacker's turns (1st turn = still off, 2nd turn = back online!)
    for (auto& e : entities) {
        if (e.alive && e.type == UnitType::Flak && e.aaCooldownCycles > 0 &&
            (e.aaTriggeredBy == playerId || e.aaTriggeredBy < 0)) {
            e.aaCooldownCycles -= 1;
            if (e.aaCooldownCycles == 0) e.aaTriggeredBy = -1;
        }
    }
    recomputeAllFog();
    checkVictory();
    if (phase != Phase::GameOver) {
        phase = Phase::PlayerAim;
        turnClock = config.turnTimeSec > 0 ? static_cast<float>(config.turnTimeSec) : 9999.0f;
        if (players[playerId].cfg.kind == PlayerKind::Human) {
            pendingAudio.push_back({"bridge_turn", "", playerId});
        } else {
            pendingAudio.push_back({"bridge_enemy", "", playerId});
        }
    }
}

void GameState::advanceNextTurn() {
    checkVictory();
    if (phase == Phase::GameOver) return;

    int n = static_cast<int>(players.size());
    for (int step = 0; step < n; ++step) {
        int next = (currentTurnPlayer + 1 + step) % n;
        if (players[next].alive && !players[next].passedRound && players[next].energy >= 1) {
            beginPlayerTurn(next);
            return;
        }
    }

    // All surviving players passed or hit 0E -> start fresh Generation (rotating first-mover!) + refill energy!
    beginNewRound();
    if (phase == Phase::GameOver) return;
    auto order = generationTurnOrder();
    if (!order.empty()) {
        beginPlayerTurn(order.front());
    }
}

void GameState::checkVictory() {
    std::unordered_set<int> aliveTeams;
    int lastAlivePlayer = -1;
    int lastAliveTeam = -1;
    for (const auto& p : players) {
        if (p.alive) {
            aliveTeams.insert(p.cfg.team);
            lastAlivePlayer = p.id;
            lastAliveTeam = p.cfg.team;
        }
    }
    if (aliveTeams.size() <= 1 && !players.empty()) {
        phase = Phase::GameOver;
        winnerTeam = lastAliveTeam;
        winnerId = lastAlivePlayer;
        int human = firstHumanId();
        bool humanWon = players[human].alive && players[human].cfg.team == winnerTeam;
        pendingAudio.push_back({humanWon ? "bridge_victory" : "bridge_defeat", "", winnerId});
    }
}

float GameState::visibilityAt(int viewerPlayerId, Vec2 worldPos) const {
    if (!config.fogEnabled) return 1.0f;
    if (viewerPlayerId < 0 || viewerPlayerId >= static_cast<int>(players.size())) return 1.0f;
    const auto& fog = players[viewerPlayerId].fog;
    if (fog.empty()) return 1.0f;
    float gx = wrapCoord(worldPos.x, terrain.worldSize) / terrain.cellSize();
    float gz = wrapCoord(worldPos.y, terrain.worldSize) / terrain.cellSize();
    int ix = clampi(static_cast<int>(gx), 0, Terrain::GRID - 1);
    int iz = clampi(static_cast<int>(gz), 0, Terrain::GRID - 1);
    return fog[iz * Terrain::GRID + ix];
}

void GameState::recomputeFog(int playerId) {
    if (playerId < 0 || playerId >= static_cast<int>(players.size())) return;
    auto& fog = players[playerId].fog;
    if (!config.fogEnabled) {
        fog.assign(Terrain::GRID * Terrain::GRID, 1.0f);
        return;
    }
    int viewerTeam = players[playerId].cfg.team;
    fog.assign(Terrain::GRID * Terrain::GRID, 0.0f);

    float cs = terrain.cellSize();
    auto stampVision = [&](Vec2 center, float vr) {
        if (vr <= 0.5f) return;
        int rCells = static_cast<int>(std::ceil(vr / cs));
        int baseX = static_cast<int>(center.x / cs);
        int baseZ = static_cast<int>(center.y / cs);
        for (int dzIdx = -rCells; dzIdx <= rCells; ++dzIdx) {
            int iz = terrain.wrapIdx(baseZ + dzIdx);
            float wz = (static_cast<float>(iz) + 0.5f) * cs;
            float dz = wrapDelta(center.y, wz, terrain.worldSize);
            for (int dxIdx = -rCells; dxIdx <= rCells; ++dxIdx) {
                int ix = terrain.wrapIdx(baseX + dxIdx);
                float wx = (static_cast<float>(ix) + 0.5f) * cs;
                float dx = wrapDelta(center.x, wx, terrain.worldSize);
                float d = std::sqrt(dx * dx + dz * dz);
                if (d <= vr) {
                    float val = smoothstep(vr, vr * 0.74f, d);
                    float& cell = fog[iz * Terrain::GRID + ix];
                    if (val > cell) cell = val;
                }
            }
        }
    };

    for (const auto& e : entities) {
        if (!e.alive || players[e.ownerId].cfg.team != viewerTeam) continue;
        stampVision(e.pos, GameData::instance().unit(e.type).visionRadius);
    }

    // Dynamic height-dependent vision around in-flight friendly projectiles & pods (2x from MortarHub!)
    for (const auto& p : projectiles) {
        if (!p.alive || players[p.ownerId].cfg.team != viewerTeam) continue;
        float alt = std::max(0.0f, p.pos.y - terrain.heightAt(p.pos.x, p.pos.z));
        float vr = clampf(4.5f + alt * 0.95f, 4.5f, 16.0f) * p.visionMult;
        Vec2 p2{wrapCoord(p.pos.x, terrain.worldSize), wrapCoord(p.pos.z, terrain.worldSize)};
        stampVision(p2, vr);
    }

    // Item #4: Active Flare Zones reveal Fog of War for ALL players (shared illumination!)
    for (const auto& fz : flareZones) {
        stampVision(fz.pos, fz.radius);
    }
}

void GameState::recomputeAllFog() {
    for (size_t i = 0; i < players.size(); ++i) recomputeFog(static_cast<int>(i));
}

void GameState::spawnParticles(Vec3 pos, Vec3 color, int count, float speed) {
    XorShift64 rng(static_cast<uint64_t>(pos.x * 1000) ^ (nextProjId * 991));
    for (int i = 0; i < count; ++i) {
        float ang = rng.range(0.0f, TAU);
        float elev = rng.range(0.25f, 1.25f);
        float sp = rng.range(0.3f, 1.0f) * speed;
        FxParticle p;
        p.pos = pos;
        p.vel = {std::cos(ang) * std::cos(elev) * sp, std::sin(elev) * sp + 1.2f, std::sin(ang) * std::cos(elev) * sp};
        p.age = 0.0f;
        p.life = rng.range(0.35f, 0.9f);
        p.size = rng.range(0.14f, 0.34f);
        p.color = color;
        particles.push_back(p);
    }
}

bool ReplayLog::save(const std::string& path) const {
    JsonVal root = JsonVal::makeObj();
    root.obj["seed"] = JsonVal::makeNum(config.seed);
    root.obj["biome"] = JsonVal::makeNum(config.biomeId);
    root.obj["mapType"] = JsonVal::makeNum(config.mapType);
    root.obj["worldSize"] = JsonVal::makeNum(config.worldSize);
    root.obj["windMode"] = JsonVal::makeNum(config.windMode);
    root.obj["treatyRounds"] = JsonVal::makeNum(config.treatyRounds);
    root.obj["fog"] = JsonVal::makeBool(config.fogEnabled);
    JsonVal cmds = JsonVal::makeArr();
    for (const auto& c : commands) {
        JsonVal o = JsonVal::makeObj();
        o.obj["seq"] = JsonVal::makeNum(c.seq);
        o.obj["p"] = JsonVal::makeNum(c.playerId);
        o.obj["k"] = JsonVal::makeNum(static_cast<int>(c.kind));
        o.obj["l"] = JsonVal::makeNum(c.launcherId);
        o.obj["u"] = JsonVal::makeNum(c.unitTypeIdx);
        o.obj["a"] = JsonVal::makeNum(c.aimAngleRad);
        o.obj["pw"] = JsonVal::makeNum(c.power01);
        cmds.arr.push_back(std::move(o));
    }
    root.obj["cmds"] = std::move(cmds);
    return JsonParser::saveFile(path, root);
}

bool ReplayLog::load(const std::string& path) {
    JsonVal root;
    if (!JsonParser::loadFile(path, root)) return false;
    config.seed = static_cast<uint32_t>(root.getNum("seed", 40812));
    config.biomeId = root.getInt("biome", 0);
    config.mapType = clampi(root.getInt("mapType", 0), 0, 4);
    config.worldSize = static_cast<float>(root.getNum("worldSize", 96.0));
    config.windMode = root.getInt("windMode", 1);
    config.treatyRounds = root.getInt("treatyRounds", 0);
    config.fogEnabled = root.getBool("fog", true);
    commands.clear();
    if (const auto* cmds = root.get("cmds"); cmds && cmds->type == JsonVal::Array) {
        for (const auto& o : cmds->arr) {
            TurnCmd c;
            c.seq = o.getInt("seq", 0);
            c.playerId = o.getInt("p", 0);
            c.kind = static_cast<TurnCmd::Kind>(o.getInt("k", 0));
            c.launcherId = o.getInt("l", -1);
            c.unitTypeIdx = o.getInt("u", 1);
            c.aimAngleRad = static_cast<float>(o.getNum("a", 0.0));
            c.power01 = static_cast<float>(o.getNum("pw", 0.5));
            commands.push_back(c);
        }
    }
    return true;
}

} // namespace ll
