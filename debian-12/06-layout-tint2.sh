#!/bin/bash
# 06-layout-tint2.sh — layout opcional: barra tint2 no topo + conky combinando
# Rode depois do instalar.sh.
#
# Uso: sudo bash 06-layout-tint2.sh [usuario] [opções]
#   --sem-plank   não inicia o plank neste layout
#   --remover     volta ao layout padrão
#
# O ~/.conkyrc do layout padrão não é alterado: este layout usa ~/.conkyrc-tint2.
set -euo pipefail
DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
source "$DIR/lib/common.sh"

readonly SRC="$PROJ_DIR/config/layout-tint2"
readonly MARCA="# layout-openbox-mini: tint2"
readonly MARCA_PADRAO="# gerenciado-por-instalacao-openbox"
readonly PACOTES=(tint2 gsimplecal pnmixer xdotool yad adwaita-icon-theme)

USUARIO=""; REMOVER=0; SEM_PLANK=0
for arg in "$@"; do
    case "$arg" in
        --remover)   REMOVER=1 ;;
        --sem-plank) SEM_PLANK=1 ;;
        --*)         die "Opção desconhecida: $arg" ;;
        *)           [[ -z "$USUARIO" ]] || die "Usuário já especificado: $USUARIO"
                     USUARIO="$arg" ;;
    esac
done

require_root
resolve_target_user "$USUARIO" \
    || die "Não foi possível determinar o usuário-alvo (use: sudo bash $0 <usuario>)."
log "Usuário-alvo: $TARGET_USER ($TARGET_HOME)"

readonly AUTOSTART="$TARGET_HOME/.config/openbox/autostart"
readonly ORIGINAL="$AUTOSTART.padrao"
readonly TINT2_DIR="$TARGET_HOME/.config/tint2"

layout_ativo() { grep -qxF "$MARCA" "$AUTOSTART" 2>/dev/null; }

# instalar <origem> <destino>: faz backup se o destino existir e for diferente
instalar() {
    if [[ -f "$2" ]] && ! cmp -s "$1" "$2"; then
        cp -a "$2" "$2.bak.$(date +%Y%m%d%H%M%S)"
        warn "Backup: $2.bak.*"
    fi
    install -m 644 -o "$TARGET_USER" -g "$TARGET_GROUP" "$1" "$2"
    log "  → $2"
}

detectar_interface() {
    local i
    for i in /sys/class/net/*; do          # 1ª opção: interface física
        [[ -e "$i/device" ]] && { echo "${i##*/}"; return 0; }
    done
    for i in /sys/class/net/*; do          # 2ª opção: qualquer uma exceto lo
        [[ -e "$i" && "${i##*/}" != "lo" ]] && { echo "${i##*/}"; return 0; }
    done
    return 1
}

remover() {
    layout_ativo || { log "O layout tint2 não está ativo. Nada a fazer."; return 0; }
    [[ -f "$ORIGINAL" ]] || die "Cópia do layout padrão não encontrada: $ORIGINAL"
    cp -a "$AUTOSTART" "$AUTOSTART.bak.$(date +%Y%m%d%H%M%S)"
    mv "$ORIGINAL" "$AUTOSTART"
    log "✅ Layout padrão restaurado. Saia da sessão e entre de novo."
    log "Os pacotes e os arquivos de configuração do tint2 foram mantidos."
}

aplicar() {
    local f p iface tmp conky="$TARGET_HOME/.conkyrc-tint2"

    [[ -f "$AUTOSTART" ]] || die "autostart ausente. Rode o instalar.sh antes."
    pkg_installed openbox || die "openbox ausente. Rode o instalar.sh antes."
    for f in tint2rc conkyrc menu.png sair.png navegador.desktop openbox-sair; do
        [[ -f "$SRC/$f" ]] || die "Arquivo do projeto ausente: $SRC/$f"
    done

    apt-get update -qq || warn "apt update falhou (continuando)."
    for p in "${PACOTES[@]}" conky-std bsdmainutils; do
        ensure_pkg "$p" || die "Não foi possível instalar $p. O layout não foi alterado."
    done

    install -d -m 755 -o "$TARGET_USER" -g "$TARGET_GROUP" "$TARGET_HOME/.config" "$TINT2_DIR"
    for f in tint2rc menu.png sair.png navegador.desktop; do
        instalar "$SRC/$f" "$TINT2_DIR/$f"
    done
    install -m 755 "$SRC/openbox-sair" /usr/local/bin/openbox-sair

    instalar "$SRC/conkyrc" "$conky"
    if iface="$(detectar_interface)"; then
        sed -i "s/enp4s4/$iface/g" "$conky"
        log "conky: interface de rede $iface"
    else
        warn "Interface de rede não detectada; ajuste enp4s4 em $conky"
    fi

    # Guarda o autostart padrão só na primeira aplicação.
    if ! layout_ativo; then
        cp -a "$AUTOSTART" "$ORIGINAL"
        log "Layout padrão guardado em $ORIGINAL"
    fi

    # Parte sempre do autostart padrão e preserva as linhas do usuário.
    # Sem a marca do projeto, o script 03 não sobrescreve este arquivo.
    tmp="$(mktemp)"
    {
        echo "$MARCA"
        awk -v marca="$MARCA_PADRAO" -v semplank="$SEM_PLANK" '
            index($0, marca) == 1                  { next }
            /^# Remova a linha acima/              { next }
            /^[^#]*(conky|tint2|pnmixer)/          { next }
            semplank == 1 && /^[^#]*plank/         { next }
            { print }
        ' "$ORIGINAL"
        echo 'tint2 &'
        echo '(sleep 1; pnmixer) &'
        echo 'conky -p 2 -c "$HOME/.conkyrc-tint2" &'
    } > "$tmp"
    install -m 644 -o "$TARGET_USER" -g "$TARGET_GROUP" "$tmp" "$AUTOSTART"
    rm -f "$tmp"

    log "✅ Layout tint2 aplicado. Saia da sessão e entre de novo."
    log "Para voltar: sudo bash $0 $TARGET_USER --remover"
}

if (( REMOVER )); then remover; else aplicar; fi
