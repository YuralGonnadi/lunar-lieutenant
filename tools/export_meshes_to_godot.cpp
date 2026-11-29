// Exports all 37 procedural meshes from lunar-lieutenant/src/render/MeshGen.cpp (read-only)
// into multi-material .obj files under assets/meshes/obj/, grouped by matId (0..5).
// A companion headless Godot script (tools/build_arraymeshes.gd) converts them into native
// Godot 4.5.1 ArrayMesh .tres resources under assets/meshes/*.tres.

#include "MeshGen.h"

#include <cmath>
#include <cstdio>
#include <cstring>
#include <filesystem>
#include <fstream>
#include <iomanip>
#include <iostream>
#include <string>
#include <vector>

namespace fs = std::filesystem;

struct MeshEntry {
    ll::MeshKey key;
    const char* name;
};

static const MeshEntry kMeshes[] = {
    {ll::MeshKey::CoreIronworks,     "core_ironworks"},
    {ll::MeshKey::CoreBiosphere,     "core_biosphere"},
    {ll::MeshKey::CoreAetherium,     "core_aetherium"},
    {ll::MeshKey::CoreRustbelt,      "core_rustbelt"},

    {ll::MeshKey::Shell,             "shell"},
    {ll::MeshKey::Repair,            "repair"},
    {ll::MeshKey::Bridge,            "bridge"},
    {ll::MeshKey::Spike,             "spike"},
    {ll::MeshKey::Reclaim,           "reclaim"},
    {ll::MeshKey::Mine,              "mine"},

    {ll::MeshKey::Cluster,           "cluster"},
    {ll::MeshKey::Flak,              "flak"},
    {ll::MeshKey::Tower,             "tower"},
    {ll::MeshKey::Emp,               "emp"},
    {ll::MeshKey::Scout,             "scout"},
    {ll::MeshKey::Crawler,           "crawler"},

    {ll::MeshKey::Missile,           "missile"},
    {ll::MeshKey::Virus,             "virus"},
    {ll::MeshKey::Collector,         "collector"},
    {ll::MeshKey::Shield,            "shield"},
    {ll::MeshKey::ShieldFieldSphere, "shield_field_sphere"},
    {ll::MeshKey::Cannon,            "cannon"},
    {ll::MeshKey::Hub,               "hub"},

    {ll::MeshKey::HeliumVentCluster, "helium_vent_cluster"},
    {ll::MeshKey::ConduitTube,       "conduit_tube"},
    {ll::MeshKey::ConduitClamp,      "conduit_clamp"},
    {ll::MeshKey::UnitSphere,        "unit_sphere"},
    {ll::MeshKey::UnitCylinder,      "unit_cylinder"},
    {ll::MeshKey::MoonTitleSphere,   "moon_title_sphere"},

    {ll::MeshKey::Flare,             "flare"},
    {ll::MeshKey::Thumper,           "thumper"},
    {ll::MeshKey::Pylon,             "pylon"},
    {ll::MeshKey::Capacitor,         "capacitor"},
    {ll::MeshKey::DroneBay,          "drone_bay"},
    {ll::MeshKey::BunkerBuster,      "bunker_buster"},
    {ll::MeshKey::Leech,             "leech"},
    {ll::MeshKey::MortarHub,         "mortar_hub"},
};

static const char* kMatNames[6] = {
    "mat_0_livery",
    "mat_1_gunmetal",
    "mat_2_titanium",
    "mat_3_emissive",
    "mat_4_hazard",
    "mat_5_ceramic"
};

static int clampMatId(float m) {
    int id = static_cast<int>(std::lround(m));
    if (id < 0) return 0;
    if (id > 5) return 5;
    return id;
}

static bool writeObj(const fs::path& outPath, const char* meshName,
                     const std::vector<ll::MeshVtx>& verts,
                     const std::vector<uint32_t>& indices) {
    std::ofstream out(outPath, std::ios::binary);
    if (!out) return false;
    out << std::fixed << std::setprecision(5);
    out << "# Lunar Lieutenant procedural mesh: " << meshName << "\n";
    out << "o " << meshName << "\n";

    for (const auto& v : verts) {
        out << "v " << v.pos.x << " " << v.pos.y << " " << v.pos.z << "\n";
    }
    for (const auto& v : verts) {
        out << "vn " << v.norm.x << " " << v.norm.y << " " << v.norm.z << "\n";
    }
    for (const auto& v : verts) {
        out << "vt " << v.uv.x << " " << v.uv.y << "\n";
    }

    // Group triangles by matId (0..5)
    std::vector<uint32_t> buckets[6];
    for (size_t i = 0; i + 2 < indices.size(); i += 3) {
        uint32_t i0 = indices[i];
        uint32_t i1 = indices[i + 1];
        uint32_t i2 = indices[i + 2];
        if (i0 >= verts.size() || i1 >= verts.size() || i2 >= verts.size()) continue;
        int m = clampMatId(verts[i0].matId);
        buckets[m].push_back(i0);
        buckets[m].push_back(i1);
        buckets[m].push_back(i2);
    }

    for (int m = 0; m < 6; ++m) {
        if (buckets[m].empty()) continue;
        out << "g " << kMatNames[m] << "\n";
        out << "usemtl " << kMatNames[m] << "\n";
        const auto& tri = buckets[m];
        for (size_t i = 0; i + 2 < tri.size(); i += 3) {
            uint32_t a = tri[i] + 1;
            uint32_t b = tri[i + 1] + 1;
            uint32_t c = tri[i + 2] + 1;
            out << "f " << a << "/" << a << "/" << a << " "
                << b << "/" << b << "/" << b << " "
                << c << "/" << c << "/" << c << "\n";
        }
    }
    return out.good();
}

int main(int argc, char** argv) {
    fs::path outDir = (argc >= 2) ? fs::path(argv[1]) : fs::path("assets/meshes/obj");
    fs::create_directories(outDir);

    ll::MeshLibrary lib;
    lib.init();

    int exported = 0;
    size_t totalVerts = 0;
    size_t totalTris = 0;

    for (const auto& entry : kMeshes) {
        const ll::GpuMesh& gm = lib.get(entry.key);
        auto it = ll_export_stub::g_meshes.find(gm.vao);
        if (it == ll_export_stub::g_meshes.end()) {
            std::cerr << "ERROR: Missing captured mesh for " << entry.name << "\n";
            return 1;
        }
        const auto& raw = it->second;
        size_t vCount = raw.vboBytes.size() / sizeof(ll::MeshVtx);
        std::vector<ll::MeshVtx> verts(vCount);
        if (vCount > 0) {
            std::memcpy(verts.data(), raw.vboBytes.data(), vCount * sizeof(ll::MeshVtx));
        }

        fs::path objPath = outDir / (std::string(entry.name) + ".obj");
        if (!writeObj(objPath, entry.name, verts, raw.indices)) {
            std::cerr << "ERROR: Failed writing " << objPath.string() << "\n";
            return 1;
        }
        ++exported;
        totalVerts += vCount;
        totalTris += raw.indices.size() / 3;
    }

    std::cout << "Exported " << exported << " meshes (" << totalVerts << " verts, "
              << totalTris << " tris) to " << outDir.string() << "\n";
    return 0;
}
