#!/usr/bin/env python3
"""Generate authored/default/invalid optical apertures for a native import."""
from __future__ import annotations

import io
import uuid
import zipfile
from pathlib import Path
import sys
from xml.etree import ElementTree as ET

from generate_presentation_lifecycle_fixture import lens_glb


CASES = [
    ("Spot", "Spot", "0.025"),
    ("Wash", "Wash", None),
    ("Fresnel", "Fresnel", "0"),
    ("PC", "PC", "-0.012"),
    ("Rectangle", "Rectangle", "0.075"),
    ("Malformed", "Wash", "0.05mm"),
    ("Nonfinite", "Wash", "NaN"),
    ("Emission", "Glow", "0.03"),
    ("None", "None", "0.04"),
]


def generate(target: Path) -> None:
    document = ET.Element("GeneralSceneDescription", verMajor="1", verMinor="6")
    layers = ET.SubElement(ET.SubElement(document, "Scene"), "Layers")
    layer = ET.SubElement(layers, "Layer", name="Aperture audit", uuid=str(uuid.UUID(int=1)))
    children = ET.SubElement(layer, "ChildList")
    with zipfile.ZipFile(target, "w", zipfile.ZIP_DEFLATED) as mvr:
        for index, (case, beam_type, token) in enumerate(CASES):
            fixture = ET.SubElement(children, "Fixture", name=case, uuid=str(uuid.UUID(int=index + 2)))
            ET.SubElement(fixture, "Matrix").text = f"{{1,0,0}}{{0,1,0}}{{0,0,1}}{{{index * 750},0,1250}}"
            ET.SubElement(fixture, "GDTFSpec").text = case + ".gdtf"
            ET.SubElement(fixture, "GDTFMode").text = "Main"
            ET.SubElement(ET.SubElement(fixture, "Addresses"), "Address").text = str(index + 1)
            radius = f' BeamRadius="{token}"' if token is not None else ""
            xml = f"""<GDTF DataVersion="1.2"><FixtureType Name="{case}">
              <Models><Model Name="Lens" File="lens" Length="0.1" Width="0.1" Height="0.01"/></Models>
              <Geometries><Geometry Name="Root"><Beam Name="Lens" Model="Lens" LuminousFlux="500"
                BeamAngle="26" FieldAngle="42" BeamType="{beam_type}"{radius}/></Geometry></Geometries>
              <DMXModes><DMXMode Name="Main" Geometry="Root"><DMXChannels>
              <DMXChannel Offset="1" Geometry="Lens"><LogicalChannel Attribute="Dimmer">
              <ChannelFunction Attribute="Dimmer" DMXFrom="0" Default="0" PhysicalFrom="0" PhysicalTo="1"/>
              </LogicalChannel></DMXChannel></DMXChannels></DMXMode></DMXModes></FixtureType></GDTF>"""
            buffer = io.BytesIO()
            with zipfile.ZipFile(buffer, "w", zipfile.ZIP_DEFLATED) as gdtf:
                gdtf.writestr("description.xml", xml)
                gdtf.writestr("models/gltf/lens.glb", lens_glb(simple_opaque=True))
            mvr.writestr(case + ".gdtf", buffer.getvalue())
        mvr.writestr("GeneralSceneDescription.xml", ET.tostring(document))


if __name__ == "__main__":
    generate(Path(sys.argv[1]))
