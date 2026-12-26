#include "ll_sim_bridge.h"
#include <cmath>
#include <cstring>
#include <memory>
#include <vector>

namespace {

constexpr int IMAGE_FORMAT_RGBAF = 11;

void hash_bytes(uint64_t& h, const void* ptr, size_t len) {
    const auto* b = static_cast<const uint8_t*>(ptr);
    for (size_t i = 0; i < len; ++i) {
        h ^= static_cast<uint64_t>(b[i]);
        h *= 1099511628211ULL;
    }
}

template <typename T>
void hash_val(uint64_t& h, const T& v) {
    hash_bytes(h, &v, sizeof(T));
}

void hash_float(uint64_t& h, float f) {
    if (f == 0.0f) f = 0.0f; // normalize -0.0f
    uint32_t bits = 0;
    std::memcpy(&bits, &f, sizeof(bits));
    hash_val(h, bits);
}

const gdmini::Variant& phase_to_variant(ll::GameState::Phase p) {
    switch (p) {
        case ll::GameState::Phase::PlayerAim: return gdmini::intern_lit("PlayerAim");
        case ll::GameState::Phase::ProjectileFlight: return gdmini::intern_lit("ProjectileFlight");
        case ll::GameState::Phase::ResolveDelay: return gdmini::intern_lit("ResolveDelay");
        case ll::GameState::Phase::GameOver: return gdmini::intern_lit("GameOver");
    }
    return gdmini::intern_lit("PlayerAim");
}

const gdmini::Variant& unit_type_id_variant(ll::UnitType t) {
    const auto& idStr = ll::GameData::instance().unit(t).id;
    // Keyed by pointer to the stable std::string::c_str() inside GameData::units_ vector
    return gdmini::key_table().get_literal(idStr.c_str());
}

const char* category_to_string(ll::UnitCategory c) {
    switch (c) {
        case ll::UnitCategory::Core: return "CORE";
        case ll::UnitCategory::Infra: return "INFRA";
        case ll::UnitCategory::Defense: return "DEFENSE";
        case ll::UnitCategory::Ordnance: return "ORDNANCE";
    }
    return "ORDNANCE";
}

} // namespace

LLSimBridge::LLSimBridge() {
    dataLoaded_ = ll::GameData::instance().load("data");
}

bool LLSimBridge::load_data(const std::string& dataDir) {
    dataLoaded_ = ll::GameData::instance().load(dataDir);
    return dataLoaded_;
}

bool LLSimBridge::load_data_from_json(const std::string& factionsJson, const std::string& unitsJson) {
    dataLoaded_ = ll::GameData::instance().loadFromJson(factionsJson, unitsJson);
    return dataLoaded_;
}

int64_t LLSimBridge::get_state_version() const {
    return static_cast<int64_t>(gs_.stateVersion);
}

void LLSimBridge::set_auto_timeout_enabled(bool enabled) {
    gs_.autoTimeoutEnabled = enabled;
}

bool LLSimBridge::set_player_kind(int playerId, int kind) {
    ll::PlayerKind pk = ll::PlayerKind::Off;
    if (kind == 0) pk = ll::PlayerKind::Human;
    else if (kind == 1) pk = ll::PlayerKind::Bot;
    else if (kind == 2) pk = ll::PlayerKind::Remote;
    bool ok = gs_.setPlayerKind(playerId, pk);
    if (ok) invalidate_snapshot_caches();
    return ok;
}

void LLSimBridge::invalidate_snapshot_caches() const {
    cachedMatchStateValid_ = false;
    cachedEntitiesValid_ = false;
    cachedProjectilesValid_ = false;
    cachedPlayersValid_ = false;
    cachedFullHashValid_ = false;
    aimCache_.valid = false;
}

uint64_t LLSimBridge::compute_match_state_meta_sig(int viewerId) const {
    uint64_t h = 14695981039346656037ULL;
    auto mix64 = [&](uint64_t v) {
        h ^= v;
        h *= 1099511628211ULL;
    };
    mix64(static_cast<uint64_t>(gs_.phase));
    mix64(static_cast<uint64_t>(gs_.currentTurnPlayer));
    mix64(static_cast<uint64_t>(gs_.generationLeadPlayer));
    mix64(static_cast<uint64_t>(gs_.roundNumber));
    mix64(static_cast<uint64_t>(gs_.winnerId));
    mix64(static_cast<uint64_t>(gs_.winnerTeam));
    mix64(static_cast<uint64_t>(gs_.config.turnTimeSec));
    mix64(static_cast<uint64_t>(gs_.terrain.biomeId));
    mix64(static_cast<uint64_t>(gs_.terrain.mapType));
    mix64(static_cast<uint64_t>(gs_.config.seed));
    mix64(static_cast<uint64_t>(gs_.config.treatyRounds));
    uint64_t flags = (gs_.isTreatyActive() ? 1ULL : 0ULL)
                   | (gs_.config.fogEnabled ? 2ULL : 0ULL)
                   | (gs_.config.enable5eUnits ? 4ULL : 0ULL)
                   | (gs_.config.geothermalVents ? 8ULL : 0ULL)
                   | (gs_.weather.active ? 16ULL : 0ULL)
                   | (gs_.config.shieldPanelDestruction ? 32ULL : 0ULL)
                   | (gs_.config.destructibleShieldPylons ? 64ULL : 0ULL)
                   | (gs_.config.enableRedundancyHub ? 128ULL : 0ULL);
    mix64(flags);
    mix64(static_cast<uint64_t>(viewerId));
    uint32_t aliveMask = 0;
    for (size_t i = 0; i < gs_.players.size(); ++i) {
        if (gs_.players[i].alive) aliveMask |= (1u << i);
    }
    mix64(aliveMask | (static_cast<uint64_t>(gs_.players.size()) << 32));
    hash_float(h, gs_.solarWind.x);
    hash_float(h, gs_.solarWind.y);
    hash_float(h, gs_.terrain.worldSize);
    if (!gs_.terrain.mapName.empty()) {
        hash_bytes(h, gs_.terrain.mapName.data(), gs_.terrain.mapName.size());
    }
    mix64(gs_.lastEventNotice.size());
    if (!gs_.lastEventNotice.empty()) {
        hash_bytes(h, gs_.lastEventNotice.data(), gs_.lastEventNotice.size());
    }
    mix64(static_cast<uint64_t>(gs_.weather.id));
    mix64(static_cast<uint64_t>(gs_.weather.generation));
    mix64(static_cast<uint64_t>(gs_.weather.nextWeatherGen));
    mix64(static_cast<uint64_t>(gs_.weather.strikePoints.size()));
    return h;
}

gdmini::Array LLSimBridge::get_replay_commands() const {
    gdmini::Array out;
    for (const auto& c : gs_.replay.commands) {
        gdmini::Dictionary d;
        d.set("seq", c.seq);
        d.set("player_id", c.playerId);
        d.set("kind", static_cast<int>(c.kind));
        d.set("launcher_id", c.launcherId);
        d.set("unit_type", c.unitTypeIdx);
        d.set("angle_rad", c.aimAngleRad);
        d.set("power01", c.power01);
        out.push_back(d.to_variant());
    }
    return out;
}

void LLSimBridge::start_match(gdmini::Dictionary& cfgDict) {
    if (!dataLoaded_) {
        dataLoaded_ = ll::GameData::instance().load("data");
    }

    ll::MatchConfig cfg;
    cfg.seed = static_cast<uint32_t>(cfgDict.get_int("seed", 40812));
    cfg.biomeId = static_cast<int>(cfgDict.get_int("biome_id", 0));
    cfg.mapType = static_cast<int>(cfgDict.get_int("map_type", 0));
    cfg.worldSize = static_cast<float>(cfgDict.get_float("world_size", 144.0));
    cfg.windMode = static_cast<int>(cfgDict.get_int("wind_mode", 1));
    cfg.turnTimeSec = static_cast<int>(cfgDict.get_int("turn_time_sec", 60));
    cfg.treatyRounds = static_cast<int>(cfgDict.get_int("treaty_rounds", 0));
    cfg.fogEnabled = cfgDict.get_bool("fog_enabled", true);
    cfg.enable5eUnits = cfgDict.get_bool("enable_5e_units", false);
    cfg.geothermalVents = cfgDict.get_bool("geothermal_vents", false);
    cfg.shieldPanelDestruction = cfgDict.get_bool("shield_panel_destruction", false);
    cfg.destructibleShieldPylons = cfgDict.get_bool("destructible_shield_pylons", false);
    cfg.enableRedundancyHub = cfgDict.get_bool("enable_redundancy_hub", false);
    cfg.customMapPath = cfgDict.get_string("custom_map_path", "");

    // Defaults if players array is not supplied: 1 Human + 1 Bot
    cfg.players[0] = {"LIEUTENANT", ll::PlayerKind::Human, 0, 0, 0, ll::BotSkill::Captain};
    cfg.players[1] = {"BOT ARIS", ll::PlayerKind::Bot, 1, 1, 1, ll::BotSkill::Captain};
    for (int i = 2; i < 8; ++i) {
        cfg.players[i] = {"SLOT " + std::to_string(i + 1), ll::PlayerKind::Off, i % 4, i % 8, i, ll::BotSkill::Captain};
    }

    if (auto* pPlayers = cfgDict.get_ptr("players")) {
        gdmini::Array arr;
        if (gdmini::Array::from_variant(pPlayers, arr)) {
            int64_t n = arr.size();
            for (int i = 0; i < 8; ++i) {
                if (i >= n) {
                    cfg.players[i].kind = ll::PlayerKind::Off;
                    continue;
                }
                gdmini::Dictionary pd;
                if (gdmini::Dictionary::from_variant(arr.at(i), pd)) {
                    cfg.players[i].name = pd.get_string("name", cfg.players[i].name);
                    int kindVal = static_cast<int>(pd.get_int("kind", static_cast<int>(cfg.players[i].kind)));
                    if (kindVal == 0) cfg.players[i].kind = ll::PlayerKind::Human;
                    else if (kindVal == 1) cfg.players[i].kind = ll::PlayerKind::Bot;
                    else cfg.players[i].kind = ll::PlayerKind::Off;
                    cfg.players[i].factionId = static_cast<int>(pd.get_int("faction_id", i % 4));
                    cfg.players[i].colorId = static_cast<int>(pd.get_int("color_id", i % 8));
                    cfg.players[i].team = static_cast<int>(pd.get_int("team", i));
                    cfg.players[i].botSkill = static_cast<ll::BotSkill>(ll::clampi(static_cast<int>(pd.get_int("bot_skill", 1)), 0, 9));
                    cfg.players[i].rosterSlot = static_cast<int>(pd.get_int("roster_slot", i));
                    std::string sidStr = pd.get_string("steam_id", "");
                    if (!sidStr.empty()) {
                        try {
                            cfg.players[i].steamId = static_cast<uint64_t>(std::stoull(sidStr));
                        } catch (...) {
                            cfg.players[i].steamId = 0;
                        }
                    } else {
                        cfg.players[i].steamId = static_cast<uint64_t>(pd.get_int("steam_id", 0));
                    }
                }
            }
        }
    }

    gs_.startMatch(cfg);
    terrainDirty_ = true;
    liquidDirty_ = true;
    lastLiquidTerrainVer_ = gs_.terrain.terrainVersion;
    cachedTerrainHashVer_ = 0;
    invalidate_snapshot_caches();
}

void LLSimBridge::step_sim(float dt) {
    bool hadFlight = (gs_.phase == ll::GameState::Phase::ProjectileFlight);
    bool hadWater = (gs_.terrain.waterFlowTimer > 0.0f);
    int prevRound = gs_.roundNumber;
    int prevTurn = gs_.currentTurnPlayer;

    gs_.step(dt);

    if (gs_.terrain.waterDirty || gs_.terrain.terrainVersion != lastLiquidTerrainVer_) {
        liquidDirty_ = true;
        terrainDirty_ = true;
        lastLiquidTerrainVer_ = gs_.terrain.terrainVersion;
    } else if (hadFlight || hadWater ||
               gs_.phase == ll::GameState::Phase::ProjectileFlight ||
               gs_.roundNumber != prevRound || gs_.currentTurnPlayer != prevTurn) {
        terrainDirty_ = true;
    }
}

bool LLSimBridge::execute_command(gdmini::Dictionary& cmdDict) {
    ll::TurnCmd cmd;
    cmd.seq = static_cast<int>(cmdDict.get_int("seq", gs_.nextCmdSeq));
    cmd.playerId = static_cast<int>(cmdDict.get_int("player_id", gs_.currentTurnPlayer));
    cmd.kind = static_cast<ll::TurnCmd::Kind>(cmdDict.get_int("kind", 0));
    cmd.launcherId = static_cast<int>(cmdDict.get_int("launcher_id", -1));
    cmd.unitTypeIdx = static_cast<int>(cmdDict.get_int("unit_type", 1));
    cmd.aimAngleRad = static_cast<float>(cmdDict.get_float("angle_rad", 0.0));
    cmd.power01 = static_cast<float>(cmdDict.get_float("power01", 0.5));

    // Gate all 5E playtest units (Capacitor + Leech) on match config enable_5e_units
    if (cmd.kind == ll::TurnCmd::Launch &&
        (cmd.unitTypeIdx == static_cast<int>(ll::UnitType::Capacitor) ||
         cmd.unitTypeIdx == static_cast<int>(ll::UnitType::Leech)) &&
        !gs_.config.enable5eUnits) {
        return false;
    }
    // Gate 10E Redundancy Hub & 1E Connection Line on match config enable_redundancy_hub
    if (cmd.kind == ll::TurnCmd::Launch &&
        (cmd.unitTypeIdx == static_cast<int>(ll::UnitType::RedundancyHub) ||
         cmd.unitTypeIdx == static_cast<int>(ll::UnitType::ConnectionLine)) &&
        !gs_.config.enableRedundancyHub) {
        return false;
    }

    bool ok = gs_.executeCommand(cmd);
    if (ok) {
        terrainDirty_ = true;
        if (gs_.terrain.waterDirty || gs_.terrain.terrainVersion != lastLiquidTerrainVer_) {
            liquidDirty_ = true;
            lastLiquidTerrainVer_ = gs_.terrain.terrainVersion;
        }
    }
    return ok;
}

int64_t LLSimBridge::compute_state_hash() const {
    if (cachedFullHashValid_ &&
        cachedFullHashStateVer_ == gs_.stateVersion &&
        cachedFullHashTerrainVer_ == gs_.terrain.terrainVersion) {
        return cachedFullHash_;
    }

    // Cache terrain FNV-1a digest by terrainVersion so unchanged terrain costs O(1) per hash call!
    if (cachedTerrainHashVer_ != gs_.terrain.terrainVersion) {
        uint64_t th = 14695981039346656037ULL;
        const float* hPtr = gs_.terrain.heights.data();
        const float* wPtr = gs_.terrain.waterDepth.data();
        const float* pPtr = gs_.terrain.poolDepth.data();
        constexpr int N = ll::Terrain::GRID * ll::Terrain::GRID;
        for (int i = 0; i < N; ++i) {
            float fh = hPtr[i]; if (fh == 0.0f) fh = 0.0f;
            float fw = wPtr[i]; if (fw == 0.0f) fw = 0.0f;
            float fp = pPtr[i]; if (fp == 0.0f) fp = 0.0f;
            uint32_t bh = 0, bw = 0, bp = 0;
            std::memcpy(&bh, &fh, 4);
            std::memcpy(&bw, &fw, 4);
            std::memcpy(&bp, &fp, 4);
            th ^= static_cast<uint64_t>(bh);
            th *= 1099511628211ULL;
            th ^= static_cast<uint64_t>(bw);
            th *= 1099511628211ULL;
            th ^= static_cast<uint64_t>(bp);
            th *= 1099511628211ULL;
        }
        cachedTerrainHash_ = th;
        cachedTerrainHashVer_ = gs_.terrain.terrainVersion;
    }

    uint64_t h = cachedTerrainHash_;
    hash_val(h, gs_.roundNumber);
    hash_val(h, gs_.currentTurnPlayer);
    hash_val(h, gs_.generationLeadPlayer);
    int ph = static_cast<int>(gs_.phase);
    hash_val(h, ph);
    hash_val(h, gs_.winnerId);
    hash_val(h, gs_.winnerTeam);
    hash_val(h, gs_.nextEntityId);
    hash_val(h, gs_.nextProjId);
    hash_val(h, gs_.nextCmdSeq);
    hash_float(h, gs_.resolveTimer);
    hash_float(h, gs_.terrain.waterFlowTimer);
    hash_float(h, gs_.solarWind.x);
    hash_float(h, gs_.solarWind.y);
    hash_val(h, gs_.weather.active);
    hash_val(h, gs_.weather.id);
    hash_val(h, gs_.weather.generation);
    hash_val(h, gs_.weather.nextWeatherGen);

    for (const auto& p : gs_.players) {
        hash_val(h, p.id);
        hash_val(h, p.energy);
        hash_val(h, p.pendingReclaim);
        hash_val(h, p.passedRound);
        hash_val(h, p.alive);
        hash_val(h, p.coreEntityId);
    }

    for (const auto& e : gs_.entities) {
        hash_val(h, e.id);
        int ut = static_cast<int>(e.type);
        hash_val(h, ut);
        hash_val(h, e.ownerId);
        hash_val(h, e.parentId);
        hash_float(h, e.pos.x);
        hash_float(h, e.pos.y);
        hash_float(h, e.y);
        hash_val(h, e.hp);
        hash_val(h, e.maxHp);
        hash_val(h, e.empTurns);
        hash_val(h, e.virusTurns);
        hash_val(h, e.virusDamaged);
        hash_val(h, e.interceptBudget);
        hash_val(h, e.aaCooldownCycles);
        hash_val(h, e.aaTriggeredBy);
        hash_val(h, e.storedEnergy);
        hash_val(h, e.lifeTurns);
        hash_val(h, e.leechTurns);
        hash_val(h, e.leechOwner);
        hash_val(h, e.alive);
        hash_val(h, e.stealth);
        hash_val(h, e.linkedVentIdx);
        if (gs_.config.shieldPanelDestruction && e.type == ll::UnitType::Shield) {
            hash_bytes(h, e.panelHp.data(), e.panelHp.size());
            hash_bytes(h, e.panelRegenTurns.data(), e.panelRegenTurns.size());
        }
        if (e.type == ll::UnitType::Shield) {
            bool anyEmpPylon = false;
            for (int k = 0; k < e.pylonCount; ++k) {
                if (e.pylonEmpTurns[k] > 0) { anyEmpPylon = true; break; }
            }
            if (gs_.config.destructibleShieldPylons || anyEmpPylon) {
                hash_val(h, e.pylonCount);
                hash_bytes(h, e.pylonAngles.data(), sizeof(float) * static_cast<size_t>(std::min(e.pylonCount, ll::Entity::MAX_SHIELD_PYLONS)));
                hash_bytes(h, e.pylonKnockedOut.data(), e.pylonKnockedOut.size());
                hash_bytes(h, e.pylonEmpTurns.data(), e.pylonEmpTurns.size());
            }
        }
    }

    for (const auto& pr : gs_.projectiles) {
        hash_val(h, pr.id);
        int ut = static_cast<int>(pr.type);
        hash_val(h, ut);
        hash_val(h, pr.ownerId);
        hash_float(h, pr.pos.x);
        hash_float(h, pr.pos.y);
        hash_float(h, pr.pos.z);
        hash_float(h, pr.vel.x);
        hash_float(h, pr.vel.y);
        hash_float(h, pr.vel.z);
        hash_val(h, pr.alive);
        hash_val(h, pr.splitDone);
        hash_val(h, pr.underground);
        hash_val(h, pr.risingUp);
        hash_float(h, pr.undergroundTimer);
        hash_val(h, pr.attractedByPylonId);
        hash_float(h, pr.age);
        hash_val(h, pr.flareHovering);
        hash_float(h, pr.flareHoverTimer);
        hash_val(h, pr.balloonGliding);
        hash_float(h, pr.glideDistLeft);
        hash_val(h, pr.isAaInterceptor);
        hash_val(h, pr.targetProjId);
        hash_float(h, pr.aaAscendTimer);
    }

    for (const auto& fz : gs_.flareZones) {
        hash_float(h, fz.pos.x);
        hash_float(h, fz.pos.y);
        hash_float(h, fz.radius);
        hash_val(h, fz.ownerId);
        hash_val(h, fz.lifeTurns);
    }

    for (const auto& lk : gs_.extraTetherLinks) {
        hash_val(h, lk.fromId);
        hash_val(h, lk.toId);
        hash_val(h, lk.ownerId);
    }

    cachedFullHash_ = static_cast<int64_t>(h);
    cachedFullHashStateVer_ = gs_.stateVersion;
    cachedFullHashTerrainVer_ = gs_.terrain.terrainVersion;
    cachedFullHashValid_ = true;
    return cachedFullHash_;
}

int LLSimBridge::resolve_viewer_id() const {
    if (viewerPlayerId_ >= 0 && viewerPlayerId_ < static_cast<int>(gs_.players.size())) {
        return viewerPlayerId_;
    }
    if (gs_.currentTurnPlayer >= 0 && gs_.currentTurnPlayer < static_cast<int>(gs_.players.size()) &&
        gs_.players[gs_.currentTurnPlayer].cfg.kind == ll::PlayerKind::Human) {
        return gs_.currentTurnPlayer;
    }
    int fh = gs_.firstHumanId();
    if (fh >= 0 && fh < static_cast<int>(gs_.players.size())) return fh;
    return gs_.players.empty() ? -1 : 0;
}

gdmini::Variant LLSimBridge::get_height_fog_image() const {
    constexpr int G = ll::Terrain::GRID;
    constexpr int N = G * G;
    gdmini::PackedByteArray pba;
    pba.resize(static_cast<int64_t>(N * 4 * sizeof(float)));
    float* dst = reinterpret_cast<float*>(pba.ptrw());
    int viewer = resolve_viewer_id();
    const bool hasFog = (viewer >= 0 && viewer < static_cast<int>(gs_.players.size()) &&
                         gs_.players[viewer].fog.size() == static_cast<size_t>(N));
    const float* hPtr = gs_.terrain.heights.data();
    const float* sPtr = gs_.terrain.scorch.data();
    if (hasFog) {
        const float* fPtr = gs_.players[viewer].fog.data();
        for (int i = 0; i < N; ++i) {
            dst[i * 4 + 0] = hPtr[i];
            dst[i * 4 + 1] = sPtr[i];
            dst[i * 4 + 2] = fPtr[i];
            dst[i * 4 + 3] = 0.0f;
        }
    } else {
        for (int i = 0; i < N; ++i) {
            dst[i * 4 + 0] = hPtr[i];
            dst[i * 4 + 1] = sPtr[i];
            dst[i * 4 + 2] = 1.0f;
            dst[i * 4 + 3] = 0.0f;
        }
    }
    return gdmini::create_image_from_pba(G, G, IMAGE_FORMAT_RGBAF, pba);
}

gdmini::Variant LLSimBridge::get_liquid_image() const {
    constexpr int G = ll::Terrain::GRID;
    constexpr int N = G * G;
    gdmini::PackedByteArray pba;
    pba.resize(static_cast<int64_t>(N * 4 * sizeof(float)));
    float* dst = reinterpret_cast<float*>(pba.ptrw());
    const float* hPtr = gs_.terrain.heights.data();
    const float* wPtr = gs_.terrain.waterDepth.data();
    const float* pPtr = gs_.terrain.poolDepth.data();
    const float* spPtr = gs_.terrain.waterSpeed_.data();

    static constexpr float W8[8] = {1.0f, 1.0f, 1.0f, 1.0f, 0.7f, 0.7f, 0.7f, 0.7f};

    std::vector<float> surf(static_cast<size_t>(N), -999.0f);
    std::vector<uint8_t> valid(static_cast<size_t>(N), 0);
    bool hasWater = false;
    for (int i = 0; i < N; ++i) {
        if (wPtr[i] > 0.012f) {
            surf[static_cast<size_t>(i)] = hPtr[i] + wPtr[i];
            valid[static_cast<size_t>(i)] = 1;
            hasWater = true;
        }
    }

    // 3-ring weighted extrapolation of flat water surface onto dry shoreline apron cells
    if (hasWater) {
        std::vector<float> nextSurf(surf);
        std::vector<uint8_t> nextValid(valid);
        for (int pass = 0; pass < 3; ++pass) {
            bool changed = false;
            for (int iz = 0; iz < G; ++iz) {
                const int row = iz * G;
                const int zU = ((iz - 1) & (G - 1)) * G;
                const int zD = ((iz + 1) & (G - 1)) * G;
                for (int ix = 0; ix < G; ++ix) {
                    const int i = row + ix;
                    if (valid[static_cast<size_t>(i)]) continue;
                    const int xL = (ix - 1) & (G - 1);
                    const int xR = (ix + 1) & (G - 1);
                    const int nb[8] = {row + xL, row + xR, zU + ix, zD + ix, zU + xL, zU + xR, zD + xL, zD + xR};
                    float sSum = 0.0f;
                    float wSum = 0.0f;
                    for (int k = 0; k < 8; ++k) {
                        const int ni = nb[k];
                        if (valid[static_cast<size_t>(ni)]) {
                            const float wt = W8[k] * (pass == 0 ? std::max(0.15f, wPtr[ni]) : 1.0f);
                            sSum += surf[static_cast<size_t>(ni)] * wt;
                            wSum += wt;
                        }
                    }
                    if (wSum > 0.0f) {
                        nextSurf[static_cast<size_t>(i)] = sSum / wSum;
                        nextValid[static_cast<size_t>(i)] = 1;
                        changed = true;
                    }
                }
            }
            surf.swap(nextSurf);
            valid.swap(nextValid);
            if (!changed) break;
            if (pass < 2) {
                nextSurf = surf;
                nextValid = valid;
            }
        }
    }

    // Encode RGBAF: R=waterDepth, G=poolDepth, B=extrapolated flat waterSurface (> -500) OR poolRim (-2000-surf) OR -999 dry, A=flowSpeed
    for (int iz = 0; iz < G; ++iz) {
        const int row = iz * G;
        const int zU = ((iz - 1) & (G - 1)) * G;
        const int zD = ((iz + 1) & (G - 1)) * G;
        for (int ix = 0; ix < G; ++ix) {
            const int i = row + ix;
            float bVal = -999.0f;
            if (valid[static_cast<size_t>(i)]) {
                bVal = surf[static_cast<size_t>(i)];
            } else if (pPtr[i] <= 0.008f) {
                const int xL = (ix - 1) & (G - 1);
                const int xR = (ix + 1) & (G - 1);
                const int nb[8] = {row + xL, row + xR, zU + ix, zD + ix, zU + xL, zU + xR, zD + xL, zD + xR};
                float ps = 0.0f;
                float pw = 0.0f;
                for (int k = 0; k < 8; ++k) {
                    const int ni = nb[k];
                    if (pPtr[ni] > 0.008f) {
                        const float wt = pPtr[ni] * W8[k];
                        ps += (hPtr[ni] + pPtr[ni]) * wt;
                        pw += wt;
                    }
                }
                if (pw > 0.0f) bVal = -2000.0f - (ps / pw);
            }
            dst[i * 4 + 0] = wPtr[i];
            dst[i * 4 + 1] = pPtr[i];
            dst[i * 4 + 2] = bVal;
            dst[i * 4 + 3] = spPtr[i];
        }
    }
    return gdmini::create_image_from_pba(G, G, IMAGE_FORMAT_RGBAF, pba);
}

bool LLSimBridge::is_terrain_dirty() const {
    return terrainDirty_ || gs_.terrain.waterDirty;
}

bool LLSimBridge::is_liquid_dirty() const {
    return liquidDirty_ || gs_.terrain.waterDirty;
}

void LLSimBridge::clear_terrain_dirty() {
    terrainDirty_ = false;
    liquidDirty_ = false;
    gs_.terrain.waterDirty = false;
}

void LLSimBridge::set_viewer_player(int playerId) {
    if (viewerPlayerId_ != playerId) {
        viewerPlayerId_ = playerId;
        terrainDirty_ = true;
    }
}

const gdmini::Array& LLSimBridge::get_entities() const {
    if (cachedEntitiesValid_ && cachedEntitiesVer_ == gs_.stateVersion) {
        return cachedEntities_;
    }
    gdmini::Array out;
    for (const auto& e : gs_.entities) {
        gdmini::Dictionary d;
        d.set("id", e.id);
        d.set("type", static_cast<int>(e.type));
        d.set("type_id", unit_type_id_variant(e.type));
        d.set("owner_id", e.ownerId);
        d.set("parent_id", e.parentId);
        d.set_vec3("pos", e.pos.x, e.y, e.pos.y);
        d.set_vec2("pos_xz", e.pos.x, e.pos.y);
        d.set("y", e.y);
        d.set("yaw", e.yaw);
        d.set("hp", e.hp);
        d.set("max_hp", e.maxHp);
        d.set("emp_turns", e.empTurns);
        d.set("virus_turns", e.virusTurns);
        d.set("virus_damaged", e.virusDamaged);
        d.set("intercept_budget", e.interceptBudget);
        d.set("aa_cooldown_cycles", e.aaCooldownCycles);
        d.set("stored_energy", e.storedEnergy);
        d.set("life_turns", e.lifeTurns);
        d.set("leech_turns", e.leechTurns);
        d.set("leech_owner", e.leechOwner);
        d.set("build_anim", e.buildAnim);
        d.set("hit_flash", e.hitFlash);
        d.set("alive", e.alive);
        d.set("stealth", e.stealth);
        d.set("linked_vent_idx", e.linkedVentIdx);
        if (e.type == ll::UnitType::Shield) {
            d.set("dome_hit_flash", e.domeHitFlash);
            bool anyOfflinePylon = false;
            if (e.pylonCount > 0) {
                gdmini::Array pyArr;
                for (int k = 0; k < e.pylonCount; ++k) {
                    const float ang = e.pylonAngles[k];
                    const float px = ll::wrapCoord(e.pos.x + std::cos(ang) * 10.5f, gs_.terrain.worldSize);
                    const float pz = ll::wrapCoord(e.pos.y + std::sin(ang) * 10.5f, gs_.terrain.worldSize);
                    const bool ko = (e.pylonKnockedOut[k] != 0);
                    const int empT = static_cast<int>(e.pylonEmpTurns[k]);
                    if (ko || empT > 0) anyOfflinePylon = true;
                    gdmini::Dictionary pd;
                    pd.set("angle", ang);
                    pd.set_vec2("pos_xz", px, pz);
                    pd.set("y", gs_.terrain.heightAt(px, pz));
                    pd.set("knocked_out", ko);
                    pd.set("emp_turns", empT);
                    pyArr.push_back(pd.to_variant());
                }
                d.set("shield_pylons", pyArr);
            }
            if (gs_.config.shieldPanelDestruction || gs_.config.destructibleShieldPylons || anyOfflinePylon) {
                std::string panelStr(ll::SHIELD_PANEL_COUNT, '3');
                const float cosY = std::cos(e.yaw);
                const float sinY = std::sin(e.yaw);
                const int nPy = e.pylonCount;
                const bool checkPy = gs_.config.destructibleShieldPylons || anyOfflinePylon;
                for (int pi = 0; pi < ll::SHIELD_PANEL_COUNT; ++pi) {
                    uint8_t hp = gs_.config.shieldPanelDestruction ? std::min<uint8_t>(3, e.panelHp[pi]) : 3;
                    if (checkPy && nPy >= 2 && hp > 0) {
                        const auto& c = ll::SHIELD_DOME_PANELS[pi].center;
                        const float wx = c[0] * cosY + c[2] * sinY;
                        const float wz = -c[0] * sinY + c[2] * cosY;
                        float pAng = std::fmod(std::atan2(wz, wx), ll::TAU);
                        if (pAng < 0.0f) pAng += ll::TAU;
                        int m = nPy - 1;
                        for (int k = 0; k < nPy; ++k) {
                            if (pAng >= e.pylonAngles[k]) m = k;
                            else break;
                        }
                        const int nextM = (m + 1) % nPy;
                        if (e.pylonKnockedOut[m] != 0 || e.pylonEmpTurns[m] > 0 ||
                            e.pylonKnockedOut[nextM] != 0 || e.pylonEmpTurns[nextM] > 0) {
                            hp = 0;
                        }
                    }
                    panelStr[pi] = static_cast<char>('0' + hp);
                }
                d.set("shield_panels", panelStr);
            }
        }
        out.push_back(d.to_variant());
    }
    cachedEntities_ = std::move(out);
    cachedEntitiesVer_ = gs_.stateVersion;
    cachedEntitiesValid_ = true;
    return cachedEntities_;
}

const gdmini::Array& LLSimBridge::get_projectiles() const {
    if (cachedProjectilesValid_ && cachedProjectilesVer_ == gs_.stateVersion) {
        return cachedProjectiles_;
    }
    gdmini::Array out;
    for (const auto& p : gs_.projectiles) {
        gdmini::Dictionary d;
        d.set("id", p.id);
        d.set("type", static_cast<int>(p.type));
        d.set("type_id", unit_type_id_variant(p.type));
        d.set("owner_id", p.ownerId);
        d.set("launcher_id", p.launcherId);
        d.set_vec3("pos", p.pos.x, p.pos.y, p.pos.z);
        d.set_vec3("vel", p.vel.x, p.vel.y, p.vel.z);
        d.set("blast_radius", p.blastRadius);
        d.set("damage", p.damage);
        d.set("alive", p.alive);
        d.set("creates_structure", p.createsStructure);
        d.set("is_cluster_pellet", p.isClusterPellet);
        d.set("underground", p.underground);
        d.set("rising_up", p.risingUp);
        d.set("flare_hovering", p.flareHovering);
        d.set("flare_hover_timer", p.flareHoverTimer);
        d.set("balloon_gliding", p.balloonGliding);
        d.set("is_aa_interceptor", p.isAaInterceptor);
        d.set("target_proj_id", p.targetProjId);
        d.set("vision_mult", p.visionMult);
        d.set("age", p.age);
        gdmini::Array trail;
        for (const auto& tp : p.trail) {
            trail.push_back_vec3(tp.x, tp.y, tp.z);
        }
        d.set("trail", trail);
        out.push_back(d.to_variant());
    }
    cachedProjectiles_ = std::move(out);
    cachedProjectilesVer_ = gs_.stateVersion;
    cachedProjectilesValid_ = true;
    return cachedProjectiles_;
}

gdmini::Array LLSimBridge::get_flare_zones() const {
    gdmini::Array out;
    for (const auto& fz : gs_.flareZones) {
        gdmini::Dictionary d;
        d.set_vec3("pos", fz.pos.x, fz.y, fz.pos.y);
        d.set_vec2("pos_xz", fz.pos.x, fz.pos.y);
        d.set("y", fz.y);
        d.set("radius", fz.radius);
        d.set("owner_id", fz.ownerId);
        d.set("life_turns", fz.lifeTurns);
        d.set("age", fz.age);
        out.push_back(d.to_variant());
    }
    return out;
}

gdmini::Array LLSimBridge::get_burning_tethers() const {
    gdmini::Array out;
    for (const auto& bt : gs_.burningTethers) {
        gdmini::Dictionary d;
        d.set("a", gdmini::Variant::from_vec2(bt.a.x, bt.a.y));
        d.set("b", gdmini::Variant::from_vec2(bt.b.x, bt.b.y));
        d.set("color", gdmini::Variant::from_color(bt.color.x, bt.color.y, bt.color.z, 1.0f));
        d.set("age", bt.age);
        d.set("duration", bt.duration);
        d.set("reverse_to_hub", bt.reverseToHub);
        d.set("break_t", bt.breakT);
        out.push_back(d.to_variant());
    }
    return out;
}

gdmini::Array LLSimBridge::get_extra_tether_links() const {
    gdmini::Array out;
    for (const auto& lk : gs_.extraTetherLinks) {
        gdmini::Dictionary d;
        d.set("from_id", lk.fromId);
        d.set("to_id", lk.toId);
        d.set("owner_id", lk.ownerId);
        out.push_back(d.to_variant());
    }
    return out;
}

gdmini::Array LLSimBridge::get_explosions() const {
    gdmini::Array out;
    for (const auto& ex : gs_.explosions) {
        gdmini::Dictionary d;
        d.set("pos", gdmini::Variant::from_vec3(ex.pos.x, ex.pos.y, ex.pos.z));
        d.set("radius", ex.radius);
        d.set("age", ex.age);
        d.set("duration", ex.duration);
        d.set("color", gdmini::Variant::from_color(ex.color.x, ex.color.y, ex.color.z, 1.0f));
        out.push_back(d.to_variant());
    }
    return out;
}

gdmini::Array LLSimBridge::get_beams() const {
    gdmini::Array out;
    for (const auto& b : gs_.beams) {
        gdmini::Dictionary d;
        d.set("a", gdmini::Variant::from_vec3(b.a.x, b.a.y, b.a.z));
        d.set("b", gdmini::Variant::from_vec3(b.b.x, b.b.y, b.b.z));
        d.set("age", b.age);
        d.set("duration", b.duration);
        d.set("color", gdmini::Variant::from_color(b.color.x, b.color.y, b.color.z, 1.0f));
        out.push_back(d.to_variant());
    }
    return out;
}

const gdmini::Array& LLSimBridge::get_players() const {
    if (cachedPlayersValid_ && cachedPlayersVer_ == gs_.stateVersion) {
        return cachedPlayers_;
    }
    gdmini::Array out;
    const auto& colors = ll::GameData::instance().colors();
    for (const auto& p : gs_.players) {
        gdmini::Dictionary d;
        d.set("id", p.id);
        d.set("name", p.cfg.name);
        d.set("kind", static_cast<int>(p.cfg.kind));
        d.set("faction_id", p.cfg.factionId);
        d.set("color_id", p.cfg.colorId);
        d.set("team", p.cfg.team);
        d.set("bot_skill", static_cast<int>(p.cfg.botSkill));
        d.set("roster_slot", p.cfg.rosterSlot);
        d.set("steam_id", std::to_string(p.cfg.steamId));
        d.set("energy", p.energy);
        d.set("pending_reclaim", p.pendingReclaim);
        d.set("passed_round", p.passedRound);
        d.set("alive", p.alive);
        d.set("core_entity_id", p.coreEntityId);
        d.set("structures_built", p.stats.structuresBuilt);
        d.set("energy_harvested", p.stats.energyHarvested);
        d.set("shots_fired", p.stats.shotsFired);
        d.set("direct_hits", p.stats.directHits);
        d.set("targets_wrecked", p.stats.targetsWrecked);
        d.set("accuracy_pct", p.stats.accuracyPct());
        d.set("total_score", p.stats.totalScore());
        if (!colors.empty()) {
            const auto& c = colors[p.cfg.colorId % static_cast<int>(colors.size())];
            d.set_color("primary_color", c.primary.x, c.primary.y, c.primary.z, 1.0f);
            d.set_color("emissive_color", c.emissive.x, c.emissive.y, c.emissive.z, 1.0f);
            d.set_color("trim_color", c.trim.x, c.trim.y, c.trim.z, 1.0f);
        }
        out.push_back(d.to_variant());
    }
    cachedPlayers_ = std::move(out);
    cachedPlayersVer_ = gs_.stateVersion;
    cachedPlayersValid_ = true;
    return cachedPlayers_;
}

const gdmini::Dictionary& LLSimBridge::get_match_state() const {
    const int viewer = resolve_viewer_id();
    uint32_t clockBits = 0;
    std::memcpy(&clockBits, &gs_.turnClock, sizeof(clockBits));
    const uint64_t metaSig = compute_match_state_meta_sig(viewer);

    if (cachedMatchStateValid_ && metaSig == cachedMatchStateMetaSig_) {
        if (cachedMatchStateVer_ != gs_.stateVersion) {
            cachedMatchState_.set("state_version", static_cast<int64_t>(gs_.stateVersion));
            cachedMatchStateVer_ = gs_.stateVersion;
        }
        if (cachedMatchStateClockBits_ != clockBits) {
            cachedMatchState_.set("turn_clock", gs_.turnClock);
            cachedMatchStateClockBits_ = clockBits;
        }
        return cachedMatchState_;
    }

    gdmini::Dictionary d;
    d.set("phase", static_cast<int>(gs_.phase));
    d.set("phase_name", phase_to_variant(gs_.phase));
    d.set("current_turn_player", gs_.currentTurnPlayer);
    d.set("generation_lead_player", gs_.generationLeadPlayer);
    d.set("round_number", gs_.roundNumber);
    d.set("winner_id", gs_.winnerId);
    d.set("winner_team", gs_.winnerTeam);
    d.set("turn_clock", gs_.turnClock);
    d.set("turn_time_sec", gs_.config.turnTimeSec);
    d.set_vec2("solar_wind", gs_.solarWind.x, gs_.solarWind.y);
    d.set("world_size", gs_.terrain.worldSize);
    d.set("biome_id", gs_.terrain.biomeId);
    d.set("map_type", gs_.terrain.mapType);
    d.set("map_name", gs_.terrain.mapName);
    d.set("seed", static_cast<int64_t>(gs_.config.seed));
    d.set("treaty_rounds", gs_.config.treatyRounds);
    d.set("treaty_active", gs_.isTreatyActive());
    d.set("fog_enabled", gs_.config.fogEnabled);
    d.set("enable_5e_units", gs_.config.enable5eUnits);
    d.set("geothermal_vents", gs_.config.geothermalVents);
    d.set("shield_panel_destruction", gs_.config.shieldPanelDestruction);
    d.set("destructible_shield_pylons", gs_.config.destructibleShieldPylons);
    d.set("enable_redundancy_hub", gs_.config.enableRedundancyHub);
    d.set("last_event_notice", gs_.lastEventNotice);
    d.set("viewer_player_id", viewer);
    d.set("water_level", ll::Terrain::WATER_LEVEL);
    d.set("state_version", static_cast<int64_t>(gs_.stateVersion));

    gdmini::Array order;
    for (int pid : gs_.generationTurnOrder()) {
        order.push_back_int(pid);
    }
    d.set("turn_order", order);

    gdmini::Dictionary w;
    w.set("active", gs_.weather.active);
    w.set("id", gs_.weather.id);
    w.set("code", gs_.weather.code);
    w.set("name", gs_.weather.name);
    w.set("subtitle", gs_.weather.subtitle);
    w.set("fx_kind", gs_.weather.fxKind);
    w.set("generation", gs_.weather.generation);
    w.set("next_weather_gen", gs_.weather.nextWeatherGen);
    w.set("pool_size", 6);
    gdmini::Array spArr;
    for (const auto& sp : gs_.weather.strikePoints) {
        spArr.push_back_vec3(sp.x, sp.y, sp.z);
    }
    w.set("strike_points", spArr);
    d.set("weather", w);

    cachedMatchState_ = std::move(d);
    cachedMatchStateMetaSig_ = metaSig;
    cachedMatchStateVer_ = gs_.stateVersion;
    cachedMatchStateClockBits_ = clockBits;
    cachedMatchStateValid_ = true;
    return cachedMatchState_;
}

gdmini::Array LLSimBridge::get_unit_defs() const {
    gdmini::Array out;
    const auto& units = ll::GameData::instance().units();
    for (const auto& u : units) {
        gdmini::Dictionary d;
        d.set("type", static_cast<int>(u.type));
        d.set("id", u.id);
        d.set("name", u.name);
        d.set("short_name", u.shortName);
        d.set("category", category_to_string(u.category));
        d.set("cost", u.cost);
        d.set("max_hp", u.maxHp);
        d.set("launch_range", u.launchRange);
        d.set("blast_radius", u.blastRadius);
        d.set("damage", u.damage);
        d.set("energy_income", u.energyIncome);
        d.set("vision_radius", u.visionRadius);
        d.set("effect_radius", u.effectRadius);
        d.set("weight", u.weight);
        d.set("is_launcher", u.isLauncher);
        d.set("can_build_structures", u.canBuildStructures);
        d.set("is_weapon", u.isWeapon);
        d.set("requires_tether", u.requiresTether);
        bool isRedundancy = (u.type == ll::UnitType::RedundancyHub || u.type == ll::UnitType::ConnectionLine);
        bool enabled = (u.type != ll::UnitType::CommandCore)
                    && (u.cost != 5 || gs_.config.enable5eUnits)
                    && (!isRedundancy || gs_.config.enableRedundancyHub);
        d.set("buildable", enabled);
        d.set("enabled", enabled);
        d.set("description", u.description);
        out.push_back(d.to_variant());
    }
    return out;
}

gdmini::Array LLSimBridge::get_factions() const {
    gdmini::Array out;
    for (const auto& f : ll::GameData::instance().factions()) {
        gdmini::Dictionary d;
        d.set("id", f.id);
        d.set("code", f.code);
        d.set("name", f.name);
        d.set("commander", f.commander);
        d.set("tagline", f.tagline);
        d.set("core_style", f.coreStyle);
        d.set("trim_color", gdmini::Variant::from_color(f.trimColor.x, f.trimColor.y, f.trimColor.z, 1.0f));
        out.push_back(d.to_variant());
    }
    return out;
}

gdmini::Array LLSimBridge::get_biomes() const {
    gdmini::Array out;
    for (const auto& b : ll::GameData::instance().biomes()) {
        gdmini::Dictionary d;
        d.set("id", b.id);
        d.set("name", b.name);
        d.set("subtitle", b.subtitle);
        d.set("ground_low", gdmini::Variant::from_color(b.groundLow.x, b.groundLow.y, b.groundLow.z, 1.0f));
        d.set("ground_high", gdmini::Variant::from_color(b.groundHigh.x, b.groundHigh.y, b.groundHigh.z, 1.0f));
        d.set("crater_tint", gdmini::Variant::from_color(b.craterTint.x, b.craterTint.y, b.craterTint.z, 1.0f));
        d.set("vent_color", gdmini::Variant::from_color(b.ventColor.x, b.ventColor.y, b.ventColor.z, 1.0f));
        d.set("sky_top", gdmini::Variant::from_color(b.skyTop.x, b.skyTop.y, b.skyTop.z, 1.0f));
        d.set("sky_horizon", gdmini::Variant::from_color(b.skyHorizon.x, b.skyHorizon.y, b.skyHorizon.z, 1.0f));
        d.set("sun_color", gdmini::Variant::from_color(b.sunColor.x, b.sunColor.y, b.sunColor.z, 1.0f));
        d.set("rim_color", gdmini::Variant::from_color(b.rimColor.x, b.rimColor.y, b.rimColor.z, 1.0f));
        out.push_back(d.to_variant());
    }
    return out;
}

gdmini::Array LLSimBridge::get_player_colors() const {
    gdmini::Array out;
    for (const auto& c : ll::GameData::instance().colors()) {
        gdmini::Dictionary d;
        d.set("name", c.name);
        d.set("primary", gdmini::Variant::from_color(c.primary.x, c.primary.y, c.primary.z, 1.0f));
        d.set("emissive", gdmini::Variant::from_color(c.emissive.x, c.emissive.y, c.emissive.z, 1.0f));
        d.set("trim", gdmini::Variant::from_color(c.trim.x, c.trim.y, c.trim.z, 1.0f));
        out.push_back(d.to_variant());
    }
    return out;
}

gdmini::Array LLSimBridge::get_vents() const {
    gdmini::Array out;
    for (const auto& v : gs_.terrain.vents) {
        gdmini::Dictionary d;
        d.set("pos", gdmini::Variant::from_vec2(v.pos.x, v.pos.y));
        d.set("y", gs_.terrain.liquidSurfaceAt(v.pos.x, v.pos.y));
        d.set("radius", v.radius);
        d.set("richness", v.richness);
        out.push_back(d.to_variant());
    }
    return out;
}

gdmini::Array LLSimBridge::get_biome_weather_pool(int biomeId) const {
    gdmini::Array out;
    auto pool = ll::GameData::instance().weatherPoolForBiome(biomeId);
    for (const auto& ev : pool) {
        gdmini::Dictionary d;
        d.set("id", ev.id);
        d.set("code", ev.code);
        d.set("name", ev.name);
        d.set("subtitle", ev.subtitle);
        d.set("fx_kind", ev.fxKind);
        out.push_back(d.to_variant());
    }
    return out;
}

gdmini::Dictionary LLSimBridge::trigger_weather_event(int slotIdx) {
    gs_.triggerWeatherEvent(slotIdx);
    terrainDirty_ = true;
    invalidate_snapshot_caches();
    gdmini::Dictionary w;
    w.set("active", gs_.weather.active);
    w.set("id", gs_.weather.id);
    w.set("code", gs_.weather.code);
    w.set("name", gs_.weather.name);
    w.set("subtitle", gs_.weather.subtitle);
    w.set("fx_kind", gs_.weather.fxKind);
    w.set("generation", gs_.weather.generation);
    w.set("next_weather_gen", gs_.weather.nextWeatherGen);
    w.set("pool_size", 6);
    gdmini::Array spArr;
    for (const auto& sp : gs_.weather.strikePoints) {
        spArr.push_back(gdmini::Variant::from_vec3(sp.x, sp.y, sp.z));
    }
    w.set("strike_points", spArr);
    return w;
}

gdmini::Array LLSimBridge::pop_audio_events() {
    gdmini::Array out;
    for (const auto& ev : gs_.pendingAudio) {
        gdmini::Dictionary d;
        d.set("id", ev.id);
        d.set("voice_fallback", ev.voiceFallback);
        d.set("owner_id", ev.ownerId);
        out.push_back(d.to_variant());
    }
    gs_.pendingAudio.clear();
    return out;
}

const gdmini::Dictionary& LLSimBridge::check_aim_block(int launcherId, int unitType, float angleRad, float power01) const {
    if (!aimCache_.valid ||
        aimCache_.stateVersion != gs_.stateVersion ||
        aimCache_.launcherId != launcherId ||
        aimCache_.unitType != unitType ||
        aimCache_.angleRad != angleRad ||
        aimCache_.power01 != power01) {
        ll::UnitType ut = static_cast<ll::UnitType>(ll::clampi(unitType, 0, static_cast<int>(ll::UnitType::Count) - 1));
        auto info = gs_.checkAimBlock(launcherId, ut, angleRad);
        auto simRes = gs_.simulateBallisticPath(launcherId, angleRad, power01, ut, false, 360);
        const auto& endPt = simRes.landedPos;
        gdmini::Dictionary d;
        d.set("blocked", info.blocked);
        d.set("has_crossing", info.hasCrossing);
        d.set_vec2("block_point", info.blockPoint.x, info.blockPoint.y);
        d.set("block_entity_id", info.blockEntityId);
        d.set("block_dist", info.blockDist);
        d.set("reason", info.reason);
        d.set_vec3("landing_pos", endPt.x, endPt.y, endPt.z);
        aimCache_.dict = std::move(d);
        aimCache_.stateVersion = gs_.stateVersion;
        aimCache_.launcherId = launcherId;
        aimCache_.unitType = unitType;
        aimCache_.angleRad = angleRad;
        aimCache_.power01 = power01;
        aimCache_.valid = true;
    }
    return aimCache_.dict;
}

gdmini::Array LLSimBridge::preview_arc(int launcherId, int unitType, float angleRad, float power01, int steps) const {
    ll::UnitType ut = static_cast<ll::UnitType>(ll::clampi(unitType, 0, static_cast<int>(ll::UnitType::Count) - 1));
    auto pts = gs_.previewArc(launcherId, angleRad, power01, ll::clampi(steps, 4, 128), ut);
    gdmini::Array out;
    for (const auto& pt : pts) {
        out.push_back(gdmini::Variant::from_vec3(pt.x, pt.y, pt.z));
    }
    return out;
}

gdmini::Array LLSimBridge::get_valid_launchers(int playerId) const {
    gdmini::Array out;
    for (int id : gs_.validLaunchers(playerId)) {
        out.push_back(gdmini::Variant::from_int(id));
    }
    return out;
}

gdmini::Dictionary LLSimBridge::can_launch_unit(int playerId, int launcherId, int unitType) const {
    gdmini::Dictionary d;
    if ((unitType == static_cast<int>(ll::UnitType::Capacitor) ||
         unitType == static_cast<int>(ll::UnitType::Leech)) && !gs_.config.enable5eUnits) {
        d.set("ok", false);
        d.set("reason", "5E PLAYTEST UNITS DISABLED");
        return d;
    }
    if ((unitType == static_cast<int>(ll::UnitType::RedundancyHub) ||
         unitType == static_cast<int>(ll::UnitType::ConnectionLine)) && !gs_.config.enableRedundancyHub) {
        d.set("ok", false);
        d.set("reason", "REDUNDANCY HUB DISABLED");
        return d;
    }
    ll::UnitType ut = static_cast<ll::UnitType>(ll::clampi(unitType, 0, static_cast<int>(ll::UnitType::Count) - 1));
    std::string err;
    bool ok = gs_.canLaunchUnit(playerId, launcherId, ut, &err);
    d.set("ok", ok);
    d.set("reason", err);
    return d;
}

gdmini::Dictionary LLSimBridge::choose_bot_command(int playerId) const {
    ll::TurnCmd cmd = ll::BotAI::chooseCommand(gs_, playerId);
    gdmini::Dictionary d;
    d.set("seq", cmd.seq);
    d.set("player_id", cmd.playerId);
    d.set("kind", static_cast<int>(cmd.kind));
    d.set("launcher_id", cmd.launcherId);
    d.set("unit_type", cmd.unitTypeIdx);
    d.set("angle_rad", cmd.aimAngleRad);
    d.set("power01", cmd.power01);
    return d;
}

float LLSimBridge::get_terrain_height(float x, float z) const {
    return gs_.terrain.heightAt(x, z);
}

float LLSimBridge::get_water_depth(float x, float z) const {
    return gs_.terrain.waterDepthAt(x, z);
}

float LLSimBridge::get_pool_depth(float x, float z) const {
    return gs_.terrain.poolDepthAt(x, z);
}

float LLSimBridge::get_liquid_surface(float x, float z) const {
    return gs_.terrain.liquidSurfaceAt(x, z);
}

float LLSimBridge::get_visibility_at(int viewerPlayerId, float x, float z) const {
    return gs_.visibilityAt(viewerPlayerId, {x, z});
}

float LLSimBridge::get_world_size() const {
    return gs_.terrain.worldSize;
}

void LLSimBridge::editor_reset_flat(int biomeId, float worldSize, const std::string& mapName) {
    gs_.terrain.editorResetFlat(biomeId, worldSize, mapName);
    terrainDirty_ = true;
    liquidDirty_ = true;
    lastLiquidTerrainVer_ = gs_.terrain.terrainVersion;
    cachedTerrainHashVer_ = 0;
    invalidate_snapshot_caches();
}

void LLSimBridge::editor_sculpt(float x, float z, float radius, float deltaH) {
    gs_.terrain.editorSculpt(x, z, radius, deltaH, 0);
    terrainDirty_ = true;
    liquidDirty_ = true;
    lastLiquidTerrainVer_ = gs_.terrain.terrainVersion;
    cachedTerrainHashVer_ = 0;
}

void LLSimBridge::editor_sculpt_profile(float x, float z, float radius, float deltaH, int profile) {
    gs_.terrain.editorSculpt(x, z, radius, deltaH, profile);
    terrainDirty_ = true;
    liquidDirty_ = true;
    lastLiquidTerrainVer_ = gs_.terrain.terrainVersion;
    cachedTerrainHashVer_ = 0;
}

void LLSimBridge::editor_flatten(float x, float z, float radius, float targetH, float strength) {
    gs_.terrain.editorFlatten(x, z, radius, targetH, strength);
    terrainDirty_ = true;
    liquidDirty_ = true;
    lastLiquidTerrainVer_ = gs_.terrain.terrainVersion;
    cachedTerrainHashVer_ = 0;
}

void LLSimBridge::editor_smooth(float x, float z, float radius, float strength) {
    gs_.terrain.editorSmooth(x, z, radius, strength);
    terrainDirty_ = true;
    liquidDirty_ = true;
    lastLiquidTerrainVer_ = gs_.terrain.terrainVersion;
    cachedTerrainHashVer_ = 0;
}

void LLSimBridge::editor_paint_water(float x, float z, float radius, float deltaDepth) {
    gs_.terrain.editorPaintWater(x, z, radius, deltaDepth);
    terrainDirty_ = true;
    liquidDirty_ = true;
    lastLiquidTerrainVer_ = gs_.terrain.terrainVersion;
    cachedTerrainHashVer_ = 0;
}

void LLSimBridge::editor_settle_water(int subSteps) {
    gs_.terrain.editorSettleWater(subSteps);
    terrainDirty_ = true;
    liquidDirty_ = true;
    lastLiquidTerrainVer_ = gs_.terrain.terrainVersion;
    cachedTerrainHashVer_ = 0;
}

bool LLSimBridge::editor_step_water(float dt) {
    bool moved = gs_.terrain.editorStepWater(dt);
    if (moved) {
        terrainDirty_ = true;
        liquidDirty_ = true;
        lastLiquidTerrainVer_ = gs_.terrain.terrainVersion;
        cachedTerrainHashVer_ = 0;
    }
    return moved;
}

void LLSimBridge::editor_add_vent(float x, float z, float radius, bool geothermal) {
    gs_.terrain.editorAddVent(x, z, radius, geothermal);
    terrainDirty_ = true;
    liquidDirty_ = true;
    lastLiquidTerrainVer_ = gs_.terrain.terrainVersion;
    cachedTerrainHashVer_ = 0;
}

void LLSimBridge::editor_remove_vent(float x, float z, float radius) {
    gs_.terrain.editorRemoveVent(x, z, radius);
    terrainDirty_ = true;
    liquidDirty_ = true;
    lastLiquidTerrainVer_ = gs_.terrain.terrainVersion;
    cachedTerrainHashVer_ = 0;
}

void LLSimBridge::editor_set_spawn(int slotIdx, float x, float z) {
    gs_.terrain.editorSetSpawn(slotIdx, x, z);
    terrainDirty_ = true;
    liquidDirty_ = true;
    lastLiquidTerrainVer_ = gs_.terrain.terrainVersion;
    cachedTerrainHashVer_ = 0;
}

void LLSimBridge::editor_auto_space_spawns(int count) {
    gs_.terrain.editorAutoSpaceSpawns(count);
    terrainDirty_ = true;
    liquidDirty_ = true;
    lastLiquidTerrainVer_ = gs_.terrain.terrainVersion;
    cachedTerrainHashVer_ = 0;
}

gdmini::Array LLSimBridge::editor_get_spawns() const {
    const auto& pts = gs_.terrain.spawnPoints;
    gdmini::Array out;
    for (const auto& pt : pts) {
        out.push_back(gdmini::Variant::from_vec2(pt.x, pt.y));
    }
    return out;
}

void LLSimBridge::editor_set_meta(const std::string& mapName, int biomeId) {
    if (!mapName.empty()) gs_.terrain.mapName = mapName;
    gs_.terrain.biomeId = ll::clampi(biomeId, 0, 14);
    invalidate_snapshot_caches();
}

bool LLSimBridge::editor_save_map(const std::string& absPath) const {
    return gs_.terrain.saveMap(absPath);
}

bool LLSimBridge::editor_load_map(const std::string& absPath) {
    bool ok = gs_.terrain.loadMap(absPath);
    if (ok) {
        terrainDirty_ = true;
        liquidDirty_ = true;
        lastLiquidTerrainVer_ = gs_.terrain.terrainVersion;
        cachedTerrainHashVer_ = 0;
        invalidate_snapshot_caches();
    }
    return ok;
}

gdmini::Dictionary LLSimBridge::editor_capture_snapshot() const {
    constexpr size_t N = static_cast<size_t>(ll::Terrain::GRID * ll::Terrain::GRID);
    gdmini::PackedByteArray bytes;
    bytes.resize(static_cast<int64_t>(N * 3 * sizeof(float)));
    float* dst = reinterpret_cast<float*>(bytes.ptrw());
    std::memcpy(dst, gs_.terrain.baseHeights.data(), N * sizeof(float));
    std::memcpy(dst + N, gs_.terrain.baseWaterDepth.data(), N * sizeof(float));
    std::memcpy(dst + 2 * N, gs_.terrain.basePoolDepth.data(), N * sizeof(float));

    gdmini::Dictionary d;
    d.set("grid_bytes", bytes.to_variant());
    d.set("biome_id", gs_.terrain.biomeId);
    d.set("world_size", gs_.terrain.worldSize);
    d.set("map_name", gs_.terrain.mapName);
    gdmini::Array vArr;
    for (const auto& v : gs_.terrain.vents) {
        gdmini::Dictionary vd;
        vd.set("x", v.pos.x);
        vd.set("z", v.pos.y);
        vd.set("r", v.radius);
        vArr.push_back(vd.to_variant());
    }
    d.set("vents", vArr);
    d.set("spawns", editor_get_spawns());
    return d;
}

bool LLSimBridge::editor_restore_snapshot(gdmini::Dictionary& snap) {
    constexpr size_t N = static_cast<size_t>(ll::Terrain::GRID * ll::Terrain::GRID);
    auto* pBytes = snap.get_ptr("grid_bytes");
    if (!pBytes) return false;
    gdmini::PackedByteArray bytes;
    if (!gdmini::PackedByteArray::from_variant(pBytes, bytes)) return false;
    if (bytes.size() != static_cast<int64_t>(N * 3 * sizeof(float))) return false;
    const float* src = reinterpret_cast<const float*>(bytes.ptr());
    std::memcpy(gs_.terrain.baseHeights.data(), src, N * sizeof(float));
    std::memcpy(gs_.terrain.baseWaterDepth.data(), src + N, N * sizeof(float));
    std::memcpy(gs_.terrain.basePoolDepth.data(), src + 2 * N, N * sizeof(float));
    gs_.terrain.heights = gs_.terrain.baseHeights;
    gs_.terrain.waterDepth = gs_.terrain.baseWaterDepth;
    gs_.terrain.poolDepth = gs_.terrain.basePoolDepth;
    gs_.terrain.scorch.fill(0.0f);
    gs_.terrain.biomeId = ll::clampi(static_cast<int>(snap.get_int("biome_id", gs_.terrain.biomeId)), 0, 14);
    gs_.terrain.worldSize = static_cast<float>(snap.get_float("world_size", gs_.terrain.worldSize));
    gs_.terrain.mapName = snap.get_string("map_name", gs_.terrain.mapName);
    if (auto* pV = snap.get_ptr("vents")) {
        gdmini::Array vArr;
        if (gdmini::Array::from_variant(pV, vArr)) {
            gs_.terrain.vents.clear();
            for (int64_t i = 0; i < vArr.size(); ++i) {
                gdmini::Dictionary vd;
                if (gdmini::Dictionary::from_variant(vArr.at(i), vd)) {
                    gs_.terrain.vents.push_back({
                        {static_cast<float>(vd.get_float("x", 0.0)), static_cast<float>(vd.get_float("z", 0.0))},
                        static_cast<float>(vd.get_float("r", 3.0)), 1.0f
                    });
                }
            }
        }
    }
    if (auto* pS = snap.get_ptr("spawns")) {
        gdmini::Array sArr;
        if (gdmini::Array::from_variant(pS, sArr)) {
            gs_.terrain.spawnPoints.clear();
            for (int64_t i = 0; i < sArr.size(); ++i) {
                float sx = 0.0f, sz = 0.0f;
                gdmini::Variant::read_vec2(sArr.at(i), sx, sz);
                gs_.terrain.spawnPoints.push_back({sx, sz});
            }
        }
    }
    gs_.terrain.waterDirty = true;
    ++gs_.terrain.terrainVersion;
    gs_.terrain.recomputeMaxSurfaceHeight();
    gs_.terrain.markAllFlowTilesActive();
    terrainDirty_ = true;
    liquidDirty_ = true;
    lastLiquidTerrainVer_ = gs_.terrain.terrainVersion;
    cachedTerrainHashVer_ = 0;
    invalidate_snapshot_caches();
    return true;
}

gdmini::Dictionary LLSimBridge::editor_raycast(float ox, float oy, float oz, float dx, float dy, float dz) const {
    gdmini::Dictionary d;
    if (dy >= -0.02f) {
        d.set("hit", false);
        return d;
    }
    const float ws = gs_.terrain.worldSize;
    const float topY = std::max(12.5f, gs_.terrain.maxSurfaceHeight + 1.5f);
    float tStart = std::max(0.5f, (topY - oy) / dy);
    float tEnd = std::min(360.0f, (-6.5f - oy) / dy);
    if (tEnd <= tStart) {
        d.set("hit", false);
        return d;
    }
    const float stepT = 1.15f;
    float prevT = tStart;
    float t = tStart;
    bool found = false;
    while (t <= tEnd) {
        float px = ox + dx * t;
        float py = oy + dy * t;
        float pz = oz + dz * t;
        if (py <= gs_.terrain.liquidSurfaceAt(px, pz)) {
            found = true;
            break;
        }
        prevT = t;
        t += stepT;
    }
    float hitT = t;
    if (!found) {
        float tPlane = (0.0f - oy) / dy;
        if (tPlane <= 0.5f || tPlane >= 360.0f) {
            d.set("hit", false);
            return d;
        }
        hitT = tPlane;
    } else {
        float lo = prevT;
        float hi = t;
        for (int k = 0; k < 6; ++k) {
            float mid = (lo + hi) * 0.5f;
            float mx = ox + dx * mid;
            float my = oy + dy * mid;
            float mz = oz + dz * mid;
            if (my <= gs_.terrain.liquidSurfaceAt(mx, mz)) hi = mid;
            else lo = mid;
        }
        hitT = hi;
    }
    float wx = ll::wrapCoord(ox + dx * hitT, ws);
    float wz = ll::wrapCoord(oz + dz * hitT, ws);
    float h = gs_.terrain.heightAt(wx, wz);
    float wd = gs_.terrain.waterDepthAt(wx, wz);
    float pd = gs_.terrain.poolDepthAt(wx, wz);
    float sy = h + std::max(wd, pd);
    bool buildable = (wd <= 0.16f) && (pd <= 0.12f) && gs_.terrain.isFlatEnough(wx, wz);
    d.set("hit", true);
    d.set_vec2("xz", wx, wz);
    d.set("y", sy);
    d.set("height", h);
    d.set("water_depth", wd);
    d.set("pool_depth", pd);
    d.set("buildable", buildable);
    return d;
}

gdmini::Array LLSimBridge::editor_sample_ring(float cx, float cz, float radius, int segs) const {
    int n = ll::clampi(segs, 8, 96);
    gdmini::Array out;
    for (int s = 0; s <= n; ++s) {
        float a = (ll::TAU * static_cast<float>(s)) / static_cast<float>(n);
        float vx = cx + std::cos(a) * radius;
        float vz = cz + std::sin(a) * radius;
        float vy = gs_.terrain.liquidSurfaceAt(vx, vz);
        out.push_back(gdmini::Variant::from_float(static_cast<double>(vy)));
    }
    return out;
}

bool LLSimBridge::is_buildable_at(float x, float z) const {
    return !gs_.terrain.isUnderwater(x, z) && !gs_.terrain.isInEnergyPool(x, z) && gs_.terrain.isFlatEnough(x, z);
}

// --- GDExtension Class & Method Registration ---

namespace {

GDExtensionObjectPtr ll_create_instance(void* /*userdata*/, GDExtensionBool /*notify_postinit*/) {
    gdmini::StringName snParent("Node");
    gdmini::StringName snClass("LLSimBridge");
    GDExtensionObjectPtr obj = gdmini::api().classdb_construct_object2(&snParent.raw);
    auto* inst = new LLSimBridge();
    gdmini::api().object_set_instance(obj, &snClass.raw, inst);
    return obj;
}

void ll_free_instance(void* /*userdata*/, GDExtensionClassInstancePtr instance) {
    delete static_cast<LLSimBridge*>(instance);
}

#define LL_METHOD(name) \
    static void cb_##name(void*, GDExtensionClassInstancePtr p_inst, const GDExtensionConstVariantPtr* p_args, GDExtensionInt p_argc, GDExtensionVariantPtr r_ret, GDExtensionCallError* r_err) { \
        if (r_err) r_err->error = GDEXTENSION_CALL_OK; \
        auto* self = static_cast<LLSimBridge*>(p_inst); \
        (void)p_args; (void)p_argc; (void)r_ret;

#define LL_END }

LL_METHOD(load_data)
    std::string dir = (p_argc > 0) ? gdmini::Variant::read_string(p_args[0], "data") : "data";
    gdmini::Variant::write_bool(r_ret, self->load_data(dir));
LL_END

LL_METHOD(load_data_from_json)
    std::string fj = (p_argc > 0) ? gdmini::Variant::read_string(p_args[0], "") : "";
    std::string uj = (p_argc > 1) ? gdmini::Variant::read_string(p_args[1], "") : "";
    gdmini::Variant::write_bool(r_ret, self->load_data_from_json(fj, uj));
LL_END

LL_METHOD(get_state_version)
    gdmini::Variant::write_int(r_ret, self->get_state_version());
LL_END

LL_METHOD(set_auto_timeout_enabled)
    bool en = (p_argc > 0) ? gdmini::Variant::read_bool(p_args[0], true) : true;
    self->set_auto_timeout_enabled(en);
LL_END

LL_METHOD(set_player_kind)
    int pid = (p_argc > 0) ? static_cast<int>(gdmini::Variant::read_int(p_args[0], -1)) : -1;
    int kind = (p_argc > 1) ? static_cast<int>(gdmini::Variant::read_int(p_args[1], 1)) : 1;
    gdmini::Variant::write_bool(r_ret, self->set_player_kind(pid, kind));
LL_END

LL_METHOD(get_replay_commands)
    self->get_replay_commands().write_to(r_ret);
LL_END

LL_METHOD(start_match)
    gdmini::Dictionary cfg;
    if (p_argc > 0) gdmini::Dictionary::from_variant(p_args[0], cfg);
    self->start_match(cfg);
LL_END

LL_METHOD(step_sim)
    float dt = (p_argc > 0) ? static_cast<float>(gdmini::Variant::read_float(p_args[0], 0.0)) : 0.0f;
    self->step_sim(dt);
LL_END

LL_METHOD(execute_command)
    gdmini::Dictionary cmd;
    if (p_argc > 0) gdmini::Dictionary::from_variant(p_args[0], cmd);
    gdmini::Variant::write_bool(r_ret, self->execute_command(cmd));
LL_END

LL_METHOD(compute_state_hash)
    gdmini::Variant::write_int(r_ret, self->compute_state_hash());
LL_END

LL_METHOD(get_height_fog_image)
    self->get_height_fog_image().write_to(r_ret);
LL_END

LL_METHOD(get_liquid_image)
    self->get_liquid_image().write_to(r_ret);
LL_END

LL_METHOD(is_terrain_dirty)
    gdmini::Variant::write_bool(r_ret, self->is_terrain_dirty());
LL_END

LL_METHOD(is_liquid_dirty)
    gdmini::Variant::write_bool(r_ret, self->is_liquid_dirty());
LL_END

LL_METHOD(clear_terrain_dirty)
    self->clear_terrain_dirty();
LL_END

LL_METHOD(set_viewer_player)
    int pid = (p_argc > 0) ? static_cast<int>(gdmini::Variant::read_int(p_args[0], -1)) : -1;
    self->set_viewer_player(pid);
LL_END

LL_METHOD(get_entities)
    self->get_entities().write_to(r_ret);
LL_END

LL_METHOD(get_projectiles)
    self->get_projectiles().write_to(r_ret);
LL_END

LL_METHOD(get_flare_zones)
    self->get_flare_zones().write_to(r_ret);
LL_END

LL_METHOD(get_burning_tethers)
    self->get_burning_tethers().write_to(r_ret);
LL_END

LL_METHOD(get_extra_tether_links)
    self->get_extra_tether_links().write_to(r_ret);
LL_END

LL_METHOD(get_explosions)
    self->get_explosions().write_to(r_ret);
LL_END

LL_METHOD(get_beams)
    self->get_beams().write_to(r_ret);
LL_END

LL_METHOD(get_players)
    self->get_players().write_to(r_ret);
LL_END

LL_METHOD(get_match_state)
    self->get_match_state().write_to(r_ret);
LL_END

LL_METHOD(get_unit_defs)
    self->get_unit_defs().write_to(r_ret);
LL_END

LL_METHOD(get_factions)
    self->get_factions().write_to(r_ret);
LL_END

LL_METHOD(get_biomes)
    self->get_biomes().write_to(r_ret);
LL_END

LL_METHOD(get_player_colors)
    self->get_player_colors().write_to(r_ret);
LL_END

LL_METHOD(get_vents)
    self->get_vents().write_to(r_ret);
LL_END

LL_METHOD(get_biome_weather_pool)
    int bid = (p_argc > 0) ? static_cast<int>(gdmini::Variant::read_int(p_args[0], 0)) : 0;
    self->get_biome_weather_pool(bid).write_to(r_ret);
LL_END

LL_METHOD(trigger_weather_event)
    int slot = (p_argc > 0) ? static_cast<int>(gdmini::Variant::read_int(p_args[0], -1)) : -1;
    self->trigger_weather_event(slot).write_to(r_ret);
LL_END

LL_METHOD(pop_audio_events)
    self->pop_audio_events().write_to(r_ret);
LL_END

LL_METHOD(check_aim_block)
    int lid = (p_argc > 0) ? static_cast<int>(gdmini::Variant::read_int(p_args[0], -1)) : -1;
    int ut = (p_argc > 1) ? static_cast<int>(gdmini::Variant::read_int(p_args[1], 1)) : 1;
    float ang = (p_argc > 2) ? static_cast<float>(gdmini::Variant::read_float(p_args[2], 0.0)) : 0.0f;
    float pwr = (p_argc > 3) ? static_cast<float>(gdmini::Variant::read_float(p_args[3], 0.5)) : 0.5f;
    self->check_aim_block(lid, ut, ang, pwr).write_to(r_ret);
LL_END

LL_METHOD(preview_arc)
    int lid = (p_argc > 0) ? static_cast<int>(gdmini::Variant::read_int(p_args[0], -1)) : -1;
    int ut = (p_argc > 1) ? static_cast<int>(gdmini::Variant::read_int(p_args[1], 1)) : 1;
    float ang = (p_argc > 2) ? static_cast<float>(gdmini::Variant::read_float(p_args[2], 0.0)) : 0.0f;
    float pwr = (p_argc > 3) ? static_cast<float>(gdmini::Variant::read_float(p_args[3], 0.5)) : 0.5f;
    int steps = (p_argc > 4) ? static_cast<int>(gdmini::Variant::read_int(p_args[4], 32)) : 32;
    self->preview_arc(lid, ut, ang, pwr, steps).write_to(r_ret);
LL_END

LL_METHOD(get_valid_launchers)
    int pid = (p_argc > 0) ? static_cast<int>(gdmini::Variant::read_int(p_args[0], 0)) : 0;
    self->get_valid_launchers(pid).write_to(r_ret);
LL_END

LL_METHOD(can_launch_unit)
    int pid = (p_argc > 0) ? static_cast<int>(gdmini::Variant::read_int(p_args[0], 0)) : 0;
    int lid = (p_argc > 1) ? static_cast<int>(gdmini::Variant::read_int(p_args[1], -1)) : -1;
    int ut = (p_argc > 2) ? static_cast<int>(gdmini::Variant::read_int(p_args[2], 1)) : 1;
    self->can_launch_unit(pid, lid, ut).write_to(r_ret);
LL_END

LL_METHOD(choose_bot_command)
    int pid = (p_argc > 0) ? static_cast<int>(gdmini::Variant::read_int(p_args[0], 0)) : 0;
    self->choose_bot_command(pid).write_to(r_ret);
LL_END

LL_METHOD(get_terrain_height)
    float x = (p_argc > 0) ? static_cast<float>(gdmini::Variant::read_float(p_args[0], 0.0)) : 0.0f;
    float z = (p_argc > 1) ? static_cast<float>(gdmini::Variant::read_float(p_args[1], 0.0)) : 0.0f;
    gdmini::Variant::write_float(r_ret, self->get_terrain_height(x, z));
LL_END

LL_METHOD(get_water_depth)
    float x = (p_argc > 0) ? static_cast<float>(gdmini::Variant::read_float(p_args[0], 0.0)) : 0.0f;
    float z = (p_argc > 1) ? static_cast<float>(gdmini::Variant::read_float(p_args[1], 0.0)) : 0.0f;
    gdmini::Variant::write_float(r_ret, self->get_water_depth(x, z));
LL_END

LL_METHOD(get_pool_depth)
    float x = (p_argc > 0) ? static_cast<float>(gdmini::Variant::read_float(p_args[0], 0.0)) : 0.0f;
    float z = (p_argc > 1) ? static_cast<float>(gdmini::Variant::read_float(p_args[1], 0.0)) : 0.0f;
    gdmini::Variant::write_float(r_ret, self->get_pool_depth(x, z));
LL_END

LL_METHOD(get_liquid_surface)
    float x = (p_argc > 0) ? static_cast<float>(gdmini::Variant::read_float(p_args[0], 0.0)) : 0.0f;
    float z = (p_argc > 1) ? static_cast<float>(gdmini::Variant::read_float(p_args[1], 0.0)) : 0.0f;
    gdmini::Variant::write_float(r_ret, self->get_liquid_surface(x, z));
LL_END

LL_METHOD(get_visibility_at)
    int vid = (p_argc > 0) ? static_cast<int>(gdmini::Variant::read_int(p_args[0], 0)) : 0;
    float x = (p_argc > 1) ? static_cast<float>(gdmini::Variant::read_float(p_args[1], 0.0)) : 0.0f;
    float z = (p_argc > 2) ? static_cast<float>(gdmini::Variant::read_float(p_args[2], 0.0)) : 0.0f;
    gdmini::Variant::write_float(r_ret, self->get_visibility_at(vid, x, z));
LL_END

LL_METHOD(get_world_size)
    gdmini::Variant::write_float(r_ret, self->get_world_size());
LL_END

LL_METHOD(editor_reset_flat)
    int bid = (p_argc > 0) ? static_cast<int>(gdmini::Variant::read_int(p_args[0], 0)) : 0;
    float ws = (p_argc > 1) ? static_cast<float>(gdmini::Variant::read_float(p_args[1], 144.0)) : 144.0f;
    std::string nm = (p_argc > 2) ? gdmini::Variant::read_string(p_args[2], "CUSTOM SECTOR") : "CUSTOM SECTOR";
    self->editor_reset_flat(bid, ws, nm);
LL_END

LL_METHOD(editor_sculpt)
    float x = (p_argc > 0) ? static_cast<float>(gdmini::Variant::read_float(p_args[0], 0.0)) : 0.0f;
    float z = (p_argc > 1) ? static_cast<float>(gdmini::Variant::read_float(p_args[1], 0.0)) : 0.0f;
    float r = (p_argc > 2) ? static_cast<float>(gdmini::Variant::read_float(p_args[2], 6.0)) : 6.0f;
    float dh = (p_argc > 3) ? static_cast<float>(gdmini::Variant::read_float(p_args[3], 0.5)) : 0.5f;
    self->editor_sculpt(x, z, r, dh);
LL_END

LL_METHOD(editor_sculpt_profile)
    float x = (p_argc > 0) ? static_cast<float>(gdmini::Variant::read_float(p_args[0], 0.0)) : 0.0f;
    float z = (p_argc > 1) ? static_cast<float>(gdmini::Variant::read_float(p_args[1], 0.0)) : 0.0f;
    float r = (p_argc > 2) ? static_cast<float>(gdmini::Variant::read_float(p_args[2], 6.0)) : 6.0f;
    float dh = (p_argc > 3) ? static_cast<float>(gdmini::Variant::read_float(p_args[3], 0.5)) : 0.5f;
    int prof = (p_argc > 4) ? static_cast<int>(gdmini::Variant::read_int(p_args[4], 0)) : 0;
    self->editor_sculpt_profile(x, z, r, dh, prof);
LL_END

LL_METHOD(editor_flatten)
    float x = (p_argc > 0) ? static_cast<float>(gdmini::Variant::read_float(p_args[0], 0.0)) : 0.0f;
    float z = (p_argc > 1) ? static_cast<float>(gdmini::Variant::read_float(p_args[1], 0.0)) : 0.0f;
    float r = (p_argc > 2) ? static_cast<float>(gdmini::Variant::read_float(p_args[2], 6.0)) : 6.0f;
    float th = (p_argc > 3) ? static_cast<float>(gdmini::Variant::read_float(p_args[3], 0.5)) : 0.5f;
    float st = (p_argc > 4) ? static_cast<float>(gdmini::Variant::read_float(p_args[4], 0.5)) : 0.5f;
    self->editor_flatten(x, z, r, th, st);
LL_END

LL_METHOD(editor_smooth)
    float x = (p_argc > 0) ? static_cast<float>(gdmini::Variant::read_float(p_args[0], 0.0)) : 0.0f;
    float z = (p_argc > 1) ? static_cast<float>(gdmini::Variant::read_float(p_args[1], 0.0)) : 0.0f;
    float r = (p_argc > 2) ? static_cast<float>(gdmini::Variant::read_float(p_args[2], 6.0)) : 6.0f;
    float st = (p_argc > 3) ? static_cast<float>(gdmini::Variant::read_float(p_args[3], 0.4)) : 0.4f;
    self->editor_smooth(x, z, r, st);
LL_END

LL_METHOD(editor_paint_water)
    float x = (p_argc > 0) ? static_cast<float>(gdmini::Variant::read_float(p_args[0], 0.0)) : 0.0f;
    float z = (p_argc > 1) ? static_cast<float>(gdmini::Variant::read_float(p_args[1], 0.0)) : 0.0f;
    float r = (p_argc > 2) ? static_cast<float>(gdmini::Variant::read_float(p_args[2], 6.0)) : 6.0f;
    float dd = (p_argc > 3) ? static_cast<float>(gdmini::Variant::read_float(p_args[3], 0.5)) : 0.5f;
    self->editor_paint_water(x, z, r, dd);
LL_END

LL_METHOD(editor_settle_water)
    int steps = (p_argc > 0) ? static_cast<int>(gdmini::Variant::read_int(p_args[0], 28)) : 28;
    self->editor_settle_water(steps);
LL_END

LL_METHOD(editor_step_water)
    float dt = (p_argc > 0) ? static_cast<float>(gdmini::Variant::read_float(p_args[0], 0.016)) : 0.016f;
    gdmini::Variant::write_bool(r_ret, self->editor_step_water(dt));
LL_END

LL_METHOD(editor_add_vent)
    float x = (p_argc > 0) ? static_cast<float>(gdmini::Variant::read_float(p_args[0], 0.0)) : 0.0f;
    float z = (p_argc > 1) ? static_cast<float>(gdmini::Variant::read_float(p_args[1], 0.0)) : 0.0f;
    float r = (p_argc > 2) ? static_cast<float>(gdmini::Variant::read_float(p_args[2], 3.0)) : 3.0f;
    bool geo = (p_argc > 3) ? gdmini::Variant::read_bool(p_args[3], false) : false;
    self->editor_add_vent(x, z, r, geo);
LL_END

LL_METHOD(editor_remove_vent)
    float x = (p_argc > 0) ? static_cast<float>(gdmini::Variant::read_float(p_args[0], 0.0)) : 0.0f;
    float z = (p_argc > 1) ? static_cast<float>(gdmini::Variant::read_float(p_args[1], 0.0)) : 0.0f;
    float r = (p_argc > 2) ? static_cast<float>(gdmini::Variant::read_float(p_args[2], 4.0)) : 4.0f;
    self->editor_remove_vent(x, z, r);
LL_END

LL_METHOD(editor_set_spawn)
    int slot = (p_argc > 0) ? static_cast<int>(gdmini::Variant::read_int(p_args[0], 0)) : 0;
    float x = (p_argc > 1) ? static_cast<float>(gdmini::Variant::read_float(p_args[1], 0.0)) : 0.0f;
    float z = (p_argc > 2) ? static_cast<float>(gdmini::Variant::read_float(p_args[2], 0.0)) : 0.0f;
    self->editor_set_spawn(slot, x, z);
LL_END

LL_METHOD(editor_auto_space_spawns)
    int cnt = (p_argc > 0) ? static_cast<int>(gdmini::Variant::read_int(p_args[0], 4)) : 4;
    self->editor_auto_space_spawns(cnt);
LL_END

LL_METHOD(editor_get_spawns)
    self->editor_get_spawns().write_to(r_ret);
LL_END

LL_METHOD(editor_set_meta)
    std::string nm = (p_argc > 0) ? gdmini::Variant::read_string(p_args[0], "") : "";
    int bid = (p_argc > 1) ? static_cast<int>(gdmini::Variant::read_int(p_args[1], 0)) : 0;
    self->editor_set_meta(nm, bid);
LL_END

LL_METHOD(editor_save_map)
    std::string p = (p_argc > 0) ? gdmini::Variant::read_string(p_args[0], "") : "";
    gdmini::Variant::write_bool(r_ret, self->editor_save_map(p));
LL_END

LL_METHOD(editor_load_map)
    std::string p = (p_argc > 0) ? gdmini::Variant::read_string(p_args[0], "") : "";
    gdmini::Variant::write_bool(r_ret, self->editor_load_map(p));
LL_END

LL_METHOD(editor_capture_snapshot)
    self->editor_capture_snapshot().write_to(r_ret);
LL_END

LL_METHOD(editor_restore_snapshot)
    if (p_argc < 1) {
        gdmini::Variant::write_bool(r_ret, false);
        return;
    }
    gdmini::Dictionary snap;
    if (!gdmini::Dictionary::from_variant(p_args[0], snap)) {
        gdmini::Variant::write_bool(r_ret, false);
        return;
    }
    gdmini::Variant::write_bool(r_ret, self->editor_restore_snapshot(snap));
LL_END

LL_METHOD(editor_raycast)
    float ox = (p_argc > 0) ? static_cast<float>(gdmini::Variant::read_float(p_args[0], 0.0)) : 0.0f;
    float oy = (p_argc > 1) ? static_cast<float>(gdmini::Variant::read_float(p_args[1], 20.0)) : 20.0f;
    float oz = (p_argc > 2) ? static_cast<float>(gdmini::Variant::read_float(p_args[2], 0.0)) : 0.0f;
    float dx = (p_argc > 3) ? static_cast<float>(gdmini::Variant::read_float(p_args[3], 0.0)) : 0.0f;
    float dy = (p_argc > 4) ? static_cast<float>(gdmini::Variant::read_float(p_args[4], -1.0)) : -1.0f;
    float dz = (p_argc > 5) ? static_cast<float>(gdmini::Variant::read_float(p_args[5], 0.0)) : 0.0f;
    self->editor_raycast(ox, oy, oz, dx, dy, dz).write_to(r_ret);
LL_END

LL_METHOD(editor_sample_ring)
    float cx = (p_argc > 0) ? static_cast<float>(gdmini::Variant::read_float(p_args[0], 0.0)) : 0.0f;
    float cz = (p_argc > 1) ? static_cast<float>(gdmini::Variant::read_float(p_args[1], 0.0)) : 0.0f;
    float r = (p_argc > 2) ? static_cast<float>(gdmini::Variant::read_float(p_args[2], 6.0)) : 6.0f;
    int segs = (p_argc > 3) ? static_cast<int>(gdmini::Variant::read_int(p_args[3], 40)) : 40;
    self->editor_sample_ring(cx, cz, r, segs).write_to(r_ret);
LL_END

LL_METHOD(is_buildable_at)
    float x = (p_argc > 0) ? static_cast<float>(gdmini::Variant::read_float(p_args[0], 0.0)) : 0.0f;
    float z = (p_argc > 1) ? static_cast<float>(gdmini::Variant::read_float(p_args[1], 0.0)) : 0.0f;
    gdmini::Variant::write_bool(r_ret, self->is_buildable_at(x, z));
LL_END

} // namespace

void LLSimBridge::register_class() {
    gdmini::StringName snClass("LLSimBridge");
    gdmini::StringName snParent("Node");

    GDExtensionClassCreationInfo4 info{};
    info.is_virtual = 0;
    info.is_abstract = 0;
    info.is_exposed = 1;
    info.is_runtime = 0;
    info.create_instance_func = ll_create_instance;
    info.free_instance_func = ll_free_instance;

    gdmini::api().classdb_register_extension_class4(
        gdmini::api().library, &snClass.raw, &snParent.raw, &info
    );

    using gdmini::bind_method;
    constexpr auto NIL = GDEXTENSION_VARIANT_TYPE_NIL;
    constexpr auto BOOL = GDEXTENSION_VARIANT_TYPE_BOOL;
    constexpr auto INT = GDEXTENSION_VARIANT_TYPE_INT;
    constexpr auto FLT = GDEXTENSION_VARIANT_TYPE_FLOAT;
    constexpr auto STR = GDEXTENSION_VARIANT_TYPE_STRING;
    constexpr auto OBJ = GDEXTENSION_VARIANT_TYPE_OBJECT;
    constexpr auto DICT = GDEXTENSION_VARIANT_TYPE_DICTIONARY;
    constexpr auto ARR = GDEXTENSION_VARIANT_TYPE_ARRAY;

    bind_method("LLSimBridge", "load_data", cb_load_data, BOOL, "", {{"data_dir", STR}});
    bind_method("LLSimBridge", "load_data_from_json", cb_load_data_from_json, BOOL, "",
        {{"factions_json", STR}, {"units_json", STR}});
    bind_method("LLSimBridge", "start_match", cb_start_match, NIL, "", {{"config", DICT}});
    bind_method("LLSimBridge", "step_sim", cb_step_sim, NIL, "", {{"dt", FLT}});
    bind_method("LLSimBridge", "execute_command", cb_execute_command, BOOL, "", {{"cmd", DICT}});
    bind_method("LLSimBridge", "compute_state_hash", cb_compute_state_hash, INT, "", {});
    bind_method("LLSimBridge", "get_state_version", cb_get_state_version, INT, "", {});
    bind_method("LLSimBridge", "set_auto_timeout_enabled", cb_set_auto_timeout_enabled, NIL, "", {{"enabled", BOOL}});
    bind_method("LLSimBridge", "set_player_kind", cb_set_player_kind, BOOL, "", {{"player_id", INT}, {"kind", INT}});
    bind_method("LLSimBridge", "get_replay_commands", cb_get_replay_commands, ARR, "", {});

    bind_method("LLSimBridge", "get_height_fog_image", cb_get_height_fog_image, OBJ, "Image", {});
    bind_method("LLSimBridge", "get_liquid_image", cb_get_liquid_image, OBJ, "Image", {});
    bind_method("LLSimBridge", "is_terrain_dirty", cb_is_terrain_dirty, BOOL, "", {});
    bind_method("LLSimBridge", "is_liquid_dirty", cb_is_liquid_dirty, BOOL, "", {});
    bind_method("LLSimBridge", "clear_terrain_dirty", cb_clear_terrain_dirty, NIL, "", {});
    bind_method("LLSimBridge", "set_viewer_player", cb_set_viewer_player, NIL, "", {{"player_id", INT}});

    bind_method("LLSimBridge", "get_entities", cb_get_entities, ARR, "", {});
    bind_method("LLSimBridge", "get_projectiles", cb_get_projectiles, ARR, "", {});
    bind_method("LLSimBridge", "get_flare_zones", cb_get_flare_zones, ARR, "", {});
    bind_method("LLSimBridge", "get_burning_tethers", cb_get_burning_tethers, ARR, "", {});
    bind_method("LLSimBridge", "get_extra_tether_links", cb_get_extra_tether_links, ARR, "", {});
    bind_method("LLSimBridge", "get_explosions", cb_get_explosions, ARR, "", {});
    bind_method("LLSimBridge", "get_beams", cb_get_beams, ARR, "", {});
    bind_method("LLSimBridge", "get_players", cb_get_players, ARR, "", {});
    bind_method("LLSimBridge", "get_match_state", cb_get_match_state, DICT, "", {});
    bind_method("LLSimBridge", "get_unit_defs", cb_get_unit_defs, ARR, "", {});
    bind_method("LLSimBridge", "get_factions", cb_get_factions, ARR, "", {});
    bind_method("LLSimBridge", "get_biomes", cb_get_biomes, ARR, "", {});
    bind_method("LLSimBridge", "get_player_colors", cb_get_player_colors, ARR, "", {});
    bind_method("LLSimBridge", "get_vents", cb_get_vents, ARR, "", {});
    bind_method("LLSimBridge", "get_biome_weather_pool", cb_get_biome_weather_pool, ARR, "", {{"biome_id", INT}});
    bind_method("LLSimBridge", "trigger_weather_event", cb_trigger_weather_event, DICT, "", {{"slot_idx", INT}});
    bind_method("LLSimBridge", "pop_audio_events", cb_pop_audio_events, ARR, "", {});

    bind_method("LLSimBridge", "check_aim_block", cb_check_aim_block, DICT, "",
        {{"launcher_id", INT}, {"unit_type", INT}, {"angle_rad", FLT}, {"power01", FLT}});
    bind_method("LLSimBridge", "preview_arc", cb_preview_arc, ARR, "",
        {{"launcher_id", INT}, {"unit_type", INT}, {"angle_rad", FLT}, {"power01", FLT}, {"steps", INT}});
    bind_method("LLSimBridge", "get_valid_launchers", cb_get_valid_launchers, ARR, "", {{"player_id", INT}});
    bind_method("LLSimBridge", "can_launch_unit", cb_can_launch_unit, DICT, "",
        {{"player_id", INT}, {"launcher_id", INT}, {"unit_type", INT}});
    bind_method("LLSimBridge", "choose_bot_command", cb_choose_bot_command, DICT, "", {{"player_id", INT}});

    bind_method("LLSimBridge", "get_terrain_height", cb_get_terrain_height, FLT, "", {{"x", FLT}, {"z", FLT}});
    bind_method("LLSimBridge", "get_water_depth", cb_get_water_depth, FLT, "", {{"x", FLT}, {"z", FLT}});
    bind_method("LLSimBridge", "get_pool_depth", cb_get_pool_depth, FLT, "", {{"x", FLT}, {"z", FLT}});
    bind_method("LLSimBridge", "get_liquid_surface", cb_get_liquid_surface, FLT, "", {{"x", FLT}, {"z", FLT}});
    bind_method("LLSimBridge", "get_visibility_at", cb_get_visibility_at, FLT, "",
        {{"viewer_player_id", INT}, {"x", FLT}, {"z", FLT}});
    bind_method("LLSimBridge", "get_world_size", cb_get_world_size, FLT, "", {});

    bind_method("LLSimBridge", "editor_reset_flat", cb_editor_reset_flat, NIL, "",
        {{"biome_id", INT}, {"world_size", FLT}, {"map_name", STR}});
    bind_method("LLSimBridge", "editor_sculpt", cb_editor_sculpt, NIL, "",
        {{"x", FLT}, {"z", FLT}, {"radius", FLT}, {"delta_h", FLT}});
    bind_method("LLSimBridge", "editor_sculpt_profile", cb_editor_sculpt_profile, NIL, "",
        {{"x", FLT}, {"z", FLT}, {"radius", FLT}, {"delta_h", FLT}, {"profile", INT}});
    bind_method("LLSimBridge", "editor_flatten", cb_editor_flatten, NIL, "",
        {{"x", FLT}, {"z", FLT}, {"radius", FLT}, {"target_h", FLT}, {"strength", FLT}});
    bind_method("LLSimBridge", "editor_smooth", cb_editor_smooth, NIL, "",
        {{"x", FLT}, {"z", FLT}, {"radius", FLT}, {"strength", FLT}});
    bind_method("LLSimBridge", "editor_paint_water", cb_editor_paint_water, NIL, "",
        {{"x", FLT}, {"z", FLT}, {"radius", FLT}, {"delta_depth", FLT}});
    bind_method("LLSimBridge", "editor_settle_water", cb_editor_settle_water, NIL, "", {{"sub_steps", INT}});
    bind_method("LLSimBridge", "editor_step_water", cb_editor_step_water, BOOL, "", {{"dt", FLT}});
    bind_method("LLSimBridge", "editor_add_vent", cb_editor_add_vent, NIL, "",
        {{"x", FLT}, {"z", FLT}, {"radius", FLT}, {"geothermal", BOOL}});
    bind_method("LLSimBridge", "editor_remove_vent", cb_editor_remove_vent, NIL, "",
        {{"x", FLT}, {"z", FLT}, {"radius", FLT}});
    bind_method("LLSimBridge", "editor_set_spawn", cb_editor_set_spawn, NIL, "",
        {{"slot_idx", INT}, {"x", FLT}, {"z", FLT}});
    bind_method("LLSimBridge", "editor_auto_space_spawns", cb_editor_auto_space_spawns, NIL, "", {{"count", INT}});
    bind_method("LLSimBridge", "editor_get_spawns", cb_editor_get_spawns, ARR, "", {});
    bind_method("LLSimBridge", "editor_set_meta", cb_editor_set_meta, NIL, "",
        {{"map_name", STR}, {"biome_id", INT}});
    bind_method("LLSimBridge", "editor_save_map", cb_editor_save_map, BOOL, "", {{"abs_path", STR}});
    bind_method("LLSimBridge", "editor_load_map", cb_editor_load_map, BOOL, "", {{"abs_path", STR}});
    bind_method("LLSimBridge", "editor_capture_snapshot", cb_editor_capture_snapshot, DICT, "", {});
    bind_method("LLSimBridge", "editor_restore_snapshot", cb_editor_restore_snapshot, BOOL, "", {{"snap", DICT}});
    bind_method("LLSimBridge", "editor_raycast", cb_editor_raycast, DICT, "",
        {{"ox", FLT}, {"oy", FLT}, {"oz", FLT}, {"dx", FLT}, {"dy", FLT}, {"dz", FLT}});
    bind_method("LLSimBridge", "editor_sample_ring", cb_editor_sample_ring, ARR, "",
        {{"cx", FLT}, {"cz", FLT}, {"radius", FLT}, {"segs", INT}});
    bind_method("LLSimBridge", "is_buildable_at", cb_is_buildable_at, BOOL, "", {{"x", FLT}, {"z", FLT}});
}
