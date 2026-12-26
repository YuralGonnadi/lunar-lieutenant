#pragma once

#include "gdext_mini.h"
#include "../sim/GameState.h"
#include "../sim/BotAI.h"
#include <cstdint>
#include <string>

class LLSimBridge {
public:
    LLSimBridge();
    ~LLSimBridge() = default;

    static void register_class();

    // Core simulation API
    bool load_data(const std::string& dataDir);
    bool load_data_from_json(const std::string& factionsJson, const std::string& unitsJson);
    void start_match(gdmini::Dictionary& cfgDict);
    void step_sim(float dt);
    bool execute_command(gdmini::Dictionary& cmdDict);
    int64_t compute_state_hash() const;
    int64_t get_state_version() const;
    void set_auto_timeout_enabled(bool enabled);
    bool set_player_kind(int playerId, int kind);
    gdmini::Array get_replay_commands() const;

    // Terrain & liquid image API
    gdmini::Variant get_height_fog_image() const;
    gdmini::Variant get_liquid_image() const;
    bool is_terrain_dirty() const;
    bool is_liquid_dirty() const;
    void clear_terrain_dirty();
    void set_viewer_player(int playerId);

    // State getters
    const gdmini::Array& get_entities() const;
    const gdmini::Array& get_projectiles() const;
    gdmini::Array get_flare_zones() const;
    gdmini::Array get_burning_tethers() const;
    gdmini::Array get_extra_tether_links() const;
    gdmini::Array get_explosions() const;
    gdmini::Array get_beams() const;
    const gdmini::Array& get_players() const;
    const gdmini::Dictionary& get_match_state() const;
    gdmini::Array get_unit_defs() const;
    gdmini::Array get_factions() const;
    gdmini::Array get_biomes() const;
    gdmini::Array get_player_colors() const;
    gdmini::Array get_vents() const;
    gdmini::Array get_biome_weather_pool(int biomeId) const;
    gdmini::Dictionary trigger_weather_event(int slotIdx = -1);
    gdmini::Array pop_audio_events();

    // Gameplay queries
    const gdmini::Dictionary& check_aim_block(int launcherId, int unitType, float angleRad, float power01) const;
    gdmini::Array preview_arc(int launcherId, int unitType, float angleRad, float power01, int steps) const;
    gdmini::Array get_valid_launchers(int playerId) const;
    gdmini::Dictionary can_launch_unit(int playerId, int launcherId, int unitType) const;
    gdmini::Dictionary choose_bot_command(int playerId) const;

    float get_terrain_height(float x, float z) const;
    float get_water_depth(float x, float z) const;
    float get_pool_depth(float x, float z) const;
    float get_liquid_surface(float x, float z) const;
    float get_visibility_at(int viewerPlayerId, float x, float z) const;
    float get_world_size() const;

    // Interactive Map Editor / Terraformer API
    void editor_reset_flat(int biomeId, float worldSize, const std::string& mapName);
    void editor_sculpt(float x, float z, float radius, float deltaH);
    void editor_sculpt_profile(float x, float z, float radius, float deltaH, int profile);
    void editor_flatten(float x, float z, float radius, float targetH, float strength);
    void editor_smooth(float x, float z, float radius, float strength);
    void editor_paint_water(float x, float z, float radius, float deltaDepth);
    void editor_settle_water(int subSteps);
    bool editor_step_water(float dt);
    void editor_add_vent(float x, float z, float radius, bool geothermal);
    void editor_remove_vent(float x, float z, float radius);
    void editor_set_spawn(int slotIdx, float x, float z);
    void editor_auto_space_spawns(int count);
    gdmini::Array editor_get_spawns() const;
    void editor_set_meta(const std::string& mapName, int biomeId);
    bool editor_save_map(const std::string& absPath) const;
    bool editor_load_map(const std::string& absPath);
    gdmini::Dictionary editor_capture_snapshot() const;
    bool editor_restore_snapshot(gdmini::Dictionary& snap);
    gdmini::Dictionary editor_raycast(float ox, float oy, float oz, float dx, float dy, float dz) const;
    gdmini::Array editor_sample_ring(float cx, float cz, float radius, int segs) const;
    bool is_buildable_at(float x, float z) const;

private:
    int resolve_viewer_id() const;
    void invalidate_snapshot_caches() const;
    uint64_t compute_match_state_meta_sig(int viewerId) const;

    ll::GameState gs_;
    bool dataLoaded_ = false;
    bool terrainDirty_ = true;
    bool liquidDirty_ = true;
    uint64_t lastLiquidTerrainVer_ = 0;
    int viewerPlayerId_ = -1;

    // Cached terrain FNV-1a hash & full state hash (invalidated on terrainVersion/stateVersion change)
    mutable uint64_t cachedTerrainHashVer_ = 0;
    mutable uint64_t cachedTerrainHash_ = 0;
    mutable bool cachedFullHashValid_ = false;
    mutable uint64_t cachedFullHashStateVer_ = 0;
    mutable uint64_t cachedFullHashTerrainVer_ = 0;
    mutable int64_t cachedFullHash_ = 0;

    // Per-instance cached marshalled Godot snapshots (O(1) refcount copy when sim stateVersion matches)
    mutable bool cachedMatchStateValid_ = false;
    mutable uint64_t cachedMatchStateMetaSig_ = 0;
    mutable uint64_t cachedMatchStateVer_ = 0;
    mutable uint32_t cachedMatchStateClockBits_ = 0;
    mutable gdmini::Dictionary cachedMatchState_{};

    mutable bool cachedEntitiesValid_ = false;
    mutable uint64_t cachedEntitiesVer_ = 0;
    mutable gdmini::Array cachedEntities_{};

    mutable bool cachedProjectilesValid_ = false;
    mutable uint64_t cachedProjectilesVer_ = 0;
    mutable gdmini::Array cachedProjectiles_{};

    mutable bool cachedPlayersValid_ = false;
    mutable uint64_t cachedPlayersVer_ = 0;
    mutable gdmini::Array cachedPlayers_{};

    // Cached last check_aim_block result for stationary aiming
    struct AimBlockCache {
        bool valid = false;
        uint64_t stateVersion = 0;
        int launcherId = -1;
        int unitType = -1;
        float angleRad = 0.0f;
        float power01 = 0.0f;
        gdmini::Dictionary dict{};
    };
    mutable AimBlockCache aimCache_{};
};
