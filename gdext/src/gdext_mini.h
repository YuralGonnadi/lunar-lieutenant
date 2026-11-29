#pragma once

#include "../godot_headers/gdextension_interface.h"
#include <cstdint>
#include <cstring>
#include <memory>
#include <string>
#include <type_traits>
#include <vector>

namespace gdmini {

struct Vec2 { float x = 0.0f, y = 0.0f; };
struct Vec3 { float x = 0.0f, y = 0.0f, z = 0.0f; };
struct Color { float r = 0.0f, g = 0.0f, b = 0.0f, a = 1.0f; };

struct OpaqueString { uint8_t data[8]{}; };
struct OpaqueStringName { uint8_t data[8]{}; };
struct OpaqueDictionary { uint8_t data[8]{}; };
struct OpaqueArray { uint8_t data[8]{}; };
struct OpaquePackedByteArray { uint8_t data[16]{}; };
struct OpaqueVariant { uint8_t data[24]{}; };

struct Api {
    GDExtensionClassLibraryPtr library = nullptr;

    GDExtensionInterfaceGetVariantFromTypeConstructor get_variant_from_type_constructor = nullptr;
    GDExtensionInterfaceGetVariantToTypeConstructor get_variant_to_type_constructor = nullptr;
    GDExtensionInterfaceVariantGetPtrConstructor variant_get_ptr_constructor = nullptr;
    GDExtensionInterfaceVariantGetPtrDestructor variant_get_ptr_destructor = nullptr;
    GDExtensionInterfaceVariantGetPtrBuiltinMethod variant_get_ptr_builtin_method = nullptr;
    GDExtensionInterfaceVariantNewNil variant_new_nil = nullptr;
    GDExtensionInterfaceVariantNewCopy variant_new_copy = nullptr;
    GDExtensionInterfaceVariantDestroy variant_destroy = nullptr;
    GDExtensionInterfaceVariantGetType variant_get_type = nullptr;

    GDExtensionInterfaceStringNewWithUtf8Chars string_new_with_utf8_chars = nullptr;
    GDExtensionInterfaceStringToUtf8Chars string_to_utf8_chars = nullptr;
    GDExtensionInterfaceStringNameNewWithUtf8Chars string_name_new_with_utf8_chars = nullptr;

    GDExtensionInterfaceDictionaryOperatorIndex dictionary_operator_index = nullptr;
    GDExtensionInterfaceArrayOperatorIndex array_operator_index = nullptr;
    GDExtensionInterfacePackedByteArrayOperatorIndex pba_operator_index = nullptr;

    GDExtensionInterfaceClassdbConstructObject2 classdb_construct_object2 = nullptr;
    GDExtensionInterfaceClassdbGetMethodBind classdb_get_method_bind = nullptr;
    GDExtensionInterfaceClassdbRegisterExtensionClass4 classdb_register_extension_class4 = nullptr;
    GDExtensionInterfaceClassdbRegisterExtensionClassMethod classdb_register_extension_class_method = nullptr;
    GDExtensionInterfaceObjectSetInstance object_set_instance = nullptr;
    GDExtensionInterfaceObjectMethodBindCall object_method_bind_call = nullptr;
    GDExtensionInterfacePrintError print_error = nullptr;

    // Cached constructors / destructors / builtin methods
    GDExtensionVariantFromTypeConstructorFunc from_bool = nullptr;
    GDExtensionVariantFromTypeConstructorFunc from_int = nullptr;
    GDExtensionVariantFromTypeConstructorFunc from_float = nullptr;
    GDExtensionVariantFromTypeConstructorFunc from_string = nullptr;
    GDExtensionVariantFromTypeConstructorFunc from_vec2 = nullptr;
    GDExtensionVariantFromTypeConstructorFunc from_vec3 = nullptr;
    GDExtensionVariantFromTypeConstructorFunc from_color = nullptr;
    GDExtensionVariantFromTypeConstructorFunc from_dict = nullptr;
    GDExtensionVariantFromTypeConstructorFunc from_array = nullptr;
    GDExtensionVariantFromTypeConstructorFunc from_pba = nullptr;

    GDExtensionTypeFromVariantConstructorFunc to_bool = nullptr;
    GDExtensionTypeFromVariantConstructorFunc to_int = nullptr;
    GDExtensionTypeFromVariantConstructorFunc to_float = nullptr;
    GDExtensionTypeFromVariantConstructorFunc to_string = nullptr;
    GDExtensionTypeFromVariantConstructorFunc to_vec2 = nullptr;
    GDExtensionTypeFromVariantConstructorFunc to_vec3 = nullptr;
    GDExtensionTypeFromVariantConstructorFunc to_color = nullptr;
    GDExtensionTypeFromVariantConstructorFunc to_dict = nullptr;
    GDExtensionTypeFromVariantConstructorFunc to_array = nullptr;

    GDExtensionPtrConstructor dict_ctor = nullptr;
    GDExtensionPtrConstructor array_ctor = nullptr;
    GDExtensionPtrConstructor pba_ctor = nullptr;

    GDExtensionPtrDestructor string_dtor = nullptr;
    GDExtensionPtrDestructor string_name_dtor = nullptr;
    GDExtensionPtrDestructor dict_dtor = nullptr;
    GDExtensionPtrDestructor array_dtor = nullptr;
    GDExtensionPtrDestructor pba_dtor = nullptr;

    GDExtensionPtrBuiltInMethod dict_has = nullptr;
    GDExtensionPtrBuiltInMethod dict_size = nullptr;
    GDExtensionPtrBuiltInMethod array_push_back = nullptr;
    GDExtensionPtrBuiltInMethod array_size = nullptr;
    GDExtensionPtrBuiltInMethod pba_resize = nullptr;

    GDExtensionMethodBindPtr mb_image_create_from_data = nullptr;

    bool init(GDExtensionInterfaceGetProcAddress get_proc, GDExtensionClassLibraryPtr lib) {
        library = lib;
        auto load = [&](auto& fn, const char* name) -> bool {
            fn = reinterpret_cast<std::remove_reference_t<decltype(fn)>>(get_proc(name));
            return fn != nullptr;
        };
        if (!load(get_variant_from_type_constructor, "get_variant_from_type_constructor")) return false;
        if (!load(get_variant_to_type_constructor, "get_variant_to_type_constructor")) return false;
        if (!load(variant_get_ptr_constructor, "variant_get_ptr_constructor")) return false;
        if (!load(variant_get_ptr_destructor, "variant_get_ptr_destructor")) return false;
        if (!load(variant_get_ptr_builtin_method, "variant_get_ptr_builtin_method")) return false;
        if (!load(variant_new_nil, "variant_new_nil")) return false;
        if (!load(variant_new_copy, "variant_new_copy")) return false;
        if (!load(variant_destroy, "variant_destroy")) return false;
        if (!load(variant_get_type, "variant_get_type")) return false;
        if (!load(string_new_with_utf8_chars, "string_new_with_utf8_chars")) return false;
        if (!load(string_to_utf8_chars, "string_to_utf8_chars")) return false;
        if (!load(string_name_new_with_utf8_chars, "string_name_new_with_utf8_chars")) return false;
        if (!load(dictionary_operator_index, "dictionary_operator_index")) return false;
        if (!load(array_operator_index, "array_operator_index")) return false;
        if (!load(pba_operator_index, "packed_byte_array_operator_index")) return false;
        if (!load(classdb_construct_object2, "classdb_construct_object2")) return false;
        if (!load(classdb_get_method_bind, "classdb_get_method_bind")) return false;
        if (!load(classdb_register_extension_class4, "classdb_register_extension_class4")) return false;
        if (!load(classdb_register_extension_class_method, "classdb_register_extension_class_method")) return false;
        if (!load(object_set_instance, "object_set_instance")) return false;
        if (!load(object_method_bind_call, "object_method_bind_call")) return false;
        load(print_error, "print_error");

        from_bool = get_variant_from_type_constructor(GDEXTENSION_VARIANT_TYPE_BOOL);
        from_int = get_variant_from_type_constructor(GDEXTENSION_VARIANT_TYPE_INT);
        from_float = get_variant_from_type_constructor(GDEXTENSION_VARIANT_TYPE_FLOAT);
        from_string = get_variant_from_type_constructor(GDEXTENSION_VARIANT_TYPE_STRING);
        from_vec2 = get_variant_from_type_constructor(GDEXTENSION_VARIANT_TYPE_VECTOR2);
        from_vec3 = get_variant_from_type_constructor(GDEXTENSION_VARIANT_TYPE_VECTOR3);
        from_color = get_variant_from_type_constructor(GDEXTENSION_VARIANT_TYPE_COLOR);
        from_dict = get_variant_from_type_constructor(GDEXTENSION_VARIANT_TYPE_DICTIONARY);
        from_array = get_variant_from_type_constructor(GDEXTENSION_VARIANT_TYPE_ARRAY);
        from_pba = get_variant_from_type_constructor(GDEXTENSION_VARIANT_TYPE_PACKED_BYTE_ARRAY);

        to_bool = get_variant_to_type_constructor(GDEXTENSION_VARIANT_TYPE_BOOL);
        to_int = get_variant_to_type_constructor(GDEXTENSION_VARIANT_TYPE_INT);
        to_float = get_variant_to_type_constructor(GDEXTENSION_VARIANT_TYPE_FLOAT);
        to_string = get_variant_to_type_constructor(GDEXTENSION_VARIANT_TYPE_STRING);
        to_vec2 = get_variant_to_type_constructor(GDEXTENSION_VARIANT_TYPE_VECTOR2);
        to_vec3 = get_variant_to_type_constructor(GDEXTENSION_VARIANT_TYPE_VECTOR3);
        to_color = get_variant_to_type_constructor(GDEXTENSION_VARIANT_TYPE_COLOR);
        to_dict = get_variant_to_type_constructor(GDEXTENSION_VARIANT_TYPE_DICTIONARY);
        to_array = get_variant_to_type_constructor(GDEXTENSION_VARIANT_TYPE_ARRAY);

        dict_ctor = variant_get_ptr_constructor(GDEXTENSION_VARIANT_TYPE_DICTIONARY, 0);
        array_ctor = variant_get_ptr_constructor(GDEXTENSION_VARIANT_TYPE_ARRAY, 0);
        pba_ctor = variant_get_ptr_constructor(GDEXTENSION_VARIANT_TYPE_PACKED_BYTE_ARRAY, 0);

        string_dtor = variant_get_ptr_destructor(GDEXTENSION_VARIANT_TYPE_STRING);
        string_name_dtor = variant_get_ptr_destructor(GDEXTENSION_VARIANT_TYPE_STRING_NAME);
        dict_dtor = variant_get_ptr_destructor(GDEXTENSION_VARIANT_TYPE_DICTIONARY);
        array_dtor = variant_get_ptr_destructor(GDEXTENSION_VARIANT_TYPE_ARRAY);
        pba_dtor = variant_get_ptr_destructor(GDEXTENSION_VARIANT_TYPE_PACKED_BYTE_ARRAY);

        auto sn = [&](const char* s) {
            OpaqueStringName o;
            string_name_new_with_utf8_chars(&o, s);
            return o;
        };

        OpaqueStringName sn_has = sn("has");
        OpaqueStringName sn_size = sn("size");
        OpaqueStringName sn_push_back = sn("push_back");
        OpaqueStringName sn_resize = sn("resize");

        dict_has = variant_get_ptr_builtin_method(GDEXTENSION_VARIANT_TYPE_DICTIONARY, &sn_has, 3680194679);
        dict_size = variant_get_ptr_builtin_method(GDEXTENSION_VARIANT_TYPE_DICTIONARY, &sn_size, 3173160232);
        array_push_back = variant_get_ptr_builtin_method(GDEXTENSION_VARIANT_TYPE_ARRAY, &sn_push_back, 3316032543);
        array_size = variant_get_ptr_builtin_method(GDEXTENSION_VARIANT_TYPE_ARRAY, &sn_size, 3173160232);
        pba_resize = variant_get_ptr_builtin_method(GDEXTENSION_VARIANT_TYPE_PACKED_BYTE_ARRAY, &sn_resize, 848867239);

        string_name_dtor(&sn_has);
        string_name_dtor(&sn_size);
        string_name_dtor(&sn_push_back);
        string_name_dtor(&sn_resize);
        return true;
    }

    void init_scene_binds() {
        OpaqueStringName sn_img, sn_create;
        string_name_new_with_utf8_chars(&sn_img, "Image");
        string_name_new_with_utf8_chars(&sn_create, "create_from_data");
        mb_image_create_from_data = classdb_get_method_bind(&sn_img, &sn_create, 299398494);
        string_name_dtor(&sn_img);
        string_name_dtor(&sn_create);
    }
};

inline Api& api() {
    static Api g_api;
    return g_api;
}

class String {
public:
    OpaqueString raw{};
    String() { api().string_new_with_utf8_chars(&raw, ""); }
    explicit String(const char* s) { api().string_new_with_utf8_chars(&raw, s ? s : ""); }
    explicit String(const std::string& s) { api().string_new_with_utf8_chars(&raw, s.c_str()); }
    ~String() { api().string_dtor(&raw); }
    String(const String&) = delete;
    String& operator=(const String&) = delete;

    std::string to_std() const {
        GDExtensionInt len = api().string_to_utf8_chars(&raw, nullptr, 0);
        if (len <= 0) return {};
        std::string out(static_cast<size_t>(len), '\0');
        api().string_to_utf8_chars(&raw, out.data(), len);
        return out;
    }
};

class StringName {
public:
    OpaqueStringName raw{};
    explicit StringName(const char* s) { api().string_name_new_with_utf8_chars(&raw, s ? s : ""); }
    ~StringName() { api().string_name_dtor(&raw); }
    StringName(const StringName&) = delete;
    StringName& operator=(const StringName&) = delete;
};

class Variant {
public:
    OpaqueVariant raw{};
    Variant() { api().variant_new_nil(&raw); }
    ~Variant() { api().variant_destroy(&raw); }

    Variant(const Variant& o) { api().variant_new_copy(&raw, &o.raw); }
    Variant& operator=(const Variant& o) {
        if (this != &o) {
            api().variant_destroy(&raw);
            api().variant_new_copy(&raw, &o.raw);
        }
        return *this;
    }

    static Variant from_bool(bool b) {
        Variant v;
        api().variant_destroy(&v.raw);
        GDExtensionBool gb = b ? 1 : 0;
        api().from_bool(&v.raw, &gb);
        return v;
    }
    static Variant from_int(int64_t i) {
        Variant v;
        api().variant_destroy(&v.raw);
        api().from_int(&v.raw, &i);
        return v;
    }
    static Variant from_float(double d) {
        Variant v;
        api().variant_destroy(&v.raw);
        api().from_float(&v.raw, &d);
        return v;
    }
    static Variant from_string(const char* s) {
        Variant v;
        api().variant_destroy(&v.raw);
        String gs(s);
        api().from_string(&v.raw, &gs.raw);
        return v;
    }
    static Variant from_string(const std::string& s) {
        return from_string(s.c_str());
    }
    static Variant from_vec2(float x, float y) {
        Variant v;
        api().variant_destroy(&v.raw);
        Vec2 vv{x, y};
        api().from_vec2(&v.raw, &vv);
        return v;
    }
    static Variant from_vec3(float x, float y, float z) {
        Variant v;
        api().variant_destroy(&v.raw);
        Vec3 vv{x, y, z};
        api().from_vec3(&v.raw, &vv);
        return v;
    }
    static Variant from_color(float r, float g, float b, float a = 1.0f) {
        Variant v;
        api().variant_destroy(&v.raw);
        Color cc{r, g, b, a};
        api().from_color(&v.raw, &cc);
        return v;
    }

    static bool read_bool(GDExtensionConstVariantPtr p, bool def = false) {
        if (!p) return def;
        auto t = api().variant_get_type(p);
        if (t == GDEXTENSION_VARIANT_TYPE_BOOL) {
            GDExtensionBool b = 0;
            api().to_bool(&b, const_cast<GDExtensionVariantPtr>(p));
            return b != 0;
        }
        if (t == GDEXTENSION_VARIANT_TYPE_INT) {
            int64_t i = 0;
            api().to_int(&i, const_cast<GDExtensionVariantPtr>(p));
            return i != 0;
        }
        return def;
    }
    static int64_t read_int(GDExtensionConstVariantPtr p, int64_t def = 0) {
        if (!p) return def;
        auto t = api().variant_get_type(p);
        if (t == GDEXTENSION_VARIANT_TYPE_INT) {
            int64_t i = 0;
            api().to_int(&i, const_cast<GDExtensionVariantPtr>(p));
            return i;
        }
        if (t == GDEXTENSION_VARIANT_TYPE_FLOAT) {
            double d = 0.0;
            api().to_float(&d, const_cast<GDExtensionVariantPtr>(p));
            return static_cast<int64_t>(d);
        }
        if (t == GDEXTENSION_VARIANT_TYPE_BOOL) {
            GDExtensionBool b = 0;
            api().to_bool(&b, const_cast<GDExtensionVariantPtr>(p));
            return b ? 1 : 0;
        }
        return def;
    }
    static double read_float(GDExtensionConstVariantPtr p, double def = 0.0) {
        if (!p) return def;
        auto t = api().variant_get_type(p);
        if (t == GDEXTENSION_VARIANT_TYPE_FLOAT) {
            double d = 0.0;
            api().to_float(&d, const_cast<GDExtensionVariantPtr>(p));
            return d;
        }
        if (t == GDEXTENSION_VARIANT_TYPE_INT) {
            int64_t i = 0;
            api().to_int(&i, const_cast<GDExtensionVariantPtr>(p));
            return static_cast<double>(i);
        }
        return def;
    }
    static std::string read_string(GDExtensionConstVariantPtr p, const std::string& def = "") {
        if (!p) return def;
        if (api().variant_get_type(p) != GDEXTENSION_VARIANT_TYPE_STRING) return def;
        String gs;
        api().string_dtor(&gs.raw);
        api().to_string(&gs.raw, const_cast<GDExtensionVariantPtr>(p));
        return gs.to_std();
    }

    void write_to(GDExtensionVariantPtr r_ret) const {
        if (r_ret) api().variant_new_copy(r_ret, &raw);
    }
};

class Array {
public:
    OpaqueArray raw{};
    bool valid = true;
    Array() { api().array_ctor(&raw, nullptr); }
    ~Array() { if (valid) api().array_dtor(&raw); }
    Array(const Array&) = delete;
    Array& operator=(const Array&) = delete;
    Array(Array&& o) noexcept : raw(o.raw), valid(o.valid) { o.valid = false; }
    Array& operator=(Array&& o) noexcept {
        if (this != &o) {
            if (valid) api().array_dtor(&raw);
            raw = o.raw; valid = o.valid; o.valid = false;
        }
        return *this;
    }

    void push_back(const Variant& v) {
        GDExtensionConstTypePtr args[1] = {&v.raw};
        api().array_push_back(&raw, args, nullptr, 1);
    }

    int64_t size() const {
        int64_t n = 0;
        api().array_size(const_cast<OpaqueArray*>(&raw), nullptr, &n, 0);
        return n;
    }

    GDExtensionVariantPtr at(int64_t idx) {
        return api().array_operator_index(&raw, idx);
    }

    Variant to_variant() const {
        Variant v;
        api().variant_destroy(&v.raw);
        api().from_array(&v.raw, const_cast<OpaqueArray*>(&raw));
        return v;
    }

    static bool from_variant(GDExtensionConstVariantPtr p, Array& out) {
        if (!p || api().variant_get_type(p) != GDEXTENSION_VARIANT_TYPE_ARRAY) return false;
        api().array_dtor(&out.raw);
        api().to_array(&out.raw, const_cast<GDExtensionVariantPtr>(p));
        return true;
    }
};

class Dictionary {
public:
    OpaqueDictionary raw{};
    bool valid = true;
    Dictionary() { api().dict_ctor(&raw, nullptr); }
    ~Dictionary() { if (valid) api().dict_dtor(&raw); }
    Dictionary(const Dictionary&) = delete;
    Dictionary& operator=(const Dictionary&) = delete;
    Dictionary(Dictionary&& o) noexcept : raw(o.raw), valid(o.valid) { o.valid = false; }
    Dictionary& operator=(Dictionary&& o) noexcept {
        if (this != &o) {
            if (valid) api().dict_dtor(&raw);
            raw = o.raw; valid = o.valid; o.valid = false;
        }
        return *this;
    }

    void set(const char* key, const Variant& val) {
        Variant k = Variant::from_string(key);
        GDExtensionVariantPtr slot = api().dictionary_operator_index(&raw, &k.raw);
        if (slot) {
            api().variant_destroy(slot);
            api().variant_new_copy(slot, &val.raw);
        }
    }
    void set(const char* key, bool b) { set(key, Variant::from_bool(b)); }
    void set(const char* key, int i) { set(key, Variant::from_int(i)); }
    void set(const char* key, int64_t i) { set(key, Variant::from_int(i)); }
    void set(const char* key, float f) { set(key, Variant::from_float(f)); }
    void set(const char* key, double d) { set(key, Variant::from_float(d)); }
    void set(const char* key, const char* s) { set(key, Variant::from_string(s)); }
    void set(const char* key, const std::string& s) { set(key, Variant::from_string(s)); }
    void set(const char* key, const Array& a) { set(key, a.to_variant()); }
    void set(const char* key, const Dictionary& d) { set(key, d.to_variant()); }

    bool has(const char* key) const {
        Variant k = Variant::from_string(key);
        GDExtensionConstTypePtr args[1] = {&k.raw};
        GDExtensionBool res = 0;
        api().dict_has(const_cast<OpaqueDictionary*>(&raw), args, &res, 1);
        return res != 0;
    }

    GDExtensionVariantPtr get_ptr(const char* key) {
        if (!has(key)) return nullptr;
        Variant k = Variant::from_string(key);
        return api().dictionary_operator_index(&raw, &k.raw);
    }

    int64_t get_int(const char* key, int64_t def = 0) {
        return Variant::read_int(get_ptr(key), def);
    }
    double get_float(const char* key, double def = 0.0) {
        return Variant::read_float(get_ptr(key), def);
    }
    bool get_bool(const char* key, bool def = false) {
        return Variant::read_bool(get_ptr(key), def);
    }
    std::string get_string(const char* key, const std::string& def = "") {
        return Variant::read_string(get_ptr(key), def);
    }

    Variant to_variant() const {
        Variant v;
        api().variant_destroy(&v.raw);
        api().from_dict(&v.raw, const_cast<OpaqueDictionary*>(&raw));
        return v;
    }

    static bool from_variant(GDExtensionConstVariantPtr p, Dictionary& out) {
        if (!p || api().variant_get_type(p) != GDEXTENSION_VARIANT_TYPE_DICTIONARY) return false;
        api().dict_dtor(&out.raw);
        api().to_dict(&out.raw, const_cast<GDExtensionVariantPtr>(p));
        return true;
    }
};

class PackedByteArray {
public:
    OpaquePackedByteArray raw{};
    PackedByteArray() { api().pba_ctor(&raw, nullptr); }
    ~PackedByteArray() { api().pba_dtor(&raw); }
    PackedByteArray(const PackedByteArray&) = delete;
    PackedByteArray& operator=(const PackedByteArray&) = delete;

    void resize(int64_t newSize) {
        GDExtensionConstTypePtr args[1] = {&newSize};
        int64_t ret = 0;
        api().pba_resize(&raw, args, &ret, 1);
    }

    uint8_t* ptrw() {
        return api().pba_operator_index(&raw, 0);
    }

    Variant to_variant() const {
        Variant v;
        api().variant_destroy(&v.raw);
        api().from_pba(&v.raw, const_cast<OpaquePackedByteArray*>(&raw));
        return v;
    }
};

inline Variant create_image_from_data(int w, int h, int format, const void* bytes, size_t byteLen) {
    if (!api().mb_image_create_from_data) return Variant();
    PackedByteArray pba;
    pba.resize(static_cast<int64_t>(byteLen));
    if (byteLen > 0 && bytes) {
        std::memcpy(pba.ptrw(), bytes, byteLen);
    }
    Variant vw = Variant::from_int(w);
    Variant vh = Variant::from_int(h);
    Variant vmip = Variant::from_bool(false);
    Variant vfmt = Variant::from_int(format);
    Variant vpba = pba.to_variant();

    GDExtensionConstVariantPtr args[5] = {&vw.raw, &vh.raw, &vmip.raw, &vfmt.raw, &vpba.raw};
    Variant ret;
    api().variant_destroy(&ret.raw);
    GDExtensionCallError err{};
    api().object_method_bind_call(api().mb_image_create_from_data, nullptr, args, 5, &ret.raw, &err);
    if (err.error != GDEXTENSION_CALL_OK) {
        api().variant_new_nil(&ret.raw);
    }
    return ret;
}

struct ArgSpec {
    const char* name;
    GDExtensionVariantType type;
    const char* className = "";
};

inline void bind_method(
    const char* className,
    const char* methodName,
    GDExtensionClassMethodCall callFunc,
    GDExtensionVariantType retType,
    const char* retClassName,
    const std::vector<ArgSpec>& args,
    void* userdata = nullptr
) {
    StringName snClass(className);
    StringName snMethod(methodName);

    // Keep StringName/String storage alive through registration call
    std::vector<std::unique_ptr<StringName>> snPool;
    std::vector<std::unique_ptr<String>> strPool;
    auto mkSN = [&](const char* s) -> GDExtensionStringNamePtr {
        snPool.push_back(std::make_unique<StringName>(s));
        return &snPool.back()->raw;
    };
    auto mkStr = [&](const char* s) -> GDExtensionStringPtr {
        strPool.push_back(std::make_unique<String>(s));
        return &strPool.back()->raw;
    };

    GDExtensionPropertyInfo retInfo{};
    bool hasRet = (retType != GDEXTENSION_VARIANT_TYPE_NIL);
    if (hasRet) {
        retInfo.type = retType;
        retInfo.name = mkSN("");
        retInfo.class_name = mkSN(retClassName ? retClassName : "");
        retInfo.hint = 0;
        retInfo.hint_string = mkStr("");
        retInfo.usage = 6; // PROPERTY_USAGE_DEFAULT
    }

    std::vector<GDExtensionPropertyInfo> argInfos(args.size());
    std::vector<GDExtensionClassMethodArgumentMetadata> argMeta(args.size(), GDEXTENSION_METHOD_ARGUMENT_METADATA_NONE);
    for (size_t i = 0; i < args.size(); ++i) {
        argInfos[i].type = args[i].type;
        argInfos[i].name = mkSN(args[i].name);
        argInfos[i].class_name = mkSN(args[i].className ? args[i].className : "");
        argInfos[i].hint = 0;
        argInfos[i].hint_string = mkStr("");
        argInfos[i].usage = 6;
    }

    GDExtensionClassMethodInfo mi{};
    mi.name = &snMethod.raw;
    mi.method_userdata = userdata;
    mi.call_func = callFunc;
    mi.ptrcall_func = nullptr;
    mi.method_flags = GDEXTENSION_METHOD_FLAGS_DEFAULT;
    mi.has_return_value = hasRet ? 1 : 0;
    mi.return_value_info = hasRet ? &retInfo : nullptr;
    mi.return_value_metadata = GDEXTENSION_METHOD_ARGUMENT_METADATA_NONE;
    mi.argument_count = static_cast<uint32_t>(args.size());
    mi.arguments_info = argInfos.empty() ? nullptr : argInfos.data();
    mi.arguments_metadata = argMeta.empty() ? nullptr : argMeta.data();
    mi.default_argument_count = 0;
    mi.default_arguments = nullptr;

    api().classdb_register_extension_class_method(api().library, &snClass.raw, &mi);
}

} // namespace gdmini
