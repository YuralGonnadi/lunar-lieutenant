#include "GameState.h"
#include "../core/JsonMini.h"
#include <algorithm>
#include <cmath>
#include <cstring>
#include <queue>
#include <unordered_set>

namespace ll {

namespace {

inline float v3dot(const Vec3& a, const Vec3& b) {
    return a.x * b.x + a.y * b.y + a.z * b.z;
}

inline Vec3 v3cross(const Vec3& a, const Vec3& b) {
    return {a.y * b.z - a.z * b.y, a.z * b.x - a.x * b.z, a.x * b.y - a.y * b.x};
}

inline float v3lenSq(const Vec3& a) {
    return a.x * a.x + a.y * a.y + a.z * a.z;
}

inline int findShieldPanel(const Vec3& unitDir) {
    int bestTri = -1;
    float bestT = 1e30f;
    for (int i = 0; i < SHIELD_PANEL_COUNT; ++i) {
        const auto& p = SHIELD_DOME_PANELS[i];
        const Vec3 v0{p.v0[0], p.v0[1], p.v0[2]};
        const Vec3 v1{p.v1[0], p.v1[1], p.v1[2]};
        const Vec3 v2{p.v2[0], p.v2[1], p.v2[2]};
        const Vec3 e1{v1.x - v0.x, v1.y - v0.y, v1.z - v0.z};
        const Vec3 e2{v2.x - v0.x, v2.y - v0.y, v2.z - v0.z};
        const Vec3 h = v3cross(unitDir, e2);
        const float det = v3dot(e1, h);
        if (std::fabs(det) < 1e-6f) continue;
        const float invDet = 1.0f / det;
        const Vec3 s{-v0.x, -v0.y, -v0.z};
        const float u = invDet * v3dot(s, h);
        if (u < -1e-4f || u > 1.0001f) continue;
        const Vec3 q = v3cross(s, e1);
        const float v = invDet * v3dot(unitDir, q);
        if (v < -1e-4f || u + v > 1.0001f) continue;
        const float t = invDet * v3dot(e2, q);
        if (t > 0.0f && t < bestT) {
            bestT = t;
            bestTri = i;
        }
    }
    if (bestTri >= 0) return bestTri;
    // Fallback for shared-edge grazes: pick panel center most aligned with unitDir
    int fallback = 0;
    float bestDot = -2.0f;
    for (int i = 0; i < SHIELD_PANEL_COUNT; ++i) {
        const auto& c = SHIELD_DOME_PANELS[i].center;
        const float d = unitDir.x * c[0] + unitDir.y * c[1] + unitDir.z * c[2];
        if (d > bestDot) {
            bestDot = d;
            fallback = i;
        }
    }
    return fallback;
}

inline bool intersectSegmentUnitSphereEntry(const Vec3& a, const Vec3& b, float& outT) {
    const Vec3 d{b.x - a.x, b.y - a.y, b.z - a.z};
    const float qa = v3dot(d, d);
    if (qa < 1e-8f) return false;
    const float qb = 2.0f * v3dot(a, d);
    const float qc = v3dot(a, a) - 1.0f;
    const float disc = qb * qb - 4.0f * qa * qc;
    if (disc < 0.0f) return false;
    const float sqrtD = std::sqrt(disc);
    const float inv2a = 0.5f / qa;
    const float t0 = (-qb - sqrtD) * inv2a;
    if (t0 >= 0.0f && t0 <= 1.0f) {
        const Vec3 hit{a.x + d.x * t0, a.y + d.y * t0, a.z + d.z * t0};
        if (v3dot(hit, d) < 0.0f) {
            outT = t0;
            return true;
        }
    }
    // Outside-to-inside fallback when numerical drift places endpoint right on the shell
    if (v3dot(a, a) > 1.0f && v3dot(b, b) <= 1.0f) {
        outT = clampf(t0, 0.0f, 1.0f);
        return true;
    }
    return false;
}

inline void collapseFloatingShieldPanels(Entity& sh) {
    std::array<uint8_t, SHIELD_PANEL_COUNT> visited{};
    std::queue<int> q;
    for (int i = 0; i < SHIELD_PANEL_COUNT; ++i) {
        if (SHIELD_DOME_PANELS[i].isBaseRim && sh.panelHp[i] > 0) {
            visited[i] = 1;
            q.push(i);
        }
    }
    while (!q.empty()) {
        const int cur = q.front();
        q.pop();
        for (int k = 0; k < 3; ++k) {
            const int nb = SHIELD_DOME_PANELS[cur].neighbors[k];
            if (nb >= 0 && nb < SHIELD_PANEL_COUNT && !visited[nb] && sh.panelHp[nb] > 0) {
                visited[nb] = 1;
                q.push(nb);
            }
        }
    }
    for (int i = 0; i < SHIELD_PANEL_COUNT; ++i) {
        if (sh.panelHp[i] > 0 && !visited[i]) {
            sh.panelHp[i] = 0;
            sh.panelRegenTurns[i] = static_cast<uint8_t>(SHIELD_PANEL_REGEN_TURNS);
        }
    }
}

inline void damageShieldPanel(Entity& sh, int pid, int dmg, bool splashNeighbors) {
    if (pid < 0 || pid >= SHIELD_PANEL_COUNT) return;
    if (sh.panelHp[pid] > 0) {
        int nhp = static_cast<int>(sh.panelHp[pid]) - dmg;
        sh.panelHp[pid] = static_cast<uint8_t>(std::max(0, nhp));
        sh.panelRegenTurns[pid] = static_cast<uint8_t>(SHIELD_PANEL_REGEN_TURNS);
    }
    if (splashNeighbors) {
        for (int k = 0; k < 3; ++k) {
            const int nb = SHIELD_DOME_PANELS[pid].neighbors[k];
            if (nb >= 0 && nb < SHIELD_PANEL_COUNT && sh.panelHp[nb] > 0) {
                sh.panelHp[nb] = static_cast<uint8_t>(std::max(0, static_cast<int>(sh.panelHp[nb]) - 1));
                sh.panelRegenTurns[nb] = static_cast<uint8_t>(SHIELD_PANEL_REGEN_TURNS);
            }
        }
    }
    collapseFloatingShieldPanels(sh);
}

inline float shieldPylonClearance(UnitType t) {
    if (t == UnitType::CommandCore || t == UnitType::RedundancyHub) return 2.25f;
    switch (t) {
        case UnitType::Flak:
        case UnitType::Tower:
        case UnitType::Collector:
        case UnitType::Shield:
        case UnitType::Cannon:
        case UnitType::Hub:
        case UnitType::Pylon:
        case UnitType::Capacitor:
        case UnitType::DroneBay:
        case UnitType::MortarHub:
            return 1.65f;
        case UnitType::Bridge:
        case UnitType::Mine:
        case UnitType::Crawler:
            return 1.20f;
        default:
            return 0.0f;
    }
}

inline float wrapAngle0ToTau(float a) {
    float r = std::fmod(a, TAU);
    if (r < 0.0f) r += TAU;
    return r;
}

inline Vec2 shieldPylonWorldXZ(const Entity& sh, int k, float worldSize) {
    constexpr float DOME_RX = 10.5f;
    const float ang = sh.pylonAngles[k];
    return {
        wrapCoord(sh.pos.x + std::cos(ang) * DOME_RX, worldSize),
        wrapCoord(sh.pos.y + std::sin(ang) * DOME_RX, worldSize)
    };
}

inline void initShieldPylons(Entity& sh, const std::vector<Entity>& entities, const std::vector<PlayerState>& players, float worldSize) {
    const int facId = (sh.ownerId >= 0 && sh.ownerId < static_cast<int>(players.size())) ? players[sh.ownerId].cfg.factionId : 0;
    const int targetCount = (facId == 0) ? 6 : 8; // Ironworks = 6 triangular pylons, Biosphere & others = 8 coils
    constexpr float DOME_RX = 10.5f;
    const float halfSectorDeg = 180.0f / static_cast<float>(targetCount);
    std::vector<float> offsetsDeg;
    offsetsDeg.reserve(16);
    offsetsDeg.push_back(0.0f);
    for (int s = 1; s <= 7; ++s) {
        const float d = halfSectorDeg * (static_cast<float>(s) / 8.0f);
        offsetsDeg.push_back(d);
        offsetsDeg.push_back(-d);
    }
    offsetsDeg.push_back(halfSectorDeg);

    std::vector<float> bestAngles;
    for (float deg : offsetsDeg) {
        const float offRad = deg * (PI / 180.0f);
        std::vector<float> clearAngles;
        clearAngles.reserve(targetCount);
        for (int k = 0; k < targetCount; ++k) {
            const float ang = wrapAngle0ToTau(static_cast<float>(k) * (TAU / static_cast<float>(targetCount)) + offRad);
            const Vec2 ptXZ{
                wrapCoord(sh.pos.x + std::cos(ang) * DOME_RX, worldSize),
                wrapCoord(sh.pos.y + std::sin(ang) * DOME_RX, worldSize)
            };
            bool blocked = false;
            for (const auto& other : entities) {
                if (!other.alive || other.id == sh.id) continue;
                const float clr = shieldPylonClearance(other.type);
                if (clr <= 0.0f) continue;
                if (wrapDist2D(ptXZ, other.pos, worldSize) < clr) {
                    blocked = true;
                    break;
                }
            }
            if (!blocked) clearAngles.push_back(ang);
        }
        if (static_cast<int>(clearAngles.size()) == targetCount) {
            bestAngles = std::move(clearAngles);
            break;
        }
        if (clearAngles.size() > bestAngles.size()) {
            bestAngles = std::move(clearAngles);
        }
    }
    if (bestAngles.size() < 2) {
        bestAngles.clear();
        for (int k = 0; k < targetCount; ++k) {
            bestAngles.push_back(wrapAngle0ToTau(static_cast<float>(k) * (TAU / static_cast<float>(targetCount))));
        }
    }
    std::sort(bestAngles.begin(), bestAngles.end());
    sh.pylonCount = std::min(Entity::MAX_SHIELD_PYLONS, static_cast<int>(bestAngles.size()));
    sh.pylonAngles.fill(0.0f);
    sh.pylonKnockedOut.fill(0);
    sh.pylonEmpTurns.fill(0);
    for (int i = 0; i < sh.pylonCount; ++i) {
        sh.pylonAngles[i] = bestAngles[i];
    }
}

inline bool isPylonOffline(const Entity& sh, int k) {
    return (sh.pylonKnockedOut[k] != 0) || (sh.pylonEmpTurns[k] > 0);
}

inline bool hasAnyOfflinePylon(const Entity& sh) {
    for (int k = 0; k < sh.pylonCount; ++k) {
        if (isPylonOffline(sh, k)) return true;
    }
    return false;
}

inline bool isShieldPanelPoweredByPylons(const Entity& sh, int pid, bool checkPylons) {
    if (!checkPylons || sh.pylonCount < 2) return true;
    const auto& c = SHIELD_DOME_PANELS[pid].center;
    const float cosY = std::cos(sh.yaw);
    const float sinY = std::sin(sh.yaw);
    const float wx = c[0] * cosY + c[2] * sinY;
    const float wz = -c[0] * sinY + c[2] * cosY;
    const float pAng = wrapAngle0ToTau(std::atan2(wz, wx));
    const int n = sh.pylonCount;
    int m = n - 1;
    for (int i = 0; i < n; ++i) {
        if (pAng >= sh.pylonAngles[i]) {
            m = i;
        } else {
            break;
        }
    }
    const int nextM = (m + 1) % n;
    return (!isPylonOffline(sh, m) && !isPylonOffline(sh, nextM));
}

inline uint8_t effectiveShieldPanelHp(const Entity& sh, int pid, bool panelDestr, bool checkPylons) {
    if (checkPylons && !isShieldPanelPoweredByPylons(sh, pid, true)) return 0;
    if (panelDestr) return sh.panelHp[pid];
    return static_cast<uint8_t>(SHIELD_PANEL_MAX_HP);
}

} // namespace

void GameState::startMatch(const MatchConfig& cfg) {
    config = cfg;
    if (!cfg.customMapPath.empty() && terrain.loadMap(cfg.customMapPath)) {
        config.biomeId = terrain.biomeId;
        config.worldSize = terrain.worldSize;
        config.mapType = terrain.mapType;
        terrain.resetDamage();
    } else {
        terrain.generate(cfg.seed, cfg.biomeId, cfg.worldSize, "", cfg.mapType, cfg.geothermalVents);
    }

    players.clear();
    entities.clear();
    projectiles.clear();
    explosions.clear();
    beams.clear();
    particles.clear();
    flareZones.clear();
    burningTethers.clear();
    extraTetherLinks.clear();
    pendingAudio.clear();
    weather = WeatherState{};
    {
        XorShift64 wRng(static_cast<uint64_t>(cfg.seed) ^ 0x57454154484552ULL);
        weather.nextWeatherGen = 3 + wRng.rangeInt(0, 2); // First cataclysm on gen 3, 4, or 5
    }
    lastEventNotice.clear();

    nextEntityId = 1;
    nextProjId = 1;
    nextCmdSeq = 1;
    ++stateVersion;
    staticFogCacheValid_ = false;
    teamFogSlotCount_ = 0;
    playerFogEpoch_.fill(0);
    entityIdToIdx_.clear();
    entityIdToIdxCount_ = 0;
    bridgeEntityIdxs_.clear();
    lastEntityTerrainVer_ = 0;
    lastTetherWaterVer_ = 0;
    roundNumber = 1;
    winnerId = -1;
    winnerTeam = -1;
    phase = Phase::PlayerAim;

    replay.config = cfg;
    replay.commands.clear();

    for (int i = 0; i < 8; ++i) {
        if (cfg.players[i].kind == PlayerKind::Off) continue;
        PlayerState ps;
        ps.id = static_cast<int>(players.size());
        ps.cfg = cfg.players[i];
        if (ps.cfg.rosterSlot < 0) ps.cfg.rosterSlot = i;
        ps.energy = STARTING_ENERGY; // Exact 11E start
        ps.pendingReclaim = 0;
        ps.passedRound = false;
        ps.alive = true;
        if (!cfg.fogEnabled) {
            ps.fog.assign(Terrain::GRID * Terrain::GRID, 1.0f);
        }

        Vec2 sp = terrain.spawnPoints[i % terrain.spawnPoints.size()];
        Entity core;
        core.id = nextEntityId++;
        core.type = UnitType::CommandCore;
        core.ownerId = ps.id;
        core.parentId = -1;
        core.pos = sp;
        core.y = terrain.heightAt(sp.x, sp.y);
        core.yaw = (i * 1.1f);
        core.hp = GameData::instance().unit(UnitType::CommandCore).maxHp;
        core.maxHp = core.hp;
        core.buildAnim = 1.0f;
        core.alive = true;
        ps.coreEntityId = core.id;

        entities.push_back(core);
        players.push_back(std::move(ps));
    }

    if (players.empty()) {
        PlayerState fallback;
        fallback.id = 0;
        fallback.cfg.kind = PlayerKind::Human;
        fallback.energy = STARTING_ENERGY;
        fallback.fog.assign(Terrain::GRID * Terrain::GRID, 1.0f);
        players.push_back(fallback);
    }

    currentTurnPlayer = 0;
    generationLeadPlayer = 0;
    updateWind();
    recomputeAllFog();
    turnClock = config.turnTimeSec > 0 ? static_cast<float>(config.turnTimeSec) : 9999.0f;
    pendingAudio.push_back({"bridge_welcome", "", -1});
}

void GameState::updateWind() {
    if (config.windMode == 0) {
        solarWind = {0.0f, 0.0f};
        return;
    }
    XorShift64 rng(static_cast<uint64_t>(config.seed) ^ (static_cast<uint64_t>(roundNumber) * 0x9E3779B9ULL));
    float ang = rng.range(0.0f, TAU);
    float mag = (config.windMode == 1) ? rng.range(1.2f, 4.2f) : rng.range(4.5f, 9.2f);
    solarWind = {std::cos(ang) * mag, std::sin(ang) * mag};
}

void GameState::syncEntityIdIndex() const {
    if (entityIdToIdxCount_ == entities.size()) return;
    if (entityIdToIdxCount_ > entities.size()) {
        entityIdToIdx_.clear();
        bridgeEntityIdxs_.clear();
        entityIdToIdxCount_ = 0;
    }
    for (size_t i = entityIdToIdxCount_; i < entities.size(); ++i) {
        int id = entities[i].id;
        if (id >= 0) {
            if (static_cast<size_t>(id) >= entityIdToIdx_.size()) {
                entityIdToIdx_.resize(static_cast<size_t>(id) + 32, -1);
            }
            entityIdToIdx_[static_cast<size_t>(id)] = static_cast<int>(i);
        }
        if (entities[i].type == UnitType::Bridge) {
            bridgeEntityIdxs_.push_back(i);
        }
    }
    entityIdToIdxCount_ = entities.size();
}

const Entity* GameState::findAnyEntityById(int id) const {
    syncEntityIdIndex();
    if (id < 0 || static_cast<size_t>(id) >= entityIdToIdx_.size()) return nullptr;
    int idx = entityIdToIdx_[static_cast<size_t>(id)];
    return (idx >= 0 && static_cast<size_t>(idx) < entities.size()) ? &entities[static_cast<size_t>(idx)] : nullptr;
}

const Entity* GameState::findEntity(int id) const {
    syncEntityIdIndex();
    if (id < 0 || static_cast<size_t>(id) >= entityIdToIdx_.size()) return nullptr;
    int idx = entityIdToIdx_[static_cast<size_t>(id)];
    if (idx < 0 || static_cast<size_t>(idx) >= entities.size()) return nullptr;
    const auto& e = entities[static_cast<size_t>(idx)];
    return e.alive ? &e : nullptr;
}

Entity* GameState::findEntityMut(int id) {
    syncEntityIdIndex();
    if (id < 0 || static_cast<size_t>(id) >= entityIdToIdx_.size()) return nullptr;
    int idx = entityIdToIdx_[static_cast<size_t>(id)];
    if (idx < 0 || static_cast<size_t>(idx) >= entities.size()) return nullptr;
    auto& e = entities[static_cast<size_t>(idx)];
    return e.alive ? &e : nullptr;
}

int GameState::activeHumanCount() const {
    int c = 0;
    for (const auto& p : players) if (p.alive && p.cfg.kind == PlayerKind::Human) ++c;
    return c;
}

int GameState::firstHumanId() const {
    for (const auto& p : players) if (p.cfg.kind == PlayerKind::Human) return p.id;
    return 0;
}

std::vector<int> GameState::validLaunchers(int playerId) const {
    std::vector<int> out;
    for (const auto& e : entities) {
        if (!e.alive || e.ownerId != playerId || e.empTurns > 0 || e.virusTurns > 0) continue;
        if (GameData::instance().unit(e.type).isLauncher) out.push_back(e.id);
    }
    return out;
}

bool GameState::canLaunchUnit(int playerId, int launcherId, UnitType t, std::string* outErr) const {
    if (phase != Phase::PlayerAim || playerId != currentTurnPlayer) {
        if (outErr) *outErr = "Not your turn";
        return false;
    }
    if (playerId < 0 || playerId >= static_cast<int>(players.size()) || !players[playerId].alive) {
        if (outErr) *outErr = "Inactive commander";
        return false;
    }
    const auto* e = findEntity(launcherId);
    if (!e || e->ownerId != playerId || !GameData::instance().unit(e->type).isLauncher) {
        if (outErr) *outErr = "Select an active Hub or Bridge";
        return false;
    }
    if (e->empTurns > 0 || e->virusTurns > 0) {
        if (outErr) *outErr = e->virusTurns > 0 ? "Launcher offline (Virus)" : "Launcher offline (EMP)";
        return false;
    }
    const UnitDef& lDef = GameData::instance().unit(e->type);
    const UnitDef& def = GameData::instance().unit(t);
    if (t == UnitType::CommandCore) {
        if (outErr) *outErr = "Cannot build Command Hub";
        return false;
    }
    if (def.cost == 5 && !config.enable5eUnits) {
        if (outErr) *outErr = "5E playtest units disabled";
        return false;
    }
    if ((t == UnitType::RedundancyHub || t == UnitType::ConnectionLine) && !config.enableRedundancyHub) {
        if (outErr) *outErr = "Redundancy Hub disabled in match config";
        return false;
    }
    if (t == UnitType::ConnectionLine && e->type != UnitType::RedundancyHub) {
        if (outErr) *outErr = "Only a Redundancy Hub can launch Connection Lines";
        return false;
    }
    // Weapons-only hubs (Offense Hub, Siege Mortar Hub) can ONLY launch weapons
    if (!lDef.canBuildStructures && !def.isWeapon) {
        if (outErr) *outErr = lDef.name + " can only launch weapons";
        return false;
    }
    if (players[playerId].energy < def.cost) {
        if (outErr) *outErr = "Insufficient Energy (need " + std::to_string(def.cost) + ")";
        return false;
    }
    return true;
}

Vec3 GameState::computeLaunchVelocity(int launcherId, float aimAngleRad, float power01, UnitType payloadType) const {
    return computeLaunchVelocityForEntity(findEntity(launcherId), aimAngleRad, power01, payloadType);
}

Vec3 GameState::computeLaunchVelocityForEntity(const Entity* e, float aimAngleRad, float power01, UnitType payloadType) const {
    float rangeMax = 26.0f;
    if (e) rangeMax = GameData::instance().unit(e->type).launchRange;
    const UnitDef& pDef = GameData::instance().unit(payloadType);
    float p = clampf(power01, 0.12f, 1.0f);

    // Custom weight per item (lighter items fly further, heavier structures fly shorter);
    // Flare engages its rocket thruster to fly 75% further in the exact same flight time!
    bool isFlare = (payloadType == UnitType::Flare);
    float weightMult = isFlare ? 1.0f : (1.0f / std::max(0.45f, pDef.weight));
    float baseTargetDist = lerpf(3.8f, rangeMax * weightMult, p);

    bool isMortar = (e && e->type == UnitType::MortarHub);
    float baseElev = isMortar ? 1.05f : (PI * 0.25f); // 60 deg steep mortar arc vs 45 deg standard
    float maxElev  = isMortar ? 1.32f : 1.26f;
    float elevRad  = baseElev;
    if (e && payloadType != UnitType::BunkerBuster) {
        float launchY = e->y + 1.3f;
        float dirX = std::cos(aimAngleRad);
        float dirZ = std::sin(aimAngleRad);
        static constexpr float sampleDists[5] = {1.8f, 3.4f, 5.2f, 7.5f, 10.0f};
        float maxWallSlope = 0.0f;
        for (float d : sampleDists) {
            float sx = wrapCoord(e->pos.x + dirX * d, terrain.worldSize);
            float sz = wrapCoord(e->pos.y + dirZ * d, terrain.worldSize);
            float sh = terrain.heightAt(sx, sz);
            float slope = (sh + 0.70f - launchY) / d;
            if (slope > maxWallSlope) maxWallSlope = slope;
        }
        float wallFactor = smoothstep(0.45f, 1.85f, maxWallSlope);
        float desiredWallElev = std::max(baseElev, std::atan(std::max(0.0f, maxWallSlope) * 1.28f) + 0.14f);
        float elevFromWall = lerpf(baseElev, desiredWallElev, wallFactor);
        float elevFromDepth = baseElev + smoothstep(-0.5f, -4.5f, e->y) * 0.36f;
        elevRad = clampf(std::max(elevFromWall, elevFromDepth), baseElev, maxElev);
    }

    float sin2e = std::max(0.32f, std::sin(2.0f * elevRad));
    float targetDist = isMortar ? baseTargetDist : (baseTargetDist * lerpf(1.0f, sin2e, 0.55f));
    float speed = std::sqrt(targetDist * GRAVITY / sin2e);
    float horiz = speed * std::cos(elevRad) * (isFlare ? 2.625f : 1.0f);
    float vert  = speed * std::sin(elevRad);
    return {std::cos(aimAngleRad) * horiz, vert, std::sin(aimAngleRad) * horiz};
}

BallisticSimResult GameState::simulateBallisticPath(
    int launcherId, float aimAngleRad, float power01, UnitType payloadType, bool recordPoints, int maxSteps) const {
    BallisticSimResult res;
    const auto* e = findEntity(launcherId);
    if (!e) return res;

    Vec3 vel = computeLaunchVelocityForEntity(e, aimAngleRad, power01, payloadType);
    const bool isTsar = (payloadType == UnitType::BunkerBuster);
    Vec3 pos = isTsar
        ? Vec3{e->pos.x, e->y - 0.65f, e->pos.y}
        : Vec3{e->pos.x, e->y + 1.3f, e->pos.y};
    if (isTsar) vel.y = -std::abs(vel.y);

    const bool isStruct = !GameData::instance().unit(payloadType).isWeapon &&
                          payloadType != UnitType::Repair && payloadType != UnitType::Reclaim &&
                          payloadType != UnitType::Flare && payloadType != UnitType::Thumper &&
                          payloadType != UnitType::Mine;
    const float ws = terrain.worldSize;
    const float highClearanceY = terrain.maxSurfaceHeight + 0.25f;
    constexpr float dt = 1.0f / 60.0f;
    float age = 0.0f;

    Vec2 flareTargetXZ{};
    if (payloadType == UnitType::Flare) {
        float tFlight = (2.0f * std::max(0.1f, vel.y)) / GRAVITY;
        flareTargetXZ = {wrapCoord(pos.x + vel.x * tFlight, ws),
                         wrapCoord(pos.z + vel.z * tFlight, ws)};
    }

    if (recordPoints) {
        res.points.reserve(static_cast<size_t>(std::min(maxSteps + 1, 384)));
        res.points.push_back(pos);
    }

    for (int step = 0; step < maxSteps; ++step) {
        age += dt;
        if (isTsar) {
            vel.y += GRAVITY * dt;
            pos += vel * dt;
            pos.x = wrapCoord(pos.x, ws);
            pos.z = wrapCoord(pos.z, ws);
            if (age >= 0.25f && vel.y > 0.0f) {
                float surfH = terrain.heightAt(pos.x, pos.z);
                if (pos.y >= surfH) {
                    pos.y = surfH;
                    if (recordPoints) res.points.push_back(pos);
                    res.landedXZ = {pos.x, pos.z};
                    res.landedPos = pos;
                    res.hitSurface = true;
                    return res;
                }
            }
            if (recordPoints) res.points.push_back(pos);
            continue;
        }

        vel.x += solarWind.x * WIND_ACCEL_SCALE * dt;
        vel.z += solarWind.y * WIND_ACCEL_SCALE * dt;
        vel.y -= GRAVITY * dt;
        pos += vel * dt;
        pos.x = wrapCoord(pos.x, ws);
        pos.z = wrapCoord(pos.z, ws);

        if (payloadType == UnitType::Scout) {
            if (vel.y <= 0.0f) {
                float objY = balloonObjectiveYAt(pos.x, pos.z);
                if (pos.y <= objY) {
                    pos.y = objY;
                    if (recordPoints) res.points.push_back(pos);
                    res.landedXZ = {pos.x, pos.z};
                    res.landedPos = pos;
                    res.hitSurface = true;
                    return res;
                }
            }
            if (recordPoints) res.points.push_back(pos);
            continue;
        }

        if (payloadType == UnitType::Flare) {
            Vec2 p2{pos.x, pos.z};
            if ((vel.y <= 0.4f && age >= 0.35f) || wrapDistSq2D(p2, flareTargetXZ, ws) <= 2.25f) {
                if (recordPoints) res.points.push_back(pos);
                res.landedXZ = {pos.x, pos.z};
                res.landedPos = pos;
                res.hitSurface = true;
                return res;
            }
            if (recordPoints) res.points.push_back(pos);
            continue;
        }

        if (step > 3 && pos.y <= highClearanceY) {
            float h = terrain.heightAt(pos.x, pos.z);
            bool overBridge = isSupportedByBridge({pos.x, pos.z});
            if (terrain.isUnderwater(pos.x, pos.z)) {
                if (payloadType == UnitType::Bridge || (!isStruct && !overBridge)) {
                    h = std::max(h, terrain.liquidSurfaceAt(pos.x, pos.z));
                } else if (overBridge && payloadType != UnitType::Scout && payloadType != UnitType::BunkerBuster) {
                    h = std::max(h, terrain.liquidSurfaceAt(pos.x, pos.z) + 0.18f);
                }
            } else if (isStruct && payloadType != UnitType::Bridge && payloadType != UnitType::Scout &&
                       payloadType != UnitType::BunkerBuster && overBridge) {
                h = std::max(h, terrain.liquidSurfaceAt(pos.x, pos.z) + 0.18f);
            }

            if (pos.y <= h) {
                pos.y = h;
                if (recordPoints) res.points.push_back(pos);
                res.landedXZ = {pos.x, pos.z};
                res.landedPos = pos;
                res.hitSurface = true;
                if (vel.y > 0.0f) res.hitWallEarly = true;
                return res;
            }
        }
        if (recordPoints) res.points.push_back(pos);
    }

    res.landedXZ = {pos.x, pos.z};
    res.landedPos = pos;
    return res;
}

std::vector<Vec3> GameState::previewArc(int launcherId, float aimAngleRad, float power01, int steps, UnitType payloadType) const {
    BallisticSimResult simRes = simulateBallisticPath(launcherId, aimAngleRad, power01, payloadType, true, 360);
    if (simRes.points.empty() || steps <= 0) return simRes.points;
    if (static_cast<int>(simRes.points.size()) <= steps + 1) return simRes.points;

    std::vector<Vec3> sampled;
    sampled.reserve(static_cast<size_t>(steps + 1));
    size_t lastIdx = simRes.points.size() - 1;
    for (int i = 0; i <= steps; ++i) {
        size_t idx = (static_cast<size_t>(i) * lastIdx) / static_cast<size_t>(steps);
        sampled.push_back(simRes.points[idx]);
    }
    return sampled;
}

static float distPtSeg2D(Vec2 p, Vec2 a, Vec2 b) {
    Vec2 ab = b - a;
    float l2 = ab.lenSq();
    if (l2 < 1e-6f) return (p - a).len();
    float t = clampf(dot(p - a, ab) / l2, 0.0f, 1.0f);
    return (p - (a + ab * t)).len();
}

static bool segsIntersectOrClose2D(Vec2 a, Vec2 b, Vec2 c, Vec2 d, float minClearance) {
    auto ccw = [](Vec2 u, Vec2 v, Vec2 w) {
        return (v.x - u.x) * (w.y - u.y) - (v.y - u.y) * (w.x - u.x);
    };
    float d1 = ccw(c, d, a), d2 = ccw(c, d, b);
    float d3 = ccw(a, b, c), d4 = ccw(a, b, d);
    if (((d1 > 0 && d2 < 0) || (d1 < 0 && d2 > 0)) &&
        ((d3 > 0 && d4 < 0) || (d3 < 0 && d4 > 0))) {
        return true;
    }
    if (distPtSeg2D(c, a, b) < minClearance || distPtSeg2D(d, a, b) < minClearance ||
        distPtSeg2D(a, c, d) < minClearance || distPtSeg2D(b, c, d) < minClearance) {
        return true;
    }
    return false;
}

bool GameState::isSupportedByBridge(Vec2 pos) const {
    syncEntityIdIndex();
    if (bridgeEntityIdxs_.empty()) return false;
    const float ws = terrain.worldSize;
    constexpr float maxDistSq = 3.2f * 3.2f;
    for (size_t idx : bridgeEntityIdxs_) {
        const auto& e = entities[idx];
        if (e.alive && wrapDistSq2D(e.pos, pos, ws) <= maxDistSq) return true;
    }
    return false;
}

bool GameState::tetherCrossesWater(Vec2 a, Vec2 b) const {
    float ws = terrain.worldSize;
    Vec2 delta = wrapDelta2D(a, b, ws);
    float segLen = delta.len();
    if (segLen < 1e-4f) return false;
    // Bridges give bounded grace (~6.5u unsupported water vs 3.5u baseline) so
    // shore/bridge gaps forgive slight misses without letting tethers cross huge oceans.
    float maxUnsupportedWater = (isSupportedByBridge(a) || isSupportedByBridge(b)) ? 6.5f : 3.5f;
    const int steps = 48;
    float stepLen = segLen / static_cast<float>(steps);
    float unsupportedWaterLen = 0.0f;
    for (int i = 1; i <= steps; ++i) {
        float t = static_cast<float>(i) / static_cast<float>(steps);
        float px = wrapCoord(a.x + delta.x * t, ws);
        float pz = wrapCoord(a.y + delta.y * t, ws);
        if (terrain.waterDepthAt(px, pz) > 0.14f && !isSupportedByBridge({px, pz})) {
            unsupportedWaterLen += stepLen;
            if (unsupportedWaterLen > maxUnsupportedWater) return true;
        }
    }
    return false;
}

bool GameState::wouldCordCross(int launcherId, Vec2 destPos, std::string* outReason) const {
    const Entity* launcher = findEntity(launcherId);
    if (!launcher || !launcher->alive) {
        if (outReason) *outReason = "No active launcher";
        return true;
    }
    float ws = terrain.worldSize;
    Vec2 B = wrapDelta2D(launcher->pos, destPos, ws);
    float bLen = B.len();
    if (bLen < 0.25f) {
        if (outReason) *outReason = "Destination too close";
        return true;
    }
    float maxR = GameData::instance().unit(launcher->type).launchRange;
    if (bLen > maxR + 2.2f) {
        if (outReason) *outReason = "Tether overstretched";
        return true;
    }
    if (tetherCrossesWater(launcher->pos, destPos)) {
        if (outReason) *outReason = "Water blocks tether";
        return true;
    }

    for (const auto& e : entities) {
        if (!e.alive || e.parentId < 0) continue;
        const Entity* par = findEntity(e.parentId);
        if (!par || !par->alive) continue;

        if (par->id == launcherId || e.id == launcherId) {
            Vec2 other = (par->id == launcherId)
                ? wrapDelta2D(launcher->pos, e.pos, ws)
                : wrapDelta2D(launcher->pos, par->pos, ws);
            if (other.lenSq() > 0.04f) {
                float cosAng = dot(B.normalized(), other.normalized());
                if (cosAng > 0.970f) {
                    if (outReason) *outReason = "Tether overlaps existing line";
                    return true;
                }
            }
        } else {
            Vec2 midWorld{wrapCoord(launcher->pos.x + B.x * 0.5f, ws),
                          wrapCoord(launcher->pos.y + B.y * 0.5f, ws)};
            Vec2 C = wrapDelta2D(midWorld, par->pos, ws) + B * 0.5f;
            Vec2 D = C + wrapDelta2D(par->pos, e.pos, ws);
            if (segsIntersectOrClose2D({0.0f, 0.0f}, B, C, D, 0.45f)) {
                if (outReason) *outReason = "Tether crossed existing line";
                return true;
            }
        }
    }

    for (const auto& k : entities) {
        if (!k.alive || k.id == launcherId || k.type == UnitType::Scout || k.type == UnitType::Flare || k.type == UnitType::Bridge) continue;
        Vec2 P = wrapDelta2D(launcher->pos, k.pos, ws);
        if (distPtSeg2D(P, {0.0f, 0.0f}, B) < 1.35f) {
            if (outReason) *outReason = "Tether blocked by structure";
            return true;
        }
    }
    return false;
}

AimBlockInfo GameState::checkAimBlock(int launcherId, UnitType t, float aimAngleRad) const {
    AimBlockInfo info;
    const UnitDef& def = GameData::instance().unit(t);
    if (!def.requiresTether) return info;

    const Entity* launcher = findEntity(launcherId);
    if (!launcher || !launcher->alive) {
        info.blocked = true;
        info.reason = "NO ACTIVE LAUNCHER";
        return info;
    }

    float ws = terrain.worldSize;
    float maxR = GameData::instance().unit(launcher->type).launchRange;
    Vec2 dir{std::cos(aimAngleRad), std::sin(aimAngleRad)};
    Vec2 rayEnd = dir * maxR;
    Vec2 midWorld{wrapCoord(launcher->pos.x + rayEnd.x * 0.5f, ws),
                  wrapCoord(launcher->pos.y + rayEnd.y * 0.5f, ws)};

    float bestHardDist = 1e9f;
    float bestWarnDist = 1e9f;

    auto recordCandidate = [&](bool isHardBlock, float dist, Vec2 pt, int entId, const char* reason) {
        if (isHardBlock) {
            if (!info.blocked || dist < bestHardDist) {
                bestHardDist = dist;
                info.blocked = true;
                info.hasCrossing = true;
                info.blockDist = dist;
                info.blockPoint = pt;
                info.blockEntityId = entId;
                info.reason = reason;
            }
        } else if (!info.blocked && dist < bestWarnDist) {
            bestWarnDist = dist;
            info.hasCrossing = true;
            info.blockDist = dist;
            info.blockPoint = pt;
            info.blockEntityId = entId;
            info.reason = reason;
        }
    };

    // 1. Check all existing conduits (adjacent 14 deg clearance + non-adjacent ray intersection)
    for (const auto& e : entities) {
        if (!e.alive || e.parentId < 0) continue;
        const Entity* par = findEntity(e.parentId);
        if (!par || !par->alive) continue;

        if (par->id == launcherId || e.id == launcherId) {
            Vec2 other = (par->id == launcherId)
                ? wrapDelta2D(launcher->pos, e.pos, ws)
                : wrapDelta2D(launcher->pos, par->pos, ws);
            float otherLen = other.len();
            if (otherLen > 0.2f) {
                Vec2 otherDir = other / otherLen;
                float cosAng = dot(dir, otherDir);
                if (cosAng > 0.970f) {
                    float markD = std::min(3.2f, otherLen * 0.65f);
                    Vec2 pt{wrapCoord(launcher->pos.x + otherDir.x * markD, ws),
                            wrapCoord(launcher->pos.y + otherDir.y * markD, ws)};
                    recordCandidate(true, 3.2f, pt, e.id, "BLOCKED BY ENERGY CONDUIT");
                }
            }
        } else {
            Vec2 C = wrapDelta2D(midWorld, par->pos, ws) + rayEnd * 0.5f;
            Vec2 D = C + wrapDelta2D(par->pos, e.pos, ws);
            Vec2 seg = D - C;
            float bestHitT = 1e9f;

            float denom = dir.x * seg.y - dir.y * seg.x;
            if (std::abs(denom) > 1e-5f) {
                float hitT = (C.x * seg.y - C.y * seg.x) / denom;
                float u = (C.x * dir.y - C.y * dir.x) / denom;
                if (hitT >= 0.2f && hitT <= maxR && u >= -0.02f && u <= 1.02f) {
                    bestHitT = std::min(bestHitT, hitT);
                }
            }
            // Endpoint proximity clearance check along ray
            const Vec2 ends[2] = {C, D};
            for (const Vec2& ep : ends) {
                float proj = dot(ep, dir);
                if (proj >= 0.2f && proj <= maxR) {
                    float lat = std::abs(ep.x * dir.y - ep.y * dir.x);
                    if (lat < 0.45f) bestHitT = std::min(bestHitT, proj);
                }
            }
            if (bestHitT <= maxR) {
                Vec2 pt{wrapCoord(launcher->pos.x + dir.x * bestHitT, ws),
                        wrapCoord(launcher->pos.y + dir.y * bestHitT, ws)};
                bool hard = (bestHitT < 5.0f);
                recordCandidate(hard, bestHitT, pt, e.id, "ENERGY CONDUIT IN PATH");
            }
        }
    }

    // 2. Immediate blocking ground structures (skip sky Recon Balloons)
    for (const auto& k : entities) {
        if (!k.alive || k.id == launcherId || k.type == UnitType::Scout || k.type == UnitType::Flare || k.type == UnitType::Bridge) continue;
        Vec2 P = wrapDelta2D(launcher->pos, k.pos, ws);
        float along = dot(P, dir);
        if (along > 0.2f && along < 3.8f) {
            float lateral = std::abs(P.x * dir.y - P.y * dir.x);
            if (lateral < 1.35f) {
                recordCandidate(true, along, k.pos, k.id, "BLOCKED BY STRUCTURE");
            }
        }
    }

    // 3. Blue water crossing warning along tether ray (purple Energy Pools remain valid!)
    // Single-pass 48-sample check matching tetherCrossesWater() thresholds
    {
        Vec2 aimEnd{wrapCoord(launcher->pos.x + dir.x * maxR, ws),
                    wrapCoord(launcher->pos.y + dir.y * maxR, ws)};
        Vec2 delta = wrapDelta2D(launcher->pos, aimEnd, ws);
        float segLen = delta.len();
        if (segLen >= 1e-4f) {
            float maxUnsupportedWater = (isSupportedByBridge(launcher->pos) || isSupportedByBridge(aimEnd)) ? 6.5f : 3.5f;
            constexpr int steps = 48;
            float stepLen = segLen / static_cast<float>(steps);
            float unsupportedWaterLen = 0.0f;
            bool foundFirst = false;
            float firstD = 0.0f;
            Vec2 firstPt{};
            for (int i = 1; i <= steps; ++i) {
                float t = static_cast<float>(i) / static_cast<float>(steps);
                Vec2 pt{wrapCoord(launcher->pos.x + delta.x * t, ws),
                        wrapCoord(launcher->pos.y + delta.y * t, ws)};
                if (terrain.waterDepthAt(pt.x, pt.y) > 0.14f && !isSupportedByBridge(pt)) {
                    if (!foundFirst) {
                        foundFirst = true;
                        firstD = t * maxR;
                        firstPt = pt;
                    }
                    unsupportedWaterLen += stepLen;
                    if (unsupportedWaterLen > maxUnsupportedWater) {
                        recordCandidate(false, firstD, firstPt, -1, "WATER BLOCKS TETHER");
                        break;
                    }
                }
            }
        }
    }

    return info;
}

bool GameState::executeCommand(const TurnCmd& cmd) {
    if (phase != Phase::PlayerAim || cmd.playerId != currentTurnPlayer) return false;
    lastEventNotice.clear();

    if (cmd.kind == TurnCmd::EndTurn) {
        TurnCmd recorded = cmd;
        recorded.seq = nextCmdSeq++;
        replay.commands.push_back(recorded);
        players[cmd.playerId].passedRound = true;
        ++stateVersion;
        advanceNextTurn();
        return true;
    }

    if (cmd.kind == TurnCmd::RedeemCapacitor) {
        Entity* cap = findEntityMut(cmd.launcherId);
        if (!cap || cap->ownerId != cmd.playerId || cap->type != UnitType::Capacitor ||
            cap->empTurns > 0 || cap->virusTurns > 0 || cap->storedEnergy <= 0) {
            lastEventNotice = "NO STORED ENERGY TO REDEEM";
            pendingAudio.push_back({"ui_error", "", cmd.playerId});
            return false;
        }
        TurnCmd recorded = cmd;
        recorded.seq = nextCmdSeq++;
        replay.commands.push_back(recorded);
        int gained = cap->storedEnergy;
        cap->storedEnergy = 0;
        cap->hitFlash = 0.8f;
        players[cmd.playerId].energy += gained;
        players[cmd.playerId].stats.energyHarvested += gained;
        spawnParticles({cap->pos.x, cap->y + 0.8f, cap->pos.y}, {0.35f, 0.96f, 1.0f}, 20, 6.0f);
        pendingAudio.push_back({"tether_lock", "", cmd.playerId});
        lastEventNotice = "REDEEMED +" + std::to_string(gained) + "E FROM CAPACITOR";
        ++stateVersion;
        advanceNextTurn();
        return true;
    }

    UnitType t = static_cast<UnitType>(clampi(cmd.unitTypeIdx, 1, static_cast<int>(UnitType::Count) - 1));
    std::string err;
    if (!canLaunchUnit(cmd.playerId, cmd.launcherId, t, &err)) {
        lastEventNotice = err;
        pendingAudio.push_back({"ui_error", "", cmd.playerId});
        return false;
    }

    const UnitDef& def = GameData::instance().unit(t);
    if (def.requiresTether) {
        AimBlockInfo blk = checkAimBlock(cmd.launcherId, t, cmd.aimAngleRad);
        if (blk.blocked) {
            lastEventNotice = blk.reason;
            pendingAudio.push_back({"ui_error", "", cmd.playerId});
            return false;
        }
    }

    TurnCmd recorded = cmd;
    recorded.seq = nextCmdSeq++;
    replay.commands.push_back(recorded);

    const Entity* launcher = findEntity(cmd.launcherId);
    players[cmd.playerId].energy -= def.cost;
    players[cmd.playerId].stats.shotsFired += 1;
    if (players[cmd.playerId].energy < 1) {
        players[cmd.playerId].passedRound = true;
    }

    Projectile proj;
    proj.id = nextProjId++;
    proj.type = t;
    proj.ownerId = cmd.playerId;
    proj.launcherId = cmd.launcherId;
    proj.pos = {launcher->pos.x, launcher->y + 1.3f, launcher->pos.y};
    proj.vel = computeLaunchVelocity(cmd.launcherId, cmd.aimAngleRad, cmd.power01, t);
    proj.blastRadius = def.blastRadius;
    proj.damage = def.damage;
    proj.alive = true;
    // Structures & crawlers & mines deploy an entity on landing (Spike is an untethered light orb weapon!)
    proj.createsStructure = (t == UnitType::Bridge || t == UnitType::Mine ||
                             t == UnitType::Flak || t == UnitType::Tower || t == UnitType::Scout ||
                             t == UnitType::Crawler || t == UnitType::Collector || t == UnitType::Shield ||
                             t == UnitType::Cannon || t == UnitType::Hub ||
                             t == UnitType::Pylon || t == UnitType::Capacitor ||
                             t == UnitType::DroneBay || t == UnitType::MortarHub ||
                             t == UnitType::RedundancyHub);
    proj.visionMult = (launcher->type == UnitType::MortarHub) ? 2.0f : 1.0f;
    if (t == UnitType::Spike) {
        // Blinding ball of light: 2x normal projectile LoS in flight only
        proj.visionMult = std::max(proj.visionMult, 2.0f);
    }
    if (t == UnitType::BunkerBuster) {
        // Subterranean Tsar launches directly underground and traces an inverse arc up to the surface!
        proj.underground = true;
        proj.risingUp = true;
        proj.pos = {launcher->pos.x, launcher->y - 0.65f, launcher->pos.y};
        proj.vel.y = -std::abs(proj.vel.y);
    } else if (t == UnitType::Flare) {
        float tFlight = (2.0f * std::max(0.1f, proj.vel.y)) / GRAVITY;
        proj.targetXZ = {wrapCoord(proj.pos.x + proj.vel.x * tFlight, terrain.worldSize),
                         wrapCoord(proj.pos.z + proj.vel.z * tFlight, terrain.worldSize)};
    }
    proj.trail.push_back(proj.pos);
    projectiles.push_back(std::move(proj));

    phase = Phase::ProjectileFlight;
    ++stateVersion;
    if (t == UnitType::Repair) {
        pendingAudio.push_back({"repair_launch", "", cmd.playerId});
    } else if (def.isWeapon) {
        pendingAudio.push_back({"launch_weapon", "", cmd.playerId});
    } else {
        pendingAudio.push_back({"launch_thump", "", cmd.playerId});
    }
    return true;
}

void GameState::forceEndTurn(int playerId) {
    if (playerId != currentTurnPlayer || phase == Phase::GameOver) return;
    players[playerId].passedRound = true;
    ++stateVersion;
    advanceNextTurn();
}

bool GameState::setPlayerKind(int playerId, PlayerKind kind) {
    if (playerId < 0 || playerId >= static_cast<int>(players.size())) return false;
    players[playerId].cfg.kind = kind;
    ++stateVersion;
    return true;
}

void GameState::step(float dt) {
    dt = clampf(dt, 0.0f, 0.05f);
    bool mutated = false;

    if (terrain.waterFlowTimer > 0.0f) {
        bool waterMoved = terrain.stepWaterFlow(dt, 6);
        terrain.waterFlowTimer = std::max(0.0f, terrain.waterFlowTimer - dt);
        if (waterMoved || terrain.terrainVersion != lastTetherWaterVer_) {
            lastTetherWaterVer_ = terrain.terrainVersion;
            for (size_t i = 0; i < players.size(); ++i) {
                if (players[i].alive) recomputeTetherConnectivity(static_cast<int>(i), -1);
            }
        }
        mutated = true;
    }

    if (!flareZones.empty()) {
        for (auto& fz : flareZones) fz.age += dt;
        mutated = true;
    }
    if (!burningTethers.empty()) {
        for (auto& bt : burningTethers) bt.age += dt;
        burningTethers.erase(std::remove_if(burningTethers.begin(), burningTethers.end(),
            [](const BurningTether& bt) { return bt.age >= bt.duration; }), burningTethers.end());
        mutated = true;
    }

    const bool terrainChangedForEnts = (terrain.terrainVersion != lastEntityTerrainVer_);
    lastEntityTerrainVer_ = terrain.terrainVersion;
    for (auto& e : entities) {
        bool freshlyAnimating = false;
        if (e.buildAnim < 1.0f) {
            e.buildAnim = std::min(1.0f, e.buildAnim + dt * 3.8f);
            mutated = true;
            freshlyAnimating = true;
        }
        if (e.hitFlash > 0.0f) {
            e.hitFlash = std::max(0.0f, e.hitFlash - dt * 3.5f);
            mutated = true;
        }
        if (e.domeHitFlash > 0.0f) {
            e.domeHitFlash = std::max(0.0f, e.domeHitFlash - dt * 3.0f);
            mutated = true;
        }
        if ((terrainChangedForEnts || freshlyAnimating) && e.alive) {
            if (e.type == UnitType::Scout) {
                float ny = balloonObjectiveYAt(e.pos.x, e.pos.y);
                if (ny != e.y) { e.y = ny; mutated = true; }
            } else if (e.type == UnitType::Bridge ||
                       (e.type == UnitType::Collector && (e.linkedVentIdx >= 0 || terrain.isInEnergyPool(e.pos.x, e.pos.y)))) {
                float ny = terrain.liquidSurfaceAt(e.pos.x, e.pos.y);
                if (ny != e.y) { e.y = ny; mutated = true; }
            }
        }
    }
    if (!explosions.empty()) {
        for (auto& ex : explosions) ex.age += dt;
        explosions.erase(std::remove_if(explosions.begin(), explosions.end(),
            [](const FxExplosion& ex) { return ex.age >= ex.duration; }), explosions.end());
        mutated = true;
    }
    if (!beams.empty()) {
        for (auto& b : beams) b.age += dt;
        beams.erase(std::remove_if(beams.begin(), beams.end(),
            [](const FxBeam& b) { return b.age >= b.duration; }), beams.end());
        mutated = true;
    }

    if (phase == Phase::PlayerAim) {
        if (config.turnTimeSec > 0) {
            turnClock = std::max(0.0f, turnClock - dt);
            if (autoTimeoutEnabled && turnClock <= 0.0f) {
                turnClock = 0.0f;
                players[currentTurnPlayer].passedRound = true;
                mutated = true;
                advanceNextTurn();
            }
        }
    } else if (phase == Phase::ProjectileFlight) {
        stepProjectiles(dt);
        recomputeAllFog();
        mutated = true;
        bool anyAlive = false;
        for (const auto& p : projectiles) if (p.alive) { anyAlive = true; break; }
        if (!anyAlive) {
            projectiles.clear();
            recomputeAllFog();
            checkVictory();
            if (phase != Phase::GameOver) {
                resolveTimer = 0.45f;
                phase = Phase::ResolveDelay;
            }
        }
    } else if (phase == Phase::ResolveDelay) {
        resolveTimer -= dt;
        mutated = true;
        if (resolveTimer <= 0.0f) {
            advanceNextTurn();
        }
    }

    if (mutated) {
        ++stateVersion;
    }
}

void GameState::checkFlakInterception(Projectile& p, std::vector<Projectile>& newlySpawned) {
    if (!p.alive || p.isAaInterceptor || p.underground) return;

    // Avoid firing duplicate AA interceptors at a projectile already being pursued
    for (const auto& existing : projectiles) {
        if (existing.alive && existing.isAaInterceptor && existing.targetProjId == p.id) return;
    }
    for (const auto& existing : newlySpawned) {
        if (existing.alive && existing.isAaInterceptor && existing.targetProjId == p.id) return;
    }

    Vec2 p2{wrapCoord(p.pos.x, terrain.worldSize), wrapCoord(p.pos.z, terrain.worldSize)};
    Entity* bestFlak = nullptr;
    float bestDist = 15.0f;
    for (auto& e : entities) {
        if (!e.alive || e.type != UnitType::Flak || e.empTurns > 0 || e.virusTurns > 0 || e.aaCooldownCycles > 0) continue;
        if (players[e.ownerId].cfg.team == players[p.ownerId].cfg.team) continue;
        float dist = wrapDist2D(e.pos, p2, terrain.worldSize);
        if (dist <= bestDist && p.pos.y > e.y + 0.6f) {
            bestDist = dist;
            bestFlak = &e;
        }
    }
    if (!bestFlak) return;

    bestFlak->aaCooldownCycles = 2; // Down on attacker's next turn (1x), back up on attacker's 2nd turn (2x)!
    bestFlak->aaTriggeredBy = p.ownerId;
    bestFlak->hitFlash = 0.65f;

    // Launch a real high-speed interceptor missile (2x default Bomb launch speed ~17 u/s = 34 u/s)
    // Launches straight up, then curves 90 degrees to intercept the target projectile!
    Projectile aa;
    aa.id = nextProjId++;
    aa.type = UnitType::Flak;
    aa.isAaInterceptor = true;
    aa.targetProjId = p.id;
    aa.ownerId = bestFlak->ownerId;
    aa.launcherId = bestFlak->id;
    aa.pos = {bestFlak->pos.x, bestFlak->y + 1.45f, bestFlak->pos.y};
    aa.aaCruiseSpeed = 34.0f;
    aa.vel = {0.0f, aa.aaCruiseSpeed, 0.0f};
    aa.aaAscendTimer = 0.0f;
    aa.blastRadius = 1.5f;
    aa.damage = 0;
    aa.alive = true;
    aa.createsStructure = false;
    aa.trail.push_back(aa.pos);
    newlySpawned.push_back(std::move(aa));

    spawnParticles({bestFlak->pos.x, bestFlak->y + 1.45f, bestFlak->pos.y}, {1.0f, 0.78f, 0.35f}, 10, 4.8f);
    pendingAudio.push_back({"missile_whoosh", "", bestFlak->ownerId});
}

void GameState::stepProjectiles(float dt) {
    constexpr int SUBS = 3;
    float subDt = dt / SUBS;
    std::vector<Projectile> newlySpawned;

    for (auto& p : projectiles) {
        if (!p.alive) continue;
        for (int s = 0; s < SUBS && p.alive; ++s) {
            p.age += subDt;

            // Anti-Air Interceptor Missile: launches straight up, then curves 90 degrees to intercept its target
            if (p.isAaInterceptor) {
                p.aaAscendTimer += subDt;
                if (p.age >= 2.5f) {
                    p.alive = false;
                    explosions.push_back({p.pos, 1.3f, 0.0f, 0.25f, {1.0f, 0.65f, 0.30f}});
                    break;
                }
                Projectile* tgt = nullptr;
                for (auto& cand : projectiles) {
                    if (cand.alive && cand.id == p.targetProjId) { tgt = &cand; break; }
                }
                if (!tgt) {
                    // Target already hit/detonated (AA was baited) -> harmless mid-air self-destruct
                    if (p.aaAscendTimer >= 0.16f) {
                        p.alive = false;
                        explosions.push_back({p.pos, 1.4f, 0.0f, 0.28f, {1.0f, 0.70f, 0.35f}});
                        spawnParticles(p.pos, {1.0f, 0.75f, 0.40f}, 8, 4.5f);
                        break;
                    }
                    p.pos += p.vel * subDt;
                    p.pos.x = wrapCoord(p.pos.x, terrain.worldSize);
                    p.pos.z = wrapCoord(p.pos.z, terrain.worldSize);
                    continue;
                }

                Vec3 prevPos = p.pos;
                if (p.aaAscendTimer < 0.14f) {
                    // Straight-up vertical launch phase
                    p.vel = {0.0f, p.aaCruiseSpeed, 0.0f};
                } else {
                    // Smooth 90-degree curve into homing intercept
                    Vec3 toTgt{
                        wrapDelta(p.pos.x, tgt->pos.x, terrain.worldSize),
                        tgt->pos.y - p.pos.y,
                        wrapDelta(p.pos.z, tgt->pos.z, terrain.worldSize)
                    };
                    float distNow = toTgt.len();
                    float leadT = clampf((distNow / std::max(1.0f, p.aaCruiseSpeed)) * 0.35f, 0.0f, 0.14f);
                    Vec3 aimDelta = toTgt + tgt->vel * leadT;
                    Vec3 desiredDir = (aimDelta.lenSq() > 1e-6f) ? aimDelta.normalized() : Vec3{0.0f, 1.0f, 0.0f};
                    Vec3 curDir = (p.vel.lenSq() > 1e-6f) ? p.vel.normalized() : Vec3{0.0f, 1.0f, 0.0f};
                    float dDot = clampf(dot(curDir, desiredDir), -1.0f, 1.0f);
                    float ang = std::acos(dDot);
                    float maxTurn = 14.5f * subDt; // ~0.11s for a crisp 90-degree turn
                    Vec3 newDir = desiredDir;
                    if (ang > maxTurn && ang > 1e-4f) {
                        float frac = maxTurn / ang;
                        newDir = (curDir * (1.0f - frac) + desiredDir * frac).normalized();
                    }
                    p.vel = newDir * p.aaCruiseSpeed;
                }

                Vec3 stepMove = p.vel * subDt;
                p.pos += stepMove;
                p.pos.x = wrapCoord(p.pos.x, terrain.worldSize);
                p.pos.z = wrapCoord(p.pos.z, terrain.worldSize);

                // Swept segment-to-point 3D physical intercept check against target
                Vec3 relTgt{
                    wrapDelta(prevPos.x, tgt->pos.x, terrain.worldSize),
                    tgt->pos.y - prevPos.y,
                    wrapDelta(prevPos.z, tgt->pos.z, terrain.worldSize)
                };
                float segLenSq = stepMove.lenSq();
                float projT = (segLenSq > 1e-6f) ? clampf(dot(relTgt, stepMove) / segLenSq, 0.0f, 1.0f) : 0.0f;
                Vec3 closest = stepMove * projT;
                float interceptDist = (relTgt - closest).len();
                if (interceptDist <= 1.25f) {
                    Vec3 hitP = tgt->pos;
                    tgt->alive = false;
                    p.alive = false;
                    explosions.push_back({hitP, 2.4f, 0.0f, 0.45f, {1.0f, 0.55f, 0.2f}});
                    spawnParticles(hitP, {1.0f, 0.7f, 0.3f}, 18, 7.5f);
                    pendingAudio.push_back({"explosion_small", "", p.ownerId});
                    lastEventNotice = "INTERCEPTED BY ANTI-AIR";
                    break;
                }

                if (p.aaAscendTimer >= 0.18f && p.pos.y <= terrain.heightAt(p.pos.x, p.pos.z)) {
                    p.alive = false;
                    explosions.push_back({p.pos, 1.2f, 0.0f, 0.25f, {1.0f, 0.65f, 0.30f}});
                    break;
                }
                continue;
            }

            // Hard anti-softlock failsafe: no non-underground projectile can ever orbit or hang indefinitely!
            if (!p.underground && p.age >= 6.5f) {
                p.alive = false;
                spawnImpact(p, p.pos);
                break;
            }

            // Subterranean Tsar (BunkerBuster): starts underground and follows an inverse arc up to the surface!
            if (p.underground) {
                p.undergroundTimer += subDt;
                // Inverted gravity: dives down deep, bottoms out at midpoint, then arcs UPWARD to breach the surface!
                p.vel.y += GRAVITY * subDt;
                p.pos += p.vel * subDt;
                p.pos.x = wrapCoord(p.pos.x, terrain.worldSize);
                p.pos.z = wrapCoord(p.pos.z, terrain.worldSize);
                float surfH = terrain.heightAt(p.pos.x, p.pos.z);
                if ((p.undergroundTimer >= 0.25f && p.vel.y > 0.0f && p.pos.y >= surfH) || p.undergroundTimer >= 6.5f) {
                    p.pos.y = surfH;
                    p.alive = false;
                    spawnImpact(p, p.pos);
                    break;
                }
                continue;
            }

            // Flare Rocket (1.5x boosted range -> natural arc -> RCS flip + retro-brake -> booster zip-up -> big orange sky burst)
            if (p.type == UnitType::Flare) {
                if (!p.flareHovering) {
                    p.vel.x += solarWind.x * WIND_ACCEL_SCALE * subDt;
                    p.vel.z += solarWind.y * WIND_ACCEL_SCALE * subDt;
                    p.vel.y -= GRAVITY * subDt;
                    p.pos += p.vel * subDt;
                    p.pos.x = wrapCoord(p.pos.x, terrain.worldSize);
                    p.pos.z = wrapCoord(p.pos.z, terrain.worldSize);
                    Vec2 p2{p.pos.x, p.pos.z};
                    if ((p.vel.y <= -1.8f && p.age >= 0.45f) || wrapDist2D(p2, p.targetXZ, terrain.worldSize) <= 1.8f) {
                        p.flareHovering = true;
                        p.flareHoverTimer = 0.0f;
                    }
                } else {
                    float prevT = p.flareHoverTimer;
                    p.flareHoverTimer += subDt;
                    if (p.flareHoverTimer < 0.90f) {
                        // Phase A: Side thrusters gently flip upright + bottom booster smoothly retro-brakes velocity
                        p.vel.x = lerpf(p.vel.x, 0.0f, 3.0f * subDt);
                        p.vel.z = lerpf(p.vel.z, 0.0f, 3.0f * subDt);
                        p.vel.y = lerpf(p.vel.y, 0.4f, 3.2f * subDt);
                        if (p.flareHoverTimer >= 0.25f && std::floor(prevT * 14.0f) != std::floor(p.flareHoverTimer * 14.0f)) {
                            spawnParticles(p.pos + Vec3{0.0f, -0.85f, 0.0f}, {1.0f, 0.56f, 0.18f}, 3, 2.2f);
                        }
                    } else {
                        // Phase B: Full booster burn — zip straight up into the sky!
                        p.vel.x = lerpf(p.vel.x, 0.0f, 10.0f * subDt);
                        p.vel.z = lerpf(p.vel.z, 0.0f, 10.0f * subDt);
                        p.vel.y = lerpf(p.vel.y, 22.0f, 10.0f * subDt);
                        if (std::floor(prevT * 24.0f) != std::floor(p.flareHoverTimer * 24.0f)) {
                            spawnParticles(p.pos + Vec3{0.0f, -1.05f, 0.0f}, {1.0f, 0.46f, 0.12f}, 5, 3.8f);
                        }
                    }
                    p.pos += p.vel * subDt;
                    p.pos.x = wrapCoord(p.pos.x, terrain.worldSize);
                    p.pos.z = wrapCoord(p.pos.z, terrain.worldSize);
                    if (p.flareHoverTimer >= 1.38f) {
                        p.alive = false;
                        Vec2 h2{p.pos.x, p.pos.z};
                        flareZones.push_back({h2, terrain.liquidSurfaceAt(h2.x, h2.y), 20.0f, p.ownerId, 2, 0.0f});
                        explosions.push_back({p.pos, 4.8f, 0.0f, 1.15f, {1.0f, 0.44f, 0.12f}});
                        spawnParticles(p.pos, {1.0f, 0.48f, 0.14f}, 72, 13.0f);
                        pendingAudio.push_back({"ui_deploy", "", p.ownerId});
                        break;
                    }
                }
                continue;
            }

            // Items #6 & #8: Recon Balloon flies further on a natural arc and settles cleanly at objective altitude!
            if (p.type == UnitType::Scout) {
                p.vel.x += solarWind.x * WIND_ACCEL_SCALE * subDt;
                p.vel.z += solarWind.y * WIND_ACCEL_SCALE * subDt;
                p.vel.y -= GRAVITY * subDt;
                p.pos += p.vel * subDt;
                p.pos.x = wrapCoord(p.pos.x, terrain.worldSize);
                p.pos.z = wrapCoord(p.pos.z, terrain.worldSize);
                checkFlakInterception(p, newlySpawned);
                if (!p.alive) break;
                float objY = balloonObjectiveYAt(p.pos.x, p.pos.z);
                if (p.vel.y <= 0.0f && p.pos.y <= objY) {
                    p.pos.y = objY;
                    p.alive = false;
                    spawnImpact(p, p.pos);
                    break;
                }
                continue;
            }

            p.vel.x += solarWind.x * WIND_ACCEL_SCALE * subDt;
            p.vel.z += solarWind.y * WIND_ACCEL_SCALE * subDt;
            p.vel.y -= GRAVITY * subDt;

            // Items #5 & #6: Tesla Pylon smooth inverse-distance magnetic pull within 8.0u (no hard wall, no infinite orbit!)
            p.attractedByPylonId = -1;
            if (!p.createsStructure && (p.type == UnitType::Shell || p.type == UnitType::Missile ||
                                        p.type == UnitType::Virus || p.type == UnitType::Emp ||
                                        p.type == UnitType::Leech || p.type == UnitType::Cluster ||
                                        p.type == UnitType::BunkerBuster || p.type == UnitType::Spike)) {
                Vec2 p2{wrapCoord(p.pos.x, terrain.worldSize), wrapCoord(p.pos.z, terrain.worldSize)};
                float bestPD = 8.0f;
                int bestPyId = -1;
                Vec2 pyDelta{};
                for (const auto& py : entities) {
                    if (!py.alive || py.type != UnitType::Pylon || py.empTurns > 0 || py.virusTurns > 0) continue;
                    float d = wrapDist2D(p2, py.pos, terrain.worldSize);
                    if (d < bestPD && d > 0.25f) {
                        bestPD = d;
                        bestPyId = py.id;
                        pyDelta = wrapDelta2D(p2, py.pos, terrain.worldSize);
                    }
                }
                if (bestPyId > 0) {
                    p.attractedByPylonId = bestPyId;
                    Vec2 pullDir = pyDelta.normalized();
                    float t = clampf(1.0f - bestPD / 8.0f, 0.0f, 1.0f);
                    float pullStrength = 9.0f + 34.0f * t * t;
                    p.vel.x += pullDir.x * pullStrength * subDt;
                    p.vel.z += pullDir.y * pullStrength * subDt;
                    if (bestPD < 3.0f) {
                        p.vel.y -= pullStrength * 0.25f * subDt;
                    }
                    float hSpd = std::sqrt(p.vel.x * p.vel.x + p.vel.z * p.vel.z);
                    if (hSpd > 20.0f) {
                        float sc = 20.0f / hSpd;
                        p.vel.x *= sc;
                        p.vel.z *= sc;
                    }
                }
            }

            // Guided Missile terminal homing in 3D (capped climb & age limit so Missile+Tesla NEVER softlocks!)
            if (p.type == UnitType::Missile && p.attractedByPylonId < 0) {
                Vec2 p2{wrapCoord(p.pos.x, terrain.worldSize), wrapCoord(p.pos.z, terrain.worldSize)};
                float bestScoreD = 1e9f;
                Vec3 steerDir3D{};
                bool foundTarget = false;
                bool targetIsBalloon = false;
                for (const auto& e : entities) {
                    if (!e.alive || e.stealth) continue;
                    if (players[e.ownerId].cfg.team == players[p.ownerId].cfg.team) continue;

                    if (visibilityAt(p.ownerId, e.pos) >= 0.3f) {
                        Vec2 d2 = wrapDelta2D(p2, e.pos, terrain.worldSize);
                        if (e.type == UnitType::Scout && p.age < 3.2f) {
                            float dy = e.y - p.pos.y;
                            float d3 = std::sqrt(d2.x * d2.x + dy * dy + d2.y * d2.y);
                            if (d3 <= 14.5f && d3 > 0.3f && d3 < bestScoreD) {
                                bestScoreD = d3;
                                steerDir3D = Vec3{d2.x, dy, d2.y}.normalized();
                                foundTarget = true;
                                targetIsBalloon = true;
                            }
                        } else if (e.type != UnitType::Scout && p.vel.y < 1.5f) {
                            float d2Len = d2.len();
                            if (d2Len < 12.0f && d2Len > 0.3f && d2Len < bestScoreD) {
                                bestScoreD = d2Len;
                                steerDir3D = Vec3{d2.x, (e.y + 0.5f) - p.pos.y, d2.y}.normalized();
                                foundTarget = true;
                                targetIsBalloon = false;
                            }
                        }
                    }

                    if (config.destructibleShieldPylons && e.type == UnitType::Shield && e.pylonCount > 0 && p.vel.y < 1.5f) {
                        for (int k = 0; k < e.pylonCount; ++k) {
                            if (e.pylonKnockedOut[k] != 0) continue;
                            Vec2 pyXZ = shieldPylonWorldXZ(e, k, terrain.worldSize);
                            if (visibilityAt(p.ownerId, pyXZ) < 0.3f) continue;
                            Vec2 d2 = wrapDelta2D(p2, pyXZ, terrain.worldSize);
                            float d2Len = d2.len();
                            if (d2Len < 12.0f && d2Len > 0.3f && d2Len < bestScoreD) {
                                bestScoreD = d2Len;
                                float pyY = terrain.heightAt(pyXZ.x, pyXZ.y) + 0.55f;
                                steerDir3D = Vec3{d2.x, pyY - p.pos.y, d2.y}.normalized();
                                foundTarget = true;
                                targetIsBalloon = false;
                            }
                        }
                    }
                }
                if (foundTarget) {
                    if (targetIsBalloon) {
                        float spd = std::max(13.5f, p.vel.len());
                        p.vel.x = lerpf(p.vel.x, steerDir3D.x * spd, 8.0f * subDt);
                        p.vel.y = std::min(8.5f, lerpf(p.vel.y, steerDir3D.y * spd + GRAVITY * 0.16f, 8.0f * subDt));
                        p.vel.z = lerpf(p.vel.z, steerDir3D.z * spd, 8.0f * subDt);
                    } else {
                        Vec2 horizDir = Vec2{steerDir3D.x, steerDir3D.z}.normalized();
                        p.vel.x = lerpf(p.vel.x, horizDir.x * 11.0f, 4.2f * subDt);
                        p.vel.z = lerpf(p.vel.z, horizDir.y * 11.0f, 4.2f * subDt);
                    }
                }
            }

            const Vec3 prevPos = p.pos;
            p.pos += p.vel * subDt;
            p.pos.x = wrapCoord(p.pos.x, terrain.worldSize);
            p.pos.z = wrapCoord(p.pos.z, terrain.worldSize);

            if (p.type == UnitType::Cluster && !p.splitDone && p.vel.y < 0.2f) {
                p.splitDone = true;
                p.alive = false;
                explosions.push_back({p.pos, 2.5f, 0.0f, 0.35f, {1.0f, 0.85f, 0.3f}});
                spawnParticles(p.pos, {1.0f, 0.85f, 0.35f}, 18, 6.0f);
                pendingAudio.push_back({"explosion_small", "", p.ownerId});
                float hSpd = std::hypot(p.vel.x, p.vel.z);
                float baseYaw = (hSpd > 0.05f) ? std::atan2(p.vel.z, p.vel.x) : 0.0f;
                float speedOut = std::max(hSpd, 4.5f);
                const float angleOffsets[3] = {0.0f, -0.78539816f, 0.78539816f}; // 0, -45 deg, +45 deg
                for (int k = 0; k < 3; ++k) {
                    float a = baseYaw + angleOffsets[k];
                    Projectile sub;
                    sub.id = nextProjId++;
                    sub.type = UnitType::Shell;
                    sub.ownerId = p.ownerId;
                    sub.launcherId = p.launcherId;
                    sub.pos = p.pos;
                    sub.vel = {std::cos(a) * speedOut, p.vel.y * 0.7f + 2.2f, std::sin(a) * speedOut};
                    sub.blastRadius = 1.5f;
                    sub.damage = 1;
                    sub.alive = true;
                    sub.isClusterPellet = true;
                    sub.visionMult = p.visionMult;
                    sub.trail.push_back(sub.pos);
                    newlySpawned.push_back(std::move(sub));
                }
                break;
            }

            checkFlakInterception(p, newlySpawned);
            if (!p.alive) break;

            // Direct hit against active enemy Shield perimeter pylons (when Destructible Shield Pylons is enabled)
            if (config.destructibleShieldPylons && !isTreatyActive() &&
                p.type != UnitType::Emp && p.type != UnitType::Repair &&
                p.type != UnitType::Reclaim && p.type != UnitType::Flare) {
                Vec2 p2{p.pos.x, p.pos.z};
                bool hitPylon = false;
                for (auto& sh : entities) {
                    if (!sh.alive || sh.type != UnitType::Shield || sh.pylonCount <= 0) continue;
                    if (players[sh.ownerId].cfg.team == players[p.ownerId].cfg.team) continue;
                    for (int k = 0; k < sh.pylonCount; ++k) {
                        if (sh.pylonKnockedOut[k] != 0) continue;
                        const Vec2 pyXZ = shieldPylonWorldXZ(sh, k, terrain.worldSize);
                        const float pyY = terrain.heightAt(pyXZ.x, pyXZ.y) + 0.55f;
                        const Vec2 d2 = wrapDelta2D(p2, pyXZ, terrain.worldSize);
                        const float dy = pyY - p.pos.y;
                        if (d2.x * d2.x + dy * dy + d2.y * d2.y <= 1.35f * 1.35f) {
                            sh.pylonKnockedOut[k] = 1;
                            sh.domeHitFlash = 1.0f;
                            p.alive = false;
                            Vec3 pyWorld{pyXZ.x, pyY, pyXZ.y};
                            explosions.push_back({pyWorld, 2.8f, 0.0f, 0.55f, {1.0f, 0.56f, 0.16f}});
                            spawnParticles(pyWorld, {1.0f, 0.62f, 0.20f}, 24, 7.5f);
                            pendingAudio.push_back({"explosion_small", "", p.ownerId});
                            lastEventNotice = "SHIELD PYLON KNOCKED OUT!";
                            if (!p.createsStructure && p.damage > 0) {
                                applyBlastDamage(p.ownerId, pyXZ, p.blastRadius, p.damage, false, p.type == UnitType::Virus);
                            }
                            hitPylon = true;
                            break;
                        }
                    }
                    if (hitPylon) break;
                }
            }
            if (!p.alive) break;

            // Enemy Shield 3D ellipsoidal dome surface interception (rx=10.5, ry=7.56 matching rendered dome):
            // fries BOTH incoming weapons AND thrown buildings!
            // Direct EMP hit into a Shield dome fries the EMP with ZERO damage to the Shield (must land outside dome!)
            {
                Vec2 p2{p.pos.x, p.pos.z};
                Vec2 prev2{prevPos.x, prevPos.z};
                for (auto& sh : entities) {
                    if (!sh.alive || sh.type != UnitType::Shield || sh.empTurns > 0 || sh.virusTurns > 0) continue;
                    if (players[sh.ownerId].cfg.team == players[p.ownerId].cfg.team) continue;
                    constexpr float DOME_RX = 10.5f;
                    constexpr float DOME_RY = 10.5f * 0.72f;
                    const bool checkPylons = config.destructibleShieldPylons || hasAnyOfflinePylon(sh);
                    const bool panelOrPylonMode = config.shieldPanelDestruction || checkPylons;
                    if (panelOrPylonMode) {
                        const Vec2 dPrev = wrapDelta2D(sh.pos, prev2, terrain.worldSize);
                        const Vec2 dCurr = wrapDelta2D(sh.pos, p2, terrain.worldSize);
                        const float cosY = std::cos(-sh.yaw);
                        const float sinY = std::sin(-sh.yaw);
                        // Clamp vertical offset >= 0 so downhill crater slopes never let shots sneak beneath the rim!
                        const float dyPrev = std::max(0.0f, prevPos.y - sh.y);
                        const float dyCurr = std::max(0.0f, p.pos.y - sh.y);
                        const Vec3 a{
                            (dPrev.x * cosY + dPrev.y * sinY) / DOME_RX,
                            dyPrev / DOME_RY,
                            (-dPrev.x * sinY + dPrev.y * cosY) / DOME_RX
                        };
                        const Vec3 b{
                            (dCurr.x * cosY + dCurr.y * sinY) / DOME_RX,
                            dyCurr / DOME_RY,
                            (-dCurr.x * sinY + dCurr.y * cosY) / DOME_RX
                        };
                        float hitT = 0.0f;
                        if (!intersectSegmentUnitSphereEntry(a, b, hitT)) continue;
                        const Vec3 hitLocal{a.x + (b.x - a.x) * hitT, a.y + (b.y - a.y) * hitT, a.z + (b.z - a.z) * hitT};
                        const float hLen = std::sqrt(v3lenSq(hitLocal));
                        const Vec3 unitDir = (hLen > 1e-6f) ? Vec3{hitLocal.x / hLen, hitLocal.y / hLen, hitLocal.z / hLen} : Vec3{0.0f, 1.0f, 0.0f};
                        const int pid = findShieldPanel(unitDir);
                        if (effectiveShieldPanelHp(sh, pid, config.shieldPanelDestruction, checkPylons) == 0) {
                            continue; // Clean breach (broken panel or offline/EMP'd pylon sector): pass through!
                        }

                        const Vec3 hitWorld{
                            wrapCoord(prevPos.x + (p.pos.x - prevPos.x) * hitT, terrain.worldSize),
                            prevPos.y + (p.pos.y - prevPos.y) * hitT,
                            wrapCoord(prevPos.z + (p.pos.z - prevPos.z) * hitT, terrain.worldSize)
                        };
                        p.pos = hitWorld;
                        p.alive = false;
                        if (p.createsStructure && GameData::instance().unit(p.type).requiresTether) {
                            if (const Entity* par = findEntity(p.launcherId)) {
                                Vec3 pcol = GameData::instance().colors()[players[p.ownerId].cfg.colorId % 8].emissive;
                                burningTethers.push_back({par->pos, Vec2{hitWorld.x, hitWorld.z}, pcol, 0.0f, 0.72f, true, 1.0f});
                            }
                        }
                        explosions.push_back({hitWorld, 3.0f, 0.0f, 0.45f, {0.22f, 0.92f, 1.0f}});
                        spawnParticles(hitWorld, {0.28f, 0.96f, 1.0f}, 22, 7.2f);
                        pendingAudio.push_back({"shield_hit", "", sh.ownerId});
                        sh.domeHitFlash = 1.0f; // Ripple dome ONLY; NEVER damage or flash the Shield Generator UNIT!
                        if (p.type == UnitType::Emp) {
                            lastEventNotice = "EMP FRIED BY ENEMY SHIELD";
                        } else if (config.shieldPanelDestruction) {
                            if (!isTreatyActive()) {
                                const int panelDmg = p.createsStructure ? 1 : std::max(1, p.damage);
                                const bool splash = (!p.createsStructure && p.blastRadius >= 2.2f);
                                damageShieldPanel(sh, pid, panelDmg, splash);
                                lastEventNotice = (sh.panelHp[pid] == 0) ? "SHIELD PANEL BREACHED!" : "SHIELD PANEL DAMAGED";
                            }
                        } else {
                            // Destructible Shield Pylons active without Panel Destruction: intact sector absorbs without harming Shield UNIT
                            lastEventNotice = "INTERCEPTED BY ENEMY SHIELD";
                        }
                        break;
                    }
                    float r2d = wrapDist2D(sh.pos, p2, terrain.worldSize);
                    float dy = std::max(0.0f, p.pos.y - sh.y);
                    float nx = r2d / DOME_RX;
                    float ny = dy / DOME_RY;
                    if (r2d <= DOME_RX && (nx * nx + ny * ny) <= 1.0f) {
                        p.alive = false;
                        if (p.createsStructure && GameData::instance().unit(p.type).requiresTether) {
                            if (const Entity* par = findEntity(p.launcherId)) {
                                Vec3 pcol = GameData::instance().colors()[players[p.ownerId].cfg.colorId % 8].emissive;
                                burningTethers.push_back({par->pos, p2, pcol, 0.0f, 0.72f, true, 1.0f});
                            }
                        }
                        explosions.push_back({p.pos, 3.2f, 0.0f, 0.50f, {0.22f, 0.92f, 1.0f}});
                        spawnParticles(p.pos, {0.28f, 0.96f, 1.0f}, 24, 7.5f);
                        pendingAudio.push_back({"shield_hit", "", sh.ownerId});
                        sh.domeHitFlash = 1.0f;
                        if (p.type == UnitType::Emp) {
                            lastEventNotice = "EMP FRIED BY ENEMY SHIELD";
                        } else {
                            lastEventNotice = "INTERCEPTED BY ENEMY SHIELD";
                            if (!isTreatyActive()) {
                                int drain = p.createsStructure ? 1 : std::min(2, std::max(1, p.damage / 2));
                                sh.hp -= drain;
                                sh.hitFlash = 1.0f;
                                if (sh.hp <= 0) {
                                    sh.alive = false;
                                    std::unordered_set<int> affected;
                                    processEntityDestructions({sh.id}, p.ownerId, affected);
                                    for (int own : affected) {
                                        recomputeTetherConnectivity(own, p.ownerId);
                                    }
                                }
                            }
                        }
                        break;
                    }
                }
            }
            if (!p.alive) break;

            // 3D mid-air direct hit against enemy high-altitude Recon Balloons (skipped during Treaty)
            if (!isTreatyActive()) {
                Vec2 p2{p.pos.x, p.pos.z};
                for (auto& e : entities) {
                    if (!e.alive || e.type != UnitType::Scout) continue;
                    if (players[e.ownerId].cfg.team == players[p.ownerId].cfg.team) continue;
                    Vec2 d2 = wrapDelta2D(p2, e.pos, terrain.worldSize);
                    float dy = e.y - p.pos.y;
                    float dist3D = std::sqrt(d2.x * d2.x + dy * dy + d2.y * d2.y);
                    if (dist3D <= 1.65f) {
                        p.alive = false;
                        int hitDmg = std::max(1, p.damage);
                        e.hp -= hitDmg;
                        e.hitFlash = 1.0f;
                        players[p.ownerId].stats.directHits += 1;
                        explosions.push_back({{e.pos.x, e.y, e.pos.y}, 3.6f, 0.0f, 0.65f, {1.0f, 0.68f, 0.24f}});
                        spawnParticles({e.pos.x, e.y, e.pos.y}, {1.0f, 0.72f, 0.28f}, 24, 8.5f);
                        pendingAudio.push_back({"explosion_small", "", p.ownerId});
                        if (e.hp <= 0) {
                            e.alive = false;
                            players[p.ownerId].stats.targetsWrecked += 1;
                            lastEventNotice = "RECON BALLOON SHOT DOWN";
                        }
                        break;
                    }
                }
            }
            if (!p.alive) break;

            float groundH = terrain.heightAt(p.pos.x, p.pos.z);
            bool overBridge = isSupportedByBridge({p.pos.x, p.pos.z});
            if (terrain.isUnderwater(p.pos.x, p.pos.z)) {
                if (p.type == UnitType::Bridge || (!p.createsStructure && !overBridge)) {
                    groundH = std::max(groundH, terrain.liquidSurfaceAt(p.pos.x, p.pos.z));
                } else if (overBridge && p.type != UnitType::Scout && p.type != UnitType::BunkerBuster) {
                    groundH = std::max(groundH, terrain.liquidSurfaceAt(p.pos.x, p.pos.z) + 0.18f);
                }
            } else if (p.createsStructure && p.type != UnitType::Bridge && p.type != UnitType::Scout &&
                       p.type != UnitType::BunkerBuster && overBridge) {
                groundH = std::max(groundH, terrain.liquidSurfaceAt(p.pos.x, p.pos.z) + 0.18f);
            }
            if (p.pos.y <= groundH) {
                p.pos.y = groundH;
                p.alive = false;
                spawnImpact(p, p.pos);
                break;
            }
        }
        if (p.alive) {
            if (p.trail.empty() || wrapDist2D({p.trail.back().x, p.trail.back().z}, {p.pos.x, p.pos.z}, terrain.worldSize) > 0.45f) {
                p.trail.push_back(p.pos);
                if (p.trail.size() > 64) p.trail.erase(p.trail.begin());
            }
        }
    }
    for (auto& n : newlySpawned) projectiles.push_back(std::move(n));
}

int GameState::checkShieldMitigation(int victimOwner, Vec2 hitPos, int rawDmg) {
    if (rawDmg <= 0 || config.shieldPanelDestruction || config.destructibleShieldPylons) return rawDmg;
    for (auto& e : entities) {
        if (!e.alive || e.type != UnitType::Shield || e.empTurns > 0 || e.virusTurns > 0) continue;
        if (hasAnyOfflinePylon(e)) continue;
        if (players[e.ownerId].cfg.team != players[victimOwner].cfg.team) continue;
        if (wrapDist2D(e.pos, hitPos, terrain.worldSize) <= 10.5f) {
            int absorbed = std::min(rawDmg, std::min(e.hp, 2));
            e.hp -= absorbed;
            e.hitFlash = 1.0f;
            explosions.push_back({{e.pos.x, e.y + 1.0f, e.pos.y}, 10.5f, 0.0f, 0.4f, {0.25f, 0.85f, 1.0f}});
            pendingAudio.push_back({"shield_hit", "", e.ownerId});
            if (e.hp <= 0) {
                e.alive = false;
                recomputeTetherConnectivity(e.ownerId, -1);
            }
            return rawDmg - absorbed;
        }
    }
    return rawDmg;
}

void GameState::handleUtilityImpact(const Projectile& p, Vec2 center) {
    if (p.type == UnitType::Repair) {
        bool repaired = false;
        for (auto& e : entities) {
            if (!e.alive || e.ownerId != p.ownerId) continue;
            bool shieldNeedsRepair = false;
            if (e.type == UnitType::Shield) {
                for (int pi = 0; pi < SHIELD_PANEL_COUNT; ++pi) {
                    if (e.panelHp[pi] < SHIELD_PANEL_MAX_HP) { shieldNeedsRepair = true; break; }
                }
                if (!shieldNeedsRepair) {
                    for (int k = 0; k < e.pylonCount; ++k) {
                        if (isPylonOffline(e, k)) { shieldNeedsRepair = true; break; }
                    }
                }
            }
            if (wrapDist2D(e.pos, center, terrain.worldSize) <= p.blastRadius &&
                (e.hp < e.maxHp || e.virusTurns > 0 || e.leechTurns > 0 || shieldNeedsRepair)) {
                e.hp = std::min(e.maxHp, e.hp + 2);
                e.virusTurns = 0;
                e.leechTurns = 0;
                e.leechOwner = -1;
                e.hitFlash = 0.6f;
                repaired = true;
                if (e.type == UnitType::Shield && shieldNeedsRepair) {
                    e.panelHp.fill(static_cast<uint8_t>(SHIELD_PANEL_MAX_HP));
                    e.panelRegenTurns.fill(0);
                    e.pylonKnockedOut.fill(0);
                    e.pylonEmpTurns.fill(0);
                    e.domeHitFlash = 0.75f;
                    lastEventNotice = "SHIELD FULLY RESTORED!";
                }
            }
            if (e.type == UnitType::Shield && e.pylonCount > 0) {
                for (int k = 0; k < e.pylonCount; ++k) {
                    if (!isPylonOffline(e, k)) continue;
                    const Vec2 pyXZ = shieldPylonWorldXZ(e, k, terrain.worldSize);
                    if (wrapDist2D(pyXZ, center, terrain.worldSize) <= p.blastRadius + 1.15f) {
                        e.pylonKnockedOut[k] = 0;
                        e.pylonEmpTurns[k] = 0;
                        e.domeHitFlash = 0.65f;
                        repaired = true;
                        lastEventNotice = "SHIELD PYLON REPAIRED!";
                        spawnParticles({pyXZ.x, terrain.heightAt(pyXZ.x, pyXZ.y) + 0.6f, pyXZ.y}, {0.32f, 0.96f, 0.56f}, 16, 5.0f);
                    }
                }
            }
        }
        explosions.push_back({{center.x, terrain.heightAt(center.x, center.y) + 0.6f, center.y}, p.blastRadius, 0.0f, 0.6f, {0.32f, 0.96f, 0.56f}});
        pendingAudio.push_back({repaired ? "tether_lock" : "ui_deploy", "", p.ownerId});
    } else if (p.type == UnitType::Reclaim) {
        // Dismantle closest friendly non-core structure within radius and refund its remaining Armor
        int targetIdx = -1;
        float bestD = p.blastRadius;
        for (size_t i = 0; i < entities.size(); ++i) {
            const auto& e = entities[i];
            if (!e.alive || e.ownerId != p.ownerId || e.type == UnitType::CommandCore) continue;
            float d = wrapDist2D(e.pos, center, terrain.worldSize);
            if (d <= bestD) { bestD = d; targetIdx = static_cast<int>(i); }
        }
        if (targetIdx >= 0) {
            Entity& target = entities[targetIdx];
            players[p.ownerId].pendingReclaim += std::max(1, target.hp);
            target.alive = false;
            recomputeTetherConnectivity(p.ownerId, -1);
            pendingAudio.push_back({"tether_lock", "", p.ownerId});
        }
        explosions.push_back({{center.x, terrain.heightAt(center.x, center.y) + 0.5f, center.y}, p.blastRadius, 0.0f, 0.55f, {0.98f, 0.82f, 0.28f}});
    } else if (p.type == UnitType::ConnectionLine) {
        const Entity* src = findEntity(p.launcherId);
        if (!src || !src->alive || src->type != UnitType::RedundancyHub || src->ownerId != p.ownerId) {
            lastEventNotice = "CONNECTION LINE FAILED — SOURCE LOST";
            explosions.push_back({{center.x, terrain.heightAt(center.x, center.y) + 0.5f, center.y}, 1.8f, 0.0f, 0.45f, {1.0f, 0.45f, 0.25f}});
            pendingAudio.push_back({"ui_error", "", p.ownerId});
            return;
        }
        int targetId = -1;
        float bestD = p.blastRadius;
        for (const auto& e : entities) {
            if (!e.alive || e.ownerId != p.ownerId || e.id == src->id) continue;
            if (!GameData::instance().unit(e.type).requiresTether) continue;
            float d = wrapDist2D(e.pos, center, terrain.worldSize);
            if (d <= bestD) { bestD = d; targetId = e.id; }
        }
        if (targetId < 0) {
            lastEventNotice = "CONNECTION LINE MISSED FRIENDLY STRUCTURE";
            explosions.push_back({{center.x, terrain.heightAt(center.x, center.y) + 0.5f, center.y}, 1.8f, 0.0f, 0.45f, {0.85f, 0.62f, 0.25f}});
            pendingAudio.push_back({"ui_error", "", p.ownerId});
            return;
        }
        const Entity* dst = findEntity(targetId);
        if (!dst || !dst->alive) return;
        bool alreadyLinked = (src->parentId == dst->id || dst->parentId == src->id);
        if (!alreadyLinked) {
            for (const auto& lk : extraTetherLinks) {
                if ((lk.fromId == src->id && lk.toId == dst->id) ||
                    (lk.fromId == dst->id && lk.toId == src->id)) {
                    alreadyLinked = true;
                    break;
                }
            }
        }
        if (alreadyLinked) {
            lastEventNotice = "ALREADY LINKED TO REDUNDANCY HUB";
            explosions.push_back({{dst->pos.x, dst->y + 0.6f, dst->pos.y}, 2.0f, 0.0f, 0.45f, {0.42f, 0.90f, 1.0f}});
            pendingAudio.push_back({"ui_deploy", "", p.ownerId});
            return;
        }
        if (tetherCrossesWater(src->pos, dst->pos)) {
            const auto& cols = GameData::instance().colors();
            Vec3 pcol = cols[players[p.ownerId].cfg.colorId % cols.size()].emissive;
            burningTethers.push_back({src->pos, dst->pos, pcol, 0.0f, 0.72f, true, 1.0f});
            lastEventNotice = "WATER BLOCKS CONNECTION LINE";
            pendingAudio.push_back({"bridge_severed", "", p.ownerId});
            return;
        }
        extraTetherLinks.push_back({src->id, dst->id, p.ownerId});
        const std::string& tname = GameData::instance().unit(dst->type).shortName;
        lastEventNotice = "REDUNDANT POWER LINKED -> " + tname;
        explosions.push_back({{dst->pos.x, dst->y + 0.6f, dst->pos.y}, 2.4f, 0.0f, 0.55f, {0.36f, 0.96f, 1.0f}});
        pendingAudio.push_back({"tether_lock", "", p.ownerId});
    }
}

void GameState::spawnImpact(const Projectile& p, Vec3 hitPos) {
    Vec2 h2{hitPos.x, hitPos.z};
    if (p.type == UnitType::Repair || p.type == UnitType::Reclaim || p.type == UnitType::ConnectionLine) {
        handleUtilityImpact(p, h2);
        return;
    }

    // Flare Shell fallback (normally bursts in mid-air hover -> FlareZone, NEVER spawns an Entity!)
    if (p.type == UnitType::Flare) {
        flareZones.push_back({h2, terrain.liquidSurfaceAt(h2.x, h2.y), 20.0f, p.ownerId, 2, 0.0f});
        explosions.push_back({{h2.x, terrain.liquidSurfaceAt(h2.x, h2.y) + 0.6f, h2.y}, 4.5f, 0.0f, 0.75f, {1.0f, 0.78f, 0.28f}});
        spawnParticles({h2.x, terrain.liquidSurfaceAt(h2.x, h2.y) + 0.6f, h2.y}, {1.0f, 0.72f, 0.22f}, 36, 7.5f);
        pendingAudio.push_back({"ui_deploy", "", p.ownerId});
        return;
    }

    // Seismic Thumper: shallow shockwave tilting terrain, neutralizing enemy mines, & triggering destructive water waves!
    if (p.type == UnitType::Thumper) {
        terrain.deformCrater(h2.x, h2.y, 5.4f, 0.26f);
        // Safely detonate & clear hidden enemy Proximity Mines within 6.0u
        for (auto& m : entities) {
            if (!m.alive || m.type != UnitType::Mine) continue;
            if (players[m.ownerId].cfg.team == players[p.ownerId].cfg.team) continue;
            if (wrapDist2D(m.pos, h2, terrain.worldSize) <= 6.0f) {
                m.alive = false;
                explosions.push_back({{m.pos.x, m.y + 0.4f, m.pos.y}, 2.4f, 0.0f, 0.45f, {1.0f, 0.65f, 0.25f}});
                spawnParticles({m.pos.x, m.y + 0.4f, m.pos.y}, {1.0f, 0.72f, 0.30f}, 12, 5.5f);
            }
        }
        // Trigger finite water surge wave — washes away any non-Scout, non-Flare, non-floating-Collector hit by surge depth > 0.45f!
        terrain.triggerWaterWave(h2.x, h2.y, 6.0f, 1.4f);
        if (!isTreatyActive()) {
            std::unordered_set<int> waveAffected;
            for (auto& e : entities) {
                if (!e.alive || e.type == UnitType::Scout || e.type == UnitType::Flare) continue;
                bool floatingCol = (e.type == UnitType::Collector && (e.linkedVentIdx >= 0 || terrain.isInEnergyPool(e.pos.x, e.pos.y)));
                if (floatingCol) continue;
                if (wrapDist2D(e.pos, h2, terrain.worldSize) <= 11.5f && terrain.waterDepthAt(e.pos.x, e.pos.y) > 0.45f) {
                    e.alive = false;
                    waveAffected.insert(e.ownerId);
                    if (e.ownerId != p.ownerId) players[p.ownerId].stats.targetsWrecked += 1;
                    explosions.push_back({{e.pos.x, terrain.liquidSurfaceAt(e.pos.x, e.pos.y) + 0.4f, e.pos.y}, 3.2f, 0.0f, 0.65f, {0.35f, 0.68f, 1.0f}});
                    spawnParticles({e.pos.x, terrain.liquidSurfaceAt(e.pos.x, e.pos.y) + 0.4f, e.pos.y}, {0.35f, 0.72f, 1.0f}, 20, 7.0f);
                    if (e.type == UnitType::CommandCore) triggerCoreCollapse(e.id, p.ownerId);
                    lastEventNotice = "STRUCTURE WASHED AWAY BY WAVE";
                }
            }
            for (int own : waveAffected) recomputeTetherConnectivity(own, p.ownerId);
        }
        explosions.push_back({hitPos, 3.0f, 0.0f, 0.70f, terrain.isUnderwater(h2.x, h2.y) ? Vec3{0.35f, 0.68f, 1.0f} : Vec3{0.82f, 0.74f, 0.48f}});
        spawnParticles(hitPos, terrain.isUnderwater(h2.x, h2.y) ? Vec3{0.35f, 0.72f, 1.0f} : Vec3{0.85f, 0.78f, 0.55f}, 24, 7.5f);
        pendingAudio.push_back({terrain.isUnderwater(h2.x, h2.y) ? "water_splash" : "explosion_small", "", p.ownerId});
        applyBlastDamage(p.ownerId, h2, 3.0f, 1, false, false);
        return;
    }

    // Proximity Mine: scatters 3 stealth mines (2 dmg each) in a ~2.2u triangle!
    if (p.type == UnitType::Mine) {
        // Check enemy Shield dome first (skipped in panel/pylon destruction modes or when a pylon is EMP'd)
        if (!config.shieldPanelDestruction && !config.destructibleShieldPylons) for (auto& sh : entities) {
            if (!sh.alive || sh.type != UnitType::Shield || sh.empTurns > 0 || sh.virusTurns > 0 || hasAnyOfflinePylon(sh)) continue;
            if (players[sh.ownerId].cfg.team == players[p.ownerId].cfg.team) continue;
            if (wrapDist2D(sh.pos, h2, terrain.worldSize) <= 10.5f) {
                explosions.push_back({hitPos, 3.2f, 0.0f, 0.50f, {0.22f, 0.92f, 1.0f}});
                spawnParticles(hitPos, {0.28f, 0.96f, 1.0f}, 24, 7.5f);
                pendingAudio.push_back({"shield_hit", "", sh.ownerId});
                lastEventNotice = "INTERCEPTED BY ENEMY SHIELD";
                if (!isTreatyActive()) {
                    sh.hp -= 1;
                    sh.hitFlash = 1.0f;
                    if (sh.hp <= 0) { sh.alive = false; recomputeTetherConnectivity(sh.ownerId, p.ownerId); }
                }
                return;
            }
        }
        int placed = 0;
        const UnitDef& mDef = GameData::instance().unit(UnitType::Mine);
        for (int k = 0; k < 3; ++k) {
            float a = (TAU / 3.0f) * k + 0.35f;
            Vec2 mp{wrapCoord(h2.x + std::cos(a) * 2.2f, terrain.worldSize),
                    wrapCoord(h2.y + std::sin(a) * 2.2f, terrain.worldSize)};
            if (terrain.isUnderwater(mp.x, mp.y)) continue;
            bool blocked = false;
            for (const auto& existing : entities) {
                if (!existing.alive || existing.type == UnitType::Scout || existing.type == UnitType::Flare) continue;
                if (wrapDist2D(existing.pos, mp, terrain.worldSize) < 1.35f) { blocked = true; break; }
            }
            if (blocked) continue;
            Entity m;
            m.id = nextEntityId++;
            m.type = UnitType::Mine;
            m.ownerId = p.ownerId;
            m.parentId = -1;
            m.pos = mp;
            m.y = terrain.heightAt(mp.x, mp.y);
            m.hp = mDef.maxHp;
            m.maxHp = mDef.maxHp;
            m.buildAnim = 0.25f;
            m.stealth = true;
            m.alive = true;
            entities.push_back(m);
            ++placed;
        }
        if (placed > 0) {
            players[p.ownerId].stats.structuresBuilt += 1;
            pendingAudio.push_back({"ui_deploy", "", p.ownerId});
            spawnParticles(hitPos, GameData::instance().colors()[players[p.ownerId].cfg.colorId % 8].emissive, 16, 5.0f);
            checkProximityMines();
        } else {
            explosions.push_back({hitPos, 2.4f, 0.0f, 0.5f, {0.35f, 0.55f, 1.0f}});
            lastEventNotice = "SUBMERGED IN WATER - MINES LOST";
        }
        return;
    }

    if (p.type == UnitType::Spike) {
        handleSpikeImpact(p, hitPos);
        return;
    }

    if (p.createsStructure) {
        const UnitDef& def = GameData::instance().unit(p.type);
        auto emitReverseBurn = [&]() {
            if (!def.requiresTether) return;
            if (const Entity* par = findEntity(p.launcherId)) {
                Vec3 pcol = GameData::instance().colors()[players[p.ownerId].cfg.colorId % 8].emissive;
                burningTethers.push_back({par->pos, h2, pcol, 0.0f, 0.72f, true, 1.0f});
            }
        };

        // Double-check enemy Shield dome: no enemy structure can ever land inside an active enemy Shield!
        // (Skipped in panel/pylon destruction modes or when a pylon is EMP'd so deployments flown through a breach can land inside.)
        if (!config.shieldPanelDestruction && !config.destructibleShieldPylons) for (auto& sh : entities) {
            if (!sh.alive || sh.type != UnitType::Shield || sh.empTurns > 0 || sh.virusTurns > 0 || hasAnyOfflinePylon(sh)) continue;
            if (players[sh.ownerId].cfg.team == players[p.ownerId].cfg.team) continue;
            if (wrapDist2D(sh.pos, h2, terrain.worldSize) <= 10.5f) {
                emitReverseBurn();
                explosions.push_back({hitPos, 3.2f, 0.0f, 0.50f, {0.22f, 0.92f, 1.0f}});
                spawnParticles(hitPos, {0.28f, 0.96f, 1.0f}, 24, 7.5f);
                pendingAudio.push_back({"shield_hit", "", sh.ownerId});
                lastEventNotice = "INTERCEPTED BY ENEMY SHIELD";
                if (!isTreatyActive()) {
                    sh.hp -= 1;
                    sh.hitFlash = 1.0f;
                    if (sh.hp <= 0) {
                        sh.alive = false;
                        std::unordered_set<int> affected;
                        processEntityDestructions({sh.id}, p.ownerId, affected);
                        for (int own : affected) {
                            recomputeTetherConnectivity(own, p.ownerId);
                        }
                    }
                }
                return;
            }
        }

        float groundH = terrain.heightAt(h2.x, h2.y);
        int nearVent = (p.type == UnitType::Collector) ? terrain.nearestVent(h2, 4.5f) : -1;
        bool onBridge = (p.type != UnitType::Bridge) && isSupportedByBridge(h2);

        // Finite-volume liquid water check: submerged ground pods splash & sink (except Balloon, Water Bridge, Bridge-supported pods, or Collector on Energy Pool!)
        if (p.type != UnitType::Scout && p.type != UnitType::Bridge && nearVent < 0 && !onBridge && terrain.isUnderwater(h2.x, h2.y)) {
            emitReverseBurn();
            Vec3 splashPos{h2.x, terrain.liquidSurfaceAt(h2.x, h2.y) + 0.25f, h2.y};
            explosions.push_back({splashPos, 1.6f, 0.0f, 0.65f, {0.35f, 0.55f, 1.0f}});
            spawnParticles(splashPos, {0.35f, 0.55f, 1.0f}, 24, 6.8f);
            lastEventNotice = "SUBMERGED IN WATER - POD LOST";
            pendingAudio.push_back({"water_splash", "", p.ownerId});
            return;
        }

        bool canPlace = (p.type == UnitType::Scout || p.type == UnitType::Bridge || nearVent >= 0 || onBridge) ? true : terrain.isFlatEnough(h2.x, h2.y, 0.56f);
        if (!canPlace && lastEventNotice.empty()) {
            lastEventNotice = "TERRAIN TOO STEEP - DEPLOYMENT FAILED";
        }
        std::string crossReason;
        bool crawlerHitEntity = false;
        for (const auto& existing : entities) {
            if (!existing.alive) continue;
            if ((existing.type == UnitType::Scout) != (p.type == UnitType::Scout)) continue;
            if (existing.type == UnitType::Bridge && p.type != UnitType::Bridge && p.type != UnitType::Crawler) continue; // structures can land on a Bridge platform!
            float contactDist = (p.type == UnitType::Crawler) ? 2.3f : 2.2f;
            if (wrapDist2D(existing.pos, h2, terrain.worldSize) < contactDist) {
                canPlace = false;
                if (p.type == UnitType::Crawler) crawlerHitEntity = true;
                break;
            }
        }
        if (crawlerHitEntity) {
            terrain.deformCrater(h2.x, h2.y, 1.8f, 0.75f);
            explosions.push_back({{h2.x, groundH + 0.5f, h2.y}, 2.75f, 0.0f, 0.75f, {1.0f, 0.52f, 0.2f}});
            spawnParticles({h2.x, groundH + 0.5f, h2.y}, {1.0f, 0.65f, 0.25f}, 24, 8.5f);
            pendingAudio.push_back({"explosion_large", "", p.ownerId});
            applyBlastDamage(p.ownerId, h2, 2.75f, 4, false, false);
            return;
        }
        if (canPlace && def.requiresTether) {
            const Entity* par = findEntity(p.launcherId);
            if (par && tetherCrossesWater(par->pos, h2)) {
                canPlace = false;
                lastEventNotice = "WATER BLOCKS TETHER - DEPLOYMENT FAILED";
                pendingAudio.push_back({"bridge_severed", "", p.ownerId});
            } else if (wouldCordCross(p.launcherId, h2, &crossReason)) {
                canPlace = false;
                lastEventNotice = "TETHER CROSSED - DEPLOYMENT FAILED";
                pendingAudio.push_back({"bridge_severed", "", p.ownerId});
            }
        }
        if (canPlace) {
            Entity ne;
            ne.id = nextEntityId++;
            ne.type = p.type;
            ne.ownerId = p.ownerId;
            ne.parentId = def.requiresTether ? p.launcherId : -1;
            ne.pos = h2;
            if (p.type == UnitType::Crawler) {
                ne.yaw = std::atan2(p.vel.x, p.vel.z);
            }
            if (p.type == UnitType::Scout) {
                ne.y = balloonObjectiveYAt(h2.x, h2.y);
                pendingAudio.push_back({"balloon_open", "", p.ownerId});
            } else if (p.type == UnitType::Bridge) {
                ne.y = std::max(groundH, terrain.liquidSurfaceAt(h2.x, h2.y));
            } else if (p.type == UnitType::Collector) {
                ne.linkedVentIdx = nearVent;
                ne.y = onBridge
                           ? std::max(groundH, terrain.liquidSurfaceAt(h2.x, h2.y)) + 0.18f
                           : ((ne.linkedVentIdx >= 0 || terrain.isInEnergyPool(h2.x, h2.y))
                                  ? terrain.liquidSurfaceAt(h2.x, h2.y)
                                  : groundH);
                if (ne.linkedVentIdx >= 0) pendingAudio.push_back({"bridge_extractor", "", p.ownerId});
            } else {
                ne.y = onBridge ? std::max(groundH, terrain.liquidSurfaceAt(h2.x, h2.y)) + 0.18f : groundH;
            }
            ne.hp = def.maxHp;
            ne.maxHp = def.maxHp;
            ne.buildAnim = 0.05f;
            ne.stealth = (p.type == UnitType::Mine);
            if (p.type == UnitType::Shield) {
                ne.initShieldPanels();
                initShieldPylons(ne, entities, players, terrain.worldSize);
            }
            entities.push_back(ne);
            players[p.ownerId].stats.structuresBuilt += 1;
            pendingAudio.push_back({"tether_lock", "", p.ownerId});
            pendingAudio.push_back({"ui_deploy", "", p.ownerId});
            Vec3 fxPos{h2.x, ne.y + 0.4f, h2.y};
            spawnParticles(fxPos, GameData::instance().colors()[players[p.ownerId].cfg.colorId % 8].emissive, 14, 4.5f);
            if (p.type != UnitType::Scout) checkProximityMines();
            return;
        } else {
            emitReverseBurn();
            terrain.deformCrater(h2.x, h2.y, 2.2f, 0.35f);
            explosions.push_back({hitPos, 2.6f, 0.0f, 0.55f, {1.0f, 0.45f, 0.25f}});
            spawnParticles(hitPos, {1.0f, 0.55f, 0.25f}, 18, 6.0f);
            pendingAudio.push_back({"explosion_small", "", p.ownerId});
            return;
        }
    }

    bool isEmp = (p.type == UnitType::Emp);
    bool isVirus = (p.type == UnitType::Virus);
    bool isLeech = (p.type == UnitType::Leech);
    bool isTsar = (p.type == UnitType::BunkerBuster);
    bool isHeavy = (!p.isClusterPellet) && (p.type == UnitType::Missile || p.type == UnitType::Shell || isTsar);

    // Weapons landing in open blue water (away from Bridges or floating structures) splash harmlessly instead of blasting dry craters
    if (terrain.isUnderwater(h2.x, h2.y) && !isSupportedByBridge(h2)) {
        bool directSurfaceUnitHit = false;
        for (const auto& e : entities) {
            if (!e.alive || e.type == UnitType::Scout || e.type == UnitType::Flare) continue;
            if (wrapDist2D(e.pos, h2, terrain.worldSize) <= 1.85f) {
                directSurfaceUnitHit = true;
                break;
            }
        }
        if (!directSurfaceUnitHit) {
            Vec3 splashPos{h2.x, terrain.liquidSurfaceAt(h2.x, h2.y) + 0.25f, h2.y};
            explosions.push_back({splashPos, isHeavy ? 2.4f : 1.7f, 0.0f, 0.65f, {0.35f, 0.65f, 1.0f}});
            spawnParticles(splashPos, {0.42f, 0.78f, 1.0f}, isHeavy ? 32 : 22, isHeavy ? 8.2f : 6.4f);
            terrain.triggerWaterWave(h2.x, h2.y, isHeavy ? 3.2f : 2.0f, isHeavy ? 0.65f : 0.40f);
            pendingAudio.push_back({"water_splash", "", p.ownerId});
            if (!p.isClusterPellet) lastEventNotice = "SHOT LOST IN WATER";
            return;
        }
    }

    if (!isEmp && !isVirus && !isLeech) {
        if (p.isClusterPellet) {
            terrain.deformCrater(h2.x, h2.y, 1.50f, 0.34f);
        } else if (isTsar) {
            terrain.deformCrater(h2.x, h2.y, 3.1f, 1.80f);
        } else {
            terrain.deformCrater(h2.x, h2.y, p.blastRadius * 0.78f, p.type == UnitType::Missile ? 1.55f : 0.96f);
        }
    }

    Vec3 col = isEmp ? Vec3{0.28f, 0.85f, 1.0f}
             : (isVirus ? Vec3{0.58f, 1.0f, 0.28f}
             : (isLeech ? Vec3{0.82f, 0.28f, 1.0f}
             : (isTsar ? Vec3{1.0f, 0.36f, 0.14f} : Vec3{1.0f, 0.62f, 0.18f})));
    explosions.push_back({hitPos, p.blastRadius, 0.0f, isHeavy ? 0.90f : 0.60f, col});
    spawnParticles(hitPos, col, isTsar ? 42 : (isHeavy ? 34 : (p.isClusterPellet ? 14 : 24)), isHeavy ? 10.5f : 7.5f);
    pendingAudio.push_back({isEmp ? "emp_pulse" : (isTsar ? "explosion_core" : (isHeavy ? "explosion_large" : "explosion_small")), "", p.ownerId});

    applyBlastDamage(p.ownerId, h2, p.blastRadius, p.damage, isEmp, isVirus);

    // Siphon Leech latches onto nearest alive enemy Collector or Hub within 4.5u (stealing 2E/gen for 2 gens)
    if (isLeech && !isTreatyActive()) {
        Entity* bestTarget = nullptr;
        float bestScore = 1e9f;
        for (auto& e : entities) {
            if (!e.alive || players[e.ownerId].cfg.team == players[p.ownerId].cfg.team) continue;
            bool validLeechTarget = (e.type == UnitType::Collector || e.type == UnitType::Hub ||
                                     e.type == UnitType::CommandCore || e.type == UnitType::Cannon ||
                                     e.type == UnitType::MortarHub);
            if (!validLeechTarget) continue;
            float d = wrapDist2D(e.pos, h2, terrain.worldSize);
            if (d <= 2.25f) {
                float bias = (e.type == UnitType::Collector || e.type == UnitType::Hub) ? 0.0f : 1.2f;
                if (d + bias < bestScore) { bestScore = d + bias; bestTarget = &e; }
            }
        }
        if (bestTarget) {
            bestTarget->leechTurns = 2;
            bestTarget->leechOwner = p.ownerId;
            bestTarget->hitFlash = 1.0f;
            lastEventNotice = "SIPHON LEECH ATTACHED (2E/GEN)";
        }
    }
}

void GameState::handleSpikeImpact(const Projectile& p, Vec3 hitPos) {
    Vec2 h2{hitPos.x, hitPos.z};
    float ws = terrain.worldSize;
    constexpr float POWER_LINE_HIT_RADIUS = 1.65f;
    const Vec3 flashCol{1.0f, 0.96f, 0.78f};
    const Vec3 arcCol{1.0f, 0.94f, 0.62f};

    auto emitSpikeSurgeBeam = [&](Vec2 aXZ, Vec2 bXZ, float dur) {
        Vec2 delta = wrapDelta2D(aXZ, bXZ, ws);
        float dist = delta.len();
        if (dist < 0.05f || dist > ws * 0.45f) return;
        int segs = clampi(static_cast<int>(std::ceil(dist * 1.15f)), 4, 18);
        Vec2 perp = Vec2{-delta.y, delta.x} / dist;
        Vec3 prev{aXZ.x, terrain.liquidSurfaceAt(aXZ.x, aXZ.y) + 0.58f, aXZ.y};
        for (int i = 1; i <= segs; ++i) {
            float t = static_cast<float>(i) / static_cast<float>(segs);
            float env = std::sin(t * PI);
            float jag = ((i % 2 == 0) ? 1.0f : -1.0f) * std::min(0.42f, dist * 0.06f) * env;
            float wx = wrapCoord(aXZ.x + delta.x * t + perp.x * jag, ws);
            float wz = wrapCoord(aXZ.y + delta.y * t + perp.y * jag, ws);
            float wy = terrain.liquidSurfaceAt(wx, wz) + 0.58f + 0.28f * env;
            Vec3 cur{wx, wy, wz};
            beams.push_back({prev, cur, 0.0f, dur, arcCol});
            prev = cur;
        }
    };

    // 1. Check direct unit hit (closest alive non-Scout, non-Flare entity within blastRadius = 2.20u)
    int hitUnitId = -1;
    float bestUnitDist = p.blastRadius;
    for (const auto& e : entities) {
        if (!e.alive || e.type == UnitType::Scout || e.type == UnitType::Flare) continue;
        float d = wrapDist2D(e.pos, h2, ws);
        if (d <= bestUnitDist) {
            bestUnitDist = d;
            hitUnitId = e.id;
        }
    }

    // Target damage entries: (entityId, damage)
    std::vector<std::pair<int, int>> dmgList;
    bool hitPowerLine = false;

    if (hitUnitId > 0) {
        const Entity* hitEnt = findEntity(hitUnitId);
        if (hitEnt) {
            dmgList.push_back({hitEnt->id, 3});
            Vec2 hitXZ = hitEnt->pos;
            float hitY = hitEnt->y;
            int hitParentId = hitEnt->parentId;

            explosions.push_back({{hitXZ.x, hitY + 0.85f, hitXZ.y}, 3.4f, 0.0f, 0.65f, flashCol});
            spawnParticles({hitXZ.x, hitY + 0.85f, hitXZ.y}, arcCol, 34, 9.5f);

            // 1-hop direct tether neighbors take 2 damage (parent + direct children)
            std::unordered_set<int> added;
            added.insert(hitEnt->id);
            if (hitParentId > 0) {
                if (const Entity* par = findEntity(hitParentId)) {
                    if (added.insert(par->id).second) {
                        dmgList.push_back({par->id, 2});
                        emitSpikeSurgeBeam(hitXZ, par->pos, 0.60f);
                        explosions.push_back({{par->pos.x, par->y + 0.75f, par->pos.y}, 2.1f, 0.0f, 0.50f, arcCol});
                        spawnParticles({par->pos.x, par->y + 0.75f, par->pos.y}, arcCol, 16, 6.5f);
                    }
                }
            }
            for (const auto& ch : entities) {
                if (!ch.alive || ch.parentId != hitEnt->id) continue;
                if (added.insert(ch.id).second) {
                    dmgList.push_back({ch.id, 2});
                    emitSpikeSurgeBeam(hitXZ, ch.pos, 0.60f);
                    explosions.push_back({{ch.pos.x, ch.y + 0.75f, ch.pos.y}, 2.1f, 0.0f, 0.50f, arcCol});
                    spawnParticles({ch.pos.x, ch.y + 0.75f, ch.pos.y}, arcCol, 16, 6.5f);
                }
            }
            for (const auto& lk : extraTetherLinks) {
                int nbId = (lk.fromId == hitEnt->id) ? lk.toId : ((lk.toId == hitEnt->id) ? lk.fromId : -1);
                if (nbId < 0) continue;
                if (const Entity* nb = findEntity(nbId)) {
                    if (nb->alive && added.insert(nb->id).second) {
                        dmgList.push_back({nb->id, 2});
                        emitSpikeSurgeBeam(hitXZ, nb->pos, 0.60f);
                        explosions.push_back({{nb->pos.x, nb->y + 0.75f, nb->pos.y}, 2.1f, 0.0f, 0.50f, arcCol});
                        spawnParticles({nb->pos.x, nb->y + 0.75f, nb->pos.y}, arcCol, 16, 6.5f);
                    }
                }
            }

            terrain.deformCrater(h2.x, h2.y, 1.35f, 0.35f);
            pendingAudio.push_back({"explosion_large", "", p.ownerId});
            if (dmgList.size() > 1) {
                lastEventNotice = "SPIKE SURGE (3 DMG + 2 DMG x" + std::to_string(dmgList.size() - 1) + ")";
            }
        }
    } else {
        // 2. No direct unit hit -> check direct hit on any active power line / tether segment
        int lineEndA = -1;
        int lineEndB = -1;
        float bestLineDist = POWER_LINE_HIT_RADIUS;
        for (const auto& e : entities) {
            if (!e.alive || e.parentId < 0) continue;
            const Entity* par = findEntity(e.parentId);
            if (!par || !par->alive) continue;
            Vec2 seg = wrapDelta2D(par->pos, e.pos, ws);
            Vec2 relHit = wrapDelta2D(par->pos, h2, ws);
            float l2 = seg.lenSq();
            float t = (l2 > 1e-6f) ? clampf(dot(relHit, seg) / l2, 0.0f, 1.0f) : 0.0f;
            Vec2 closest = seg * t;
            float d = (relHit - closest).len();
            if (d <= bestLineDist) {
                bestLineDist = d;
                lineEndA = par->id;
                lineEndB = e.id;
            }
        }

        if (lineEndA > 0 && lineEndB > 0) {
            hitPowerLine = true;
            const Entity* ea = findEntity(lineEndA);
            const Entity* eb = findEntity(lineEndB);
            if (ea && eb) {
                // Power-line hit: 3 damage to BOTH endpoints only (no extra 2-dmg chain)
                dmgList.push_back({ea->id, 3});
                dmgList.push_back({eb->id, 3});
                explosions.push_back({{h2.x, hitPos.y + 0.55f, h2.y}, 3.1f, 0.0f, 0.62f, flashCol});
                spawnParticles({h2.x, hitPos.y + 0.55f, h2.y}, arcCol, 30, 9.0f);
                emitSpikeSurgeBeam(h2, ea->pos, 0.62f);
                emitSpikeSurgeBeam(h2, eb->pos, 0.62f);
                explosions.push_back({{ea->pos.x, ea->y + 0.75f, ea->pos.y}, 2.4f, 0.0f, 0.55f, flashCol});
                explosions.push_back({{eb->pos.x, eb->y + 0.75f, eb->pos.y}, 2.4f, 0.0f, 0.55f, flashCol});
                spawnParticles({ea->pos.x, ea->y + 0.75f, ea->pos.y}, arcCol, 18, 7.2f);
                spawnParticles({eb->pos.x, eb->y + 0.75f, eb->pos.y}, arcCol, 18, 7.2f);
                if (!terrain.isUnderwater(h2.x, h2.y)) {
                    terrain.deformCrater(h2.x, h2.y, 1.25f, 0.28f);
                }
                pendingAudio.push_back({"explosion_large", "", p.ownerId});
                lastEventNotice = "SPIKE STRUCK POWER LINE (3 DMG x2)";
            }
        }
    }

    // 3. Miss: water splash if over open blue water, otherwise blinding flash on ground
    if (dmgList.empty()) {
        if (terrain.isUnderwater(h2.x, h2.y) && !isSupportedByBridge(h2)) {
            Vec3 splashPos{h2.x, terrain.liquidSurfaceAt(h2.x, h2.y) + 0.25f, h2.y};
            explosions.push_back({splashPos, 2.0f, 0.0f, 0.60f, {0.42f, 0.76f, 1.0f}});
            spawnParticles(splashPos, {0.48f, 0.82f, 1.0f}, 24, 7.0f);
            terrain.triggerWaterWave(h2.x, h2.y, 2.2f, 0.45f);
            pendingAudio.push_back({"water_splash", "", p.ownerId});
            lastEventNotice = "SHOT LOST IN WATER";
            return;
        }
        terrain.deformCrater(h2.x, h2.y, 1.20f, 0.25f);
        explosions.push_back({{h2.x, hitPos.y + 0.45f, h2.y}, 2.6f, 0.0f, 0.55f, flashCol});
        spawnParticles({h2.x, hitPos.y + 0.45f, h2.y}, arcCol, 22, 7.5f);
        pendingAudio.push_back({"explosion_small", "", p.ownerId});
        return;
    }

    if (isTreatyActive()) {
        lastEventNotice = "TREATY ACTIVE - NO BUILDING DAMAGE (" + std::to_string(config.treatyRounds - roundNumber + 1) + " GEN LEFT)";
        return;
    }

    // 4. Apply collected Spike damage cleanly (Shield takes full direct/chain dmg without double-mitigation; 4 HP survives 3 dmg with 1 HP)
    bool hitHostile = false;
    std::unordered_set<int> affectedOwners;
    std::vector<int> newlyDeadIds;

    for (const auto& entry : dmgList) {
        Entity* e = findEntityMut(entry.first);
        if (!e || !e->alive) continue;
        int rawDmg = entry.second;
        int finalDmg = (e->type == UnitType::Shield) ? rawDmg : checkShieldMitigation(e->ownerId, e->pos, rawDmg);
        if (finalDmg <= 0) continue;

        e->hp -= finalDmg;
        e->hitFlash = 1.0f;
        if (e->ownerId != p.ownerId) {
            hitHostile = true;
            players[p.ownerId].stats.directHits += 1;
        }
        if (e->hp <= 0) {
            e->alive = false;
            affectedOwners.insert(e->ownerId);
            if (e->ownerId != p.ownerId) players[p.ownerId].stats.targetsWrecked += 1;
            newlyDeadIds.push_back(e->id);
        }
    }
    (void)hitPowerLine;

    processEntityDestructions(newlyDeadIds, p.ownerId, affectedOwners);

    for (int own : affectedOwners) {
        recomputeTetherConnectivity(own, p.ownerId);
    }

    if (hitHostile && p.ownerId >= 0 && p.ownerId < static_cast<int>(players.size())) {
        const auto& vp = GameData::instance().factions()[players[p.ownerId].cfg.factionId % 4].voicePrefix;
        pendingAudio.push_back({vp + "_hit", "", p.ownerId});
    }
}

void GameState::triggerHubExplosion(const Entity& hub, int attackerId, std::vector<int>* outKilledIds) {
    // Doubled explosion radii: Powered Collectors explode in 10.50u; Hubs/Cores/Unpowered Collectors in 7.50u!
    Vec2 h2 = hub.pos;
    bool poweredCollector = (hub.type == UnitType::Collector && hub.linkedVentIdx >= 0);
    float blastR = poweredCollector ? 10.50f : 7.50f;
    float craterR = poweredCollector ? 6.8f : 5.6f;
    float craterD = poweredCollector ? 1.55f : 1.35f;
    terrain.deformCrater(h2.x, h2.y, craterR, craterD);
    explosions.push_back({{h2.x, hub.y + 1.0f, h2.y}, blastR, 0.0f, 1.15f, {1.0f, 0.82f, 0.36f}});
    spawnParticles({h2.x, hub.y + 1.0f, h2.y}, {1.0f, 0.65f, 0.22f}, poweredCollector ? 48 : 36, 12.0f);
    pendingAudio.push_back({"explosion_core", "", hub.ownerId});

    if (isTreatyActive()) return;
    for (auto& e : entities) {
        if (!e.alive || e.id == hub.id || e.type == UnitType::Scout || e.type == UnitType::Flare) continue;
        if (wrapDist2D(e.pos, h2, terrain.worldSize) <= blastR) {
            e.hp -= 3;
            e.hitFlash = 1.0f;
            if (e.hp <= 0) {
                e.alive = false;
                if (attackerId >= 0 && attackerId < static_cast<int>(players.size()) && e.ownerId != attackerId) {
                    players[attackerId].stats.targetsWrecked += 1;
                }
                if (outKilledIds) outKilledIds->push_back(e.id);
            }
        }
    }
}

void GameState::processEntityDestructions(const std::vector<int>& initialDeadIds, int attackerId, std::unordered_set<int>& affectedOwners) {
    if (initialDeadIds.empty()) return;
    std::queue<int> q;
    std::unordered_set<int> processed;
    for (int id : initialDeadIds) {
        if (processed.insert(id).second) q.push(id);
    }

    auto findAnyById = [&](int id) -> const Entity* {
        for (const auto& ent : entities) {
            if (ent.id == id) return &ent;
        }
        return nullptr;
    };

    while (!q.empty()) {
        int deadId = q.front();
        q.pop();
        const Entity* ePtr = findAnyById(deadId);
        if (!ePtr) continue;
        Entity dead = *ePtr;
        affectedOwners.insert(dead.ownerId);

        std::vector<int> secondaryKilled;
        if (dead.type == UnitType::CommandCore) {
            triggerCoreCollapse(dead.id, attackerId, &secondaryKilled);
        } else if (dead.type == UnitType::Hub || dead.type == UnitType::Collector || dead.type == UnitType::RedundancyHub) {
            triggerHubExplosion(dead, attackerId, &secondaryKilled);
        } else if (dead.type == UnitType::Crawler) {
            terrain.deformCrater(dead.pos.x, dead.pos.y, 2.0f, 0.75f);
            explosions.push_back({{dead.pos.x, dead.y + 0.5f, dead.pos.y}, 2.75f, 0.0f, 0.75f, {1.0f, 0.52f, 0.2f}});
            spawnParticles({dead.pos.x, dead.y + 0.5f, dead.pos.y}, {1.0f, 0.65f, 0.25f}, 26, 8.5f);
            pendingAudio.push_back({"explosion_large", "", dead.ownerId});
            if (!isTreatyActive()) {
                int blastAttacker = attackerId >= 0 ? attackerId : dead.ownerId;
                for (auto& e : entities) {
                    if (!e.alive || e.id == dead.id || e.type == UnitType::Scout || e.type == UnitType::Flare) continue;
                    if (wrapDist2D(e.pos, dead.pos, terrain.worldSize) <= 2.75f) {
                        int finalDmg = checkShieldMitigation(e.ownerId, e.pos, 4);
                        if (finalDmg > 0) {
                            e.hp -= finalDmg;
                            e.hitFlash = 1.0f;
                            if (blastAttacker >= 0 && blastAttacker < static_cast<int>(players.size()) && e.ownerId != blastAttacker) {
                                players[blastAttacker].stats.directHits += 1;
                            }
                            if (e.hp <= 0) {
                                e.alive = false;
                                if (blastAttacker >= 0 && blastAttacker < static_cast<int>(players.size()) && e.ownerId != blastAttacker) {
                                    players[blastAttacker].stats.targetsWrecked += 1;
                                }
                                secondaryKilled.push_back(e.id);
                            }
                        }
                    }
                }
            }
        } else if (dead.type == UnitType::Capacitor) {
            float capR = (2.25f + static_cast<float>(dead.storedEnergy) * 0.58f) * 2.0f;
            terrain.deformCrater(dead.pos.x, dead.pos.y, capR * 0.65f, 0.75f + static_cast<float>(dead.storedEnergy) * 0.12f);
            explosions.push_back({{dead.pos.x, dead.y + 0.7f, dead.pos.y}, capR, 0.0f, 0.90f, {0.32f, 0.90f, 1.0f}});
            spawnParticles({dead.pos.x, dead.y + 0.7f, dead.pos.y}, {0.38f, 0.92f, 1.0f}, 30, 9.5f);
            pendingAudio.push_back({"explosion_core", "", dead.ownerId});
            if (!isTreatyActive()) {
                int blastAttacker = attackerId >= 0 ? attackerId : dead.ownerId;
                for (auto& e : entities) {
                    if (!e.alive || e.id == dead.id || e.type == UnitType::Scout || e.type == UnitType::Flare) continue;
                    if (wrapDist2D(e.pos, dead.pos, terrain.worldSize) <= capR) {
                        int finalDmg = checkShieldMitigation(e.ownerId, e.pos, 3);
                        if (finalDmg > 0) {
                            e.hp -= finalDmg;
                            e.hitFlash = 1.0f;
                            if (blastAttacker >= 0 && blastAttacker < static_cast<int>(players.size()) && e.ownerId != blastAttacker) {
                                players[blastAttacker].stats.directHits += 1;
                            }
                            if (e.hp <= 0) {
                                e.alive = false;
                                if (blastAttacker >= 0 && blastAttacker < static_cast<int>(players.size()) && e.ownerId != blastAttacker) {
                                    players[blastAttacker].stats.targetsWrecked += 1;
                                }
                                secondaryKilled.push_back(e.id);
                            }
                        }
                    }
                }
            }
        } else {
            explosions.push_back({{dead.pos.x, dead.y + 0.8f, dead.pos.y}, 3.6f, 0.0f, 0.65f, {1.0f, 0.6f, 0.25f}});
            spawnParticles({dead.pos.x, dead.y + 0.8f, dead.pos.y}, {1.0f, 0.7f, 0.3f}, 18, 7.0f);
        }

        for (int sid : secondaryKilled) {
            if (processed.insert(sid).second) q.push(sid);
        }
    }
}

void GameState::applyBlastDamage(int attackerId, Vec2 center, float radius, int dmg, bool applyEmp, bool applyVirus) {
    bool hitHostile = false;
    bool treatyBlockedAny = false;
    const bool treatyOn = isTreatyActive();
    std::unordered_set<int> affectedOwners;
    std::vector<int> newlyDeadIds;

    for (auto& e : entities) {
        if (!e.alive) continue;
        if (e.type == UnitType::Flare) {
            e.y = terrain.liquidSurfaceAt(e.pos.x, e.pos.y);
            continue; // Orbital flares are invulnerable for their 2-gen duration!
        }
        if (e.type == UnitType::Scout) {
            e.y = balloonObjectiveYAt(e.pos.x, e.pos.y);
            continue; // Ground blasts cannot hit high-altitude sky balloons!
        }
        float gh = terrain.heightAt(e.pos.x, e.pos.y);
        bool onBr = (e.type != UnitType::Bridge) && isSupportedByBridge(e.pos);
        e.y = (e.type == UnitType::Bridge ||
               (e.type == UnitType::Collector && (e.linkedVentIdx >= 0 || terrain.isInEnergyPool(e.pos.x, e.pos.y))))
                  ? std::max(gh, terrain.liquidSurfaceAt(e.pos.x, e.pos.y))
                  : (onBr ? std::max(gh, terrain.liquidSurfaceAt(e.pos.x, e.pos.y)) + 0.18f : gh);
        float d = wrapDist2D(e.pos, center, terrain.worldSize);
        if (d > radius) continue;

        if (treatyOn) {
            treatyBlockedAny = true;
            continue;
        }

        if (applyEmp) {
            if (players[e.ownerId].cfg.team != players[attackerId].cfg.team) {
                e.empTurns = std::max(e.empTurns, 1);
                e.hitFlash = 1.0f;
                hitHostile = true;
            }
            continue;
        }
        int effectiveDmg = dmg;
        if (applyVirus && e.ownerId != attackerId) {
            // Virus shuts down building for 1 turn and deals at most 1 damage ONCE per building!
            e.virusTurns = 1;
            e.hitFlash = 1.0f;
            hitHostile = true;
            if (e.virusDamaged) {
                effectiveDmg = 0;
            } else {
                e.virusDamaged = true;
                effectiveDmg = 1;
            }
        }

        if (effectiveDmg > 0) {
            int finalDmg = checkShieldMitigation(e.ownerId, e.pos, effectiveDmg);
            if (finalDmg > 0) {
                e.hp -= finalDmg;
                e.hitFlash = 1.0f;
                if (attackerId >= 0 && attackerId < static_cast<int>(players.size()) && e.ownerId != attackerId) {
                    hitHostile = true;
                    players[attackerId].stats.directHits += 1;
                }
                if (e.hp <= 0) {
                    e.alive = false;
                    affectedOwners.insert(e.ownerId);
                    if (attackerId >= 0 && attackerId < static_cast<int>(players.size()) && e.ownerId != attackerId) {
                        players[attackerId].stats.targetsWrecked += 1;
                    }
                    newlyDeadIds.push_back(e.id);
                }
            }
        }
    }

    // EMP that missed the central Shield emitter tower but hits a rim Shield pylon temporarily disables that pylon (1 turn)
    if (applyEmp && !treatyOn) {
        for (auto& sh : entities) {
            if (!sh.alive || sh.type != UnitType::Shield || sh.pylonCount < 2) continue;
            if (players[sh.ownerId].cfg.team == players[attackerId].cfg.team) continue;
            if (sh.empTurns > 0) continue; // Entire emitter was already EMP-disabled
            bool hitAnyPylon = false;
            for (int k = 0; k < sh.pylonCount; ++k) {
                const Vec2 pyXZ = shieldPylonWorldXZ(sh, k, terrain.worldSize);
                if (wrapDist2D(pyXZ, center, terrain.worldSize) <= radius + 0.90f) {
                    sh.pylonEmpTurns[k] = std::max<uint8_t>(sh.pylonEmpTurns[k], 1);
                    sh.domeHitFlash = 1.0f;
                    hitAnyPylon = true;
                    hitHostile = true;
                    Vec3 pyW{pyXZ.x, terrain.heightAt(pyXZ.x, pyXZ.y) + 0.6f, pyXZ.y};
                    spawnParticles(pyW, {0.30f, 0.86f, 1.0f}, 16, 6.0f);
                }
            }
            if (hitAnyPylon) {
                lastEventNotice = "SHIELD PYLON EMP-DISABLED!";
            }
        }
    }

    if (config.destructibleShieldPylons && !treatyOn && !applyEmp && dmg > 0) {
        for (auto& sh : entities) {
            if (!sh.alive || sh.type != UnitType::Shield || sh.pylonCount <= 0) continue;
            for (int k = 0; k < sh.pylonCount; ++k) {
                if (sh.pylonKnockedOut[k] != 0) continue;
                const Vec2 pyXZ = shieldPylonWorldXZ(sh, k, terrain.worldSize);
                if (wrapDist2D(pyXZ, center, terrain.worldSize) <= radius + 0.90f) {
                    sh.pylonKnockedOut[k] = 1;
                    sh.domeHitFlash = 1.0f;
                    Vec3 pyW{pyXZ.x, terrain.heightAt(pyXZ.x, pyXZ.y) + 0.6f, pyXZ.y};
                    explosions.push_back({pyW, 2.4f, 0.0f, 0.50f, {1.0f, 0.54f, 0.16f}});
                    spawnParticles(pyW, {1.0f, 0.60f, 0.20f}, 18, 6.5f);
                    lastEventNotice = "SHIELD PYLON KNOCKED OUT!";
                }
            }
        }
    }

    if (treatyBlockedAny) {
        lastEventNotice = "TREATY ACTIVE - NO BUILDING DAMAGE (" + std::to_string(config.treatyRounds - roundNumber + 1) + " GEN LEFT)";
    }

    processEntityDestructions(newlyDeadIds, attackerId, affectedOwners);

    for (int own : affectedOwners) {
        recomputeTetherConnectivity(own, attackerId);
    }

    if (hitHostile && attackerId >= 0 && attackerId < static_cast<int>(players.size())) {
        const auto& vp = GameData::instance().factions()[players[attackerId].cfg.factionId % 4].voicePrefix;
        pendingAudio.push_back({vp + "_hit", "", attackerId});
    }
}

void GameState::triggerCoreCollapse(int coreEntityId, int attackerId, std::vector<int>* outKilledIds) {
    for (auto& e : entities) {
        if (e.id == coreEntityId) {
            int own = e.ownerId;
            Entity coreCopy = e;
            triggerHubExplosion(coreCopy, attackerId, outKilledIds);
            bool hasLiveRedundancyRoot = false;
            for (const auto& other : entities) {
                if (other.alive && other.ownerId == own && other.type == UnitType::RedundancyHub) {
                    hasLiveRedundancyRoot = true;
                    break;
                }
            }
            if (!hasLiveRedundancyRoot) {
                for (auto& other : entities) {
                    if (other.alive && other.ownerId == own && GameData::instance().unit(other.type).requiresTether) {
                        other.alive = false;
                        explosions.push_back({{other.pos.x, other.y + 0.6f, other.pos.y}, 3.2f, 0.0f, 0.65f, {1.0f, 0.45f, 0.15f}});
                        if (attackerId >= 0 && attackerId < static_cast<int>(players.size()) && own != attackerId) {
                            players[attackerId].stats.targetsWrecked += 1;
                        }
                    }
                }
                players[own].alive = false;
            } else {
                lastEventNotice = "CORE LOST — REDUNDANCY HUB HOLDING POWER!";
            }
            return;
        }
    }
}

void GameState::recomputeTetherConnectivity(int ownerId, int attackerId) {
    if (ownerId < 0 || ownerId >= static_cast<int>(players.size())) return;
    syncEntityIdIndex();
    Vec3 ownerCol = GameData::instance().colors()[players[ownerId].cfg.colorId % 8].emissive;

    const size_t nEnt = entities.size();
    tetherFlooded_.assign(nEnt, 0);
    tetherConnected_.assign(nEnt, 0);
    tetherQueue_.clear();
    tetherBridges_.clear();

    for (size_t idx : bridgeEntityIdxs_) {
        if (entities[idx].alive) tetherBridges_.push_back(entities[idx].pos);
    }

    auto findIdxById = [&](int id) -> int {
        if (id < 0 || static_cast<size_t>(id) >= entityIdToIdx_.size()) return -1;
        int idx = entityIdToIdx_[static_cast<size_t>(id)];
        return (idx >= 0 && static_cast<size_t>(idx) < nEnt) ? idx : -1;
    };

    const float ws = terrain.worldSize;
    auto pointOnBridge = [&](Vec2 pos) -> bool {
        constexpr float maxDistSq = 3.35f * 3.35f;
        for (const Vec2& bp : tetherBridges_) {
            if (wrapDistSq2D(bp, pos, ws) <= maxDistSq) return true;
        }
        return false;
    };

    auto checkLinkFloodBreak = [&](Vec2 aPos, Vec2 bPos) -> float {
        Vec2 delta = wrapDelta2D(aPos, bPos, ws);
        float dist = delta.len();
        if (dist < 0.5f) return -1.0f;
        int samples = std::max(6, static_cast<int>(std::ceil(dist / 0.85f)));
        for (int s = 1; s < samples; ++s) {
            float t = static_cast<float>(s) / static_cast<float>(samples);
            Vec2 pt{wrapCoord(aPos.x + delta.x * t, ws),
                    wrapCoord(aPos.y + delta.y * t, ws)};
            if (terrain.waterDepthAt(pt.x, pt.y) > 0.14f && !pointOnBridge(pt)) {
                return t;
            }
        }
        return -1.0f;
    };

    // Collect all live power roots for this owner: CommandCore + any alive RedundancyHubs!
    for (size_t i = 0; i < nEnt; ++i) {
        const auto& e = entities[i];
        if (!e.alive || e.ownerId != ownerId) continue;
        if (e.type == UnitType::CommandCore || e.type == UnitType::RedundancyHub) {
            if (!tetherConnected_[i]) {
                tetherConnected_[i] = 1;
                tetherQueue_.push_back(static_cast<int>(i));
            }
        }
    }

    if (tetherQueue_.empty()) {
        for (auto& e : entities) {
            if (e.alive && e.ownerId == ownerId && GameData::instance().unit(e.type).requiresTether) {
                int pIdx = findIdxById(e.parentId);
                if (pIdx >= 0) {
                    burningTethers.push_back({entities[static_cast<size_t>(pIdx)].pos, e.pos, ownerCol, 0.0f, 0.90f, false, 0.15f});
                }
                e.alive = false;
            }
        }
        extraTetherLinks.erase(
            std::remove_if(extraTetherLinks.begin(), extraTetherLinks.end(),
                           [ownerId](const ExtraTetherLink& lk) { return lk.ownerId == ownerId; }),
            extraTetherLinks.end());
        players[ownerId].alive = false;
        return;
    }

    // Build undirected power graph adjacency from non-flooded primary parentId conduits + extra Connection Line links
    std::vector<std::vector<int>> adj(nEnt);

    for (size_t i = 0; i < nEnt; ++i) {
        const auto& e = entities[i];
        if (!e.alive || e.ownerId != ownerId || e.parentId < 0) continue;
        if (!GameData::instance().unit(e.type).requiresTether) continue;
        int pIdx = findIdxById(e.parentId);
        if (pIdx >= 0 && entities[static_cast<size_t>(pIdx)].alive && entities[static_cast<size_t>(pIdx)].ownerId == ownerId) {
            const Entity& par = entities[static_cast<size_t>(pIdx)];
            float breakT = checkLinkFloodBreak(par.pos, e.pos);
            if (breakT >= 0.0f) {
                tetherFlooded_[i] = 1;
                burningTethers.push_back({par.pos, e.pos, ownerCol, 0.0f, 0.90f, false, breakT});
            } else {
                adj[static_cast<size_t>(pIdx)].push_back(static_cast<int>(i));
                adj[i].push_back(pIdx);
            }
        }
    }

    for (size_t li = 0; li < extraTetherLinks.size(); ) {
        const auto& lk = extraTetherLinks[li];
        if (lk.ownerId != ownerId) { ++li; continue; }
        int aIdx = findIdxById(lk.fromId);
        int bIdx = findIdxById(lk.toId);
        if (aIdx < 0 || bIdx < 0 || !entities[static_cast<size_t>(aIdx)].alive || !entities[static_cast<size_t>(bIdx)].alive) {
            if (aIdx >= 0 && bIdx >= 0) {
                burningTethers.push_back({entities[static_cast<size_t>(aIdx)].pos, entities[static_cast<size_t>(bIdx)].pos, ownerCol, 0.0f, 0.85f, false, 0.5f});
            }
            extraTetherLinks.erase(extraTetherLinks.begin() + static_cast<ptrdiff_t>(li));
            continue;
        }
        float breakT = checkLinkFloodBreak(entities[static_cast<size_t>(aIdx)].pos, entities[static_cast<size_t>(bIdx)].pos);
        if (breakT >= 0.0f) {
            burningTethers.push_back({entities[static_cast<size_t>(aIdx)].pos, entities[static_cast<size_t>(bIdx)].pos, ownerCol, 0.0f, 0.90f, false, breakT});
            extraTetherLinks.erase(extraTetherLinks.begin() + static_cast<ptrdiff_t>(li));
            continue;
        }
        adj[static_cast<size_t>(aIdx)].push_back(bIdx);
        adj[static_cast<size_t>(bIdx)].push_back(aIdx);
        ++li;
    }

    // Multi-root BFS across all live CommandCore + RedundancyHub roots
    size_t qHead = 0;
    while (qHead < tetherQueue_.size()) {
        int curIdx = tetherQueue_[qHead++];
        for (int nbIdx : adj[static_cast<size_t>(curIdx)]) {
            if (!tetherConnected_[static_cast<size_t>(nbIdx)] && entities[static_cast<size_t>(nbIdx)].alive) {
                tetherConnected_[static_cast<size_t>(nbIdx)] = 1;
                tetherQueue_.push_back(nbIdx);
            }
        }
    }

    bool anySevered = false;
    int cascadeIdx = 0;
    for (size_t i = 0; i < nEnt; ++i) {
        auto& e = entities[i];
        if (!e.alive || e.ownerId != ownerId) continue;
        if (!GameData::instance().unit(e.type).requiresTether) continue;
        if (!tetherConnected_[i]) {
            if (!tetherFlooded_[i]) {
                int pIdx = findIdxById(e.parentId);
                if (pIdx >= 0) {
                    float dur = 0.85f + std::min(0.45f, static_cast<float>(cascadeIdx) * 0.10f);
                    burningTethers.push_back({entities[static_cast<size_t>(pIdx)].pos, e.pos, ownerCol, 0.0f, dur, false, 0.25f});
                }
            }
            ++cascadeIdx;
            e.alive = false;
            anySevered = true;
            if (attackerId >= 0 && attackerId < static_cast<int>(players.size()) && attackerId != ownerId) {
                players[attackerId].stats.targetsWrecked += 1;
            }
            explosions.push_back({{e.pos.x, e.y + 0.5f, e.pos.y}, 3.4f, 0.0f, 0.65f, {1.0f, 0.55f, 0.18f}});
            spawnParticles({e.pos.x, e.y + 0.5f, e.pos.y}, {1.0f, 0.7f, 0.2f}, 14, 5.5f);
        }
    }
    if (anySevered) {
        extraTetherLinks.erase(
            std::remove_if(extraTetherLinks.begin(), extraTetherLinks.end(),
                           [&](const ExtraTetherLink& lk) {
                               int a = findIdxById(lk.fromId);
                               int b = findIdxById(lk.toId);
                               return a < 0 || b < 0 || !entities[static_cast<size_t>(a)].alive || !entities[static_cast<size_t>(b)].alive;
                           }),
            extraTetherLinks.end());
        pendingAudio.push_back({"explosion_small", "", ownerId});
        pendingAudio.push_back({"bridge_severed", "", ownerId});
    }
}

void GameState::checkProximityMines() {
    if (isTreatyActive()) return;
    std::vector<int> triggeredIds;
    for (const auto& m : entities) {
        if (!m.alive || m.type != UnitType::Mine) continue;
        for (const auto& other : entities) {
            if (!other.alive || other.id == m.id || other.type == UnitType::Scout || other.type == UnitType::Flare) continue;
            if (players[other.ownerId].cfg.team == players[m.ownerId].cfg.team) continue;
            if (wrapDist2D(m.pos, other.pos, terrain.worldSize) <= 2.25f) {
                triggeredIds.push_back(m.id);
                break;
            }
        }
    }
    for (int id : triggeredIds) {
        auto* m = findEntityMut(id);
        if (!m) continue;
        Vec2 pos = m->pos;
        int owner = m->ownerId;
        float y = m->y;
        m->alive = false;
        explosions.push_back({{pos.x, y + 0.4f, pos.y}, 2.25f, 0.0f, 0.75f, {1.0f, 0.42f, 0.18f}});
        spawnParticles({pos.x, y + 0.4f, pos.y}, {1.0f, 0.55f, 0.2f}, 20, 7.8f);
        pendingAudio.push_back({"explosion_large", "", owner});
        applyBlastDamage(owner, pos, 2.25f, 2, false, false);
    }
}

void GameState::stepCrawlers() {
    if (isTreatyActive()) return;
    // Crawlers march at END OF GENERATION across ALL active players!
    std::vector<int> crawlerIds;
    for (const auto& c : entities) {
        if (c.alive && c.type == UnitType::Crawler && c.empTurns == 0 && c.virusTurns == 0) {
            crawlerIds.push_back(c.id);
        }
    }

    for (int cid : crawlerIds) {
        Entity* c = findEntityMut(cid);
        if (!c || !c->alive) continue;

        // 1. Tesla Pylon magnetic redirection within 8.0u (overrides enemy search!)
        float bestD = 9999.0f;
        Vec2 targetPos{};
        bool found = false;
        float bestPylonD = 8.0f;
        for (const auto& py : entities) {
            if (!py.alive || py.type != UnitType::Pylon || py.empTurns > 0 || py.virusTurns > 0) continue;
            float d = wrapDist2D(c->pos, py.pos, terrain.worldSize);
            if (d <= bestPylonD) {
                bestPylonD = d;
                targetPos = py.pos;
                found = true;
            }
        }

        // 2. Otherwise steer toward nearest visible enemy non-Scout/non-Flare structure
        if (!found) {
            for (const auto& other : entities) {
                if (!other.alive || other.stealth || other.type == UnitType::Scout || other.type == UnitType::Flare) continue;
                if (players[other.ownerId].cfg.team == players[c->ownerId].cfg.team) continue;
                if (visibilityAt(c->ownerId, other.pos) < 0.3f) continue;
                float d = wrapDist2D(c->pos, other.pos, terrain.worldSize);
                if (d < bestD) { bestD = d; targetPos = other.pos; found = true; }
            }
        }

        // Steer strictly forward toward target, or continue along current forward heading in fog
        Vec2 stepVec = found
            ? wrapDelta2D(c->pos, targetPos, terrain.worldSize).normalized()
            : Vec2{std::sin(c->yaw), std::cos(c->yaw)};
        if (stepVec.lenSq() < 1e-4f) stepVec = {0.0f, 1.0f};
        c->yaw = std::atan2(stepVec.x, stepVec.y); // MeshKey::Crawler local +Z is prow/visor front

        constexpr float MAX_MOVE = 8.5f;
        constexpr float SUB_STEP = 0.45f;
        int steps = static_cast<int>(std::ceil(MAX_MOVE / SUB_STEP));
        float stepLen = MAX_MOVE / static_cast<float>(steps);

        bool detonated = false;
        bool submerged = false;
        for (int s = 0; s < steps; ++s) {
            c->pos.x = wrapCoord(c->pos.x + stepVec.x * stepLen, terrain.worldSize);
            c->pos.y = wrapCoord(c->pos.y + stepVec.y * stepLen, terrain.worldSize);
            c->y = terrain.heightAt(c->pos.x, c->pos.y);

            if (terrain.isUnderwater(c->pos.x, c->pos.y)) {
                Vec3 splashPos{c->pos.x, terrain.liquidSurfaceAt(c->pos.x, c->pos.y) + 0.25f, c->pos.y};
                int owner = c->ownerId;
                c->alive = false;
                explosions.push_back({splashPos, 3.0f, 0.0f, 0.60f, {0.35f, 0.55f, 1.0f}});
                spawnParticles(splashPos, {0.35f, 0.55f, 1.0f}, 22, 6.5f);
                lastEventNotice = "CRAWLER SUBMERGED IN WATER";
                pendingAudio.push_back({"explosion_small", "", owner});
                submerged = true;
                break;
            }

            // Explode on contact with ANY alive non-Scout/non-Flare entity (friendly OR enemy!)
            bool hitAnything = false;
            for (const auto& other : entities) {
                if (!other.alive || other.id == c->id || other.type == UnitType::Scout || other.type == UnitType::Flare) continue;
                if (wrapDist2D(c->pos, other.pos, terrain.worldSize) <= 2.3f) {
                    hitAnything = true;
                    break;
                }
            }
            if (hitAnything) {
                Vec2 blastP = c->pos;
                int owner = c->ownerId;
                float by = c->y;
                c->alive = false;
                terrain.deformCrater(blastP.x, blastP.y, 1.8f, 0.75f);
                explosions.push_back({{blastP.x, by + 0.5f, blastP.y}, 2.75f, 0.0f, 0.7f, {1.0f, 0.52f, 0.2f}});
                spawnParticles({blastP.x, by + 0.5f, blastP.y}, {1.0f, 0.65f, 0.25f}, 22, 8.0f);
                pendingAudio.push_back({"explosion_large", "", owner});
                if (!isTreatyActive()) {
                    applyBlastDamage(owner, blastP, 2.75f, 4, false, false); // Classic 4 damage, halved radius!
                }
                detonated = true;
                break;
            }
        }
        if (!detonated && !submerged) {
            pendingAudio.push_back({"crawler_move", "", c->ownerId});
        }
    }
    checkProximityMines();
}

std::vector<int> GameState::generationTurnOrder() const {
    std::vector<int> order;
    int n = static_cast<int>(players.size());
    if (n <= 0) return order;
    int start = clampi(generationLeadPlayer, 0, n - 1);
    for (int i = 0; i < n; ++i) {
        int pid = (start + i) % n;
        if (players[pid].alive) order.push_back(pid);
    }
    return order;
}

void GameState::triggerWeatherEvent(int slotIdx) {
    auto pool = GameData::instance().weatherPoolForBiome(terrain.biomeId);
    if (pool.empty()) return;

    uint64_t wSeed = static_cast<uint64_t>(config.seed)
                   ^ (static_cast<uint64_t>(roundNumber) * 0x9E3779B97F4A7C15ULL)
                   ^ (static_cast<uint64_t>(nextCmdSeq) * 0xBF58476D1CE4E5B9ULL)
                   ^ (static_cast<uint64_t>(slotIdx + 7) * 0x94D049BB133111EBULL);
    XorShift64 rng(wSeed);

    int chosenIdx = 0;
    if (slotIdx >= 0 && slotIdx < static_cast<int>(pool.size())) {
        chosenIdx = slotIdx;
    } else {
        chosenIdx = rng.rangeInt(0, static_cast<int>(pool.size()) - 1);
        if (pool.size() > 1 && pool[static_cast<size_t>(chosenIdx)].id == weather.lastEventId) {
            chosenIdx = (chosenIdx + 1 + rng.rangeInt(0, static_cast<int>(pool.size()) - 2)) % static_cast<int>(pool.size());
        }
    }

    const WeatherEventDef& ev = pool[static_cast<size_t>(chosenIdx)];
    weather.active = true;
    weather.id = ev.id;
    weather.lastEventId = ev.id;
    weather.generation = roundNumber;
    weather.turnsRemaining = 1;
    weather.code = ev.code;
    weather.name = ev.name;
    weather.subtitle = ev.subtitle;
    weather.fxKind = ev.fxKind;
    weather.strikePoints.clear();

    float ws = terrain.worldSize;
    auto isNearAnyCore = [&](Vec2 pos, float safeDist) -> bool {
        for (const auto& e : entities) {
            if (e.alive && e.type == UnitType::CommandCore && wrapDist2D(e.pos, pos, ws) < safeDist) {
                return true;
            }
        }
        return false;
    };

    auto isUnderActiveShield = [&](const Entity& target) -> bool {
        for (const auto& sh : entities) {
            if (!sh.alive || sh.type != UnitType::Shield || sh.empTurns > 0 || sh.virusTurns > 0) continue;
            if (players[sh.ownerId].cfg.team == players[target.ownerId].cfg.team &&
                wrapDist2D(sh.pos, target.pos, ws) <= 10.5f) {
                return true;
            }
        }
        return false;
    };

    if (ev.fxKind == "solar_flare") {
        // High-energy solar wash: +2E bonus to all alive players + 1 HP stress on up to 2 unshielded outer buildings (never kills Core, leaves >=1 HP)
        for (auto& p : players) {
            if (!p.alive) continue;
            p.energy += 2;
            p.stats.energyHarvested += 2;
        }
        if (!isTreatyActive()) {
            std::vector<int> candidates;
            for (const auto& e : entities) {
                if (!e.alive || e.type == UnitType::CommandCore || e.type == UnitType::Scout || e.type == UnitType::Flare) continue;
                if (e.hp <= 1 || isUnderActiveShield(e)) continue;
                candidates.push_back(e.id);
            }
            int hits = std::min(2, static_cast<int>(candidates.size()));
            for (int k = 0; k < hits; ++k) {
                int pick = rng.rangeInt(0, static_cast<int>(candidates.size()) - 1);
                int eid = candidates[static_cast<size_t>(pick)];
                candidates.erase(candidates.begin() + pick);
                if (Entity* target = findEntityMut(eid)) {
                    target->hp = std::max(1, target->hp - 1);
                    target->hitFlash = 1.0f;
                    Vec3 sp{target->pos.x, target->y + 0.8f, target->pos.y};
                    weather.strikePoints.push_back(sp);
                    explosions.push_back({sp, 2.8f, 0.0f, 0.70f, {1.0f, 0.86f, 0.34f}});
                    spawnParticles(sp, {1.0f, 0.88f, 0.42f}, 18, 6.5f);
                }
            }
        }
        while (weather.strikePoints.size() < 2) {
            float sx = rng.range(0.0f, ws);
            float sz = rng.range(0.0f, ws);
            weather.strikePoints.push_back({sx, terrain.liquidSurfaceAt(sx, sz) + 1.0f, sz});
        }
    } else if (ev.fxKind == "meteor_shower") {
        // 3-5 natural meteor/volcanic impacts carving small craters (safe radius around Cores)
        int count = 3 + rng.rangeInt(0, 2);
        for (int k = 0; k < count; ++k) {
            Vec2 spot{rng.range(0.0f, ws), rng.range(0.0f, ws)};
            for (int tries = 0; tries < 18; ++tries) {
                if (!isNearAnyCore(spot, 12.0f)) break;
                spot = {rng.range(0.0f, ws), rng.range(0.0f, ws)};
            }
            float sy = terrain.liquidSurfaceAt(spot.x, spot.y);
            if (!terrain.isUnderwater(spot.x, spot.y)) {
                terrain.deformCrater(spot.x, spot.y, 2.2f, 0.55f);
                sy = terrain.heightAt(spot.x, spot.y);
            }
            Vec3 sp{spot.x, sy + 0.35f, spot.y};
            weather.strikePoints.push_back(sp);
            explosions.push_back({sp, 3.0f, 0.0f, 0.85f, {1.0f, 0.44f, 0.16f}});
            spawnParticles(sp, {1.0f, 0.56f, 0.22f}, 24, 8.8f);
            if (!isTreatyActive()) {
                applyBlastDamage(-1, spot, 2.2f, 2, false, false);
            }
        }
    } else if (ev.fxKind == "storm_squall") {
        // Sharp wind surge + direction shift for the generation
        float ang = rng.range(0.0f, TAU);
        float mag = rng.range(5.8f, 8.8f);
        solarWind = {std::cos(ang) * mag, std::sin(ang) * mag};
        for (int k = 0; k < 3; ++k) {
            float sx = rng.range(0.0f, ws);
            float sz = rng.range(0.0f, ws);
            weather.strikePoints.push_back({sx, terrain.liquidSurfaceAt(sx, sz) + 1.5f, sz});
        }
    } else if (ev.fxKind == "lightning_storm") {
        // 2-3 high-voltage sky-to-ground strikes on high-elevation structures/ridges (1-2 dmg, never instant Core kill)
        int count = 2 + rng.rangeInt(0, 1);
        std::vector<int> usedIds;
        for (int k = 0; k < count; ++k) {
            Entity* target = nullptr;
            float bestY = -1e9f;
            for (auto& e : entities) {
                if (!e.alive || e.type == UnitType::Scout || e.type == UnitType::Flare) continue;
                if (std::find(usedIds.begin(), usedIds.end(), e.id) != usedIds.end()) continue;
                float score = e.y + rng.range(0.0f, 1.8f) + ((e.type == UnitType::CommandCore) ? -3.0f : 0.0f);
                if (score > bestY) { bestY = score; target = &e; }
            }
            Vec3 sp{};
            if (target && rng.nextFloat() < 0.75f) {
                usedIds.push_back(target->id);
                sp = {target->pos.x, target->y + 0.65f, target->pos.y};
                if (!isTreatyActive()) {
                    int dmg = (target->type == UnitType::CommandCore) ? 1 : (1 + rng.rangeInt(0, 1));
                    int finalDmg = checkShieldMitigation(target->ownerId, target->pos, dmg);
                    if (finalDmg > 0) {
                        if (target->type == UnitType::CommandCore) {
                            target->hp = std::max(1, target->hp - finalDmg);
                        } else {
                            target->hp -= finalDmg;
                        }
                        target->hitFlash = 1.0f;
                        if (target->hp <= 0) {
                            target->alive = false;
                            int own = target->ownerId;
                            if (target->type == UnitType::Hub || target->type == UnitType::Collector) {
                                triggerHubExplosion(*target, -1);
                            }
                            recomputeTetherConnectivity(own, -1);
                        }
                    }
                }
            } else {
                float sx = rng.range(0.0f, ws);
                float sz = rng.range(0.0f, ws);
                sp = {sx, terrain.liquidSurfaceAt(sx, sz) + 0.4f, sz};
            }
            weather.strikePoints.push_back(sp);
            beams.push_back({{sp.x, sp.y + 18.0f, sp.z}, sp, 0.0f, 0.65f, {0.72f, 0.90f, 1.0f}});
            explosions.push_back({sp, 2.8f, 0.0f, 0.65f, {0.65f, 0.88f, 1.0f}});
            spawnParticles(sp, {0.76f, 0.94f, 1.0f}, 20, 8.0f);
        }
    } else if (ev.fxKind == "seismic_quake") {
        // Crustal tremor: 1 structural stress damage to up to 2 random non-core structures (hp > 1) + subtle ground ripples
        if (!isTreatyActive()) {
            std::vector<int> candidates;
            for (const auto& e : entities) {
                if (!e.alive || e.type == UnitType::CommandCore || e.type == UnitType::Scout || e.type == UnitType::Flare) continue;
                if (e.hp <= 1) continue;
                candidates.push_back(e.id);
            }
            int hits = std::min(2, static_cast<int>(candidates.size()));
            for (int k = 0; k < hits; ++k) {
                int pick = rng.rangeInt(0, static_cast<int>(candidates.size()) - 1);
                int eid = candidates[static_cast<size_t>(pick)];
                candidates.erase(candidates.begin() + pick);
                if (Entity* target = findEntityMut(eid)) {
                    target->hp = std::max(1, target->hp - 1);
                    target->hitFlash = 0.9f;
                    terrain.deformCrater(target->pos.x, target->pos.y, 2.6f, 0.18f);
                    Vec3 sp{target->pos.x, target->y + 0.3f, target->pos.y};
                    weather.strikePoints.push_back(sp);
                    explosions.push_back({sp, 3.2f, 0.0f, 0.75f, {0.88f, 0.74f, 0.48f}});
                    spawnParticles(sp, {0.84f, 0.72f, 0.50f}, 18, 6.2f);
                }
            }
        }
        while (weather.strikePoints.size() < 3) {
            float sx = rng.range(0.0f, ws);
            float sz = rng.range(0.0f, ws);
            if (!terrain.isUnderwater(sx, sz)) terrain.deformCrater(sx, sz, 2.4f, 0.16f);
            weather.strikePoints.push_back({sx, terrain.liquidSurfaceAt(sx, sz) + 0.25f, sz});
        }
    } else if (ev.fxKind == "cryo_geyser") {
        // Erupts luminous plumes at 2-3 energy vents/pools: +2E bonus to owners with nearby collectors (or all players if none built yet) + 1 dmg near vent
        std::vector<Vec2> eruptSites;
        if (!terrain.vents.empty()) {
            std::vector<int> vIdx(terrain.vents.size());
            for (size_t i = 0; i < vIdx.size(); ++i) vIdx[i] = static_cast<int>(i);
            int count = std::min(3, std::max(2, static_cast<int>(vIdx.size())));
            count = std::min(count, static_cast<int>(vIdx.size()));
            for (int k = 0; k < count; ++k) {
                int pick = rng.rangeInt(0, static_cast<int>(vIdx.size()) - 1);
                eruptSites.push_back(terrain.vents[static_cast<size_t>(vIdx[static_cast<size_t>(pick)])].pos);
                vIdx.erase(vIdx.begin() + pick);
            }
        } else {
            for (int k = 0; k < 2; ++k) eruptSites.push_back({rng.range(0.0f, ws), rng.range(0.0f, ws)});
        }
        std::unordered_set<int> bonusPlayers;
        for (const auto& site : eruptSites) {
            Vec3 sp{site.x, terrain.liquidSurfaceAt(site.x, site.y) + 0.35f, site.y};
            weather.strikePoints.push_back(sp);
            explosions.push_back({sp, 3.4f, 0.0f, 0.90f, {0.42f, 0.92f, 1.0f}});
            spawnParticles(sp, {0.50f, 0.94f, 1.0f}, 24, 9.0f);
            for (auto& e : entities) {
                if (!e.alive || e.type == UnitType::Scout || e.type == UnitType::Flare) continue;
                float d = wrapDist2D(e.pos, site, ws);
                if (e.type == UnitType::Collector && d <= 6.0f) {
                    bonusPlayers.insert(e.ownerId);
                } else if (!isTreatyActive() && e.type != UnitType::Collector && e.type != UnitType::CommandCore && d <= 3.0f) {
                    e.hp = std::max(1, e.hp - 1);
                    e.hitFlash = 0.85f;
                }
            }
        }
        if (bonusPlayers.empty()) {
            for (auto& p : players) {
                if (p.alive) { p.energy += 2; p.stats.energyHarvested += 2; }
            }
        } else {
            for (int pid : bonusPlayers) {
                if (pid >= 0 && pid < static_cast<int>(players.size()) && players[pid].alive) {
                    players[pid].energy += 2;
                    players[pid].stats.energyHarvested += 2;
                }
            }
        }
    }

    lastEventNotice = "CATACLYSM // " + weather.name;
    terrain.waterDirty = true;
}

void GameState::beginNewRound() {
    // 1. End-of-generation Crawler march before next generation starts!
    stepCrawlers();
    checkVictory();
    if (phase == Phase::GameOver) return;

    ++roundNumber;
    updateWind();

    // Weather events removed for rework.
    weather = WeatherState{};

    // Rotate generation lead player cleanly to next alive commander
    int nPlayers = static_cast<int>(players.size());
    if (nPlayers > 0) {
        for (int step = 1; step <= nPlayers; ++step) {
            int cand = (generationLeadPlayer + step) % nPlayers;
            if (players[cand].alive) { generationLeadPlayer = cand; break; }
        }
    }

    // Expire 2-gen Orbital Flare Zones (shared illumination)
    for (auto& fz : flareZones) fz.lifeTurns -= 1;
    flareZones.erase(std::remove_if(flareZones.begin(), flareZones.end(),
        [](const FlareZone& fz) { return fz.lifeTurns <= 0; }), flareZones.end());

    // Virus rework: spread 1 hop to untouched connected neighbors (max 1 dmg once, 1 turn disable) & remove from previous building!
    std::vector<int> spreadTargets;
    std::vector<int> clearVirusIds;
    for (const auto& e : entities) {
        if (!e.alive || e.virusTurns <= 0) continue;
        clearVirusIds.push_back(e.id);
        if (e.parentId > 0) {
            if (const Entity* par = findEntity(e.parentId)) {
                if (par->alive && !par->virusDamaged && par->virusTurns == 0) spreadTargets.push_back(par->id);
            }
        }
        for (const auto& ch : entities) {
            if (ch.alive && ch.parentId == e.id && !ch.virusDamaged && ch.virusTurns == 0) {
                spreadTargets.push_back(ch.id);
            }
        }
    }
    for (int cid : clearVirusIds) {
        if (auto* c = findEntityMut(cid)) c->virusTurns = 0;
    }
    std::unordered_set<int> infectedNow;
    std::vector<int> virusDeadIds;
    std::unordered_set<int> virusAffectedOwners;
    for (int tid : spreadTargets) {
        if (infectedNow.count(tid)) continue;
        infectedNow.insert(tid);
        if (auto* t = findEntityMut(tid)) {
            if (!t->alive || t->virusDamaged) continue;
            t->virusTurns = 1;
            t->virusDamaged = true;
            t->hitFlash = 0.85f;
            if (!isTreatyActive()) {
                t->hp -= 1;
                if (t->hp <= 0) {
                    t->alive = false;
                    virusDeadIds.push_back(t->id);
                }
            }
        }
    }
    processEntityDestructions(virusDeadIds, -1, virusAffectedOwners);

    if (!infectedNow.empty()) {
        pendingAudio.push_back({"virus_spread", "", -1});
    }

    // Process Siphon Leeches (steal up to 2E/gen from victim's bank, strictly conserving energy)
    for (auto& e : entities) {
        if (!e.alive || e.leechTurns <= 0) continue;
        e.leechTurns -= 1;
        int thief = e.leechOwner;
        if (e.leechTurns <= 0) e.leechOwner = -1;
        if (thief >= 0 && thief < nPlayers && players[thief].alive) {
            int drained = std::min(2, players[e.ownerId].energy);
            players[e.ownerId].energy -= drained;
            players[thief].energy += drained;
            players[thief].stats.energyHarvested += drained;
        }
    }

    // Process Repair Drone Bays (+1 HP to one damaged friendly structure within 10u)
    for (const auto& bay : entities) {
        if (!bay.alive || bay.type != UnitType::DroneBay || bay.empTurns > 0 || bay.virusTurns > 0) continue;
        Entity* bestHeal = nullptr;
        float bestD = 10.0f;
        for (auto& ally : entities) {
            if (!ally.alive || ally.ownerId != bay.ownerId || ally.id == bay.id) continue;
            if (ally.type == UnitType::Flare || ally.hp >= ally.maxHp) continue;
            float d = wrapDist2D(bay.pos, ally.pos, terrain.worldSize);
            if (d <= bestD) { bestD = d; bestHeal = &ally; }
        }
        if (bestHeal) {
            bestHeal->hp = std::min(bestHeal->maxHp, bestHeal->hp + 1);
            bestHeal->hitFlash = 0.55f;
            beams.push_back({{bay.pos.x, bay.y + 0.7f, bay.pos.y}, {bestHeal->pos.x, bestHeal->y + 0.7f, bestHeal->pos.y}, 0.0f, 0.45f, {0.28f, 0.96f, 0.55f}});
        } else if (config.destructibleShieldPylons) {
            Entity* bestSh = nullptr;
            int bestK = -1;
            float bestPD = 10.0f;
            Vec2 bestPyXZ{};
            for (auto& ally : entities) {
                if (!ally.alive || ally.ownerId != bay.ownerId || ally.type != UnitType::Shield || ally.pylonCount <= 0) continue;
                for (int k = 0; k < ally.pylonCount; ++k) {
                    if (ally.pylonKnockedOut[k] == 0) continue;
                    const Vec2 pyXZ = shieldPylonWorldXZ(ally, k, terrain.worldSize);
                    const float d = wrapDist2D(bay.pos, pyXZ, terrain.worldSize);
                    if (d <= bestPD) { bestPD = d; bestSh = &ally; bestK = k; bestPyXZ = pyXZ; }
                }
            }
            if (bestSh && bestK >= 0) {
                bestSh->pylonKnockedOut[bestK] = 0;
                bestSh->domeHitFlash = 0.65f;
                beams.push_back({{bay.pos.x, bay.y + 0.7f, bay.pos.y},
                                 {bestPyXZ.x, terrain.heightAt(bestPyXZ.x, bestPyXZ.y) + 0.7f, bestPyXZ.y},
                                 0.0f, 0.45f, {0.28f, 0.96f, 0.55f}});
            }
        }
    }

    for (auto& p : players) {
        if (!p.alive) continue;
        p.passedRound = false;
        int income = p.pendingReclaim + 7; // Guaranteed base +7E per generation regardless of Core EMP/Virus
        p.pendingReclaim = 0;

        for (auto& e : entities) {
            if (!e.alive || e.ownerId != p.id) continue;
            e.interceptBudget = 2;
            bool disabled = (e.empTurns > 0 || e.virusTurns > 0);
            if (e.empTurns > 0) e.empTurns -= 1;
            if (e.type == UnitType::Shield && e.pylonCount > 0) {
                for (int k = 0; k < e.pylonCount; ++k) {
                    if (e.pylonEmpTurns[k] > 0) e.pylonEmpTurns[k] -= 1;
                }
            }
            if (disabled) continue;
            if (e.type == UnitType::Collector) income += (e.linkedVentIdx >= 0) ? 3 : 1;
            else if (e.type == UnitType::Capacitor) e.storedEnergy += 1;
            else if (config.shieldPanelDestruction && e.type == UnitType::Shield) {
                const auto prevHp = e.panelHp;
                const bool checkPy = config.destructibleShieldPylons || hasAnyOfflinePylon(e);
                for (int pi = 0; pi < SHIELD_PANEL_COUNT; ++pi) {
                    if (!isShieldPanelPoweredByPylons(e, pi, checkPy)) continue;
                    if (e.panelHp[pi] < SHIELD_PANEL_MAX_HP) {
                        if (e.panelRegenTurns[pi] > 0) {
                            e.panelRegenTurns[pi] -= 1;
                        }
                        if (e.panelRegenTurns[pi] == 0) {
                            bool hasIntactNeighbor = false;
                            for (int k = 0; k < 3; ++k) {
                                const int nb = SHIELD_DOME_PANELS[pi].neighbors[k];
                                if (nb >= 0 && nb < SHIELD_PANEL_COUNT && prevHp[nb] > 0 &&
                                    isShieldPanelPoweredByPylons(e, nb, checkPy)) {
                                    hasIntactNeighbor = true;
                                    break;
                                }
                            }
                            if (hasIntactNeighbor) {
                                e.panelHp[pi] = static_cast<uint8_t>(SHIELD_PANEL_MAX_HP);
                            }
                        }
                    }
                }
            }
        }
        // Unlimited Energy: no 35E ceiling!
        p.energy += income;
        p.stats.energyHarvested += income;
    }

    for (auto& p : players) {
        if (p.alive) recomputeTetherConnectivity(p.id, -1);
    }
    recomputeAllFog();
    checkVictory();
}

void GameState::beginPlayerTurn(int playerId) {
    currentTurnPlayer = playerId;
    // Exact Anti-Air cooldown: ticks down strictly on the triggering attacker's turns (1st turn = still off, 2nd turn = back online!)
    for (auto& e : entities) {
        if (e.alive && e.type == UnitType::Flak && e.aaCooldownCycles > 0 &&
            (e.aaTriggeredBy == playerId || e.aaTriggeredBy < 0)) {
            e.aaCooldownCycles -= 1;
            if (e.aaCooldownCycles == 0) e.aaTriggeredBy = -1;
        }
    }
    recomputeAllFog();
    checkVictory();
    if (phase != Phase::GameOver) {
        phase = Phase::PlayerAim;
        turnClock = config.turnTimeSec > 0 ? static_cast<float>(config.turnTimeSec) : 9999.0f;
        if (players[playerId].cfg.kind == PlayerKind::Human) {
            pendingAudio.push_back({"bridge_turn", "", playerId});
        } else {
            pendingAudio.push_back({"bridge_enemy", "", playerId});
        }
    }
}

void GameState::advanceNextTurn() {
    checkVictory();
    if (phase == Phase::GameOver) return;

    int n = static_cast<int>(players.size());
    for (int step = 0; step < n; ++step) {
        int next = (currentTurnPlayer + 1 + step) % n;
        if (players[next].alive && !players[next].passedRound && players[next].energy >= 1) {
            beginPlayerTurn(next);
            return;
        }
    }

    // All surviving players passed or hit 0E -> start fresh Generation (rotating first-mover!) + refill energy!
    beginNewRound();
    if (phase == Phase::GameOver) return;
    auto order = generationTurnOrder();
    if (!order.empty()) {
        beginPlayerTurn(order.front());
    }
}

void GameState::checkVictory() {
    std::unordered_set<int> aliveTeams;
    int lastAlivePlayer = -1;
    int lastAliveTeam = -1;
    for (const auto& p : players) {
        if (p.alive) {
            aliveTeams.insert(p.cfg.team);
            lastAlivePlayer = p.id;
            lastAliveTeam = p.cfg.team;
        }
    }
    if (aliveTeams.size() <= 1 && !players.empty()) {
        phase = Phase::GameOver;
        winnerTeam = lastAliveTeam;
        winnerId = lastAlivePlayer;
        int human = firstHumanId();
        bool humanWon = players[human].alive && players[human].cfg.team == winnerTeam;
        pendingAudio.push_back({humanWon ? "bridge_victory" : "bridge_defeat", "", winnerId});
    }
}

float GameState::visibilityAt(int viewerPlayerId, Vec2 worldPos) const {
    if (!config.fogEnabled) return 1.0f;
    if (viewerPlayerId < 0 || viewerPlayerId >= static_cast<int>(players.size())) return 1.0f;
    const auto& fog = players[viewerPlayerId].fog;
    if (fog.empty()) return 1.0f;
    float gx = wrapCoord(worldPos.x, terrain.worldSize) / terrain.cellSize();
    float gz = wrapCoord(worldPos.y, terrain.worldSize) / terrain.cellSize();
    int ix = clampi(static_cast<int>(gx), 0, Terrain::GRID - 1);
    int iz = clampi(static_cast<int>(gz), 0, Terrain::GRID - 1);
    return fog[iz * Terrain::GRID + ix];
}

uint64_t GameState::computeStaticFogSignature() const {
    uint64_t h = 14695981039346656037ULL;
    auto mix = [&](uint64_t v) {
        h ^= v;
        h *= 1099511628211ULL;
    };
    mix(static_cast<uint64_t>(players.size()));
    mix(static_cast<uint64_t>(entities.size()));
    mix(static_cast<uint64_t>(flareZones.size()));
    for (const auto& e : entities) {
        if (!e.alive) continue;
        mix(static_cast<uint64_t>(e.id));
        mix(static_cast<uint64_t>(e.type));
        mix(static_cast<uint64_t>(e.ownerId));
        int team = (e.ownerId >= 0 && e.ownerId < static_cast<int>(players.size())) ? players[e.ownerId].cfg.team : -1;
        mix(static_cast<uint64_t>(team));
        uint32_t xb = 0, yb = 0;
        std::memcpy(&xb, &e.pos.x, sizeof(xb));
        std::memcpy(&yb, &e.pos.y, sizeof(yb));
        mix(xb);
        mix(yb);
    }
    for (const auto& fz : flareZones) {
        uint32_t xb = 0, yb = 0, rb = 0;
        std::memcpy(&xb, &fz.pos.x, sizeof(xb));
        std::memcpy(&yb, &fz.pos.y, sizeof(yb));
        std::memcpy(&rb, &fz.radius, sizeof(rb));
        mix(xb);
        mix(yb);
        mix(rb);
    }
    return h;
}

static inline void stampFogCircle(float* grid, float worldSize, float cs, Vec2 center, float vr) {
    if (vr <= 0.5f) return;
    const float vrSq = vr * vr;
    const float inner = vr * 0.74f;
    const float innerSq = inner * inner;
    int rCells = static_cast<int>(std::ceil(vr / cs));
    if (rCells > Terrain::GRID / 2) rCells = Terrain::GRID / 2;
    int baseX = static_cast<int>(center.x / cs);
    int baseZ = static_cast<int>(center.y / cs);
    for (int dzIdx = -rCells; dzIdx <= rCells; ++dzIdx) {
        int iz = (baseZ + dzIdx) & (Terrain::GRID - 1);
        float wz = (static_cast<float>(iz) + 0.5f) * cs;
        float dz = wrapDelta(center.y, wz, worldSize);
        float dz2 = dz * dz;
        if (dz2 > vrSq) continue;
        float* rowPtr = grid + iz * Terrain::GRID;
        for (int dxIdx = -rCells; dxIdx <= rCells; ++dxIdx) {
            int ix = (baseX + dxIdx) & (Terrain::GRID - 1);
            float& cell = rowPtr[ix];
            if (cell >= 1.0f) continue;
            float wx = (static_cast<float>(ix) + 0.5f) * cs;
            float dx = wrapDelta(center.x, wx, worldSize);
            float d2 = dx * dx + dz2;
            if (d2 > vrSq) continue;
            if (d2 <= innerSq) {
                cell = 1.0f;
            } else {
                float d = std::sqrt(d2);
                float val = smoothstep(vr, inner, d);
                if (val > cell) cell = val;
            }
        }
    }
}

void GameState::ensureStaticTeamFogCache() const {
    uint64_t sig = computeStaticFogSignature();
    if (staticFogCacheValid_ && sig == cachedStaticFogSig_) return;

    teamFogSlotCount_ = 0;
    const float cs = terrain.cellSize();
    const float ws = terrain.worldSize;

    auto findOrAddSlot = [&](int team) -> int {
        for (int s = 0; s < teamFogSlotCount_; ++s) {
            if (teamFogSlots_[static_cast<size_t>(s)].teamId == team) return s;
        }
        if (teamFogSlotCount_ >= 8) return -1;
        int s = teamFogSlotCount_++;
        auto& slot = teamFogSlots_[static_cast<size_t>(s)];
        slot.teamId = team;
        slot.staticFog.fill(0.0f);
        slot.hasDynBox = false;
        slot.dynFull = false;
        return s;
    };

    for (const auto& p : players) {
        findOrAddSlot(p.cfg.team);
    }
    for (const auto& e : entities) {
        if (!e.alive || e.ownerId < 0 || e.ownerId >= static_cast<int>(players.size())) continue;
        int s = findOrAddSlot(players[static_cast<size_t>(e.ownerId)].cfg.team);
        if (s < 0) continue;
        stampFogCircle(teamFogSlots_[static_cast<size_t>(s)].staticFog.data(), ws, cs,
                       e.pos, GameData::instance().unit(e.type).visionRadius);
    }
    // Active Flare Zones are static once placed and illuminate all teams!
    if (!flareZones.empty()) {
        for (int s = 0; s < teamFogSlotCount_; ++s) {
            float* dst = teamFogSlots_[static_cast<size_t>(s)].staticFog.data();
            for (const auto& fz : flareZones) {
                stampFogCircle(dst, ws, cs, fz.pos, fz.radius);
            }
        }
    }

    cachedStaticFogSig_ = sig;
    staticFogCacheValid_ = true;
    ++staticFogEpoch_;
}

void GameState::recomputeFog(int playerId) {
    if (playerId < 0 || playerId >= static_cast<int>(players.size())) return;
    auto& fog = players[static_cast<size_t>(playerId)].fog;
    if (!config.fogEnabled) {
        fog.assign(Terrain::GRID * Terrain::GRID, 1.0f);
        return;
    }

    ensureStaticTeamFogCache();
    int viewerTeam = players[static_cast<size_t>(playerId)].cfg.team;
    int slotIdx = -1;
    for (int s = 0; s < teamFogSlotCount_; ++s) {
        if (teamFogSlots_[static_cast<size_t>(s)].teamId == viewerTeam) {
            slotIdx = s;
            break;
        }
    }
    fog.resize(Terrain::GRID * Terrain::GRID);
    if (slotIdx >= 0) {
        std::memcpy(fog.data(), teamFogSlots_[static_cast<size_t>(slotIdx)].staticFog.data(),
                    Terrain::GRID * Terrain::GRID * sizeof(float));
    } else {
        std::fill(fog.begin(), fog.end(), 0.0f);
    }

    const float cs = terrain.cellSize();
    const float ws = terrain.worldSize;
    for (const auto& p : projectiles) {
        if (!p.alive || players[static_cast<size_t>(p.ownerId)].cfg.team != viewerTeam) continue;
        float alt = std::max(0.0f, p.pos.y - terrain.heightAt(p.pos.x, p.pos.z));
        float vr = clampf(4.5f + alt * 0.95f, 4.5f, 16.0f) * p.visionMult;
        Vec2 p2{wrapCoord(p.pos.x, ws), wrapCoord(p.pos.z, ws)};
        stampFogCircle(fog.data(), ws, cs, p2, vr);
    }
    if (playerId < 8) playerFogEpoch_[static_cast<size_t>(playerId)] = 0;
}

void GameState::recomputeAllFog() {
    if (!config.fogEnabled) {
        for (auto& p : players) {
            if (p.fog.size() != Terrain::GRID * Terrain::GRID || p.fog[0] != 1.0f) {
                p.fog.assign(Terrain::GRID * Terrain::GRID, 1.0f);
            }
        }
        return;
    }

    ensureStaticTeamFogCache();
    const float cs = terrain.cellSize();
    const float ws = terrain.worldSize;

    // Identify which team slots currently have alive projectiles
    uint8_t projTeamMask = 0;
    for (const auto& p : projectiles) {
        if (!p.alive || p.ownerId < 0 || p.ownerId >= static_cast<int>(players.size())) continue;
        int team = players[static_cast<size_t>(p.ownerId)].cfg.team;
        for (int s = 0; s < teamFogSlotCount_; ++s) {
            if (teamFogSlots_[static_cast<size_t>(s)].teamId == team) {
                projTeamMask |= static_cast<uint8_t>(1u << s);
                break;
            }
        }
    }

    for (int s = 0; s < teamFogSlotCount_; ++s) {
        auto& slot = teamFogSlots_[static_cast<size_t>(s)];
        // Collect players on this team
        int repPid = -1;
        bool anyStaticStale = false;
        for (size_t i = 0; i < players.size(); ++i) {
            if (players[i].cfg.team != slot.teamId) continue;
            if (repPid < 0) repPid = static_cast<int>(i);
            if (players[i].fog.size() != Terrain::GRID * Terrain::GRID ||
                (i < 8 && playerFogEpoch_[i] != staticFogEpoch_)) {
                anyStaticStale = true;
            }
        }
        if (repPid < 0) continue;

        const bool hasProjs = (projTeamMask & (1u << s)) != 0;
        const bool hadDyn = slot.hasDynBox;

        // Fast path: static fog unchanged AND no projectiles now or on previous tick -> zero work!
        if (!anyStaticStale && !hasProjs && !hadDyn) {
            continue;
        }

        auto& repFog = players[static_cast<size_t>(repPid)].fog;
        const bool repStale = (repFog.size() != Terrain::GRID * Terrain::GRID) ||
                              (repPid < 8 && playerFogEpoch_[static_cast<size_t>(repPid)] != staticFogEpoch_);

        if (repStale) {
            repFog.resize(Terrain::GRID * Terrain::GRID);
            std::memcpy(repFog.data(), slot.staticFog.data(), Terrain::GRID * Terrain::GRID * sizeof(float));
            slot.hasDynBox = false;
            slot.dynFull = false;
        } else if (hadDyn) {
            // Restore ONLY the cells touched by previous tick's projectile vision
            if (slot.dynFull) {
                std::memcpy(repFog.data(), slot.staticFog.data(), Terrain::GRID * Terrain::GRID * sizeof(float));
            } else {
                for (int dz = 0; dz < slot.dynSpanZ; ++dz) {
                    int iz = (slot.dynBaseZ + dz) & (Terrain::GRID - 1);
                    int row = iz * Terrain::GRID;
                    for (int dx = 0; dx < slot.dynSpanX; ++dx) {
                        int ix = (slot.dynBaseX + dx) & (Terrain::GRID - 1);
                        repFog[static_cast<size_t>(row + ix)] = slot.staticFog[static_cast<size_t>(row + ix)];
                    }
                }
            }
            slot.hasDynBox = false;
            slot.dynFull = false;
        }

        if (hasProjs) {
            int projCount = 0;
            int minX = 0, maxX = 0, minZ = 0, maxZ = 0;
            bool fullBox = false;
            for (const auto& p : projectiles) {
                if (!p.alive || players[static_cast<size_t>(p.ownerId)].cfg.team != slot.teamId) continue;
                float alt = std::max(0.0f, p.pos.y - terrain.heightAt(p.pos.x, p.pos.z));
                float vr = clampf(4.5f + alt * 0.95f, 4.5f, 16.0f) * p.visionMult;
                Vec2 p2{wrapCoord(p.pos.x, ws), wrapCoord(p.pos.z, ws)};
                stampFogCircle(repFog.data(), ws, cs, p2, vr);

                int rCells = static_cast<int>(std::ceil(vr / cs));
                if (rCells * 2 + 1 >= Terrain::GRID) {
                    fullBox = true;
                } else if (!fullBox) {
                    int bx = static_cast<int>(p2.x / cs);
                    int bz = static_cast<int>(p2.y / cs);
                    if (projCount == 0) {
                        minX = bx - rCells; maxX = bx + rCells;
                        minZ = bz - rCells; maxZ = bz + rCells;
                    } else {
                        // Multiple projectiles on same team: fall back to full restore on next tick
                        fullBox = true;
                    }
                }
                ++projCount;
            }
            slot.hasDynBox = true;
            slot.dynFull = fullBox;
            if (!fullBox) {
                slot.dynBaseX = minX & (Terrain::GRID - 1);
                slot.dynBaseZ = minZ & (Terrain::GRID - 1);
                slot.dynSpanX = std::min(Terrain::GRID, maxX - minX + 1);
                slot.dynSpanZ = std::min(Terrain::GRID, maxZ - minZ + 1);
            }
        }

        if (repPid < 8) playerFogEpoch_[static_cast<size_t>(repPid)] = staticFogEpoch_;

        // Sync teammates sharing this team slot
        for (size_t i = static_cast<size_t>(repPid) + 1; i < players.size(); ++i) {
            if (players[i].cfg.team != slot.teamId) continue;
            players[i].fog = repFog;
            if (i < 8) playerFogEpoch_[i] = staticFogEpoch_;
        }
    }
}

void GameState::spawnParticles(Vec3 /*pos*/, Vec3 /*color*/, int /*count*/, float /*speed*/) {
    // Godot VfxManager renders all explosion/impact particle effects directly from explosions/beams;
    // keep C++ particle vector unused so zero CPU is wasted simulating unrendered particles.
}

bool ReplayLog::save(const std::string& path) const {
    JsonVal root = JsonVal::makeObj();
    root.obj["seed"] = JsonVal::makeNum(config.seed);
    root.obj["biome"] = JsonVal::makeNum(config.biomeId);
    root.obj["mapType"] = JsonVal::makeNum(config.mapType);
    root.obj["worldSize"] = JsonVal::makeNum(config.worldSize);
    root.obj["windMode"] = JsonVal::makeNum(config.windMode);
    root.obj["treatyRounds"] = JsonVal::makeNum(config.treatyRounds);
    root.obj["fog"] = JsonVal::makeBool(config.fogEnabled);
    JsonVal cmds = JsonVal::makeArr();
    for (const auto& c : commands) {
        JsonVal o = JsonVal::makeObj();
        o.obj["seq"] = JsonVal::makeNum(c.seq);
        o.obj["p"] = JsonVal::makeNum(c.playerId);
        o.obj["k"] = JsonVal::makeNum(static_cast<int>(c.kind));
        o.obj["l"] = JsonVal::makeNum(c.launcherId);
        o.obj["u"] = JsonVal::makeNum(c.unitTypeIdx);
        o.obj["a"] = JsonVal::makeNum(c.aimAngleRad);
        o.obj["pw"] = JsonVal::makeNum(c.power01);
        cmds.arr.push_back(std::move(o));
    }
    root.obj["cmds"] = std::move(cmds);
    return JsonParser::saveFile(path, root);
}

bool ReplayLog::load(const std::string& path) {
    JsonVal root;
    if (!JsonParser::loadFile(path, root)) return false;
    config.seed = static_cast<uint32_t>(root.getNum("seed", 40812));
    config.biomeId = root.getInt("biome", 0);
    config.mapType = clampi(root.getInt("mapType", 0), 0, 4);
    config.worldSize = static_cast<float>(root.getNum("worldSize", 96.0));
    config.windMode = root.getInt("windMode", 1);
    config.treatyRounds = root.getInt("treatyRounds", 0);
    config.fogEnabled = root.getBool("fog", true);
    commands.clear();
    if (const auto* cmds = root.get("cmds"); cmds && cmds->type == JsonVal::Array) {
        for (const auto& o : cmds->arr) {
            TurnCmd c;
            c.seq = o.getInt("seq", 0);
            c.playerId = o.getInt("p", 0);
            c.kind = static_cast<TurnCmd::Kind>(o.getInt("k", 0));
            c.launcherId = o.getInt("l", -1);
            c.unitTypeIdx = o.getInt("u", 1);
            c.aimAngleRad = static_cast<float>(o.getNum("a", 0.0));
            c.power01 = static_cast<float>(o.getNum("pw", 0.5));
            commands.push_back(c);
        }
    }
    return true;
}

} // namespace ll
