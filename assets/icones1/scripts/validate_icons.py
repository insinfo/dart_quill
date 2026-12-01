#!/usr/bin/env python3
"""Valida os ícones SVG estilo Word do dart_quill.

Regras que um modelo (ou uma pessoa) costuma quebrar sem perceber:

  * grade: <svg> quadrado, 20x20 (ou 28x28 no "Colar" grande), viewBox igual;
  * nitidez: traço de 1 px horizontal/vertical em coordenada x.5; retângulo
    com contorno de 1 px em x.5 com largura/altura inteiras; retângulo só
    preenchido com bordas inteiras (meio pixel vira borrão em 1x);
  * paleta: toda cor tem de ser uma constante da paleta do gerador;
  * nada de <text>, <image>, <style>, <script>, <foreignObject> ou href
    externo (o ícone tem de ser só geometria);
  * cobertura: todo nome usado pelo editor (lib/assets/office_word_icons.css)
    existe, e word_icons.css tem uma classe por SVG.

Uso (da raiz do repositório):

    python3 assets/word_icons/scripts/validate_icons.py [--strict]

Sem --strict, bordas de meio pixel em retângulos só preenchidos são avisos;
com --strict viram erros. Sai com código 1 se houver erro.
Só biblioteca padrão (Python 3.8+).
"""
import pathlib
import re
import sys
import xml.etree.ElementTree as ET

ROOT = pathlib.Path(__file__).resolve().parents[3]
ICONS = ROOT / 'assets/word_icons'
SVG_DIR = ICONS / 'svg'
GENERATOR = ROOT / 'tool/build_word_icons.dart'
EDITOR_CSS = ROOT / 'lib/assets/office_word_icons.css'
OUT_CSS = ICONS / 'word_icons.css'

NS = '{http://www.w3.org/2000/svg}'
FORBIDDEN = {'text', 'image', 'style', 'script', 'foreignObject', 'use'}
SIZES = {20, 28}


def palette():
    src = GENERATOR.read_text(encoding='utf-8')
    return {m.upper() for m in re.findall(r"^const \w+ = '(#[0-9A-Fa-f]{6})';",
                                          src, re.M)}


def frac(v):
    return abs(v - round(v))


def is_half(v):
    return abs(frac(v) - 0.5) < 1e-6


def is_int(v):
    return frac(v) < 1e-6


def num(el, attr, default=0.0):
    v = el.get(attr)
    return float(v) if v is not None else default


def check_file(path, colors, strict):
    errors, warns = [], []
    name = path.stem
    try:
        root = ET.parse(path).getroot()
    except ET.ParseError as e:
        return [f'{name}: XML inválido ({e})'], []

    w, h = root.get('width'), root.get('height')
    vb = (root.get('viewBox') or '').split()
    if not (w and h and w == h and int(w) in SIZES):
        errors.append(f'{name}: tamanho {w}x{h} fora da grade (20 ou 28)')
    elif vb != ['0', '0', w, h]:
        errors.append(f'{name}: viewBox {vb} diferente de 0 0 {w} {h}')

    for el in root.iter():
        tag = el.tag.replace(NS, '')
        if tag in FORBIDDEN:
            errors.append(f'{name}: elemento <{tag}> proibido')
        for attr in ('href', '{http://www.w3.org/1999/xlink}href'):
            if el.get(attr):
                errors.append(f'{name}: referência externa em <{tag}>')
        for attr in ('fill', 'stroke'):
            v = el.get(attr)
            if v and v != 'none' and v.upper() not in colors:
                errors.append(f'{name}: cor {v} fora da paleta em <{tag} {attr}>')

        stroke = el.get('stroke')
        sw = num(el, 'stroke-width', 1.0)
        if tag == 'rect':
            x, y = num(el, 'x'), num(el, 'y')
            rw, rh = num(el, 'width'), num(el, 'height')
            if stroke and stroke != 'none':
                odd = round(sw) % 2 == 1 and is_int(sw)
                want = is_half if odd else is_int
                if is_int(sw) and not (want(x) and want(y)
                                       and is_int(rw) and is_int(rh)):
                    errors.append(
                        f'{name}: <rect> com contorno {sw:g}px fora da grade '
                        f'(x={x:g} y={y:g} w={rw:g} h={rh:g})')
            elif not all(is_int(v) for v in (x, y, x + rw, y + rh)):
                msg = (f'{name}: <rect> preenchido com borda em fração de '
                       f'pixel (x={x:g} y={y:g} w={rw:g} h={rh:g})')
                (errors if strict else warns).append(msg)
        elif tag == 'path' and stroke and stroke != 'none' and sw == 1.0:
            d = el.get('d', '')
            m = re.fullmatch(r'M(-?[\d.]+) (-?[\d.]+)([HV])(-?[\d.]+)', d)
            if m:
                x, y = float(m.group(1)), float(m.group(2))
                coord = y if m.group(3) == 'H' else x
                if not is_half(coord):
                    errors.append(
                        f'{name}: linha {m.group(3)} de 1px fora do meio '
                        f'pixel ({d})')
    return errors, warns


def main():
    strict = '--strict' in sys.argv
    colors = palette()
    files = sorted(SVG_DIR.glob('*.svg'))
    errors, warns = [], []
    for f in files:
        e, w = check_file(f, colors, strict)
        errors += e
        warns += w

    names = {f.stem for f in files}
    used = set(re.findall(r'^\.dq-icon-([a-z0-9-]+)',
                          EDITOR_CSS.read_text(encoding='utf-8'), re.M))
    for missing in sorted(used - names):
        errors.append(f'falta o ícone "{missing}" usado pelo editor')
    css = set(re.findall(r'^\.dq-icon-([a-z0-9-]+)',
                         OUT_CSS.read_text(encoding='utf-8'), re.M))
    for n in sorted(names ^ css):
        errors.append(f'word_icons.css e svg/ divergem em "{n}" '
                      '(rode o gerador de novo)')

    for w in warns:
        print('aviso:', w)
    for e in errors:
        print('ERRO:', e)
    print(f'{len(files)} ícones, {len(errors)} erro(s), {len(warns)} aviso(s); '
          f'paleta de {len(colors)} cores; {len(used)} usados pelo editor.')
    return 1 if errors else 0


if __name__ == '__main__':
    sys.exit(main())
