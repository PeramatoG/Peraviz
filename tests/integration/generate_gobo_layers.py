"""Generate original two-head mask artwork and fixture for Peraviz tests."""
import io
import struct
import sys
import zipfile
import zlib
from generate_import_compatibility_fixture import entry
from generate_presentation_lifecycle_fixture import lens_glb


def png(second):
    def chunk(kind, data):
        return struct.pack(">I", len(data)) + kind + data + struct.pack(">I", zlib.crc32(kind + data))

    def pixel(x, y):
        if (x-32)**2 + (y-32)**2 > 31**2:
            return bytes([255, 255, 255, 0])
        opening = (y < 27 or (x > 34 and y > 45)) if second else (x < 27 or (x > 40 and y < 36))
        return bytes([255 if opening else 0]*3 + [255])

    rows = b''.join(bytes([0]) + b''.join(pixel(x, y) for x in range(64)) for y in range(64))
    return bytes.fromhex("89504e470d0a1a0a") + chunk(b'IHDR', struct.pack('>IIBBBBB',64,64,8,6,0,0,0)) + chunk(b'IDAT',zlib.compress(rows)) + chunk(b'IEND',b'')


def generate(path):
    attributes = {}

    def channel(address, name, functions, geometry="Base"):
        attributes.setdefault(name, 'None')
        return f'<DMXChannel Offset="{address}" Geometry="{geometry}"><LogicalChannel Attribute="{name}">{functions}</LogicalChannel></DMXChannel>'

    def scalar(address, name, lo, hi, geometry="Base"):
        return channel(address, name, f'<ChannelFunction Attribute="{name}" PhysicalFrom="{lo}" PhysicalTo="{hi}"/>',geometry)

    channels = scalar(1,"Dimmer",0,1)
    wheels = ''
    for i in [1,2]:
        name = f'Gobo{i}'
        wheels += f'<Wheel Name="W{i}"><Slot Name="Open"/><Slot Name="Main" MediaFileName="mask{i}"/><Slot Name="Other" MediaFileName="mask{3-i}"/></Wheel>'
        sets = ''.join(f'<ChannelSet DMXFrom="{v}/1" WheelSlotIndex="{k+1}"/>' for k,v in enumerate([0,64,192]))
        channels += channel(i*2,name,f'<ChannelFunction Attribute="{name}" Wheel="W{i}" DMXFrom="0/1">{sets}</ChannelFunction>')
        attributes[name+'Pos'] = 'Angle'
        attributes[name+'PosRotate'] = 'AngularSpeed'
        master = 'DMXFrom="0/1" ModeMaster="Base_Gobo1Mode"'
        functions = f'<ChannelFunction Attribute="{name}Pos" Wheel="W{i}" {master} ModeFrom="0/1" ModeTo="127/1" PhysicalFrom="0" PhysicalTo="360"/>'
        functions += f'<ChannelFunction Attribute="{name}PosRotate" Wheel="W{i}" {master} ModeFrom="128/1" ModeTo="255/1" PhysicalFrom="-128" PhysicalTo="127"/>'
        channels += channel(i*2+1,name+'Pos',functions)
    channels += scalar(6,"Gobo1Mode",0,1)
    wheels += '<Wheel Name="Color"><Slot Name="Open"/><Slot Name="Red" Color=".64,.33,100"/><Slot Name="Blue" Color=".15,.06,100"/></Wheel>'
    channels += channel(7,'Color1','<ChannelFunction Attribute="Color1" Wheel="Color" PhysicalFrom="0" PhysicalTo="0"><ChannelSet DMXFrom="0/1" WheelSlotIndex="1"/><ChannelSet DMXFrom="128/1" WheelSlotIndex="2" PhysicalFrom=".5" PhysicalTo=".5"/></ChannelFunction>')
    channels += scalar(8,"Zoom",24,8) + scalar(9,"Pan",-180,180) + scalar(10,"Tilt",-90,90,"Tilt")
    channels += scalar(11,"ColorSub_C",0,1)
    channels += channel(12,'Shutter1','<ChannelFunction Attribute="Shutter1" PhysicalFrom="0" PhysicalTo="1"><ChannelSet DMXFrom="0/1" PhysicalFrom="0" PhysicalTo="0"/><ChannelSet DMXFrom="128/1" PhysicalFrom="1" PhysicalTo="1"/></ChannelFunction>')
    definitions = ''.join(f'<Attribute Name="{name}" PhysicalUnit="{unit}"/>' for name,unit in attributes.items())
    refs = ''.join(f'<GeometryReference Name="Head{i}" Geometry="Cell" Position="{{1,0,0}}{{0,1,0}}{{0,0,1}}{{{x},0,0}}"/>' for i,x in enumerate([-1.6,1.6]))
    xml = f"""<GDTF DataVersion="1.2"><FixtureType Name="Mask Lab" Manufacturer="Peraviz Tests" FixtureTypeID="40000000-0000-0000-0000-000000000033">
    <AttributeDefinitions><Attributes>{definitions}</Attributes></AttributeDefinitions><Wheels>{wheels}</Wheels>
    <Models><Model Name="Lens" File="lens" Length=".1" Width=".1" Height=".01"/></Models>
    <Geometries><Axis Name="Base"><Axis Name="Tilt">{refs}</Axis></Axis><Geometry Name="Cell"><Beam Name="Lamp" Model="Lens" BeamType="Spot" BeamRadius=".04" BeamAngle="24" FieldAngle="27" LuminousFlux="12000"/></Geometry></Geometries>
    <DMXModes><DMXMode Name="Test" Geometry="Base"><DMXChannels>{channels}</DMXChannels></DMXMode></DMXModes></FixtureType></GDTF>"""
    packed = io.BytesIO()
    with zipfile.ZipFile(packed,'w') as archive:
        entry(archive,'description.xml',xml)
        entry(archive,'models/gltf/lens.glb',lens_glb(simple_opaque=True))
        for i in [1,2]:
            entry(archive,f'wheels/mask{i}.png',png(i==2))
    with zipfile.ZipFile(path,'w') as archive:
        entry(archive,'mask.gdtf',packed.getvalue())
        entry(archive,'GeneralSceneDescription.xml','''<GeneralSceneDescription verMajor="1" verMinor="6"><Scene><Layers><Layer uuid="51000000-0000-0000-0000-000000000003"><ChildList><Fixture uuid="50000000-0000-0000-0000-000000000003" name="Mask Lab"><Matrix>{1,0,0}{0,1,0}{0,0,1}{0,0,6000}</Matrix><GDTFSpec>mask.gdtf</GDTFSpec><GDTFMode>Test</GDTFMode><Addresses><Address>1.1</Address></Addresses></Fixture></ChildList></Layer></Layers></Scene></GeneralSceneDescription>''')


if __name__ == "__main__":
    generate(sys.argv[1])
