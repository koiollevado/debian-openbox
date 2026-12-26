#!/bin/bash
# 03-ambiente-openbox.sh — menu, rc.xml, conky, Xresources, wallpapers, autostart
# Uso: sudo bash 03-ambiente-openbox.sh [usuario] [--force-xinitrc]
set -euo pipefail
DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
source "$DIR/lib/common.sh"

MARK="# gerenciado-por-instalacao-openbox"
USUARIO=""
FORCE_XINITRC=0

# --- Funções -----------------------------------------------------------------

ler_argumentos() {
    local arg
    for arg in "$@"; do
        case "$arg" in
            --force-xinitrc) FORCE_XINITRC=1 ;;
            --*) die "Opção desconhecida: $arg" ;;
            *)   USUARIO="$arg" ;;
        esac
    done
}

# safe_copy <origem> <destino> <modo> [obrigatório: 1|0]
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

# Preserva o .xinitrc do script 02, a menos que --force-xinitrc seja usado
instalar_xinitrc() {
    local dst="$TARGET_HOME/.xinitrc"
    if [[ -f "$dst" ]] && grep -qF "$MARK" "$dst" && (( ! FORCE_XINITRC )); then
        log ".xinitrc preservado (gerenciado pelo script 02)."
    else
        safe_copy "$PROJ_DIR/config/xinitrc" "$dst" 755
    fi
}

detectar_interface() {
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

instalar_conkyrc() {
    local dst="$TARGET_HOME/.conkyrc" iface
    safe_copy "$PROJ_DIR/config/conkyrc" "$dst" 644
    grep -q 'enp4s4' "$dst" || return 0
    iface="$(detectar_interface || true)"
    if [[ -n "$iface" ]]; then
        sed -i "s/enp4s4/$iface/g" "$dst"
        log "conkyrc: interface ajustada para $iface"
    else
        warn "Não foi possível detectar a interface; conkyrc mantém enp4s4."
    fi
}

instalar_wallpapers() {
    local destino="$TARGET_HOME/.wallpapers" f n=0
    install -d -m 755 -o "$TARGET_USER" -g "$TARGET_GROUP" "$destino"
    for f in "$PROJ_DIR"/wallpapers/*; do
        [[ -f "$f" ]] || continue
        [[ -e "$destino/${f##*/}" ]] || cp "$f" "$destino/"
        n=$((n+1))
    done
    chown -R "$TARGET_USER:$TARGET_GROUP" "$destino"
    TOTAL_WALLPAPERS=$n
    if (( n > 0 )); then log "Wallpapers: $n arquivo(s)."; else warn "wallpapers/ vazio."; fi
}

instalar_openbox() {
    local ob="$TARGET_HOME/.config/openbox"
    install -d -m 755 -o "$TARGET_USER" -g "$TARGET_GROUP" "$TARGET_HOME/.config" "$ob"
    safe_copy "$PROJ_DIR/config/rc.xml"   "$ob/rc.xml"   644
    safe_copy "$PROJ_DIR/config/menu.xml" "$ob/menu.xml" 644
}

# Ordem importante: o feh vem ANTES do conky, pois a pseudotransparência
# usa o papel de parede como fundo.
escrever_autostart() {
    local arquivo="$TARGET_HOME/.config/openbox/autostart"
    if [[ -f "$arquivo" ]] && ! grep -qF "$MARK" "$arquivo"; then
        warn "autostart existente sem a marca do projeto: mantido sem alterações."
        return 0
    fi
    {
        echo "$MARK — gerado em $(date '+%F %T')"
        echo "# Remova a linha acima para este arquivo não ser sobrescrito."
        echo
        if command -v feh >/dev/null && (( TOTAL_WALLPAPERS > 0 )); then
            echo 'feh --randomize --bg-fill "$HOME/.wallpapers/"*'
        else
            warn "feh ausente ou sem wallpapers (omitido)" >&2
        fi
        if command -v plank >/dev/null; then echo 'plank &'; else warn "plank ausente (omitido)" >&2; fi
        if command -v conky >/dev/null; then echo 'conky -p 2 -c "$HOME/.conkyrc" &'; else warn "conky ausente (omitido)" >&2; fi
    } > "$arquivo"
    chmod 644 "$arquivo"
    chown "$TARGET_USER:$TARGET_GROUP" "$arquivo"
    log "Autostart escrito."
}

# --- Execução ----------------------------------------------------------------

main() {
    require_root
    log "Início: 03-ambiente-openbox ($(date '+%F %T'))"
    ler_argumentos "$@"
    resolve_target_user "$USUARIO" \
        || die "Não foi possível determinar o usuário-alvo (use: sudo bash $0 <usuario>)."
    log "Usuário-alvo: $TARGET_USER ($TARGET_HOME)"

    instalar_xinitrc
    instalar_conkyrc
    safe_copy "$PROJ_DIR/config/Xresources" "$TARGET_HOME/.Xresources" 644 0
    instalar_wallpapers
    instalar_openbox
    escrever_autostart

    marcar_etapa "03-ambiente-openbox"
    log "✅ Ambiente Openbox configurado."
}

main "$@"
