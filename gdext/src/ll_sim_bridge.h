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
    void start_match(gdmini::Dictionary& cfgDict);
    void step_sim(float dt);
    bool execute_command(gdmini::Dictionary& cmdDict);
    int64_t compute_state_hash() const;

    // Terrain & liquid image API
    gdmini::Variant get_height_fog_image() const;
    gdmini::Variant get_liquid_image() const;
    bool is_terrain_dirty() const;
    void clear_terrain_dirty();
    void set_viewer_player(int playerId);

    // State getters
    gdmini::Array get_entities() const;
    gdmini::Array get_projectiles() const;
    gdmini::Array get_flare_zones() const;
    gdmini::Array get_burning_tethers() const;
    gdmini::Array get_explosions() const;
    gdmini::Array get_beams() const;
    gdmini::Array get_players() const;
    gdmini::Dictionary get_match_state() const;
    gdmini::Array get_unit_defs() const;
    gdmini::Array get_factions() const;
    gdmini::Array get_biomes() const;
    gdmini::Array get_player_colors() const;
    gdmini::Array get_vents() const;
    gdmini::Array get_biome_weather_pool(int biomeId) const;
    gdmini::Dictionary trigger_weather_event(int slotIdx = -1);
    gdmini::Array pop_audio_events();

    // Gameplay queries
    gdmini::Dictionary check_aim_block(int launcherId, int unitType, float angleRad, float power01) const;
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

private:
    int resolve_viewer_id() const;

    ll::GameState gs_;
    bool dataLoaded_ = false;
    bool terrainDirty_ = true;
    int viewerPlayerId_ = -1;
};
