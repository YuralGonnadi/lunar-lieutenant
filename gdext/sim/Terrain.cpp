#include "Terrain.h"
#include "../core/JsonMini.h"
#include <algorithm>
#include <cmath>

namespace ll {

static float hash2D(int x, int z, uint32_t seed) {
    uint32_t h = static_cast<uint32_t>(x) * 374761393u + static_cast<uint32_t>(z) * 668265263u + seed * 1442695041u;
    h = (h ^ (h >> 13)) * 1274126177u;
    h ^= (h >> 16);
    return static_cast<float>(h & 0xFFFFu) / 65535.0f;
}

// Seamless periodic value noise on a period-P torus
static float periodicNoise(float u, float v, int period, uint32_t seed) {
    float fx = u * period;
    float fy = v * period;
    int x0 = static_cast<int>(std::floor(fx));
    int y0 = static_cast<int>(std::floor(fy));
    float tx = fx - x0;
    float ty = fy - y0;
    tx = tx * tx * (3.0f - 2.0f * tx);
    ty = ty * ty * (3.0f - 2.0f * ty);

    auto modP = [period](int k) {
        int r = k % period;
        return r < 0 ? r + period : r;
    };
    int ix0 = modP(x0), ix1 = modP(x0 + 1);
    int iy0 = modP(y0), iy1 = modP(y0 + 1);

    float a = hash2D(ix0, iy0, seed);
    float b = hash2D(ix1, iy0, seed);
    float c = hash2D(ix0, iy1, seed);
    float d = hash2D(ix1, iy1, seed);
    return lerpf(lerpf(a, b, tx), lerpf(c, d, tx), ty);
}

void Terrain::generate(uint32_t newSeed, int biome, float sizeWorld, const std::string& name, int mapArchetype) {
    seed = newSeed;
    biomeId = clampi(biome, 0, 5);
    mapType = clampi(mapArchetype, 0, 4);
    worldSize = sizeWorld;
    if (!name.empty()) mapName = name;

    XorShift64 rng(seed ^ 0xA5A5F00DULL);
    heights.fill(0.0f);
    scorch.fill(0.0f);
    waterDepth.fill(0.0f);
    poolDepth.fill(0.0f);
    vents.clear();
    spawnPoints.clear();

    // Multi-octave periodic lunar relief tailored by map archetype (0=Basins, 1=Archipelago, 2=Canyon, 3=Caldera, 4=Mesas)
    for (int iz = 0; iz < GRID; ++iz) {
        float v = static_cast<float>(iz) / GRID;
        float wz = (static_cast<float>(iz) + 0.5f) * cellSize();
        for (int ix = 0; ix < GRID; ++ix) {
            float u = static_cast<float>(ix) / GRID;
            float wx = (static_cast<float>(ix) + 0.5f) * cellSize();
            float n1 = periodicNoise(u, v, 3, seed + 11) * 2.0f - 1.0f;
            float n2 = periodicNoise(u, v, 6, seed + 29) * 2.0f - 1.0f;
            float n3 = periodicNoise(u, v, 12, seed + 53) * 2.0f - 1.0f;
            float n4 = periodicNoise(u, v, 24, seed + 97) * 2.0f - 1.0f;
            float ridge = 1.0f - std::abs(periodicNoise(u, v, 4, seed + 131) * 2.0f - 1.0f);
            float h = n1 * 2.35f + n2 * 1.25f + n3 * 0.48f + n4 * 0.16f + (ridge * ridge - 0.42f) * 1.95f - 0.18f;

            if (mapType == 1) {
                // ARCHIPELAGO: deep crater seas with raised dry islands
                float isl = periodicNoise(u, v, 4, seed + 211);
                float islandLift = smoothstep(0.42f, 0.74f, isl) * 3.15f;
                h = -1.65f + islandLift + n2 * 0.55f + n3 * 0.25f + n4 * 0.10f;
            } else if (mapType == 2) {
                // CANYON: twin deep winding canyon rifts cutting across high plateaus
                float warp = n1 * 0.08f + n2 * 0.03f;
                float c1 = std::abs(std::sin((u + warp) * TAU));
                float c2 = std::abs(std::sin((v - warp * 0.8f) * PI));
                float gorge = smoothstep(0.28f, 0.04f, std::min(c1, c2 + 0.18f));
                h = 1.35f + n2 * 0.65f + n3 * 0.28f - gorge * 3.55f;
            } else if (mapType == 3) {
                // CALDERA: dramatic central volcanic ring ridge enclosing a deep crater lake
                float dx = wrapDelta(worldSize * 0.5f, wx, worldSize);
                float dz = wrapDelta(worldSize * 0.5f, wz, worldSize);
                float rNorm = std::sqrt(dx * dx + dz * dz) / (worldSize * 0.5f);
                float ringPeak = std::exp(-((rNorm - 0.52f) * (rNorm - 0.52f)) / 0.022f) * 3.25f;
                float innerPit = smoothstep(0.42f, 0.14f, rNorm) * -2.35f;
                h = 0.15f + ringPeak + innerPit + n2 * 0.65f + n3 * 0.28f + n4 * 0.12f;
            } else if (mapType == 4) {
                // MESAS: flat-topped stepped mesa plateaus & narrow sunken channels
                float raw = n1 * 2.5f + n2 * 1.0f + n3 * 0.35f;
                float mesa = std::round(raw * 1.15f) / 1.15f;
                h = lerpf(raw, mesa, 0.78f) * 0.92f + n4 * 0.08f;
            } else {
                // BASINS (default)
                float stepped = std::round(h * 1.3f) / 1.3f;
                h = lerpf(h, stepped, 0.22f) * 0.86f;
            }
            // Authentic planetary geological sculpting per Solar-System body (100% periodic on torus!)
            if (biomeId == 0) {
                // LUNA: smooth dark basaltic mare plains contrasted with crisp terraced highlands
                if (h < -0.35f && h > WATER_LEVEL - 0.15f) {
                    h = lerpf(h, -0.58f, 0.34f);
                }
            } else if (biomeId == 1) {
                // MARS: stepped sedimentary mesa strata + windblown longitudinal dust dunes & canyon cuts
                float strata = std::round(h * 1.45f) / 1.45f;
                float dune = std::sin((u * 7.0f + v * 2.0f + n2 * 0.28f) * TAU) * 0.22f * smoothstep(0.95f, 0.15f, std::abs(h));
                float rille = smoothstep(0.11f, 0.015f, std::abs(std::sin((u * 2.0f - v + n1 * 0.16f) * PI))) * -0.55f;
                h = lerpf(h, strata, 0.42f) + dune + rille;
            } else if (biomeId == 2) {
                // EUROPA: flatter glacial ice crust sliced by double-walled tectonic pressure ridges (lineae)
                h = (h < WATER_LEVEL) ? lerpf(h, WATER_LEVEL - 0.65f, 0.20f) : (h * 0.68f);
                float l1 = std::abs(std::sin((u * 2.0f + v * 1.0f + n1 * 0.08f) * PI));
                float l2 = std::abs(std::sin((u * 1.0f - v * 2.0f + n2 * 0.06f) * PI));
                float l3 = std::abs(std::sin((u * 3.0f + v * 2.0f - n1 * 0.05f) * PI));
                auto doubleRidge = [](float dist) {
                    float trough = smoothstep(0.055f, 0.0f, dist) * -0.42f;
                    float twin = std::exp(-((dist - 0.075f) * (dist - 0.075f)) / 0.0014f) * 0.38f;
                    return trough + twin;
                };
                h += doubleRidge(l1) + doubleRidge(l2) * 0.85f + doubleRidge(l3) * 0.55f;
            } else if (biomeId == 3) {
                // TITAN: sweeping parallel hydrocarbon dune waves + smooth eroded cryo-valleys
                float duneWave = std::sin((u * 6.0f - v * 2.0f + n1 * 0.32f) * TAU) * 0.30f;
                float secondary = std::sin((u * 12.0f - v * 4.0f + n2 * 0.20f) * TAU) * 0.09f;
                h = h * 0.86f + (duneWave + secondary) * smoothstep(-1.4f, 0.4f, h);
            } else if (biomeId == 4) {
                // TRITON: dimpled cantaloupe cryo-volcanic mounds + smooth frozen nitrogen basins
                float cellX = std::abs(std::sin((u * 5.0f + n2 * 0.22f) * TAU));
                float cellZ = std::abs(std::sin((v * 5.0f + n3 * 0.18f) * TAU));
                float cantaloupe = (cellX * cellZ - 0.36f) * 0.72f;
                float basinSmooth = smoothstep(-0.25f, -1.05f, h);
                h = lerpf(h + cantaloupe, lerpf(h, -0.85f, 0.35f), basinSmooth);
            } else if (biomeId == 5) {
                // MIRANDA: dramatic angular chevron fault-scarps & concentric grooved coronae steps
                float triV = std::abs(std::fmod(v * 2.0f + 0.5f, 2.0f) - 1.0f);
                float chev = std::sin((u * 2.0f + triV * 1.5f) * TAU);
                float scarp = std::round(chev * 2.5f) / 2.5f * 0.62f;
                float cdx = wrapDelta(worldSize * 0.34f, wx, worldSize);
                float cdz = wrapDelta(worldSize * 0.62f, wz, worldSize);
                float cr = std::sqrt(cdx * cdx + cdz * cdz) / (worldSize * 0.32f);
                float corona = smoothstep(1.15f, 0.20f, cr) * std::sin(cr * 6.0f * TAU) * 0.28f;
                h = h * 0.84f + scarp + corona;
            }
            heights[iz * GRID + ix] = h;
        }
    }

    // Stamp macro natural craters & water-bearing impact basins across the wrapped surface
    float mapScale = clampf(worldSize / 96.0f, 0.72f, 2.0f);
    int numCraters = (biomeId == 0) ? 22 : ((biomeId == 2) ? 10 : 16);
    for (int c = 0; c < numCraters; ++c) {
        float cx = rng.range(0.0f, worldSize);
        float cz = rng.range(0.0f, worldSize);
        bool extraLuna = (biomeId == 0 && c >= 16);
        float rad = (c < 4) ? rng.range(8.5f, 13.0f) * mapScale
                            : (extraLuna ? rng.range(4.2f, 7.8f) * mapScale : rng.range(3.2f, 7.2f) * mapScale);
        float depth = (c < 4) ? rng.range(2.0f, 2.95f)
                              : (extraLuna ? rng.range(0.90f, 1.55f) : rng.range(0.65f, 1.55f));
        float rimMul = extraLuna ? 0.44f : 0.34f;
        for (int iz = 0; iz < GRID; ++iz) {
            float wz = (static_cast<float>(iz) + 0.5f) * cellSize();
            float dz = wrapDelta(cz, wz, worldSize);
            if (std::abs(dz) > rad * 1.45f) continue;
            for (int ix = 0; ix < GRID; ++ix) {
                float wx = (static_cast<float>(ix) + 0.5f) * cellSize();
                float dx = wrapDelta(cx, wx, worldSize);
                float d = std::sqrt(dx * dx + dz * dz) / rad;
                if (d < 1.38f) {
                    float bowl = (d < 1.0f) ? -depth * (1.0f - d * d) : 0.0f;
                    float rim = depth * rimMul * std::exp(-((d - 1.0f) * (d - 1.0f)) / 0.032f);
                    heights[iz * GRID + ix] += bowl + rim;
                }
            }
        }
    }

    // Stamp flat-topped tactical mountains / plateaus so high ground with buildable space spawns regularly
    XorShift64 mtnRng(seed ^ 0x4D544E53ULL);
    int numMountains = (worldSize < 120.0f) ? 4 : 6;
    for (int m = 0; m < numMountains; ++m) {
        float mx = mtnRng.range(0.0f, worldSize);
        float mz = mtnRng.range(0.0f, worldSize);
        float flatR = mtnRng.range(4.2f, 6.8f) * mapScale;
        float skirtR = flatR + mtnRng.range(4.5f, 7.5f) * mapScale;
        float topH = clampf(heightAt(mx, mz), -0.2f, 1.4f) + mtnRng.range(2.2f, 3.6f);
        for (int iz = 0; iz < GRID; ++iz) {
            float wz = (static_cast<float>(iz) + 0.5f) * cellSize();
            float dz = wrapDelta(mz, wz, worldSize);
            if (std::abs(dz) > skirtR) continue;
            for (int ix = 0; ix < GRID; ++ix) {
                float wx = (static_cast<float>(ix) + 0.5f) * cellSize();
                float dx = wrapDelta(mx, wx, worldSize);
                float d = std::sqrt(dx * dx + dz * dz);
                if (d < skirtR) {
                    float t = (d <= flatR) ? 1.0f : smoothstep(skirtR, flatR, d);
                    float curH = heights[iz * GRID + ix];
                    heights[iz * GRID + ix] = std::max(curH, lerpf(curH, topH, t));
                }
            }
        }
    }

    // Generate 4 truly randomized toroidal spawn positions with fair minimum spacing (>= 0.34 * worldSize)
    spawnPoints.clear();
    float minSpawnSpacing = worldSize * 0.34f;
    for (int s = 0; s < 4; ++s) {
        Vec2 chosen{rng.range(0.0f, worldSize), rng.range(0.0f, worldSize)};
        bool found = false;
        for (int attempt = 0; attempt < 320; ++attempt) {
            Vec2 cand{rng.range(0.0f, worldSize), rng.range(0.0f, worldSize)};
            float reqSpacing = (attempt < 200) ? minSpawnSpacing : (worldSize * 0.26f);
            if (attempt < 140 && heightAt(cand.x, cand.y) < WATER_LEVEL - 0.30f) continue;
            bool ok = true;
            for (const auto& prev : spawnPoints) {
                if (wrapDist2D(cand, prev, worldSize) < reqSpacing) { ok = false; break; }
            }
            if (ok) { chosen = cand; found = true; break; }
        }
        (void)found;
        spawnPoints.push_back(chosen);
    }
    for (auto& sp : spawnPoints) {
        float padH = clampf(heightAt(sp.x, sp.y), WATER_LEVEL + 0.75f, 1.8f);
        float padR = 7.2f;
        for (int iz = 0; iz < GRID; ++iz) {
            float wz = (static_cast<float>(iz) + 0.5f) * cellSize();
            float dz = wrapDelta(sp.y, wz, worldSize);
            if (std::abs(dz) > padR) continue;
            for (int ix = 0; ix < GRID; ++ix) {
                float wx = (static_cast<float>(ix) + 0.5f) * cellSize();
                float dx = wrapDelta(sp.x, wx, worldSize);
                float d = std::sqrt(dx * dx + dz * dz);
                if (d < padR) {
                    float t = smoothstep(padR, 3.2f, d);
                    heights[iz * GRID + ix] = lerpf(heights[iz * GRID + ix], padH, t * 0.96f);
                }
            }
        }
    }

    // Place well-spaced Geothermal Energy Pools as a SEPARATE liquid element (poolDepth, NOT waterDepth)
    // Each pool has a dry rim collar safely above WATER_LEVEL + 0.55f so blue lakes never flood into pools.
    std::array<uint8_t, GRID * GRID> inPoolMask{};
    float minSpawnDist = std::max(13.8f, 14.2f * mapScale);
    float minVentDist = std::max(13.5f, 15.0f * mapScale);
    int targetVents = (worldSize < 82.0f) ? 9 : 12;
    int attempts = 0;
    while (static_cast<int>(vents.size()) < targetVents && attempts++ < 600) {
        Vec2 cand{rng.range(0.0f, worldSize), rng.range(0.0f, worldSize)};
        if (attempts < 280 && heightAt(cand.x, cand.y) < WATER_LEVEL - 0.15f) continue;
        bool ok = true;
        for (const auto& sp : spawnPoints) {
            if (wrapDist2D(cand, sp, worldSize) < minSpawnDist) { ok = false; break; }
        }
        for (const auto& v : vents) {
            if (wrapDist2D(cand, v.pos, worldSize) < minVentDist) { ok = false; break; }
        }
        if (ok) {
            // Dry rim collar safely above WATER_LEVEL + 0.55f, dipping -0.95f below the rim into a broad Energy Pool basin.
            float rimH = clampf(heightAt(cand.x, cand.y), WATER_LEVEL + 0.62f, 1.10f);
            float basinFloorH = rimH - 0.95f;
            float poolSurfH = rimH - 0.18f;
            float outerR = 6.5f;
            float collarOuterR = 5.0f;
            float basinR = 3.2f;
            float flatFloorR = 2.2f;
            for (int iz = 0; iz < GRID; ++iz) {
                float wz = (static_cast<float>(iz) + 0.5f) * cellSize();
                float dz = wrapDelta(cand.y, wz, worldSize);
                if (std::abs(dz) > outerR) continue;
                for (int ix = 0; ix < GRID; ++ix) {
                    float wx = (static_cast<float>(ix) + 0.5f) * cellSize();
                    float dx = wrapDelta(cand.x, wx, worldSize);
                    float d = std::sqrt(dx * dx + dz * dz);
                    if (d < outerR) {
                        int idx = iz * GRID + ix;
                        float tOuter = smoothstep(outerR, collarOuterR, d);
                        float targetH = rimH;
                        if (d < flatFloorR) {
                            targetH = basinFloorH;
                        } else if (d < basinR) {
                            float wallT = smoothstep(flatFloorR, basinR, d);
                            targetH = lerpf(basinFloorH, rimH, wallT);
                        }
                        heights[idx] = lerpf(heights[idx], targetH, tOuter);
                        if (d < basinR + 0.6f) {
                            inPoolMask[idx] = 1;
                            waterDepth[idx] = 0.0f;
                            poolDepth[idx] = std::max(0.0f, poolSurfH - heights[idx]);
                        }
                    }
                }
            }
            vents.push_back({cand, 3.0f, 1.0f});
        }
    }

    // Fill natural finite-volume blue lakes everywhere below WATER_LEVEL outside Energy Pool basins
    for (int i = 0; i < GRID * GRID; ++i) {
        if (inPoolMask[i]) {
            waterDepth[i] = 0.0f;
        } else if (heights[i] < WATER_LEVEL) {
            waterDepth[i] = WATER_LEVEL - heights[i];
        } else {
            waterDepth[i] = 0.0f;
        }
    }

    baseHeights = heights;
    baseWaterDepth = waterDepth;
    basePoolDepth = poolDepth;
    waterDirty = true;
    waterFlowTimer = 0.0f;
}

void Terrain::resetDamage() {
    heights = baseHeights;
    waterDepth = baseWaterDepth;
    poolDepth = basePoolDepth;
    scorch.fill(0.0f);
    waterDirty = true;
    waterFlowTimer = 0.0f;
}

float Terrain::heightAt(float x, float z) const {
    float wx = wrapCoord(x, worldSize);
    float wz = wrapCoord(z, worldSize);
    float gx = wx / cellSize() - 0.5f;
    float gz = wz / cellSize() - 0.5f;
    int ix = static_cast<int>(std::floor(gx));
    int iz = static_cast<int>(std::floor(gz));
    float tx = gx - ix;
    float tz = gz - iz;
    float h00 = heightGrid(ix, iz);
    float h10 = heightGrid(ix + 1, iz);
    float h01 = heightGrid(ix, iz + 1);
    float h11 = heightGrid(ix + 1, iz + 1);
    return lerpf(lerpf(h00, h10, tx), lerpf(h01, h11, tx), tz);
}

float Terrain::scorchAt(float x, float z) const {
    float wx = wrapCoord(x, worldSize);
    float wz = wrapCoord(z, worldSize);
    float gx = wx / cellSize() - 0.5f;
    float gz = wz / cellSize() - 0.5f;
    int ix = static_cast<int>(std::floor(gx));
    int iz = static_cast<int>(std::floor(gz));
    float tx = gx - ix;
    float tz = gz - iz;
    return lerpf(lerpf(scorchGrid(ix, iz), scorchGrid(ix + 1, iz), tx),
                 lerpf(scorchGrid(ix, iz + 1), scorchGrid(ix + 1, iz + 1), tx), tz);
}

float Terrain::waterDepthAt(float x, float z) const {
    float wx = wrapCoord(x, worldSize);
    float wz = wrapCoord(z, worldSize);
    float gx = wx / cellSize() - 0.5f;
    float gz = wz / cellSize() - 0.5f;
    int ix = static_cast<int>(std::floor(gx));
    int iz = static_cast<int>(std::floor(gz));
    float tx = gx - ix;
    float tz = gz - iz;
    return lerpf(lerpf(waterDepthGrid(ix, iz), waterDepthGrid(ix + 1, iz), tx),
                 lerpf(waterDepthGrid(ix, iz + 1), waterDepthGrid(ix + 1, iz + 1), tx), tz);
}

float Terrain::poolDepthAt(float x, float z) const {
    float wx = wrapCoord(x, worldSize);
    float wz = wrapCoord(z, worldSize);
    float gx = wx / cellSize() - 0.5f;
    float gz = wz / cellSize() - 0.5f;
    int ix = static_cast<int>(std::floor(gx));
    int iz = static_cast<int>(std::floor(gz));
    float tx = gx - ix;
    float tz = gz - iz;
    return lerpf(lerpf(poolDepthGrid(ix, iz), poolDepthGrid(ix + 1, iz), tx),
                 lerpf(poolDepthGrid(ix, iz + 1), poolDepthGrid(ix + 1, iz + 1), tx), tz);
}

float Terrain::liquidSurfaceAt(float x, float z) const {
    return heightAt(x, z) + std::max(waterDepthAt(x, z), poolDepthAt(x, z));
}

void Terrain::stepWaterFlow(float dt, int subSteps) {
    if (subSteps <= 0) return;
    static constexpr int DX[8] = {1, -1, 0, 0, 1, -1, 1, -1};
    static constexpr int DZ[8] = {0, 0, 1, -1, 1, 1, -1, -1};
    static constexpr float WT[8] = {1.0f, 1.0f, 1.0f, 1.0f, 0.5f, 0.5f, 0.5f, 0.5f};
    constexpr float INV_WT_SUM = 1.0f / 6.0f;

    std::vector<float> delta(GRID * GRID, 0.0f);
    float baseRate = clampf(dt * 14.0f, 0.20f, 0.55f);
    bool moved = false;

    auto stepLayer = [&](std::array<float, GRID * GRID>& liq, float rate) {
        for (int step = 0; step < subSteps; ++step) {
            std::fill(delta.begin(), delta.end(), 0.0f);
            bool stepMoved = false;
            for (int iz = 0; iz < GRID; ++iz) {
                int row = iz * GRID;
                for (int ix = 0; ix < GRID; ++ix) {
                    int i = row + ix;
                    float wi = liq[i];
                    if (wi <= 1e-5f) continue;
                    float surfI = heights[i] + wi;
                    float outFlow[8];
                    float totalOut = 0.0f;
                    for (int n = 0; n < 8; ++n) {
                        int jx = (ix + DX[n]) & (GRID - 1);
                        int jz = (iz + DZ[n]) & (GRID - 1);
                        int j = jz * GRID + jx;
                        float diff = surfI - (heights[j] + liq[j]);
                        if (diff > 1e-4f) {
                            float f = diff * WT[n] * INV_WT_SUM * rate;
                            outFlow[n] = f;
                            totalOut += f;
                        } else {
                            outFlow[n] = 0.0f;
                        }
                    }
                    if (totalOut > 1e-6f) {
                        float maxAllowed = wi * 0.92f;
                        float scale = (totalOut > maxAllowed) ? (maxAllowed / totalOut) : 1.0f;
                        float actualOut = 0.0f;
                        for (int n = 0; n < 8; ++n) {
                            if (outFlow[n] > 0.0f) {
                                float mv = outFlow[n] * scale;
                                int jx = (ix + DX[n]) & (GRID - 1);
                                int jz = (iz + DZ[n]) & (GRID - 1);
                                delta[jz * GRID + jx] += mv;
                                actualOut += mv;
                            }
                        }
                        delta[i] -= actualOut;
                        if (actualOut > 1e-5f) stepMoved = true;
                    }
                }
            }
            if (!stepMoved) break;
            moved = true;
            for (int i = 0; i < GRID * GRID; ++i) {
                liq[i] = std::max(0.0f, liq[i] + delta[i]);
            }
        }
    };

    stepLayer(waterDepth, baseRate);
    stepLayer(poolDepth, baseRate * 0.80f);
    if (moved) waterDirty = true;
}

void Terrain::triggerWaterWave(float cx, float cz, float radius, float strength) {
    float cs = cellSize();
    int cellR = static_cast<int>(std::ceil(radius / cs));
    float wcx = wrapCoord(cx, worldSize);
    float wcz = wrapCoord(cz, worldSize);
    int baseX = static_cast<int>(wcx / cs);
    int baseZ = static_cast<int>(wcz / cs);

    std::vector<float> delta(GRID * GRID, 0.0f);
    bool displacedAny = false;

    for (int dzIdx = -cellR; dzIdx <= cellR; ++dzIdx) {
        int iz = wrapIdx(baseZ + dzIdx);
        float wz = (static_cast<float>(iz) + 0.5f) * cs;
        float dz = wrapDelta(wcz, wz, worldSize);
        for (int dxIdx = -cellR; dxIdx <= cellR; ++dxIdx) {
            int ix = wrapIdx(baseX + dxIdx);
            float wx = (static_cast<float>(ix) + 0.5f) * cs;
            float dx = wrapDelta(wcx, wx, worldSize);
            float d = std::sqrt(dx * dx + dz * dz);
            if (d >= radius) continue;
            int idx = iz * GRID + ix;
            float wi = waterDepth[idx];
            if (wi <= 0.04f) continue;

            float moveAmt = std::min(wi * 0.65f, strength * 0.55f * (1.0f - d / radius));
            if (moveAmt <= 1e-4f) continue;
            displacedAny = true;

            float targetR = clampf(radius * 1.10f + d * 0.35f, radius * 0.85f, radius * 1.75f);
            if (d < 0.25f) {
                static constexpr float cdir[4][2] = {{1,0},{-1,0},{0,1},{0,-1}};
                for (int k = 0; k < 4; ++k) {
                    float tx = wrapCoord(wcx + cdir[k][0] * targetR, worldSize);
                    float tz = wrapCoord(wcz + cdir[k][1] * targetR, worldSize);
                    int tix = wrapIdx(static_cast<int>(tx / cs));
                    int tiz = wrapIdx(static_cast<int>(tz / cs));
                    delta[tiz * GRID + tix] += moveAmt * 0.25f;
                }
            } else {
                float ux = dx / d, uz = dz / d;
                float tx = wrapCoord(wcx + ux * targetR, worldSize);
                float tz = wrapCoord(wcz + uz * targetR, worldSize);
                int tix = wrapIdx(static_cast<int>(tx / cs));
                int tiz = wrapIdx(static_cast<int>(tz / cs));
                delta[tiz * GRID + tix] += moveAmt;
            }
            delta[idx] -= moveAmt;
        }
    }

    if (displacedAny) {
        for (int i = 0; i < GRID * GRID; ++i) {
            waterDepth[i] = std::max(0.0f, waterDepth[i] + delta[i]);
        }
        waterDirty = true;
        waterFlowTimer = 4.0f;
        stepWaterFlow(0.05f, 4);
    }
}

Vec3 Terrain::normalAt(float x, float z) const {
    float eps = cellSize() * 0.75f;
    float hL = heightAt(x - eps, z);
    float hR = heightAt(x + eps, z);
    float hD = heightAt(x, z - eps);
    float hU = heightAt(x, z + eps);
    return Vec3{hL - hR, 2.0f * eps, hD - hU}.normalized();
}

bool Terrain::isFlatEnough(float x, float z, float maxSlope) const {
    Vec3 n = normalAt(x, z);
    return n.y >= (1.0f - maxSlope * 0.45f);
}

void Terrain::deformCrater(float cx, float cz, float radius, float depth) {
    float cs = cellSize();
    int cellR = static_cast<int>(std::ceil(radius * 1.45f / cs));
    float wcx = wrapCoord(cx, worldSize);
    float wcz = wrapCoord(cz, worldSize);
    int baseX = static_cast<int>(wcx / cs);
    int baseZ = static_cast<int>(wcz / cs);

    for (int dzIdx = -cellR; dzIdx <= cellR; ++dzIdx) {
        int iz = wrapIdx(baseZ + dzIdx);
        float wz = (static_cast<float>(iz) + 0.5f) * cs;
        float dz = wrapDelta(wcz, wz, worldSize);
        for (int dxIdx = -cellR; dxIdx <= cellR; ++dxIdx) {
            int ix = wrapIdx(baseX + dxIdx);
            float wx = (static_cast<float>(ix) + 0.5f) * cs;
            float dx = wrapDelta(wcx, wx, worldSize);
            float dist = std::sqrt(dx * dx + dz * dz) / std::max(0.5f, radius);
            if (dist < 1.35f) {
                float bowl = (dist < 0.92f) ? -depth * (1.0f - (dist / 0.92f) * (dist / 0.92f)) : 0.0f;
                float rim = depth * 0.24f * std::exp(-((dist - 0.98f) * (dist - 0.98f)) / 0.035f);
                float& h = heights[iz * GRID + ix];
                float resistance = 1.0f / (1.0f + std::max(0.0f, -h) * 0.28f);
                h += bowl * resistance + rim * 0.85f;
                if (h > 6.5f) h = 6.5f;
                float sc = clampf((1.15f - dist) * 0.95f, 0.0f, 1.0f);
                scorch[iz * GRID + ix] = std::max(scorch[iz * GRID + ix], sc);
            }
        }
    }

    // Never conjure new water: existing finite water/pool volumes rush into deepened/extended craters!
    waterDirty = true;
    waterFlowTimer = 3.5f;
    stepWaterFlow(0.05f, 4);
}

void Terrain::raisePlateau(float cx, float cz, float radius, float deltaH) {
    float cs = cellSize();
    int cellR = static_cast<int>(std::ceil(radius / cs));
    float wcx = wrapCoord(cx, worldSize);
    float wcz = wrapCoord(cz, worldSize);
    int baseX = static_cast<int>(wcx / cs);
    int baseZ = static_cast<int>(wcz / cs);
    for (int dzIdx = -cellR; dzIdx <= cellR; ++dzIdx) {
        int iz = wrapIdx(baseZ + dzIdx);
        float wz = (static_cast<float>(iz) + 0.5f) * cs;
        float dz = wrapDelta(wcz, wz, worldSize);
        for (int dxIdx = -cellR; dxIdx <= cellR; ++dxIdx) {
            int ix = wrapIdx(baseX + dxIdx);
            float wx = (static_cast<float>(ix) + 0.5f) * cs;
            float dx = wrapDelta(wcx, wx, worldSize);
            float dist = std::sqrt(dx * dx + dz * dz);
            if (dist < radius) {
                float t = smoothstep(radius, 0.0f, dist);
                heights[iz * GRID + ix] = clampf(heights[iz * GRID + ix] + deltaH * t, -4.5f, 5.5f);
                baseHeights[iz * GRID + ix] = heights[iz * GRID + ix];
            }
        }
    }
}

int Terrain::nearestVent(Vec2 p, float maxDist) const {
    int best = -1;
    float bestD = maxDist;
    for (size_t i = 0; i < vents.size(); ++i) {
        float d = wrapDist2D(p, vents[i].pos, worldSize);
        if (d <= bestD) {
            bestD = d;
            best = static_cast<int>(i);
        }
    }
    return best;
}

bool Terrain::saveMap(const std::string& path) const {
    JsonVal root = JsonVal::makeObj();
    root.obj["name"] = JsonVal::makeStr(mapName);
    root.obj["seed"] = JsonVal::makeNum(static_cast<double>(seed));
    root.obj["biome"] = JsonVal::makeNum(biomeId);
    root.obj["mapType"] = JsonVal::makeNum(mapType);
    root.obj["worldSize"] = JsonVal::makeNum(worldSize);
    JsonVal hArr = JsonVal::makeArr();
    hArr.arr.reserve(GRID * GRID);
    for (float h : baseHeights) hArr.arr.push_back(JsonVal::makeNum(h));
    root.obj["heights"] = std::move(hArr);
    JsonVal vArr = JsonVal::makeArr();
    for (const auto& v : vents) {
        JsonVal vo = JsonVal::makeObj();
        vo.obj["x"] = JsonVal::makeNum(v.pos.x);
        vo.obj["z"] = JsonVal::makeNum(v.pos.y);
        vArr.arr.push_back(std::move(vo));
    }
    root.obj["vents"] = std::move(vArr);
    JsonVal sArr = JsonVal::makeArr();
    for (const auto& sp : spawnPoints) {
        JsonVal so = JsonVal::makeObj();
        so.obj["x"] = JsonVal::makeNum(sp.x);
        so.obj["z"] = JsonVal::makeNum(sp.y);
        sArr.arr.push_back(std::move(so));
    }
    root.obj["spawns"] = std::move(sArr);
    return JsonParser::saveFile(path, root);
}

bool Terrain::loadMap(const std::string& path) {
    JsonVal root;
    if (!JsonParser::loadFile(path, root)) return false;
    mapName = root.getStr("name", "CUSTOM SECTOR");
    seed = static_cast<uint32_t>(root.getNum("seed", 1));
    biomeId = clampi(root.getInt("biome", 0), 0, 5);
    mapType = clampi(root.getInt("mapType", 0), 0, 4);
    worldSize = static_cast<float>(root.getNum("worldSize", 96.0));
    const auto* hArr = root.get("heights");
    if (hArr && hArr->type == JsonVal::Array && hArr->arr.size() == static_cast<size_t>(GRID * GRID)) {
        for (size_t i = 0; i < heights.size(); ++i) {
            baseHeights[i] = static_cast<float>(hArr->arr[i].num);
        }
        heights = baseHeights;
        scorch.fill(0.0f);
    }
    if (const auto* vArr = root.get("vents"); vArr && vArr->type == JsonVal::Array) {
        vents.clear();
        for (const auto& vo : vArr->arr) {
            vents.push_back({{static_cast<float>(vo.getNum("x", 0.0)), static_cast<float>(vo.getNum("z", 0.0))}, 2.6f, 1.0f});
        }
    }
    if (const auto* sArr = root.get("spawns"); sArr && sArr->type == JsonVal::Array && !sArr->arr.empty()) {
        spawnPoints.clear();
        for (const auto& so : sArr->arr) {
            spawnPoints.push_back({static_cast<float>(so.getNum("x", 0.0)), static_cast<float>(so.getNum("z", 0.0))});
        }
    }
    // Re-initialize finite water & pool volumes cleanly for loaded custom maps
    waterDepth.fill(0.0f);
    poolDepth.fill(0.0f);
    std::array<uint8_t, GRID * GRID> inPool{};
    for (const auto& v : vents) {
        float rimH = std::max(WATER_LEVEL + 0.55f, heightAt(v.pos.x + 3.6f, v.pos.y));
        float poolSurfH = rimH - 0.18f;
        for (int iz = 0; iz < GRID; ++iz) {
            float wz = (static_cast<float>(iz) + 0.5f) * cellSize();
            float dz = wrapDelta(v.pos.y, wz, worldSize);
            if (std::abs(dz) > 3.8f) continue;
            for (int ix = 0; ix < GRID; ++ix) {
                float wx = (static_cast<float>(ix) + 0.5f) * cellSize();
                float dx = wrapDelta(v.pos.x, wx, worldSize);
                if (dx * dx + dz * dz < 3.6f * 3.6f) {
                    int idx = iz * GRID + ix;
                    inPool[idx] = 1;
                    poolDepth[idx] = std::max(0.0f, poolSurfH - heights[idx]);
                }
            }
        }
    }
    for (int i = 0; i < GRID * GRID; ++i) {
        if (!inPool[i] && heights[i] < WATER_LEVEL) {
            waterDepth[i] = WATER_LEVEL - heights[i];
        }
    }
    baseWaterDepth = waterDepth;
    basePoolDepth = poolDepth;
    waterDirty = true;
    waterFlowTimer = 0.0f;
    return true;
}

} // namespace ll
