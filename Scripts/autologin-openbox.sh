#!/usr/bin/env bash
# Auto login no Debian 12 + Openbox (SLiM ou startx)
# Uso: sudo bash autologin-openbox.sh
set -euo pipefail

SLIM_CONF=/etc/slim.conf
GETTY_DIR=/etc/systemd/system/getty@tty1.service.d
GETTY_CONF=$GETTY_DIR/autologin.conf
INICIO="# >>> autologin-openbox >>>"
FIM="# <<< autologin-openbox <<<"

msg()  { printf '\n[*] %s\n' "$*"; }
erro() { printf '\n[ERRO] %s\n' "$*" >&2; exit 1; }
confirmar() { local r; read -rp "$1 [s/N] " r; [[ $r =~ ^[sS]$ ]]; }
como_usuario() { runuser -u "$USUARIO" -- "$@"; }
instalado() { dpkg-query -W -f='${Status}' "$1" 2>/dev/null | grep -q "install ok installed"; }

backup() {
    if [[ -f $1 ]]; then
        cp -a "$1" "$1.bak.$(date +%Y%m%d%H%M%S)"
    fi
}

instalar_dependencias() {
    local faltam=() p
    for p in "$@"; do
        if instalado "$p"; then
            echo "  OK: $p"
        else
            echo "  Falta: $p"
            faltam+=("$p")
        fi
    done
    if (( ${#faltam[@]} )); then
        apt-get update
        apt-get install -y "${faltam[@]}"
    fi
    for p in "$@"; do
        instalado "$p" || erro "Não foi possível instalar $p."
    done
}

# Remove o bloco do startx criado por este script
remover_bloco() {
    local f
    for f in "$CASA/.bash_profile" "$CASA/.bash_login" "$CASA/.profile"; do
        if [[ -f $f ]] && grep -qF "$INICIO" "$f"; then
            como_usuario sed -i "/^$INICIO\$/,/^$FIM\$/d" "$f"
        fi
    done
}

definir_slim() {   # chave valor
    if grep -qE "^[#[:space:]]*$1([[:space:]]|\$)" "$SLIM_CONF"; then
        sed -i -E "0,/^[#[:space:]]*$1([[:space:]].*)?\$/s||$1 $2|" "$SLIM_CONF"
    else
        printf '%s %s\n' "$1" "$2" >> "$SLIM_CONF"
    fi
}

configurar_slim() {
    msg "Verificando dependências"
    instalar_dependencias xserver-xorg xinit openbox slim
    [[ -f $SLIM_CONF ]] || erro "$SLIM_CONF não existe. Reinstale o slim."

    msg "Configurando o SLiM"
    backup "$SLIM_CONF"
    definir_slim default_user "$USUARIO"
    definir_slim auto_login yes

    if [[ ! -f $CASA/.xsession ]]; then
        echo "exec openbox-session" | como_usuario tee "$CASA/.xsession" >/dev/null
    elif ! grep -q "openbox" "$CASA/.xsession"; then
        echo "Aviso: ~/.xsession existe e não cita o Openbox. Confira o arquivo."
    fi

    # Desfaz o auto login por startx, se existir
    rm -f "$GETTY_CONF"
    remover_bloco

    echo /usr/bin/slim > /etc/X11/default-display-manager
    ln -sf /lib/systemd/system/slim.service /etc/systemd/system/display-manager.service
    systemctl daemon-reload
    systemctl set-default graphical.target
    msg "SLiM configurado para $USUARIO. Reinicie o sistema."
}

configurar_startx() {
    msg "Verificando dependências"
    instalar_dependencias xserver-xorg xinit openbox

    msg "Configurando ~/.xinitrc"
    local xinitrc=$CASA/.xinitrc
    if [[ ! -f $xinitrc ]]; then
        echo "exec openbox-session" | como_usuario tee "$xinitrc" >/dev/null
    elif ! grep -qE '^[[:space:]]*exec[[:space:]]+openbox-session' "$xinitrc"; then
        echo "O ~/.xinitrc existe, mas não inicia o openbox-session."
        confirmar "Substituir o arquivo (será feito backup)?" || erro "Ajuste o ~/.xinitrc e execute novamente."
        backup "$xinitrc"
        echo "exec openbox-session" | como_usuario tee "$xinitrc" >/dev/null
    fi

    msg "Configurando o auto login no tty1"
    mkdir -p "$GETTY_DIR"
    backup "$GETTY_CONF"
    cat > "$GETTY_CONF" <<EOF
[Service]
ExecStart=
ExecStart=-/sbin/agetty --autologin $USUARIO --noclear %I \$TERM
EOF

    msg "Configurando o startx no login"
    local perfil=$CASA/.profile
    if [[ -f $CASA/.bash_profile ]]; then
        perfil=$CASA/.bash_profile
    elif [[ -f $CASA/.bash_login ]]; then
        perfil=$CASA/.bash_login
    fi
    remover_bloco
    como_usuario tee -a "$perfil" >/dev/null <<EOF
$INICIO
if [ -z "\$DISPLAY" ] && [ "\$(tty)" = "/dev/tty1" ]; then
    exec startx
fi
$FIM
EOF

    systemctl daemon-reload
    systemctl enable getty@tty1.service
    systemctl set-default multi-user.target

    if instalado slim; then
        msg "Removendo o SLiM"
        echo "ATENÇÃO: isso pode encerrar a sessão gráfica atual."
        echo "O ideal é executar este script no terminal Ctrl+Alt+F2."
        if confirmar "Remover o SLiM agora?"; then
            apt-get purge -y slim
        else
            systemctl disable slim.service 2>/dev/null || true
            rm -f /etc/systemd/system/display-manager.service
            echo "SLiM mantido no disco. Execute novamente para removê-lo."
        fi
    fi
    msg "startx configurado para $USUARIO. Reinicie o sistema."
}

# --- Início ---
(( EUID == 0 )) || erro "Execute com: sudo bash $0"
command -v apt-get >/dev/null || erro "Este script é para Debian."

USUARIO=${SUDO_USER:-}
if [[ -z $USUARIO || $USUARIO == root ]]; then
    read -rp "Usuário do auto login: " USUARIO
fi
[[ -n $USUARIO && $USUARIO != root ]] || erro "Informe um usuário comum."
id "$USUARIO" >/dev/null 2>&1 || erro "Usuário inexistente."
CASA=$(getent passwd "$USUARIO" | cut -d: -f6)
[[ -d $CASA ]] || erro "Pasta pessoal não encontrada."

cat <<EOF

Auto login para: $USUARIO
  1) Configurar o SLiM
  2) Configurar o startx e remover o SLiM
  0) Sair
EOF
read -rp "Opção: " opcao

case $opcao in
    1) configurar_slim ;;
    2) configurar_startx ;;
    0) exit 0 ;;
    *) erro "Opção inválida." ;;
esac
