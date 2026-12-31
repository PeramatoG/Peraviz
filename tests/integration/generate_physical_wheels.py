"""Generate a small original wheel verification MVR without external fixture assets."""
import io
import sys
import uuid
import zipfile
from generate_presentation_lifecycle_fixture import lens_glb


def generate(path):
    colors = [("Open", None), ("Red", ".64,.33,100"), ("Green", ".30,.60,100"),
              ("Blue", ".15,.06,50"), ("Yellow", ".419,.505,70"), ("Magenta", ".321,.154,60")]
    slots = ''.join(f'<Slot Name="{name}" Color="{color}"/>' if color else '<Slot Name="Open"/>'
                    for name, color in colors)
    fixtures = []
    with zipfile.ZipFile(path, "w", zipfile.ZIP_DEFLATED) as mvr:
        for i, placement in enumerate([0, 90, 270]):
            palette = slots if i else slots.replace('Name="Green" Color=".30,.60,100"', 'Name="Blue2" Color=".15,.06,50"')
            fade = 2 if i == 2 else 0
            sets = ''.join(f'<ChannelSet DMXFrom="{16*k}/1" WheelSlotIndex="{k+1}" PhysicalFrom="0" PhysicalTo="0"/>'
                           for k in range(6))
            xml = f"""<GDTF DataVersion="1.2"><FixtureType Name="WheelLab{i}">
            <AttributeDefinitions><Attributes><Attribute Name="Color1"><SubPhysicalUnit Type="PlacementOffset" PhysicalUnit="Degree" PhysicalFrom="{placement}" PhysicalTo="{placement}"/></Attribute></Attributes></AttributeDefinitions>
            <Wheels><Wheel Name="Main">{palette}</Wheel><Wheel Name="Second">{slots}</Wheel></Wheels>
            <Models><Model Name="Lens" File="lens" Length=".1" Width=".1" Height=".01"/></Models>
            <Geometries><Geometry Name="Root"><Beam Name="Lamp" Model="Lens" BeamType="Spot" BeamAngle="24" FieldAngle="27" ColorTemperature="5600" LuminousFlux="12000"/></Geometry></Geometries>
            <DMXModes><DMXMode Name="Show" Geometry="Root"><DMXChannels>
            <DMXChannel Offset="1" Geometry="Root"><LogicalChannel Attribute="Dimmer"><ChannelFunction Attribute="Dimmer" PhysicalFrom="0" PhysicalTo="1"/></LogicalChannel></DMXChannel>
            <DMXChannel Offset="2" Geometry="Root"><LogicalChannel Attribute="Color1" Snap="Yes">
            <ChannelFunction Name="Select" Attribute="Color1" Wheel="Main" ModeMaster="Root_Color1Mode" ModeFrom="0/1" ModeTo="127/1" RealFade="{fade}" RealAcceleration="{fade*.1}" DMXFrom="0/1" PhysicalFrom="0" PhysicalTo="0">
            {sets}<ChannelSet DMXFrom="96/1" WheelSlotIndex="2" PhysicalFrom=".5" PhysicalTo=".5"/>
            <ChannelSet DMXFrom="112/1" WheelSlotIndex="2" PhysicalFrom="-.5" PhysicalTo=".5"/>
            </ChannelFunction>
            <ChannelFunction Name="Index" Attribute="Color1WheelIndex" Wheel="Main" ModeMaster="Root_Color1Mode" ModeFrom="128/1" ModeTo="255/1" DMXFrom="0/1" PhysicalFrom="0" PhysicalTo="360"/>
            <ChannelFunction Name="Spin" Attribute="Color1WheelSpin" Wheel="Main" DMXFrom="160/1" PhysicalFrom="-180" PhysicalTo="180">
            <ChannelSet DMXFrom="160/1" PhysicalFrom="-180" PhysicalTo="-10"/><ChannelSet DMXFrom="191/1" PhysicalFrom="0" PhysicalTo="0"/><ChannelSet DMXFrom="193/1" PhysicalFrom="10" PhysicalTo="180"/></ChannelFunction>
            <ChannelFunction Name="Random" Attribute="Color1WheelRandom" Wheel="Main" DMXFrom="224/1" PhysicalFrom="1" PhysicalTo="8" RealFade="{fade}"/>
            </LogicalChannel></DMXChannel>
            <DMXChannel Offset="3" Geometry="Root"><LogicalChannel Attribute="Color1Mode"><ChannelFunction Name="Mode" Attribute="Color1Mode" PhysicalFrom="0" PhysicalTo="1"/></LogicalChannel></DMXChannel>
            <DMXChannel Offset="4,5" Geometry="Root"><LogicalChannel Attribute="Color2"><ChannelFunction Attribute="Color2WheelIndex" Wheel="Second" PhysicalFrom="0" PhysicalTo="360"/></LogicalChannel></DMXChannel>
            <DMXChannel Offset="6" Geometry="Root"><LogicalChannel Attribute="ColorSub_C">
            <ChannelFunction Attribute="ColorSub_C" ModeMaster="Root_Color1Mode" ModeFrom="0/1" ModeTo="127/1" DMXFrom="0/1" PhysicalFrom="0" PhysicalTo="1"/>
            <ChannelFunction Attribute="ColorSub_M" ModeMaster="Root_Color1Mode" ModeFrom="128/1" ModeTo="255/1" DMXFrom="0/1" PhysicalFrom="0" PhysicalTo="1"/></LogicalChannel></DMXChannel>
            <DMXChannel Offset="7" Geometry="Root"><LogicalChannel Attribute="Zoom"><ChannelFunction Attribute="Zoom" PhysicalFrom="24" PhysicalTo="8"/></LogicalChannel></DMXChannel>
            </DMXChannels></DMXMode></DMXModes></FixtureType></GDTF>"""
            data = io.BytesIO()
            with zipfile.ZipFile(data, "w", zipfile.ZIP_DEFLATED) as gdtf:
                gdtf.writestr("description.xml", xml)
                gdtf.writestr("models/gltf/lens.glb", lens_glb(simple_opaque=True))
            mvr.writestr(f"Lab{i}.gdtf", data.getvalue())
            fixtures.append(f'<Fixture name="Wheel{i}" uuid="{uuid.UUID(int=i+2)}"><Matrix>{{1,0,0}}{{0,1,0}}{{0,0,1}}{{{(i-1)*3000},0,6000}}</Matrix><GDTFSpec>Lab{i}.gdtf</GDTFSpec><GDTFMode>Show</GDTFMode><Addresses><Address>{1+i*8}</Address></Addresses></Fixture>')
        mvr.writestr("GeneralSceneDescription.xml", f'<GeneralSceneDescription verMajor="1" verMinor="6"><Scene><Layers><Layer name="Lab" uuid="{uuid.UUID(int=1)}"><ChildList>{"".join(fixtures)}</ChildList></Layer></Layers></Scene></GeneralSceneDescription>')


if __name__ == "__main__":
    generate(sys.argv[1])
