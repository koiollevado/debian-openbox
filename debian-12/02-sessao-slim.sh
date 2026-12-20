#!/bin/bash
# 02-sessao-slim.sh — slim como gerenciador de login + sessão Openbox
# Uso: sudo bash 02-sessao-slim.sh [usuario]
set -euo pipefail
DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
source "$DIR/lib/common.sh"

require_root
log "Início: 02-sessao-slim ($(date '+%F %T'))"

pkg_installed slim || die "slim ausente. Execute 01-base-openbox.sh antes."

SLIM_CONF="/etc/slim.conf"
DM_FILE="/etc/X11/default-display-manager"

log "Preseed do debconf para slim..."
echo "slim shared/default-x-display-manager select slim" | debconf-set-selections
echo "slim shared/default-x-display-manager seen true"   | debconf-set-selections
DEBIAN_FRONTEND=noninteractive dpkg-reconfigure -f noninteractive slim \
    || warn "dpkg-reconfigure retornou erro (continuando)."

if [[ "$(cat "$DM_FILE" 2>/dev/null || true)" != "/usr/bin/slim" ]]; then
    echo "/usr/bin/slim" > "$DM_FILE"
    log "default-display-manager → /usr/bin/slim"
fi

if systemctl enable slim.service 2>/dev/null; then
    log "slim.service habilitado"
else
    warn "Não foi possível habilitar slim.service."
fi

for dm in gdm3 gdm lightdm sddm lxdm xdm wdm; do
    if systemctl is-enabled "$dm" &>/dev/null; then
        warn "Desabilitando outro DM: $dm"
        systemctl disable "$dm" 2>/dev/null || true
    fi
done

# --- sessão do usuário ----------------------------------------------------
# O slim inicia a sessão por /etc/X11/Xsession, que lê ~/.xsession
# (e NÃO ~/.xinitrc). Por isso ~/.xsession é um link para ~/.xinitrc.
if resolve_target_user "${1:-}"; then
    XINITRC="$TARGET_HOME/.xinitrc"
    XSESSION="$TARGET_HOME/.xsession"
    MARCA="gerenciado-por-instalacao-openbox"

    if [[ -f "$XINITRC" ]] && ! grep -q "$MARCA" "$XINITRC"; then
        cp -a "$XINITRC" "${XINITRC}.bak.$(date +%Y%m%d%H%M%S)"
        warn "Backup do .xinitrc anterior criado."
    fi

    if [[ -f "$PROJ_DIR/config/xinitrc" ]]; then
        install -m 755 -o "$TARGET_USER" -g "$TARGET_GROUP" "$PROJ_DIR/config/xinitrc" "$XINITRC"
        log ".xinitrc copiado de config/xinitrc."
    else
        cat > "$XINITRC" <<'EOF'
#!/bin/sh
# gerenciado-por-instalacao-openbox
[ -f "$HOME/.Xresources" ] && xrdb -merge "$HOME/.Xresources"
exec openbox-session
EOF
        chmod 755 "$XINITRC"
        chown "$TARGET_USER:$TARGET_GROUP" "$XINITRC"
        log ".xinitrc mínimo criado."
    fi

    if [[ -e "$XSESSION" && ! -L "$XSESSION" ]]; then
        cp -a "$XSESSION" "${XSESSION}.bak.$(date +%Y%m%d%H%M%S)"
        warn "Backup do .xsession anterior criado."
    fi
    ln -sfn ".xinitrc" "$XSESSION"
    chown -h "$TARGET_USER:$TARGET_GROUP" "$XSESSION"
    log "~/.xsession → ~/.xinitrc"
else
    warn "Nenhum usuário humano detectado. Crie um e rode: sudo bash $0 <usuario>"
fi

# --- slim.conf --------------------------------------------------------------
if [[ -f "$SLIM_CONF" ]]; then
    if grep -qE '^[[:space:]]*sessions[[:space:]]' "$SLIM_CONF"; then
        sed -i -E 's/^[[:space:]]*sessions[[:space:]].*/sessions            openbox-session/' "$SLIM_CONF"
    else
        echo "sessions            openbox-session" >> "$SLIM_CONF"
    fi
    log "slim.conf: sessions = openbox-session"

    if grep -qE '^[[:space:]]*auto_login' "$SLIM_CONF"; then
        sed -i -E 's/^[[:space:]]*auto_login.*/# auto_login desabilitado pela instalacao/' "$SLIM_CONF"
    fi
fi

DM_ATUAL="$(cat "$DM_FILE" 2>/dev/null || echo "<vazio>")"
log "Verificação: DM=$DM_ATUAL  slim.service=$(systemctl is-enabled slim.service 2>/dev/null || echo não)"
[[ "$DM_ATUAL" == "/usr/bin/slim" ]] || die "slim não é o DM padrão."

marcar_etapa "02-sessao-slim"
log "✅ Sessão slim configurada."
