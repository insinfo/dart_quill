#!/bin/sh
# Renderiza ícones em 1x com o VectorCraft CLI, amplia 4x SEM suavizar
# (para enxergar cada pixel) e monta folhas de contato rotuladas.
#
# Uso (da raiz do repositório):
#   sh assets/word_icons/scripts/render_review.sh              # todos
#   sh assets/word_icons/scripts/render_review.sh bold cut ... # só estes
#
# Saída: $OUT (padrão: $TMPDIR/word_icons_review)/sheet_*.png — abra cada
# folha com a ferramenta de leitura de imagem e confira nitidez e desenho.
#
# Por que o VectorCraft e não o ImageMagick: o renderizador SVG embutido do
# ImageMagick (MSVG) DESCARTA os contornos destes SVGs — a tesoura e o
# disquete somem. O ImageMagick só é usado aqui para ampliar e montar.
set -eu

VC="${VECTORCRAFT_CLI:-/Volumes/ssd_dock/tools/vectorcraft-cli-0.25.1-macos-universal/vectorcraft-cli}"
FONT="${REVIEW_FONT:-/Library/Fonts/Arial Unicode.ttf}"
OUT="${OUT:-${TMPDIR:-/tmp}/word_icons_review}"
PER_SHEET="${PER_SHEET:-48}"
SVG_DIR="$(cd "$(dirname "$0")/../svg" && pwd)"

[ -x "$VC" ] || { echo "VectorCraft CLI não encontrado: $VC (defina VECTORCRAFT_CLI)" >&2; exit 1; }
command -v magick >/dev/null || { echo "ImageMagick (magick) não encontrado" >&2; exit 1; }

mkdir -p "$OUT/1x" "$OUT/4x"

if [ "$#" -gt 0 ]; then
  names="$*"
else
  names=$(cd "$SVG_DIR" && ls *.svg | sed 's/\.svg$//')
fi

# 1x: tamanho real do botão (20 px, ou 28 px no "Colar" grande).
for n in $names; do
  "$VC" convert "$SVG_DIR/$n.svg" "$OUT/1x/$n.png" --ppi 72 >/dev/null 2>&1 \
    || echo "falhou ao renderizar: $n" >&2
  magick "$OUT/1x/$n.png" -background white -flatten -filter point \
    -resize 400% "$OUT/4x/$n.png"
done

# Folhas de contato. O rótulo precisa de fonte explícita e de -label ANTES
# dos arquivos; sem isso o montage sai sem nomes.
rm -f "$OUT"/sheet_*.png
i=0
batch=""
k=0
for n in $names; do
  batch="$batch $OUT/4x/$n.png"
  k=$((k + 1))
  if [ "$k" -eq "$PER_SHEET" ]; then
    i=$((i + 1))
    # shellcheck disable=SC2086
    magick montage -font "$FONT" -pointsize 11 -label '%t' $batch \
      -tile 8x -geometry 80x80+14+6 -background '#F3F3F3' \
      "$OUT/sheet_$(printf %02d $i).png"
    batch=""
    k=0
  fi
done
if [ -n "$batch" ]; then
  i=$((i + 1))
  # shellcheck disable=SC2086
  magick montage -font "$FONT" -pointsize 11 -label '%t' $batch \
    -tile 8x -geometry 80x80+14+6 -background '#F3F3F3' \
    "$OUT/sheet_$(printf %02d $i).png"
fi

ls "$OUT"/sheet_*.png
