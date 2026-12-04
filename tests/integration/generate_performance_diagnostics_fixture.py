#!/usr/bin/env python3
"""Public render groups with an independent projector path and canonical IDs."""
import io
import sys
import uuid
import zipfile
from pathlib import Path
from xml.etree import ElementTree as ET

from generate_render_group_fixture import generate

path = Path(sys.argv[1])
generate(path, sources=1, wheel="gobo" if "--gobo" in sys.argv else "", benchmark_grid=True)
with zipfile.ZipFile(path) as source:
    scene = ET.fromstring(source.read("GeneralSceneDescription.xml"))
    fixture_type = source.read("source.gdtf")
scene.set("verMajor", "1")
scene.set("verMinor", "6")
for node in scene.iter():
    identity = node.get("uuid")
    if identity:
        node.set("uuid", str(uuid.uuid5(uuid.NAMESPACE_DNS, "peraviz-diagnostics-" + identity)))
for fixture in scene.iter("Fixture"):
    fixture.attrib.pop("Universe")
    fixture.attrib.pop("Address")
    ET.SubElement(ET.SubElement(fixture, "Addresses"), "Address", {"break": "0"}).text = "1"
# Keep the fixture type bytes identical to the existing public renderer workload.
archive = io.BytesIO()
with zipfile.ZipFile(archive, "w", zipfile.ZIP_DEFLATED) as bundle:
    bundle.writestr("GeneralSceneDescription.xml", ET.tostring(scene, encoding="utf-8", xml_declaration=True))
    bundle.writestr("source.gdtf", fixture_type)
path.write_bytes(archive.getvalue())
