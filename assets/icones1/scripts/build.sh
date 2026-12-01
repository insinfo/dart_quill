#!/bin/sh
# Ciclo completo: gera os SVGs/CSS/folha a partir do gerador Dart, valida
# (modo estrito), exporta o .cdr e monta as folhas de revisão.
#
# Uso (da raiz do repositório):
#   sh assets/word_icons/scripts/build.sh            # tudo
#   sh assets/word_icons/scripts/build.sh bold cut   # revisão só destes
set -eu

ROOT="$(cd "$(dirname "$0")/../../.." && pwd)"
cd "$ROOT"

dart run tool/build_word_icons.dart
python3 assets/word_icons/scripts/validate_icons.py --strict
sh assets/word_icons/scripts/export_cdr.sh
sh assets/word_icons/scripts/render_review.sh "$@"
