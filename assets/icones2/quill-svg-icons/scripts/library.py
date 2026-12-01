#!/usr/bin/env python3
"""Rebuild, validate or update the Quill SVG source. Python 3.9+, stdlib only."""
import argparse
import base64
import hashlib
import html
import json
from pathlib import Path
import re
import shutil
import sys
import xml.etree.ElementTree as ET

SKILL = Path(__file__).resolve().parents[1]
SOURCE = SKILL / 'assets/library.json'
NS = 'http://www.w3.org/2000/svg'
TAGS = {'svg', 'title', 'g', 'path', 'rect', 'circle', 'ellipse', 'line', 'polygon', 'polyline'}
ATTRS = {'width', 'height', 'viewBox', 'version', 'd', 'x', 'y', 'rx', 'ry', 'r', 'cx', 'cy',
         'x1', 'y1', 'x2', 'y2', 'points', 'fill', 'fill-rule', 'stroke', 'stroke-width',
         'stroke-linecap', 'stroke-linejoin', 'stroke-miterlimit', 'stroke-dasharray',
         'stroke-dashoffset', 'opacity', 'fill-opacity', 'stroke-opacity', 'id'}

def digest(text):
    return hashlib.sha256(text.encode('utf-8')).hexdigest()

def check_svg(text):
    if '<!DOCTYPE' in text.upper() or '<!ENTITY' in text.upper():
        raise ValueError('DTD/entities are not supported')
    root = ET.fromstring(text)
    if root.tag != '{'+NS+'}svg' or root.get('viewBox') != '0 0 24 24':
        raise ValueError('expected SVG namespace and viewBox="0 0 24 24"')
    shapes = 0
    for element in root.iter():
        tag = element.tag.rsplit('}', 1)[-1]
        if tag not in TAGS:
            raise ValueError('unsupported element: '+tag)
        for key, value in element.attrib.items():
            if key not in ATTRS:
                raise ValueError('unsupported attribute: '+key)
            if re.search(r'url\s*\(|(?:NaN|Infinity)|://|data:', value, re.I):
                raise ValueError('external or non-finite attribute: '+key)
        if tag not in {'svg', 'title', 'g'}:
            shapes += 1
        if tag == 'path' and not element.get('d', '').strip():
            raise ValueError('empty path')
    if shapes == 0:
        raise ValueError('no drawable shapes')
    return root

def load_source(file):
    source = json.loads(Path(file).read_text(encoding='utf-8'))
    if source.get('schema_version') != 1 or not source.get('icons'):
        raise ValueError('expected nonempty schema_version=1 source')
    seen = set()
    for entry in source['icons']:
        name = entry['id']
        if not re.fullmatch(r'[a-z][a-z0-9]*(?:-[a-z0-9]+)*', name) or name in seen:
            raise ValueError('invalid or duplicate id: '+name)
        seen.add(name)
        if entry['file'] != name+'.svg':
            raise ValueError('file must equal id.svg: '+name)
        if not all(entry.get(k) for k in ['label', 'category', 'source']):
            raise ValueError('missing label/category/provenance: '+name)
        check_svg(entry['svg'])
        if entry.get('sha256') != digest(entry['svg']):
            raise ValueError('checksum mismatch: '+name+'; use update to register an edit')
        if 'monochromeFile' in entry:
            if entry['monochromeFile'] != 'monochrome/'+name+'.svg':
                raise ValueError('invalid monochrome path: '+name)
            check_svg(entry['monochromeSvg'])
            if entry.get('monochromeSha256') != digest(entry['monochromeSvg']):
                raise ValueError('monochrome checksum mismatch: '+name)
    return source

def write_outputs(source, destination, overwrite=False):
    rows = source['icons']
    outputs = {e['file']: e['svg'] for e in rows}
    outputs.update({e['monochromeFile']: e['monochromeSvg'] for e in rows
                    if 'monochromeFile' in e})
    manifest = {'viewBox': '0 0 24 24', 'count': len(rows), 'locale': 'pt-BR',
                'icons': [{k:v for k,v in e.items() if k not in {'svg', 'sha256', 'monochromeSvg', 'monochromeSha256'}} for e in rows]}
    outputs['manifest.json'] = json.dumps(manifest, ensure_ascii=False, indent=2)+'\n'
    outputs['office_word_icons.css'] = '''/* Multicolor SVGs; preserve the dq-icon-* contract. */
.dq-icon{display:inline-block;width:20px;height:20px;flex:0 0 auto;vertical-align:middle;background:transparent var(--dq-word-icon) center/contain no-repeat;mask:none;-webkit-mask:none}
.dq-office-btn-big .dq-icon{width:32px;height:32px}
.dq-office-btn:disabled .dq-icon{opacity:.38}
.dq-office-btn:not(.dq-office-btn-labeled) .dq-icon + .dq-office-btn-text{display:none}
''' + ''.join('.dq-icon-'+e['id']+'{--dq-word-icon:url("'+e['file']+'")}\n' for e in rows)
    sprite = ET.Element('svg', xmlns=NS)
    for entry in rows:
        symbol = ET.SubElement(sprite, 'symbol', id=entry['id'], viewBox='0 0 24 24')
        for child in check_svg(entry['svg']):
            if child.tag != '{'+NS+'}title':
                symbol.append(child)
    outputs['sprite.svg'] = ET.tostring(sprite, encoding='unicode')+'\n'
    def sheet(entries, columns=10):
        height = ((len(entries) + columns - 1) // columns) * 100
        parts = [f'<svg xmlns="{NS}" width="{columns*150}" height="{height}" viewBox="0 0 {columns*150} {height}">',
                 '<rect width="100%" height="100%" fill="white"/>']
        for index, entry in enumerate(entries):
            x, y = (index % columns)*150, (index // columns)*100
            icon = check_svg(entry['svg'])
            icon.set('x', str(x+51))
            icon.set('y', str(y+10))
            icon.set('width', '48')
            icon.set('height', '48')
            parts.append(ET.tostring(icon, encoding='unicode'))
            parts.append(f'<text x="{x+75}" y="{y+78}" text-anchor="middle" font-family="Arial" font-size="10">{html.escape(entry["id"])}</text>')
        return ''.join(parts)+'</svg>\n'
    outputs['catalogo.svg'] = sheet(rows)
    principal = {'paste', 'cut', 'copy', 'copystyle', 'bold', 'italic',
                 'underline', 'fontcolor', 'undo', 'redo', 'search', 'inserttable'}
    outputs['previa.svg'] = sheet([e for e in rows if e['id'] in principal
                                  or 'revisão 2026-11-30' in e['source']], 8)
    cards = []
    for entry in rows:
        uri = 'data:image/svg+xml;base64,'+base64.b64encode(entry['svg'].encode()).decode()
        samples = ''.join(f'<img src="{uri}" width="{n}" height="{n}" alt="">' for n in [16,20,24,32,48])
        title = html.escape(entry['label'])
        search = html.escape(entry['id']+' '+entry['label']+' '+entry['category'], quote=True)
        cards.append(f'<article data-search="{search}"><div>{samples}</div><b>{title}</b><p>{entry["id"]}.svg</p><small>{html.escape(entry["category"])}</small></article>')
    outputs['catalogo.html'] = '''<!doctype html><html lang="pt-BR"><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1"><title>Quill SVG</title><style>
body{font:14px system-ui;margin:32px;background:#f5f7fa;color:#3b3b3b}input{font:inherit;padding:12px;width:340px;max-width:90%}.grid{display:grid;grid-template-columns:repeat(auto-fit,minmax(280px,1fr));gap:12px;margin-top:24px}article{padding:18px;background:white;border:1px solid #dfe4ea;border-radius:8px}article>div{display:flex;align-items:center;gap:16px;height:64px}p,small{color:#66717e}[hidden]{display:none}</style><h1>Quill — SVGs editáveis</h1><p>Amostras em 16, 20, 24, 32 e 48 px. Tema claro.</p><input type="search" aria-label="Buscar ícones" placeholder="Buscar função, nome ou categoria"><div class="grid">'''+''.join(cards)+'''</div><script>const norm=s=>s.normalize('NFD').replace(/[\u0300-\u036f]/g,'').toLowerCase();document.querySelector('input').addEventListener('input',e=>{const q=norm(e.target.value);document.querySelectorAll('article').forEach(a=>a.hidden=!norm(a.dataset.search).includes(q))});</script></html>'''
    for license_file in (SKILL/'assets/licencas').glob('*.txt'):
        outputs['licencas/'+license_file.name] = license_file.read_text(encoding='utf-8')
    destination = Path(destination)
    conflicts = [name for name, text in outputs.items() if (destination/name).exists()
                 and (destination/name).read_text(encoding='utf-8') != text]
    if conflicts and not overwrite:
        raise ValueError('different existing files; use a new output folder or --overwrite: '+', '.join(conflicts[:8]))
    for name, text in outputs.items():
        target = destination/name
        target.parent.mkdir(parents=True, exist_ok=True)
        target.write_text(text, encoding='utf-8')
    return {'icons':len(rows), 'files_written':len(outputs), 'output':str(destination.resolve())}

def main():
    parser = argparse.ArgumentParser(description=__doc__)
    sub = parser.add_subparsers(dest='command', required=True)
    for command in ['build', 'validate', 'update']:
        p = sub.add_parser(command)
        p.add_argument('--source', type=Path, default=SOURCE)
        if command == 'build':
            p.add_argument('--out', type=Path, required=True)
            p.add_argument('--overwrite', action='store_true')
        elif command == 'validate':
            p.add_argument('--against', type=Path, help='compare every SVG byte with an existing directory')
        else:
            p.add_argument('--id', required=True)
            p.add_argument('--svg', type=Path, required=True)
            p.add_argument('--label')
            p.add_argument('--category')
            p.add_argument('--origin', required=True)
            p.add_argument('--monochrome-svg', type=Path)
    args = parser.parse_args()
    try:
        source = load_source(args.source)
        if args.command == 'build':
            result = write_outputs(source, args.out, args.overwrite)
        elif args.command == 'validate':
            if args.against:
                mismatches = [e['file'] for e in source['icons'] if not (args.against/e['file']).exists()
                              or (args.against/e['file']).read_bytes() != e['svg'].encode('utf-8')]
                mismatches += [e['monochromeFile'] for e in source['icons']
                               if 'monochromeFile' in e and
                               (not (args.against/e['monochromeFile']).exists() or
                                (args.against/e['monochromeFile']).read_bytes() != e['monochromeSvg'].encode('utf-8'))]
                if mismatches:
                    raise ValueError('baseline mismatch: '+', '.join(mismatches[:10]))
            result = {'icons':len(source['icons']), 'checksums':'ok', 'structure':'ok',
                      'byte_identity':bool(args.against), 'visual_quality':'requires render and inspection'}
        else:
            svg = args.svg.read_text(encoding='utf-8')
            check_svg(svg)
            entry = next((e for e in source['icons'] if e['id']==args.id), None)
            if entry is None:
                if not args.label or not args.category:
                    raise ValueError('new icons need --label and --category')
                entry = {'id':args.id, 'file':args.id+'.svg'}
                source['icons'].append(entry)
            entry.update(svg=svg, sha256=digest(svg), source=args.origin)
            if args.monochrome_svg:
                mono = args.monochrome_svg.read_text(encoding='utf-8')
                check_svg(mono)
                entry.update(monochromeFile='monochrome/'+args.id+'.svg',
                             monochromeSvg=mono, monochromeSha256=digest(mono),
                             monochromeSource='Variante de contorno original dart_quill; 2026-12-01')
            if args.label: entry['label'] = args.label
            if args.category: entry['category'] = args.category
            # Validate before replacing the source; atomic rename avoids partial JSON.
            temporary = args.source.with_suffix('.candidate.json')
            if temporary.exists():
                raise ValueError('candidate file already exists: '+str(temporary))
            try:
                temporary.write_text(json.dumps(source,ensure_ascii=False,indent=2)+'\n',encoding='utf-8')
                load_source(temporary)
                temporary.replace(args.source)
            finally:
                if temporary.exists(): temporary.unlink()
            result = {'updated':args.id, 'source':str(args.source)}
        print(json.dumps(result,ensure_ascii=False))
        return 0
    except (OSError, ValueError, KeyError, ET.ParseError) as exc:
        print('error: '+str(exc),file=sys.stderr)
        return 1

if __name__ == '__main__':
    sys.exit(main())
