#!/usr/bin/env python3
"""Extract selected CDR-exported paths or a local Fluent glyph into a normalized SVG."""
import argparse
import html
from pathlib import Path
import re
import sys
import xml.etree.ElementTree as ET

def main():
    parser=argparse.ArgumentParser(description=__doc__)
    sub=parser.add_subparsers(dest='mode',required=True)
    cdr=sub.add_parser('cdr-svg',help='use the TraceDraw-exported SVG; only selected path objects')
    cdr.add_argument('--input',type=Path,required=True)
    cdr.add_argument('--object-id',required=True)
    fluent=sub.add_parser('fluent',help='read a glyph from a local TTF and Dart mapping')
    fluent.add_argument('--font',type=Path,required=True)
    fluent.add_argument('--mapping',type=Path,required=True)
    fluent.add_argument('--glyph',required=True)
    for p in [cdr,fluent]:
        p.add_argument('--out',type=Path,required=True)
        p.add_argument('--label',required=True)
        p.add_argument('--extent',type=float,default=18)
    args=parser.parse_args()
    if not 2<=args.extent<=21: parser.error('extent must be 2..21')
    from fontTools.pens.boundsPen import BoundsPen
    from fontTools.pens.svgPathPen import SVGPathPen
    from fontTools.pens.transformPen import TransformPen
    from fontTools.svgLib.path import parse_path
    from fontTools.ttLib import TTFont
    number=lambda v: ('%.3f'%v).rstrip('0').rstrip('.') or '0'
    body=[]
    if args.mode=='cdr-svg':
        root=ET.parse(args.input).getroot()
        parents={child:parent for parent in root.iter() for child in parent}
        obj=next((e for e in root.iter() if e.get('id')==args.object_id),None)
        if obj is None: parser.error('object id not found')
        ancestor=obj
        while ancestor is not None:
            if 'transform' in ancestor.attrib:
                parser.error('ancestor transform detected; flatten transforms before extracting')
            ancestor=parents.get(ancestor)
        paths=[];bounds=BoundsPen(None)
        for e in obj.iter():
            if e.tag.rsplit('}',1)[-1] not in {'g','path'} or 'transform' in e.attrib:
                parser.error('selected object must contain only flattened paths/groups, no bitmap or text')
            if e.tag.endswith('path'):
                if e.get('stroke','none')!='none': parser.error('expand strokes before extraction')
                if 'fill' not in e.attrib: parser.error('resolve inherited fill before extraction')
                parse_path(e.attrib['d'],bounds);paths.append(e)
        if not bounds.bounds: parser.error('selected object has no geometry')
        x0,y0,x1,y1=bounds.bounds
        if max(x1-x0,y1-y0)<=0: parser.error('zero-size object')
        scale=args.extent/max(x1-x0,y1-y0)
        transform=(scale,0,0,scale,12-(x0+x1)*scale/2,12-(y0+y1)*scale/2)
        for e in paths:
            pen=SVGPathPen(None,ntos=number)
            parse_path(e.attrib['d'],TransformPen(pen,transform))
            body.append('<path fill="'+html.escape(e.attrib['fill'],quote=True)+'" fill-rule="'+e.get('fill-rule','nonzero')+'" d="'+pen.getCommands()+'"/>')
    else:
        mapping=dict(re.findall(r'static const IconData (\w+)\s*=\s*IconData\(0x([0-9A-Fa-f]+)',args.mapping.read_text()))
        if args.glyph not in mapping: parser.error('glyph name not found in Dart mapping')
        font=TTFont(args.font);glyphs=font.getGlyphSet()
        glyph=glyphs[font.getBestCmap()[int(mapping[args.glyph],16)]]
        bounds=BoundsPen(glyphs);glyph.draw(bounds)
        if not bounds.bounds: parser.error('glyph has no geometry')
        x0,y0,x1,y1=bounds.bounds
        em=font['head'].unitsPerEm;scale=24/em;tx=0;ty=24
        if min(x0*scale,24-y1*scale)<1.5 or max(x1*scale,24-y0*scale)>22.5:
            scale=min(scale,21/(x1-x0),21/(y1-y0));tx=12-(x0+x1)*scale/2;ty=12+(y0+y1)*scale/2
        pen=SVGPathPen(glyphs,ntos=number);glyph.draw(TransformPen(pen,(scale,0,0,-scale,tx,ty)))
        body.append('<path fill="#3B3B3B" d="'+pen.getCommands()+'"/>')
    from library import check_svg
    svg='<svg xmlns="http://www.w3.org/2000/svg" width="24" height="24" viewBox="0 0 24 24"><title>'+html.escape(args.label)+'</title>'+''.join(body)+'</svg>\n'
    check_svg(svg)
    args.out.parent.mkdir(parents=True,exist_ok=True)
    if args.out.exists(): parser.error('choose a new output filename; preserve existing assets')
    args.out.write_text(svg,encoding='utf-8')
    print(args.out)

if __name__=='__main__':
    try: main()
    except (OSError,ValueError,KeyError,ET.ParseError) as exc:
        print('error: '+str(exc),file=sys.stderr);sys.exit(1)
