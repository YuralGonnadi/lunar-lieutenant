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
    bool waterDirty = true;
    float waterFlowTimer = 0.0f;
    std::vector<HeliumVent> vents;
    std::vector<Vec2> spawnPoints;

    void generate(uint32_t newSeed, int biome, float sizeWorld = 96.0f, const std::string& name = "", int mapArchetype = 0, bool geothermalVents = false);
    void resetDamage();

    float cellSize() const { return worldSize / static_cast<float>(GRID); }
    int wrapIdx(int i) const {
        int r = i % GRID;
        return r < 0 ? r + GRID : r;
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

    void stepWaterFlow(float dt, int subSteps = 6);
    void triggerWaterWave(float cx, float cz, float radius, float strength);
    void deformCrater(float cx, float cz, float radius, float depth);
    void raisePlateau(float cx, float cz, float radius, float deltaH);

    // Nearest helium vent within range (returns -1 if none)
    int nearestVent(Vec2 p, float maxDist) const;

    bool saveMap(const std::string& path) const;
    bool loadMap(const std::string& path);
};

} // namespace ll
