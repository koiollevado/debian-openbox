#!/bin/bash
# organizar-temas.sh — separa os pacotes em icones/ e temas/ (rode UMA vez,
# dentro de debian-12/temas-icones). O script 04 extrai de cada pasta.
set -euo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")"
mkdir -p icones temas

mover() {   # mover <destino> <arquivos...>
    local dest="$1"; shift
    local f
    for f in "$@"; do
        if [[ -e "$f" ]]; then mv -v "$f" "$dest/"; fi
    done
}

# Ícones (Suru 4All = xaa xab xac)
mover icones lacapitaine.zip Win10IconPackv0.1.zip xaa xab xac
# Temas (zips e temas Openbox .obt)
shopt -s nullglob
mover temas Win8.zip Win10.zip themes.zip *.obt
shopt -u nullglob

echo "Pronto. O que sobrou nesta pasta (imagens/rascunhos) pode ser apagado:"
ls -1
