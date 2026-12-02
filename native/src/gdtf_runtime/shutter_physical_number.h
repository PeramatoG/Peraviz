#pragma once

// Locale-independent GDTF physical-value parsing. Apple's libc++ floating-point
// std::from_chars is unavailable for deployment targets older than macOS 26.
#include <charconv>
#include <cmath>
#include <locale>
#include <sstream>
#include <string>
#include <string_view>
#include <system_error>

namespace peraviz::gdtf_runtime {

inline bool parse_shutter_physical_number(std::string_view text, double &out) {
    if (text.empty()) return false;
    if (text.front() == '+') text.remove_prefix(1);
    if (text.empty()) return false;
    // The full GDTF numeric spelling must be ASCII decimal (including an
    // optional exponent). This also avoids platform-specific iostream
    // acceptance of suffixes, whitespace, separators or non-finite tokens.
    size_t i = 0;
    if (text[i] == '-') ++i;
    size_t digits = 0;
    while (i < text.size() && text[i] >= '0' && text[i] <= '9') { ++digits; ++i; }
    if (i < text.size() && text[i] == '.') {
        ++i;
        while (i < text.size() && text[i] >= '0' && text[i] <= '9') { ++digits; ++i; }
    }
    if (digits == 0) return false;
    if (i < text.size() && (text[i] == 'e' || text[i] == 'E')) {
        ++i;
        if (i < text.size() && (text[i] == '+' || text[i] == '-')) ++i;
        const size_t exp_start = i;
        while (i < text.size() && text[i] >= '0' && text[i] <= '9') ++i;
        if (i == exp_start) return false;
    }
    if (i != text.size()) return false;
    double parsed = 0.0;
#if defined(__APPLE__) || defined(PERAVIZ_FORCE_PORTABLE_MVR_FLOAT_IO)
    // Classic locale prevents global/user decimal settings from changing GDTF
    // attribute interpretation. noskipws and full consumption reject junk.
    std::istringstream stream{std::string(text)};
    stream.imbue(std::locale::classic());
    stream >> std::noskipws >> parsed;
    if (stream.fail() || !std::isfinite(parsed)) return false;
    if (stream.peek() != std::char_traits<char>::eof()) return false;
#else
    const auto result = std::from_chars(text.data(), text.data() + text.size(),
                                        parsed, std::chars_format::general);
    if (result.ec != std::errc() || result.ptr != text.data() + text.size() ||
        !std::isfinite(parsed)) return false;
#endif
    out = parsed;
    return true;
}

} // namespace peraviz::gdtf_runtime
