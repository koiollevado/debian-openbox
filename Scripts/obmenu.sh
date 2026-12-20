#!/usr/bin/env bash
# obmenu.sh — gera o menu.xml do Openbox a partir dos arquivos .desktop
#
# Uso:
#   ./obmenu.sh listar     # 1º momento: cria apps.tsv (editável)
#   ./obmenu.sh gerar      # 2º momento: cria menu.xml a partir do apps.tsv
#   ./obmenu.sh instalar   # copia menu.xml para ~/.config/openbox (com backup)
#
# Variáveis opcionais:
#   APPS_TSV=apps.tsv  MENU_XML=menu.xml  TERMINAL="x-terminal-emulator -e"
#   APPS_DIRS="/usr/share/applications $HOME/.local/share/applications"

set -euo pipefail

APPS_TSV="${APPS_TSV:-apps.tsv}"
MENU_XML="${MENU_XML:-menu.xml}"
TERMINAL="${TERMINAL:-x-terminal-emulator -e}"
APPS_DIRS="${APPS_DIRS:-/usr/share/applications /usr/local/share/applications $HOME/.local/share/applications}"
OB_DIR="${OB_DIR:-$HOME/.config/openbox}"
TAB=$'\t'

# ---------------------------------------------------------------- utilidades

# Escapa caracteres especiais do XML
xml_esc() {
  local s=$1
  s=${s//&/'&amp;'}
  s=${s//</'&lt;'}
  s=${s//>/'&gt;'}
  s=${s//\"/'&quot;'}
  printf '%s' "$s"
}

# Converte a lista "Categories=" do .desktop numa categoria do menu
mapear_categoria() {
  local c=";$1;"
  case "$c" in
    *";Settings;"*|*";PackageManager;"*)        echo "Configurações" ;;
    *";Development;"*)                          echo "Desenvolvimento" ;;
    *";Game;"*)                                 echo "Jogos" ;;
    *";Office;"*)                               echo "Escritório" ;;
    *";Graphics;"*)                             echo "Gráficos" ;;
    *";AudioVideo;"*|*";Audio;"*|*";Video;"*)   echo "Multimídia" ;;
    *";Network;"*|*";WebBrowser;"*)             echo "Internet" ;;
    *";Education;"*|*";Science;"*)              echo "Educação e Ciência" ;;
    *";System;"*|*";Security;"*)                echo "Sistema" ;;
    *";Utility;"*)                              echo "Acessórios" ;;
    *)                                          echo "Outros" ;;
  esac
}

# Índice de ícones: escolhe o melhor arquivo por nome (png > svg > xpm)
# Saída: nome<TAB>caminho
indexar_icones() {
  local dirs=() d
  for d in /usr/share/icons /usr/share/pixmaps "$HOME/.local/share/icons" "$HOME/.icons"; do
    [[ -d $d ]] && dirs+=("$d")
  done
  [[ ${#dirs[@]} -eq 0 ]] && return 0

  find -L "${dirs[@]}" -type f \
       \( -path '*/apps/*' -o -path '*/pixmaps/*' \) \
       \( -name '*.png' -o -name '*.svg' -o -name '*.xpm' \) 2>/dev/null |
  awk '
    {
      path = $0
      n = split(path, p, "/"); file = p[n]
      name = file; sub(/\.[^.]+$/, "", name)
      rank = 0
      if (path ~ /\.png$/)      rank = (path ~ /\/48x48\//) ? 6 : (path ~ /\/(32x32|64x64)\//) ? 5 : 4
      else if (path ~ /\.svg$/) rank = 3
      else                      rank = 1
      if (rank > best[name]) { best[name] = rank; where[name] = path }
    }
    END { for (n in where) printf "%s\t%s\n", n, where[n] }'
}

# ----------------------------------------------------------------- 1) listar

cmd_listar() {
  [[ -f $APPS_TSV ]] && cp -f "$APPS_TSV" "$APPS_TSV.bak" &&
    echo "Backup do arquivo anterior: $APPS_TSV.bak"

  echo "Indexando ícones..."
  declare -A ICONE
  local n p
  while IFS=$'\t' read -r n p; do ICONE["$n"]=$p; done < <(indexar_icones)

  local lang="${LANG%%.*}"   # ex.: pt_BR
  local tmp; tmp=$(mktemp)
  trap "rm -f '$tmp'" EXIT

  echo "Lendo arquivos .desktop..."
  local dir f
  for dir in $APPS_DIRS; do
    [[ -d $dir ]] || continue
    while IFS= read -r -d '' f; do
      # Só a seção [Desktop Entry]; campos separados por \x1f (evita colapso de campos vazios)
      awk -v lang="$lang" '
        /^\[Desktop Entry\]/ { ent = 1; next }
        /^\[/                { if (ent) exit; next }
        !ent || /^#/         { next }
        {
          i = index($0, "="); if (!i) next
          k = substr($0, 1, i - 1); v = substr($0, i + 1)
          if (k == "Name" && !nome_loc) nome = v
          else if (k == "Name[" lang "]") { nome = v; nome_loc = 1 }
          else if (k == "Exec" && !ex)  ex = v
          else if (k == "Icon" && !ic)  ic = v
          else if (k == "Categories")   cat = v
          else if (k == "Type")         tipo = v
          else if (k == "NoDisplay" && v == "true") skip = 1
          else if (k == "Hidden"    && v == "true") skip = 1
          else if (k == "Terminal"  && v == "true") term = 1
        }
        END {
          if (skip || tipo != "Application" || nome == "" || ex == "") exit
          printf "%s\037%s\037%s\037%s\037%d\n", nome, ic, ex, cat, term
        }' "$f" >> "$tmp"
    done < <(find "$dir" -maxdepth 2 -name '*.desktop' -print0 2>/dev/null)
  done

  {
    printf '# Colunas separadas por TAB: categoria, rótulo, ícone, comando\n'
    printf '# Edite à vontade: renomeie, mude a categoria ou apague linhas.\n'
    printf '# Use "-" em ícone para entrada sem ícone. Linhas com # são ignoradas.\n'
    local nome ic ex cat term cmd cat_menu icone
    while IFS=$'\x1f' read -r nome ic ex cat term; do
      # remove códigos %U %F %i etc. e normaliza espaços
      cmd=$(sed -E 's/%%/\x01/g; s/ ?%[a-zA-Z]//g; s/\x01/%/g; s/[[:space:]]+$//' <<< "$ex")
      [[ $term == 1 ]] && cmd="$TERMINAL $cmd"
      cat_menu=$(mapear_categoria "$cat")

      if [[ -z $ic ]]; then icone="-"
      elif [[ $ic == /* ]]; then icone=$ic
      else icone="${ICONE[$ic]:--}"
      fi

      nome=${nome//$TAB/ }; cmd=${cmd//$TAB/ }
      printf '%s\t%s\t%s\t%s\n' "$cat_menu" "$nome" "$icone" "$cmd"
    done < "$tmp" | sort -u -t "$TAB" -k1,1 -k2,2
  } > "$APPS_TSV"

  echo "Gerado: $APPS_TSV ($(grep -vc '^#' "$APPS_TSV") aplicativos)"
  echo "Próximo passo: edite o arquivo e execute: $0 gerar"
}

# ------------------------------------------------------------------ 2) gerar

cmd_gerar() {
  [[ -f $APPS_TSV ]] || { echo "ERRO: $APPS_TSV não existe. Execute '$0 listar' primeiro." >&2; exit 1; }

  local tmp; tmp=$(mktemp)
  trap "rm -f '$tmp'" EXIT

  {
    printf '<?xml version="1.0" encoding="UTF-8"?>\n'
    printf '<openbox_menu xmlns="http://openbox.org/3.4/menu">\n'
    printf '  <menu id="root-menu" label="Aplicativos">\n'

    local prev="" n=0 cat rot ico cmd
    # sort estável: agrupa categorias mantendo a ordem das suas edições
    while IFS=$'\t' read -r cat rot ico cmd; do
      [[ -z $cat || -z $rot || -z $cmd ]] && continue
      if [[ $cat != "$prev" ]]; then
        [[ -n $prev ]] && printf '    </menu>\n'
        n=$((n + 1))
        printf '    <menu id="cat-%d" label="%s">\n' "$n" "$(xml_esc "$cat")"
        prev=$cat
      fi
      if [[ -n $ico && $ico != "-" ]]; then
        printf '      <item label="%s" icon="%s">\n' "$(xml_esc "$rot")" "$(xml_esc "$ico")"
      else
        printf '      <item label="%s">\n' "$(xml_esc "$rot")"
      fi
      printf '        <action name="Execute">\n'
      printf '          <command>%s</command>\n' "$(xml_esc "$cmd")"
      printf '        </action>\n'
      printf '      </item>\n'
    done < <(grep -v -e '^[[:space:]]*#' -e '^[[:space:]]*$' "$APPS_TSV" |
             sort -s -t "$TAB" -k1,1)
    [[ -n $prev ]] && printf '    </menu>\n'

    cat << 'EOF'
    <separator/>
    <item label="Reconfigurar Openbox">
      <action name="Reconfigure"/>
    </item>
    <item label="Sair">
      <action name="Exit"/>
    </item>
    <item label="Reiniciar">
      <action name="Execute"><command>systemctl reboot</command></action>
    </item>
    <item label="Desligar">
      <action name="Execute"><command>systemctl poweroff</command></action>
    </item>
  </menu>
</openbox_menu>
EOF
  } > "$tmp"

  if command -v xmllint >/dev/null 2>&1; then
    xmllint --noout "$tmp" || { echo "ERRO: XML inválido, nada foi gravado." >&2; exit 1; }
  else
    echo "Aviso: xmllint não encontrado; XML não validado." >&2
  fi

  mv -f "$tmp" "$MENU_XML"
  trap - EXIT
  echo "Gerado: $MENU_XML"
  echo "Para ativar: $0 instalar"
}

# --------------------------------------------------------------- 3) instalar

cmd_instalar() {
  [[ -f $MENU_XML ]] || { echo "ERRO: $MENU_XML não existe. Execute '$0 gerar' primeiro." >&2; exit 1; }
  mkdir -p "$OB_DIR"
  if [[ -f $OB_DIR/menu.xml ]]; then
    local bak="$OB_DIR/menu.xml.bak-$(date +%Y%m%d-%H%M%S)"
    cp -f "$OB_DIR/menu.xml" "$bak"
    echo "Backup: $bak"
  fi
  cp -f "$MENU_XML" "$OB_DIR/menu.xml"
  echo "Instalado em $OB_DIR/menu.xml"
  if command -v openbox >/dev/null 2>&1; then
    openbox --reconfigure && echo "Openbox reconfigurado."
  else
    echo "openbox não encontrado; rode 'openbox --reconfigure' manualmente."
  fi
}

# ---------------------------------------------------------------------- main

case "${1:-}" in
  listar)   cmd_listar ;;
  gerar)    cmd_gerar ;;
  instalar) cmd_instalar ;;
  *) sed -n '2,10p' "$0" | sed 's/^# \{0,1\}//'; exit 1 ;;
esac
