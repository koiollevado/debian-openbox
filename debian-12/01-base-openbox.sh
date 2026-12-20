#!/bin/bash
# 01-base-openbox.sh — pacotes base do Openbox
set -euo pipefail
DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
source "$DIR/lib/common.sh"

require_root
log "Início: 01-base-openbox ($(date '+%F %T'))"

log "Atualizando índices..."
apt-get update -qq || die "apt update falhou"

log "Upgrade do sistema base..."
DEBIAN_FRONTEND=noninteractive apt-get -y \
    -o Dpkg::Options::="--force-confdef" \
    -o Dpkg::Options::="--force-confold" \
    upgrade || warn "upgrade retornou erro (continuando)."

# Grupos separados para diagnóstico rápido. Se um grupo falhar, cada pacote é
# tentado individualmente; só pacotes ESSENCIAIS (abaixo) derrubam a etapa.
# - xorg: servidor X e utilitários que --no-install-recommends não traria
# - conky-std: no Debian 12 "conky" é pacote virtual
# - bsdmainutils: fornece 'ncal' (usado pelo conkyrc)
# - dmz-cursor-theme: cursor referenciado no Xresources
# - unzip: usado pelo 04 para extrair temas e ícones
declare -A GRUPOS=(
    [xorg]="xserver-xorg x11-xserver-utils dbus-x11 policykit-1 libpam-systemd"
    [window_manager]="openbox obmenu obconf lxappearance"
    [terminal_editor]="lxterminal geany"
    [sessao_grafica]="xinit slim"
    [desktop_util]="feh pcmanfm conky-std plank bsdmainutils dmz-cursor-theme"
    [audio]="pulseaudio pavucontrol"
    [rede_utils]="wget curl"
    [arquivos]="p7zip-full p7zip-rar xarchiver unzip"
    [captura_midia]="gnome-screenshot vlc"
    [fontes]="fonts-dejavu fonts-liberation"
)
ORDEM=(xorg window_manager terminal_editor sessao_grafica desktop_util \
       audio rede_utils arquivos captura_midia fontes)
ESSENCIAIS=(xserver-xorg openbox xinit slim pcmanfm lxterminal)

FALHAS=()
for grupo in "${ORDEM[@]}"; do
    log "Grupo: $grupo"
    read -r -a pkgs <<< "${GRUPOS[$grupo]}"
    if DEBIAN_FRONTEND=noninteractive apt-get install -y --no-install-recommends "${pkgs[@]}"; then
        continue
    fi
    warn "Grupo '$grupo' falhou; tentando pacote a pacote..."
    for p in "${pkgs[@]}"; do
        ensure_pkg "$p" || FALHAS+=("$p")
    done
done

for p in "${ESSENCIAIS[@]}"; do
    pkg_installed "$p" || die "Pacote essencial ausente: $p. Veja $LOGFILE."
done
if (( ${#FALHAS[@]} > 0 )); then
    warn "Pacotes opcionais que falharam: ${FALHAS[*]}"
fi

log "Limpando cache..."
apt-get -y autoremove --purge || true
apt-get -y clean || true

marcar_etapa "01-base-openbox"
log "✅ Base Openbox instalada."
