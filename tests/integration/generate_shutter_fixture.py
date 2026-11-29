#!/usr/bin/env python3
"""Deterministic public shutter fixtures, reusing the production import baseline ZIP/assets."""
import argparse
import io
import copy
import xml.etree.ElementTree as ET
import math
import re
from pathlib import Path
import zipfile
from generate_import_compatibility_fixture import entry, channel, mode
from generate_presentation_lifecycle_fixture import lens_glb, gobo_png


def generate(path: Path, outputs=4, shared=False, split=False, gobo=False, absent=False, shutter_index=1, random_modes=False, fidelity=False, channel_master=False, conditional_mode=False, banks=0, fixtures=1, dual_mode=False, shared_mode=False, cell_colors=False, mixed_gobo=False, moving=False, strobe_low=2, strobe_high=10, split_universes=False, variable_timing=False):
    xml_attributes = ''
    for name, unit, subs in [
        ('Shutter1', 'None', ''),
        ('Shutter1Strobe', 'Frequency', '<SubPhysicalUnit Type="Duration" PhysicalUnit="Time" PhysicalFrom="0.025" PhysicalTo="0.025"/><SubPhysicalUnit Type="TimeOffset" PhysicalUnit="Percent" PhysicalFrom="100" PhysicalTo="100"/>'),
        ('Shutter1StrobePulse', 'Frequency', ''),
        ('Shutter1StrobePulseOpen', 'Frequency', '<SubPhysicalUnit Type="DutyCycle" PhysicalUnit="Percent" PhysicalFrom="50" PhysicalTo="50"/><SubPhysicalUnit Type="TimeOffset" PhysicalUnit="Percent" PhysicalFrom="75" PhysicalTo="75"/>'),
        ('Shutter1StrobePulseClose', 'Frequency', ''),
        ('StrobeFrequency', 'Frequency', ''), ('StrobeDuration', 'Time', ''),
        ('Gobo1PosRotate', 'AngularSpeed', '')]:
        xml_attributes += f'<Attribute Name="{name}" PhysicalUnit="{unit}">{subs}</Attribute>'
    refs = ''
    bank_refs = ['' for _ in range(banks)]
    columns = math.ceil(math.sqrt(outputs))
    width = 4 if cell_colors else 3 if split else 1
    for index in range(outputs):
        bank = index // (500 // width)
        slot = (index % (500 // width)) * width + 1
        # Tight co-directional apertures allow proving shared-strobe aggregate compatibility.
        x, y = (index % columns) * 0.025, (index // columns) * 0.025
        remap = '' if (shared and not cell_colors) or banks or absent else f'<Break DMXBreak="{bank+2}" DMXOffset="{slot}"/>'
        if banks:
            per_bank = outputs // banks
            local = index % per_bank
            bank_columns = math.ceil(math.sqrt(per_bank))
            x, y = (local % bank_columns)*0.025, (local // bank_columns)*0.025
        reference = f'<GeometryReference Name="Cell{index}" Geometry="Cell" Position="{{1,0,0}}{{0,1,0}}{{0,0,1}}{{{x},{y},0}}">{remap}</GeometryReference>'
        if banks: bank_refs[index // (outputs // banks)] += reference
        else: refs += reference
    if banks:
        refs = ''.join(f'<Axis Name="Bank{bank}" Position="{{1,0,0}}{{0,1,0}}{{0,0,1}}{{{bank*0.2},0,0}}">{members}</Axis>' for bank,members in enumerate(bank_refs))
    geometry = '<Geometries><Axis Name="Base">'+refs+'</Axis><Geometry Name="Cell"><Beam Name="Pixel" Model="Lens" BeamType="Wash" BeamRadius="0.02" BeamAngle="25" LuminousFlux="1000"/></Geometry></Geometries>'
    if moving: geometry = geometry.replace('<Axis Name="Base">', '<Axis Name="Base"><Axis Name="Tilt">').replace('</Axis><Geometry Name="Cell">', '</Axis></Axis><Geometry Name="Cell">')
    channels = ''.join(channel(1+i, attr, 'Base') for i, attr in enumerate([] if cell_colors else ['Dimmer','ColorAdd_R','ColorAdd_G','ColorAdd_B']))
    if cell_colors:
        channels += ''.join(channel(1+i,attr,'Pixel',extra='DMXBreak="Overwrite"') for i,attr in enumerate(['Dimmer','ColorAdd_R','ColorAdd_G','ColorAdd_B']))
    target = 'Base' if shared or banks else 'Pixel'
    declaration = 'DMXBreak="1"' if shared or banks else 'DMXBreak="Overwrite"'
    offset = 7 if (shared or banks) and gobo else 5 if shared or banks else 1
    shutter_start = len(channels)
    if not absent:
        if split:
            functions = '<ChannelFunction Name="Closed" Attribute="StrobeModeShutter" DMXFrom="0/1"/><ChannelFunction Name="Open" Attribute="StrobeModeShutter" DMXFrom="10/1"/><ChannelFunction Name="Strobe" Attribute="StrobeModeStrobe" DMXFrom="20/1"/><ChannelFunction Name="Pulse" Attribute="StrobeModePulse" DMXFrom="120/1"/><ChannelFunction Name="PulseOpen" Attribute="StrobeModePulseOpen" DMXFrom="160/1"/><ChannelFunction Name="PulseClose" Attribute="StrobeModePulseClose" DMXFrom="200/1"/>'
            if channel_master:
                functions = functions.replace('<ChannelFunction Name="Pulse"','<ChannelFunction Name="StrobeRepeat" Attribute="StrobeModeStrobe" DMXFrom="60/1"/><ChannelFunction Name="Pulse"')
            if conditional_mode:
                functions = functions.replace('Name="StrobeRepeat"','Name="StrobeRepeat" ModeMaster="Base_Dimmer" ModeFrom="128/1" ModeTo="255/1"')
            channels += f'<DMXChannel Offset="{offset}" Geometry="{target}" {declaration}><LogicalChannel Attribute="StrobeModeShutter">{functions}</LogicalChannel><LogicalChannel Attribute="StrobeMode"><ChannelFunction Name="Mode Selector" Attribute="StrobeModeShutter"/></LogicalChannel></DMXChannel>'
            functions = ''
            for name in ['Strobe','Pulse','PulseOpen','PulseClose']:
                link = f'{target}_StrobeModeShutter.StrobeModeShutter.{name}'
                functions += f'<ChannelFunction Name="{name}" Attribute="StrobeFrequency" DMXFrom="0/1" ModeMaster="{link}" ModeFrom="0/1" ModeTo="255/1" PhysicalFrom="2" PhysicalTo="10"/>'
            if channel_master:
                functions = f'<ChannelFunction Name="Frequency" Attribute="StrobeFrequency" ModeMaster="{target}_StrobeModeShutter" ModeFrom="0/1" ModeTo="255/1" PhysicalFrom="2" PhysicalTo="10"/>'
            channels += f'<DMXChannel Offset="{offset+1}" Geometry="{target}" {declaration}><LogicalChannel Attribute="StrobeFrequency">{functions}</LogicalChannel></DMXChannel>'
            channels += channel(offset+2, 'StrobeDuration', target, 0.05, extra=declaration)
        else:
            functions = '<ChannelFunction Name="Gate" Attribute="Shutter1" DMXFrom="0/1" PhysicalFrom="0" PhysicalTo="1"><ChannelSet Name="Closed" DMXFrom="0/1" PhysicalFrom="0" PhysicalTo="0"/><ChannelSet Name="Open" DMXFrom="10/1" PhysicalFrom="1" PhysicalTo="1"/></ChannelFunction>'
            for name, attr, start, low, high in [
                ('Strobe','Shutter1Strobe',20,strobe_low,strobe_high), ('Pulse','Shutter1StrobePulse',120,2,2),
                ('PulseOpen','Shutter1StrobePulseOpen',160,2,2), ('PulseClose','Shutter1StrobePulseClose',200,2,2),
                ('Random','Shutter1StrobeRandom',240,2,10), ('Unknown','Shutter1',250,0,1)]:
                functions += f'<ChannelFunction Name="{name}" Attribute="{attr}" DMXFrom="{start}/1" PhysicalFrom="{low}" PhysicalTo="{high}"/>'
            if fidelity:
                functions = '<ChannelFunction Name="Gate" Attribute="Shutter1"><ChannelSet Name="Closed"/><ChannelSet Name="Open" DMXFrom="10/1"/></ChannelFunction>'
                functions += '<ChannelFunction Name="Default" Attribute="Shutter1Strobe" DMXFrom="20/1"/><ChannelFunction Name="OnlyTo" Attribute="Shutter1Strobe" DMXFrom="40/1" PhysicalTo="12"/>'
                functions += '<ChannelFunction Name="Descending" Attribute="Shutter1Strobe" DMXFrom="60/1" PhysicalFrom="20" PhysicalTo="2"/>'
                functions += '<ChannelFunction Name="Narrow" Attribute="Shutter1Strobe" DMXFrom="80/1" PhysicalFrom="2" PhysicalTo="10"><ChannelSet/><ChannelSet Name="Fixed" DMXFrom="90/1" PhysicalFrom="7" PhysicalTo="7"/><ChannelSet Name="Single" DMXFrom="99/1" PhysicalFrom="12" PhysicalTo="12"/></ChannelFunction>'
                functions += '<ChannelFunction Name="Malformed" Attribute="Shutter1Strobe" DMXFrom="100/1" PhysicalTo="nan"/>'
                # Label-only speed presets share their parent's physical progression, including singleton sets.
                functions += '<ChannelFunction Name="ParentPhysical" Attribute="Shutter1Strobe" DMXFrom="120/1" PhysicalFrom="1" PhysicalTo="20"><ChannelSet Name="Slow" DMXFrom="120/1"/><ChannelSet DMXFrom="121/1"/><ChannelSet Name="Medium" DMXFrom="160/1"/><ChannelSet DMXFrom="161/1"/><ChannelSet Name="Fast" DMXFrom="200/1"/></ChannelFunction><ChannelFunction Name="Open" Attribute="Shutter1" DMXFrom="201/1"/>'
            channels += f'<DMXChannel Offset="{offset}" Geometry="{target}" {declaration}><LogicalChannel Attribute="Shutter1">{functions}</LogicalChannel></DMXChannel>'
    if split_universes:
        assert shared and split and not banks
        channels = channels.replace(f'Offset="{offset+1}" Geometry="{target}" DMXBreak="1"', f'Offset="{offset+1}" Geometry="{target}" DMXBreak="2"')
        channels = channels.replace(f'Offset="{offset+2}" Geometry="{target}" DMXBreak="1"', f'Offset="{offset+2}" Geometry="{target}" DMXBreak="3"')
    shutter_channels = channels[shutter_start:]
    if banks:
        channels = channels[:shutter_start] + ''.join(re.sub(r'Offset="(\d+)"',lambda match: f'Offset="{int(match[1])+bank*width}"',shutter_channels.replace('Geometry="Base"',f'Geometry="Bank{bank}"').replace('Base_StrobeModeShutter',f'Bank{bank}_StrobeModeShutter')) for bank in range(banks))
    wheels = ''
    if gobo:
        wheels = '<Wheels><Wheel Name="Pattern"><Slot Name="Mask" MediaFileName="pattern"/></Wheel></Wheels>'
        channels += '<DMXChannel Offset="5" Geometry="Base"><LogicalChannel Attribute="Gobo1"><ChannelFunction Attribute="Gobo1" Wheel="Pattern" DMXFrom="0/1"><ChannelSet DMXFrom="0/1" WheelSlotIndex="1"/></ChannelFunction></LogicalChannel></DMXChannel>'
        channels += '<DMXChannel Offset="6" Geometry="Base"><LogicalChannel Attribute="Gobo1PosRotate"><ChannelFunction Attribute="Gobo1PosRotate" Wheel="Pattern" DMXFrom="0/1" PhysicalFrom="30" PhysicalTo="30"/></LogicalChannel></DMXChannel>'
    if moving:
        for offset, attribute, geometry_name, low, high in [(8,'Pan','Base',-180,180),(9,'Tilt','Tilt',-90,90)]:
            channels += f'<DMXChannel Offset="{offset}" Geometry="{geometry_name}"><LogicalChannel Attribute="{attribute}"><ChannelFunction Attribute="{attribute}" PhysicalFrom="{low}" PhysicalTo="{high}"/></LogicalChannel></DMXChannel>'
    xml = '<GDTF DataVersion="1.2"><FixtureType Name="Public Shutter Fixture" Manufacturer="Peraviz Tests" FixtureTypeID="40000000-0000-0000-0000-000000000001"><AttributeDefinitions><Attributes>'+xml_attributes+'</Attributes></AttributeDefinitions>'+wheels+'<Models><Model Name="Lens" File="lens" Length="0.02" Width="0.02" Height="0.002"/></Models>'+geometry+'<DMXModes>'+mode('Mode','Base',channels)+'</DMXModes></FixtureType></GDTF>'
    if dual_mode:
        assert not shared and not banks and not split and not gobo
        common = channels[:shutter_start] + shutter_channels.replace('Geometry="Pixel"','Geometry="Base"').replace('DMXBreak="Overwrite"','DMXBreak="1"').replace('Offset="1"','Offset="5"')
        xml = xml.replace('</DMXModes>',mode('Shared','Base',common)+'</DMXModes>')
    if random_modes:
        for original, replacement in [('Shutter1StrobePulseClose','Shutter1StrobeRandomPulseClose'),('Shutter1StrobePulseOpen','Shutter1StrobeRandomPulseOpen'),('Shutter1StrobePulse','Shutter1StrobeRandomPulse'),('Shutter1Strobe','Shutter1StrobeRandom')]:
            # Replace complete XML attribute values, avoiding recursively rewriting already-random families.
            xml = xml.replace('"'+original+'"','"'+replacement+'"')
        for original,replacement in [('StrobeModeStrobe','StrobeModeRandom'),('StrobeModePulse','StrobeModeRandomPulse'),('StrobeModePulseOpen','StrobeModeRandomPulseOpen'),('StrobeModePulseClose','StrobeModeRandomPulseClose')]: xml=xml.replace('"'+original+'"','"'+replacement+'"')
    if variable_timing:
        root = ET.fromstring(xml)
        for attribute in root.findall('./FixtureType/AttributeDefinitions/Attributes/Attribute'):
            if attribute.get('Name') not in ['Shutter1Strobe', 'Shutter1StrobePulse']:
                continue
            for sub in list(attribute): attribute.remove(sub)
            intervals = [('Duration', 'Time', '0.01', '0.05')] if attribute.get('Name') == 'Shutter1Strobe' else [('DutyCycle', 'Percent', '25', '75'), ('TimeOffset', 'Percent', '25', '100')]
            for kind, unit, low, high in intervals:
                ET.SubElement(attribute, 'SubPhysicalUnit', {'Type':kind, 'PhysicalUnit':unit, 'PhysicalFrom':low, 'PhysicalTo':high})
        xml = ET.tostring(root, encoding='unicode')
    xml = xml.replace("Shutter1", "Shutter%d" % shutter_index)
    if mixed_gobo:
        assert gobo and fixtures == 2
        root = ET.fromstring(xml)
        modes = root.find('./FixtureType/DMXModes')
        wash = copy.deepcopy(modes[0]); wash.set('Name', 'Wash')
        channels_node = wash.find('DMXChannels')
        for item in list(channels_node):
            if any(logical.get('Attribute', '').startswith('Gobo') for logical in item.findall('LogicalChannel')):
                channels_node.remove(item)
        modes.append(wash)
        xml = ET.tostring(root, encoding='unicode')
    packed = io.BytesIO()
    with zipfile.ZipFile(packed, 'w') as archive:
        entry(archive, 'description.xml', xml)
        entry(archive, 'models/gltf/lens.glb', lens_glb(simple_opaque=True))
        if gobo: entry(archive, 'wheels/pattern.png', gobo_png())
    addresses = '<Address>1.1</Address>'
    if split_universes: addresses += '<Address break="1">3.1</Address><Address break="2">4.1</Address>'
    if ((not shared and not banks) or cell_colors) and not absent:
        for bank in range((outputs-1)//(500//width)+1): addresses += f'<Address break="{bank+1}">{bank+3}.1</Address>'
    source = '<GeneralSceneDescription verMajor="1" verMinor="6"><Scene><Layers><Layer uuid="51000000-0000-0000-0000-000000000001"><ChildList><Fixture uuid="50000000-0000-0000-0000-000000000001" name="Public Shutter"><Matrix>{1,0,0}{0,1,0}{0,0,1}{0,0,3000}</Matrix><GDTFSpec>public.gdtf</GDTFSpec><GDTFMode>Mode</GDTFMode><Addresses>'+addresses+'</Addresses></Fixture></ChildList></Layer></Layers></Scene></GeneralSceneDescription>'
    if fixtures>1:
        start=source.index('<Fixture '); end=source.index('</Fixture>',start)+len('</Fixture>')
        original=source[start:end]
        copies = []
        for fixture in range(fixtures):
            item = original.replace('50000000-0000-0000-0000-000000000001',f'50000000-0000-0000-0000-{fixture+1:012d}')
            if mixed_gobo and fixture == 1: item = item.replace('<GDTFMode>Mode</GDTFMode>','<GDTFMode>Wash</GDTFMode>')
            copies.append(item)
        copies = ''.join(copies)
        source=source[:start]+copies+source[end:]
    if shared_mode: source=source.replace('<GDTFMode>Mode</GDTFMode>','<GDTFMode>Shared</GDTFMode>')
    path.parent.mkdir(parents=True,exist_ok=True)
    with zipfile.ZipFile(path,'w') as archive:
        entry(archive, 'GeneralSceneDescription.xml', source)
        entry(archive, 'public.gdtf', packed.getvalue())


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('path',type=Path)
    parser.add_argument('--outputs',type=int,default=4)
    parser.add_argument('--strobe-low',type=float,default=2)
    parser.add_argument('--strobe-high',type=float,default=10)
    parser.add_argument('--shutter-index',type=int,default=1)
    parser.add_argument('--banks',type=int,default=0)
    parser.add_argument('--fixtures',type=int,default=1)
    for flag in ['shared','split','gobo','absent','random-modes','fidelity','channel-master','conditional-mode','dual-mode','shared-mode','cell-colors','mixed-gobo','moving','split-universes','variable-timing']: parser.add_argument('--'+flag,action='store_true')
    args = parser.parse_args()
    generate(args.path,args.outputs,args.shared,args.split,args.gobo,args.absent,args.shutter_index,args.random_modes,args.fidelity,args.channel_master,args.conditional_mode,args.banks,args.fixtures,args.dual_mode,args.shared_mode,args.cell_colors,args.mixed_gobo,args.moving,args.strobe_low,args.strobe_high,args.split_universes,args.variable_timing)
