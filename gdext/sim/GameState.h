#pragma once

#include "GameData.h"
#include "ShieldDomePanels.h"
#include "Terrain.h"
#include "../core/Math.h"
#include <array>
#include <cstdint>
#include <string>
#include <unordered_map>
#include <unordered_set>
#include <vector>

namespace ll {

enum class BotSkill : int { Cadet = 0, Captain = 1, Admiral = 2, Phantom = 3 };

enum class PlayerKind : int { Human = 0, Bot = 1, Remote = 2, Off = 3 };

struct PlayerConfig {
    std::string name = "LIEUTENANT";
    PlayerKind kind = PlayerKind::Human;
    int factionId = 0;
    int colorId = 0;
    int team = 0;
    BotSkill botSkill = BotSkill::Captain;
    int rosterSlot = -1;
    uint64_t steamId = 0;
};

struct MatchConfig {
    uint32_t seed = 40812;
    int biomeId = 0;
    int mapType = 0;       // 0=BASINS, 1=ARCHIPELAGO, 2=CANYON, 3=CALDERA, 4=MESAS
    float worldSize = 144.0f;
    int windMode = 1;      // 0=Calm, 1=Light, 2=Gale
    int turnTimeSec = 60;  // 0=Unlimited, 30, 60
    int treatyRounds = 0;  // 0=Off, or N initial generations with no building/unit damage
    bool fogEnabled = true;
    bool enable5eUnits = false; // Playtest toggle for 5E units (e.g., Capacitor)
    bool geothermalVents = false; // Pregame toggle: generate raised volcanic fumarole vents instead of liquid pools
    bool shieldPanelDestruction = false; // Per-panel destructible geodesic shield domes (3 HP, 3-turn regen)
    bool destructibleShieldPylons = false; // Perimeter shield pylons can be knocked out (smoking until repaired)
    bool enableRedundancyHub = false; // Match config toggle for 10E Redundancy Hub & 1E Connection Line (default OFF)
    std::string customMapPath;
    std::array<PlayerConfig, 8> players;
};

struct PlayerStats {
    int structuresBuilt = 0;
    int energyHarvested = 0;
    int shotsFired = 0;
    int directHits = 0;
    int targetsWrecked = 0;
    int accuracyPct() const { return shotsFired > 0 ? clampi((directHits * 100) / shotsFired, 0, 100) : 0; }
    int totalScore() const {
        return structuresBuilt * 45 + energyHarvested * 15 + directHits * 90 + targetsWrecked * 220;
    }
};

struct PlayerState {
    int id = 0;
    PlayerConfig cfg;
    int energy = 11;       // Classic 11E starting bank
    int pendingReclaim = 0;
    bool passedRound = false;
    bool alive = true;
    int coreEntityId = -1;
    PlayerStats stats;
    std::vector<float> fog;
};

struct Entity {
    int id = 0;
    UnitType type = UnitType::CommandCore;
    int ownerId = 0;
    int parentId = -1;
    Vec2 pos{};
    float y = 0.0f;
    float yaw = 0.0f;
    int hp = 5;
    int maxHp = 5;
    int empTurns = 0;
    int virusTurns = 0;
    bool virusDamaged = false;
    int interceptBudget = 2;
    int aaCooldownCycles = 0;
    int aaTriggeredBy = -1;
    int storedEnergy = 0;
    int lifeTurns = 0;
    int leechTurns = 0;
    int leechOwner = -1;
    float buildAnim = 0.0f;
    float hitFlash = 0.0f;
    bool alive = true;
    bool stealth = false;
    int linkedVentIdx = -1;
    static constexpr int MAX_SHIELD_PYLONS = 8;
    float domeHitFlash = 0.0f;
    int pylonCount = 0;
    std::array<float, MAX_SHIELD_PYLONS> pylonAngles{};
    std::array<uint8_t, MAX_SHIELD_PYLONS> pylonKnockedOut{};
    std::array<uint8_t, MAX_SHIELD_PYLONS> pylonEmpTurns{};
    std::array<uint8_t, SHIELD_PANEL_COUNT> panelHp{};
    std::array<uint8_t, SHIELD_PANEL_COUNT> panelRegenTurns{};
    void initShieldPanels() {
        domeHitFlash = 0.0f;
        pylonKnockedOut.fill(0);
        pylonEmpTurns.fill(0);
        panelHp.fill(static_cast<uint8_t>(SHIELD_PANEL_MAX_HP));
        panelRegenTurns.fill(0);
    }
};

struct Projectile {
    int id = 0;
    UnitType type = UnitType::Shell;
    int ownerId = 0;
    int launcherId = -1;
    Vec3 pos{};
    Vec3 vel{};
    float blastRadius = 4.0f;
    int damage = 3;
    bool alive = true;
    bool splitDone = false;
    bool createsStructure = false;
    bool isClusterPellet = false;
    bool underground = false;
    bool risingUp = false;
    float undergroundTimer = 0.0f;
    int attractedByPylonId = -1;
    float visionMult = 1.0f;
    float age = 0.0f;
    bool flareHovering = false;
    float flareHoverTimer = 0.0f;
    Vec2 targetXZ{};
    bool balloonGliding = false;
    float glideDistLeft = 0.0f;
    bool isAaInterceptor = false;
    int targetProjId = -1;
    float aaCruiseSpeed = 34.0f;
    float aaAscendTimer = 0.0f;
    std::vector<Vec3> trail;
};

struct FlareZone {
    Vec2 pos{};
    float y = 0.0f;
    float radius = 20.0f;
    int ownerId = 0;
    int lifeTurns = 2;
    float age = 0.0f;
};

struct BurningTether {
    Vec2 a{};
    Vec2 b{};
    Vec3 color{1.0f, 0.45f, 0.12f};
    float age = 0.0f;
    float duration = 0.85f;
    bool reverseToHub = false;
    float breakT = 0.5f;
};

struct ExtraTetherLink {
    int fromId = -1; // RedundancyHub entity ID
    int toId = -1;   // Target friendly hub/structure entity ID
    int ownerId = 0;
};

struct AimBlockInfo {
    bool blocked = false;
    bool hasCrossing = false;
    Vec2 blockPoint{};
    int  blockEntityId = -1;
    float blockDist = 0.0f;
    std::string reason;
};

struct FxExplosion {
    Vec3 pos{};
    float radius = 4.0f;
    float age = 0.0f;
    float duration = 0.7f;
    Vec3 color{1.0f, 0.65f, 0.2f};
};

struct FxBeam {
    Vec3 a{};
    Vec3 b{};
    float age = 0.0f;
    float duration = 0.25f;
    Vec3 color{0.3f, 0.9f, 1.0f};
};

struct FxParticle {
    Vec3 pos{};
    Vec3 vel{};
    float age = 0.0f;
    float life = 0.6f;
    float size = 0.22f;
    Vec3 color{1.0f, 0.8f, 0.3f};
};

struct SoundEvent {
    std::string id;
    std::string voiceFallback;
    int ownerId = -1;
};

struct WeatherState {
    bool active = false;
    int id = -1;
    int lastEventId = -1;
    int generation = 0;
    int nextWeatherGen = 4;
    int turnsRemaining = 0;
    std::string code;
    std::string name;
    std::string subtitle;
    std::string fxKind;
    std::vector<Vec3> strikePoints;
};

struct TurnCmd {
    int seq = 0;
    int playerId = 0;
    enum Kind { Launch = 0, EndTurn = 1, RedeemCapacitor = 2 } kind = Launch;
    int launcherId = -1;
    int unitTypeIdx = 1;
    float aimAngleRad = 0.0f;
    float power01 = 0.5f;
};

struct BallisticSimResult {
    std::vector<Vec3> points;
    Vec2 landedXZ{};
    Vec3 landedPos{};
    bool hitSurface = false;
    bool hitWallEarly = false;
};

struct ReplayLog {
    MatchConfig config;
    std::vector<TurnCmd> commands;
    bool save(const std::string& path) const;
    bool load(const std::string& path);
};

class GameState {
public:
    enum class Phase { PlayerAim, ProjectileFlight, ResolveDelay, GameOver };

    static constexpr int STARTING_ENERGY = 11;
    static constexpr int MAX_ENERGY = 35;
    static constexpr float GRAVITY = 14.5f;
    static constexpr float WIND_ACCEL_SCALE = 0.26f;
    static constexpr float BALLOON_ALTITUDE = 6.2f;
    static constexpr float BALLOON_OBJECTIVE_Y = 7.6f;

    float balloonObjectiveYAt(float x, float z) const {
        return std::max(BALLOON_OBJECTIVE_Y, terrain.heightAt(x, z) + 1.85f);
    }

    Terrain terrain;
    MatchConfig config;
    std::vector<PlayerState> players;
    std::vector<Entity> entities;
    std::vector<Projectile> projectiles;
    std::vector<FxExplosion> explosions;
    std::vector<FxBeam> beams;
    std::vector<FxParticle> particles;
    std::vector<FlareZone> flareZones;
    std::vector<BurningTether> burningTethers;
    std::vector<ExtraTetherLink> extraTetherLinks;
    std::vector<SoundEvent> pendingAudio;
    WeatherState weather;
    std::string lastEventNotice;
    ReplayLog replay;

    Phase phase = Phase::PlayerAim;
    int currentTurnPlayer = 0;
    int generationLeadPlayer = 0;
    int roundNumber = 1;
    int winnerId = -1;
    int winnerTeam = -1;
    float turnClock = 60.0f;
    float resolveTimer = 0.0f;
    Vec2 solarWind{0.0f, 0.0f};

    int nextEntityId = 1;
    int nextProjId = 1;
    int nextCmdSeq = 1;
    uint64_t stateVersion = 1;
    bool autoTimeoutEnabled = true;

    void startMatch(const MatchConfig& cfg);
    void step(float dt);

    bool executeCommand(const TurnCmd& cmd);
    void forceEndTurn(int playerId);
    bool setPlayerKind(int playerId, PlayerKind kind);

    int activeHumanCount() const;
    int firstHumanId() const;
    const Entity* findEntity(int id) const;
    Entity* findEntityMut(int id);
    std::vector<int> validLaunchers(int playerId) const;
    bool canLaunchUnit(int playerId, int launcherId, UnitType t, std::string* outErr = nullptr) const;
    bool isSupportedByBridge(Vec2 pos) const;
    bool tetherCrossesWater(Vec2 a, Vec2 b) const;
    bool wouldCordCross(int launcherId, Vec2 destPos, std::string* outReason = nullptr) const;
    AimBlockInfo checkAimBlock(int launcherId, UnitType t, float aimAngleRad) const;

    Vec3 computeLaunchVelocity(int launcherId, float aimAngleRad, float power01, UnitType payloadType = UnitType::Shell) const;
    Vec3 computeLaunchVelocityForEntity(const Entity* e, float aimAngleRad, float power01, UnitType payloadType = UnitType::Shell) const;
    BallisticSimResult simulateBallisticPath(int launcherId, float aimAngleRad, float power01,
                                             UnitType payloadType = UnitType::Shell,
                                             bool recordPoints = true, int maxSteps = 360) const;
    std::vector<Vec3> previewArc(int launcherId, float aimAngleRad, float power01, int steps = 40, UnitType payloadType = UnitType::Shell) const;

    float visibilityAt(int viewerPlayerId, Vec2 worldPos) const;
    void recomputeFog(int playerId);
    void recomputeAllFog();
    void checkVictory();
    bool isTreatyActive() const { return config.treatyRounds > 0 && roundNumber <= config.treatyRounds; }
    std::vector<int> generationTurnOrder() const;
    void triggerWeatherEvent(int slotIdx = -1);

private:
    void beginNewRound();
    void beginPlayerTurn(int playerId);
    void advanceNextTurn();
    void updateWind();
    void spawnImpact(const Projectile& p, Vec3 hitPos);
    void applyBlastDamage(int attackerId, Vec2 center, float radius, int dmg, bool applyEmp, bool applyVirus);
    void handleSpikeImpact(const Projectile& p, Vec3 hitPos);
    void handleUtilityImpact(const Projectile& p, Vec2 center);
    void recomputeTetherConnectivity(int ownerId, int attackerId);
    void triggerHubExplosion(const Entity& hub, int attackerId, std::vector<int>* outKilledIds = nullptr);
    void triggerCoreCollapse(int coreEntityId, int attackerId, std::vector<int>* outKilledIds = nullptr);
    void processEntityDestructions(const std::vector<int>& initialDeadIds, int attackerId, std::unordered_set<int>& affectedOwners);
    void stepProjectiles(float dt);
    void stepCrawlers();
    void checkProximityMines();
    void spawnParticles(Vec3 pos, Vec3 color, int count, float speed);
    int checkShieldMitigation(int victimOwner, Vec2 hitPos, int rawDmg);
    void checkFlakInterception(Projectile& p, std::vector<Projectile>& newlySpawned);
    uint64_t computeStaticFogSignature() const;
    void ensureStaticTeamFogCache() const;
    void syncEntityIdIndex() const;
    const Entity* findAnyEntityById(int id) const;

    struct TeamFogSlot {
        int teamId = -999;
        std::array<float, Terrain::GRID * Terrain::GRID> staticFog{};
        bool hasDynBox = false;
        bool dynFull = false;
        int dynBaseX = 0;
        int dynBaseZ = 0;
        int dynSpanX = 0;
        int dynSpanZ = 0;
    };

    mutable uint64_t cachedStaticFogSig_ = 0;
    mutable uint64_t staticFogEpoch_ = 0;
    mutable bool staticFogCacheValid_ = false;
    mutable std::array<TeamFogSlot, 8> teamFogSlots_{};
    mutable int teamFogSlotCount_ = 0;
    mutable std::array<uint64_t, 8> playerFogEpoch_{};

    // O(1) entity ID lookup & per-type append-only index caches (auto-synced with entities.size())
    mutable std::vector<int> entityIdToIdx_;
    mutable size_t entityIdToIdxCount_ = 0;
    mutable std::vector<size_t> bridgeEntityIdxs_;

    // Reusable scratch containers for zero-alloc recomputeTetherConnectivity
    std::vector<int> tetherHeadChild_;
    std::vector<int> tetherNextSib_;
    std::vector<uint8_t> tetherFlooded_;
    std::vector<uint8_t> tetherConnected_;
    std::vector<int> tetherQueue_;
    std::vector<Vec2> tetherBridges_;

    uint64_t lastEntityTerrainVer_ = 0;
    uint64_t lastTetherWaterVer_ = 0;
};

} // namespace ll
