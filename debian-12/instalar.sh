#!/bin/bash
# instalar.sh — orquestrador (Debian 12)
#
# Uso: sudo bash instalar.sh [usuario] [opções]
#   --auto-login      liga o login automático no slim (04)
#   --autofs          instala o autofs (04)
#   --auto-updates    liga atualizações automáticas de segurança (04)
#   --force-xinitrc   sobrescreve o ~/.xinitrc gerenciado (03)
#   --refazer         ignora os marcadores e executa todas as etapas de novo
#
# Os navegadores (05) são opcionais e interativos: sudo bash 05-navegadores.sh
set -euo pipefail
DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
source "$DIR/lib/common.sh"

require_root

USUARIO=""; REFAZER=0
OPTS_03=(); OPTS_04=()
for arg in "$@"; do
    case "$arg" in
        --auto-login|--autofs|--auto-updates) OPTS_04+=("$arg") ;;
        --force-xinitrc) OPTS_03+=("$arg") ;;
        --refazer)       REFAZER=1 ;;
        --*)             die "Opção desconhecida: $arg" ;;
        *)               [[ -z "$USUARIO" ]] || die "Usuário já especificado: $USUARIO"
                         USUARIO="$arg" ;;
    esac
done

resolve_target_user "$USUARIO" \
    || die "Não foi possível determinar o usuário-alvo. Use: sudo bash $0 <usuario>"
log "Usuário-alvo: $TARGET_USER ($TARGET_HOME)"

(( REFAZER )) && rm -f "$STATE_DIR"/*.done 2>/dev/null || true

ETAPAS=(
    "00-preparacao.sh"
    "01-base-openbox.sh"
    "02-sessao-slim.sh"
    "03-ambiente-openbox.sh"
    "04-ajustes-finais.sh"
)

for etapa in "${ETAPAS[@]}"; do
    nome="${etapa%.sh}"
    if etapa_concluida "$nome"; then
        log "Etapa '$nome' já concluída. Pulando."
        continue
    fi
    check_prereqs "$nome" || die "Pré-requisitos não atendidos para '$nome'."

    log "=========================================="
    log "Executando: $etapa"
    log "=========================================="

    args=()
    case "$nome" in
        02-sessao-slim)      args=("$TARGET_USER") ;;
        03-ambiente-openbox) args=("$TARGET_USER" "${OPTS_03[@]}") ;;
        04-ajustes-finais)   args=("$TARGET_USER" "${OPTS_04[@]}") ;;
    esac

    if bash "$DIR/$etapa" "${args[@]}"; then
        marcar_etapa "$nome"
        log "Etapa '$nome' concluída."
    else
        die "Falha em '$etapa'. Corrija e execute novamente (as etapas concluídas serão puladas)."
    fi
done

log "✅ Todas as etapas concluídas."
log "Opcional: instale navegadores com  sudo bash $DIR/05-navegadores.sh"
echo
if [[ -t 0 ]]; then
    read -r -p "Reiniciar agora? (s/N): " -n 1 r || r=""
    echo
    if [[ "${r,,}" == "s" ]]; then reboot; fi
else
    warn "Reinicie manualmente para entrar na tela de login do slim."
fi
