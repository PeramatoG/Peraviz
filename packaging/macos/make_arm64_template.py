#!/usr/bin/env python3
"""Build a Godot macOS ARM64 release template from official Universal 2 templates.

Godot 4.7.1's macOS exporter looks for godot_macos_release.arm64 when the
architecture is arm64. The official macos.zip only supplies
godot_macos_release.universal, so a single-architecture export needs a custom
template. Keep the original template metadata, directory structure, symlinks,
and resource files; replace only the requested executable with its ARM64 slice.

This is a build-time transform, not a bundled fork of Godot. Never commit the
resulting template binaries to the repository.
"""
from __future__ import annotations

import argparse
from copy import copy
from pathlib import Path
import shutil
import subprocess
import tempfile
from zipfile import ZIP_DEFLATED, ZipFile


OFFICIAL = "Contents/MacOS/godot_macos_release.universal"
THIN = "Contents/MacOS/godot_macos_release.arm64"


def build_template(source: Path, destination: Path) -> None:
    if source.resolve() == destination.resolve():
        raise ValueError("Source and destination template ZIPs must differ")
    if not source.is_file():
        raise FileNotFoundError(source)

    destination.parent.mkdir(parents=True, exist_ok=True)
    with ZipFile(source, "r") as original:
        all_names = original.namelist()
        matches = [name for name in all_names if name.endswith("/" + OFFICIAL)]
        if len(matches) != 1:
            raise RuntimeError(
                f"Expected exactly one {OFFICIAL} in the official template, "
                f"got {matches!r}"
            )
        old_name = matches[0]
        new_name = old_name[: -len(OFFICIAL)] + THIN
        if new_name in all_names:
            raise RuntimeError(f"Destination binary already exists: {new_name}")

        with tempfile.TemporaryDirectory(prefix="peraviz-macos-arm64-") as tmp:
            src = Path(tmp) / "godot-universal"
            thin = Path(tmp) / "godot-arm64"
            with original.open(old_name) as input_binary, src.open("wb") as output_binary:
                shutil.copyfileobj(input_binary, output_binary, 1024 * 1024)

            subprocess.run(
                ["lipo", "-thin", "arm64", str(src), "-output", str(thin)],
                check=True,
            )
            archs = subprocess.check_output(
                ["lipo", "-archs", str(thin)], text=True
            ).strip()
            if archs != "arm64" or thin.stat().st_size == 0:
                raise RuntimeError(f"Generated template is not ARM64: {archs!r}")

            with ZipFile(destination, "w", allowZip64=True) as output:
                for original_info in original.infolist():
                    name = original_info.filename
                    output_info = copy(original_info)
                    if name == old_name:
                        output_info.filename = new_name
                        output_info.compress_type = ZIP_DEFLATED
                        with thin.open("rb") as input_binary, output.open(
                            output_info, "w", force_zip64=True
                        ) as output_binary:
                            shutil.copyfileobj(input_binary, output_binary, 1024 * 1024)
                    elif original_info.is_dir():
                        output.writestr(output_info, b"")
                    else:
                        with original.open(original_info) as input_file, output.open(
                            output_info, "w", force_zip64=True
                        ) as output_file:
                            shutil.copyfileobj(input_file, output_file, 1024 * 1024)

    with ZipFile(destination, "r") as generated:
        if new_name not in generated.namelist() or old_name in generated.namelist():
            raise RuntimeError("The generated archive does not select the ARM64 binary")
        # CRC validation ensures we did not corrupt non-executable template files.
        corrupted = generated.testzip()
        if corrupted:
            raise RuntimeError(f"Corrupted custom template entry: {corrupted}")
    print(f"Godot ARM64 release template: {destination} ({archs})")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("official_macos_zip", type=Path)
    parser.add_argument("custom_arm64_zip", type=Path)
    args = parser.parse_args()
    build_template(args.official_macos_zip, args.custom_arm64_zip)
