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

struct PeriodicAxisLUT {
    int i0[Terrain::GRID];
    int i1[Terrain::GRID];
    float t[Terrain::GRID];
};

static PeriodicAxisLUT buildPeriodicAxisLUT(int period) {
    PeriodicAxisLUT lut{};
    auto modP = [period](int k) {
        int r = k % period;
        return r < 0 ? r + period : r;
    };
    for (int i = 0; i < Terrain::GRID; ++i) {
        float u = static_cast<float>(i) / Terrain::GRID;
        float f = u * period;
        int k0 = static_cast<int>(std::floor(f));
        float tx = f - k0;
        lut.t[i] = tx * tx * (3.0f - 2.0f * tx);
        lut.i0[i] = modP(k0);
        lut.i1[i] = modP(k0 + 1);
    }
    return lut;
}

template <int Period>
struct PeriodicNoiseGrid {
    float val[Period * Period];

    PeriodicNoiseGrid(uint32_t seed) {
        for (int z = 0; z < Period; ++z) {
            int row = z * Period;
            for (int x = 0; x < Period; ++x) {
                val[row + x] = hash2D(x, z, seed);
            }
        }
    }

    inline float sample(int ix, int iz, const PeriodicAxisLUT& lut) const {
        int ix0 = lut.i0[ix], ix1 = lut.i1[ix];
        const float* r0 = val + lut.i0[iz] * Period;
        const float* r1 = val + lut.i1[iz] * Period;
        float tx = lut.t[ix];
        float ty = lut.t[iz];
        return lerpf(lerpf(r0[ix0], r0[ix1], tx), lerpf(r1[ix0], r1[ix1], tx), ty);
    }
};

void Terrain::markAllFlowTilesActive() {
    waterTileActive_.fill(1);
    poolTileActive_.fill(1);
    waterAnyActive_ = true;
    poolAnyActive_ = true;
}

void Terrain::markFlowTilesRadius(float cx, float cz, float radius) {
    float cs = cellSize();
    int cellR = static_cast<int>(std::ceil(radius / cs)) + TILE_SIZE;
    float wcx = wrapCoord(cx, worldSize);
    float wcz = wrapCoord(cz, worldSize);
    int baseX = static_cast<int>(wcx / cs);
    int baseZ = static_cast<int>(wcz / cs);
    int tileR = (cellR + TILE_SIZE - 1) / TILE_SIZE + 1;
    if (tileR * 2 + 1 >= TILE_GRID) {
        markAllFlowTilesActive();
        return;
    }
    int btx = (wrapIdx(baseX) / TILE_SIZE);
    int btz = (wrapIdx(baseZ) / TILE_SIZE);
    for (int dtz = -tileR; dtz <= tileR; ++dtz) {
        int tz = (btz + dtz) & (TILE_GRID - 1);
        int row = tz * TILE_GRID;
        for (int dtx = -tileR; dtx <= tileR; ++dtx) {
            int tx = (btx + dtx) & (TILE_GRID - 1);
            waterTileActive_[row + tx] = 1;
            poolTileActive_[row + tx] = 1;
        }
    }
    waterAnyActive_ = true;
    poolAnyActive_ = true;
}

void Terrain::recomputeMaxSurfaceHeight() {
    float maxH = -100.0f;
    for (int i = 0; i < GRID * GRID; ++i) {
        float s = heights[i] + std::max(waterDepth[i], poolDepth[i]);
        if (s > maxH) maxH = s;
    }
    maxSurfaceHeight = maxH;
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
    mapType = (mapArchetype >= 0) ? clampi(mapArchetype, 0, 4) : PLANET_ARCHETYPES[biomeId];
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
    const float cs = cellSize();
    static const PeriodicAxisLUT lut3 = buildPeriodicAxisLUT(3);
    static const PeriodicAxisLUT lut4 = buildPeriodicAxisLUT(4);
    static const PeriodicAxisLUT lut5 = buildPeriodicAxisLUT(5);
    static const PeriodicAxisLUT lut6 = buildPeriodicAxisLUT(6);
    static const PeriodicAxisLUT lut12 = buildPeriodicAxisLUT(12);
    static const PeriodicAxisLUT lut24 = buildPeriodicAxisLUT(24);
    const PeriodicNoiseGrid<3> gridN1(seed + 11);
    const PeriodicNoiseGrid<6> gridN2(seed + 29);
    const PeriodicNoiseGrid<12> gridN3(seed + 53);
    const PeriodicNoiseGrid<24> gridN4(seed + 97);
    const PeriodicNoiseGrid<4> gridRidge(seed + 131);
    const PeriodicNoiseGrid<4> gridIsl(seed + 211);
    const PeriodicNoiseGrid<5> gridDome(seed + 401);
    for (int iz = 0; iz < GRID; ++iz) {
        float v = static_cast<float>(iz) / GRID;
        float wz = (static_cast<float>(iz) + 0.5f) * cs;
        for (int ix = 0; ix < GRID; ++ix) {
            float u = static_cast<float>(ix) / GRID;
            float wx = (static_cast<float>(ix) + 0.5f) * cs;
            float n1 = gridN1.sample(ix, iz, lut3) * 2.0f - 1.0f;
            float n2 = gridN2.sample(ix, iz, lut6) * 2.0f - 1.0f;
            float n3 = gridN3.sample(ix, iz, lut12) * 2.0f - 1.0f;
            float n4 = gridN4.sample(ix, iz, lut24) * 2.0f - 1.0f;
            float ridge = 1.0f - std::abs(gridRidge.sample(ix, iz, lut4) * 2.0f - 1.0f);
            float h = n1 * 1.65f + n2 * 0.62f + n3 * 0.18f + n4 * 0.05f + (ridge * ridge - 0.38f) * 1.35f - 0.10f;

            if (mapType == 1) {
                // ARCHIPELAGO: broad flat islands rising cleanly from basins
                float isl = gridIsl.sample(ix, iz, lut4);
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
                float domeNoise = gridDome.sample(ix, iz, lut5);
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
    float mapScale = clampf(worldSize / 96.0f, 0.72f, 2.5f);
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
        float maxR = rad * 1.38f;
        float maxR2 = maxR * maxR * 1.0002f;
        int cellR = static_cast<int>(std::ceil(rad * 1.45f / cs)) + 1;
        int baseX = static_cast<int>(cx / cs);
        int baseZ = static_cast<int>(cz / cs);
        if (cellR * 2 + 1 < GRID) {
            for (int dzIdx = -cellR; dzIdx <= cellR; ++dzIdx) {
                int iz = wrapIdx(baseZ + dzIdx);
                float wz = (static_cast<float>(iz) + 0.5f) * cs;
                float dz = wrapDelta(cz, wz, worldSize);
                if (std::abs(dz) > rad * 1.45f) continue;
                int row = iz * GRID;
                for (int dxIdx = -cellR; dxIdx <= cellR; ++dxIdx) {
                    int ix = wrapIdx(baseX + dxIdx);
                    float wx = (static_cast<float>(ix) + 0.5f) * cs;
                    float dx = wrapDelta(cx, wx, worldSize);
                    float d2 = dx * dx + dz * dz;
                    if (d2 > maxR2) continue;
                    float d = std::sqrt(d2) / rad;
                    if (d < 1.38f) {
                        float bowl = (d < 1.0f) ? -depth * smoothstep(1.0f, 0.25f, d) : 0.0f;
                        float rim = depth * rimMul * std::exp(-((d - 1.0f) * (d - 1.0f)) / 0.038f);
                        heights[row + ix] += bowl + rim;
                    }
                }
            }
        } else {
            for (int iz = 0; iz < GRID; ++iz) {
                float wz = (static_cast<float>(iz) + 0.5f) * cs;
                float dz = wrapDelta(cz, wz, worldSize);
                if (std::abs(dz) > rad * 1.45f) continue;
                int row = iz * GRID;
                for (int ix = 0; ix < GRID; ++ix) {
                    float wx = (static_cast<float>(ix) + 0.5f) * cs;
                    float dx = wrapDelta(cx, wx, worldSize);
                    float d2 = dx * dx + dz * dz;
                    if (d2 > maxR2) continue;
                    float d = std::sqrt(d2) / rad;
                    if (d < 1.38f) {
                        float bowl = (d < 1.0f) ? -depth * smoothstep(1.0f, 0.25f, d) : 0.0f;
                        float rim = depth * rimMul * std::exp(-((d - 1.0f) * (d - 1.0f)) / 0.038f);
                        heights[row + ix] += bowl + rim;
                    }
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

        // Hoist invariant ridge segment vectors & squared lengths outside the 128x128 loop
        const float ab1x = wrapDelta(sx, mx0, worldSize);
        const float ab1z = wrapDelta(sz, mz0, worldSize);
        const float ab1_2 = ab1x * ab1x + ab1z * ab1z;
        const float ab2x = wrapDelta(mx0, ex, worldSize);
        const float ab2z = wrapDelta(mz0, ez, worldSize);
        const float ab2_2 = ab2x * ab2x + ab2z * ab2z;
        const float skirtW2 = skirtW * skirtW * 1.0002f;
        const float ridgeXBound1 = std::abs(ab1x) + skirtW + 1.0f;
        const float ridgeXBound2 = std::abs(ab2x) + skirtW + 1.0f;
        const float ridgeZBound1 = std::abs(ab1z) + skirtW + 1.0f;
        const float ridgeZBound2 = std::abs(ab2z) + skirtW + 1.0f;

        for (int iz = 0; iz < GRID; ++iz) {
            float wz = (static_cast<float>(iz) + 0.5f) * cs;
            float ap1z = wrapDelta(sz, wz, worldSize);
            float ap2z = wrapDelta(mz0, wz, worldSize);
            if (std::abs(ap1z) > ridgeZBound1 && std::abs(ap2z) > ridgeZBound2) continue;
            int row = iz * GRID;
            for (int ix = 0; ix < GRID; ++ix) {
                float wx = (static_cast<float>(ix) + 0.5f) * cs;
                float ap1x = wrapDelta(sx, wx, worldSize);
                float ap2x = wrapDelta(mx0, wx, worldSize);
                if (std::abs(ap1x) > ridgeXBound1 && std::abs(ap2x) > ridgeXBound2) continue;
                float proj1 = (ab1_2 > 1e-4f) ? clampf((ap1x * ab1x + ap1z * ab1z) / ab1_2, 0.0f, 1.0f) : 0.0f;
                float c1x = ap1x - ab1x * proj1;
                float c1z = ap1z - ab1z * proj1;
                float d1_2 = c1x * c1x + c1z * c1z;

                float proj2 = (ab2_2 > 1e-4f) ? clampf((ap2x * ab2x + ap2z * ab2z) / ab2_2, 0.0f, 1.0f) : 0.0f;
                float c2x = ap2x - ab2x * proj2;
                float c2z = ap2z - ab2z * proj2;
                float d2_2 = c2x * c2x + c2z * c2z;

                float d2 = std::min(d1_2, d2_2);
                if (d2 >= skirtW2) continue;
                float d = std::sqrt(d2);
                if (d < skirtW) {
                    float curH = heights[row + ix];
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
                    heights[row + ix] = std::max(curH, targetH);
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
        float skirtR2 = skirtR * skirtR * 1.0002f;
        int cellR = static_cast<int>(std::ceil(skirtR / cs)) + 1;
        int baseX = static_cast<int>(mx / cs);
        int baseZ = static_cast<int>(mz / cs);
        if (cellR * 2 + 1 < GRID) {
            for (int dzIdx = -cellR; dzIdx <= cellR; ++dzIdx) {
                int iz = wrapIdx(baseZ + dzIdx);
                float wz = (static_cast<float>(iz) + 0.5f) * cs;
                float dz = wrapDelta(mz, wz, worldSize);
                if (std::abs(dz) > skirtR) continue;
                int row = iz * GRID;
                for (int dxIdx = -cellR; dxIdx <= cellR; ++dxIdx) {
                    int ix = wrapIdx(baseX + dxIdx);
                    float wx = (static_cast<float>(ix) + 0.5f) * cs;
                    float dx = wrapDelta(mx, wx, worldSize);
                    float d2 = dx * dx + dz * dz;
                    if (d2 >= skirtR2) continue;
                    float d = std::sqrt(d2);
                    if (d < skirtR) {
                        float curH = heights[row + ix];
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
                        heights[row + ix] = std::max(curH, targetH);
                    }
                }
            }
        } else {
            for (int iz = 0; iz < GRID; ++iz) {
                float wz = (static_cast<float>(iz) + 0.5f) * cs;
                float dz = wrapDelta(mz, wz, worldSize);
                if (std::abs(dz) > skirtR) continue;
                int row = iz * GRID;
                for (int ix = 0; ix < GRID; ++ix) {
                    float wx = (static_cast<float>(ix) + 0.5f) * cs;
                    float dx = wrapDelta(mx, wx, worldSize);
                    float d2 = dx * dx + dz * dz;
                    if (d2 >= skirtR2) continue;
                    float d = std::sqrt(d2);
                    if (d < skirtR) {
                        float curH = heights[row + ix];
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
                        heights[row + ix] = std::max(curH, targetH);
                    }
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
        float padR2 = padR * padR * 1.0002f;
        int cellR = static_cast<int>(std::ceil(padR / cs)) + 1;
        int baseX = static_cast<int>(sp.x / cs);
        int baseZ = static_cast<int>(sp.y / cs);
        for (int dzIdx = -cellR; dzIdx <= cellR; ++dzIdx) {
            int iz = wrapIdx(baseZ + dzIdx);
            float wz = (static_cast<float>(iz) + 0.5f) * cs;
            float dz = wrapDelta(sp.y, wz, worldSize);
            if (std::abs(dz) > padR) continue;
            int row = iz * GRID;
            for (int dxIdx = -cellR; dxIdx <= cellR; ++dxIdx) {
                int ix = wrapIdx(baseX + dxIdx);
                float wx = (static_cast<float>(ix) + 0.5f) * cs;
                float dx = wrapDelta(sp.x, wx, worldSize);
                float d2 = dx * dx + dz * dz;
                if (d2 >= padR2) continue;
                float d = std::sqrt(d2);
                if (d < padR) {
                    float t = smoothstep(padR, 3.2f, d);
                    heights[row + ix] = lerpf(heights[row + ix], padH, t * 0.96f);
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

        // Vary Energy Pool sizes organically from 0.5x to 2.0x (stratified so every planet has small, medium & large pools)
        float poolScale = 1.0f;
        if (!geothermalVents) {
            int bucket = static_cast<int>(vents.size()) % 3;
            if (bucket == 0) poolScale = rng.range(0.50f, 0.88f);
            else if (bucket == 1) poolScale = rng.range(0.88f, 1.38f);
            else poolScale = rng.range(1.38f, 2.00f);
            // Fall back slightly on late attempts on small maps so targetVents still places cleanly
            if (attempts > 420 && poolScale > 1.35f) poolScale = rng.range(0.65f, 1.25f);
        }
        float candBasinR = geothermalVents ? 3.0f : (3.80f * poolScale);
        float reqSpawnDist = std::max(minSpawnDist, candBasinR + 6.5f);

        bool ok = true;
        for (const auto& sp : spawnPoints) {
            if (wrapDist2D(cand, sp, worldSize) < reqSpawnDist) { ok = false; break; }
        }
        for (const auto& v : vents) {
            float reqVentDist = std::max(minVentDist, candBasinR + v.radius * 1.35f + 3.0f);
            if (wrapDist2D(cand, v.pos, worldSize) < reqVentDist) { ok = false; break; }
        }
        if (ok) {
            if (geothermalVents) {
                // Offworld Trading Company–style raised volcanic fumarole mound with sunken rocky vent crater (no liquid pool)
                float baseH = clampf(heightAt(cand.x, cand.y), WATER_LEVEL + 0.65f, 1.35f);
                float rimH = baseH + 0.62f;
                float throatH = baseH + 0.08f;
                float outerR = 5.4f;
                float outerR2 = outerR * outerR * 1.0002f;
                float rimR = 2.15f;
                float throatR = 1.15f;
                int cellR = static_cast<int>(std::ceil(outerR / cs)) + 1;
                int baseX = static_cast<int>(cand.x / cs);
                int baseZ = static_cast<int>(cand.y / cs);
                for (int dzIdx = -cellR; dzIdx <= cellR; ++dzIdx) {
                    int iz = wrapIdx(baseZ + dzIdx);
                    float wz = (static_cast<float>(iz) + 0.5f) * cs;
                    float dz = wrapDelta(cand.y, wz, worldSize);
                    if (std::abs(dz) > outerR) continue;
                    int row = iz * GRID;
                    for (int dxIdx = -cellR; dxIdx <= cellR; ++dxIdx) {
                        int ix = wrapIdx(baseX + dxIdx);
                        float wx = (static_cast<float>(ix) + 0.5f) * cs;
                        float dx = wrapDelta(cand.x, wx, worldSize);
                        float d2 = dx * dx + dz * dz;
                        if (d2 >= outerR2) continue;
                        float d = std::sqrt(d2);
                        if (d < outerR) {
                            int idx = row + ix;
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
                // Dry rim collar safely above WATER_LEVEL + 0.55f, dipping into an organic oval Energy Pool basin (0.5x..2.0x size).
                float scaleT = clampf((poolScale - 0.5f) / 1.5f, 0.0f, 1.0f);
                float rimH = clampf(heightAt(cand.x, cand.y), WATER_LEVEL + 0.62f, 1.10f);
                float basinFloorH = rimH - lerpf(1.14f, 0.94f, scaleT);
                float poolSurfH = rimH - lerpf(0.11f, 0.18f, scaleT);
                float poolYaw = rng.range(0.0f, TAU);
                float aspect = rng.range(1.16f, 1.36f);
                float sqrtAspect = std::sqrt(aspect);
                float invSqrtAspect = 1.0f / sqrtAspect;
                float lobePhase1 = rng.range(0.0f, TAU);
                float lobePhase2 = rng.range(0.0f, TAU);
                float cosYaw = std::cos(poolYaw);
                float sinYaw = std::sin(poolYaw);
                float basinR = 3.80f * poolScale;
                float flatFloorR = 1.55f * poolScale;
                float collarOuterR = basinR + 1.45f + 0.35f * poolScale;
                float outerR = collarOuterR + 2.0f;
                float outerR2 = outerR * outerR * 1.0002f;
                int cellR = static_cast<int>(std::ceil(outerR / cs)) + 1;
                int baseX = static_cast<int>(cand.x / cs);
                int baseZ = static_cast<int>(cand.y / cs);
                for (int dzIdx = -cellR; dzIdx <= cellR; ++dzIdx) {
                    int iz = wrapIdx(baseZ + dzIdx);
                    float wz = (static_cast<float>(iz) + 0.5f) * cs;
                    float dz = wrapDelta(cand.y, wz, worldSize);
                    if (std::abs(dz) > outerR) continue;
                    int row = iz * GRID;
                    for (int dxIdx = -cellR; dxIdx <= cellR; ++dxIdx) {
                        int ix = wrapIdx(baseX + dxIdx);
                        float wx = (static_cast<float>(ix) + 0.5f) * cs;
                        float dx = wrapDelta(cand.x, wx, worldSize);
                        float d2 = dx * dx + dz * dz;
                        if (d2 >= outerR2) continue;
                        float lx = dx * cosYaw + dz * sinYaw;
                        float lz = -dx * sinYaw + dz * cosYaw;
                        float ex = lx * invSqrtAspect;
                        float ez = lz * sqrtAspect;
                        float eDist = std::sqrt(ex * ex + ez * ez);
                        float ang = std::atan2(ez, ex);
                        // Gentle low-order organic oval curvature (never high-freq aliased onto the 128x128 grid!)
                        float lobe = 1.0f + 0.055f * std::sin(ang * 2.0f + lobePhase1) + 0.035f * std::cos(ang * 3.0f + lobePhase2);
                        float effD = eDist / lobe;
                        if (effD < collarOuterR + 1.5f) {
                            int idx = row + ix;
                            float tOuter = smoothstep(collarOuterR + 1.5f, collarOuterR, effD);
                            float targetH = rimH;
                            if (effD < flatFloorR) {
                                targetH = basinFloorH;
                            } else if (effD < basinR) {
                                float wallT = smoothstep(flatFloorR, basinR, effD);
                                targetH = lerpf(basinFloorH, rimH, wallT);
                            }
                            heights[idx] = lerpf(heights[idx], targetH, tOuter);
                            if (effD < basinR + 0.6f) {
                                inPoolMask[idx] = 1;
                                waterDepth[idx] = 0.0f;
                                poolDepth[idx] = std::max(0.0f, poolSurfH - heights[idx]);
                            }
                        }
                    }
                }
                vents.push_back({cand, 3.0f * poolScale, 1.0f});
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
    waterSpeed_.fill(0.0f);
    waterDirty = true;
    waterFlowTimer = 0.0f;
    ++terrainVersion;
    recomputeMaxSurfaceHeight();
    markAllFlowTilesActive();
}

void Terrain::resetDamage() {
    heights = baseHeights;
    waterDepth = baseWaterDepth;
    poolDepth = basePoolDepth;
    waterSpeed_.fill(0.0f);
    scorch.fill(0.0f);
    waterDirty = true;
    waterFlowTimer = 0.0f;
    ++terrainVersion;
    recomputeMaxSurfaceHeight();
    markAllFlowTilesActive();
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
    float wx = wrapCoord(x, worldSize);
    float wz = wrapCoord(z, worldSize);
    float cs = cellSize();
    float gx = wx / cs - 0.5f;
    float gz = wz / cs - 0.5f;
    int ix = static_cast<int>(std::floor(gx));
    int iz = static_cast<int>(std::floor(gz));
    float tx = gx - ix;
    float tz = gz - iz;
    int x0 = wrapIdx(ix), x1 = wrapIdx(ix + 1);
    int z0 = wrapIdx(iz) * GRID, z1 = wrapIdx(iz + 1) * GRID;
    int i00 = z0 + x0, i10 = z0 + x1, i01 = z1 + x0, i11 = z1 + x1;
    float h = lerpf(lerpf(heights[i00], heights[i10], tx),
                    lerpf(heights[i01], heights[i11], tx), tz);
    float w = lerpf(lerpf(waterDepth[i00], waterDepth[i10], tx),
                    lerpf(waterDepth[i01], waterDepth[i11], tx), tz);
    float p = lerpf(lerpf(poolDepth[i00], poolDepth[i10], tx),
                    lerpf(poolDepth[i01], poolDepth[i11], tx), tz);
    return h + std::max(w, p);
}

bool Terrain::stepWaterFlow(float dt, int subSteps) {
    if (subSteps <= 0) return false;
    if (!waterAnyActive_ && !poolAnyActive_) return false;
    static constexpr float WT[8] = {1.0f, 1.0f, 1.0f, 1.0f, 0.5f, 0.5f, 0.5f, 0.5f};
    constexpr float INV_WT_SUM = 1.0f / 6.0f;

    float baseRate = clampf(dt * 14.0f, 0.0f, 0.55f);
    if (baseRate <= 0.0f) return false;

    auto stepLayer = [&](std::array<float, GRID * GRID>& liq,
                         std::array<uint8_t, TILE_GRID * TILE_GRID>& tileActive,
                         bool& anyActive,
                         float rate,
                         bool trackSpeed) -> bool {
        if (!anyActive) return false;
        bool layerMoved = false;
        for (int step = 0; step < subSteps; ++step) {
            if (!anyActive) break;
            touchedTileMask_.fill(0);
            nextTileActive_.fill(0);

            // Expand active tiles by 1-tile toroidal halo for surf precompute & delta clear
            int activeCount = 0;
            for (int tz = 0; tz < TILE_GRID; ++tz) {
                int trow = tz * TILE_GRID;
                for (int tx = 0; tx < TILE_GRID; ++tx) {
                    if (!tileActive[trow + tx]) continue;
                    ++activeCount;
                    for (int hdz = -1; hdz <= 1; ++hdz) {
                        int htz = (tz + hdz) & (TILE_GRID - 1);
                        int hrow = htz * TILE_GRID;
                        for (int hdx = -1; hdx <= 1; ++hdx) {
                            int htx = (tx + hdx) & (TILE_GRID - 1);
                            touchedTileMask_[hrow + htx] = 1;
                        }
                    }
                }
            }
            if (activeCount == 0) {
                anyActive = false;
                break;
            }

            // Prepare flowSurf_ and zero flowDelta_ ONLY for halo tiles
            for (int tz = 0; tz < TILE_GRID; ++tz) {
                int trow = tz * TILE_GRID;
                for (int tx = 0; tx < TILE_GRID; ++tx) {
                    if (!touchedTileMask_[trow + tx]) continue;
                    int zBase = tz * TILE_SIZE;
                    int xBase = tx * TILE_SIZE;
                    for (int lz = 0; lz < TILE_SIZE; ++lz) {
                        int row = (zBase + lz) * GRID + xBase;
                        for (int lx = 0; lx < TILE_SIZE; ++lx) {
                            int idx = row + lx;
                            flowDelta_[idx] = 0.0f;
                            flowSurf_[idx] = heights[idx] + liq[idx];
                        }
                    }
                }
            }

            bool stepMoved = false;
            // Strict ascending (iz, ix) scanline order over active tiles -> bit-identical float accumulation
            for (int tz = 0; tz < TILE_GRID; ++tz) {
                int trow = tz * TILE_GRID;
                // Quick row-of-tiles skip
                bool rowHasActive = false;
                for (int tx = 0; tx < TILE_GRID; ++tx) {
                    if (tileActive[trow + tx]) { rowHasActive = true; break; }
                }
                if (!rowHasActive) continue;
                int zBase = tz * TILE_SIZE;
                for (int lz = 0; lz < TILE_SIZE; ++lz) {
                    int iz = zBase + lz;
                    int row = iz * GRID;
                    int zUp = ((iz - 1) & (GRID - 1)) * GRID;
                    int zDn = ((iz + 1) & (GRID - 1)) * GRID;
                    for (int tx = 0; tx < TILE_GRID; ++tx) {
                        if (!tileActive[trow + tx]) continue;
                        int xBase = tx * TILE_SIZE;
                        bool tileTriggered = false;
                        for (int lx = 0; lx < TILE_SIZE; ++lx) {
                            int ix = xBase + lx;
                            int i = row + ix;
                            float wi = liq[i];
                            if (wi <= 1e-5f) continue;
                            float surfI = flowSurf_[i];
                            int xL = (ix - 1) & (GRID - 1);
                            int xR = (ix + 1) & (GRID - 1);
                            int nIdx[8] = {
                                row + xR, row + xL, zDn + ix, zUp + ix,
                                zDn + xR, zDn + xL, zUp + xR, zUp + xL
                            };
                            float outFlow[8];
                            float totalOut = 0.0f;
                            for (int n = 0; n < 8; ++n) {
                                float diff = surfI - flowSurf_[nIdx[n]];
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
                                        flowDelta_[nIdx[n]] += mv;
                                        actualOut += mv;
                                    }
                                }
                                flowDelta_[i] -= actualOut;
                                tileTriggered = true;
                                if (actualOut > 1e-5f) {
                                    stepMoved = true;
                                }
                            }
                        }
                        if (tileTriggered) {
                            for (int hdz = -1; hdz <= 1; ++hdz) {
                                int htz = (tz + hdz) & (TILE_GRID - 1);
                                int hrow = htz * TILE_GRID;
                                for (int hdx = -1; hdx <= 1; ++hdx) {
                                    int htx = (tx + hdx) & (TILE_GRID - 1);
                                    nextTileActive_[hrow + htx] = 1;
                                }
                            }
                        }
                    }
                }
            }

            if (!stepMoved) {
                anyActive = false;
                break;
            }
            layerMoved = true;
            for (int tz = 0; tz < TILE_GRID; ++tz) {
                int trow = tz * TILE_GRID;
                for (int tx = 0; tx < TILE_GRID; ++tx) {
                    if (!touchedTileMask_[trow + tx]) continue;
                    int zBase = tz * TILE_SIZE;
                    int xBase = tx * TILE_SIZE;
                    for (int lz = 0; lz < TILE_SIZE; ++lz) {
                        int row = (zBase + lz) * GRID + xBase;
                        for (int lx = 0; lx < TILE_SIZE; ++lx) {
                            int idx = row + lx;
                            float d = flowDelta_[idx];
                            if (d != 0.0f) {
                                float nw = std::max(0.0f, liq[idx] + d);
                                liq[idx] = nw;
                                float s = heights[idx] + nw;
                                if (s > maxSurfaceHeight) maxSurfaceHeight = s;
                            }
                            if (trackSpeed) {
                                float nw = liq[idx];
                                if (nw <= 1e-5f) {
                                    waterSpeed_[idx] = 0.0f;
                                } else if (std::abs(d) > 2.5e-5f) {
                                    float spd = clampf(std::abs(d) / (std::max(0.22f, nw) * std::max(dt, 0.01f) * 0.65f), 0.0f, 3.0f);
                                    waterSpeed_[idx] = clampf(waterSpeed_[idx] * 0.65f + spd * 0.35f, 0.0f, 3.0f);
                                } else {
                                    waterSpeed_[idx] *= 0.78f;
                                    if (waterSpeed_[idx] < 0.005f) waterSpeed_[idx] = 0.0f;
                                }
                            }
                        }
                    }
                }
            }
            tileActive = nextTileActive_;
        }
        return layerMoved;
    };

    bool waterMoved = stepLayer(waterDepth, waterTileActive_, waterAnyActive_, baseRate, true);
    bool poolMoved = stepLayer(poolDepth, poolTileActive_, poolAnyActive_, baseRate * 0.80f, false);
    if (waterMoved || poolMoved) {
        waterDirty = true;
        ++terrainVersion;
    }
    return waterMoved;
}

void Terrain::levelWaterBasins() {
    constexpr int N = GRID * GRID;
    std::array<uint8_t, N> visited{};
    std::vector<int> comp;
    std::vector<int> bfs;
    comp.reserve(512);
    bfs.reserve(512);

    for (int start = 0; start < N; ++start) {
        if (visited[start] || waterDepth[start] < 0.03f) continue;
        comp.clear();
        bfs.clear();
        visited[start] = 1;
        bfs.push_back(start);
        double totalVol = 0.0;
        float minH = 1e9f;
        float maxSurf = -1e9f;

        size_t head = 0;
        while (head < bfs.size()) {
            int i = bfs[head++];
            comp.push_back(i);
            totalVol += static_cast<double>(waterDepth[i]);
            minH = std::min(minH, heights[i]);
            maxSurf = std::max(maxSurf, heights[i] + waterDepth[i]);
            int iz = i / GRID;
            int ix = i % GRID;
            int nbrs[4] = {
                iz * GRID + wrapIdx(ix - 1),
                iz * GRID + wrapIdx(ix + 1),
                wrapIdx(iz - 1) * GRID + ix,
                wrapIdx(iz + 1) * GRID + ix
            };
            for (int n : nbrs) {
                if (!visited[n] && waterDepth[n] >= 0.012f && poolDepth[n] <= 0.05f) {
                    visited[n] = 1;
                    bfs.push_back(n);
                }
            }
        }
        if (comp.empty() || totalVol < 0.02) continue;

        float lo = minH;
        float hi = maxSurf + 0.5f;
        for (int iter = 0; iter < 18; ++iter) {
            float mid = 0.5f * (lo + hi);
            double vol = 0.0;
            for (int idx : comp) {
                if (mid > heights[idx]) vol += static_cast<double>(mid - heights[idx]);
            }
            if (vol < totalVol) lo = mid;
            else hi = mid;
        }
        float eqSurf = 0.5f * (lo + hi);
        for (int idx : comp) {
            float nd = std::max(0.0f, eqSurf - heights[idx]);
            waterDepth[idx] = (nd >= 0.015f) ? nd : 0.0f;
            waterSpeed_[idx] = 0.0f;
        }
    }
    for (int i = 0; i < N; ++i) {
        if (waterDepth[i] < 0.015f) {
            waterDepth[i] = 0.0f;
            waterSpeed_[i] = 0.0f;
        }
    }
    waterDirty = true;
    ++terrainVersion;
    recomputeMaxSurfaceHeight();
}

void Terrain::triggerWaterWave(float cx, float cz, float radius, float strength) {
    float cs = cellSize();
    int cellR = static_cast<int>(std::ceil(radius / cs));
    float wcx = wrapCoord(cx, worldSize);
    float wcz = wrapCoord(cz, worldSize);
    int baseX = static_cast<int>(wcx / cs);
    int baseZ = static_cast<int>(wcz / cs);

    flowDelta_.fill(0.0f);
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
                    flowDelta_[tiz * GRID + tix] += moveAmt * 0.25f;
                }
            } else {
                float ux = dx / d, uz = dz / d;
                float tx = wrapCoord(wcx + ux * targetR, worldSize);
                float tz = wrapCoord(wcz + uz * targetR, worldSize);
                int tix = wrapIdx(static_cast<int>(tx / cs));
                int tiz = wrapIdx(static_cast<int>(tz / cs));
                flowDelta_[tiz * GRID + tix] += moveAmt;
            }
            flowDelta_[idx] -= moveAmt;
        }
    }

    if (displacedAny) {
        for (int i = 0; i < GRID * GRID; ++i) {
            if (flowDelta_[i] != 0.0f) {
                waterDepth[i] = std::max(0.0f, waterDepth[i] + flowDelta_[i]);
                waterSpeed_[i] = clampf(waterSpeed_[i] + std::abs(flowDelta_[i]) * 2.2f, 0.0f, 3.0f);
                float s = heights[i] + waterDepth[i];
                if (s > maxSurfaceHeight) maxSurfaceHeight = s;
            }
        }
        waterDirty = true;
        waterFlowTimer = 4.0f;
        ++terrainVersion;
        markFlowTilesRadius(wcx, wcz, radius * 1.85f);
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
                int idx = iz * GRID + ix;
                float& h = heights[idx];
                float resistance = 1.0f / (1.0f + std::max(0.0f, -h) * 0.28f);
                h += bowl * resistance + rim * 0.85f;
                if (h > 10.5f) h = 10.5f;
                float s = h + std::max(waterDepth[idx], poolDepth[idx]);
                if (s > maxSurfaceHeight) maxSurfaceHeight = s;
                float sc = clampf((1.15f - dist) * 0.95f, 0.0f, 1.0f);
                scorch[idx] = std::max(scorch[idx], sc);
            }
        }
    }

    // Never conjure new water: existing finite water/pool volumes rush into deepened/extended craters!
    waterDirty = true;
    waterFlowTimer = 3.5f;
    ++terrainVersion;
    markFlowTilesRadius(wcx, wcz, radius * 1.55f);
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
                if (heights[iz * GRID + ix] > maxSurfaceHeight) maxSurfaceHeight = heights[iz * GRID + ix];
            }
        }
    }
    ++terrainVersion;
    markFlowTilesRadius(wcx, wcz, radius + 2.0f);
}

void Terrain::editorSculpt(float cx, float cz, float radius, float deltaH, int profile) {
    float cs = cellSize();
    float r = clampf(radius, 1.0f, 32.0f);
    float r2 = r * r;
    int cellR = static_cast<int>(std::ceil(r / cs));
    float wcx = wrapCoord(cx, worldSize);
    float wcz = wrapCoord(cz, worldSize);
    int baseX = static_cast<int>(wcx / cs);
    int baseZ = static_cast<int>(wcz / cs);
    const bool fullGrid = (cellR * 2 + 1 >= GRID);
    bool needRecomputeMax = false;
    auto applyCell = [&](int ix, int iz, float dx, float dz) {
        float d2 = dx * dx + dz * dz;
        if (d2 >= r2) return;
        float dist = std::sqrt(d2);
        if (dist < r) {
            float t = 0.0f;
            if (profile == 1) {
                t = smoothstep(r, r * 0.56f, dist);
            } else if (profile == 2) {
                float u = 1.0f - dist / r;
                t = u * u;
            } else {
                t = smoothstep(r, 0.0f, dist);
            }
            int idx = iz * GRID + ix;
            const float prevS = heights[idx] + std::max(waterDepth[idx], poolDepth[idx]);
            float nh = clampf(heights[idx] + deltaH * t, -4.5f, 10.5f);
            heights[idx] = nh;
            baseHeights[idx] = nh;
            if (nh > WATER_LEVEL + 0.05f && waterDepth[idx] > 0.0f && deltaH > 0.0f) {
                waterDepth[idx] = std::max(0.0f, waterDepth[idx] - deltaH * t * 0.65f);
                baseWaterDepth[idx] = waterDepth[idx];
            }
            float s = nh + std::max(waterDepth[idx], poolDepth[idx]);
            if (s > maxSurfaceHeight) maxSurfaceHeight = s;
            else if (prevS >= maxSurfaceHeight - 1e-4f && s < prevS) needRecomputeMax = true;
        }
    };
    if (fullGrid) {
        for (int iz = 0; iz < GRID; ++iz) {
            float wz = (static_cast<float>(iz) + 0.5f) * cs;
            float dz = wrapDelta(wcz, wz, worldSize);
            if (std::abs(dz) >= r) continue;
            for (int ix = 0; ix < GRID; ++ix) {
                float wx = (static_cast<float>(ix) + 0.5f) * cs;
                applyCell(ix, iz, wrapDelta(wcx, wx, worldSize), dz);
            }
        }
    } else {
        for (int dzIdx = -cellR; dzIdx <= cellR; ++dzIdx) {
            int iz = wrapIdx(baseZ + dzIdx);
            float wz = (static_cast<float>(iz) + 0.5f) * cs;
            float dz = wrapDelta(wcz, wz, worldSize);
            if (std::abs(dz) >= r) continue;
            for (int dxIdx = -cellR; dxIdx <= cellR; ++dxIdx) {
                int ix = wrapIdx(baseX + dxIdx);
                float wx = (static_cast<float>(ix) + 0.5f) * cs;
                applyCell(ix, iz, wrapDelta(wcx, wx, worldSize), dz);
            }
        }
    }
    if (needRecomputeMax) recomputeMaxSurfaceHeight();
    waterDirty = true;
    waterFlowTimer = 3.5f;
    ++terrainVersion;
    markFlowTilesRadius(wcx, wcz, r + 3.0f);
}

void Terrain::editorFlatten(float cx, float cz, float radius, float targetH, float strength) {
    float cs = cellSize();
    float r = clampf(radius, 1.0f, 32.0f);
    float r2 = r * r;
    float str = clampf(strength, 0.05f, 1.0f);
    float tgt = clampf(targetH, -4.5f, 10.5f);
    int cellR = static_cast<int>(std::ceil(r / cs));
    float wcx = wrapCoord(cx, worldSize);
    float wcz = wrapCoord(cz, worldSize);
    int baseX = static_cast<int>(wcx / cs);
    int baseZ = static_cast<int>(wcz / cs);
    const bool fullGrid = (cellR * 2 + 1 >= GRID);
    bool needRecomputeMax = false;
    auto applyCell = [&](int ix, int iz, float dx, float dz) {
        float d2 = dx * dx + dz * dz;
        if (d2 >= r2) return;
        float dist = std::sqrt(d2);
        if (dist < r) {
            float t = smoothstep(r, r * 0.25f, dist) * str;
            int idx = iz * GRID + ix;
            const float liq = std::max(waterDepth[idx], poolDepth[idx]);
            const float prevS = heights[idx] + liq;
            float nh = lerpf(heights[idx], tgt, t);
            heights[idx] = nh;
            baseHeights[idx] = nh;
            float s = nh + liq;
            if (s > maxSurfaceHeight) maxSurfaceHeight = s;
            else if (prevS >= maxSurfaceHeight - 1e-4f && s < prevS) needRecomputeMax = true;
        }
    };
    if (fullGrid) {
        for (int iz = 0; iz < GRID; ++iz) {
            float wz = (static_cast<float>(iz) + 0.5f) * cs;
            float dz = wrapDelta(wcz, wz, worldSize);
            if (std::abs(dz) >= r) continue;
            for (int ix = 0; ix < GRID; ++ix) {
                float wx = (static_cast<float>(ix) + 0.5f) * cs;
                applyCell(ix, iz, wrapDelta(wcx, wx, worldSize), dz);
            }
        }
    } else {
        for (int dzIdx = -cellR; dzIdx <= cellR; ++dzIdx) {
            int iz = wrapIdx(baseZ + dzIdx);
            float wz = (static_cast<float>(iz) + 0.5f) * cs;
            float dz = wrapDelta(wcz, wz, worldSize);
            if (std::abs(dz) >= r) continue;
            for (int dxIdx = -cellR; dxIdx <= cellR; ++dxIdx) {
                int ix = wrapIdx(baseX + dxIdx);
                float wx = (static_cast<float>(ix) + 0.5f) * cs;
                applyCell(ix, iz, wrapDelta(wcx, wx, worldSize), dz);
            }
        }
    }
    if (needRecomputeMax) recomputeMaxSurfaceHeight();
    waterDirty = true;
    ++terrainVersion;
    markFlowTilesRadius(wcx, wcz, r + 2.0f);
}

void Terrain::editorSmooth(float cx, float cz, float radius, float strength) {
    float cs = cellSize();
    float r = clampf(radius, 1.0f, 32.0f);
    float r2 = r * r;
    float str = clampf(strength, 0.05f, 0.85f);
    int cellR = static_cast<int>(std::ceil(r / cs));
    float wcx = wrapCoord(cx, worldSize);
    float wcz = wrapCoord(cz, worldSize);
    int baseX = static_cast<int>(wcx / cs);
    int baseZ = static_cast<int>(wcz / cs);
    const bool fullGrid = (cellR * 2 + 1 >= GRID);
    const int haloR = cellR + 1;
    if (haloR * 2 + 1 >= GRID) {
        flowSurf_ = heights;
    } else {
        for (int dzIdx = -haloR; dzIdx <= haloR; ++dzIdx) {
            int iz = wrapIdx(baseZ + dzIdx);
            int row = iz * GRID;
            for (int dxIdx = -haloR; dxIdx <= haloR; ++dxIdx) {
                int ix = wrapIdx(baseX + dxIdx);
                flowSurf_[row + ix] = heights[row + ix];
            }
        }
    }
    bool needRecomputeMax = false;
    auto applyCell = [&](int ix, int iz, float dx, float dz) {
        float d2 = dx * dx + dz * dz;
        if (d2 >= r2) return;
        float dist = std::sqrt(d2);
        if (dist < r) {
            int row = iz * GRID;
            int rowUp = wrapIdx(iz - 1) * GRID;
            int rowDn = wrapIdx(iz + 1) * GRID;
            float avg = (flowSurf_[row + wrapIdx(ix - 1)] +
                         flowSurf_[row + wrapIdx(ix + 1)] +
                         flowSurf_[rowUp + ix] +
                         flowSurf_[rowDn + ix] +
                         flowSurf_[row + ix] * 2.0f) / 6.0f;
            float t = smoothstep(r, 0.0f, dist) * str;
            int idx = row + ix;
            const float liq = std::max(waterDepth[idx], poolDepth[idx]);
            const float prevS = flowSurf_[idx] + liq;
            float nh = lerpf(flowSurf_[idx], avg, t);
            heights[idx] = nh;
            baseHeights[idx] = nh;
            float s = nh + liq;
            if (s > maxSurfaceHeight) maxSurfaceHeight = s;
            else if (prevS >= maxSurfaceHeight - 1e-4f && s < prevS) needRecomputeMax = true;
        }
    };
    if (fullGrid) {
        for (int iz = 0; iz < GRID; ++iz) {
            float wz = (static_cast<float>(iz) + 0.5f) * cs;
            float dz = wrapDelta(wcz, wz, worldSize);
            if (std::abs(dz) >= r) continue;
            for (int ix = 0; ix < GRID; ++ix) {
                float wx = (static_cast<float>(ix) + 0.5f) * cs;
                applyCell(ix, iz, wrapDelta(wcx, wx, worldSize), dz);
            }
        }
    } else {
        for (int dzIdx = -cellR; dzIdx <= cellR; ++dzIdx) {
            int iz = wrapIdx(baseZ + dzIdx);
            float wz = (static_cast<float>(iz) + 0.5f) * cs;
            float dz = wrapDelta(wcz, wz, worldSize);
            if (std::abs(dz) >= r) continue;
            for (int dxIdx = -cellR; dxIdx <= cellR; ++dxIdx) {
                int ix = wrapIdx(baseX + dxIdx);
                float wx = (static_cast<float>(ix) + 0.5f) * cs;
                applyCell(ix, iz, wrapDelta(wcx, wx, worldSize), dz);
            }
        }
    }
    if (needRecomputeMax) recomputeMaxSurfaceHeight();
    waterDirty = true;
    ++terrainVersion;
    markFlowTilesRadius(wcx, wcz, r + 2.0f);
}

void Terrain::editorPaintWater(float cx, float cz, float radius, float deltaDepth) {
    float cs = cellSize();
    float r = clampf(radius, 1.0f, 32.0f);
    float r2 = r * r;
    int cellR = static_cast<int>(std::ceil(r / cs));
    float wcx = wrapCoord(cx, worldSize);
    float wcz = wrapCoord(cz, worldSize);
    int baseX = static_cast<int>(wcx / cs);
    int baseZ = static_cast<int>(wcz / cs);
    const bool fullGrid = (cellR * 2 + 1 >= GRID);
    bool needRecomputeMax = false;
    auto applyCell = [&](int ix, int iz, float dx, float dz) {
        float d2 = dx * dx + dz * dz;
        if (d2 >= r2) return;
        float dist = std::sqrt(d2);
        if (dist < r) {
            float t = smoothstep(r, 0.0f, dist);
            int idx = iz * GRID + ix;
            const float prevS = heights[idx] + std::max(waterDepth[idx], poolDepth[idx]);
            if (deltaDepth > 0.0f) {
                if (heights[idx] > WATER_LEVEL - 0.35f) {
                    heights[idx] = lerpf(heights[idx], WATER_LEVEL - 0.85f, t * 0.45f);
                    baseHeights[idx] = heights[idx];
                }
                poolDepth[idx] = 0.0f;
                basePoolDepth[idx] = 0.0f;
                waterDepth[idx] = clampf(waterDepth[idx] + deltaDepth * t, 0.0f, 4.5f);
                baseWaterDepth[idx] = waterDepth[idx];
            } else {
                waterDepth[idx] = std::max(0.0f, waterDepth[idx] + deltaDepth * t);
                baseWaterDepth[idx] = waterDepth[idx];
            }
            float s = heights[idx] + std::max(waterDepth[idx], poolDepth[idx]);
            if (s > maxSurfaceHeight) maxSurfaceHeight = s;
            else if (prevS >= maxSurfaceHeight - 1e-4f && s < prevS) needRecomputeMax = true;
        }
    };
    if (fullGrid) {
        for (int iz = 0; iz < GRID; ++iz) {
            float wz = (static_cast<float>(iz) + 0.5f) * cs;
            float dz = wrapDelta(wcz, wz, worldSize);
            if (std::abs(dz) >= r) continue;
            for (int ix = 0; ix < GRID; ++ix) {
                float wx = (static_cast<float>(ix) + 0.5f) * cs;
                applyCell(ix, iz, wrapDelta(wcx, wx, worldSize), dz);
            }
        }
    } else {
        for (int dzIdx = -cellR; dzIdx <= cellR; ++dzIdx) {
            int iz = wrapIdx(baseZ + dzIdx);
            float wz = (static_cast<float>(iz) + 0.5f) * cs;
            float dz = wrapDelta(wcz, wz, worldSize);
            if (std::abs(dz) >= r) continue;
            for (int dxIdx = -cellR; dxIdx <= cellR; ++dxIdx) {
                int ix = wrapIdx(baseX + dxIdx);
                float wx = (static_cast<float>(ix) + 0.5f) * cs;
                applyCell(ix, iz, wrapDelta(wcx, wx, worldSize), dz);
            }
        }
    }
    if (needRecomputeMax) recomputeMaxSurfaceHeight();
    waterDirty = true;
    waterFlowTimer = 4.5f;
    ++terrainVersion;
    markFlowTilesRadius(wcx, wcz, r + 3.0f);
}

void Terrain::editorSettleWater(int subSteps) {
    int steps = clampi(subSteps, 8, 128);
    markAllFlowTilesActive();
    stepWaterFlow(0.045f, steps);
    levelWaterBasins();
    baseWaterDepth = waterDepth;
    basePoolDepth = poolDepth;
    waterFlowTimer = 0.0f;
}

bool Terrain::editorStepWater(float dt) {
    if (waterFlowTimer <= 0.0f) return false;
    waterFlowTimer = std::max(0.0f, waterFlowTimer - dt);
    bool moved = stepWaterFlow(dt, 4);
    if (moved) {
        baseWaterDepth = waterDepth;
        basePoolDepth = poolDepth;
    }
    if (waterFlowTimer <= 0.0f) {
        levelWaterBasins();
        baseWaterDepth = waterDepth;
        basePoolDepth = poolDepth;
        return true;
    }
    return moved;
}

void Terrain::editorAddVent(float cx, float cz, float radius, bool geothermal) {
    float wcx = wrapCoord(cx, worldSize);
    float wcz = wrapCoord(cz, worldSize);
    float vr = clampf(radius, 1.8f, 6.0f);
    bool updated = false;
    for (auto& v : vents) {
        if (wrapDist2D(v.pos, {wcx, wcz}, worldSize) < 3.5f) {
            v.pos = {wcx, wcz};
            v.radius = vr;
            updated = true;
            break;
        }
    }
    if (!updated && vents.size() < 48) {
        vents.push_back({{wcx, wcz}, vr, 1.0f});
    }
    float cs = cellSize();
    float outerR = vr * 1.45f;
    float outerR2 = outerR * outerR;
    float basinR = vr * 1.10f;
    float flatR = vr * 0.65f;
    float rimH = std::max(WATER_LEVEL + 0.72f, heightAt(wcx, wcz));
    float floorH = rimH - 0.75f;
    float surfH = rimH - 0.16f;
    int cellR = static_cast<int>(std::ceil((outerR + 1.0f) / cs));
    int baseX = static_cast<int>(wcx / cs);
    int baseZ = static_cast<int>(wcz / cs);
    for (int dzIdx = -cellR; dzIdx <= cellR; ++dzIdx) {
        int iz = wrapIdx(baseZ + dzIdx);
        float wz = (static_cast<float>(iz) + 0.5f) * cs;
        float dz = wrapDelta(wcz, wz, worldSize);
        if (std::abs(dz) > outerR) continue;
        int row = iz * GRID;
        for (int dxIdx = -cellR; dxIdx <= cellR; ++dxIdx) {
            int ix = wrapIdx(baseX + dxIdx);
            float wx = (static_cast<float>(ix) + 0.5f) * cs;
            float dx = wrapDelta(wcx, wx, worldSize);
            float d2 = dx * dx + dz * dz;
            if (d2 > outerR2) continue;
            float d = std::sqrt(d2);
            int idx = row + ix;
            float tOut = smoothstep(outerR, basinR, d);
            if (geothermal) {
                float moundH = rimH + 0.55f * smoothstep(outerR, 0.0f, d);
                heights[idx] = lerpf(heights[idx], moundH, tOut * 0.85f);
                baseHeights[idx] = heights[idx];
                waterDepth[idx] = 0.0f;
                baseWaterDepth[idx] = 0.0f;
                poolDepth[idx] = 0.0f;
                basePoolDepth[idx] = 0.0f;
            } else {
                float tgtH = (d < flatR) ? floorH : ((d < basinR) ? lerpf(floorH, rimH, smoothstep(flatR, basinR, d)) : rimH);
                heights[idx] = lerpf(heights[idx], tgtH, tOut);
                baseHeights[idx] = heights[idx];
                if (d < basinR + 0.4f) {
                    waterDepth[idx] = 0.0f;
                    baseWaterDepth[idx] = 0.0f;
                    poolDepth[idx] = std::max(0.0f, surfH - heights[idx]);
                    basePoolDepth[idx] = poolDepth[idx];
                }
            }
        }
    }
    waterDirty = true;
    ++terrainVersion;
    recomputeMaxSurfaceHeight();
    markFlowTilesRadius(wcx, wcz, outerR + 2.0f);
}

void Terrain::editorRemoveVent(float cx, float cz, float radius) {
    float wcx = wrapCoord(cx, worldSize);
    float wcz = wrapCoord(cz, worldSize);
    float r = clampf(radius, 2.0f, 24.0f);
    float r2 = r * r;
    float cs = cellSize();
    bool removedAny = false;
    size_t writeIdx = 0;
    for (size_t i = 0; i < vents.size(); ++i) {
        const auto& v = vents[i];
        if (wrapDistSq2D(v.pos, {wcx, wcz}, worldSize) <= r2) {
            removedAny = true;
            float clearR = v.radius * 1.55f;
            int cellR = static_cast<int>(std::ceil(clearR / cs));
            int bx = static_cast<int>(v.pos.x / cs);
            int bz = static_cast<int>(v.pos.y / cs);
            for (int dzIdx = -cellR; dzIdx <= cellR; ++dzIdx) {
                int iz = wrapIdx(bz + dzIdx);
                int row = iz * GRID;
                for (int dxIdx = -cellR; dxIdx <= cellR; ++dxIdx) {
                    int ix = wrapIdx(bx + dxIdx);
                    int idx = row + ix;
                    poolDepth[idx] = 0.0f;
                    basePoolDepth[idx] = 0.0f;
                }
            }
        } else {
            if (writeIdx != i) vents[writeIdx] = v;
            ++writeIdx;
        }
    }
    if (removedAny) {
        vents.resize(writeIdx);
        waterDirty = true;
        ++terrainVersion;
        markFlowTilesRadius(wcx, wcz, r + 4.0f);
    }
}

void Terrain::editorSetSpawn(int slotIdx, float cx, float cz) {
    int slot = clampi(slotIdx, 0, 7);
    if (spawnPoints.size() < 8) {
        spawnPoints.resize(8, {worldSize * 0.5f, worldSize * 0.5f});
    }
    float wcx = wrapCoord(cx, worldSize);
    float wcz = wrapCoord(cz, worldSize);
    spawnPoints[static_cast<size_t>(slot)] = {wcx, wcz};
    float padH = std::max(WATER_LEVEL + 0.85f, heightAt(wcx, wcz));
    editorFlatten(wcx, wcz, 4.2f, padH, 0.85f);
    editorPaintWater(wcx, wcz, 4.4f, -4.5f);
}

void Terrain::editorAutoSpaceSpawns(int count) {
    int n = clampi(count, 2, 8);
    spawnPoints.resize(8, {worldSize * 0.5f, worldSize * 0.5f});
    float sr = worldSize * 0.30f;
    for (int i = 0; i < 8; ++i) {
        int slotAngIdx = (i < n) ? i : (i % n);
        float baseAng = (TAU / static_cast<float>(n)) * static_cast<float>(slotAngIdx);
        float rad = (i < n) ? sr : (sr * 0.62f);
        float ang = (i < n) ? baseAng : (baseAng + TAU / static_cast<float>(n * 2));
        float sx = wrapCoord(worldSize * 0.5f + std::cos(ang) * rad, worldSize);
        float sz = wrapCoord(worldSize * 0.5f + std::sin(ang) * rad, worldSize);
        editorSetSpawn(i, sx, sz);
    }
}

void Terrain::editorResetFlat(int biome, float sizeWorld, const std::string& name) {
    biomeId = clampi(biome, 0, 14);
    worldSize = clampf(sizeWorld, 64.0f, 320.0f);
    mapName = name.empty() ? "CUSTOM SECTOR" : name;
    mapType = 0;
    heights.fill(0.45f);
    baseHeights.fill(0.45f);
    scorch.fill(0.0f);
    waterDepth.fill(0.0f);
    baseWaterDepth.fill(0.0f);
    poolDepth.fill(0.0f);
    basePoolDepth.fill(0.0f);
    waterSpeed_.fill(0.0f);
    vents.clear();
    spawnPoints.clear();
    for (int i = 0; i < 8; ++i) {
        float ang = (TAU / 8.0f) * static_cast<float>(i);
        float sr = worldSize * 0.30f;
        spawnPoints.push_back({
            wrapCoord(worldSize * 0.5f + std::cos(ang) * sr, worldSize),
            wrapCoord(worldSize * 0.5f + std::sin(ang) * sr, worldSize)
        });
    }
    waterDirty = true;
    waterFlowTimer = 0.0f;
    ++terrainVersion;
    recomputeMaxSurfaceHeight();
    markAllFlowTilesActive();
}

int Terrain::nearestVent(Vec2 p, float maxDist) const {
    int best = -1;
    float bestNorm = 1e9f;
    for (size_t i = 0; i < vents.size(); ++i) {
        float effMax = std::max(2.6f, maxDist * (vents[i].radius / 3.0f));
        float d = wrapDist2D(p, vents[i].pos, worldSize);
        if (d <= effMax) {
            float normD = d / effMax;
            if (normD < bestNorm) {
                bestNorm = normD;
                best = static_cast<int>(i);
            }
        }
    }
    return best;
}

bool Terrain::saveMap(const std::string& path) const {
    auto appendNum = [](std::string& out, double num) {
        if (!std::isfinite(num)) num = 0.0;
        if (std::abs(num) < 1e-12) num = 0.0;
        char buf[64];
        if (std::abs(num) < 9e15 && std::abs(num - static_cast<double>(static_cast<long long>(num))) < 1e-7) {
            std::snprintf(buf, sizeof(buf), "%lld", static_cast<long long>(num));
        } else {
            std::snprintf(buf, sizeof(buf), "%.6g", num);
        }
        out += buf;
    };
    auto appendFloatArr = [&](std::string& out, const std::array<float, GRID * GRID>& arr) {
        out.push_back('[');
        for (size_t i = 0; i < arr.size(); ++i) {
            if (i > 0) out.push_back(',');
            appendNum(out, static_cast<double>(arr[i]));
        }
        out.push_back(']');
    };

    std::string out;
    out.reserve(512 * 1024);
    out += "{\"name\":";
    out += JsonVal::escape(mapName);
    out += ",\"seed\":";
    appendNum(out, static_cast<double>(seed));
    out += ",\"biome\":";
    appendNum(out, static_cast<double>(biomeId));
    out += ",\"mapType\":";
    appendNum(out, static_cast<double>(mapType));
    out += ",\"worldSize\":";
    appendNum(out, static_cast<double>(worldSize));
    out += ",\"heights\":";
    appendFloatArr(out, baseHeights);
    out += ",\"waterDepth\":";
    appendFloatArr(out, baseWaterDepth);
    out += ",\"poolDepth\":";
    appendFloatArr(out, basePoolDepth);
    out += ",\"vents\":[";
    for (size_t i = 0; i < vents.size(); ++i) {
        if (i > 0) out.push_back(',');
        out += "{\"x\":";
        appendNum(out, static_cast<double>(vents[i].pos.x));
        out += ",\"z\":";
        appendNum(out, static_cast<double>(vents[i].pos.y));
        out += ",\"r\":";
        appendNum(out, static_cast<double>(vents[i].radius));
        out.push_back('}');
    }
    out += "],\"spawns\":[";
    for (size_t i = 0; i < spawnPoints.size(); ++i) {
        if (i > 0) out.push_back(',');
        out += "{\"x\":";
        appendNum(out, static_cast<double>(spawnPoints[i].x));
        out += ",\"z\":";
        appendNum(out, static_cast<double>(spawnPoints[i].y));
        out.push_back('}');
    }
    out += "]}\n";

    std::ofstream ofs(path, std::ios::binary);
    if (!ofs) return false;
    ofs.write(out.data(), static_cast<std::streamsize>(out.size()));
    return ofs.good();
}

bool Terrain::loadMap(const std::string& path) {
    JsonVal root;
    if (!JsonParser::loadFile(path, root)) return false;
    const double loadedWs = root.getNum("worldSize", 96.0);
    if (!std::isfinite(loadedWs) || loadedWs <= 0.0) return false;
    mapName = root.getStr("name", "CUSTOM SECTOR");
    seed = static_cast<uint32_t>(root.getNum("seed", 1));
    biomeId = clampi(root.getInt("biome", 0), 0, 14);
    mapType = clampi(root.getInt("mapType", 0), 0, 4);
    worldSize = static_cast<float>(loadedWs);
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
            float vr = clampf(static_cast<float>(vo.getNum("r", 3.0)), 1.5f, 6.0f);
            vents.push_back({{static_cast<float>(vo.getNum("x", 0.0)), static_cast<float>(vo.getNum("z", 0.0))}, vr, 1.0f});
        }
    }
    if (const auto* sArr = root.get("spawns"); sArr && sArr->type == JsonVal::Array && !sArr->arr.empty()) {
        spawnPoints.clear();
        for (const auto& so : sArr->arr) {
            spawnPoints.push_back({static_cast<float>(so.getNum("x", 0.0)), static_cast<float>(so.getNum("z", 0.0))});
        }
    }
    // Restore exact painted water & energy pool volumes when present; otherwise reconstruct from heights/vents
    const auto* wArr = root.get("waterDepth");
    const auto* pArr = root.get("poolDepth");
    bool hasExactLiquids = (wArr && wArr->type == JsonVal::Array && wArr->arr.size() == static_cast<size_t>(GRID * GRID) &&
                            pArr && pArr->type == JsonVal::Array && pArr->arr.size() == static_cast<size_t>(GRID * GRID));
    if (hasExactLiquids) {
        for (size_t i = 0; i < waterDepth.size(); ++i) {
            baseWaterDepth[i] = std::max(0.0f, static_cast<float>(wArr->arr[i].num));
            basePoolDepth[i] = std::max(0.0f, static_cast<float>(pArr->arr[i].num));
        }
        waterDepth = baseWaterDepth;
        poolDepth = basePoolDepth;
    } else {
        waterDepth.fill(0.0f);
        poolDepth.fill(0.0f);
        std::array<uint8_t, GRID * GRID> inPool{};
        for (const auto& v : vents) {
            float fillR = std::max(1.8f, v.radius * 1.25f);
            float rimH = std::max(WATER_LEVEL + 0.55f, heightAt(v.pos.x + fillR, v.pos.y));
            float poolSurfH = rimH - 0.18f;
            for (int iz = 0; iz < GRID; ++iz) {
                float wz = (static_cast<float>(iz) + 0.5f) * cellSize();
                float dz = wrapDelta(v.pos.y, wz, worldSize);
                if (std::abs(dz) > fillR + 0.25f) continue;
                for (int ix = 0; ix < GRID; ++ix) {
                    float wx = (static_cast<float>(ix) + 0.5f) * cellSize();
                    float dx = wrapDelta(v.pos.x, wx, worldSize);
                    if (dx * dx + dz * dz < fillR * fillR) {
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
    }
    waterDirty = true;
    waterFlowTimer = 0.0f;
    waterSpeed_.fill(0.0f);
    ++terrainVersion;
    recomputeMaxSurfaceHeight();
    markAllFlowTilesActive();
    return true;
}

} // namespace ll
