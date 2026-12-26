#include "GameData.h"
#include "../core/JsonMini.h"

namespace ll {

GameData& GameData::instance() {
    static GameData g;
    return g;
}

static UnitCategory parseCat(const std::string& s) {
    if (s == "CORE") return UnitCategory::Core;
    if (s == "INFRA") return UnitCategory::Infra;
    if (s == "DEFENSE") return UnitCategory::Defense;
    return UnitCategory::Ordnance;
}

void GameData::initBiomesAndColors() {
    // 15 Authentic Solar-System Planetary Worlds, each with its own fixed geological terrain type & palette
    _biomes = {
        {0,  "LUNA",      "Basalt mares & steep crater highlands",             {0.052f, 0.055f, 0.060f}, {0.155f, 0.158f, 0.164f}, {0.020f, 0.022f, 0.026f}, {0.38f, 0.16f, 0.62f}, {0.005f, 0.007f, 0.014f}, {0.016f, 0.020f, 0.034f}, {0.52f, 0.52f, 0.54f}, {0.10f, 0.11f, 0.14f}},
        {1,  "MARS",      "Red iron-oxide canyons & high stratified mesas",  {0.088f, 0.038f, 0.024f}, {0.186f, 0.094f, 0.056f}, {0.032f, 0.016f, 0.012f}, {0.42f, 0.18f, 0.60f}, {0.009f, 0.006f, 0.010f}, {0.034f, 0.018f, 0.016f}, {0.54f, 0.50f, 0.46f}, {0.13f, 0.10f, 0.09f}},
        {2,  "EUROPA",    "Fractured ice archipelago & pressure lineae",     {0.048f, 0.084f, 0.128f}, {0.162f, 0.205f, 0.244f}, {0.052f, 0.030f, 0.028f}, {0.36f, 0.16f, 0.64f}, {0.005f, 0.009f, 0.018f}, {0.016f, 0.028f, 0.048f}, {0.50f, 0.52f, 0.56f}, {0.09f, 0.12f, 0.16f}},
        {3,  "TITAN",     "Hydrocarbon dune archipelagos & methane seas",    {0.068f, 0.048f, 0.032f}, {0.152f, 0.114f, 0.074f}, {0.024f, 0.018f, 0.014f}, {0.40f, 0.16f, 0.62f}, {0.008f, 0.007f, 0.010f}, {0.030f, 0.024f, 0.018f}, {0.53f, 0.49f, 0.44f}, {0.12f, 0.10f, 0.09f}},
        {4,  "TRITON",    "Neptunian cryo-calderas & nitrogen frost peaks",  {0.040f, 0.058f, 0.098f}, {0.132f, 0.156f, 0.198f}, {0.018f, 0.024f, 0.042f}, {0.36f, 0.16f, 0.64f}, {0.005f, 0.008f, 0.018f}, {0.016f, 0.024f, 0.046f}, {0.49f, 0.51f, 0.55f}, {0.09f, 0.11f, 0.15f}},
        {5,  "MIRANDA",   "Giant chevron fault-scarps & stepped ice mesas",  {0.042f, 0.052f, 0.068f}, {0.142f, 0.158f, 0.178f}, {0.016f, 0.020f, 0.028f}, {0.36f, 0.16f, 0.62f}, {0.005f, 0.007f, 0.014f}, {0.016f, 0.022f, 0.034f}, {0.51f, 0.52f, 0.55f}, {0.09f, 0.11f, 0.14f}},
        {6,  "IO",        "Volcanic sulfur calderas & obsidian spire rims",   {0.092f, 0.064f, 0.018f}, {0.205f, 0.168f, 0.042f}, {0.030f, 0.014f, 0.010f}, {0.46f, 0.18f, 0.60f}, {0.010f, 0.007f, 0.008f}, {0.034f, 0.024f, 0.012f}, {0.56f, 0.50f, 0.40f}, {0.14f, 0.11f, 0.07f}},
        {7,  "ENCELADUS", "Bright sapphire glacier rifts & tiger-stripe walls",{0.064f, 0.104f, 0.156f}, {0.198f, 0.228f, 0.256f}, {0.022f, 0.048f, 0.088f}, {0.34f, 0.18f, 0.68f}, {0.004f, 0.009f, 0.022f}, {0.016f, 0.032f, 0.060f}, {0.50f, 0.53f, 0.58f}, {0.10f, 0.14f, 0.20f}},
        {8,  "MERCURY",   "Sun-scorched charcoal basins & lobate scarps",    {0.038f, 0.036f, 0.040f}, {0.118f, 0.112f, 0.118f}, {0.016f, 0.015f, 0.018f}, {0.40f, 0.16f, 0.62f}, {0.008f, 0.007f, 0.012f}, {0.024f, 0.020f, 0.026f}, {0.56f, 0.53f, 0.50f}, {0.12f, 0.11f, 0.12f}},
        {9,  "VENUS",     "Maxwell Montes copper plateaus & basalt massifs", {0.078f, 0.048f, 0.022f}, {0.174f, 0.120f, 0.062f}, {0.028f, 0.018f, 0.012f}, {0.42f, 0.18f, 0.60f}, {0.012f, 0.008f, 0.006f}, {0.038f, 0.026f, 0.014f}, {0.55f, 0.48f, 0.40f}, {0.14f, 0.11f, 0.08f}},
        {10, "CALLISTO",  "Valhalla multi-ringed slate crust & frost rims",  {0.036f, 0.042f, 0.052f}, {0.114f, 0.126f, 0.142f}, {0.062f, 0.068f, 0.078f}, {0.36f, 0.16f, 0.64f}, {0.005f, 0.007f, 0.014f}, {0.014f, 0.020f, 0.032f}, {0.50f, 0.52f, 0.55f}, {0.09f, 0.11f, 0.14f}},
        {11, "PHOBOS",    "Carbonaceous Stickney grooves & twin ridges",     {0.032f, 0.030f, 0.034f}, {0.096f, 0.090f, 0.096f}, {0.018f, 0.014f, 0.014f}, {0.40f, 0.16f, 0.62f}, {0.006f, 0.006f, 0.010f}, {0.020f, 0.016f, 0.022f}, {0.52f, 0.50f, 0.49f}, {0.10f, 0.10f, 0.11f}},
        {12, "PLUTO",     "Tholin rust peaks & bright Sputnik glacier plains",{0.096f, 0.056f, 0.044f}, {0.202f, 0.188f, 0.172f}, {0.042f, 0.024f, 0.022f}, {0.36f, 0.16f, 0.64f}, {0.004f, 0.007f, 0.016f}, {0.016f, 0.022f, 0.042f}, {0.50f, 0.51f, 0.54f}, {0.10f, 0.11f, 0.14f}},
        {13, "CERES",     "Carbonate basins & towering bright salt cryo-domes",{0.042f, 0.044f, 0.048f},{0.156f, 0.164f, 0.176f}, {0.018f, 0.020f, 0.024f}, {0.38f, 0.16f, 0.64f}, {0.005f, 0.007f, 0.014f}, {0.016f, 0.020f, 0.032f}, {0.51f, 0.52f, 0.54f}, {0.10f, 0.11f, 0.14f}},
        {14, "OBERON",    "Dark Uranian atolls & sharp tectonic chasm walls",{0.036f, 0.044f, 0.072f}, {0.118f, 0.132f, 0.168f}, {0.016f, 0.020f, 0.034f}, {0.36f, 0.16f, 0.64f}, {0.004f, 0.006f, 0.016f}, {0.014f, 0.018f, 0.038f}, {0.49f, 0.51f, 0.56f}, {0.09f, 0.10f, 0.15f}},
    };

    // Deep, rich, saturated cold-space corporate liveries (zero pale/washed-out pastels)
    _colors = {
        {"EMERALD", {0.05f, 0.34f, 0.11f}, {0.10f, 0.56f, 0.18f}, {0.02f, 0.14f, 0.05f}},
        {"CRIMSON", {0.42f, 0.07f, 0.08f}, {0.66f, 0.14f, 0.12f}, {0.18f, 0.03f, 0.03f}},
        {"COBALT",  {0.08f, 0.20f, 0.48f}, {0.16f, 0.36f, 0.76f}, {0.03f, 0.08f, 0.20f}},
        {"AMBER",   {0.46f, 0.24f, 0.05f}, {0.72f, 0.40f, 0.09f}, {0.20f, 0.10f, 0.02f}},
        {"VIOLET",  {0.28f, 0.09f, 0.44f}, {0.48f, 0.18f, 0.72f}, {0.12f, 0.04f, 0.20f}},
        {"CYAN",    {0.05f, 0.34f, 0.42f}, {0.12f, 0.72f, 0.84f}, {0.02f, 0.14f, 0.18f}},
        {"MAGENTA", {0.44f, 0.08f, 0.30f}, {0.82f, 0.22f, 0.58f}, {0.18f, 0.03f, 0.12f}},
        {"SILVER",  {0.34f, 0.37f, 0.42f}, {0.66f, 0.72f, 0.80f}, {0.15f, 0.17f, 0.20f}},
    };
    initWeatherCatalog();
}

void GameData::initWeatherCatalog() {
    // 24 distinct scientifically grounded cataclysmic weather events across 6 FX archetypes
    _weatherCatalog = {
        { 0, "SOLAR_FLARE",        "SOLAR FLARE",             "+2E SURGE • OUTER STRUCTURE STRESS",   "solar_flare"},
        { 1, "CORONAL_CME",        "CORONAL MASS EJECTION",   "+2E SURGE • SOLAR RADIATION WASH",     "solar_flare"},
        { 2, "MICROMETEOR_SHOWER", "MICROMETEOR SHOWER",      "ORBITAL IMPACTS • CRATER STRIKES",     "meteor_shower"},
        { 3, "DEBRIS_BOMBARDMENT", "ORBITAL DEBRIS FALL",     "FALLING EJECTA • 2 DMG IMPACTS",       "meteor_shower"},
        { 4, "MAGMA_PLUME",        "VOLCANIC MAGMA PLUME",    "MOLTEN BOMBS • CRATER STRIKES",        "meteor_shower"},
        { 5, "ICE_METEOR_FALL",    "RING-ICE BOMBARDMENT",    "FROZEN IMPACTS • CRATER STRIKES",      "meteor_shower"},
        { 6, "LUNAR_QUAKE",        "MOONQUAKE TREMOR",        "CRUSTAL TREMOR • STRUCTURAL STRESS",   "seismic_quake"},
        { 7, "SEISMIC_QUAKE",      "TECTONIC QUAKE",          "FAULT SHIFT • STRUCTURAL STRESS",      "seismic_quake"},
        { 8, "ICE_QUAKE",          "CRYO-ICE QUAKE",          "GLACIAL FRACTURE • STRUCTURAL STRESS", "seismic_quake"},
        { 9, "TIDAL_SHEAR",        "TIDAL GRAVITY SHEAR",     "ORBITAL FLEX • STRUCTURAL STRESS",     "seismic_quake"},
        {10, "VOLCANIC_TREMOR",    "CALDERA TREMOR",          "MAGMA SURGE • STRUCTURAL STRESS",      "seismic_quake"},
        {11, "DUST_CYCLONE",       "DUST CYCLONE",            "GALE WIND SURGE • VISIBILITY HAZE",    "storm_squall"},
        {12, "NITROGEN_SQUALL",    "NITROGEN FROST SQUALL",   "CRYO WIND SURGE • FROST HAZE",         "storm_squall"},
        {13, "METHANE_MONSOON",    "HYDROCARBON MONSOON",     "HEAVY GALE • METHANE SQUALL",          "storm_squall"},
        {14, "ACID_SQUALL",        "SULFURIC ACID SQUALL",    "CORROSIVE GALE • DENSE HAZE",          "storm_squall"},
        {15, "SULFUR_ASHFALL",     "SULFUR ASHFALL SQUALL",   "VOLCANIC GALE • ASH CLOUD",            "storm_squall"},
        {16, "ION_STORM",          "ELECTROSTATIC ION STORM", "HIGH-VOLTAGE BOLTS • HIGHLAND STRIKES","lightning_storm"},
        {17, "JOVIAN_RADIATION",   "JOVIAN RADIATION SURGE",  "MAGNETOSPHERE ARCS • HIGHLAND STRIKES","lightning_storm"},
        {18, "PLASMA_TORUS",       "PLASMA TORUS DISCHARGE",  "ORBITAL LIGHTNING • 2 DMG STRIKES",    "lightning_storm"},
        {19, "METHANE_LIGHTNING",  "METHANE SUPER-LIGHTNING", "HIGH-VOLTAGE BOLTS • HIGHLAND STRIKES","lightning_storm"},
        {20, "CRYO_GEYSER",        "CRYO-GEYSER ERUPTION",    "VENT PLUMES • +2E POOL SURGE",         "cryo_geyser"},
        {21, "THERMAL_VENT",       "THERMAL VENT SURGE",      "GEOTHERMAL PLUMES • +2E POOL SURGE",   "cryo_geyser"},
        {22, "PLASMA_VENT",        "REGOLITH PLASMA VENT",    "ENERGY OUTGASSING • +2E POOL SURGE",   "cryo_geyser"},
        {23, "SUBLIMATION_JET",    "NITROGEN GEYSER JET",     "CRYO-VENT ERUPTION • +2E POOL SURGE",  "cryo_geyser"},
    };

    // Exactly 6 unique, scientifically fitting weather events per planet/biome (0..14).
    // Solar Flares (0, 1) appear ONLY on inner worlds (Luna 0, Mars 1, Mercury 8, Phobos 11)
    // and are STRICTLY excluded from outer worlds (Europa, Titan, Triton, Miranda, Io, Enceladus, Callisto, Pluto, Ceres, Oberon).
    _biomeWeatherPools = {
        /* 0: LUNA      */ { 0,  2,  6, 16, 22,  3},
        /* 1: MARS      */ { 0, 11,  2,  7, 16, 21},
        /* 2: EUROPA    */ {20,  8, 17,  9,  5, 18},
        /* 3: TITAN     */ {13, 19, 11, 20,  7,  5},
        /* 4: TRITON    */ {12, 23, 20,  8,  9,  5},
        /* 5: MIRANDA   */ { 9,  8,  2, 20,  5, 16},
        /* 6: IO        */ { 4, 15, 10, 17, 18, 21},
        /* 7: ENCELADUS */ {20,  8,  9,  5, 18, 23},
        /* 8: MERCURY   */ { 0,  1,  2,  7, 21, 16},
        /* 9: VENUS     */ {14, 11, 10,  4, 16, 21},
        /*10: CALLISTO  */ { 2, 17,  8,  3, 20, 18},
        /*11: PHOBOS    */ { 0,  2,  3,  9, 16, 22},
        /*12: PLUTO     */ {12, 23,  8,  5, 20,  3},
        /*13: CERES     */ { 2, 20,  7, 22,  3, 16},
        /*14: OBERON    */ { 8,  9,  5, 23,  2, 12},
    };
}

std::vector<WeatherEventDef> GameData::weatherPoolForBiome(int biomeId) const {
    if (_weatherCatalog.empty() || _biomeWeatherPools.empty()) {
        const_cast<GameData*>(this)->initWeatherCatalog();
    }
    int idx = clampi(biomeId, 0, static_cast<int>(_biomeWeatherPools.size()) - 1);
    std::vector<WeatherEventDef> out;
    out.reserve(6);
    for (int eid : _biomeWeatherPools[static_cast<size_t>(idx)]) {
        if (eid >= 0 && eid < static_cast<int>(_weatherCatalog.size())) {
            out.push_back(_weatherCatalog[static_cast<size_t>(eid)]);
        }
    }
    return out;
}

void GameData::loadDefaults() {
    _factions = {
        {0, "IRONWORKS", "Vulcan Ironworks", "Commander Vance", "Cog-wheel foundry citadel with diagonal hazard deck", "gear_citadel", "iron", {0.98f, 0.72f, 0.16f}},
        {1, "BIOSPHERE", "Solstice Biosphere", "Chief Botanist Aris", "Tri-lobe sculpted orbital pod & recessed iris cockpit", "tri_lobe", "bio", {0.28f, 0.94f, 0.56f}},
        {2, "AETHERIUM", "Aetherium Directorate", "Director Nyx", "Swept delta-fin stabilizer wings & cryo core", "delta_core", "aeth", {0.30f, 0.84f, 1.00f}},
        {3, "RUSTBELT", "Cinder Salvage Guild", "Foreman Krag", "Reinforced ring-barge hull & quad radial sponsons", "ring_barge", "rust", {0.96f, 0.36f, 0.24f}},
    };
    _units = {
        {UnitType::CommandCore, "command_core", "Command Hub",      "CORE HUB",  UnitCategory::Core,     0, 5, 26.0f, 7.50f, 3, 7, 22.0f, 0.0f,  1.25f, true,  true,  false, true,  "Primary citadel (+7E/gen, 5 Armor)."},
        {UnitType::Shell,       "shell",        "Artillery Bomb",   "BOMB",      UnitCategory::Ordnance, 1, 1,  0.0f, 2.20f, 3, 0,  0.0f, 0.0f,  1.00f, false, false, true,  false, "1E explosive bomb (3 dmg + deep crater)."},
        {UnitType::Repair,      "repair",       "Repair Charge",    "REPAIR",    UnitCategory::Infra,    1, 1,  0.0f, 2.60f, 0, 0,  0.0f, 2.60f, 0.90f, false, false, false, false, "Restores +2 Armor to friendly units in radius."},
        {UnitType::Bridge,      "bridge",       "Water Bridge",     "BRIDGE",    UnitCategory::Infra,    1, 1,  0.0f, 1.50f, 0, 0, 10.0f, 3.20f, 0.85f, false, false, false, false, "1E untethered 1-Armor iron platform that lands in water so pipes can cross."},
        {UnitType::Spike,       "spike",        "Solar Spike",      "SPIKE",     UnitCategory::Ordnance, 3, 1,  0.0f, 2.20f, 3, 0,  0.0f, 0.0f,  1.00f, false, false, true,  false, "Blinding 2x-LoS light orb: 3 dmg on hit + 2 dmg to 1-hop tethered units, or 3 dmg to both ends of a power line."},
        {UnitType::Reclaim,     "reclaim",      "Reclaim Beacon",   "RECLAIM",   UnitCategory::Infra,    3, 1,  0.0f, 1.75f, 0, 0,  0.0f, 1.75f, 0.90f, false, false, false, false, "Salvages friendly unit Armor into Energy."},
        {UnitType::Mine,        "mine",         "Proximity Mine",   "MINE",      UnitCategory::Ordnance, 3, 1,  0.0f, 2.25f, 2, 0,  6.0f, 2.25f, 0.90f, false, false, true,  false, "Scatters 3 stealth proximity mines (2 dmg each)."},
        {UnitType::Cluster,     "cluster",      "Cluster Bomb",     "CLUSTER",   UnitCategory::Ordnance, 1, 1,  0.0f, 1.30f, 1, 0,  0.0f, 0.0f,  0.90f, false, false, true,  false, "Splits into 3 scouting pellets (1 dmg each, tiny dent)."},
        {UnitType::Flak,        "flak",         "Anti-Air Turret",  "ANTI-AIR",  UnitCategory::Defense,  1, 3,  0.0f, 1.50f, 1, 0, 16.0f, 15.0f, 1.00f, false, false, false, true,  "Launches high-speed homing interceptor missiles within 15u (2-cycle cooldown)."},
        {UnitType::Tower,       "tower",        "Relay Tower",      "TOWER",     UnitCategory::Infra,    1, 3,  0.0f, 1.50f, 1, 0, 36.0f, 0.0f,  1.00f, false, false, false, true,  "Tethered 3-Armor sensor watchtower clearing 36u Fog of War (cannot launch)."},
        {UnitType::Emp,         "emp",          "EMP Pulse",        "EMP",       UnitCategory::Ordnance, 3, 1,  0.0f,13.50f, 0, 0,  0.0f,13.50f, 1.00f, false, false, true,  false, "Disables shields & structures in 13.5u for 1 turn (fries on direct shield dome hit)."},
        {UnitType::Scout,       "scout",        "Recon Balloon",    "BALLOON",   UnitCategory::Infra,    3, 2,  0.0f, 1.25f, 0, 0, 36.0f, 36.0f, 0.75f, false, false, false, false, "High-altitude sky aerostat flying far and lifting 36u fog."},
        {UnitType::Crawler,     "crawler",      "Assault Crawler",  "CRAWLER",   UnitCategory::Ordnance, 7, 2,  0.0f, 2.75f, 4, 0, 12.0f, 18.0f, 1.12f, false, false, true,  false, "2-Armor walker marching at end of gen (4 dmg blast)."},
        {UnitType::Missile,     "missile",      "Guided Missile",   "MISSILE",   UnitCategory::Ordnance, 3, 1,  0.0f, 2.90f, 4, 0,  0.0f, 0.0f,  1.00f, false, false, true,  false, "Precision terminal-homing rocket (4 dmg)."},
        {UnitType::Virus,       "virus",        "Virus Pod",        "VIRUS",     UnitCategory::Ordnance, 7, 1,  0.0f, 2.40f, 1, 0,  0.0f, 2.40f, 1.12f, false, false, true,  false, "Deals 1 dmg once, disables 1 turn, then spreads & clears itself."},
        {UnitType::Collector,   "collector",    "Energy Collector", "COLLECTOR", UnitCategory::Infra,    7, 5,  0.0f,10.50f, 3, 3, 14.0f, 4.5f,  1.25f, false, false, false, true,  "+3E/gen on pool (+1E off). Violent 10.5u blast when powered."},
        {UnitType::Shield,      "shield",       "Shield Generator", "SHIELD",    UnitCategory::Defense,  7, 4,  0.0f, 1.50f, 1, 0, 14.0f, 10.5f, 1.18f, false, false, false, true,  "4-Armor deflector dome frying incoming enemy fire & pods."},
        {UnitType::Cannon,      "cannon",       "Offense Hub",      "OFFENSE",   UnitCategory::Ordnance, 7, 3, 46.8f, 1.75f, 1, 0, 18.0f, 0.0f,  1.25f, true,  false, false, true,  "Heavy artillery hub (46.8u range, weapons only)."},
        {UnitType::Hub,         "hub",          "Auxiliary Hub",    "HUB",       UnitCategory::Infra,    7, 5, 26.0f, 7.50f, 3, 0, 20.0f, 0.0f,  1.25f, true,  true,  false, true,  "5-Armor secondary hub. Explodes violently if lost."},
        {UnitType::Flare,       "flare",        "Flare Shell",      "FLARE",     UnitCategory::Ordnance, 1, 1,  0.0f, 0.80f, 0, 0, 20.0f, 20.0f, 0.5714f,false,false, true,  false, "Rocket-boosted (+75% range) flare showering glowing embers over 20u (shared vision)."},
        {UnitType::Thumper,     "thumper",      "Seismic Thumper",  "THUMPER",   UnitCategory::Ordnance, 1, 1,  0.0f, 3.00f, 1, 0,  0.0f, 3.00f, 0.90f, false, false, true,  false, "1-dmg shockwave clearing mines & triggering water waves."},
        {UnitType::Pylon,       "pylon",        "Tesla Pylon",      "TESLA",     UnitCategory::Defense,  1, 4,  0.0f, 1.25f, 0, 0, 12.0f, 8.0f,  1.00f, false, false, false, true,  "4-Armor magnetic decoy pulling weapons & Crawlers within 8u."},
        {UnitType::Capacitor,   "capacitor",    "Capacitor Node",   "CAPACITOR", UnitCategory::Infra,    5, 3,  0.0f, 2.25f, 3, 0, 12.0f, 0.0f,  1.18f, false, false, false, true,  "Stores +1E/gen to redeem later; volatile scaled blast if lost."},
        {UnitType::DroneBay,    "drone_bay",    "Repair Drone Bay", "DRONE BAY", UnitCategory::Infra,    3, 2,  0.0f, 1.25f, 0, 0, 12.0f, 10.0f, 1.00f, false, false, false, true,  "2-Armor auto-repair pad healing +1 HP/gen within 10u."},
        {UnitType::BunkerBuster,"bunker_buster","Subterranean Tsar","TSAR",      UnitCategory::Ordnance, 7, 1,  0.0f, 1.60f, 3, 0,  0.0f, 0.0f,  1.12f, false, false, true,  false, "Launches underground on an inverse arc, erupting where it breaches the surface (3 dmg)."},
        {UnitType::Leech,       "leech",        "Siphon Leech",     "LEECH",     UnitCategory::Ordnance, 5, 1,  0.0f, 2.25f, 1, 0,  0.0f, 2.25f, 1.12f, false, false, true,  false, "Latches onto enemy Collector/Hub stealing 2E/gen for 2 gens."},
        {UnitType::MortarHub,   "mortar_hub",   "Siege Mortar Hub", "MORTAR",    UnitCategory::Ordnance, 7, 4, 39.0f, 2.25f, 2, 0, 20.0f, 0.0f,  1.25f, true,  false, false, true,  "4-Armor steep-arc weapons hub (39u range, 2x projectile vision)."},
        {UnitType::RedundancyHub,"redundancy_hub","Redundancy Hub", "REDUNDANCY",UnitCategory::Infra,   10, 5, 26.0f, 7.50f, 3, 0, 22.0f, 0.0f,  1.25f, true,  true,  false, true,  "10E secondary power root (5 Armor). Connected units survive Command Hub loss; launches 1E Connection Lines."},
        {UnitType::ConnectionLine,"connection_line","Connection Line","LINK LINE",UnitCategory::Infra,    1, 1,  0.0f, 2.80f, 0, 0,  0.0f, 2.80f, 0.85f, false, false, false, false, "Fired from a Redundancy Hub to attach a redundant power conduit to a friendly hub or building."},
    };
}

static bool applyFactionsJson(const JsonVal& fj, std::vector<FactionDef>& factions) {
    const auto* arr = fj.get("factions");
    if (!arr || arr->type != JsonVal::Array || arr->arr.size() < 4) return false;
    for (size_t i = 0; i < arr->arr.size() && i < factions.size(); ++i) {
        const auto& o = arr->arr[i];
        factions[i].code = o.getStr("code", factions[i].code);
        factions[i].name = o.getStr("name", factions[i].name);
        factions[i].commander = o.getStr("commander", factions[i].commander);
        factions[i].tagline = o.getStr("tagline", factions[i].tagline);
        factions[i].coreStyle = o.getStr("coreStyle", factions[i].coreStyle);
        factions[i].voicePrefix = o.getStr("voicePrefix", factions[i].voicePrefix);
        if (const auto* tc = o.get("trimColor"); tc && tc->type == JsonVal::Array && tc->arr.size() == 3) {
            factions[i].trimColor = {
                static_cast<float>(tc->arr[0].num),
                static_cast<float>(tc->arr[1].num),
                static_cast<float>(tc->arr[2].num)
            };
        }
    }
    return true;
}

static bool applyUnitsJson(const JsonVal& uj, const GameData& gd, std::vector<UnitDef>& units) {
    const auto* arr = uj.get("units");
    if (!arr || arr->type != JsonVal::Array || arr->arr.empty()) return false;
    int applied = 0;
    for (size_t i = 0; i < arr->arr.size(); ++i) {
        const auto& o = arr->arr[i];
        int idx = gd.unitIndex(o.getStr("id", ""));
        if (idx < 0) continue;
        UnitDef& u = units[static_cast<size_t>(idx)];
        u.id = o.getStr("id", u.id);
        u.name = o.getStr("name", u.name);
        u.shortName = o.getStr("shortName", u.shortName);
        u.category = parseCat(o.getStr("category", "ORDNANCE"));
        u.cost = o.getInt("cost", u.cost);
        u.maxHp = o.getInt("maxHp", u.maxHp);
        u.launchRange = static_cast<float>(o.getNum("launchRange", u.launchRange));
        u.blastRadius = static_cast<float>(o.getNum("blastRadius", u.blastRadius));
        u.damage = o.getInt("damage", u.damage);
        u.energyIncome = o.getInt("energyIncome", u.energyIncome);
        u.visionRadius = static_cast<float>(o.getNum("visionRadius", u.visionRadius));
        u.effectRadius = static_cast<float>(o.getNum("effectRadius", u.effectRadius));
        u.weight = static_cast<float>(o.getNum("weight", u.weight));
        u.isLauncher = o.getBool("isLauncher", u.isLauncher);
        u.canBuildStructures = o.getBool("canBuildStructures", u.canBuildStructures);
        u.isWeapon = o.getBool("isWeapon", u.isWeapon);
        u.requiresTether = o.getBool("requiresTether", u.requiresTether);
        u.description = o.getStr("description", u.description);
        ++applied;
    }
    return applied > 0;
}

bool GameData::load(const std::string& dataDir) {
    initBiomesAndColors();
    loadDefaults();

    bool factionsOk = false;
    JsonVal fj;
    if (JsonParser::loadFile(dataDir + "/factions.json", fj)) {
        factionsOk = applyFactionsJson(fj, _factions);
    }

    bool unitsOk = false;
    JsonVal uj;
    if (JsonParser::loadFile(dataDir + "/units.json", uj)) {
        unitsOk = applyUnitsJson(uj, *this, _units);
    }
    return factionsOk && unitsOk;
}

bool GameData::loadFromJson(const std::string& factionsJson, const std::string& unitsJson) {
    initBiomesAndColors();
    loadDefaults();

    bool factionsOk = false;
    if (!factionsJson.empty()) {
        JsonVal fj;
        if (JsonParser::parse(factionsJson, fj)) {
            factionsOk = applyFactionsJson(fj, _factions);
        }
    }

    bool unitsOk = false;
    if (!unitsJson.empty()) {
        JsonVal uj;
        if (JsonParser::parse(unitsJson, uj)) {
            unitsOk = applyUnitsJson(uj, *this, _units);
        }
    }
    return factionsOk && unitsOk;
}

const UnitDef& GameData::unit(UnitType t) const {
    if (_units.empty()) const_cast<GameData*>(this)->loadDefaults();
    return _units[static_cast<int>(t)];
}

int GameData::unitIndex(const std::string& id) const {
    for (size_t i = 0; i < _units.size(); ++i) {
        if (_units[i].id == id) return static_cast<int>(i);
    }
    return -1;
}

} // namespace ll
