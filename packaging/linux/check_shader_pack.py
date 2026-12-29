#!/usr/bin/env python3
"""Verify the separate, unencrypted Godot shader and density resources."""
import argparse
import hashlib
from pathlib import Path
import struct

REQUIRED = (
    "scripts/shaders/custom_footprint.gdshader",
    "scripts/shaders/technical_clay.gdshader",
    "scripts/shaders/technical_lighting.gdshaderinc",
    "scripts/shaders/technical_highlights.gdshaderinc",
    "scripts/shaders/volumetric_beam.gdshader",
    "scripts/shaders/atmospheric_sampling.gdshaderinc",
    "scripts/shaders/atmospheric_extinction.gdshaderinc",
    "scripts/shaders/local_atmosphere.gdshaderinc",
    "scripts/shaders/local_atmosphere_profile.gdshaderinc",
    "scripts/shaders/local_atmosphere_fog.gdshader",
    "scripts/shaders/ground_fog_layer.gdshader",
    "resources/fake_smoke_density.res",
    "resources/atmospheric_density.res",
)


def inspect(pack_path, source, engine_version):
    expected_engine = tuple(map(int, engine_version.split(".")[:2]))
    with pack_path.open("rb") as pack:
        magic, pack_version, major, minor, _, flags, payload, directory = struct.unpack(
            "<4s5I2Q", pack.read(40)
        )
        if (magic, pack_version, major, minor) != (b"GDPC", 4, *expected_engine) or flags & ~2:
            raise ValueError(f"Expected an unencrypted, separate Godot {engine_version} V4 pack")
        pack.seek(directory)
        count, = struct.unpack("<I", pack.read(4))
        entries = {}
        for _ in range(count):
            length, = struct.unpack("<I", pack.read(4))
            name = pack.read(length).rstrip(b"\0").decode().removeprefix("res://")
            offset, size, _, entry_flags = struct.unpack("<QQ16sI", pack.read(36))
            if name in REQUIRED:
                if entry_flags or name in entries:
                    raise ValueError(f"Unexpected entry flags or duplicate for {name}")
                entries[name] = (offset, size)
        for name in REQUIRED:
            if name not in entries:
                raise ValueError(f"Missing packaged resource {name}")
            offset, size = entries[name]
            pack.seek(payload + offset)
            archived = pack.read(size)
            if name == "resources/atmospheric_density.res" and hashlib.sha256(archived).hexdigest() != (
                "70aba607c24fef21e3fce06b4034955d538cea665aa17295a026839b9a350574"
            ):
                raise ValueError("Expected the preview-safe 512 x 586 density atlas")
            if archived != (source / name).read_bytes():
                raise ValueError(f"Packaged bytes differ for {name}")
            print(f"{hashlib.sha256(archived).hexdigest()}  {name}")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("pack", type=Path)
    parser.add_argument("--source", type=Path, default=Path.cwd())
    parser.add_argument("--engine-version", required=True)
    args = parser.parse_args()
    inspect(args.pack, args.source, args.engine_version)
