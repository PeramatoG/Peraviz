"""Generate independent and shared-dimmer beams with known optical profiles."""
import io
import sys
import uuid
import zipfile
from generate_presentation_lifecycle_fixture import lens_glb
from generate_render_group_fixture import channel


def generate(path):
    fixtures = []
    cases = [
        [("A", "Wash", 12, 20)], [("B", "Wash", 14, 23)], [("C", "Wash", 25, 39)],
        [("D", "Spot", 9, 15), ("E", "Spot", 32, 45)],
        [("Defaults", "", 0, 0)], [("Dark", "None", 15, 20), ("Ambient", "Glow", 19, 31)],
        [("Fixed", "Wash", 14, 23), ("Moving", "Spot", 18, 30)],
        [("Invalid", "Wash", "12oops", -8)],
    ]
    with zipfile.ZipFile(path, 'w', zipfile.ZIP_DEFLATED) as mvr:
        for i, beams in enumerate(cases):
            members = []
            for j, (name, kind, angle, field) in enumerate(beams):
                optics = f'BeamType="{kind}" BeamAngle="{angle}" FieldAngle="{field}" BeamRadius="0.0887"' if kind else ''
                members.append(f'<Beam Name="{name}" Model="Lens" {optics} Position="{{1,0,0}}{{0,1,0}}{{0,0,1}}{{{j*0.2},0,0}}"/>')
            channels = channel(1, 'Dimmer', 'Root')
            if i == 6:
                channels += channel(4, "Control", "Root")
                channels += channel("2,3", "Zoom", "Moving", 60).replace(
                    '<ChannelFunction ', '<ChannelFunction ModeMaster="Root_Control" ModeFrom="128/1" ModeTo="255/1" ')
            if i == 3:
                channels += ''.join(channel(n, 'ColorAdd_'+color, 'Root') for n, color in enumerate('RGB', 2))
            alternative = ''
            if i == 6:
                alternative = f'<DMXMode Name="Static" Geometry="Root"><DMXChannels>{channel(1, "Dimmer", "Root")}</DMXChannels></DMXMode>'
            xml = f"""<GDTF DataVersion="1.2"><FixtureType Name="Optics{i}">
            <Models><Model Name="Lens" File="lens" Length="0.1" Width="0.1" Height="0.01"/></Models>
            <Geometries><Geometry Name="Root">{''.join(members)}</Geometry></Geometries>
            <DMXModes><DMXMode Name="Main" Geometry="Root"><DMXChannels>{channels}</DMXChannels></DMXMode>{alternative}</DMXModes>
            </FixtureType></GDTF>"""
            data = io.BytesIO()
            with zipfile.ZipFile(data, 'w', zipfile.ZIP_DEFLATED) as gdtf:
                gdtf.writestr('description.xml', xml)
                gdtf.writestr('models/gltf/lens.glb', lens_glb(simple_opaque=True))
            mvr.writestr(f'{i}.gdtf', data.getvalue())
            fixtures.append(f'<Fixture name="Test{i}" uuid="{uuid.UUID(int=i+2)}"><Matrix>{{1,0,0}}{{0,1,0}}{{0,0,1}}{{{i*1000},0,3000}}</Matrix><GDTFSpec>{i}.gdtf</GDTFSpec><GDTFMode>Main</GDTFMode><Addresses><Address>{1+i*8}</Address></Addresses></Fixture>')
        mvr.writestr('GeneralSceneDescription.xml', f'<GeneralSceneDescription verMajor="1" verMinor="6"><Scene><Layers><Layer name="Profiles" uuid="{uuid.UUID(int=1)}"><ChildList>{"".join(fixtures)}</ChildList></Layer></Layers></Scene></GeneralSceneDescription>')


if __name__ == '__main__':
    generate(sys.argv[1])
