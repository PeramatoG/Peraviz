"""Generate Motion Lab from the original Peraviz Mask Lab artwork."""
import io
import sys
import zipfile
import xml.etree.ElementTree as ET
from generate_gobo_layers import generate, entry


def motion(path):
    generate(path)
    with zipfile.ZipFile(path) as scene:
        xml = scene.read('GeneralSceneDescription.xml')
        with zipfile.ZipFile(io.BytesIO(scene.read('mask.gdtf'))) as fixture:
            files = {name: fixture.read(name) for name in fixture.namelist()}
    root = ET.fromstring(files['description.xml'])
    # The master drives linked functions only. No fixed mode map is implied.
    for node in root.iter():
        for key, value in node.attrib.items():
            node.set(key, value.replace('Gobo1Mode','Gobo1WheelMode'))
    attributes = root.find('.//Attributes')
    channels = root.find('.//DMXChannels')
    gate = channels.find('DMXChannel[@Offset="12"]/LogicalChannel/ChannelFunction')
    gate.set("Name","Gate")
    gate.set("DMXFrom","0/1")
    for item,label in zip(gate.findall("ChannelSet"),("Closed","Open")):
        item.set("Name",label)
    for n in (1, 2):
        name = f'Gobo{n}'
        wheel = f'W{n}'
        attr = attributes.find(f'Attribute[@Name="{name}"]')
        ET.SubElement(attr,'SubPhysicalUnit',Type='PlacementOffset',PhysicalUnit='Angle',
                      PhysicalFrom=str(90*(n-1)),PhysicalTo=str(90*(n-1)))
        logical = channels.find(f'DMXChannel[@Offset="{2*n}"]/LogicalChannel')
        logical.clear()
        logical.set('Attribute',name)
        logical.set('Snap','Yes')

        def function(parent, suffix, start, low, high, unit='Frequency'):
            if suffix:
                a = ET.SubElement(attributes,'Attribute',Name=name+suffix,MainAttribute=name,PhysicalUnit=unit)
                if suffix.endswith('Shake'):
                    ET.SubElement(a,'SubPhysicalUnit',Type='Amplitude',PhysicalUnit='Percent',PhysicalFrom='20',PhysicalTo='20')
            return ET.SubElement(parent,'ChannelFunction',Attribute=name+suffix,Wheel=wheel,
                                 DMXFrom=f'{start}/1',PhysicalFrom=str(low),PhysicalTo=str(high))

        def slot(fn, start, index, low=0, high=0):
            ET.SubElement(fn,'ChannelSet',DMXFrom=f'{start}/1',WheelSlotIndex=str(index),
                          PhysicalFrom=str(low),PhysicalTo=str(high))

        select = function(logical,'',0,0,0)
        for start, index in [(0,1),(16,2),(32,3)]:
            slot(select,start,index)
        slot(select,48,2,0,.5)
        index = function(logical,'WheelIndex',64,0,360,'Angle')
        index.set('RealFade','1')
        index.set('RealAcceleration','.2')
        function(logical,'WheelSpin',96,-180,180,'AngularSpeed')
        spin = function(logical,'SelectSpin',129,0,0,'AngularSpeed')
        slot(spin,129,2,90,180)
        slot(spin,145,3,-90,-180)
        shake = function(logical,'SelectShake',161,1,4)
        slot(shake,161,2,1,4)
        function(logical,'WheelShake',193,0,3)
        function(logical,'WheelRandom',225,0,5)
        pos = ET.SubElement(ET.SubElement(channels,'DMXChannel',Offset=str(12+n),Geometry='Base'),
                            'LogicalChannel',Attribute=name+'PosShake')
        fn = function(pos,'PosShake',0,0,3)
        ET.SubElement(fn,'SubChannelSet',Name='Range',SubPhysicalUnit=name+'PosShake.Amplitude',
                      PhysicalFrom='10',PhysicalTo='10')
    files['description.xml'] = ET.tostring(root)
    packed = io.BytesIO()
    with zipfile.ZipFile(packed,'w') as archive:
        for name, content in files.items():
            entry(archive,name,content)
    with zipfile.ZipFile(path,'w') as archive:
        entry(archive,'mask.gdtf',packed.getvalue())
        entry(archive,'GeneralSceneDescription.xml',xml)


if __name__ == '__main__':
    motion(sys.argv[1])
