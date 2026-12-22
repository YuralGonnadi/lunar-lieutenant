#include "BotAI.h"
#include <algorithm>
#include <cmath>
#include <unordered_set>

namespace ll {

namespace {

// Simulate exact ballistic flight via shared GameState::simulateBallisticPath()
bool simulateBallisticLanding(const GameState& gs, const Entity& launcher, float angleRad, float power01,
                              UnitType payloadType, Vec2& outLanded, bool& outHitWallEarly) {
    BallisticSimResult res = gs.simulateBallisticPath(launcher.id, angleRad, power01, payloadType, false, 360);
    outLanded = res.landedXZ;
    outHitWallEarly = res.hitWallEarly;
    return res.hitSurface;
}

// Count downstream tethered subtree size of an enemy node (original Moonbase Commander cascade heuristic)
int estimateVisibleSubtreeSize(const std::vector<const Entity*>& enemies, int rootId, std::unordered_set<int>& visited) {
    if (!visited.insert(rootId).second) return 0;
    int size = 1;
    for (const Entity* ch : enemies) {
        if (ch->parentId == rootId) {
            size += estimateVisibleSubtreeSize(enemies, ch->id, visited);
        }
    }
    return size;
}

// Count 1-hop directly tethered neighbors (parent + children) for Solar Spike value scoring
int countDirectTetherNeighbors(const std::vector<const Entity*>& enemies, const Entity* node) {
    int count = 0;
    for (const Entity* other : enemies) {
        if (other->id == node->id) continue;
        if (other->id == node->parentId || other->parentId == node->id) {
            ++count;
        }
    }
    return count;
}

} // namespace

void BotAI::solveWindCompensatedShot(const GameState& gs, const Entity& launcher, Vec2 targetPos,
                                     float noiseStd, XorShift64& rng, float& outAngleRad, float& outPower01,
                                     UnitType payloadType) {
    const UnitDef& pDef = GameData::instance().unit(payloadType);
    float weightScale = (payloadType == UnitType::Flare) ? 2.625f
                        : clampf(1.0f / std::max(0.45f, pDef.weight), 0.72f, 1.60f);
    float maxRange = GameData::instance().unit(launcher.type).launchRange * weightScale;
    float ws = gs.terrain.worldSize;
    Vec2 aimTarget = targetPos;

    for (int iter = 0; iter < 7; ++iter) {
        Vec2 d = wrapDelta2D(launcher.pos, aimTarget, ws);
        float dist = clampf(d.len(), 3.4f, maxRange);
        outAngleRad = std::atan2(d.y, d.x);
        outPower01 = clampf((dist - 3.8f) / std::max(1.0f, maxRange - 3.8f), 0.12f, 1.0f);

        Vec2 landed{};
        bool hitWall = false;
        simulateBallisticLanding(gs, launcher, outAngleRad, outPower01, payloadType, landed, hitWall);
        Vec2 err = wrapDelta2D(landed, targetPos, ws);
        if (err.len() < 0.25f) break;
        aimTarget.x = wrapCoord(aimTarget.x + err.x * 0.82f, ws);
        aimTarget.y = wrapCoord(aimTarget.y + err.y * 0.82f, ws);
    }

    Vec2 dFinal = wrapDelta2D(launcher.pos, aimTarget, ws);
    float dist = clampf(dFinal.len(), 3.4f, maxRange);
    outAngleRad = std::atan2(dFinal.y, dFinal.x) + rng.range(-noiseStd * 0.036f, noiseStd * 0.036f);
    outPower01 = clampf((dist - 3.8f) / std::max(1.0f, maxRange - 3.8f) + rng.range(-noiseStd * 0.045f, noiseStd * 0.045f), 0.12f, 1.0f);
}

TurnCmd BotAI::chooseCommand(const GameState& gs, int botPlayerId) {
    TurnCmd cmd;
    cmd.playerId = botPlayerId;
    cmd.kind = TurnCmd::EndTurn;

    if (botPlayerId < 0 || botPlayerId >= static_cast<int>(gs.players.size())) return cmd;
    const PlayerState& bot = gs.players[botPlayerId];
    if (!bot.alive || bot.energy < 1) return cmd;

    auto launchers = gs.validLaunchers(botPlayerId);
    if (launchers.empty()) return cmd;

    uint64_t turnSeed = static_cast<uint64_t>(gs.config.seed * 31ULL)
                      ^ static_cast<uint64_t>(gs.roundNumber * 9187ULL)
                      ^ static_cast<uint64_t>(botPlayerId * 1331ULL)
                      ^ static_cast<uint64_t>(bot.energy * 97ULL)
                      ^ static_cast<uint64_t>(gs.nextCmdSeq * 2654435761ULL);
    XorShift64 rng(turnSeed);

    // 10-tier Bot difficulty scale (0 = greenest/easiest -> 9 = reddest/Phantom Overlord)
    // Upper tiers (3..9) also differentiate by distinct strategic personalities!
    enum class BotPersonality { Standard, Recon, Economic, Fortress, Saboteur, Siege, Aggressor, Adaptive };
    int tier = clampi(static_cast<int>(bot.cfg.botSkill), 0, 9);
    BotPersonality persona = BotPersonality::Standard;
    switch (tier) {
        case 3: persona = BotPersonality::Recon; break;
        case 4: persona = BotPersonality::Economic; break;
        case 5: persona = BotPersonality::Fortress; break;
        case 6: persona = BotPersonality::Saboteur; break;
        case 7: persona = BotPersonality::Siege; break;
        case 8: persona = BotPersonality::Aggressor; break;
        case 9: persona = BotPersonality::Adaptive; break;
        default: persona = BotPersonality::Standard; break;
    }
    static const float kNoiseByTier[10] = {
        1.75f, 1.35f, 0.98f, 0.68f, 0.46f, 0.30f, 0.19f, 0.11f, 0.06f, 0.03f
    };
    float noiseStd = kNoiseByTier[tier];

    const Entity* core = gs.findEntity(bot.coreEntityId);
    int botTeam = bot.cfg.team;
    float ws = gs.terrain.worldSize;
    bool treatyOn = gs.isTreatyActive();

    // Separate build-capable hubs (Core/Hub) from all launchers (incl. Offense/Mortar)
    std::vector<const Entity*> allLaunchers;
    std::vector<const Entity*> buildLaunchers;
    std::vector<const Entity*> ownNodes;
    for (const auto& e : gs.entities) {
        if (!e.alive || e.ownerId != botPlayerId) continue;
        ownNodes.push_back(&e);
    }
    for (int lid : launchers) {
        if (const Entity* l = gs.findEntity(lid)) {
            allLaunchers.push_back(l);
            if (GameData::instance().unit(l->type).canBuildStructures) {
                buildLaunchers.push_back(l);
            }
        }
    }

    auto countOwn = [&](UnitType ut) -> int {
        int c = 0;
        for (const Entity* e : ownNodes) if (e->type == ut) ++c;
        return c;
    };

    auto hasOwnNear = [&](UnitType ut, Vec2 pos, float maxR) -> bool {
        for (const Entity* e : ownNodes) {
            if (e->type == ut && wrapDist2D(e->pos, pos, ws) <= maxR) return true;
        }
        return false;
    };

    // Safe, verified launch helper: simulates landing to stop wasted shots into cliffs/water/self!
    auto tryLaunch = [&](const Entity& l, UnitType unitType, Vec2 dest, float aimNoise, bool allowSelfNear = false) -> bool {
        if (!gs.canLaunchUnit(botPlayerId, l.id, unitType)) return false;
        const UnitDef& uDef = GameData::instance().unit(unitType);
        bool isStruct = !uDef.isWeapon && unitType != UnitType::Repair && unitType != UnitType::Reclaim;
        if (uDef.requiresTether && gs.wouldCordCross(l.id, dest)) return false;

        float ang = 0.0f, pw = 0.5f;
        solveWindCompensatedShot(gs, l, dest, aimNoise, rng, ang, pw, unitType);
        if (uDef.requiresTether && gs.checkAimBlock(l.id, unitType, ang).blocked) return false;

        // Verify actual simulated landing (skip noise for verification check)
        Vec2 landed{};
        bool hitWall = false;
        simulateBallisticLanding(gs, l, ang, pw, unitType, landed, hitWall);
        float landErr = wrapDist2D(landed, dest, ws);
        float maxAllowErr = (unitType == UnitType::Flare || unitType == UnitType::Scout) ? 6.5f
                          : (isStruct ? 2.6f : (2.2f + aimNoise * 2.0f));
        if (hitWall && unitType != UnitType::BunkerBuster) return false;
        if (landErr > maxAllowErr) return false;

        if (isStruct) {
            if (unitType != UnitType::Scout && unitType != UnitType::Bridge &&
                !(unitType == UnitType::Collector && gs.terrain.nearestVent(landed, 4.5f) >= 0) &&
                !gs.isSupportedByBridge(landed)) {
                if (gs.terrain.isUnderwater(landed.x, landed.y)) return false;
                if (!gs.terrain.isFlatEnough(landed.x, landed.y, 0.54f)) return false;
            }
            if (uDef.requiresTether && gs.wouldCordCross(l.id, landed)) return false;
            // Strictly fog-honest occupancy check: never peek at unspotted/stealth enemy units!
            for (const auto& existing : gs.entities) {
                if (!existing.alive) continue;
                bool isAllied = (gs.players[existing.ownerId].cfg.team == botTeam);
                if (!isAllied && (existing.stealth || (gs.config.fogEnabled && gs.visibilityAt(botPlayerId, existing.pos) < 0.30f))) {
                    continue;
                }
                if ((existing.type == UnitType::Scout) != (unitType == UnitType::Scout)) continue;
                if (existing.type == UnitType::Bridge && unitType != UnitType::Bridge) continue;
                if (wrapDist2D(existing.pos, landed, ws) < 2.35f) return false;
            }
        } else if (uDef.isWeapon && !allowSelfNear && unitType != UnitType::Flare && unitType != UnitType::Emp) {
            // Never nuke our own buildings with friendly blast!
            for (const Entity* ally : ownNodes) {
                if (ally->type == UnitType::Scout || ally->type == UnitType::Flare) continue;
                if (wrapDist2D(ally->pos, landed, ws) < std::max(2.3f, uDef.blastRadius * 0.92f)) {
                    return false;
                }
            }
        }

        cmd.kind = TurnCmd::Launch;
        cmd.launcherId = l.id;
        cmd.unitTypeIdx = static_cast<int>(unitType);
        cmd.aimAngleRad = ang;
        cmd.power01 = pw;
        return true;
    };

    // 0. Redeem charged Capacitors (5E playtest mode) when energy is low
    if (gs.config.enable5eUnits && bot.energy < 7) {
        for (const Entity* e : ownNodes) {
            if (e->type == UnitType::Capacitor && e->empTurns == 0 && e->virusTurns == 0 && e->storedEnergy >= 3) {
                cmd.kind = TurnCmd::RedeemCapacitor;
                cmd.launcherId = e->id;
                return cmd;
            }
        }
    }

    // 1. STRICTLY FOG-HONEST visible enemy scan
    std::vector<const Entity*> spottedEnemies;
    for (const auto& e : gs.entities) {
        if (!e.alive || e.stealth || e.type == UnitType::Flare) continue;
        if (gs.players[e.ownerId].cfg.team == botTeam) continue;
        if (gs.visibilityAt(botPlayerId, e.pos) < 0.30f) continue;
        spottedEnemies.push_back(&e);
    }

    // Find uncaptured visible Energy Pools/Vents (strictly fog-honest occupancy check)
    std::vector<Vec2> openVents;
    for (const auto& vent : gs.terrain.vents) {
        if (gs.config.fogEnabled && gs.visibilityAt(botPlayerId, vent.pos) < 0.25f) continue;
        bool occupied = false;
        for (const auto& e : gs.entities) {
            if (!e.alive || e.type == UnitType::Scout || e.type == UnitType::Flare) continue;
            bool isAllied = (gs.players[e.ownerId].cfg.team == botTeam);
            if (!isAllied && (e.stealth || (gs.config.fogEnabled && gs.visibilityAt(botPlayerId, e.pos) < 0.30f))) {
                continue;
            }
            if (wrapDist2D(e.pos, vent.pos, ws) < 4.2f) {
                occupied = true;
                break;
            }
        }
        if (!occupied) openVents.push_back(vent.pos);
    }

    // 2. ECONOMY PRIORITY: Capture reachable open Energy Pools with Collectors (7E)
    if (bot.energy >= 7 && !buildLaunchers.empty() && !openVents.empty()) {
        for (const Vec2& vpos : openVents) {
            const Entity* bestL = nullptr;
            float bestD = 1e9f;
            for (const Entity* l : buildLaunchers) {
                float maxR = GameData::instance().unit(l->type).launchRange * 0.94f;
                float d = wrapDist2D(l->pos, vpos, ws);
                if (d >= 3.5f && d <= maxR && d < bestD) {
                    bestD = d;
                    bestL = l;
                }
            }
            if (bestL) {
                if (tryLaunch(*bestL, UnitType::Collector, vpos, noiseStd * 0.30f)) return cmd;
                // If water blocked the Collector tether, drop a 1E Water Bridge halfway!
                if (bot.energy >= 8 && gs.tetherCrossesWater(bestL->pos, vpos)) {
                    Vec2 delta = wrapDelta2D(bestL->pos, vpos, ws);
                    for (float frac : {0.50f, 0.38f, 0.62f}) {
                        Vec2 bp{wrapCoord(bestL->pos.x + delta.x * frac, ws),
                                wrapCoord(bestL->pos.y + delta.y * frac, ws)};
                        if (gs.terrain.isUnderwater(bp.x, bp.y) && !gs.isSupportedByBridge(bp)) {
                            if (tryLaunch(*bestL, UnitType::Bridge, bp, noiseStd * 0.25f)) return cmd;
                        }
                    }
                }
            }
        }
    }

    // 3. EXPOSED-NODE FORTIFICATION (adapted from aiPlayer.js::_findMostExposedNode)
    const Entity* mostExposed = core;
    if (!spottedEnemies.empty() && !buildLaunchers.empty()) {
        float minED = 1e9f;
        for (const Entity* h : buildLaunchers) {
            for (const Entity* en : spottedEnemies) {
                float d = wrapDist2D(h->pos, en->pos, ws);
                if (d < minED) { minED = d; mostExposed = h; }
            }
        }
    }
    auto tryBuildNear = [&](const Entity* anchor, UnitType ut, float minR, float maxR) -> bool {
        if (!anchor) return false;
        for (int tries = 0; tries < 14; ++tries) {
            float ang = rng.range(0.0f, TAU);
            float rad = rng.range(minR, maxR);
            Vec2 spot{wrapCoord(anchor->pos.x + std::cos(ang) * rad, ws),
                      wrapCoord(anchor->pos.y + std::sin(ang) * rad, ws)};
            if (tryLaunch(*anchor, ut, spot, noiseStd * 0.25f)) return true;
        }
        return false;
    };

    // Repair critically damaged Core or threatened Hub (1E)
    if (tier >= 2 && bot.energy >= 1 && !buildLaunchers.empty()) {
        const Entity* healTarget = nullptr;
        if (core && core->hp <= core->maxHp - 2) {
            healTarget = core;
        } else if (mostExposed && mostExposed->hp <= mostExposed->maxHp - 2) {
            healTarget = mostExposed;
        }
        if (healTarget) {
            for (const Entity* l : buildLaunchers) {
                float d = wrapDist2D(l->pos, healTarget->pos, ws);
                if (d <= GameData::instance().unit(l->type).launchRange * 0.90f) {
                    if (tryLaunch(*l, UnitType::Repair, healTarget->pos, 0.08f, true)) return cmd;
                }
            }
        }
    }

    // Shield threatened Core or exposed forward Hub (7E) — Fortress & Adaptive fortify proactively!
    if (tier >= 3 && bot.energy >= 7 && mostExposed && (!spottedEnemies.empty() || persona == BotPersonality::Fortress)) {
        bool underThreat = (mostExposed->hp < mostExposed->maxHp) || (persona == BotPersonality::Fortress && countOwn(UnitType::Collector) >= 1);
        for (const Entity* en : spottedEnemies) {
            float threatRange = (persona == BotPersonality::Fortress || persona == BotPersonality::Adaptive) ? 42.0f : 34.0f;
            if (wrapDist2D(mostExposed->pos, en->pos, ws) < threatRange) { underThreat = true; break; }
        }
        if (underThreat && !hasOwnNear(UnitType::Shield, mostExposed->pos, 10.5f)) {
            if (tryBuildNear(mostExposed, UnitType::Shield, 4.2f, 7.2f)) return cmd;
        }
    }

    // Economic personality invests in Capacitors (5E mode) once core economy is rolling
    if (gs.config.enable5eUnits && (persona == BotPersonality::Economic || persona == BotPersonality::Adaptive) &&
        bot.energy >= 5 && countOwn(UnitType::Collector) >= 1 && countOwn(UnitType::Capacitor) < 2 && core) {
        if (tryBuildNear(core, UnitType::Capacitor, 4.5f, 8.5f)) return cmd;
    }

    // 4. SUBTREE CASCADE & TACTICAL OFFENSE (Moonbase Commander Hard AI core!)
    if (!treatyOn && !spottedEnemies.empty()) {
        struct TargetCandidate {
            const Entity* target = nullptr;
            const Entity* launcher = nullptr;
            float score = -1e9f;
            float dist = 0.0f;
            int subtree = 1;
            int neighbors = 0;
            const Entity* coveringShield = nullptr;
        };
        TargetCandidate best;

        // Pre-filter active enemy shields & precompute child counts in O(E) instead of O(E^3)
        std::vector<const Entity*> enemyShields;
        enemyShields.reserve(8);
        const size_t nEn = spottedEnemies.size();
        std::vector<std::vector<size_t>> enChildren(nEn);
        std::vector<int> enParentIdx(nEn, -1);
        for (size_t i = 0; i < nEn; ++i) {
            const Entity* e = spottedEnemies[i];
            if (e->type == UnitType::Shield && e->empTurns == 0 && e->virusTurns == 0) {
                enemyShields.push_back(e);
            }
            if (e->parentId >= 0) {
                for (size_t j = 0; j < nEn; ++j) {
                    if (spottedEnemies[j]->id == e->parentId) {
                        enChildren[j].push_back(i);
                        enParentIdx[i] = static_cast<int>(j);
                        break;
                    }
                }
            }
        }
        std::vector<int> subtreeCache(nEn, -1);
        std::vector<uint8_t> subtreeVis(nEn, 0);
        auto getSubtree = [&](auto&& self, size_t idx) -> int {
            if (subtreeCache[idx] >= 0) return subtreeCache[idx];
            if (subtreeVis[idx]) return 0;
            subtreeVis[idx] = 1;
            int sz = 1;
            for (size_t ch : enChildren[idx]) sz += self(self, ch);
            subtreeVis[idx] = 0;
            subtreeCache[idx] = sz;
            return sz;
        };

        for (size_t ei = 0; ei < nEn; ++ei) {
            const Entity* en = spottedEnemies[ei];
            int subtree = (tier >= 2) ? getSubtree(getSubtree, ei) : 1;
            int neighbors = static_cast<int>(enChildren[ei].size()) + (enParentIdx[ei] >= 0 ? 1 : 0);

            // Check if target is under an active enemy Shield dome
            const Entity* covShield = nullptr;
            for (const Entity* sh : enemyShields) {
                if (wrapDistSq2D(sh->pos, en->pos, ws) <= 10.5f * 10.5f) {
                    covShield = sh;
                    break;
                }
            }

            float baseVal = 45.0f;
            if (en->type == UnitType::CommandCore) baseVal = 165.0f + static_cast<float>(tier) * 10.0f;
            else if (en->type == UnitType::Collector) baseVal = 105.0f;
            else if (en->type == UnitType::Shield) baseVal = 92.0f;
            else if (en->type == UnitType::Hub || en->type == UnitType::Cannon || en->type == UnitType::MortarHub) baseVal = 88.0f;
            else if (en->type == UnitType::Flak || en->type == UnitType::DroneBay) baseVal = 70.0f;
            else if (en->type == UnitType::Scout) baseVal = (bot.energy >= 3) ? 50.0f : 14.0f;

            // Subtree cascade multiplier + inverse HP (prioritize bottleneck hubs that collapse entire branches!)
            float cascadeBonus = (tier >= 2) ? (static_cast<float>(subtree) * 44.0f / static_cast<float>(std::max(1, en->hp))) : 0.0f;
            float spikeBonus = (neighbors >= 2 && bot.energy >= 3) ? static_cast<float>(neighbors) * 26.0f : 0.0f;
            float killBonus = (en->hp <= 3) ? 45.0f : ((en->hp == 4 && bot.energy >= 3) ? 30.0f : 0.0f);
            float shieldPenalty = (covShield && bot.energy < 3) ? -45.0f : 0.0f;

            for (const Entity* l : allLaunchers) {
                float range = GameData::instance().unit(l->type).launchRange;
                float d = wrapDist2D(l->pos, en->pos, ws);
                if (d < 3.6f || d > range * 0.97f) continue;

                float sc = baseVal + cascadeBonus + spikeBonus + killBonus + shieldPenalty - d * 0.55f;
                if (sc > best.score) {
                    best = {en, l, sc, d, subtree, neighbors, covShield};
                }
            }
        }

        if (best.target && best.launcher) {
            const Entity* tgt = best.target;
            const Entity* ln = best.launcher;

            // A) Enemy Shield Breaking Combo: fire EMP JUST OUTSIDE the 10.5u dome (at 11.4u) so it disables Shield without frying!
            if (best.coveringShield && bot.energy >= 3 && tier >= 3) {
                Vec2 shToLauncher = wrapDelta2D(best.coveringShield->pos, ln->pos, ws);
                if (shToLauncher.lenSq() > 0.1f) {
                    Vec2 dir = shToLauncher.normalized();
                    Vec2 empSpot{wrapCoord(best.coveringShield->pos.x + dir.x * 11.4f, ws),
                                 wrapCoord(best.coveringShield->pos.y + dir.y * 11.4f, ws)};
                    if (tryLaunch(*ln, UnitType::Emp, empSpot, noiseStd * 0.45f, true)) return cmd;
                }
                // Fallback if EMP couldn't reach edge: Subterranean Tsar goes UNDER the Shield dome!
                if (bot.energy >= 7 && tryLaunch(*ln, UnitType::BunkerBuster, tgt->pos, noiseStd * 0.65f)) return cmd;
            }

            // B) Balloon sniping with Guided Missile
            if (tgt->type == UnitType::Scout && bot.energy >= 3) {
                if (tryLaunch(*ln, UnitType::Missile, tgt->pos, noiseStd * 0.6f)) return cmd;
            }

            // C) Solar Spike (3E) on clustered tethered nodes (3 dmg + 2 dmg * neighbors!)
            if (bot.energy >= 3 && tier >= 2 && best.neighbors >= 2) {
                if (tryLaunch(*ln, UnitType::Spike, tgt->pos, noiseStd * 0.65f)) return cmd;
            }

            // D) High-value 7E ordnance on healthy Core / Collector / Hub clusters (weighted by personality)
            if (bot.energy >= 7 && tier >= 4 && tgt->hp >= 4 && !best.coveringShield) {
                float r = rng.nextFloat();
                if (persona == BotPersonality::Saboteur) {
                    if ((tgt->type == UnitType::Collector || tgt->type == UnitType::Hub) && tgt->leechTurns == 0 && r < 0.55f) {
                        if (tryLaunch(*ln, UnitType::Leech, tgt->pos, noiseStd * 0.6f)) return cmd;
                    }
                    if (tgt->virusTurns == 0 && r < 0.85f) {
                        if (tryLaunch(*ln, UnitType::Virus, tgt->pos, noiseStd * 0.6f)) return cmd;
                    }
                } else if (persona == BotPersonality::Siege) {
                    if (r < 0.60f) {
                        if (tryLaunch(*ln, UnitType::BunkerBuster, tgt->pos, noiseStd * 0.55f)) return cmd;
                    }
                } else if (persona == BotPersonality::Aggressor) {
                    if (!gs.terrain.isUnderwater(tgt->pos.x, tgt->pos.y) && r < 0.72f) {
                        if (tryLaunch(*ln, UnitType::Crawler, tgt->pos, noiseStd * 0.65f)) return cmd;
                    }
                }
                if ((tgt->type == UnitType::Collector || tgt->type == UnitType::Hub) && tgt->leechTurns == 0 && r < 0.30f) {
                    if (tryLaunch(*ln, UnitType::Leech, tgt->pos, noiseStd * 0.7f)) return cmd;
                } else if (best.neighbors >= 2 && tgt->virusTurns == 0 && r < 0.55f) {
                    if (tryLaunch(*ln, UnitType::Virus, tgt->pos, noiseStd * 0.7f)) return cmd;
                } else if (r < 0.75f && !gs.terrain.isUnderwater(tgt->pos.x, tgt->pos.y)) {
                    if (tryLaunch(*ln, UnitType::Crawler, tgt->pos, noiseStd * 0.75f)) return cmd;
                }
            }

            // E) Cost-efficient lethal finisher: 1E Bomb kills <=3 HP exposed targets cleanly!
            if (tgt->hp <= 3 && !best.coveringShield) {
                if (tryLaunch(*ln, UnitType::Shell, tgt->pos, noiseStd * 0.75f)) return cmd;
            }

            // F) Precision 3E Guided Missile (4 dmg) or Solar Spike (3+2*N dmg)
            if (bot.energy >= 3) {
                UnitType midWpn = (best.neighbors >= 1 && rng.nextFloat() < 0.55f) ? UnitType::Spike : UnitType::Missile;
                if (tryLaunch(*ln, midWpn, tgt->pos, noiseStd * 0.70f)) return cmd;
            }

            // G) Reliable 1E Bomb fallback
            if (tryLaunch(*ln, UnitType::Shell, tgt->pos, noiseStd * 0.85f)) return cmd;
        }
    }

    // 5. STRATEGIC INFRASTRUCTURE: Offense Hub (46.8u range), Anti-Air, DroneBay, Tesla Pylon
    if (!buildLaunchers.empty() && core) {
        int desiredAA = (persona == BotPersonality::Fortress) ? 3 : ((tier >= 5) ? 2 : 1);
        if (bot.energy >= 1 && countOwn(UnitType::Flak) < desiredAA) {
            if (tryBuildNear(mostExposed ? mostExposed : core, UnitType::Flak, 5.0f, 9.2f)) return cmd;
        }
        // Build an Offense Hub or Siege Mortar Hub once we have economy or spotted enemies beyond 24u
        bool enemyOutOfCoreRange = false;
        for (const Entity* en : spottedEnemies) {
            if (wrapDist2D(mostExposed->pos, en->pos, ws) > 23.0f) { enemyOutOfCoreRange = true; break; }
        }
        int desiredHeavyHubs = (persona == BotPersonality::Siege) ? 3 : 2;
        if (bot.energy >= 7 && tier >= 3 && (countOwn(UnitType::Collector) >= 1 || enemyOutOfCoreRange || persona == BotPersonality::Siege) &&
            countOwn(UnitType::Cannon) + countOwn(UnitType::MortarHub) < desiredHeavyHubs) {
            float cannonChance = (persona == BotPersonality::Siege) ? 0.45f : 0.65f;
            UnitType heavyHub = (rng.nextFloat() < cannonChance) ? UnitType::Cannon : UnitType::MortarHub;
            if (tryBuildNear(mostExposed ? mostExposed : core, heavyHub, 6.5f, 13.5f)) return cmd;
        }
        float droneChance = (persona == BotPersonality::Fortress || persona == BotPersonality::Adaptive) ? 0.80f : 0.45f;
        if (bot.energy >= 3 && tier >= 4 && countOwn(UnitType::DroneBay) == 0 && rng.nextFloat() < droneChance) {
            if (tryBuildNear(core, UnitType::DroneBay, 4.5f, 7.5f)) return cmd;
        }
        float pylonChance = (persona == BotPersonality::Fortress) ? 0.75f : 0.35f;
        if (bot.energy >= 1 && tier >= 4 && countOwn(UnitType::Pylon) == 0 && rng.nextFloat() < pylonChance) {
            if (tryBuildNear(core, UnitType::Pylon, 6.0f, 9.5f)) return cmd;
        }
    }

    // 6. EXPANSION OBJECTIVE: Nearest uncaptured Energy Pool, else nearest spotted enemy, else darkest fog sector!
    Vec2 objectivePos{};
    bool hasConcreteObjective = false;
    if (!openVents.empty() && !buildLaunchers.empty()) {
        float bestVD = 1e9f;
        for (const Vec2& vp : openVents) {
            for (const Entity* l : buildLaunchers) {
                float d = wrapDist2D(l->pos, vp, ws);
                if (d < bestVD) { bestVD = d; objectivePos = vp; hasConcreteObjective = true; }
            }
        }
    } else if (!spottedEnemies.empty()) {
        objectivePos = spottedEnemies.front()->pos;
        hasConcreteObjective = true;
    } else {
        float lowestVis = 2.0f;
        Vec2 bestDark{rng.range(0.0f, ws), rng.range(0.0f, ws)};
        for (int s = 0; s < 20; ++s) {
            Vec2 cand{rng.range(0.0f, ws), rng.range(0.0f, ws)};
            float v = gs.visibilityAt(botPlayerId, cand);
            if (v < lowestVis) { lowestVis = v; bestDark = cand; }
        }
        objectivePos = bestDark;
    }

    // 7. CHAIN AUXILIARY HUBS (7E) TOWARD OBJECTIVE (Energy Pool / Enemy / Unexplored Sector)
    if (bot.energy >= 7 && !buildLaunchers.empty()) {
        const Entity* bestL = buildLaunchers.front();
        float bestLD = 1e9f;
        for (const Entity* l : buildLaunchers) {
            float d = wrapDist2D(l->pos, objectivePos, ws);
            if (d < bestLD) { bestLD = d; bestL = l; }
        }
        if (bestL) {
            Vec2 baseDir = wrapDelta2D(bestL->pos, objectivePos, ws).normalized();
            float baseAng = std::atan2(baseDir.y, baseDir.x);
            float maxR = GameData::instance().unit(bestL->type).launchRange;
            static const float offsets[] = {0.0f, 0.32f, -0.32f, 0.68f, -0.68f, 1.15f, -1.15f, 1.75f, -1.75f};
            for (float da : offsets) {
                float a = baseAng + da;
                float stepD = clampf(std::min(bestLD * 0.72f, maxR * 0.84f), 8.0f, maxR * 0.88f);
                Vec2 dest{wrapCoord(bestL->pos.x + std::cos(a) * stepD, ws),
                          wrapCoord(bestL->pos.y + std::sin(a) * stepD, ws)};
                if (tryLaunch(*bestL, UnitType::Hub, dest, noiseStd * 0.30f)) return cmd;
            }
        }
    }

    // 8. ACTIVE FOG SCOUTING (Relay Tower 1E, Recon Balloon 3E, Flare 1E) when no enemies spotted
    if (spottedEnemies.empty() && gs.config.fogEnabled && !allLaunchers.empty()) {
        const Entity* scoutL = allLaunchers[rng.rangeInt(0, static_cast<int>(allLaunchers.size()) - 1)];
        Vec2 dir = wrapDelta2D(scoutL->pos, objectivePos, ws).normalized();
        float maxR = GameData::instance().unit(scoutL->type).launchRange;
        float dist = clampf(rng.range(maxR * 0.72f, maxR * 0.94f), 7.0f, maxR * 0.95f);
        Vec2 dest{wrapCoord(scoutL->pos.x + dir.x * dist, ws),
                  wrapCoord(scoutL->pos.y + dir.y * dist, ws)};

        int maxTowers = (persona == BotPersonality::Recon) ? 5 : 3;
        int maxScouts = (persona == BotPersonality::Recon) ? 3 : 2;
        if (bot.energy >= 1 && GameData::instance().unit(scoutL->type).canBuildStructures &&
            countOwn(UnitType::Tower) < maxTowers) {
            if (tryLaunch(*scoutL, UnitType::Tower, dest, 0.18f)) return cmd;
        }
        if (bot.energy >= 3 && GameData::instance().unit(scoutL->type).canBuildStructures &&
            countOwn(UnitType::Scout) < maxScouts) {
            if (tryLaunch(*scoutL, UnitType::Scout, dest, 0.22f)) return cmd;
        }
        if (bot.energy >= 1 && (!hasConcreteObjective || persona == BotPersonality::Recon)) {
            if (tryLaunch(*scoutL, UnitType::Flare, dest, 0.25f)) return cmd;
        }
    }

    return cmd;
}

} // namespace ll
