#pragma once

#include <cctype>
#include <cstdio>
#include <fstream>
#include <map>
#include <sstream>
#include <string>
#include <vector>

namespace ll {

struct JsonVal {
    enum Type { Null, Bool, Number, String, Array, Object };
    Type type = Null;
    bool b = false;
    double num = 0.0;
    std::string str;
    std::vector<JsonVal> arr;
    std::map<std::string, JsonVal> obj;

    static JsonVal makeNull() { return JsonVal{}; }
    static JsonVal makeBool(bool v) { JsonVal j; j.type = Bool; j.b = v; return j; }
    static JsonVal makeNum(double v) { JsonVal j; j.type = Number; j.num = v; return j; }
    static JsonVal makeStr(std::string v) { JsonVal j; j.type = String; j.str = std::move(v); return j; }
    static JsonVal makeArr() { JsonVal j; j.type = Array; return j; }
    static JsonVal makeObj() { JsonVal j; j.type = Object; return j; }

    const JsonVal* get(const std::string& key) const {
        if (type != Object) return nullptr;
        auto it = obj.find(key);
        return (it != obj.end()) ? &it->second : nullptr;
    }
    std::string getStr(const std::string& key, const std::string& def = "") const {
        const auto* v = get(key);
        return (v && v->type == String) ? v->str : def;
    }
    double getNum(const std::string& key, double def = 0.0) const {
        const auto* v = get(key);
        return (v && v->type == Number) ? v->num : def;
    }
    int getInt(const std::string& key, int def = 0) const {
        return static_cast<int>(getNum(key, static_cast<double>(def)) + (getNum(key, 0.0) >= 0 ? 0.5 : -0.5));
    }
    bool getBool(const std::string& key, bool def = false) const {
        const auto* v = get(key);
        return (v && v->type == Bool) ? v->b : def;
    }

    static std::string escape(const std::string& s) {
        std::string out = "\"";
        for (char c : s) {
            if (c == '\"') out += "\\\"";
            else if (c == '\\') out += "\\\\";
            else if (c == '\n') out += "\\n";
            else if (c == '\r') out += "\\r";
            else if (c == '\t') out += "\\t";
            else out += c;
        }
        out += "\"";
        return out;
    }

    std::string dump(int indent = 0) const {
        std::string pad(indent, ' ');
        switch (type) {
        case Null: return "null";
        case Bool: return b ? "true" : "false";
        case Number: {
            char buf[64];
            if (std::abs(num - static_cast<long long>(num)) < 1e-7)
                std::snprintf(buf, sizeof(buf), "%lld", static_cast<long long>(num));
            else
                std::snprintf(buf, sizeof(buf), "%.6g", num);
            return buf;
        }
        case String: return escape(str);
        case Array: {
            if (arr.empty()) return "[]";
            std::string out = "[\n";
            for (size_t i = 0; i < arr.size(); ++i) {
                out += std::string(indent + 2, ' ') + arr[i].dump(indent + 2);
                if (i + 1 < arr.size()) out += ",";
                out += "\n";
            }
            return out + pad + "]";
        }
        case Object: {
            if (obj.empty()) return "{}";
            std::string out = "{\n";
            size_t idx = 0;
            for (const auto& kv : obj) {
                out += std::string(indent + 2, ' ') + escape(kv.first) + ": " + kv.second.dump(indent + 2);
                if (++idx < obj.size()) out += ",";
                out += "\n";
            }
            return out + pad + "}";
        }
        }
        return "null";
    }
};

class JsonParser {
public:
    static bool parse(const std::string& src, JsonVal& out) {
        size_t pos = 0;
        skipWs(src, pos);
        if (!parseVal(src, pos, out)) return false;
        skipWs(src, pos);
        return true;
    }

    static bool loadFile(const std::string& path, JsonVal& out) {
        std::ifstream ifs(path, std::ios::binary);
        if (!ifs) return false;
        std::ostringstream ss;
        ss << ifs.rdbuf();
        return parse(ss.str(), out);
    }

    static bool saveFile(const std::string& path, const JsonVal& val) {
        std::ofstream ofs(path, std::ios::binary);
        if (!ofs) return false;
        ofs << val.dump(0) << "\n";
        return ofs.good();
    }

private:
    static void skipWs(const std::string& s, size_t& pos) {
        while (pos < s.size() && (s[pos] == ' ' || s[pos] == '\t' || s[pos] == '\n' || s[pos] == '\r'))
            ++pos;
    }
    static bool parseVal(const std::string& s, size_t& pos, JsonVal& out) {
        skipWs(s, pos);
        if (pos >= s.size()) return false;
        char c = s[pos];
        if (c == '{') return parseObj(s, pos, out);
        if (c == '[') return parseArr(s, pos, out);
        if (c == '\"') {
            std::string str;
            if (!parseStr(s, pos, str)) return false;
            out = JsonVal::makeStr(std::move(str));
            return true;
        }
        if (c == 't' && s.compare(pos, 4, "true") == 0) { pos += 4; out = JsonVal::makeBool(true); return true; }
        if (c == 'f' && s.compare(pos, 5, "false") == 0) { pos += 5; out = JsonVal::makeBool(false); return true; }
        if (c == 'n' && s.compare(pos, 4, "null") == 0) { pos += 4; out = JsonVal::makeNull(); return true; }
        if (c == '-' || std::isdigit(static_cast<unsigned char>(c))) {
            size_t start = pos;
            if (s[pos] == '-') ++pos;
            while (pos < s.size() && (std::isdigit(static_cast<unsigned char>(s[pos])) || s[pos] == '.' || s[pos] == 'e' || s[pos] == 'E' || s[pos] == '+' || s[pos] == '-'))
                ++pos;
            out = JsonVal::makeNum(std::stod(s.substr(start, pos - start)));
            return true;
        }
        return false;
    }
    static bool parseStr(const std::string& s, size_t& pos, std::string& out) {
        if (s[pos] != '\"') return false;
        ++pos;
        out.clear();
        while (pos < s.size()) {
            char c = s[pos++];
            if (c == '\"') return true;
            if (c == '\\' && pos < s.size()) {
                char e = s[pos++];
                if (e == 'n') out += '\n';
                else if (e == 'r') out += '\r';
                else if (e == 't') out += '\t';
                else out += e;
            } else {
                out += c;
            }
        }
        return false;
    }
    static bool parseArr(const std::string& s, size_t& pos, JsonVal& out) {
        ++pos;
        out = JsonVal::makeArr();
        skipWs(s, pos);
        if (pos < s.size() && s[pos] == ']') { ++pos; return true; }
        while (pos < s.size()) {
            JsonVal elem;
            if (!parseVal(s, pos, elem)) return false;
            out.arr.push_back(std::move(elem));
            skipWs(s, pos);
            if (pos < s.size() && s[pos] == ']') { ++pos; return true; }
            if (pos >= s.size() || s[pos] != ',') return false;
            ++pos;
        }
        return false;
    }
    static bool parseObj(const std::string& s, size_t& pos, JsonVal& out) {
        ++pos;
        out = JsonVal::makeObj();
        skipWs(s, pos);
        if (pos < s.size() && s[pos] == '}') { ++pos; return true; }
        while (pos < s.size()) {
            skipWs(s, pos);
            std::string key;
            if (!parseStr(s, pos, key)) return false;
            skipWs(s, pos);
            if (pos >= s.size() || s[pos] != ':') return false;
            ++pos;
            JsonVal val;
            if (!parseVal(s, pos, val)) return false;
            out.obj[std::move(key)] = std::move(val);
            skipWs(s, pos);
            if (pos < s.size() && s[pos] == '}') { ++pos; return true; }
            if (pos >= s.size() || s[pos] != ',') return false;
            ++pos;
        }
        return false;
    }
};

} // namespace ll
