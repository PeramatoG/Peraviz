"""Small standard GDTF sources with deliberately conflicting spectral and CIE data."""
import io
import sys
import uuid
import zipfile
from generate_presentation_lifecycle_fixture import lens_glb


def channel(slot, attribute, geometry="Root", extra="", low=0, high=1):
    return (f'<DMXChannel Offset="{slot}" Geometry="{geometry}"><LogicalChannel Attribute="{attribute}">'
            f'<ChannelFunction Attribute="{attribute}" PhysicalFrom="{low}" PhysicalTo="{high}" {extra}/>'
            '</LogicalChannel></DMXChannel>')


def beam(name, attrs="", kind="Wash", x=0):
    return (f'<Beam Name="{name}" Model="Lens" BeamType="{kind}" {attrs} '
            f'Position="{{1,0,0}}{{0,1,0}}{{0,0,1}}{{{x},0,0}}"/>')


def generate(path):
    photos = '''<PhysicalDescriptions><Emitters>
    <Emitter Name="Green" Color="0.64,0.33,100"><Measurement Physical="100">
    <MeasurementPoint WaveLength="529" Energy="0.1"/><MeasurementPoint WaveLength="530" Energy="1"/>
    <MeasurementPoint WaveLength="531" Energy="0.1"/></Measurement></Emitter>
    <Emitter Name="Red" Color="0.64,0.33,21.26"><Measurement Physical="100">
    <MeasurementPoint WaveLength="490" Energy="1"/><MeasurementPoint WaveLength="480" Energy="1"/></Measurement></Emitter>
    <Emitter Name="Warm" Color="0.459,0.410,50"/><Emitter Name="Cool" Color="0.295,0.305,50"/>
    <Emitter Name="Bad"><Measurement Physical="100"><MeasurementPoint WaveLength="500" Energy="-1"/></Measurement></Emitter>
    </Emitters><Filters><Filter Name="Half" Color="0.3127,0.329,25">
    <Measurement Physical="100" Transmission="0.5"/></Filter></Filters></PhysicalDescriptions>'''
    dim = channel(1, "Dimmer")
    rgb = ''.join(channel(i, "ColorAdd_"+name) for i, name in enumerate("RGB", 2))
    cases = [(beam(f"K{k}", f'ColorTemperature="{k}"'), dim) for k in (2700,3090,3200,5600,6500,8000)]
    cases += [
        (beam("Missing"), dim), (beam("Invalid", 'ColorTemperature="2700oops"'), dim),
        (beam("Measured", 'EmitterSpectrum="Green" ColorTemperature="2700"'), dim),
        (beam("Cie", 'EmitterSpectrum="Red"'), dim),
        (beam("Unresolved", 'EmitterSpectrum="Absent"'), dim),
        (beam("Unusable", 'EmitterSpectrum="Bad"'), dim),
        (beam("Hot", 'ColorTemperature="2700"') + beam("Cold", 'ColorTemperature="8000"', x=.3), dim),
        (beam("Ambient", 'ColorTemperature="2700"', "Glow")+beam("Lens", 'ColorTemperature="8000"', "None", .3), dim),
        (beam("RGBW", 'ColorTemperature="2700"'), dim+rgb+channel(5,"ColorAdd_W")),
        (beam("Whites"), dim+rgb+channel(5,"ColorAdd_WW",extra='Emitter="Warm"')+channel(6,"ColorAdd_CW",extra='Emitter="Cool"')),
        (beam("Filtered", 'ColorTemperature="3200"'), dim+channel(2,"ColorSub_C",extra='Filter="Half"')+channel(3,"ColorSub_M")+channel(4,"ColorSub_Y")),
        (beam("Down", 'ColorTemperature="8000"'), dim+channel(2,"CTO",low=8000,high=3200)),
        (beam("Up", 'ColorTemperature="2700"'), dim+channel(2,"CTB",low=2700,high=5600)),
        (beam("Correct", 'ColorTemperature="5600"'), dim+channel(2,"CTC",low=5600,high=3090)),
        (beam("Extra"), dim+channel(2,"ColorAdd_RY",extra='Emitter="Green"')+channel(3,"ColorAdd_GY",extra='Emitter="Red"')),
        (beam("Black", 'LuminousFlux="0" ColorTemperature="2700"'), dim),
        (beam("NoDimmer"), rgb),
        ('<GeometryReference Name="RefA" Geometry="Cell"/><GeometryReference Name="RefB" Geometry="Cell" Position="{1,0,0}{0,1,0}{0,0,1}{0.3,0,0}"/>', dim),
        (beam("Tinted", 'ColorTemperature="3200"'), dim+channel(2,"Tint")),
        (beam("TintFilter", 'ColorTemperature="3200"'), dim+channel(2,"Tint",extra='Filter="Half"')),
    ]
    fixtures = []
    with zipfile.ZipFile(path, "w", zipfile.ZIP_DEFLATED) as mvr:
        for i, (members, controls) in enumerate(cases):
            cell = beam("Cell", 'ColorTemperature="3090"') if "GeometryReference" in members else ""
            alt = f'<DMXMode Name="Fixed" Geometry="Root"><DMXChannels>{dim}</DMXChannels></DMXMode>'
            xml = f"""<GDTF DataVersion="1.2"><FixtureType Name="Source{i}">{photos}
            <Models><Model Name="Lens" File="lens" Length="0.1" Width="0.1" Height="0.01"/></Models>
            <Geometries><Geometry Name="Root">{members}</Geometry>{cell}</Geometries>
            <DMXModes><DMXMode Name="Main" Geometry="Root"><DMXChannels>{controls}</DMXChannels></DMXMode>{alt}</DMXModes>
            </FixtureType></GDTF>"""
            data = io.BytesIO()
            with zipfile.ZipFile(data, "w", zipfile.ZIP_DEFLATED) as gdtf:
                gdtf.writestr("description.xml", xml)
                gdtf.writestr("models/gltf/lens.glb", lens_glb(simple_opaque=True))
            mvr.writestr(f"{i}.gdtf", data.getvalue())
            fixtures.append(f'<Fixture name="Test{i}" uuid="{uuid.UUID(int=i+2)}"><Matrix>{{1,0,0}}{{0,1,0}}{{0,0,1}}{{{i*1000},0,3000}}</Matrix><GDTFSpec>{i}.gdtf</GDTFSpec><GDTFMode>Main</GDTFMode><Addresses><Address>{1+i*8}</Address></Addresses></Fixture>')
        mvr.writestr("GeneralSceneDescription.xml", f'<GeneralSceneDescription verMajor="1" verMinor="6"><Scene><Layers><Layer name="Sources" uuid="{uuid.UUID(int=1)}"><ChildList>{"".join(fixtures)}</ChildList></Layer></Layers></Scene></GeneralSceneDescription>')


if __name__ == "__main__":
    generate(sys.argv[1])
