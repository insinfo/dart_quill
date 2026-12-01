#!/usr/bin/env python3
"""Render all source icons at target sizes, report margins, and build PNG review sheets."""
import argparse
import io
import json
import math
from pathlib import Path
import sys

from library import SOURCE, load_source

def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--source', type=Path, default=SOURCE)
    parser.add_argument('--out', type=Path, required=True)
    parser.add_argument('--sizes', type=int, nargs='+', default=[16,20,24,32,48])
    parser.add_argument('--only', help='comma-separated ids')
    args = parser.parse_args()
    try:
        import cairosvg
        from PIL import Image, ImageDraw
    except ImportError:
        parser.error('install scripts/requirements.txt in a venv; CairoSVG also needs native Cairo')
    if any(s<8 or s>512 for s in args.sizes):
        parser.error('sizes must be between 8 and 512')
    rows = load_source(args.source)['icons']
    if args.only:
        names=set(args.only.split(','))
        missing=names-{e['id'] for e in rows}
        if missing: parser.error('unknown ids: '+', '.join(sorted(missing)))
        rows=[e for e in rows if e['id'] in names]
    args.out.mkdir(parents=True, exist_ok=True)
    report={'icons':len(rows),'sizes':args.sizes,'renders':0,'errors':[],
            'scope':'raster emptiness, alpha at canvas edges, and padded-canvas overflow; not a proof of visual fidelity'}
    previews=[]
    for entry in rows:
        for size in args.sizes:
            image=Image.open(io.BytesIO(cairosvg.svg2png(bytestring=entry['svg'].encode(),output_width=size,output_height=size))).convert('RGBA')
            bbox=image.getchannel('A').getbbox()
            if not bbox:
                report['errors'].append({'id':entry['id'],'size':size,'error':'empty'})
            elif size>=24 and (bbox[0]==0 or bbox[1]==0 or bbox[2]==size or bbox[3]==size):
                report['errors'].append({'id':entry['id'],'size':size,'error':'alpha touches canvas edge'})
            target=args.out/str(size)/entry['file'].replace('.svg','.png')
            target.parent.mkdir(exist_ok=True)
            image.save(target)
            report['renders']+=1
        # Padded canvas reveals nearby geometry that a tight viewBox would clip.
        padded=entry['svg'].replace('viewBox="0 0 24 24"','viewBox="-4 -4 32 32"',1)
        alpha=Image.open(io.BytesIO(cairosvg.svg2png(bytestring=padded.encode(),output_width=128,output_height=128))).getchannel('A')
        bb=alpha.getbbox()
        if bb and (bb[0]<16 or bb[1]<16 or bb[2]>112 or bb[3]>112):
            report['errors'].append({'id':entry['id'],'error':'geometry extends beyond 24-unit canvas'})
        previews.append(Image.open(io.BytesIO(cairosvg.svg2png(bytestring=entry['svg'].encode(),output_width=48,output_height=48))).convert('RGBA'))
    # Read every sheet; checking only the first sheet misses the extended family.
    for first in range(0,len(rows),80):
        group=rows[first:first+80]
        sheet=Image.new('RGB',(1280,math.ceil(len(group)/8)*116),'#F5F7FA')
        draw=ImageDraw.Draw(sheet)
        for i,entry in enumerate(group):
            x=(i%8)*160;y=(i//8)*116
            draw.rounded_rectangle((x+4,y+4,x+155,y+111),radius=7,fill='white',outline='#DFE4EB')
            sheet.paste(previews[first+i],(x+56,y+10),previews[first+i])
            small=Image.open(io.BytesIO(cairosvg.svg2png(bytestring=entry['svg'].encode(),output_width=20,output_height=20))).convert('RGBA')
            sheet.paste(small,(x+70,y+65),small)
            draw.text((x+10,y+93),entry['id'],fill='#3B3B3B')
        sheet.save(args.out/f'contact-{first//80+1:02d}.png')
    (args.out/'render-report.json').write_text(json.dumps(report,ensure_ascii=False,indent=2)+'\n')
    print(json.dumps(report,ensure_ascii=False))
    return 1 if report['errors'] else 0

if __name__=='__main__':
    sys.exit(main())
