#pragma once

#include <algorithm>
#include <array>
#include <charconv>
#include <cmath>
#include <limits>
#include <iomanip>
#include <locale>
#include <sstream>
#include <optional>
#include <string>
#include <string_view>

namespace peraviz::document {

using Axis3 = std::array<double, 3>;
struct Placement {
    // MVR's basis columns and origin in millimetres.
    std::array<Axis3, 4> columns{{{1,0,0}, {0,1,0}, {0,0,1}, {0,0,0}}};
    bool operator==(const Placement &other) const { return columns == other.columns; }
};
struct MatrixValue {
    Placement matrix;
    bool present = false;
    bool operator==(const MatrixValue &other) const { return matrix == other.matrix && present == other.present; }
};

// Reads the complete MVR Matrix grammar without silently substituting identity.
inline std::optional<Placement> read_placement(std::string_view text) {
    Placement matrix;
    auto skip = [&] {
        while (!text.empty() && std::string_view(" \t\r\n").find(text.front()) != std::string_view::npos)
            text.remove_prefix(1);
    };
    auto consume = [&](char delimiter) {
        skip();
        if (text.empty() || text.front() != delimiter) return false;
        text.remove_prefix(1);
        return true;
    };
    for (auto &column : matrix.columns) {
        if (!consume('{')) return {};
        for (int axis = 0; axis < 3; ++axis) {
            skip();
            if (text.empty()) return {};
            if (text.front() == '+') text.remove_prefix(1);
            // Apple's libc++ floating-point from_chars requires macOS 26.
            // Keep the native library deployable to older macOS versions.
#if defined(__APPLE__) || defined(PERAVIZ_FORCE_PORTABLE_MVR_FLOAT_IO)
            std::istringstream number_stream{std::string(text)};
            number_stream.imbue(std::locale::classic());
            number_stream >> std::noskipws >> column[axis];
            if (number_stream.fail() || !std::isfinite(column[axis]) || std::abs(column[axis]) > 1e30)
                return {};
            const size_t consumed = number_stream.eof()
                ? text.size()
                : static_cast<size_t>(number_stream.tellg());
            if (consumed == 0) return {};
            text.remove_prefix(consumed);
#else
            const auto end = text.data() + text.size();
            const auto result = std::from_chars(text.data(), end, column[axis]);
            if (result.ec != std::errc() || !std::isfinite(column[axis]) || std::abs(column[axis]) > 1e30)
                return {};
            text.remove_prefix(result.ptr - text.data());
#endif
            if (!consume(axis == 2 ? '}' : ',')) return {};
        }
    }
    skip();
    return text.empty() ? std::optional<Placement>(matrix) : std::nullopt;
}

// Produces locale-independent, round-trip-safe decimal spelling.
inline std::string write_column(const Axis3 &column) {
#if defined(__APPLE__) || defined(PERAVIZ_FORCE_PORTABLE_MVR_FLOAT_IO)
    // Floating-point to_chars is only available from macOS 13.3. Use a
    // classic-locale stream with enough digits for exact double round-trips.
    std::ostringstream stream;
    stream.imbue(std::locale::classic());
    stream << std::setprecision(std::numeric_limits<double>::max_digits10) << '{';
    for (int i = 0; i < 3; ++i)
        stream << (column[i] == 0 ? 0.0 : column[i]) << (i == 2 ? '}' : ',');
    return stream.str();
#else
    std::string result = "{";
    for (int i = 0; i < 3; ++i) {
        char number[64];
        const auto value = column[i] == 0 ? 0 : column[i];
        const auto converted = std::to_chars(number, number + sizeof(number), value);
        result.append(number, converted.ptr);
        result += i == 2 ? '}' : ',';
    }
    return result;
#endif
}

// Combines basis columns as an affine vector transform.
inline Axis3 transform_vector(const Placement &m, const Axis3 &v) {
    Axis3 out{};
    for (int i = 0; i < 3; ++i)
        for (int j = 0; j < 3; ++j)
            out[i] += m.columns[j][i] * v[j];
    return out;
}

// Composes parent and local transforms in canonical MVR coordinates.
inline Placement compose(const Placement &a, const Placement &b) {
    Placement out;
    for (int i = 0; i < 4; ++i) out.columns[i] = transform_vector(a, b.columns[i]);
    for (int i = 0; i < 3; ++i) out.columns[3][i] += a.columns[3][i];
    return out;
}

// Computes the Euclidean scalar product of two columns.
inline double dot(const Axis3 &a, const Axis3 &b) { return a[0]*b[0] + a[1]*b[1] + a[2]*b[2]; }

// Computes a right-handed cross product in MVR coordinates.
inline Axis3 cross(const Axis3 &a, const Axis3 &b) {
    return {a[1]*b[2] - a[2]*b[1], a[2]*b[0] - a[0]*b[2], a[0]*b[1] - a[1]*b[0]};
}

// Rejects singular and ill-conditioned basis inversions rather than amplifying errors.
inline std::optional<Placement> inverse(const Placement &m) {
    const auto &c = m.columns;
    const std::array<Axis3, 3> rows{{cross(c[1],c[2]), cross(c[2],c[0]), cross(c[0],c[1])}};
    const double d = dot(c[0], rows[0]);
    const double largest = std::max({dot(c[0],c[0]), dot(c[1],c[1]), dot(c[2],c[2])});
    if (!std::isfinite(d) || std::abs(d) <= 1e-12 * largest * std::sqrt(largest)) return {};
    Placement out;
    for (int i = 0; i < 3; ++i) {
        for (int j = 0; j < 3; ++j) out.columns[i][j] = rows[j][i] / d;
        out.columns[3][i] = -dot(rows[i], c[3]) / d;
    }
    return out;
}

// Extracts a proper orthonormal frame; scale, shear and reflection stay in its residual.
inline std::optional<Placement> orientation(const Placement &m) {
    if (!inverse(m)) return {};
    Placement out;
    auto &x = out.columns[0], &y = out.columns[1];
    const double length_x = std::sqrt(dot(m.columns[0],m.columns[0]));
    for (int i = 0; i < 3; ++i) x[i] = m.columns[0][i] / length_x;
    const double projection = dot(x,m.columns[1]);
    for (int i = 0; i < 3; ++i) y[i] = m.columns[1][i] - projection*x[i];
    const double length_y = std::sqrt(dot(y,y));
    for (auto &value : y) value /= length_y;
    out.columns[2] = cross(x,y);
    return out;
}

constexpr double degrees = 57.2957795130823208768;

// Displays fixed-axis XYZ rotations, represented by Rz * Ry * Rx.
inline Axis3 euler_degrees(const Placement &m) {
    const auto &c = m.columns;
    const auto sy = std::hypot(c[0][0],c[0][1]);
    if (sy < 1e-12)
        return {std::atan2(-c[2][1],c[1][1])*degrees, std::atan2(-c[0][2],sy)*degrees, 0};
    return {std::atan2(c[1][2],c[2][2])*degrees, std::atan2(-c[0][2],sy)*degrees,
            std::atan2(c[0][1],c[0][0])*degrees};
}

// Builds the proper rotation in the same fixed-axis convention as Inspector extraction.
inline Placement rotation(const Axis3 &euler) {
    const double x=euler[0]/degrees, y=euler[1]/degrees, z=euler[2]/degrees;
    const double a=std::cos(x), b=std::sin(x), c=std::cos(y), d=std::sin(y), e=std::cos(z), f=std::sin(z);
    Placement out;
    out.columns[0] = {e*c, f*c, -d};
    out.columns[1] = {e*d*b-f*a, f*d*b+e*a, c*b};
    out.columns[2] = {e*d*a+f*b, f*d*a-e*b, c*a};
    return out;
}

// Builds a right-handed world rotation without an Euler round trip.
inline std::optional<Placement> axis_rotation(Axis3 axis, double radians) {
    const auto length=std::sqrt(dot(axis,axis));
    if (!std::isfinite(length) || length<1e-12 || !std::isfinite(radians)) return {};
    radians=std::remainder(radians,6.2831853071795864769);
    Placement out;
    if (std::abs(radians)<1e-10) return out;
    for (auto &value:axis) value/=length;
    const auto c=std::cos(radians), s=std::sin(radians);
    for (int i=0;i<3;++i) {
        const auto perpendicular=cross(axis,out.columns[i]);
        for (int j=0;j<3;++j) out.columns[i][j]=(i==j?c:0)+axis[i]*axis[j]*(1-c)+perpendicular[j]*s;
    }
    return out;
}

// Bounds values before they cross the native float presentation boundary.
inline bool finite_placement(const Placement &m) {
    for (const auto &column : m.columns)
        for (double value : column)
            if (!std::isfinite(value) || std::abs(value) > 1e30) return false;
    return true;
}

// Preserves local column lengths, shear angles and determinant sign under a rigid edit.
inline bool same_shape(const Placement &a, const Placement &b) {
    if (!inverse(a) || !inverse(b)) return false;
    if (std::signbit(dot(a.columns[0],cross(a.columns[1],a.columns[2]))) !=
        std::signbit(dot(b.columns[0],cross(b.columns[1],b.columns[2])))) return false;
    for (int i = 0; i < 3; ++i) for (int j = i; j < 3; ++j) {
        const auto &x=a.columns, &y=b.columns;
        const double magnitude = std::sqrt(dot(x[i],x[i]) * dot(x[j],x[j]));
        if (std::abs(dot(x[i],x[j])-dot(y[i],y[j])) > 1e-9 * magnitude) return false;
    }
    return true;
}

} // namespace peraviz::document
