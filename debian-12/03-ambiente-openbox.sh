#!/bin/bash
# 03-ambiente-openbox.sh — menu, rc.xml, conky, Xresources, wallpapers, autostart
# Uso: sudo bash 03-ambiente-openbox.sh [usuario] [--force-xinitrc]
set -euo pipefail
DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
source "$DIR/lib/common.sh"

require_root
log "Início: 03-ambiente-openbox ($(date '+%F %T'))"

USUARIO=""; FORCE_XINITRC=0
for arg in "$@"; do
    case "$arg" in
        --force-xinitrc) FORCE_XINITRC=1 ;;
        --*) die "Opção desconhecida: $arg" ;;
        *)   USUARIO="$arg" ;;
    esac
done
resolve_target_user "$USUARIO" \
    || die "Não foi possível determinar o usuário-alvo (use: sudo bash $0 <usuario>)."
log "Usuário-alvo: $TARGET_USER ($TARGET_HOME)"

safe_copy() {
    local src="$1" dst="$2" mode="$3" required="${4:-1}"
    if [[ ! -f "$src" ]]; then
        if [[ "$required" == "1" ]]; then die "Fonte ausente: $src"; fi
        warn "Fonte opcional ausente: $src"
        return 0
    fi
    if [[ -f "$dst" ]] && ! cmp -s "$src" "$dst"; then
        cp -a "$dst" "${dst}.bak.$(date +%Y%m%d%H%M%S)"
        warn "Backup: ${dst}.bak.*"
    fi
    install -m "$mode" -o "$TARGET_USER" -g "$TARGET_GROUP" "$src" "$dst"
    log "  → $(basename "$dst")"
}

# .xinitrc: preserva o do script 02 (marcado); só sobrescreve com --force-xinitrc
XINITRC_DST="$TARGET_HOME/.xinitrc"
if [[ -f "$XINITRC_DST" ]] && grep -q 'gerenciado-por-instalacao-openbox' "$XINITRC_DST" \
   && (( ! FORCE_XINITRC )); then
    log ".xinitrc preservado (gerenciado pelo script 02)."
else
    safe_copy "$PROJ_DIR/config/xinitrc" "$XINITRC_DST" 755 1
fi

safe_copy "$PROJ_DIR/config/conkyrc"    "$TARGET_HOME/.conkyrc"    644 1
safe_copy "$PROJ_DIR/config/Xresources" "$TARGET_HOME/.Xresources" 644 0

# Interface de rede: troca a 'enp4s4' fixa do conkyrc pela interface real
detect_iface() {
    local i
    for i in /sys/class/net/*; do          # 1ª opção: interface física
        i="${i##*/}"
        [[ "$i" == "lo" ]] && continue
        if [[ -e "/sys/class/net/$i/device" ]]; then echo "$i"; return 0; fi
    done
    for i in /sys/class/net/*; do          # 2ª opção: qualquer uma exceto lo
        i="${i##*/}"
        if [[ "$i" != "lo" && "$i" != "*" ]]; then echo "$i"; return 0; fi
    done
    return 1
}
CONKYRC="$TARGET_HOME/.conkyrc"
if [[ -f "$CONKYRC" ]] && grep -q 'enp4s4' "$CONKYRC"; then
    IFACE="$(detect_iface || true)"
    if [[ -n "$IFACE" ]]; then
        sed -i "s/enp4s4/$IFACE/g" "$CONKYRC"
        log "conkyrc: interface ajustada para $IFACE"
    else
        warn "Não foi possível detectar a interface; conkyrc mantém enp4s4."
    fi
fi

# Wallpapers
WALLPAPER_DIR="$TARGET_HOME/.wallpapers"
install -d -m 755 -o "$TARGET_USER" -g "$TARGET_GROUP" "$WALLPAPER_DIR"
n=0
shopt -s nullglob
for f in "$PROJ_DIR"/wallpapers/*; do
    [[ -f "$f" ]] || continue
    [[ -e "$WALLPAPER_DIR/$(basename "$f")" ]] || cp "$f" "$WALLPAPER_DIR/"
    n=$((n+1))
done
shopt -u nullglob
chown -R "$TARGET_USER:$TARGET_GROUP" "$WALLPAPER_DIR"
if (( n > 0 )); then log "Wallpapers: $n arquivo(s)."; else warn "wallpapers/ vazio."; fi

# Configuração do Openbox
OB_DIR="$TARGET_HOME/.config/openbox"
install -d -m 755 -o "$TARGET_USER" -g "$TARGET_GROUP" "$TARGET_HOME/.config" "$OB_DIR"
safe_copy "$PROJ_DIR/config/rc.xml"   "$OB_DIR/rc.xml"   644 1
safe_copy "$PROJ_DIR/config/menu.xml" "$OB_DIR/menu.xml" 644 1

# Autostart: só é (re)escrito se não existir ou se tiver a marca do projeto.
# Um autostart seu, sem a marca, nunca é sobrescrito.
AUTOSTART="$OB_DIR/autostart"
MARK="# gerenciado-por-instalacao-openbox"
if [[ -f "$AUTOSTART" ]] && ! grep -qF "$MARK" "$AUTOSTART"; then
    warn "autostart existente sem a marca do projeto: mantido sem alterações."
else
    BODY=""
    if command -v plank >/dev/null; then BODY+=$'plank &\n'; else warn "plank ausente (omitido)"; fi
    if command -v conky >/dev/null; then BODY+=$'conky -c "$HOME/.conkyrc" &\n'; else warn "conky ausente (omitido)"; fi
    if command -v feh >/dev/null && (( n > 0 )); then
        BODY+=$'feh --randomize --bg-fill "$HOME/.wallpapers/"*\n'
    else
        warn "feh ausente ou sem wallpapers (omitido)"
    fi
    {
        echo "$MARK — gerado em $(date '+%F %T')"
        echo "# Remova a linha acima para este script não sobrescrever o arquivo nas próximas execuções."
        echo
        printf '%s' "$BODY"
    } > "$AUTOSTART"
    chmod 644 "$AUTOSTART"
    chown "$TARGET_USER:$TARGET_GROUP" "$AUTOSTART"
    log "Autostart escrito."
fi

marcar_etapa "03-ambiente-openbox"
log "✅ Ambiente Openbox configurado."
