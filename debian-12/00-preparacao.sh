#!/bin/bash
# 00-preparacao.sh — pré-requisitos, sources.list e otimizações do APT
set -euo pipefail
DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
source "$DIR/lib/common.sh"

require_root
install -d -m 755 "$(dirname "$LOGFILE")"
: >> "$LOGFILE"
log "Início: 00-preparacao ($(date '+%F %T'))"

EH_BOOKWORM=1
if ! grep -q '^VERSION_CODENAME=bookworm' /etc/os-release 2>/dev/null; then
    EH_BOOKWORM=0
    warn "Este projeto é destinado ao Debian 12 (bookworm); o sources.list NÃO será substituído."
fi

log "Instalando ferramentas base..."
apt-get update -qq || die "apt update falhou"
for pkg in wget curl gnupg ca-certificates git sudo; do
    ensure_pkg "$pkg" || die "Falha em pré-requisito: $pkg"
done

SOURCES_NOVO="$PROJ_DIR/config/sources.list"
if (( EH_BOOKWORM )) && [[ -f "$SOURCES_NOVO" ]]; then
    if cmp -s "$SOURCES_NOVO" /etc/apt/sources.list; then
        log "sources.list já está atualizado."
    else
        log "Aplicando sources.list do projeto..."
        BAK="/etc/apt/sources.list.bak.$(date +%Y%m%d%H%M%S)"
        cp -a /etc/apt/sources.list "$BAK" 2>/dev/null || true
        cp "$SOURCES_NOVO" /etc/apt/sources.list
        if ! apt-get update -qq; then
            warn "apt update falhou com o novo sources.list; restaurando backup."
            [[ -f "$BAK" ]] && cp -a "$BAK" /etc/apt/sources.list
            die "Verifique $SOURCES_NOVO"
        fi
        log "sources.list aplicado (backup: $BAK)."
    fi
elif (( EH_BOOKWORM )); then
    warn "config/sources.list ausente; mantendo o atual."
fi

# Atenção: estas opções valem para TODO o sistema (apt install futuro também
# não trará pacotes recomendados). Apague o arquivo se não quiser isso.
if [[ ! -f /etc/apt/apt.conf.d/99openbox-mini ]]; then
    cat > /etc/apt/apt.conf.d/99openbox-mini <<'EOF'
APT::Install-Recommends "0";
APT::Install-Suggests "0";
Acquire::Languages "none";
Acquire::Retries "3";
EOF
    log "Otimizações do APT aplicadas (/etc/apt/apt.conf.d/99openbox-mini)."
fi

marcar_etapa "00-preparacao"
log "✅ Preparação concluída."
