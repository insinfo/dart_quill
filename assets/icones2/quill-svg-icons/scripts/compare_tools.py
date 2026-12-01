#!/usr/bin/env python3
"""Compare SVG import/export with installed CLIs, using six representative icons."""
import argparse
import io
import json
from pathlib import Path
import subprocess
import sys
import time

def main():
    parser=argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--icons',type=Path,required=True)
    parser.add_argument('--out',type=Path,required=True)
    parser.add_argument('--vectorcraft',default='/Volumes/ssd_dock/tools/vectorcraft-cli-0.25.1-macos-universal/vectorcraft-cli')
    parser.add_argument('--tracedraw',default='/Applications/TraceDraw.app/Contents/MacOS/tracedraw-cli')
    args=parser.parse_args()
    import cairosvg
    from PIL import Image,ImageChops,ImageStat
    def render(file):
        im=Image.open(io.BytesIO(cairosvg.svg2png(url=str(file),output_width=96,output_height=96))).convert('RGBA')
        bg=Image.new('RGBA',(96,96),'white');bg.alpha_composite(im)
        return bg.convert('RGB')
    args.out.mkdir(parents=True,exist_ok=True)
    records=[]
    for name in ['paste','cut','bold','insertimage','comment','border-no']:
        source=args.icons/(name+'.svg');original=render(source)
        for tool,command in [('VectorCraft',[args.vectorcraft,'--safe-mode','convert']),('TraceDraw',[args.tracedraw,'convert'])]:
            target=args.out/(name+'-'+tool+'.svg');start=time.perf_counter()
            record={'tool':tool,'icon':name}
            try:
                result=subprocess.run(command+[str(source),str(target)],capture_output=True,text=True,timeout=30)
                record.update(returncode=result.returncode,stdout=result.stdout.strip(),stderr=result.stderr.strip(),seconds=round(time.perf_counter()-start,3))
                if result.returncode==0:
                    diff=ImageChops.difference(original,render(target))
                    record['mean_absolute_rgb_error_0_255']=round(sum(ImageStat.Stat(diff).mean)/3,6)
            except (OSError,subprocess.TimeoutExpired) as exc:
                record['error']=str(exc)
            records.append(record)
    report={'method':'SVG → CLI → SVG, both rendered by CairoSVG at 96px on white; timing includes process startup',
            'records':records,'limits':'six icons only; zero raster difference is not a quality score against Word'}
    (args.out/'comparison.json').write_text(json.dumps(report,ensure_ascii=False,indent=2)+'\n')
    print(json.dumps(report,ensure_ascii=False))
    return 1 if any(r.get('returncode')!=0 for r in records) else 0

if __name__=='__main__':
    sys.exit(main())
