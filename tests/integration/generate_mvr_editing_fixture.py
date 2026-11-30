#!/usr/bin/env python3
"""Public canonical MVR fixture and independent ZIP/XML preservation checks."""
import hashlib
import re
import sys
import uuid
import zipfile
from pathlib import Path
from xml.etree import ElementTree as ET
from generate_selection_preview import generate as preview


def fixture_uuid(index: int) -> str:
    return str(uuid.uuid5(uuid.NAMESPACE_DNS, f"peraviz-editing-{index}"))


def generate(path: Path, multibreak: bool = False, transforms: bool = False, explorer: bool = False) -> None:
    preview(path)
    with zipfile.ZipFile(path) as archive:
        resources = {name: archive.read(name) for name in archive.namelist()}
    xml = resources.pop("GeneralSceneDescription.xml").decode()
    xml = xml.replace("<GeneralSceneDescription>", '<?xml version="1.0" encoding="UTF-8"?><GeneralSceneDescription verMajor="1" verMinor="6" provider="Synthetic" providerVersion="1" xmlns:x="urn:preserved"><UserData><Data provider="Other"><x:Unrecognized flag="a &amp; b"><![CDATA[<keep>]]></x:Unrecognized></Data></UserData>')
    for legacy in ["preview-layer", "preview-rig", "preview-truss"]:
        xml = xml.replace(f'uuid="{legacy}"', f'uuid="{uuid.uuid5(uuid.NAMESPACE_DNS, legacy)}"')
    for index in range(4):
        xml = xml.replace(f'uuid="preview-{index}"', f'uuid="{fixture_uuid(index)}" x:owner="préservé"')
        xml = xml.replace(f'Universe="1" Address="{1+index*3}"', "")
        xml = xml.replace(f"<FixtureID>{101+index}</FixtureID>", f'<FixtureID>{101+index}</FixtureID><FixtureIDNumeric>{101+index}</FixtureIDNumeric><UnitNumber>{index+1}</UnitNumber><Addresses><Address break="0">{1 if index < 2 else 1+index*3}</Address></Addresses>')
    if transforms or explorer:
        layer = uuid.uuid5(uuid.NAMESPACE_DNS, "preview-layer")
        xml = xml.replace("</UserData>", f'<Data provider="Perastage"><PerastageLayerAppearance uuid="{layer}"/></Data></UserData>')
        prop = uuid.uuid5(uuid.NAMESPACE_DNS, "transform-prop")
        support = uuid.uuid5(uuid.NAMESPACE_DNS, "transform-support")
        objects = (
            f'<SceneObject uuid="{prop}" name="Test Prop"><Matrix>{{2,0,0}}{{0.25,1,0}}{{0,0,-1}}{{0,1000,0}}</Matrix>'
            '<Geometries><Geometry3D fileName="truss.3ds"/></Geometries></SceneObject>'
            f'<Support uuid="{support}" name="Test Support"><Geometries><Geometry3D fileName="truss.3ds"/></Geometries></Support>'
        )
        xml = xml.replace("</Truss>", "</Truss>" + objects, 1)
        xml = xml.replace("<ChildList><GroupObject", "<Matrix>{1,0,0}{0,1,0}{0,0,1}{0,0,500}</Matrix><ChildList><GroupObject", 1)
    if explorer:
        xml = xml.replace(f'<Layer uuid="{layer}">', f'<Layer uuid="{layer}" name="Stage">', 1)
        for index, (name, fixture_id) in enumerate([("Quantum 10", "2"), ("Quantum 2", "10"), ("Quantum 2", "10"), ("Quantum 11", "A2")]):
            xml = re.sub(r'(<Fixture uuid="' + fixture_uuid(index) + r'"[^>]* name=")[^"]*',
                         lambda m: m[1] + name, xml, count=1)
            xml = xml.replace(f"<FixtureID>{101+index}</FixtureID>", f"<FixtureID>{fixture_id}</FixtureID>")
        truss = uuid.uuid5(uuid.NAMESPACE_DNS, "preview-truss")
        xml = xml.replace("Test Prop", "Geometry3D")
        xml = xml.replace("</UserData>", f'<Data provider="Perastage"><TrussInfo uuid="{truss}"/>'
                          f'<Instance uuid="{truss}"/><HoistInfo uuid="{support}"/>'
                          f'<Fixture uuid="{fixture_uuid(0)}"/></Data></UserData>')
        nested = uuid.uuid5(uuid.NAMESPACE_DNS, "explorer-nested")
        xml = xml.replace("<Truss ", f'<GroupObject uuid="{nested}" name="Nested Group"><ChildList><Truss ', 1)
        xml = xml.replace("</Support>", "</Support></ChildList></GroupObject>", 1)
        layer_one = uuid.uuid5(uuid.NAMESPACE_DNS, "explorer-layer-one")
        layer_two = uuid.uuid5(uuid.NAMESPACE_DNS, "explorer-layer-two")
        layer_dup = uuid.uuid5(uuid.NAMESPACE_DNS, "explorer-layer-duplicate")
        legacy = uuid.uuid5(uuid.NAMESPACE_DNS, "explorer-legacy")
        xml = xml.replace("</Layers>", f'<Layer name="Duplicate" uuid="{layer_one}"/>'
                          f'<Layer name="Duplicate" uuid="{layer_two}"><ChildList><truss name="Legacy Truss" uuid="{legacy}"/>'
                          f'</ChildList></Layer><Layer name="" uuid="{layer_dup}"/>'
                          f'<Layer name="" uuid="{str(layer_dup).upper()}"/></Layers>')
    xml = xml.replace("preview.gdtf", "projecteur-é.gdtf")
    xml = xml.replace("</Fixture>", "<!--unrelated child boundary--></Fixture>")
    for name in list(resources):
        if name.endswith(".gdtf"):
            xml = xml.replace(name, "projecteur-é.gdtf")
            resources["projecteur-é.gdtf"] = resources.pop(name)
    if multibreak:
        xml = re.sub(r"<Addresses>.*?</Addresses>", '<Addresses><Address break="2">1025</Address><Address break="0">1</Address><Address break="1">513</Address></Addresses>', xml)
        import io
        payload = io.BytesIO()
        with zipfile.ZipFile(io.BytesIO(resources["projecteur-é.gdtf"])) as old, zipfile.ZipFile(payload, "w", zipfile.ZIP_DEFLATED) as new:
            for name in old.namelist():
                data = old.read(name)
                if name == "description.xml":
                    data = data.replace(b'Offset="2" Geometry="Pan"', b'DMXBreak="2" Offset="1,3" Geometry="Pan"').replace(b'Offset="3" Geometry="Tilt"', b'DMXBreak="3" Offset="2" Geometry="Tilt"')
                new.writestr(name, data)
        resources["projecteur-é.gdtf"] = payload.getvalue()
    resources["vendor/repeated-é.bin"] = bytes(range(256)) * 8192
    resources["vendor/repeated-copy.bin"] = resources["vendor/repeated-é.bin"]
    with zipfile.ZipFile(path, "w", zipfile.ZIP_DEFLATED) as archive:
        archive.writestr("GeneralSceneDescription.xml", xml)
        for name, data in resources.items():
            archive.writestr(name, data)


def verify(original: Path, exported: Path, transforms: bool = False) -> None:
    with zipfile.ZipFile(original) as before, zipfile.ZipFile(exported) as after:
        assert after.testzip() is None
        assert before.namelist() == after.namelist(), "Archive entry identity/order changed"
        for name in before.namelist():
            if name != "GeneralSceneDescription.xml":
                assert hashlib.sha256(before.read(name)).digest() == hashlib.sha256(after.read(name)).digest(), name
        old = before.read("GeneralSceneDescription.xml")
        new = after.read("GeneralSceneDescription.xml")
        for data in [old, new]:
            root = ET.fromstring(data)
            identity_root = root.find("Scene") if transforms else root
            ids = [node.attrib["uuid"] for node in identity_root.iter() if "uuid" in node.attrib]
            assert len(ids) == len(set(ids))
        strip_flags = lambda data: re.sub(rb"<DMXInvert(?:Pan|Tilt)>[^<]*</DMXInvert(?:Pan|Tilt)>", b"", data)
        if transforms:
            source, edited = [ET.fromstring(data) for data in (old, new)]
            allowed = {str(uuid.uuid5(uuid.NAMESPACE_DNS, label)) for label in
                       ["preview-rig", "preview-truss", "transform-prop", "transform-support", "peraviz-editing-0"]}
            for root in (source, edited):
                for node in root.iter():
                    if node.get("uuid") in allowed and (matrix := node.find("Matrix")) is not None:
                        node.remove(matrix)
            assert strip_flags(ET.tostring(source)) == strip_flags(ET.tostring(edited)), "Unrelated XML changed"
        else:
            assert strip_flags(old) == strip_flags(new), "Unrelated XML bytes changed"
    print("Independent ZIP, resource hashes and XML preservation checks passed")


if __name__ == "__main__":
    if sys.argv[1] in ("--verify", "--verify-transforms"):
        verify(Path(sys.argv[2]), Path(sys.argv[3]), sys.argv[1] == "--verify-transforms")
    else:
        generate(Path(sys.argv[1]), "--multibreak" in sys.argv, "--transforms" in sys.argv, "--explorer" in sys.argv)
        print(" ".join(fixture_uuid(i) for i in range(4)))
