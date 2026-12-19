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

void Terrain::generate(uint32_t newSeed, int biome, float sizeWorld, const std::string& name, int mapArchetype, bool geothermalVents) {
    seed = newSeed;
    biomeId = clampi(biome, 0, 14);
    // Each of the 15 planets owns a fixed signature terrain archetype
    static constexpr int PLANET_ARCHETYPES[15] = {
        0, // 0: LUNA (Crater Basins)
        2, // 1: MARS (Canyons & Stratified Mesas)
        1, // 2: EUROPA (Ice Archipelago)
        1, // 3: TITAN (Dune Archipelago)
        3, // 4: TRITON (Cryo Calderas)
        4, // 5: MIRANDA (Chevron Mesas)
        3, // 6: IO (Sulfur Calderas)
        2, // 7: ENCELADUS (Tiger-Stripe Rifts)
        0, // 8: MERCURY (Scorched Basins & Scarps)
        4, // 9: VENUS (Highland Massif Mesas)
        3, // 10: CALLISTO (Ring Basins)
        2, // 11: PHOBOS (Stickney Grooves & Trenches)
        4, // 12: PLUTO (Glacier Mesas & Peaks)
        0, // 13: CERES (Salt-Dome Basins)
        1, // 14: OBERON (Chasm Archipelago)
    };
    mapType = (mapArchetype >= 0) ? clampi(PLANET_ARCHETYPES[biomeId], 0, 4) : PLANET_ARCHETYPES[biomeId];
    (void)mapArchetype;
    worldSize = sizeWorld;
    if (!name.empty()) mapName = name;

    XorShift64 rng(seed ^ 0xA5A5F00DULL);
    heights.fill(0.0f);
    scorch.fill(0.0f);
    waterDepth.fill(0.0f);
    poolDepth.fill(0.0f);
    vents.clear();
    spawnPoints.clear();

    // Multi-octave periodic relief tailored per planet & terrain archetype:
    // broad playable basins/plateaus with intentional tactical ridges (cut choppy mid/high-freq bumps)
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
            float h = n1 * 1.65f + n2 * 0.62f + n3 * 0.18f + n4 * 0.05f + (ridge * ridge - 0.38f) * 1.35f - 0.10f;

            if (mapType == 1) {
                // ARCHIPELAGO: broad flat islands rising cleanly from basins
                float isl = periodicNoise(u, v, 4, seed + 211);
                float islandLift = smoothstep(0.42f, 0.62f, isl) * 2.35f;
                h = -1.58f + islandLift + n2 * 0.26f + n3 * 0.08f + n4 * 0.03f;
            } else if (mapType == 2) {
                // CANYON: broad playable plateaus sliced by clean winding gorges
                float warp = n1 * 0.08f + n2 * 0.03f;
                float c1 = std::abs(std::sin((u + warp) * TAU));
                float c2 = std::abs(std::sin((v - warp * 0.8f) * PI));
                float gorge = smoothstep(0.28f, 0.04f, std::min(c1, c2 + 0.18f));
                h = 1.15f + n2 * 0.38f + n3 * 0.12f - gorge * 2.75f;
            } else if (mapType == 3) {
                // CALDERA: clean volcanic ring ridge enclosing a broad sunken basin
                float dx = wrapDelta(worldSize * 0.5f, wx, worldSize);
                float dz = wrapDelta(worldSize * 0.5f, wz, worldSize);
                float rNorm = std::sqrt(dx * dx + dz * dz) / (worldSize * 0.5f);
                float ringPeak = std::exp(-((rNorm - 0.52f) * (rNorm - 0.52f)) / 0.018f) * 2.85f;
                float innerPit = smoothstep(0.42f, 0.14f, rNorm) * -1.95f;
                h = 0.12f + ringPeak + innerPit + n2 * 0.35f + n3 * 0.11f + n4 * 0.04f;
            } else if (mapType == 4) {
                // MESAS: crisp flat-topped stepped mesa terraces
                float raw = n1 * 1.85f + n2 * 0.52f + n3 * 0.14f;
                float mesa = std::round(raw * 0.95f) / 0.95f;
                h = lerpf(raw, mesa, 0.84f) + n4 * 0.03f;
            } else {
                // BASINS: broad mare plains contrasted with clean elevated rimlands
                float stepped = std::round(h * 1.10f) / 1.10f;
                h = lerpf(h, stepped, 0.28f) * 0.92f;
            }
            // Authentic planetary geological sculpting per Solar-System body (0..14), kept clean & buildable
            if (biomeId == 0) {
                // 0: LUNA - Broad flat basalt mares vs clean silver highland ridges
                if (h < 0.35f && h > WATER_LEVEL + 0.05f) {
                    h = lerpf(h, -0.35f, 0.48f);
                }
            } else if (biomeId == 1) {
                // 1: MARS - Valles Marineris terraces, gentle wind dunes & rilles
                float strata = std::round(h * 1.25f) / 1.25f;
                float dune = std::sin((u * 7.0f + v * 2.0f + n2 * 0.24f) * TAU) * 0.10f * smoothstep(1.2f, 0.15f, std::abs(h));
                float rille = smoothstep(0.11f, 0.015f, std::abs(std::sin((u * 2.0f - v + n1 * 0.14f) * PI))) * -0.42f;
                h = lerpf(h, strata, 0.52f) + dune + rille;
            } else if (biomeId == 2) {
                // 2: EUROPA - Flat fractured ice sheets + subtle pressure-ridge lineae
                float l1 = std::abs(std::sin((u * 2.0f + v * 1.0f + n1 * 0.07f) * PI));
                float l2 = std::abs(std::sin((u * 1.0f - v * 2.0f + n2 * 0.05f) * PI));
                auto doubleRidge = [](float dist) {
                    float trough = smoothstep(0.055f, 0.0f, dist) * -0.18f;
                    float twin = std::exp(-((dist - 0.075f) * (dist - 0.075f)) / 0.0014f) * 0.22f;
                    return trough + twin;
                };
                h += doubleRidge(l1) + doubleRidge(l2) * 0.80f;
            } else if (biomeId == 3) {
                // 3: TITAN - Gentle hydrocarbon dune belts & flat flooded basins
                float duneWave = std::sin((u * 6.0f - v * 2.0f + n1 * 0.28f) * TAU) * 0.18f;
                h = h * 0.90f + duneWave * smoothstep(-1.4f, 0.5f, h);
            } else if (biomeId == 4) {
                // 4: TRITON - Subtle cantaloupe ridges + frost rim plateaus
                float cellX = std::abs(std::sin((u * 5.0f + n2 * 0.20f) * TAU));
                float cellZ = std::abs(std::sin((v * 5.0f + n3 * 0.15f) * TAU));
                float cantaloupe = (cellX * cellZ - 0.34f) * 0.46f;
                h += cantaloupe;
            } else if (biomeId == 5) {
                // 5: MIRANDA - Clean chevron fault-scarps & broad coronae terraces
                float triV = std::abs(std::fmod(v * 2.0f + 0.5f, 2.0f) - 1.0f);
                float chev = std::sin((u * 2.0f + triV * 1.5f) * TAU);
                float scarp = std::round(chev * 2.0f) / 2.0f * 0.52f;
                h = h * 0.88f + scarp;
            } else if (biomeId == 6) {
                // 6: IO - Volcanic sulfur shield walls & broad lava flats
                float shield = (ridge * ridge) * 0.95f;
                h += shield;
            } else if (biomeId == 7) {
                // 7: ENCELADUS - Parallel tiger-stripe geyser canyons with raised banks
                float stripe = std::sin((u * 3.0f + v * 3.0f + n1 * 0.13f) * PI);
                float trench = smoothstep(0.16f, 0.02f, std::abs(stripe)) * -0.82f;
                float bank = std::exp(-((std::abs(stripe) - 0.24f) * (std::abs(stripe) - 0.24f)) / 0.010f) * 0.62f;
                h = h * 0.86f + trench + bank;
            } else if (biomeId == 8) {
                // 8: MERCURY - Compressional lobate thrust-fault scarps
                float thrust = std::fmod(u * 3.0f + n1 * 0.22f + 2.0f, 1.0f);
                float scarpCliff = smoothstep(0.12f, 0.02f, thrust) * -0.52f + smoothstep(0.12f, 0.35f, thrust) * 0.46f;
                h += scarpCliff;
            } else if (biomeId == 9) {
                // 9: VENUS - Folded Maxwell Montes highland belts & broad lava plains
                float fold = std::pow(std::abs(std::sin((u * 2.0f - v * 3.0f + n1 * 0.18f) * PI)), 1.6f) * 0.88f;
                h += fold - 0.22f;
            } else if (biomeId == 10) {
                // 10: CALLISTO - Multi-ringed Valhalla concentric shock-wave ridges
                float cdx = wrapDelta(worldSize * 0.5f, wx, worldSize);
                float cdz = wrapDelta(worldSize * 0.5f, wz, worldSize);
                float cr = std::sqrt(cdx * cdx + cdz * cdz) / (worldSize * 0.5f);
                float rings = std::sin(cr * 8.0f * TAU) * 0.28f * smoothstep(1.25f, 0.15f, cr);
                h += rings;
            } else if (biomeId == 11) {
                // 11: PHOBOS - Parallel Stickney fracture grooves & hogback ridges
                float groove = std::sin((u * 4.0f + v * 1.0f + n2 * 0.09f) * TAU);
                h += groove * 0.48f;
            } else if (biomeId == 12) {
                // 12: PLUTO - Alpine tholin spires flanking flat nitrogen glacier basins
                if (h < 0.05f) h = lerpf(h, -0.55f, 0.62f);
                else h = h * 1.05f + (ridge * 0.42f);
            } else if (biomeId == 13) {
                // 13: CERES - Flat carbonate lowlands punctured by bright cryo-volcanic domes
                float domeNoise = periodicNoise(u, v, 5, seed + 401);
                float dome = smoothstep(0.66f, 0.88f, domeNoise) * 1.45f;
                h = h * 0.70f + dome;
            } else if (biomeId == 14) {
                // 14: OBERON - Dark ancient highland islets sliced by sharp tectonic chasms
                float chasm = smoothstep(0.13f, 0.02f, std::abs(std::sin((u * 2.0f - v * 2.0f + n1 * 0.10f) * PI))) * -0.78f;
                h += chasm + ridge * 0.52f;
            }

            // Smoothstep playable basin/plateau compression: settle low-to-mid plains into
            // crisp buildable flatlands while keeping submerged basins and high tactical crests bold
            float plainMask = smoothstep(WATER_LEVEL - 0.10f, WATER_LEVEL + 0.35f, h) *
                              smoothstep(2.15f, 0.90f, h);
            h = lerpf(h, 0.05f, plainMask * 0.48f);

            heights[iz * GRID + ix] = h;
        }
    }

    // Stamp macro natural craters & water-bearing impact basins across the wrapped surface
    float mapScale = clampf(worldSize / 96.0f, 0.72f, 2.0f);
    int numCraters = (biomeId == 0) ? 16 : ((biomeId == 2) ? 8 : 12);
    for (int c = 0; c < numCraters; ++c) {
        float cx = rng.range(0.0f, worldSize);
        float cz = rng.range(0.0f, worldSize);
        bool extraLuna = (biomeId == 0 && c >= 12);
        float rad = (c < 4) ? rng.range(8.5f, 13.0f) * mapScale
                            : (extraLuna ? rng.range(4.2f, 7.6f) * mapScale : rng.range(3.2f, 7.0f) * mapScale);
        float depth = (c < 4) ? rng.range(1.45f, 2.15f)
                              : (extraLuna ? rng.range(0.55f, 1.00f) : rng.range(0.45f, 1.00f));
        float rimMul = extraLuna ? 0.30f : 0.24f;
        for (int iz = 0; iz < GRID; ++iz) {
            float wz = (static_cast<float>(iz) + 0.5f) * cellSize();
            float dz = wrapDelta(cz, wz, worldSize);
            if (std::abs(dz) > rad * 1.45f) continue;
            for (int ix = 0; ix < GRID; ++ix) {
                float wx = (static_cast<float>(ix) + 0.5f) * cellSize();
                float dx = wrapDelta(cx, wx, worldSize);
                float d = std::sqrt(dx * dx + dz * dz) / rad;
                if (d < 1.38f) {
                    float bowl = (d < 1.0f) ? -depth * smoothstep(1.0f, 0.25f, d) : 0.0f;
                    float rim = depth * rimMul * std::exp(-((d - 1.0f) * (d - 1.0f)) / 0.038f);
                    heights[iz * GRID + ix] += bowl + rim;
                }
            }
        }
    }

    // Stamp intentional tactical ridge chains & distinct plateau mesas (broad flats between them)
    XorShift64 mtnRng(seed ^ 0x4D544E53ULL);
    int numRidges = (worldSize < 120.0f) ? 2 : 3;
    for (int r = 0; r < numRidges; ++r) {
        float sx = mtnRng.range(0.0f, worldSize);
        float sz = mtnRng.range(0.0f, worldSize);
        float baseAng = mtnRng.range(0.0f, TAU);
        float ridgeLen = mtnRng.range(18.0f, 28.0f) * mapScale;
        float ex = wrapCoord(sx + std::cos(baseAng) * ridgeLen, worldSize);
        float ez = wrapCoord(sz + std::sin(baseAng) * ridgeLen, worldSize);
        // Orthogonal midpoint bend so ridges curve naturally
        float midOff = mtnRng.range(-5.5f, 5.5f) * mapScale;
        float mx0 = wrapCoord(lerpf(sx, ex, 0.5f) - std::sin(baseAng) * midOff, worldSize);
        float mz0 = wrapCoord(lerpf(sz, ez, 0.5f) + std::cos(baseAng) * midOff, worldSize);

        float crestW = mtnRng.range(2.2f, 3.4f) * mapScale;
        float benchW = crestW + mtnRng.range(2.2f, 3.2f) * mapScale;
        float skirtW = benchW + mtnRng.range(2.6f, 4.0f) * mapScale;
        float crestH = mtnRng.range(3.2f, 5.0f);
        float benchH = crestH * mtnRng.range(0.48f, 0.58f);

        auto distToSegToroidal = [&](float px, float pz, float ax, float az, float bx, float bz) -> float {
            float abx = wrapDelta(ax, bx, worldSize);
            float abz = wrapDelta(az, bz, worldSize);
            float apx = wrapDelta(ax, px, worldSize);
            float apz = wrapDelta(az, pz, worldSize);
            float ab2 = abx * abx + abz * abz;
            float proj = (ab2 > 1e-4f) ? clampf((apx * abx + apz * abz) / ab2, 0.0f, 1.0f) : 0.0f;
            float cx = apx - abx * proj;
            float cz = apz - abz * proj;
            return std::sqrt(cx * cx + cz * cz);
        };

        for (int iz = 0; iz < GRID; ++iz) {
            float wz = (static_cast<float>(iz) + 0.5f) * cellSize();
            for (int ix = 0; ix < GRID; ++ix) {
                float wx = (static_cast<float>(ix) + 0.5f) * cellSize();
                float d = std::min(
                    distToSegToroidal(wx, wz, sx, sz, mx0, mz0),
                    distToSegToroidal(wx, wz, mx0, mz0, ex, ez)
                );
                if (d < skirtW) {
                    float curH = heights[iz * GRID + ix];
                    float targetH = curH;
                    if (d <= crestW) {
                        targetH = crestH;
                    } else if (d <= crestW + 2.0f * mapScale) {
                        float t = smoothstep(crestW + 2.0f * mapScale, crestW, d);
                        targetH = lerpf(benchH, crestH, t);
                    } else if (d <= benchW) {
                        targetH = benchH;
                    } else {
                        float t = smoothstep(skirtW, benchW, d);
                        targetH = lerpf(curH, benchH, t);
                    }
                    heights[iz * GRID + ix] = std::max(curH, targetH);
                }
            }
        }
    }

    int numMountains = (worldSize < 120.0f) ? 3 : 4;
    for (int m = 0; m < numMountains; ++m) {
        float mx = mtnRng.range(0.0f, worldSize);
        float mz = mtnRng.range(0.0f, worldSize);
        float flatR = mtnRng.range(3.6f, 5.8f) * mapScale;
        float shelfR = flatR + mtnRng.range(2.2f, 3.4f) * mapScale;
        float skirtR = shelfR + mtnRng.range(2.8f, 4.2f) * mapScale;
        float topH = clampf(heightAt(mx, mz), -0.2f, 1.2f) + mtnRng.range(2.4f, 3.9f);
        float shelfH = topH * 0.54f;
        for (int iz = 0; iz < GRID; ++iz) {
            float wz = (static_cast<float>(iz) + 0.5f) * cellSize();
            float dz = wrapDelta(mz, wz, worldSize);
            if (std::abs(dz) > skirtR) continue;
            for (int ix = 0; ix < GRID; ++ix) {
                float wx = (static_cast<float>(ix) + 0.5f) * cellSize();
                float dx = wrapDelta(mx, wx, worldSize);
                float d = std::sqrt(dx * dx + dz * dz);
                if (d < skirtR) {
                    float curH = heights[iz * GRID + ix];
                    float targetH = curH;
                    if (d <= flatR) {
                        targetH = topH;
                    } else if (d <= flatR + 1.8f * mapScale) {
                        float t = smoothstep(flatR + 1.8f * mapScale, flatR, d);
                        targetH = lerpf(shelfH, topH, t);
                    } else if (d <= shelfR) {
                        targetH = shelfH;
                    } else {
                        float t = smoothstep(skirtR, shelfR, d);
                        targetH = lerpf(curH, shelfH, t);
                    }
                    heights[iz * GRID + ix] = std::max(curH, targetH);
                }
            }
        }
    }

    // Generate 8 truly randomized toroidal spawn positions with fair minimum spacing
    spawnPoints.clear();
    float minSpawnSpacing = worldSize * 0.25f;
    for (int s = 0; s < 8; ++s) {
        Vec2 chosen{rng.range(0.0f, worldSize), rng.range(0.0f, worldSize)};
        bool found = false;
        for (int attempt = 0; attempt < 360; ++attempt) {
            Vec2 cand{rng.range(0.0f, worldSize), rng.range(0.0f, worldSize)};
            float reqSpacing = (attempt < 200) ? minSpawnSpacing : (worldSize * 0.16f);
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
            if (geothermalVents) {
                // Offworld Trading Company–style raised volcanic fumarole mound with sunken rocky vent crater (no liquid pool)
                float baseH = clampf(heightAt(cand.x, cand.y), WATER_LEVEL + 0.65f, 1.35f);
                float rimH = baseH + 0.62f;
                float throatH = baseH + 0.08f;
                float outerR = 5.4f;
                float rimR = 2.15f;
                float throatR = 1.15f;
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
                            float tBlend = smoothstep(outerR, rimR + 0.8f, d);
                            float targetH = baseH;
                            if (d < throatR) {
                                targetH = throatH;
                            } else if (d < rimR) {
                                float wT = smoothstep(throatR, rimR, d);
                                targetH = lerpf(throatH, rimH, wT);
                            } else {
                                float sT = smoothstep(outerR, rimR, d);
                                targetH = lerpf(baseH, rimH, sT * sT);
                            }
                            heights[idx] = lerpf(heights[idx], targetH, tBlend);
                            if (d < rimR + 0.9f) {
                                inPoolMask[idx] = 1;
                                waterDepth[idx] = 0.0f;
                                poolDepth[idx] = 0.0f;
                            }
                        }
                    }
                }
                vents.push_back({cand, 3.0f, 1.0f});
            } else {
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
    float minCenterNy = clampf(1.0f - maxSlope * 0.25f, 0.78f, 0.96f);
    Vec3 n = normalAt(x, z);
    if (n.y < minCenterNy) return false;

    // Check full 2.1u building footprint so structures never hang off steep cliff/ridge shoulders
    constexpr float padR = 1.05f;
    static constexpr float kOff[4][2] = {{padR, 0.0f}, {-padR, 0.0f}, {0.0f, padR}, {0.0f, -padR}};
    float minH = heightAt(x, z);
    float maxH = minH;
    float minEdgeNy = clampf(minCenterNy - 0.05f, 0.76f, 0.94f);
    for (int i = 0; i < 4; ++i) {
        float px = x + kOff[i][0];
        float pz = z + kOff[i][1];
        float ph = heightAt(px, pz);
        minH = std::min(minH, ph);
        maxH = std::max(maxH, ph);
        if (normalAt(px, pz).y < minEdgeNy) return false;
    }
    float maxRelief = clampf(maxSlope * 2.0f, 0.75f, 1.25f);
    return (maxH - minH) <= maxRelief;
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
                if (h > 10.5f) h = 10.5f;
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
                heights[iz * GRID + ix] = clampf(heights[iz * GRID + ix] + deltaH * t, -4.5f, 10.5f);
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
    biomeId = clampi(root.getInt("biome", 0), 0, 14);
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
