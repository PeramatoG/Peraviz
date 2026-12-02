#include "document/mvr_transform.h"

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
    std::locale::global(old);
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

    std::cout << "MVR transform float portability passed\n";
    return 0;
}
