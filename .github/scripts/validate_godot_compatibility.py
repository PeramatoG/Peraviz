#!/usr/bin/env python3
"""Read the pinned Godot contract and check its build and packaging consumers."""

import argparse
import os
from pathlib import Path
import re
import sys


ROOT = Path(__file__).resolve().parents[2]
CONTRACT = ROOT / "native/cmake/GodotCompatibility.cmake"
WORKFLOWS = ("ci-tests", "package-windows", "package-linux-appimage", "package-macos26")


def read_contract() -> dict[str, str]:
    """Read the focused CMake contract without evaluating arbitrary CMake code."""
    values = dict(re.findall(r'^set\((PERAVIZ_[A-Z_]+) "([^"]+)"\)$', CONTRACT.read_text(), re.MULTILINE))
    required = {
        "PERAVIZ_GODOT_RUNTIME_VERSION",
        "PERAVIZ_GODOT_API_VERSION",
        "PERAVIZ_GODOT_CPP_REVISION",
        "PERAVIZ_GDEXTENSION_COMPATIBILITY_MINIMUM",
    }
    if values.keys() != required:
        raise ValueError(f"Unexpected compatibility keys: {sorted(values)}")
    if not re.fullmatch(r"[0-9a-f]{40}", values["PERAVIZ_GODOT_CPP_REVISION"]):
        raise ValueError("godot-cpp revision must be an immutable 40-character commit SHA")
    for key in required - {"PERAVIZ_GODOT_CPP_REVISION"}:
        if not re.fullmatch(r"\d+\.\d+(?:\.\d+)?", values[key]):
            raise ValueError(f"{key} must name a numeric stable version")
    runtime, api, minimum = (version_tuple(values[key]) for key in
                             ("PERAVIZ_GODOT_RUNTIME_VERSION", "PERAVIZ_GODOT_API_VERSION",
                              "PERAVIZ_GDEXTENSION_COMPATIBILITY_MINIMUM"))
    if not api <= minimum <= runtime:
        raise ValueError("The binding API, extension minimum and reference editor must be in ascending order")
    return values


def version_tuple(version: str) -> tuple[int, ...]:
    return tuple(int(part) for part in version.split(".")) + (0,) * (2 - version.count("."))


def verify_engine(version: str, expected: str) -> None:
    if not version.strip().startswith(expected + ".stable.official."):
        raise ValueError(f"Requires official Godot {expected} stable, got {version.strip()}")


def require(pattern: str, path: str, description: str) -> None:
    if not re.search(pattern, (ROOT / path).read_text(), re.MULTILINE):
        raise ValueError(f"{path} does not declare {description}")


def validate(contract: dict[str, str]) -> None:
    runtime = contract["PERAVIZ_GODOT_RUNTIME_VERSION"]
    features = re.escape(".".join(runtime.split(".")[:2]))
    api = re.escape(contract["PERAVIZ_GODOT_API_VERSION"])
    minimum = re.escape(contract["PERAVIZ_GDEXTENSION_COMPATIBILITY_MINIMUM"])
    require(rf'^config/features=.*"{features}"', "project.godot", f"Godot editor feature version {features}")
    require(rf'^compatibility_minimum = "{minimum}"$', "peraviz.gdextension", f"minimum Godot {minimum}")
    require(rf'Godot runtime/editor:\*\* {re.escape(runtime)} stable', "README.md", f"runtime {runtime}")
    require(rf'GDExtension API:\*\* Godot {api}', "README.md", f"API {api}")
    require(r'GODOTCPP_API_VERSION.*PERAVIZ_GODOT_API_VERSION', "native/CMakeLists.txt", "explicit godot-cpp API selection")
    require(r'GIT_TAG \$\{PERAVIZ_GODOT_CPP_REVISION\}', "native/CMakeLists.txt", "pinned godot-cpp revision")
    for workflow in WORKFLOWS:
        path = f".github/workflows/{workflow}.yml"
        require(r'validate_godot_compatibility\.py --github-env', path, "shared Godot environment")
        require(r'validate_godot_compatibility\.py --verify-engine', path, "verification of the downloaded editor")
        require(r'\bGODOT_RELEASE_URL\b', path, "derived Godot download URL")
        if workflow != "ci-tests":
            require(r'\bGODOT_TEMPLATE_VERSION\b', path, "derived export-template version")
            require(r'\bversion\.txt\b', path, "verification of the export-template manifest")
        content = (ROOT / path).read_text()
        if re.search(r'GODOT_VERSION:\s*[\'"]?\d|\.tools/godot-\d|releases/download/\d[^\s]+-stable', content):
            raise ValueError(f"{path} hardcodes a Godot release")


def write_github_env(runtime: str) -> None:
    tag = runtime + "-stable"
    variables = {
        "GODOT_VERSION": runtime,
        "GODOT_PREFIX": "Godot_v" + tag,
        "GODOT_RELEASE_URL": "https://github.com/godotengine/godot-builds/releases/download/" + tag,
        "GODOT_TEMPLATE_VERSION": runtime + ".stable",
        "GODOT_DIR": ".tools/godot-" + runtime,
    }
    with Path(os.environ["GITHUB_ENV"]).open("a", encoding="utf-8", newline="\n") as output:
        for key, value in variables.items():
            output.write(f"{key}={value}\n")


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    mode = parser.add_mutually_exclusive_group()
    mode.add_argument("--github-env", action="store_true")
    mode.add_argument("--runtime", action="store_true", help="Print the pinned editor version only")
    mode.add_argument("--verify-engine", metavar="VERSION", help="Verify the output of godot --version")
    args = parser.parse_args()
    try:
        contract = read_contract()
        runtime = contract["PERAVIZ_GODOT_RUNTIME_VERSION"]
        if args.runtime:
            print(runtime)
        elif args.verify_engine is not None:
            verify_engine(args.verify_engine, runtime)
        else:
            validate(contract)
            if args.github_env:
                write_github_env(runtime)
            print(f"[godot-compatibility] runtime={runtime} api={contract['PERAVIZ_GODOT_API_VERSION']} "
                  f"godot-cpp={contract['PERAVIZ_GODOT_CPP_REVISION']} "
                  f"minimum={contract['PERAVIZ_GDEXTENSION_COMPATIBILITY_MINIMUM']}")
    except (OSError, KeyError, ValueError) as error:
        print(f"[godot-compatibility] {error}", file=sys.stderr)
        return 1
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
