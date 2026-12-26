#pragma once

#include "../core/Math.h"
#include <string>
#include <vector>

namespace ll {

enum class UnitCategory { Core, Infra, Defense, Ordnance };

enum class UnitType : int {
    CommandCore = 0,
    // Tier 1 Energy
    Shell,
    Repair,
    Bridge,
    Spike,
    Reclaim,
    Mine,
    // Tier 3 Energy
    Cluster,
    Flak,
    Tower,
    Emp,
    Scout,
    Crawler,
    // Tier 7 Energy
    Missile,
    Virus,
    Collector,
    Shield,
    Cannon,
    Hub,
    // Round-7 New Units
    Flare,
    Thumper,
    Pylon,
    Capacitor,
    DroneBay,
    BunkerBuster,
    Leech,
    MortarHub,
    RedundancyHub,
    ConnectionLine,
    Count
};

struct UnitDef {
    UnitType type = UnitType::Shell;
    std::string id;
    std::string name;
    std::string shortName;
    UnitCategory category = UnitCategory::Ordnance;
    int cost = 1;
    int maxHp = 1;
    float launchRange = 0.0f;
    float blastRadius = 3.0f;
    int damage = 1;
    int energyIncome = 0;
    float visionRadius = 10.0f;
    float effectRadius = 0.0f;
    float weight = 1.0f;
    bool isLauncher = false;
    bool canBuildStructures = false;
    bool isWeapon = false;
    bool requiresTether = false;
    std::string description;
};

struct FactionDef {
    int id = 0;
    std::string code;
    std::string name;
    std::string commander;
    std::string tagline;
    std::string coreStyle;
    std::string voicePrefix;
    Vec3 trimColor;
};

struct BiomeDef {
    int id = 0;
    std::string name;
    std::string subtitle;
    Vec3 groundLow;
    Vec3 groundHigh;
    Vec3 craterTint;
    Vec3 ventColor;
    Vec3 skyTop;
    Vec3 skyHorizon;
    Vec3 sunColor;
    Vec3 rimColor;
};

struct PlayerColorDef {
    std::string name;
    Vec3 primary;
    Vec3 emissive;
    Vec3 trim;
};

struct WeatherEventDef {
    int id = 0;
    std::string code;
    std::string name;
    std::string subtitle;
    std::string fxKind; // "solar_flare", "meteor_shower", "storm_squall", "lightning_storm", "seismic_quake", "cryo_geyser"
};

class GameData {
public:
    bool load(const std::string& dataDir);
    bool loadFromJson(const std::string& factionsJson, const std::string& unitsJson);
    const UnitDef& unit(UnitType t) const;
    int unitIndex(const std::string& id) const;
    const std::vector<UnitDef>& units() const { return _units; }
    const std::vector<FactionDef>& factions() const { return _factions; }
    const std::vector<BiomeDef>& biomes() const { return _biomes; }
    const std::vector<PlayerColorDef>& colors() const { return _colors; }
    const std::vector<WeatherEventDef>& weatherCatalog() const { return _weatherCatalog; }
    std::vector<WeatherEventDef> weatherPoolForBiome(int biomeId) const;

    static GameData& instance();

private:
    void loadDefaults();
    void initBiomesAndColors();
    void initWeatherCatalog();
    std::vector<UnitDef> _units;
    std::vector<FactionDef> _factions;
    std::vector<BiomeDef> _biomes;
    std::vector<PlayerColorDef> _colors;
    std::vector<WeatherEventDef> _weatherCatalog;
    std::vector<std::vector<int>> _biomeWeatherPools;
};

} // namespace ll
