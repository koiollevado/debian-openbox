#!/bin/bash
# 05-navegadores.sh — menu interativo de navegadores (opcional)
# Uso: sudo bash 05-navegadores.sh [usuario]
# Os itens de navegador já existem no menu.xml; aqui só se recarrega o Openbox.
set -euo pipefail
DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
source "$DIR/lib/common.sh"

require_root
[[ -t 0 ]] || die "Este script é interativo. Execute em um terminal (TTY ou X)."
log "Início: 05-navegadores ($(date '+%F %T'))"

resolve_target_user "${1:-}" || warn "Usuário-alvo não encontrado; menu e URLs não serão atualizados."
ARCH_DEB="$(dpkg --print-architecture)"

URL_ABP_CHROME="https://chrome.google.com/webstore/detail/adblock-plus-free-ad-bloc/cfhdojbkjhnklbpkdaibdccddilifddb"
URL_DTA_CHROME="https://chrome.google.com/webstore/detail/downthemall/nljkibfhlpcnanjgbnlnbjecgicbjkge"
URL_ABP_FF="https://addons.mozilla.org/pt-BR/firefox/addon/adblock-plus/"
URL_DTA_FF="https://addons.mozilla.org/pt-BR/firefox/addon/downthemall/"

recarregar_menu() {
    [[ -n "$TARGET_USER" ]] || return 0
    sudo -u "$TARGET_USER" env DISPLAY="${DISPLAY:-:0}" openbox --reconfigure >/dev/null 2>&1 || true
}

abrir_urls() {
    local navegador="$1"; shift
    if [[ -z "$TARGET_USER" || -z "${DISPLAY:-}" ]]; then
        warn "Sem DISPLAY/usuário; URLs das extensões não foram abertas."
        return 0
    fi
    sudo -u "$TARGET_USER" env DISPLAY="$DISPLAY" "$navegador" "$@" &>/dev/null &
}

# Cada função devolve 0 (ok) ou 1 (falha) — o menu continua nos dois casos.
instalar_chromium() {
    log "Chromium (repositório Debian)..."
    apt-get update -qq || { warn "apt update falhou."; return 1; }
    ensure_pkg chromium || { warn "chromium indisponível."; return 1; }
    recarregar_menu
    abrir_urls chromium "$URL_ABP_CHROME" "$URL_DTA_CHROME"
}

instalar_firefox_esr() {
    log "Firefox ESR (repositório Debian)..."
    apt-get update -qq || { warn "apt update falhou."; return 1; }
    ensure_pkg firefox-esr || { warn "firefox-esr indisponível."; return 1; }
    ensure_pkg firefox-esr-l10n-pt-br || warn "pacote de idioma pt-BR falhou."
    recarregar_menu
    abrir_urls firefox-esr "$URL_ABP_FF" "$URL_DTA_FF"
}

instalar_firefox_latest() {
    log "Firefox Latest (tarball oficial da Mozilla)..."
    local arch tmpdir tarball
    case "$(uname -m)" in
        x86_64)  arch="linux64" ;;
        aarch64) arch="linux-aarch64" ;;
        *) warn "Arquitetura não suportada para o tarball (use a opção 2)."; return 1 ;;
    esac
    ensure_pkg xz-utils || true
    ensure_pkg bzip2    || true
    tmpdir="$(mktemp -d)"; tarball="$tmpdir/firefox.tar"
    if ! wget -q --show-progress \
        "https://download.mozilla.org/?product=firefox-latest&os=${arch}&lang=pt-BR" -O "$tarball"; then
        rm -rf "$tmpdir"; warn "Download falhou."; return 1
    fi
    rm -rf /opt/firefox
    if ! tar -xf "$tarball" -C /opt/; then
        rm -rf "$tmpdir"; warn "Extração falhou (tarball inválido?)."; return 1
    fi
    rm -rf "$tmpdir"
    [[ -x /opt/firefox/firefox ]] || { warn "Binário /opt/firefox/firefox ausente."; return 1; }
    ln -sf /opt/firefox/firefox /usr/local/bin/firefox
    cat > /usr/share/applications/firefox.desktop <<'EOF'
[Desktop Entry]
Name=Firefox
Comment=Navegador Web
Exec=/opt/firefox/firefox %u
Icon=/opt/firefox/browser/chrome/icons/default/default128.png
Type=Application
Categories=Network;WebBrowser;
Terminal=false
StartupWMClass=Firefox
EOF
    recarregar_menu
    abrir_urls firefox "$URL_ABP_FF" "$URL_DTA_FF"
}

instalar_chrome() {
    log "Google Chrome (.deb oficial)..."
    local tmpdir deb
    if [[ "$ARCH_DEB" != "amd64" ]]; then
        warn "O Google Chrome só tem pacote para amd64 (sua arquitetura: $ARCH_DEB)."
        return 1
    fi
    tmpdir="$(mktemp -d)"; deb="$tmpdir/chrome.deb"
    if ! wget -q --show-progress \
        "https://dl.google.com/linux/direct/google-chrome-stable_current_amd64.deb" -O "$deb"; then
        rm -rf "$tmpdir"; warn "Download falhou."; return 1
    fi
    if ! dpkg -i "$deb" 2>>"$LOGFILE"; then
        if ! DEBIAN_FRONTEND=noninteractive apt-get install -f -y; then
            rm -rf "$tmpdir"; warn "Dependências do Chrome falharam."; return 1
        fi
    fi
    rm -rf "$tmpdir"
    recarregar_menu
    abrir_urls google-chrome-stable "$URL_ABP_CHROME" "$URL_DTA_CHROME"
}

instalar_brave() {
    log "Brave Browser (repositório oficial)..."
    if [[ "$ARCH_DEB" != "amd64" && "$ARCH_DEB" != "arm64" ]]; then
        warn "O Brave só tem pacote para amd64/arm64 (sua arquitetura: $ARCH_DEB)."
        return 1
    fi
    curl -fsSLo /usr/share/keyrings/brave-browser-archive-keyring.gpg \
        https://brave-browser-apt-release.s3.brave.com/brave-browser-archive-keyring.gpg \
        || { warn "Download da chave GPG falhou."; return 1; }
    curl -fsSLo /etc/apt/sources.list.d/brave-browser-release.sources \
        https://brave-browser-apt-release.s3.brave.com/brave-browser.sources \
        || { warn "Download do repositório falhou."; return 1; }
    apt-get update -qq || { warn "apt update falhou."; return 1; }
    ensure_pkg brave-browser || { warn "brave-browser falhou."; return 1; }
    recarregar_menu
    abrir_urls brave-browser "$URL_ABP_CHROME" "$URL_DTA_CHROME"
}

while true; do
    clear || true
    echo "====================================================="
    echo "           INSTALADOR DE NAVEGADORES"
    echo "====================================================="
    echo "   1. Chromium (Debian)"
    echo "   2. Firefox ESR (Debian)"
    echo "   3. Firefox Latest (tarball oficial, amd64/arm64)"
    echo "   4. Google Chrome (estável, .deb, amd64)"
    echo "   5. Brave Browser (repositório oficial, amd64/arm64)"
    echo "   0. Sair"
    echo "====================================================="
    read -r -p "   Opção: " opcao || exit 0
    case "$opcao" in
        1) instalar_chromium       || warn "Instalação do Chromium não concluída." ;;
        2) instalar_firefox_esr    || warn "Instalação do Firefox ESR não concluída." ;;
        3) instalar_firefox_latest || warn "Instalação do Firefox Latest não concluída." ;;
        4) instalar_chrome         || warn "Instalação do Chrome não concluída." ;;
        5) instalar_brave          || warn "Instalação do Brave não concluída." ;;
        0) log "Encerrado."; exit 0 ;;
        *) warn "Opção inválida."; sleep 1.5 ;;
    esac
    echo
    read -r -p "Enter para voltar ao menu..." || true
done
