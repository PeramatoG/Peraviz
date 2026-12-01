#!/usr/bin/env python3
"""Build a repeatable truss and eight RGB/gobo fixtures for the appearance audit."""

from pathlib import Path
from tempfile import TemporaryDirectory
import sys
import uuid
from xml.etree import ElementTree as ET
from zipfile import ZIP_DEFLATED, ZipFile

from generate_presentation_lifecycle_fixture import generate as generate_lights
from generate_selection_preview import generate as generate_truss


def identity(name: str) -> str:
    """Assign the same canonical UUID on each run."""
    return str(uuid.uuid5(uuid.NAMESPACE_URL, f"peraviz:appearance-audit:{name}"))


def generate(output: Path) -> None:
    """Use production import for the truss, placements, patch and fixtures."""
    document = ET.Element("GeneralSceneDescription", verMajor="1", verMinor="6")
    layers = ET.SubElement(ET.SubElement(document, "Scene"), "Layers")
    layer = ET.SubElement(layers, "Layer", uuid=identity("layer"), name="Lighting")
    children = ET.SubElement(layer, "ChildList")
    for row in range(2):
        z = -2000 if row == 0 else 2000
        truss = ET.SubElement(children, "Truss", uuid=identity(f"truss-{row}"), name=f"Truss {row + 1}")
        ET.SubElement(truss, "Matrix").text = f"{{1,0,0}}{{0,1,0}}{{0,0,1}}{{0,{z},3900}}"
        ET.SubElement(ET.SubElement(truss, "Geometries"), "Geometry3D", fileName="truss.3ds")
        for column, x in enumerate((-3200, -1100, 1100, 3200)):
            index = row * 4 + column
            fixture = ET.SubElement(children, "Fixture", uuid=identity(f"fixture-{index}"), name=f"Spot {index + 1}")
            ET.SubElement(fixture, "Matrix").text = f"{{1,0,0}}{{0,1,0}}{{0,0,1}}{{{x},{z},3600}}"
            ET.SubElement(fixture, "GDTFSpec").text = "lifecycle.gdtf"
            ET.SubElement(fixture, "GDTFMode").text = "Main"
            ET.SubElement(ET.SubElement(fixture, "Addresses"), "Address").text = str(1 + 8 * index)
    with TemporaryDirectory() as temporary:
        temporary = Path(temporary)
        generate_lights(temporary / "lights.mvr")
        generate_truss(temporary / "truss.mvr")
        with ZipFile(temporary / "lights.mvr") as lights, ZipFile(temporary / "truss.mvr") as truss:
            with ZipFile(output, "w", ZIP_DEFLATED) as archive:
                archive.writestr("GeneralSceneDescription.xml", ET.tostring(document))
                archive.writestr("lifecycle.gdtf", lights.read("lifecycle.gdtf"))
                archive.writestr("truss.3ds", truss.read("truss.3ds"))


if __name__ == "__main__":
    generate(Path(sys.argv[1]))
