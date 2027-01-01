"""Iris Lab extends the original two-head Motion Lab. No external assets."""
import io
import sys
import zipfile
import xml.etree.ElementTree as ET
from generate_gobo_motion import motion, entry


def generate(path, address='1.1', variant='standard'):
    motion(path)
    with zipfile.ZipFile(path) as scene:
        xml = scene.read('GeneralSceneDescription.xml').replace(b'1.1</Address>', address.encode()+b'</Address>')
        with zipfile.ZipFile(io.BytesIO(scene.read('mask.gdtf'))) as fixture:
            files = {name: fixture.read(name) for name in fixture.namelist()}
    root = ET.fromstring(files['description.xml'])
    root.find('FixtureType').set('Name','Iris Lab')
    root.find('FixtureType').set('FixtureTypeID','40000000-0000-0000-0000-000000000055')
    xml = xml.replace(b'Mask Lab',b'Iris Lab')
    attributes = root.find('.//Attributes')
    channels = root.find('.//DMXChannels')
    ET.SubElement(attributes,'Attribute',Name='Iris')
    ET.SubElement(attributes,'Attribute',Name='IrisMode')
    logical = ET.SubElement(ET.SubElement(channels,'DMXChannel',Offset='15,16',Geometry='Base'),
                            'LogicalChannel',Attribute='Iris',Snap='Yes')
    selector = ET.SubElement(ET.SubElement(channels,'DMXChannel',Offset='17',Geometry='Base'),
                             'LogicalChannel',Attribute='IrisMode')
    if variant == 'span':
        channels[-1].set('DMXBreak','2')
        channels[-1].set('Offset','1')
        xml = xml.replace(b'<Address>',b'<Address break="0">').replace(
            b'</Addresses>',b'<Address break="1">2.1</Address></Addresses>')
    ET.SubElement(selector,'ChannelFunction',Attribute='IrisMode',DMXFrom='0/1')

    def fn(start, suffix='', low=2, high=2, **params):
        name = 'Iris'+suffix
        node = ET.SubElement(logical,'ChannelFunction',Name=name+str(start),Attribute=name,
                             DMXFrom=f'{start}/2', PhysicalFrom=str(low),PhysicalTo=str(high),
                             ModeMaster='Base_IrisMode',ModeFrom='0/1',ModeTo='127/1')
        if suffix:
            attr = ET.SubElement(attributes,'Attribute',Name=name,MainAttribute='Iris',PhysicalUnit='Frequency')
            for key, value in params.items():
                ET.SubElement(attr,'SubPhysicalUnit',Type=key,PhysicalUnit='Time' if key=='Duration' else 'Percent',
                              PhysicalFrom=str(value),PhysicalTo=str(value))
        return node

    static = fn(0,'',1,0)
    ET.SubElement(static,'ChannelSet',Name='Label only',DMXFrom='1024/2')
    if variant == 'invalid':
        static.set('DMXProfile','Unknown')
    fn(32769,'',.25,.25)
    fn(34816,'Strobe',Duration=.125,TimeOffset=100,MinimumOpening=25)
    fn(36864,'StrobeRandom',MinimumOpening=1)
    pulse = fn(38912,'PulseOpen',2,4,DutyCycle=100,TimeOffset=100,MinimumOpening=0)
    ET.SubElement(pulse,'SubChannelSet',Name='Floor',SubPhysicalUnit='MinimumOpening',PhysicalFrom='25',PhysicalTo='25')
    fn(40960,'PulseClose',DutyCycle=50,TimeOffset=75,MinimumOpening=0)
    fn(43008,'RandomPulseOpen')
    fn(45056,'RandomPulseClose')
    fn(47104,'',0,0)
    fade = fn(49152,'',0,1)
    fade.set('RealFade','1')
    fade.set('RealAcceleration','.2')
    reverse = fn(0,'',0,1)
    reverse.set('ModeFrom','128/1')
    reverse.set('ModeTo','255/1')
    reverse.set('Name','Forward')
    if variant == 'none':
        channels.remove(channels[-2])
        channels.remove(channels[-1])
    files['description.xml'] = ET.tostring(root)
    packed = io.BytesIO()
    with zipfile.ZipFile(packed,'w') as archive:
        for name, content in files.items():
            entry(archive,name,content)
    with zipfile.ZipFile(path,'w') as archive:
        entry(archive,'mask.gdtf',packed.getvalue())
        entry(archive,'GeneralSceneDescription.xml',xml)


if __name__ == '__main__':
    generate(*sys.argv[1:])
