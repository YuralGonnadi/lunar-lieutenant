#include "BotAI.h"
#include <algorithm>
#include <cmath>

namespace ll {

void BotAI::solveWindCompensatedShot(const GameState& gs, const Entity& launcher, Vec2 targetPos,
                                     float noiseStd, XorShift64& rng, float& outAngleRad, float& outPower01,
                                     UnitType payloadType) {
    const UnitDef& pDef = GameData::instance().unit(payloadType);
    float weightScale = (payloadType == UnitType::Flare) ? 1.75f
                        : clampf(1.0f / std::max(0.50f, pDef.weight), 0.72f, 1.50f);
    float maxRange = GameData::instance().unit(launcher.type).launchRange * weightScale;
    Vec2 aimTarget = targetPos;

    for (int iter = 0; iter < 5; ++iter) {
        Vec2 d = wrapDelta2D(launcher.pos, aimTarget, gs.terrain.worldSize);
        float dist = clampf(d.len(), 3.4f, maxRange);
        outAngleRad = std::atan2(d.y, d.x);
        outPower01 = clampf((dist - 3.4f) / std::max(1.0f, maxRange - 3.4f), 0.12f, 1.0f);

        Vec3 vel = gs.computeLaunchVelocity(launcher.id, outAngleRad, outPower01, payloadType);
        Vec3 pos{launcher.pos.x, launcher.y + 1.3f, launcher.pos.y};
        constexpr float dt = 1.0f / 60.0f;
        for (int step = 0; step < 300; ++step) {
            vel.x += gs.solarWind.x * GameState::WIND_ACCEL_SCALE * dt;
            vel.z += gs.solarWind.y * GameState::WIND_ACCEL_SCALE * dt;
            vel.y -= GameState::GRAVITY * dt;
            pos += vel * dt;
            float groundH = gs.terrain.heightAt(pos.x, pos.z);
            if (pos.y <= groundH && step > 4) break;
        }
        Vec2 landed{wrapCoord(pos.x, gs.terrain.worldSize), wrapCoord(pos.z, gs.terrain.worldSize)};
        Vec2 err = wrapDelta2D(landed, targetPos, gs.terrain.worldSize);
        aimTarget.x = wrapCoord(aimTarget.x + err.x * 0.78f, gs.terrain.worldSize);
        aimTarget.y = wrapCoord(aimTarget.y + err.y * 0.78f, gs.terrain.worldSize);
    }

    Vec2 dFinal = wrapDelta2D(launcher.pos, aimTarget, gs.terrain.worldSize);
    float dist = clampf(dFinal.len(), 3.4f, maxRange);
    outAngleRad = std::atan2(dFinal.y, dFinal.x) + rng.range(-noiseStd * 0.045f, noiseStd * 0.045f);
    outPower01 = clampf((dist - 3.4f) / std::max(1.0f, maxRange - 3.4f) + rng.range(-noiseStd * 0.06f, noiseStd * 0.06f), 0.12f, 1.0f);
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

    // 10-tier Bot difficulty scale (0 = greenest/easiest -> 9 = reddest/hardest)
    int tier = clampi(static_cast<int>(bot.cfg.botSkill), 0, 9);
    static const float kNoiseByTier[10] = {
        2.15f, 1.75f, 1.35f, 0.98f, 0.68f, 0.44f, 0.28f, 0.18f, 0.12f, 0.07f
    };
    float noiseStd = kNoiseByTier[tier];

    // Match-persistent randomized strategy archetype:
    // 0 = Fortress/Turtle, 1 = Aggressive Rusher, 2 = Hydro-Artillery, 3 = Sneaky Saboteur (tiers 8-9!)
    uint32_t stratHash = gs.config.seed ^ static_cast<uint32_t>((botPlayerId + 1) * 7919u);
    int archetype = (tier >= 8) ? 3 : static_cast<int>(stratHash % 4u);

    const Entity* core = gs.findEntity(bot.coreEntityId);
    int botTeam = bot.cfg.team;
    float ws = gs.terrain.worldSize;
    bool treatyOn = gs.isTreatyActive();

    // Only CommandCore and Hub have canBuildStructures == true!
    std::vector<int> bLaunchers;
    for (int lid : launchers) {
        const Entity* l = gs.findEntity(lid);
        if (l && GameData::instance().unit(l->type).canBuildStructures) bLaunchers.push_back(lid);
    }

    auto tryLaunch = [&](const Entity& l, UnitType unitType, Vec2 dest, float aimNoise) -> bool {
        if (!gs.canLaunchUnit(botPlayerId, l.id, unitType)) return false;
        const UnitDef& uDef = GameData::instance().unit(unitType);
        if (!uDef.isWeapon && unitType != UnitType::Scout && unitType != UnitType::Bridge &&
            unitType != UnitType::Crawler && gs.terrain.nearestVent(dest, 4.5f) < 0 &&
            !gs.terrain.isFlatEnough(dest.x, dest.y, 0.56f)) {
            return false;
        }
        if (uDef.requiresTether && gs.wouldCordCross(l.id, dest)) return false;
        float ang = 0.0f, pw = 0.5f;
        solveWindCompensatedShot(gs, l, dest, aimNoise, rng, ang, pw, unitType);
        if (uDef.requiresTether && gs.checkAimBlock(l.id, unitType, ang).blocked) return false;
        cmd.kind = TurnCmd::Launch;
        cmd.launcherId = l.id;
        cmd.unitTypeIdx = static_cast<int>(unitType);
        cmd.aimAngleRad = ang;
        cmd.power01 = pw;
        return true;
    };

    auto countOwn = [&](UnitType ut) -> int {
        int c = 0;
        for (const auto& e : gs.entities) {
            if (e.alive && e.ownerId == botPlayerId && e.type == ut) ++c;
        }
        return c;
    };

    // 1. Capture visible/reachable open Energy Pools with Energy Collector (7E)
    if (bot.energy >= 7 && !bLaunchers.empty()) {
        for (const auto& vent : gs.terrain.vents) {
            if (gs.config.fogEnabled && gs.visibilityAt(botPlayerId, vent.pos) < 0.25f) continue;
            bool occupied = false;
            for (const auto& e : gs.entities) {
                if (e.alive && e.type != UnitType::Scout && e.type != UnitType::Flare &&
                    wrapDist2D(e.pos, vent.pos, ws) < 4.2f) {
                    occupied = true;
                    break;
                }
            }
            if (occupied) continue;

            for (int lid : bLaunchers) {
                const Entity* l = gs.findEntity(lid);
                if (!l) continue;
                float d = wrapDist2D(l->pos, vent.pos, ws);
                if (d >= 3.5f && d <= GameData::instance().unit(l->type).launchRange * 0.94f) {
                    if (tryLaunch(*l, UnitType::Collector, vent.pos, noiseStd * 0.42f)) return cmd;
                }
            }
        }
    }

    // 2. STRICTLY FOG-HONEST enemy search: only entities with visibilityAt(botPlayerId, pos) >= 0.30f!
    std::vector<const Entity*> spottedEnemies;
    for (const auto& e : gs.entities) {
        if (!e.alive || e.stealth || e.type == UnitType::Flare) continue;
        if (gs.players[e.ownerId].cfg.team == botTeam) continue;
        if (gs.visibilityAt(botPlayerId, e.pos) < 0.30f) continue;
        spottedEnemies.push_back(&e);
    }

    // 2.5 Protect CommandCore if damaged or directly threatened (tiers 3+)
    if (core && tier >= 3 && !bLaunchers.empty()) {
        bool coreThreatened = (core->hp < core->maxHp);
        for (const Entity* e : spottedEnemies) {
            if (wrapDist2D(core->pos, e->pos, ws) < 28.0f) { coreThreatened = true; break; }
        }
        if (coreThreatened) {
            if (core->hp < core->maxHp && bot.energy >= 1 && rng.nextFloat() < 0.70f) {
                if (tryLaunch(*core, UnitType::Repair, core->pos, 0.12f)) return cmd;
            }
            if (bot.energy >= 7 && countOwn(UnitType::Shield) == 0 && tier >= 5) {
                float ang = rng.range(0.0f, TAU);
                Vec2 sspot{wrapCoord(core->pos.x + std::cos(ang) * 5.2f, ws),
                           wrapCoord(core->pos.y + std::sin(ang) * 5.2f, ws)};
                if (!gs.terrain.isUnderwater(sspot.x, sspot.y) && tryLaunch(*core, UnitType::Shield, sspot, 0.15f)) return cmd;
            }
        }
    }

    // 3. Attack visible hostile targets (never waste attacks during Treaty!)
    if (!treatyOn && !spottedEnemies.empty()) {
        const Entity* bestTarget = nullptr;
        const Entity* bestLauncher = nullptr;
        float bestScore = -1e9f;
        for (const Entity* e : spottedEnemies) {
            for (int lid : launchers) {
                const Entity* l = gs.findEntity(lid);
                if (!l) continue;
                float range = GameData::instance().unit(l->type).launchRange;
                float d = wrapDist2D(l->pos, e->pos, ws);
                if (d <= range * 0.98f && d >= 3.4f) {
                    float val = 45.0f;
                    if (e->type == UnitType::CommandCore) val = 135.0f + static_cast<float>(tier) * 8.0f;
                    else if (e->type == UnitType::Collector) val = (archetype == 3) ? 105.0f : 85.0f;
                    else if (e->type == UnitType::Shield) val = 78.0f;
                    else if (e->type == UnitType::Hub || e->type == UnitType::Cannon || e->type == UnitType::MortarHub) val = 74.0f + static_cast<float>(tier) * 3.0f;
                    else if (e->type == UnitType::Scout) val = (bot.energy >= 3) ? 55.0f : 12.0f;
                    float sc = val - d * 0.85f;
                    if (sc > bestScore) { bestScore = sc; bestTarget = e; bestLauncher = l; }
                }
            }
        }

        if (bestTarget && bestLauncher) {
            bool targetShielded = false;
            for (const Entity* sh : spottedEnemies) {
                if (sh->type == UnitType::Shield && sh->empTurns == 0 && sh->virusTurns == 0 &&
                    wrapDist2D(sh->pos, bestTarget->pos, ws) <= 10.5f) {
                    targetShielded = true;
                    break;
                }
            }

            UnitType weapon = UnitType::Shell;
            if (bestTarget->type == UnitType::Scout) {
                weapon = (bot.energy >= 3) ? UnitType::Missile : UnitType::Shell;
            } else if (targetShielded && bot.energy >= 3) {
                weapon = (rng.nextFloat() < 0.65f) ? UnitType::Emp : UnitType::Missile;
            } else if (archetype == 3 && bot.energy >= 7) {
                // Sneaky Saboteur / Phantom: Leech Collectors/Hubs, Virus clusters, or Subterranean Tsar!
                float r = rng.nextFloat();
                if ((bestTarget->type == UnitType::Collector || bestTarget->type == UnitType::Hub) &&
                    bestTarget->leechTurns == 0 && r < 0.45f) {
                    weapon = UnitType::Leech;
                } else if (r < 0.72f) {
                    weapon = UnitType::Virus;
                } else {
                    weapon = UnitType::BunkerBuster;
                }
            } else if (archetype == 1 && bot.energy >= 7 && rng.nextFloat() < 0.50f) {
                weapon = UnitType::Crawler;
            } else if (archetype == 2 && bot.energy >= 1 && gs.terrain.waterDepthAt(bestTarget->pos.x, bestTarget->pos.y) > 0.05f &&
                       rng.nextFloat() < 0.45f) {
                weapon = UnitType::Thumper;
            } else if (bot.energy >= 7 && bestTarget->type == UnitType::CommandCore && rng.nextFloat() < 0.55f) {
                weapon = (rng.nextFloat() < 0.55f) ? UnitType::BunkerBuster : UnitType::Virus;
            } else if (bot.energy >= 3) {
                float r = rng.nextFloat();
                if (bestTarget->type == UnitType::Shield || bestTarget->type == UnitType::Flak) {
                    weapon = (r < 0.55f) ? UnitType::Emp : UnitType::Missile;
                } else {
                    weapon = (r < 0.70f) ? UnitType::Missile : UnitType::Emp;
                }
            } else {
                float r = rng.nextFloat();
                weapon = (r < 0.68f) ? UnitType::Shell : ((r < 0.86f) ? UnitType::Cluster : UnitType::Thumper);
            }

            if (tryLaunch(*bestLauncher, weapon, bestTarget->pos, noiseStd)) return cmd;
        }
    }

    // 4. Archetype Defense & Infrastructure around Core (Flak, Shield, DroneBay, Pylon, Mine traps, Offense/MortarHub)
    if (core && !bLaunchers.empty()) {
        auto tryAroundCore = [&](UnitType ut, float minR, float maxR) -> bool {
            for (int tries = 0; tries < 10; ++tries) {
                float ang = rng.range(0.0f, TAU);
                float rad = rng.range(minR, maxR);
                Vec2 spot{wrapCoord(core->pos.x + std::cos(ang) * rad, ws),
                          wrapCoord(core->pos.y + std::sin(ang) * rad, ws)};
                if (gs.terrain.isUnderwater(spot.x, spot.y)) continue;
                if (tryLaunch(*core, ut, spot, 0.20f)) return true;
            }
            return false;
        };

        if (bot.energy >= 1 && countOwn(UnitType::Flak) < (archetype == 0 ? 2 : 1)) {
            if (tryAroundCore(UnitType::Flak, 5.5f, 9.5f)) return cmd;
        }
        if (archetype == 0 && bot.energy >= 7 && countOwn(UnitType::Shield) == 0 && rng.nextFloat() < 0.65f) {
            if (tryAroundCore(UnitType::Shield, 4.5f, 7.2f)) return cmd;
        }
        if ((archetype == 0 || archetype == 2) && bot.energy >= 3 && countOwn(UnitType::DroneBay) == 0 && rng.nextFloat() < 0.45f) {
            if (tryAroundCore(UnitType::DroneBay, 4.5f, 7.5f)) return cmd;
        }
        if ((archetype == 0 || archetype == 3) && bot.energy >= 1 && countOwn(UnitType::Pylon) == 0 && rng.nextFloat() < 0.40f) {
            if (tryAroundCore(UnitType::Pylon, 6.5f, 10.5f)) return cmd;
        }
        if (archetype == 3 && !treatyOn && bot.energy >= 1 && countOwn(UnitType::Mine) < 3 && rng.nextFloat() < 0.45f) {
            if (tryAroundCore(UnitType::Mine, 8.5f, 15.0f)) return cmd;
        }
        if ((archetype == 1 || archetype == 2) && bot.energy >= 7 &&
            countOwn(UnitType::Cannon) + countOwn(UnitType::MortarHub) == 0 && rng.nextFloat() < 0.45f) {
            UnitType heavyHub = (archetype == 2) ? UnitType::MortarHub : UnitType::Cannon;
            if (tryAroundCore(heavyHub, 8.0f, 14.0f)) return cmd;
        }
    }

    // 5. Choose a FOG-HONEST expansion/scouting target:
    //    - If any enemy IS visible, advance toward them (Phantom shifts off-axis by ±45 deg to flank!)
    //    - If NO enemy is visible, pick a genuinely unexplored dark fog point (NEVER peek at hidden enemy cores!)
    Vec2 objectivePos{};
    bool hasSpottedObjective = false;
    if (!spottedEnemies.empty()) {
        objectivePos = spottedEnemies.front()->pos;
        hasSpottedObjective = true;
    } else {
        float lowestVis = 2.0f;
        Vec2 bestDark{rng.range(0.0f, ws), rng.range(0.0f, ws)};
        for (int s = 0; s < 16; ++s) {
            Vec2 cand{rng.range(0.0f, ws), rng.range(0.0f, ws)};
            float v = gs.visibilityAt(botPlayerId, cand);
            if (v < lowestVis) { lowestVis = v; bestDark = cand; }
        }
        objectivePos = bestDark;
    }

    // 6. Active Fog Scouting when no enemy is spotted yet (Scout Balloon 3E, Tower 1E, Flare 1E, Cluster 1E)
    if (!hasSpottedObjective && gs.config.fogEnabled && !launchers.empty()) {
        const Entity* scoutL = gs.findEntity(launchers[rng.rangeInt(0, static_cast<int>(launchers.size()) - 1)]);
        if (scoutL) {
            Vec2 dir = wrapDelta2D(scoutL->pos, objectivePos, ws).normalized();
            float maxR = GameData::instance().unit(scoutL->type).launchRange;
            float dist = clampf(rng.range(maxR * 0.72f, maxR * 0.94f), 6.0f, maxR * 0.95f);
            Vec2 dest{wrapCoord(scoutL->pos.x + dir.x * dist, ws),
                      wrapCoord(scoutL->pos.y + dir.y * dist, ws)};

            if (bot.energy >= 3 && GameData::instance().unit(scoutL->type).canBuildStructures &&
                countOwn(UnitType::Scout) < 2 && rng.nextFloat() < 0.42f) {
                if (tryLaunch(*scoutL, UnitType::Scout, dest, 0.25f)) return cmd;
            }
            if (bot.energy >= 1 && GameData::instance().unit(scoutL->type).canBuildStructures &&
                countOwn(UnitType::Tower) < 2 && !gs.terrain.isUnderwater(dest.x, dest.y) && rng.nextFloat() < 0.45f) {
                if (tryLaunch(*scoutL, UnitType::Tower, dest, 0.22f)) return cmd;
            }
            if (bot.energy >= 1 && rng.nextFloat() < 0.50f) {
                UnitType reconShot = (rng.nextFloat() < 0.55f) ? UnitType::Flare : UnitType::Cluster;
                if (tryLaunch(*scoutL, reconShot, dest, 0.30f)) return cmd;
            }
        }
    }

    // 7. Expand network with Auxiliary Hubs (7E — ONLY Hubs can chain-build!)
    if (bot.energy >= 7 && !bLaunchers.empty()) {
        const Entity* bestL = gs.findEntity(bLaunchers.front());
        float bestLD = 1e9f;
        for (int lid : bLaunchers) {
            const Entity* l = gs.findEntity(lid);
            if (!l) continue;
            float d = wrapDist2D(l->pos, objectivePos, ws);
            if (d < bestLD) { bestLD = d; bestL = l; }
        }
        if (bestL) {
            Vec2 baseDir = wrapDelta2D(bestL->pos, objectivePos, ws).normalized();
            float baseAng = std::atan2(baseDir.y, baseDir.x);
            if (archetype == 3) baseAng += (rng.nextFloat() < 0.5f ? 0.75f : -0.75f); // Sneaky off-axis flank!
            float maxR = GameData::instance().unit(bestL->type).launchRange;
            static const float offsets[] = {0.0f, 0.38f, -0.38f, 0.78f, -0.78f, 1.3f, -1.3f, 1.85f, -1.85f};
            for (float da : offsets) {
                float a = baseAng + da;
                float stepD = clampf(rng.range(maxR * 0.62f, maxR * 0.90f), 5.0f, maxR * 0.92f);
                Vec2 dest{wrapCoord(bestL->pos.x + std::cos(a) * stepD, ws),
                          wrapCoord(bestL->pos.y + std::sin(a) * stepD, ws)};
                if (gs.terrain.isUnderwater(dest.x, dest.y)) continue;
                if (tryLaunch(*bestL, UnitType::Hub, dest, 0.22f)) return cmd;
            }
        }
    }

    return cmd;
}

} // namespace ll
