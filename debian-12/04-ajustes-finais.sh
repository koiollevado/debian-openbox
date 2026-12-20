#!/bin/bash
# 04-ajustes-finais.sh — sudoers de energia, temas/ícones e opções (auto-login, autofs, atualizações)
#
# Uso: sudo bash 04-ajustes-finais.sh [usuario] [--auto-login] [--autofs] [--auto-updates]
set -euo pipefail
DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
source "$DIR/lib/common.sh"

require_root
log "Início: 04-ajustes-finais ($(date '+%F %T'))"

USUARIO=""
DO_AUTO_LOGIN=0
DO_AUTOFS=0
DO_AUTO_UPDATES=0

for arg in "$@"; do
    case "$arg" in
        --auto-login)   DO_AUTO_LOGIN=1 ;;
        --autofs)       DO_AUTOFS=1 ;;
        --auto-updates) DO_AUTO_UPDATES=1 ;;
        --*)            die "Opção desconhecida: $arg" ;;
        *)
            [[ -z "$USUARIO" ]] || die "Usuário já especificado: $USUARIO"
            USUARIO="$arg"
            ;;
    esac
done

resolve_target_user "$USUARIO" || die "Não foi possível determinar o usuário-alvo (use: sudo bash $0 <usuario>)."
log "Usuário-alvo: $TARGET_USER ($TARGET_HOME)"

# ------------------------------------------------------------ sudoers (reiniciar/desligar)
# Só 'systemctl reboot' e 'systemctl poweroff', com argumentos exatos. Não liberamos
# /sbin/reboot nem /sbin/shutdown: no Debian 12 são links para o systemctl e a regra
# acabaria abrangendo mais do que o pretendido.
# Nome do arquivo sem ponto: o sudo ignora arquivos de /etc/sudoers.d com '.' no nome.
command -v visudo >/dev/null || ensure_pkg sudo || die "sudo não está instalado (execute 00 antes)."
install -d -m 750 -o root -g root /etc/sudoers.d
SUDOERS_FILE="/etc/sudoers.d/openbox-mini-${TARGET_USER//[^a-zA-Z0-9_-]/_}"
TMP_SUDOERS="$(mktemp)"
cat > "$TMP_SUDOERS" <<EOF
# Gerado por 04-ajustes-finais.sh: ${TARGET_USER} reinicia/desliga sem senha.
Cmnd_Alias OPENBOX_ENERGIA = /usr/bin/systemctl reboot, /usr/bin/systemctl poweroff, /bin/systemctl reboot, /bin/systemctl poweroff
${TARGET_USER} ALL=(root) NOPASSWD: OPENBOX_ENERGIA
EOF
# Valida ANTES de instalar: um sudoers inválido pode trancar o sudo do sistema.
if ! visudo -c -f "$TMP_SUDOERS" >/dev/null 2>&1; then
    rm -f "$TMP_SUDOERS"
    die "Regra sudoers inválida; nada foi instalado."
fi
install -m 0440 -o root -g root "$TMP_SUDOERS" "$SUDOERS_FILE"
rm -f "$TMP_SUDOERS"
log "Regra sudoers instalada e validada: $SUDOERS_FILE"

# ------------------------------------------------------------ auto-login (opcional)
if (( DO_AUTO_LOGIN )); then
    [[ -f /etc/slim.conf ]] || die "slim.conf ausente."
    warn "Auto-login: qualquer pessoa com acesso físico entra como $TARGET_USER."
    SLIM_BAK="/etc/slim.conf.bak.$(date +%Y%m%d%H%M%S)"
    cp -a /etc/slim.conf "$SLIM_BAK"
    sed -i -E '/^[[:space:]]*default_user[[:space:]]/d; /^[[:space:]]*auto_login[[:space:]]/d' /etc/slim.conf
    {
        echo ""
        echo "# Configurado por 04-ajustes-finais.sh em $(date '+%F %T')"
        echo "default_user        $TARGET_USER"
        echo "auto_login          yes"
    } >> /etc/slim.conf
    if ! grep -qE "^default_user[[:space:]]+${TARGET_USER}\$" /etc/slim.conf \
       || ! grep -qE "^auto_login[[:space:]]+yes\$" /etc/slim.conf; then
        cp -a "$SLIM_BAK" /etc/slim.conf
        die "Falha ao configurar o auto-login; backup restaurado."
    fi
    log "Auto-login configurado."
else
    log "Auto-login não configurado (padrão)."
fi

# ------------------------------------------------------------ autofs (opcional)
# PCManFM já monta mídia removível via gvfs/udisks2; autofs só serve para quem quer
# montagens sob demanda configuradas à mão.
if (( DO_AUTOFS )); then
    ensure_pkg autofs || warn "autofs falhou."
fi

# ------------------------------------------------------------ atualizações automáticas (opcional)
# O unattended-upgrades aplica só o que vem dos repositórios de segurança.
if (( DO_AUTO_UPDATES )); then
    if ensure_pkg unattended-upgrades; then
        cat > /etc/apt/apt.conf.d/20auto-upgrades <<'EOF'
APT::Periodic::Update-Package-Lists "1";
APT::Periodic::Unattended-Upgrade "1";
EOF
        log "Atualizações automáticas de segurança ligadas (20auto-upgrades)."
    else
        warn "unattended-upgrades não pôde ser instalado."
    fi
fi

# ------------------------------------------------------------ temas e ícones
# Convenção: temas-icones/icones/*  → ~/.local/share/icons
#            temas-icones/temas/*   → ~/.local/share/themes
# Formatos: .zip .tar.gz .tgz .tar.xz .tar.bz2 .obt (tema Openbox)
# Arquivo dividido (xaa xab xac …): é juntado e extraído como .tar.gz.
ICONS_DIR="$TARGET_HOME/.local/share/icons"
THEMES_DIR="$TARGET_HOME/.local/share/themes"
install -d -m 755 -o "$TARGET_USER" -g "$TARGET_GROUP" \
    "$TARGET_HOME/.local" "$TARGET_HOME/.local/share" "$ICONS_DIR" "$THEMES_DIR"

command -v unzip >/dev/null || ensure_pkg unzip || warn "unzip ausente: os .zip não serão extraídos."

extrair_pacotes() {
    local origem="$1" destino="$2" f primeiro
    local arquivos=()
    if [[ ! -d "$origem" ]]; then
        warn "Pasta não encontrada: $origem (rode temas-icones/organizar-temas.sh)"
        return 0
    fi
    shopt -s nullglob
    arquivos=( "$origem"/*.zip "$origem"/*.tar.gz "$origem"/*.tgz \
               "$origem"/*.tar.xz "$origem"/*.tar.bz2 "$origem"/*.obt )
    shopt -u nullglob

    for f in "${arquivos[@]}"; do
        log "Extraindo $(basename "$f") → $destino"
        case "$f" in
            *.zip)
                # Zips cuja raiz é "themes/" são extraídos um nível acima.
                primeiro="$(unzip -Z1 "$f" 2>/dev/null | sed -n '1p')"
                if [[ "$primeiro" == "themes/" ]]; then
                    unzip -q -o "$f" -d "$(dirname "$destino")"
                else
                    unzip -q -o "$f" -d "$destino"
                fi ;;
            *) tar -xf "$f" -C "$destino" ;;
        esac && log "  ok" || warn "  falha ao extrair $f"
    done

    if [[ -f "$origem/xaa" ]]; then
        log "Juntando arquivo dividido (xa*) → $destino"
        cat "$origem"/xa? | tar -xz -C "$destino" \
            && log "  ok" || warn "  falha ao extrair o arquivo dividido"
    fi
    if (( ${#arquivos[@]} == 0 )) && [[ ! -f "$origem/xaa" ]]; then
        log "Nada para extrair em $(basename "$origem")/"
    fi
    return 0
}

extrair_pacotes "$PROJ_DIR/temas-icones/icones" "$ICONS_DIR"
extrair_pacotes "$PROJ_DIR/temas-icones/temas"  "$THEMES_DIR"

# A extração foi feita como root: devolve a posse ao usuário.
chown -R "$TARGET_USER:$TARGET_GROUP" "$ICONS_DIR" "$THEMES_DIR"

if command -v gtk-update-icon-cache >/dev/null; then
    for d in "$ICONS_DIR"/*/; do
        [[ -f "${d}index.theme" ]] || continue
        gtk-update-icon-cache -f -q "$d" 2>/dev/null || true
    done
fi

# ------------------------------------------------------------ locale
# Nomes de dias/meses do conky e do calendário dependem do locale gerado.
locales_gerados="$(locale -a 2>/dev/null || true)"
if ! grep -qi 'pt_BR\.utf' <<< "$locales_gerados"; then
    warn "Locale pt_BR.UTF-8 não está gerado. Rode: sudo dpkg-reconfigure locales"
fi

marcar_etapa "04-ajustes-finais"
log "✅ Ajustes finais concluídos."
