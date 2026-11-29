#pragma once
// Lightweight headless GL stub for tools/export_meshes_to_godot.cpp.
// Captures vertex/index buffers uploaded by MeshGen.cpp without requiring OpenGL/GLEW.

#include <cstddef>
#include <cstdint>
#include <cstring>
#include <unordered_map>
#include <vector>

using GLuint = unsigned int;
using GLsizei = int;
using GLenum = unsigned int;
using GLboolean = unsigned char;
using GLint = int;
using GLsizeiptr = std::ptrdiff_t;

constexpr GLenum GL_ARRAY_BUFFER = 0x8892;
constexpr GLenum GL_ELEMENT_ARRAY_BUFFER = 0x8893;
constexpr GLenum GL_STATIC_DRAW = 0x88E4;
constexpr GLenum GL_FLOAT = 0x1406;
constexpr GLboolean GL_FALSE = 0;
constexpr GLenum GL_TRIANGLES = 0x0004;
constexpr GLenum GL_UNSIGNED_INT = 0x1405;

struct CapturedRawMesh {
    std::vector<uint8_t> vboBytes;
    std::vector<uint32_t> indices;
};

namespace ll_export_stub {
inline GLuint g_nextId = 1;
inline GLuint g_boundVao = 0;
inline std::unordered_map<GLuint, CapturedRawMesh> g_meshes;
} // namespace ll_export_stub

inline void glGenVertexArrays(GLsizei n, GLuint* arrays) {
    for (GLsizei i = 0; i < n; ++i) arrays[i] = ll_export_stub::g_nextId++;
}
inline void glGenBuffers(GLsizei n, GLuint* buffers) {
    for (GLsizei i = 0; i < n; ++i) buffers[i] = ll_export_stub::g_nextId++;
}
inline void glDeleteVertexArrays(GLsizei, const GLuint*) {}
inline void glDeleteBuffers(GLsizei, const GLuint*) {}
inline void glBindVertexArray(GLuint vao) { ll_export_stub::g_boundVao = vao; }
inline void glBindBuffer(GLenum, GLuint) {}
inline void glBufferData(GLenum target, GLsizeiptr size, const void* data, GLenum) {
    if (!data || size <= 0 || ll_export_stub::g_boundVao == 0) return;
    auto& dst = ll_export_stub::g_meshes[ll_export_stub::g_boundVao];
    if (target == GL_ARRAY_BUFFER) {
        dst.vboBytes.resize(static_cast<size_t>(size));
        std::memcpy(dst.vboBytes.data(), data, static_cast<size_t>(size));
    } else if (target == GL_ELEMENT_ARRAY_BUFFER) {
        size_t count = static_cast<size_t>(size) / sizeof(uint32_t);
        dst.indices.resize(count);
        std::memcpy(dst.indices.data(), data, count * sizeof(uint32_t));
    }
}
inline void glEnableVertexAttribArray(GLuint) {}
inline void glVertexAttribPointer(GLuint, GLint, GLenum, GLboolean, GLsizei, const void*) {}
inline void glDrawElements(GLenum, GLsizei, GLenum, const void*) {}
