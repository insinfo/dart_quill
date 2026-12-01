#!/bin/sh
# Converte a folha única (word_icons_sheet.svg) em .cdr editável no
# CorelDRAW e no TraceDraw, confere o arquivo gravado e o renderiza de volta
# para PNG, para provar que a ida e volta não perdeu nada.
#
# Uso (da raiz do repositório):
#   sh assets/word_icons/scripts/export_cdr.sh [versão-cdr]
#
# A versão do .cdr é opcional (7 a 27; padrão: a mais nova que o TraceDraw
# grava). Ex.: 24 para abrir num CorelDRAW 2022.
#
# ATENÇÃO: use sempre `tracedraw-cli`. O binário `tracedraw` (sem -cli) é o
# editor gráfico: até `tracedraw --help` abre a janela e não termina.
set -eu

TD="${TRACEDRAW_CLI:-/Applications/TraceDraw.app/Contents/MacOS/tracedraw-cli}"
DIR="$(cd "$(dirname "$0")/.." && pwd)"
OUT="${OUT:-${TMPDIR:-/tmp}/word_icons_review}"

[ -x "$TD" ] || { echo "tracedraw-cli não encontrado: $TD (defina TRACEDRAW_CLI)" >&2; exit 1; }
mkdir -p "$OUT"

if [ "${1:-}" != "" ]; then
  TRACEDRAW_CDR_VERSION="$1" "$TD" convert "$DIR/word_icons_sheet.svg" "$DIR/word_icons_sheet.cdr"
else
  "$TD" convert "$DIR/word_icons_sheet.svg" "$DIR/word_icons_sheet.cdr"
fi

# O que um leitor de .cdr estranharia no arquivo gravado ("no findings" = ok).
"$TD" check "$DIR/word_icons_sheet.cdr"

# Ida e volta: renderiza o .cdr (2x) para conferir visualmente.
TRACEDRAW_DPI=192 "$TD" convert "$DIR/word_icons_sheet.cdr" "$OUT/cdr_roundtrip.png"
echo "$OUT/cdr_roundtrip.png"
