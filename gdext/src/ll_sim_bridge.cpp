#include "ll_sim_bridge.h"
#include <cmath>
#include <cstring>
#include <memory>

namespace {

constexpr int IMAGE_FORMAT_RGF = 9;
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

const char* phase_to_string(ll::GameState::Phase p) {
    switch (p) {
        case ll::GameState::Phase::PlayerAim: return "PlayerAim";
        case ll::GameState::Phase::ProjectileFlight: return "ProjectileFlight";
        case ll::GameState::Phase::ResolveDelay: return "ResolveDelay";
        case ll::GameState::Phase::GameOver: return "GameOver";
    }
    return "PlayerAim";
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
                }
            }
        }
    }

    gs_.startMatch(cfg);
    terrainDirty_ = true;
}

void LLSimBridge::step_sim(float dt) {
    bool hadFlight = (gs_.phase == ll::GameState::Phase::ProjectileFlight);
    bool hadWater = (gs_.terrain.waterFlowTimer > 0.0f);
    int prevRound = gs_.roundNumber;
    int prevTurn = gs_.currentTurnPlayer;

    gs_.step(dt);

    if (hadFlight || hadWater || gs_.terrain.waterDirty ||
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

    // Gate 5E playtest units (Capacitor) on match config enable_5e_units
    if (cmd.kind == ll::TurnCmd::Launch &&
        cmd.unitTypeIdx == static_cast<int>(ll::UnitType::Capacitor) &&
        !gs_.config.enable5eUnits) {
        return false;
    }

    bool ok = gs_.executeCommand(cmd);
    if (ok) terrainDirty_ = true;
    return ok;
}

int64_t LLSimBridge::compute_state_hash() const {
    uint64_t h = 14695981039346656037ULL;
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
        hash_val(h, e.storedEnergy);
        hash_val(h, e.lifeTurns);
        hash_val(h, e.leechTurns);
        hash_val(h, e.leechOwner);
        hash_val(h, e.alive);
        hash_val(h, e.stealth);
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
        hash_val(h, pr.underground);
        hash_val(h, pr.risingUp);
        hash_val(h, pr.flareHovering);
        hash_val(h, pr.balloonGliding);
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

    for (int i = 0; i < ll::Terrain::GRID * ll::Terrain::GRID; ++i) {
        hash_float(h, gs_.terrain.heights[i]);
        hash_float(h, gs_.terrain.waterDepth[i]);
        hash_float(h, gs_.terrain.poolDepth[i]);
    }

    return static_cast<int64_t>(h);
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
    std::vector<float> rgba(G * G * 4, 0.0f);
    int viewer = resolve_viewer_id();
    const bool hasFog = (viewer >= 0 && viewer < static_cast<int>(gs_.players.size()) &&
                         gs_.players[viewer].fog.size() == static_cast<size_t>(G * G));

    for (int i = 0; i < G * G; ++i) {
        rgba[i * 4 + 0] = gs_.terrain.heights[i];
        rgba[i * 4 + 1] = gs_.terrain.scorch[i];
        rgba[i * 4 + 2] = hasFog ? gs_.players[viewer].fog[i] : 1.0f;
        rgba[i * 4 + 3] = 0.0f;
    }
    return gdmini::create_image_from_data(G, G, IMAGE_FORMAT_RGBAF, rgba.data(), rgba.size() * sizeof(float));
}

gdmini::Variant LLSimBridge::get_liquid_image() const {
    constexpr int G = ll::Terrain::GRID;
    std::vector<float> rg(G * G * 2, 0.0f);
    for (int i = 0; i < G * G; ++i) {
        rg[i * 2 + 0] = gs_.terrain.waterDepth[i];
        rg[i * 2 + 1] = gs_.terrain.poolDepth[i];
    }
    return gdmini::create_image_from_data(G, G, IMAGE_FORMAT_RGF, rg.data(), rg.size() * sizeof(float));
}

bool LLSimBridge::is_terrain_dirty() const {
    return terrainDirty_ || gs_.terrain.waterDirty;
}

void LLSimBridge::clear_terrain_dirty() {
    terrainDirty_ = false;
    gs_.terrain.waterDirty = false;
}

void LLSimBridge::set_viewer_player(int playerId) {
    if (viewerPlayerId_ != playerId) {
        viewerPlayerId_ = playerId;
        terrainDirty_ = true;
    }
}

gdmini::Array LLSimBridge::get_entities() const {
    gdmini::Array out;
    for (const auto& e : gs_.entities) {
        gdmini::Dictionary d;
        d.set("id", e.id);
        d.set("type", static_cast<int>(e.type));
        d.set("type_id", ll::GameData::instance().unit(e.type).id);
        d.set("owner_id", e.ownerId);
        d.set("parent_id", e.parentId);
        d.set("pos", gdmini::Variant::from_vec3(e.pos.x, e.y, e.pos.y));
        d.set("pos_xz", gdmini::Variant::from_vec2(e.pos.x, e.pos.y));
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
        out.push_back(d.to_variant());
    }
    return out;
}

gdmini::Array LLSimBridge::get_projectiles() const {
    gdmini::Array out;
    for (const auto& p : gs_.projectiles) {
        gdmini::Dictionary d;
        d.set("id", p.id);
        d.set("type", static_cast<int>(p.type));
        d.set("type_id", ll::GameData::instance().unit(p.type).id);
        d.set("owner_id", p.ownerId);
        d.set("launcher_id", p.launcherId);
        d.set("pos", gdmini::Variant::from_vec3(p.pos.x, p.pos.y, p.pos.z));
        d.set("vel", gdmini::Variant::from_vec3(p.vel.x, p.vel.y, p.vel.z));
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
            trail.push_back(gdmini::Variant::from_vec3(tp.x, tp.y, tp.z));
        }
        d.set("trail", trail);
        out.push_back(d.to_variant());
    }
    return out;
}

gdmini::Array LLSimBridge::get_flare_zones() const {
    gdmini::Array out;
    for (const auto& fz : gs_.flareZones) {
        gdmini::Dictionary d;
        d.set("pos", gdmini::Variant::from_vec3(fz.pos.x, fz.y, fz.pos.y));
        d.set("pos_xz", gdmini::Variant::from_vec2(fz.pos.x, fz.pos.y));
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

gdmini::Array LLSimBridge::get_players() const {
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
            d.set("primary_color", gdmini::Variant::from_color(c.primary.x, c.primary.y, c.primary.z, 1.0f));
            d.set("emissive_color", gdmini::Variant::from_color(c.emissive.x, c.emissive.y, c.emissive.z, 1.0f));
            d.set("trim_color", gdmini::Variant::from_color(c.trim.x, c.trim.y, c.trim.z, 1.0f));
        }
        out.push_back(d.to_variant());
    }
    return out;
}

gdmini::Dictionary LLSimBridge::get_match_state() const {
    gdmini::Dictionary d;
    d.set("phase", static_cast<int>(gs_.phase));
    d.set("phase_name", phase_to_string(gs_.phase));
    d.set("current_turn_player", gs_.currentTurnPlayer);
    d.set("generation_lead_player", gs_.generationLeadPlayer);
    d.set("round_number", gs_.roundNumber);
    d.set("winner_id", gs_.winnerId);
    d.set("winner_team", gs_.winnerTeam);
    d.set("turn_clock", gs_.turnClock);
    d.set("turn_time_sec", gs_.config.turnTimeSec);
    d.set("solar_wind", gdmini::Variant::from_vec2(gs_.solarWind.x, gs_.solarWind.y));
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
    d.set("last_event_notice", gs_.lastEventNotice);
    d.set("viewer_player_id", resolve_viewer_id());
    d.set("water_level", ll::Terrain::WATER_LEVEL);

    gdmini::Array order;
    for (int pid : gs_.generationTurnOrder()) {
        order.push_back(gdmini::Variant::from_int(pid));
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
        spArr.push_back(gdmini::Variant::from_vec3(sp.x, sp.y, sp.z));
    }
    w.set("strike_points", spArr);
    d.set("weather", w);
    return d;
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
        bool enabled = (u.type != ll::UnitType::CommandCore) && (u.cost != 5 || gs_.config.enable5eUnits);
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

gdmini::Dictionary LLSimBridge::check_aim_block(int launcherId, int unitType, float angleRad, float power01) const {
    ll::UnitType ut = static_cast<ll::UnitType>(ll::clampi(unitType, 0, static_cast<int>(ll::UnitType::Count) - 1));
    ll::AimBlockInfo info = gs_.checkAimBlock(launcherId, ut, angleRad);

    gdmini::Dictionary d;
    d.set("blocked", info.blocked);
    d.set("has_crossing", info.hasCrossing);
    d.set("block_point", gdmini::Variant::from_vec2(info.blockPoint.x, info.blockPoint.y));
    d.set("block_entity_id", info.blockEntityId);
    d.set("block_dist", info.blockDist);
    d.set("reason", info.reason);

    // Also include predicted landing position at power01 for HUD convenience
    auto arc = gs_.previewArc(launcherId, angleRad, power01, 24, ut);
    if (!arc.empty()) {
        const auto& endPt = arc.back();
        d.set("landing_pos", gdmini::Variant::from_vec3(endPt.x, endPt.y, endPt.z));
    } else {
        d.set("landing_pos", gdmini::Variant::from_vec3(0.0f, 0.0f, 0.0f));
    }
    return d;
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
    if (unitType == static_cast<int>(ll::UnitType::Capacitor) && !gs_.config.enable5eUnits) {
        d.set("ok", false);
        d.set("reason", "5E PLAYTEST UNITS DISABLED");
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
    gdmini::Variant::from_bool(self->load_data(dir)).write_to(r_ret);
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
    gdmini::Variant::from_bool(self->execute_command(cmd)).write_to(r_ret);
LL_END

LL_METHOD(compute_state_hash)
    gdmini::Variant::from_int(self->compute_state_hash()).write_to(r_ret);
LL_END

LL_METHOD(get_height_fog_image)
    self->get_height_fog_image().write_to(r_ret);
LL_END

LL_METHOD(get_liquid_image)
    self->get_liquid_image().write_to(r_ret);
LL_END

LL_METHOD(is_terrain_dirty)
    gdmini::Variant::from_bool(self->is_terrain_dirty()).write_to(r_ret);
LL_END

LL_METHOD(clear_terrain_dirty)
    self->clear_terrain_dirty();
LL_END

LL_METHOD(set_viewer_player)
    int pid = (p_argc > 0) ? static_cast<int>(gdmini::Variant::read_int(p_args[0], -1)) : -1;
    self->set_viewer_player(pid);
LL_END

LL_METHOD(get_entities)
    self->get_entities().to_variant().write_to(r_ret);
LL_END

LL_METHOD(get_projectiles)
    self->get_projectiles().to_variant().write_to(r_ret);
LL_END

LL_METHOD(get_flare_zones)
    self->get_flare_zones().to_variant().write_to(r_ret);
LL_END

LL_METHOD(get_burning_tethers)
    self->get_burning_tethers().to_variant().write_to(r_ret);
LL_END

LL_METHOD(get_explosions)
    self->get_explosions().to_variant().write_to(r_ret);
LL_END

LL_METHOD(get_beams)
    self->get_beams().to_variant().write_to(r_ret);
LL_END

LL_METHOD(get_players)
    self->get_players().to_variant().write_to(r_ret);
LL_END

LL_METHOD(get_match_state)
    self->get_match_state().to_variant().write_to(r_ret);
LL_END

LL_METHOD(get_unit_defs)
    self->get_unit_defs().to_variant().write_to(r_ret);
LL_END

LL_METHOD(get_factions)
    self->get_factions().to_variant().write_to(r_ret);
LL_END

LL_METHOD(get_biomes)
    self->get_biomes().to_variant().write_to(r_ret);
LL_END

LL_METHOD(get_player_colors)
    self->get_player_colors().to_variant().write_to(r_ret);
LL_END

LL_METHOD(get_vents)
    self->get_vents().to_variant().write_to(r_ret);
LL_END

LL_METHOD(get_biome_weather_pool)
    int bid = (p_argc > 0) ? static_cast<int>(gdmini::Variant::read_int(p_args[0], 0)) : 0;
    self->get_biome_weather_pool(bid).to_variant().write_to(r_ret);
LL_END

LL_METHOD(trigger_weather_event)
    int slot = (p_argc > 0) ? static_cast<int>(gdmini::Variant::read_int(p_args[0], -1)) : -1;
    self->trigger_weather_event(slot).to_variant().write_to(r_ret);
LL_END

LL_METHOD(pop_audio_events)
    self->pop_audio_events().to_variant().write_to(r_ret);
LL_END

LL_METHOD(check_aim_block)
    int lid = (p_argc > 0) ? static_cast<int>(gdmini::Variant::read_int(p_args[0], -1)) : -1;
    int ut = (p_argc > 1) ? static_cast<int>(gdmini::Variant::read_int(p_args[1], 1)) : 1;
    float ang = (p_argc > 2) ? static_cast<float>(gdmini::Variant::read_float(p_args[2], 0.0)) : 0.0f;
    float pwr = (p_argc > 3) ? static_cast<float>(gdmini::Variant::read_float(p_args[3], 0.5)) : 0.5f;
    self->check_aim_block(lid, ut, ang, pwr).to_variant().write_to(r_ret);
LL_END

LL_METHOD(preview_arc)
    int lid = (p_argc > 0) ? static_cast<int>(gdmini::Variant::read_int(p_args[0], -1)) : -1;
    int ut = (p_argc > 1) ? static_cast<int>(gdmini::Variant::read_int(p_args[1], 1)) : 1;
    float ang = (p_argc > 2) ? static_cast<float>(gdmini::Variant::read_float(p_args[2], 0.0)) : 0.0f;
    float pwr = (p_argc > 3) ? static_cast<float>(gdmini::Variant::read_float(p_args[3], 0.5)) : 0.5f;
    int steps = (p_argc > 4) ? static_cast<int>(gdmini::Variant::read_int(p_args[4], 32)) : 32;
    self->preview_arc(lid, ut, ang, pwr, steps).to_variant().write_to(r_ret);
LL_END

LL_METHOD(get_valid_launchers)
    int pid = (p_argc > 0) ? static_cast<int>(gdmini::Variant::read_int(p_args[0], 0)) : 0;
    self->get_valid_launchers(pid).to_variant().write_to(r_ret);
LL_END

LL_METHOD(can_launch_unit)
    int pid = (p_argc > 0) ? static_cast<int>(gdmini::Variant::read_int(p_args[0], 0)) : 0;
    int lid = (p_argc > 1) ? static_cast<int>(gdmini::Variant::read_int(p_args[1], -1)) : -1;
    int ut = (p_argc > 2) ? static_cast<int>(gdmini::Variant::read_int(p_args[2], 1)) : 1;
    self->can_launch_unit(pid, lid, ut).to_variant().write_to(r_ret);
LL_END

LL_METHOD(choose_bot_command)
    int pid = (p_argc > 0) ? static_cast<int>(gdmini::Variant::read_int(p_args[0], 0)) : 0;
    self->choose_bot_command(pid).to_variant().write_to(r_ret);
LL_END

LL_METHOD(get_terrain_height)
    float x = (p_argc > 0) ? static_cast<float>(gdmini::Variant::read_float(p_args[0], 0.0)) : 0.0f;
    float z = (p_argc > 1) ? static_cast<float>(gdmini::Variant::read_float(p_args[1], 0.0)) : 0.0f;
    gdmini::Variant::from_float(self->get_terrain_height(x, z)).write_to(r_ret);
LL_END

LL_METHOD(get_water_depth)
    float x = (p_argc > 0) ? static_cast<float>(gdmini::Variant::read_float(p_args[0], 0.0)) : 0.0f;
    float z = (p_argc > 1) ? static_cast<float>(gdmini::Variant::read_float(p_args[1], 0.0)) : 0.0f;
    gdmini::Variant::from_float(self->get_water_depth(x, z)).write_to(r_ret);
LL_END

LL_METHOD(get_pool_depth)
    float x = (p_argc > 0) ? static_cast<float>(gdmini::Variant::read_float(p_args[0], 0.0)) : 0.0f;
    float z = (p_argc > 1) ? static_cast<float>(gdmini::Variant::read_float(p_args[1], 0.0)) : 0.0f;
    gdmini::Variant::from_float(self->get_pool_depth(x, z)).write_to(r_ret);
LL_END

LL_METHOD(get_liquid_surface)
    float x = (p_argc > 0) ? static_cast<float>(gdmini::Variant::read_float(p_args[0], 0.0)) : 0.0f;
    float z = (p_argc > 1) ? static_cast<float>(gdmini::Variant::read_float(p_args[1], 0.0)) : 0.0f;
    gdmini::Variant::from_float(self->get_liquid_surface(x, z)).write_to(r_ret);
LL_END

LL_METHOD(get_visibility_at)
    int vid = (p_argc > 0) ? static_cast<int>(gdmini::Variant::read_int(p_args[0], 0)) : 0;
    float x = (p_argc > 1) ? static_cast<float>(gdmini::Variant::read_float(p_args[1], 0.0)) : 0.0f;
    float z = (p_argc > 2) ? static_cast<float>(gdmini::Variant::read_float(p_args[2], 0.0)) : 0.0f;
    gdmini::Variant::from_float(self->get_visibility_at(vid, x, z)).write_to(r_ret);
LL_END

LL_METHOD(get_world_size)
    gdmini::Variant::from_float(self->get_world_size()).write_to(r_ret);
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
    bind_method("LLSimBridge", "start_match", cb_start_match, NIL, "", {{"config", DICT}});
    bind_method("LLSimBridge", "step_sim", cb_step_sim, NIL, "", {{"dt", FLT}});
    bind_method("LLSimBridge", "execute_command", cb_execute_command, BOOL, "", {{"cmd", DICT}});
    bind_method("LLSimBridge", "compute_state_hash", cb_compute_state_hash, INT, "", {});

    bind_method("LLSimBridge", "get_height_fog_image", cb_get_height_fog_image, OBJ, "Image", {});
    bind_method("LLSimBridge", "get_liquid_image", cb_get_liquid_image, OBJ, "Image", {});
    bind_method("LLSimBridge", "is_terrain_dirty", cb_is_terrain_dirty, BOOL, "", {});
    bind_method("LLSimBridge", "clear_terrain_dirty", cb_clear_terrain_dirty, NIL, "", {});
    bind_method("LLSimBridge", "set_viewer_player", cb_set_viewer_player, NIL, "", {{"player_id", INT}});

    bind_method("LLSimBridge", "get_entities", cb_get_entities, ARR, "", {});
    bind_method("LLSimBridge", "get_projectiles", cb_get_projectiles, ARR, "", {});
    bind_method("LLSimBridge", "get_flare_zones", cb_get_flare_zones, ARR, "", {});
    bind_method("LLSimBridge", "get_burning_tethers", cb_get_burning_tethers, ARR, "", {});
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
}
