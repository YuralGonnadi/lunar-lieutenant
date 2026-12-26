#pragma once

#include "../core/Math.h"
#include <array>
#include <string>
#include <vector>

namespace ll {

struct HeliumVent {
    Vec2 pos;
    float radius = 2.6f;
    float richness = 1.0f;
};

class Terrain {
public:
    static constexpr int GRID = 128;
    static constexpr float WATER_LEVEL = -1.15f;

    float worldSize = 96.0f;
    int biomeId = 0;
    int mapType = 0;
    uint32_t seed = 202607;
    std::string mapName = "KEPLER BASIN";

    // Seamless 128x128 wrapped height, blast scorch & finite liquid depth arrays
    std::array<float, GRID * GRID> heights{};
    std::array<float, GRID * GRID> baseHeights{};
    std::array<float, GRID * GRID> scorch{};
    std::array<float, GRID * GRID> waterDepth{};
    std::array<float, GRID * GRID> baseWaterDepth{};
    std::array<float, GRID * GRID> poolDepth{};
    std::array<float, GRID * GRID> basePoolDepth{};
    std::array<float, GRID * GRID> waterSpeed_{};
    bool waterDirty = true;
    float waterFlowTimer = 0.0f;
    float maxSurfaceHeight = 12.0f;
    uint64_t terrainVersion = 1;
    std::vector<HeliumVent> vents;
    std::vector<Vec2> spawnPoints;

    static constexpr int TILE_SIZE = 8;
    static constexpr int TILE_GRID = GRID / TILE_SIZE; // 16

    // Reusable scratch & active-tile state for zero-alloc localized water flow
    std::array<float, GRID * GRID> flowDelta_{};
    std::array<float, GRID * GRID> flowSurf_{};
    std::array<uint8_t, TILE_GRID * TILE_GRID> waterTileActive_{};
    std::array<uint8_t, TILE_GRID * TILE_GRID> poolTileActive_{};
    std::array<uint8_t, TILE_GRID * TILE_GRID> nextTileActive_{};
    std::array<uint8_t, TILE_GRID * TILE_GRID> touchedTileMask_{};
    bool waterAnyActive_ = false;
    bool poolAnyActive_ = false;

    void markAllFlowTilesActive();
    void markFlowTilesRadius(float cx, float cz, float radius);
    void recomputeMaxSurfaceHeight();

    void generate(uint32_t newSeed, int biome, float sizeWorld = 96.0f, const std::string& name = "", int mapArchetype = 0, bool geothermalVents = false);
    void resetDamage();

    float cellSize() const { return worldSize / static_cast<float>(GRID); }
    int wrapIdx(int i) const {
        return i & (GRID - 1);
    }

    float heightGrid(int ix, int iz) const { return heights[wrapIdx(iz) * GRID + wrapIdx(ix)]; }
    float scorchGrid(int ix, int iz) const { return scorch[wrapIdx(iz) * GRID + wrapIdx(ix)]; }
    float waterDepthGrid(int ix, int iz) const { return waterDepth[wrapIdx(iz) * GRID + wrapIdx(ix)]; }
    float poolDepthGrid(int ix, int iz) const { return poolDepth[wrapIdx(iz) * GRID + wrapIdx(ix)]; }

    float heightAt(float x, float z) const;
    float scorchAt(float x, float z) const;
    float waterDepthAt(float x, float z) const;
    float poolDepthAt(float x, float z) const;
    float liquidSurfaceAt(float x, float z) const;
    Vec3 normalAt(float x, float z) const;
    bool isFlatEnough(float x, float z, float maxSlope = 0.65f) const;
    bool isUnderwater(float x, float z) const { return waterDepthAt(x, z) > 0.16f; }
    bool isInEnergyPool(float x, float z) const { return poolDepthAt(x, z) > 0.12f; }

    // Returns true if waterDepth moved during this call
    bool stepWaterFlow(float dt, int subSteps = 6);
    void levelWaterBasins();
    void triggerWaterWave(float cx, float cz, float radius, float strength);
    void deformCrater(float cx, float cz, float radius, float depth);
    void raisePlateau(float cx, float cz, float radius, float deltaH);

    // Interactive Map Editor / Terraformer sculpting API
    void editorSculpt(float cx, float cz, float radius, float deltaH, int profile = 0);
    void editorFlatten(float cx, float cz, float radius, float targetH, float strength);
    void editorSmooth(float cx, float cz, float radius, float strength);
    void editorPaintWater(float cx, float cz, float radius, float deltaDepth);
    void editorSettleWater(int subSteps = 28);
    bool editorStepWater(float dt);
    void editorAddVent(float cx, float cz, float radius, bool geothermal);
    void editorRemoveVent(float cx, float cz, float radius);
    void editorSetSpawn(int slotIdx, float cx, float cz);
    void editorAutoSpaceSpawns(int count);
    void editorResetFlat(int biome, float sizeWorld, const std::string& name);

    // Nearest helium vent within range (returns -1 if none)
    int nearestVent(Vec2 p, float maxDist) const;

    bool saveMap(const std::string& path) const;
    bool loadMap(const std::string& path);
};

} // namespace ll
