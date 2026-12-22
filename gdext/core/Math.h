#pragma once

#include <algorithm>
#include <cmath>
#include <cstdint>

namespace ll {

constexpr float PI = 3.14159265358979323846f;
constexpr float TAU = 6.28318530717958647692f;

struct Vec2 {
    float x = 0.0f;
    float y = 0.0f;

    constexpr Vec2() = default;
    constexpr Vec2(float x_, float y_) : x(x_), y(y_) {}

    Vec2 operator+(const Vec2& o) const { return {x + o.x, y + o.y}; }
    Vec2 operator-(const Vec2& o) const { return {x - o.x, y - o.y}; }
    Vec2 operator*(float s) const { return {x * s, y * s}; }
    Vec2 operator/(float s) const { return {x / s, y / s}; }
    Vec2& operator+=(const Vec2& o) { x += o.x; y += o.y; return *this; }
    Vec2& operator-=(const Vec2& o) { x -= o.x; y -= o.y; return *this; }

    float lenSq() const { return x * x + y * y; }
    float len() const { return std::sqrt(lenSq()); }
    Vec2 normalized() const {
        float l = len();
        return (l > 1e-6f) ? Vec2{x / l, y / l} : Vec2{0.0f, 0.0f};
    }
};

struct Vec3 {
    float x = 0.0f;
    float y = 0.0f;
    float z = 0.0f;

    constexpr Vec3() = default;
    constexpr Vec3(float x_, float y_, float z_) : x(x_), y(y_), z(z_) {}

    Vec3 operator+(const Vec3& o) const { return {x + o.x, y + o.y, z + o.z}; }
    Vec3 operator-(const Vec3& o) const { return {x - o.x, y - o.y, z - o.z}; }
    Vec3 operator*(float s) const { return {x * s, y * s, z * s}; }
    Vec3 operator*(const Vec3& o) const { return {x * o.x, y * o.y, z * o.z}; }
    Vec3 operator/(float s) const { return {x / s, y / s, z / s}; }
    Vec3 operator-() const { return {-x, -y, -z}; }
    Vec3& operator+=(const Vec3& o) { x += o.x; y += o.y; z += o.z; return *this; }
    Vec3& operator-=(const Vec3& o) { x -= o.x; y -= o.y; z -= o.z; return *this; }

    float lenSq() const { return x * x + y * y + z * z; }
    float len() const { return std::sqrt(lenSq()); }
    Vec3 normalized() const {
        float l = len();
        return (l > 1e-6f) ? Vec3{x / l, y / l, z / l} : Vec3{0.0f, 1.0f, 0.0f};
    }
};

struct Vec4 {
    float x = 0.0f, y = 0.0f, z = 0.0f, w = 1.0f;
    constexpr Vec4() = default;
    constexpr Vec4(float x_, float y_, float z_, float w_) : x(x_), y(y_), z(z_), w(w_) {}
    constexpr Vec4(const Vec3& v, float w_) : x(v.x), y(v.y), z(v.z), w(w_) {}
};

inline float dot(const Vec2& a, const Vec2& b) { return a.x * b.x + a.y * b.y; }
inline float dot(const Vec3& a, const Vec3& b) { return a.x * b.x + a.y * b.y + a.z * b.z; }
inline Vec3 cross(const Vec3& a, const Vec3& b) {
    return {a.y * b.z - a.z * b.y, a.z * b.x - a.x * b.z, a.x * b.y - a.y * b.x};
}
inline float clampf(float v, float lo, float hi) { return v < lo ? lo : (v > hi ? hi : v); }
inline int clampi(int v, int lo, int hi) { return v < lo ? lo : (v > hi ? hi : v); }
inline float lerpf(float a, float b, float t) { return a + (b - a) * t; }
inline Vec3 lerp(const Vec3& a, const Vec3& b, float t) { return a + (b - a) * t; }
inline Vec4 lerp(const Vec4& a, const Vec4& b, float t) {
    return {lerpf(a.x, b.x, t), lerpf(a.y, b.y, t), lerpf(a.z, b.z, t), lerpf(a.w, b.w, t)};
}
inline float smoothstep(float e0, float e1, float x) {
    float t = clampf((x - e0) / (e1 - e0), 0.0f, 1.0f);
    return t * t * (3.0f - 2.0f * t);
}

// Column-major 4x4 matrix matching OpenGL convention
struct Mat4 {
    float m[16] = {
        1, 0, 0, 0,
        0, 1, 0, 0,
        0, 0, 1, 0,
        0, 0, 0, 1
    };

    static Mat4 identity() { return Mat4{}; }

    Mat4 operator*(const Mat4& b) const {
        Mat4 out;
        for (int c = 0; c < 4; ++c) {
            for (int r = 0; r < 4; ++r) {
                float s = 0.0f;
                for (int k = 0; k < 4; ++k) s += m[k * 4 + r] * b.m[c * 4 + k];
                out.m[c * 4 + r] = s;
            }
        }
        return out;
    }

    Vec4 operator*(const Vec4& v) const {
        return {
            m[0] * v.x + m[4] * v.y + m[8] * v.z + m[12] * v.w,
            m[1] * v.x + m[5] * v.y + m[9] * v.z + m[13] * v.w,
            m[2] * v.x + m[6] * v.y + m[10] * v.z + m[14] * v.w,
            m[3] * v.x + m[7] * v.y + m[11] * v.z + m[15] * v.w
        };
    }

    static Mat4 translate(const Vec3& t) {
        Mat4 res;
        res.m[12] = t.x; res.m[13] = t.y; res.m[14] = t.z;
        return res;
    }

    static Mat4 scale(const Vec3& s) {
        Mat4 res;
        res.m[0] = s.x; res.m[5] = s.y; res.m[10] = s.z;
        return res;
    }

    static Mat4 rotateY(float rad) {
        Mat4 res;
        float c = std::cos(rad), s = std::sin(rad);
        res.m[0] = c; res.m[8] = s;
        res.m[2] = -s; res.m[10] = c;
        return res;
    }

    static Mat4 rotateX(float rad) {
        Mat4 res;
        float c = std::cos(rad), s = std::sin(rad);
        res.m[5] = c; res.m[9] = -s;
        res.m[6] = s; res.m[10] = c;
        return res;
    }

    static Mat4 rotateZ(float rad) {
        Mat4 res;
        float c = std::cos(rad), s = std::sin(rad);
        res.m[0] = c; res.m[4] = -s;
        res.m[1] = s; res.m[5] = c;
        return res;
    }

    static Mat4 perspective(float fovYRad, float aspect, float zn, float zf) {
        Mat4 res{};
        float f = 1.0f / std::tan(fovYRad * 0.5f);
        res.m[0] = f / aspect;
        res.m[5] = f;
        res.m[10] = (zf + zn) / (zn - zf);
        res.m[11] = -1.0f;
        res.m[14] = (2.0f * zf * zn) / (zn - zf);
        res.m[15] = 0.0f;
        return res;
    }

    static Mat4 ortho(float l, float r, float b, float t, float zn, float zf) {
        Mat4 res{};
        res.m[0] = 2.0f / (r - l);
        res.m[5] = 2.0f / (t - b);
        res.m[10] = -2.0f / (zf - zn);
        res.m[12] = -(r + l) / (r - l);
        res.m[13] = -(t + b) / (t - b);
        res.m[14] = -(zf + zn) / (zf - zn);
        return res;
    }

    static Mat4 lookAt(const Vec3& eye, const Vec3& center, const Vec3& up) {
        Vec3 f = (center - eye).normalized();
        Vec3 s = cross(f, up).normalized();
        Vec3 u = cross(s, f);
        Mat4 res;
        res.m[0] = s.x; res.m[4] = s.y; res.m[8] = s.z;
        res.m[1] = u.x; res.m[5] = u.y; res.m[9] = u.z;
        res.m[2] = -f.x; res.m[6] = -f.y; res.m[10] = -f.z;
        res.m[12] = -dot(s, eye);
        res.m[13] = -dot(u, eye);
        res.m[14] = dot(f, eye);
        return res;
    }
};

// Toroidal world coordinate wrapping in [0, worldSize)
inline float wrapCoord(float v, float worldSize) {
    if (v >= 0.0f && v < worldSize) return v;
    if (v >= worldSize && v < worldSize * 2.0f) return v - worldSize;
    if (v < 0.0f && v >= -worldSize) return v + worldSize;
    float r = std::fmod(v, worldSize);
    return (r < 0.0f) ? (r + worldSize) : r;
}

// Shortest signed delta from a -> b on a wrapping torus axis
inline float wrapDelta(float a, float b, float worldSize) {
    float d = b - a;
    if (d >= worldSize || d <= -worldSize) {
        d = std::fmod(d, worldSize);
    }
    float half = worldSize * 0.5f;
    if (d > half) d -= worldSize;
    if (d < -half) d += worldSize;
    return d;
}

inline Vec2 wrapDelta2D(const Vec2& a, const Vec2& b, float worldSize) {
    return {wrapDelta(a.x, b.x, worldSize), wrapDelta(a.y, b.y, worldSize)};
}

inline float wrapDistSq2D(const Vec2& a, const Vec2& b, float worldSize) {
    float dx = wrapDelta(a.x, b.x, worldSize);
    float dy = wrapDelta(a.y, b.y, worldSize);
    return dx * dx + dy * dy;
}

inline float wrapDist2D(const Vec2& a, const Vec2& b, float worldSize) {
    return std::sqrt(wrapDistSq2D(a, b, worldSize));
}

// Fast deterministic PRNG
struct XorShift64 {
    uint64_t state = 0x9E3779B97F4A7C15ULL;
    explicit XorShift64(uint64_t seed = 1337) {
        state = seed ? seed : 0x9E3779B97F4A7C15ULL;
        nextU64();
        nextU64();
    }
    uint64_t nextU64() {
        uint64_t x = state;
        x ^= x << 13;
        x ^= x >> 7;
        x ^= x << 17;
        state = x;
        return x;
    }
    float nextFloat() {
        return static_cast<float>(nextU64() & 0xFFFFFF) / static_cast<float>(0x1000000);
    }
    float range(float lo, float hi) { return lo + (hi - lo) * nextFloat(); }
    int rangeInt(int lo, int hiInclusive) {
        if (hiInclusive <= lo) return lo;
        return lo + static_cast<int>(nextU64() % static_cast<uint64_t>(hiInclusive - lo + 1));
    }
};

} // namespace ll
