#!/usr/bin/env python3
"""Measure a beam-aperture audit capture using its paired blackout and probes."""
import argparse
import json
import math
from pathlib import Path

from PIL import Image


def linear(value):
    rgb = value / 255
    return rgb / 12.92 if rgb <= .04045 else ((rgb + .055) / 1.055) ** 2.4


def luminance(image, x, y):
    rgb = image.getpixel((x, y))
    return sum(weight * linear(value) for weight, value in zip((.2126, .7152, .0722), rgb))


def sample(image, x, y):
    x -= .5
    y -= .5
    left, top = math.floor(x), math.floor(y)
    if left < 0 or top < 0 or left + 1 >= image.width or top + 1 >= image.height:
        return math.nan
    dx, dy = x - left, y - top
    return sum(luminance(image, left + i, top + j) * wx * wy
               for i, wx in enumerate((1 - dx, dx))
               for j, wy in enumerate((1 - dy, dy)))


def contour_fraction(samples, level):
    """Measure diameter as a fraction of projected support, from the lit center."""
    middle = len(samples) // 2

    def extent(side):
        for i, current in enumerate(side[1:], 1):
            if current < level:
                previous = side[i - 1]
                return (i - 1 + (previous - level) / (previous - current)) / middle
        return 1.0

    return (extent(samples[middle:]) + extent(samples[middle::-1])) / 2


def differential_luma(directory, capture, x, y):
    with Image.open(directory / f"{capture}.png") as lit, Image.open(directory / f"{capture}-blackout.png") as dark:
        return sample(lit.convert("RGB"), x, y) - sample(dark.convert("RGB"), x, y)


def measure(directory, capture):
    lit = Image.open(directory / f"{capture}.png").convert("RGB")
    dark = Image.open(directory / f"{capture}-blackout.png").convert("RGB")
    rows = json.loads((directory / "probes.json").read_text())[capture]
    result = {}
    for distance, path in rows.items():
        values = [max(sample(lit, *xy) - sample(dark, *xy), 0.0) for xy in path]
        center = values[len(values) // 2]
        if center < .002 or not all(map(math.isfinite, values)):
            continue
        result[distance] = {"center_luma": round(center, 4), "contours": [
            round(contour_fraction(values, ratio * center), 3) for ratio in (.5, .2, .1)
        ]}
    return result


def compare(directory, baseline):
    """Check the reference Forward+ view, including far-field and hard controls."""
    for distance in ("0.015", "0.045", "0.085"):
        for capture in ("array-side-0.00", "array-side-0.50", "array-oblique-0.50"):
            old = measure(baseline, capture)[distance]
            new = measure(directory, capture)[distance]
            assert .95 <= new["center_luma"] / old["center_luma"] <= 1.05, (capture, distance, old, new)
            assert all(a - b >= .12 for a, b in zip(new["contours"], old["contours"])), (capture, distance, old, new)
            assert new["contours"][-1] < .99, (capture, distance, new)
    for distance in ("2.8", "5.0"):
        old = measure(baseline, "array-far-0.00")[distance]
        new = measure(directory, "array-far-0.00")[distance]
        assert all(abs(a - b) <= .035 for a, b in zip(new["contours"], old["contours"])), (distance, old, new)
    for kind in ("spot", "gobo", "washgobo", "rectangle"):
        capture = f"{kind}-side-0.50.png"
        with Image.open(directory / capture) as new, Image.open(baseline / capture) as old:
            assert new.tobytes() == old.tobytes(), capture
    for width in ("0.00", "0.50"):
        capture = f"array-oblique-{width}"
        open_path = differential_luma(directory, capture, 254.5, 172.5)
        obstructed = differential_luma(directory, capture + "-obstacle", 254.5, 172.5)
        assert open_path > .20 and obstructed < .02, (capture, open_path, obstructed)
    for view in ("inside", "front"):
        assert differential_luma(directory, f"array-{view}-0.50", 500.5, 250.5) > .15, view
    print("Finite-aperture Forward+ comparison passed")



def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("directory", type=Path)
    parser.add_argument("capture", nargs="*")
    parser.add_argument("--compare", type=Path, dest="baseline")
    args = parser.parse_args()
    if args.baseline is not None:
        compare(args.directory, args.baseline)
    for capture in args.capture:
        print(capture, json.dumps(measure(args.directory, capture)))


if __name__ == "__main__":
    main()
