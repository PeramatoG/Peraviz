#include "document/mvr_transform.h"
#include "gdtf_runtime/shutter_physical_number.h"

#include <cmath>
#include <iostream>
#include <limits>
#include <locale>
#include <string>

namespace {
struct CommaDecimal : std::numpunct<char> {
    char do_decimal_point() const override { return ','; }
};

bool check(bool good, const char *why) {
    if (!good) std::cerr << "MVR transform float portability: " << why << "\n";
    return good;
}
} // namespace

int main() {
    using namespace peraviz::document;

    const auto original = read_placement(
        "{0.1,2.5,-3e-7}{0,1,0}{0,0,1}{123456789.12345679,0,1e-20}");
    if (!check(original.has_value(), "valid decimal coordinates must parse")) return 1;

    const std::locale old = std::locale::global(
        std::locale(std::locale::classic(), new CommaDecimal));
    std::string encoded;
    for (const Axis3 &column : original->columns) encoded += write_column(column);
    const auto reopened = read_placement(encoded);
    // GDTF's shutter PhysicalFrom/To must obey the same ASCII decimal
    // contract even when the process locale uses a comma decimal separator.
    double shutter_value = 0.0;
    bool shutter_ok = peraviz::gdtf_runtime::parse_shutter_physical_number("+1.25e-2", shutter_value);
    const bool shutter_precision = peraviz::gdtf_runtime::parse_shutter_physical_number(
        "1.0000000000000002", shutter_value) &&
        shutter_value == std::nextafter(1.0, 2.0);
    std::locale::global(old);
    if (!check(shutter_ok && shutter_precision,
               "GDTF floating shutter attributes must use locale-independent exact decimal parsing")) return 1;
    if (!check(reopened && *reopened == *original,
               "round-trip doubles must survive a comma-decimal global locale")) return 1;
    if (!check(encoded.find(',') != std::string::npos && encoded.find("0.1") != std::string::npos,
               "canonical MVR matrices use ASCII dot decimals and comma separators")) return 1;

    const Axis3 exact = {std::nextafter(1.0, 2.0), -0.0, 1e30};
    const std::string exact_text = write_column(exact);
    const auto exact_placement = read_placement(
        exact_text + "{0,1,0}{0,0,1}{0,0,0}");
    if (!check(exact_placement && exact_placement->columns[0][0] == exact[0] &&
               exact_placement->columns[0][1] == 0.0 &&
               exact_placement->columns[0][2] == exact[2],
               "format must retain distinct adjacent doubles and normalized zeros")) return 1;

    for (const char *bad : {
             "{1,2,3}{0,1,0}{0,0,1}{NaN,0,0}",
             "{1,2,3}{0,1,0}{0,0,1}{Infinity,0,0}",
             "{1,2,3}{0,1,0}{0,0,1}{1e31,0,0}",
             "{1,2,3}{0,1,0}{0,0,1}{1x,0,0}",
             "{1,2,3}{0,1,0}{0,0,1}{1,2}",
             "{1,2,3}{0,1,0}{0,0,1}{1,2,3}extra"
         }) {
        if (!check(!read_placement(bad).has_value(), "invalid MVR matrix must reject")) return 1;
    }

    for (const char *bad : { "", " ", " 1.5", "1.5 ", "1.5x", "1,5", "1e500", "nan", "inf", "++2.5" }) {
        double physical = 42.0;
        const bool accepted = peraviz::gdtf_runtime::parse_shutter_physical_number(bad, physical);
        if (accepted || physical != 42.0) {
            std::cerr << "Invalid GDTF attribute accepted or changed fallback: [" << bad
                      << "] accepted=" << accepted << " value=" << physical << "\n";
            return 1;
        }
    }
    double signed_zero = 1.0;
    if (!check(peraviz::gdtf_runtime::parse_shutter_physical_number("-0", signed_zero) &&
               signed_zero == 0.0,
               "Signed zero must remain a valid finite GDTF attribute")) return 1;

    std::cout << "MVR/GDTF portable floating-point parsing passed\n";
    return 0;
}
