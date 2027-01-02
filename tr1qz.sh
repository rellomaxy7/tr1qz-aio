#!/usr/bin/env bash
# ============================================================================
#   TR1QZ GUI - AIO   |   All-In-One VPS Control Center
#   Run:      sudo bash tr1qz.sh
#   Install:  sudo bash tr1qz.sh --install     (then just type: tr1qz)
# ============================================================================
TR_VERSION="5.4.0"
SELF_URL=https://github.com/rellomaxy7/tr1qz-aio/raw/main/tr1qz.sh
set -o pipefail
umask 022

# A UTF-8 locale is needed for box drawing and correct padding.
case "${LC_ALL:-${LC_CTYPE:-${LANG:-}}}" in
  *[Uu][Tt][Ff]*) ;;
  *) if grep -qiE '^C\.utf-?8$' <<<"$(locale -a 2>/dev/null)"; then export LC_ALL=C.UTF-8; fi ;;
esac

# -------------------------------- settings ----------------------------------
DRY_RUN=0
NO_ANIM=${TR1QZ_NO_ANIM:-0}
ETC_DIR=/etc/tr1qz
BK_DIR=${TR1QZ_BACKUP_DIR:-/var/backups/tr1qz}
LOG_FILE=/var/log/tr1qz.log
BIN=/usr/local/bin/tr1qz

# -------------------------------- theme -------------------------------------
if [ -t 1 ] && [ -z "${NO_COLOR:-}" ]; then
  if [[ "${COLORTERM:-}" == *truecolor* || "${COLORTERM:-}" == *24bit* ]]; then
    C1=$'\e[38;2;90;0;0m'    C2=$'\e[38;2;139;0;0m'   C3=$'\e[38;2;178;16;28m'
    C4=$'\e[38;2;224;32;44m' TX=$'\e[38;2;232;220;220m' DIM=$'\e[38;2;140;112;112m'
  else
    C1=$'\e[38;5;52m' C2=$'\e[38;5;88m' C3=$'\e[38;5;124m'
    C4=$'\e[38;5;196m' TX=$'\e[38;5;254m' DIM=$'\e[38;5;244m'
  fi
  OK=$'\e[38;5;71m' WARN=$'\e[38;5;178m' B=$'\e[1m' N=$'\e[0m'
else
  C1='' C2='' C3='' C4='' TX='' DIM='' OK='' WARN='' B='' N=''
fi

LOGO=(
"████████╗██████╗  ██╗ ██████╗ ███████╗"
"╚══██╔══╝██╔══██╗███║██╔═══██╗╚══███╔╝"
"   ██║   ██████╔╝╚██║██║   ██║  ███╔╝ "
"   ██║   ██╔══██╗ ██║██║▄▄ ██║ ███╔╝  "
"   ██║   ██║  ██║ ██║╚██████╔╝███████╗"
"   ╚═╝   ╚═╝  ╚═╝ ╚═╝ ╚══▀▀═╝ ╚══════╝"
)

# -------------------------------- basics ------------------------------------
cols()  { local c; c=$(tput cols 2>/dev/null) || c=80; echo "${c:-80}"; }
rep()   { local i s=''; for ((i=0;i<$2;i++)); do s+=$1; done; printf '%s' "$s"; }
say()   { printf '  %s%s%s\n' "$TX" "$*" "$N"; }
note()  { printf '  %s%s%s\n' "$DIM" "$*" "$N"; }
good()  { printf '  %s✔%s %s\n' "$OK" "$N" "$*"; }
warn()  { printf '  %s▲%s %s\n' "$WARN" "$N" "$*"; }
err()   { printf '  %s✘%s %s\n' "$C4" "$N" "$*" >&2; }
have()  { command -v "$1" >/dev/null 2>&1; }
log()   { [ -w "$(dirname "$LOG_FILE")" ] && printf '%s %s\n' "$(date '+%F %T')" "$*" >>"$LOG_FILE" 2>/dev/null; return 0; }
ip4()   { hostname -I 2>/dev/null | awk '{print $1}'; }
pause() { [ -t 0 ] || return 0; printf '\n  %sPress Enter...%s' "$DIM" "$N"; read -r _; }
ask()   { local __v; printf '  %s❯%s %s ' "$C4" "$N" "$1"; read -r __v || __v=''; printf -v "$2" '%s' "$__v"; }
yes_no(){ local a; ask "$1 [y/N]:" a; [[ $a =~ ^[Yy]$ ]]; }
need_root() {
  [ "$DRY_RUN" = 1 ] && return 0
  [ "${EUID:-$(id -u)}" -eq 0 ] && return 0
  err "This needs root:  sudo tr1qz"; return 1
}
# Run a command, or only print it in --dry-run mode.
run() {
  printf '  %s$ %s%s\n' "$DIM" "$*" "$N"
  [ "$DRY_RUN" = 1 ] && return 0
  log "RUN $1 ${2:-}"
  "$@"
}
pkg() {
  if   have apt-get; then run apt-get update -qq && run env DEBIAN_FRONTEND=noninteractive apt-get install -y "$@"
  elif have dnf;     then run dnf install -y "$@"
  elif have yum;     then run yum install -y "$@"
  else err "No supported package manager found"; return 1; fi
}
ensure() { have "$1" || pkg "${2:-$1}"; }

# Download a vendor script, show what it is, and run only after approval.
# usage: remote <interpreter> <url> [script args...]
remote() {
  local sh=$1 url=$2; shift 2
  note "Source : $url"
  if [ "$DRY_RUN" = 1 ]; then note "(dry-run) would download and run: $sh $*"; return 0; fi
  need_root || return 1
  ensure curl || return 1
  local f a rc; f=$(mktemp /tmp/tr1qz.XXXXXX) || return 1
  if ! curl -fsSL --proto '=https' --tlsv1.2 "$url" -o "$f" || [ ! -s "$f" ]; then
    err "Download failed"; rm -f "$f"; return 1
  fi
  note "Size   : $(wc -c <"$f") bytes"
  note "SHA256 : $(sha256sum "$f" | cut -d' ' -f1)"
  while [ "${AUTO:-0}" != 1 ]; do
    ask "[r] run   [v] view first   [c] cancel:" a
    case $a in
      v|V) if have less; then less "$f"; else cat "$f"; fi ;;
      r|R) break ;;
      *)   rm -f "$f"; warn "Cancelled"; return 1 ;;
    esac
  done
  log "REMOTE $url"
  "$sh" "$f" "$@"; rc=$?
  rm -f "$f"
  if [ $rc -eq 0 ]; then good "Finished"; else err "Installer exit code $rc"; fi
  return $rc
}

# ------------------------------- animation ----------------------------------
banner_colors=()
cursor_on() { [ -t 1 ] && printf '\e[?25h'; }
intro() {
  [ "$NO_ANIM" = 1 ] && return 0
  [ -t 0 ] && [ -t 1 ] || return 0
  [ "$(cols)" -ge 46 ] || return 0
  local glyph='▓▒░#$%&@01<>/\' w=${#LOGO[0]} pad step r i line noise key skip=0
  pad=$(( ($(cols) - w) / 2 ))
  banner_colors=("$C4" "$C4" "$C3" "$C3" "$C2" "$C1")
  trap 'cursor_on; printf "%s\n" "$N"; exit 130' INT TERM
  printf '\e[?25l\e[2J\e[H\n\n'
  # 1) glitch reveal, left to right
  for ((step=0; step<=w; step+=3)); do
    printf '\e[3;1H'
    for r in "${!LOGO[@]}"; do
      line=${LOGO[r]:0:step}; noise=''
      for ((i=0; i<5 && step+i<w; i++)); do noise+=${glyph:RANDOM%${#glyph}:1}; done
      printf '%*s%s%s%s%s%s\e[K\n' "$pad" '' "${banner_colors[r]}" "$line" "$C1" "$noise" "$N"
    done
    if read -rsn1 -t 0.035 key; then skip=1; break; fi
  done
  if [ $skip = 0 ]; then
    # 2) pulse
    for i in "$C2" "$C3" "$C4" "$TX" "$C4" "$C3"; do
      printf '\e[3;1H'
      for r in "${!LOGO[@]}"; do printf '%*s%s%s%s\n' "$pad" '' "$i" "${LOGO[r]}" "$N"; done
      sleep 0.06
    done
    local title='G U I   ─   A L L   I N   O N E'
    printf '\n%*s' $(( ($(cols) - ${#title}) / 2 )) ''
    for ((i=0; i<${#title}; i++)); do printf '%s%s' "$C4" "${title:i:1}"; sleep 0.012; done
    printf '%s\n\n' "$N"
    # 3) real system checks
    local checks=("Kernel|$(uname -r)" "System|$(os_name)" \
      "Access|$([ "${EUID:-1}" -eq 0 ] && echo root || echo 'limited (no sudo)')" \
      "Docker|$(have docker && echo ready || echo 'not installed')")
    for line in "${checks[@]}"; do
      printf '%*s%s▸%s %-8s %s%s%s\n' "$pad" '' "$C3" "$N" "${line%%|*}" "$DIM" "${line#*|}" "$N"
      sleep 0.09
    done
    # 4) loading bar
    printf '\n'
    for ((i=0; i<=w-8; i+=2)); do
      printf '\r%*s%s%s%s%s%s %3d%%' "$pad" '' "$C4" "$(rep '█' "$i")" "$C1" "$(rep '░' $((w-8-i)))" "$N" $(( i*100/(w-8) ))
      if read -rsn1 -t 0.018 key; then break; fi
    done
    printf '\n'; sleep 0.3
  fi
  cursor_on; trap - INT TERM
}

os_name() { ( . /etc/os-release 2>/dev/null && echo "$PRETTY_NAME" ) || uname -s; }

box_w() { local w; w=$(( $(cols) - 4 )); [ "$w" -gt 68 ] && w=68; [ "$w" -lt 36 ] && w=36; echo "$w"; }
box_top() {   # box_top width [title]
  local t=${2:-}
  [ -n "$t" ] && t=" $t "
  printf '  %s╭─%s%s%s%s%s╮%s\n' "$C3" "$TX$B" "$t" "$N" "$C3" "$(rep '─' $(($1-1-${#t})))" "$N"
}
box_end() { printf '  %s╰%s╯%s\n' "$C3" "$(rep '─' "$1")" "$N"; }
box_row() {   # box_row width plain-text coloured-text
  local pad=$(($1-${#2})); [ $pad -lt 0 ] && pad=0
  printf '  %s│%s%s%*s%s│%s\n' "$C3" "$N" "$3" "$pad" '' "$C3" "$N"
  if [ "${DRAW:-0}" = 1 ]; then sleep 0.008; fi
}
header() {   # header "Section title": compact title bar
  [ -t 1 ] && printf '\e[2J\e[H'
  local w l r gap; w=$(box_w)
  l="  TR1QZ  ◆  ${1:-Main Menu}"; r="v$TR_VERSION  "
  l=${l:0:$((w-${#r}-1))}; gap=$((w-${#l}-${#r}))
  echo; box_top "$w"
  box_row "$w" "$l$(rep ' ' $gap)$r" "$C4$B${l:0:7}$N$TX$B${l:7}$N$(rep ' ' $gap)$DIM$r$N"
  box_end "$w"
  note "$(hostname)  •  $(ip4)  •  $(os_name)$([ "$DRY_RUN" = 1 ] && echo '  •  DRY-RUN')"
  status_bar
  echo
}
center() {   # center width text color
  local w=$1 t=$2 l; l=$(( (w - ${#t}) / 2 )); [ $l -lt 0 ] && l=0
  printf '  %s║%*s%s%s%s%*s%s║%s\n' "$C2" "$l" '' "$3" "$t" "$N" $((w-l-${#t})) '' "$C2" "$N"
}
item() { printf '  %s%3s%s  %s%s%s\n' "$C4$B" "$1" "$N" "$TX" "$2" "$N"; }

# menu "Title" "#Section" "Label~description::command" ...
menu_rows() {   # draws the boxes; uses menu's e[] and fills cmds[]
  local w two=0 x label desc n=0 open=0 half cell='' cellc='' txt col
  w=$(box_w); half=$((w/2))
  local count=0; for x in "${e[@]}"; do [[ $x == \#* ]] || count=$((count+1)); done
  [ "$count" -gt 18 ] && [ "$w" -ge 60 ] && two=1
  cmds=()
  flush() { [ -n "$cell" ] && box_row "$w" "$cell" "$cellc"; cell=''; cellc=''; }
  for x in "${e[@]}"; do
    if [[ $x == \#* ]]; then
      if [ $open = 1 ]; then flush; box_end "$w"; fi
      box_top "$w" "${x#\#}"; open=1; continue
    fi
    [ $open = 1 ] || { box_top "$w"; open=1; }
    n=$((n+1)); cmds+=("${x##*::}")
    label=${x%%::*}; desc=''
    [[ $label == *~* ]] && { desc=${label#*~}; label=${label%%~*}; }
    printf -v txt ' %3d  ' "$n"
    if [ $two = 1 ]; then
      label=${label:0:$((half-7))}
      printf -v col '%s%s%s%s%s%s' "$C4$B" "$txt" "$N" "$TX" "$label" "$N"
      if [ -z "$cell" ]; then
        printf -v cell '%s%-*s' "$txt" $((half-6)) "$label"
        printf -v cellc '%s%*s' "$col" $((half-6-${#label})) ''
      else cell+="$txt$label"; cellc+=$col; flush; fi
    else
      local room=$((w-6-26-1))
      printf -v label '%-26s' "${label:0:26}"
      [ "$room" -gt 0 ] && desc=${desc:0:room} || desc=''
      box_row "$w" "$txt$label$desc" "$C4$B$txt$N$TX$label$N$DIM$desc$N"
    fi
  done
  flush; [ $open = 1 ] && box_end "$w"
}
menu() {
  local title=$1; shift
  local e=("$@") c cmds
  while :; do
    header "$title"
    DRAW=0; [ -t 1 ] && [ "$NO_ANIM" != 1 ] && [ "${SEEN:-}" != "$title" ] && DRAW=1
    SEEN=$title
    menu_rows; DRAW=0
    printf '\n  %s  0%s  %sBack / Exit%s\n\n' "$C4$B" "$N" "$DIM" "$N"
    printf '  %s❯%s Select: ' "$C4" "$N"
    read -r c || return 0
    if [ "$c" = 0 ] || [ "$c" = q ]; then return 0; fi
    if [[ $c =~ ^[0-9]{1,3}$ ]] && ((10#$c>=1 && 10#$c<=${#cmds[@]})); then
      echo
      # shellcheck disable=SC2086
      ${cmds[10#$c-1]} || pause   # keep the error on screen before redraw
    else
      warn "Invalid option"; sleep 0.6
    fi
  done
}

# ----------------------------- panel registry -------------------------------
# id|name|category|method|target|port|service|note
# method: bash/sh = vendor script, fn = built-in function, docs = official guide
PANELS=(
"pterodactyl|Pterodactyl|game|fn|i_pterodactyl|80|s:pteroq|Panel + Wings, automatic"
"pelican|Pelican Panel|game|fn|i_pelican|8087|s:tr1qz-q-pelican|"
"pufferpanel|PufferPanel|game|fn|i_puffer|8080|s:pufferpanel|"
"crafty|Crafty Controller|game|fn|i_crafty|8443|s:crafty|"
"mcsmanager|MCSManager|game|bash|https://script.mcsmanager.com/setup.sh|23333|s:mcsm-web|"
"jexactyl|Jexactyl|game|fn|i_jexactyl|8082|s:tr1qz-q-jexactyl|"
"reviactyl|Reviactyl|game|fn|i_reviactyl|8084|s:tr1qz-q-reviactyl|"
"amp|AMP (CubeCoders)|game|bash|https://getamp.sh|8080||Needs a paid license"
"multicraft|Multicraft|game|fn|i_multicraft|||Needs a paid license"
"ogp|OpenGamePanel|game|fn|i_ogp|||"
"hestia|HestiaCP|web|bash|https://raw.githubusercontent.com/hestiacp/hestiacp/release/install/hst-install.sh|8083|s:hestia|Needs a fresh OS"
"webmin|Webmin|web|fn|i_webmin|10000|s:webmin|"
"cyberpanel|CyberPanel|web|sh|https://cyberpanel.net/install.sh|8090|s:lscpd|Needs a fresh OS"
"aapanel|aaPanel|web|fn|i_aapanel|8888|s:bt|Needs a fresh OS"
"ispconfig|ISPConfig|web|sh|https://get.ispconfig.org|8080||Needs a fresh OS"
"cpanel|cPanel & WHM|web|fn|i_cpanel|2087|s:cpanel|Paid license, fresh OS"
"plesk|Plesk|web|sh|https://autoinstall.plesk.com/one-click-installer|8443|s:psa|Paid license, fresh OS"
"directadmin|DirectAdmin|web|fn|i_directadmin|2222|s:directadmin|Paid license"
"cloudpanel|CloudPanel|web|fn|i_cloudpanel|8443||Needs a fresh OS"
"1panel|1Panel|web|bash|https://resource.1panel.pro/v2/quick_start.sh||s:1panel-core|The installer shows the port"
"virtualmin|Virtualmin|web|sh|https://download.virtualmin.com/virtualmin-install.sh|10000|s:webmin|Needs a fresh OS"
"froxlor|Froxlor|web|bash|https://get.froxlor.org|80||"
"yunohost|YunoHost|web|bash|https://install.yunohost.org|443|s:yunohost-api|Debian, fresh OS"
"coolify|Coolify|app|bash|https://cdn.coollabs.io/coolify/install.sh|8000|d:coolify|"
"dokploy|Dokploy|app|sh|https://dokploy.com/install.sh|3000||"
"portainer|Portainer|app|fn|i_portainer|9443|d:portainer|"
"caprover|CapRover|app|fn|i_caprover|3000||Ports 80/443 must be free"
"casaos|CasaOS|app|bash|https://get.casaos.io|80|s:casaos-gateway|"
"rancher|Rancher|app|fn|i_rancher|8443|d:rancher|--privileged container"
"dokku|Dokku|app|fn|i_dokku|80|s:nginx|"
"easypanel|Easypanel|app|fn|i_easypanel|3000|d:easypanel|A fresh server is best"
"npm|Nginx Proxy Manager|app|fn|i_npm|81|d:npm|"
"runtipi|Runtipi|app|bash|https://setup.runtipi.io|80||"
"cockpit|Cockpit|app|fn|i_cockpit|9090|s:cockpit.socket|"
"traefik|Traefik|app|fn|i_traefik|80|d:traefik|"
"uptimekuma|Uptime Kuma|app|fn|i_kuma|3001|d:uptime-kuma|"
"dockge|Dockge|app|fn|i_dockge|5001|d:dockge|"
"netdata|Netdata|app|fn|i_netdata|19999|d:netdata|"
"n8n|n8n Automation|app|fn|i_n8n|5678|d:n8n|"
"gitea|Gitea|app|fn|i_gitea|3002|d:gitea|"
"convoy|Convoy|vps|fn|i_convoy|80||Use a KVM/VM, not the Proxmox host"
"ctrlpanel|CtrlPanel|vps|fn|i_ctrlpanel|8086|s:tr1qz-q-ctrlpanel|Needs a Pterodactyl panel"
"whmcs|WHMCS|vps|fn|i_whmcs|8088||Paid license and zip needed"
"paymenter|Paymenter|vps|fn|i_paymenter|8085|s:tr1qz-q-paymenter|"
)

panel_row() { local r; for r in "${PANELS[@]}"; do [ "${r%%|*}" = "$1" ] && { echo "$r"; return 0; }; done; return 1; }

# ------------------------------ installers ----------------------------------
need_docker() {
  have docker && return 0
  warn "Docker is required"
  [ "$DRY_RUN" = 1 ] || [ "$AUTO" = 1 ] || yes_no "Install Docker now?" || return 1
  remote sh https://get.docker.com
}
# container <name> <docker run args...>
container() {
  local name=$1; shift
  need_root && need_docker || return 1
  if [ "$DRY_RUN" != 1 ] && grep -qx "$name" <<<"$(docker ps -a --format '{{.Names}}')"; then
    warn "'$name' already exists"; return 0
  fi
  run docker run -d --name "$name" --restart unless-stopped "$@" && good "$name started"
}
# Admin UIs bind to 127.0.0.1 unless the user chooses public access.
BIND=127.0.0.1
choose_bind() {
  BIND=127.0.0.1
  [ "$DRY_RUN" = 1 ] && return 0
  if [ "$AUTO" = 1 ]; then
    [ "${TR1QZ_PRIVATE:-0}" = 1 ] || { BIND=0.0.0.0; warn "Public access: set the admin password right after install"; }
    return 0
  fi
  if yes_no "Allow direct internet access? (if not, use an SSH tunnel)"; then BIND=0.0.0.0; fi
}
tunnel_hint() { [ "$BIND" = 127.0.0.1 ] && note "From your PC:  ssh -L $1:127.0.0.1:$1 root@$(ip4)"; return 0; }

i_portainer() { choose_bind; container portainer -p "$BIND:9443:9443" -v /var/run/docker.sock:/var/run/docker.sock -v portainer_data:/data portainer/portainer-ce:lts && tunnel_hint 9443; }
i_kuma()      { choose_bind; container uptime-kuma -p "$BIND:3001:3001" -v uptime-kuma:/app/data louislam/uptime-kuma:2 && tunnel_hint 3001; }
i_npm()       { choose_bind; container npm -p 80:80 -p 443:443 -p "$BIND:81:81" -v npm_data:/data -v npm_le:/etc/letsencrypt jc21/nginx-proxy-manager:latest && tunnel_hint 81; }
i_dockge()    { choose_bind; run mkdir -p /opt/stacks; container dockge -p "$BIND:5001:5001" -v /var/run/docker.sock:/var/run/docker.sock -v dockge_data:/app/data -v /opt/stacks:/opt/stacks -e DOCKGE_STACKS_DIR=/opt/stacks louislam/dockge:1 && tunnel_hint 5001; }
i_netdata()   { BIND=127.0.0.1; container netdata -p "$BIND:19999:19999" --cap-add SYS_PTRACE --security-opt apparmor=unconfined -v /proc:/host/proc:ro -v /sys:/host/sys:ro netdata/netdata && tunnel_hint 19999; }
i_n8n()       { choose_bind; container n8n -p "$BIND:5678:5678" -v n8n_data:/home/node/.n8n -e N8N_SECURE_COOKIE=false docker.n8n.io/n8nio/n8n && tunnel_hint 5678; }
i_gitea()     { choose_bind; container gitea -p "$BIND:3002:3000" -p 2221:22 -v gitea_data:/data gitea/gitea:latest && tunnel_hint 3002; }
i_traefik()   { choose_bind; container traefik -p 80:80 -p "$BIND:8081:8080" -v /var/run/docker.sock:/var/run/docker.sock:ro traefik:v3 --api.insecure=true --providers.docker=true --providers.docker.exposedbydefault=false --entrypoints.web.address=:80 && tunnel_hint 8081; }
i_rancher()   { choose_bind; container rancher --privileged -p "$BIND:8080:80" -p "$BIND:8443:443" rancher/rancher:latest && tunnel_hint 8443; }
i_caprover()  {   # one-shot bootstrap container: CapRover then manages its own services
  need_root && need_docker || return 1
  run docker run -d -e ACCEPTED_TERMS=true -p 80:80 -p 443:443 -p 3000:3000 -v /var/run/docker.sock:/var/run/docker.sock -v /captain:/captain caprover/caprover && good "CapRover is starting"
  warn "Change the default password right after the first login"
}
i_easypanel() { need_root && need_docker || return 1; run docker run --rm -it -v /etc/easypanel:/etc/easypanel -v /var/run/docker.sock:/var/run/docker.sock:ro easypanel/easypanel setup; }
i_cockpit()   { need_root && pkg cockpit && run systemctl enable --now cockpit.socket; }
i_webmin()    { need_root && remote sh https://raw.githubusercontent.com/webmin/webmin/master/webmin-setup-repo.sh && pkg webmin; }
i_puffer()    { need_root && remote bash https://packagecloud.io/install/repositories/pufferpanel/pufferpanel/script.deb.sh && pkg pufferpanel && run systemctl enable --now pufferpanel && note "To create an admin: pufferpanel user add"; }
i_aapanel()   { remote bash https://www.aapanel.com/script/install_7.0_en.sh aapanel; }
i_cpanel()    { ( cd /home 2>/dev/null; remote sh https://securedownloads.cpanel.net/latest ); }
i_cloudpanel(){ DB_ENGINE=MARIADB_11.8 remote bash https://installer.cloudpanel.io/ce/v2/install.sh; }
i_dokku()     { DOKKU_TAG=v0.38.27 remote bash https://dokku.com/install/v0.38.27/bootstrap.sh; }
i_directadmin() {
  local key=auto
  [ "$DRY_RUN" = 1 ] || { ask "License key (press Enter if unknown):" key; key=${key:-auto}; }
  remote bash https://download.directadmin.com/setup.sh "$key"
}
i_crafty() {
  need_root && ensure git || return 1
  local d=/opt/crafty-installer
  [ -d "$d" ] || run git clone https://gitlab.com/crafty-controller/crafty-installer-4.0.git "$d" || return 1
  [ "$DRY_RUN" = 1 ] && return 0
  yes_no "Run the Crafty installer?" && ( cd "$d" && ./install_crafty.sh )
}

# -------------------------------- domain gate --------------------------------
# A panel goes live only with a real domain that reaches this server.
panel_domain_ok() { [[ $1 =~ ^([A-Za-z0-9]([A-Za-z0-9-]*[A-Za-z0-9])?\.)+[A-Za-z]{2,}$ ]]; }
domain_reaches() {   # proof by secret file, also works behind Cloudflare or another proxy
  local d=$1 tok dir pid='' got
  tok="tr1qz-$(rand_pw)"
  if ! port_busy 80; then
    have python3 || pkg python3 || return 1
    dir=$(mktemp -d) || return 1
    echo "$tok" >"${dir:?}/$tok"
    python3 -I -m http.server 80 --directory "$dir" >/dev/null 2>&1 & pid=$!
  elif have nginx && pgrep -x nginx >/dev/null 2>&1; then
    printf 'server {\n    listen 80;\n    server_name %s;\n    location = /%s { return 200 "%s"; }\n}\n' "$d" "$tok" "$tok" >/etc/nginx/sites-enabled/tr1qz-check.conf
    nginx -t >/dev/null 2>&1 && nginx -s reload >/dev/null 2>&1
  else return 1; fi
  sleep 2
  got=$(curl -fsSL -m 10 --noproxy "$d" "http://$d/$tok" 2>/dev/null)
  if [ -n "$pid" ]; then kill "$pid" 2>/dev/null; rm -f "${dir:?}/$tok"; rmdir "${dir:?}"
  else rm -f /etc/nginx/sites-enabled/tr1qz-check.conf; nginx -s reload >/dev/null 2>&1; fi
  [ "$got" = "$tok" ]
}
domain_check() {   # domain_check <domain>
  local d=$1 me ips
  panel_domain_ok "$d" || { err "'$d' is not a domain name (an IP address is not accepted)"; return 1; }
  ips=$(getent ahostsv4 "$d" | awk '{print $1}' | sort -u)
  [ -n "$ips" ] || { err "$d has no DNS record. Add an A record first."; return 1; }
  me=$(public_ip)
  if [ -n "$me" ] && [ "$ips" = "$me" ]; then good "$d points to this server ($me)"; return 0; fi
  note "$d resolves to $(echo $ips), this server is ${me:-unknown}. Testing through it..."
  fw_allow 80
  if domain_reaches "$d"; then good "$d reaches this server through a proxy"; return 0; fi
  err "$d does not reach this server, so the panel will not be installed"
  note "Point the A record to ${me:-your server IP}. On Cloudflare use 'DNS only' (grey cloud) while installing."
  return 1
}
domain_gate() {   # domain_gate <panel-id> ; sets PANEL_DOMAIN
  local saved="$STATE_DIR/domain-$1" d=${TR1QZ_DOMAIN:-}
  [ -z "$d" ] && [ -s "$saved" ] && d=$(cat "$saved")
  if [ -z "$d" ]; then
    [ -t 0 ] || { err "Set TR1QZ_DOMAIN=panel.example.com"; return 1; }
    ask "Domain for this panel (e.g. panel.example.com):" d
  fi
  need_root && ensure curl || return 1
  domain_check "$d" || return 1
  mkdir -p "$STATE_DIR" && echo "$d" >"$saved"
  PANEL_DOMAIN=$d
}

# ------------------------------ panel screens -------------------------------
panel_install() {
  local id name cat method target port svc nt
  IFS='|' read -r id name cat method target port svc nt <<<"$(panel_row "$1")"
  [ -n "$id" ] || { err "Panel not found: $1"; return 1; }
  say "${B}$name${N}"
  [ -n "$nt" ] && warn "$nt"
  PANEL_DOMAIN=''
  if [ "$DRY_RUN" = 1 ]; then note "(dry-run) would check the panel domain first"
  elif [ "$id" != pterodactyl ]; then domain_gate "$id" || return 1; fi   # Pterodactyl checks its own FQDN
  case $method in
    fn)   "$target" || return 1 ;;
    *)    remote "$method" "$target" || return 1 ;;
  esac
  if [ -n "$PANEL_DOMAIN" ] && [ -e "/etc/nginx/sites-available/tr1qz-$id.conf" ]; then
    tk_ssl "$id" "$PANEL_DOMAIN" || warn "SSL was not set up. Try again from the panel toolkit."
  else
    [ -n "$port" ] && note "Usual port: $port"
    [ -n "$PANEL_DOMAIN" ] && note "Domain: $PANEL_DOMAIN  (for HTTPS use the panel's own setting or Website Manager)"
  fi
  return 0
}
panel_ctl() {   # panel_ctl <service-spec> status|logs|restart
  local kind=${1%%:*} n=${1#*:}
  [ -z "$1" ] && { warn "No service name is set for this panel"; return; }
  if [ "$kind" = d ]; then
    have docker || { warn "Docker is not installed"; return; }
    case $2 in status) run docker ps -a --filter "name=^/$n$" ;; logs) run docker logs --tail 80 "$n" ;; restart) need_root && run docker restart "$n" ;; esac
  else
    case $2 in status) run systemctl status "$n" --no-pager ;; logs) run journalctl -u "$n" -n 80 --no-pager ;; restart) need_root && run systemctl restart "$n" ;; esac
  fi
}
panel_screen() {
  local id name cat method target port svc nt c
  IFS='|' read -r id name cat method target port svc nt <<<"$(panel_row "$1")"
  while :; do
    header "$name Toolkit"
    [ -n "$nt" ] && { warn "$nt"; echo; }
    item 1 "Install"; item 2 "Status"; item 3 "Logs"; item 4 "Restart"; item 5 "Health Check"
    item 6 "Backup (encrypted)"; item 7 "Restore"; item 8 "Update"; item 9 "SSL Certificate"
    item 10 "Firewall Port"; item 11 "Uninstall"; item 0 "Back"; echo
    ask "Select:" c
    case $c in
      1) panel_install "$id"; pause ;;
      2) panel_ctl "$svc" status; pause ;;
      3) panel_ctl "$svc" logs; pause ;;
      4) panel_ctl "$svc" restart; pause ;;
      5) tk_health "$id"; pause ;;
      6) tk_backup "$id"; pause ;;
      7) bk_restore ;;
      8) tk_update "$id"; pause ;;
      9) tk_ssl "$id"; pause ;;
      10) tk_firewall "$id"; pause ;;
      11) tk_uninstall "$id"; pause ;;
      0|'') return ;;
    esac
  done
}
# panel_list <title> <category|all|search> [query]
panel_list() {
  local title=$1 want=$2 q=${3:-} r id name cat rest ids names i c two
  while :; do
    ids=() names=()
    for r in "${PANELS[@]}"; do
      IFS='|' read -r id name cat rest <<<"$r"
      case $want in
        all) ;;
        search) [[ "${id} ${name,,}" == *"${q,,}"* ]] || continue ;;
        *) [ "$cat" = "$want" ] || continue ;;
      esac
      ids+=("$id"); names+=("$name")
    done
    header "$title"
    [ ${#ids[@]} -eq 0 ] && { warn "Nothing found"; pause; return; }
    two=0; [ "$(cols)" -ge 66 ] && [ ${#ids[@]} -gt 10 ] && two=1
    for i in "${!ids[@]}"; do
      printf '  %s[%s%2d%s]%s %s%-24s%s' "$C2" "$C4" $((i+1)) "$C2" "$N" "$TX" "${names[i]}" "$N"
      if [ $two = 0 ] || (( i % 2 )); then echo; fi
    done
    (( two && ${#ids[@]} % 2 )) && echo
    echo; item 0 "Back"; echo
    ask "Select:" c
    { [ "$c" = 0 ] || [ -z "$c" ]; } && return
    [[ $c =~ ^[0-9]{1,3}$ ]] && ((10#$c>=1 && 10#$c<=${#ids[@]})) && panel_screen "${ids[10#$c-1]}"
  done
}
search_panels() { local q; ask "Panel name:" q; [ -n "$q" ] && panel_list "Search: $q" search "$q"; }
m_hosting() {
  menu "Web and App Panels" \
    "Search all panels::search_panels" \
    "Web Hosting Panels::panel_list Web web" \
    "App and Container Platforms::panel_list Apps app" \
    "VPS and Billing::panel_list Billing vps"
}
m_gamehub() {
  menu "Game Hosting" \
    "#Game Panels" "Pterodactyl (Auto Install)::pt_one" "All Game Panels::panel_list Game game" \
    "#Game Servers without a panel" "Search and install (140+)::game_search" "Manage installed::game_manage"
}

# ------------------------------- dashboard ----------------------------------
bar() {   # bar percent
  local p=$1 n col
  n=$(( p*30/100 )); col=$OK; ((p>70)) && col=$WARN; ((p>90)) && col=$C4
  printf '%s%s%s%s%s %3d%%' "$col" "$(rep '█' $n)" "$C1" "$(rep '░' $((30-n)))" "$N" "$p"
}
stats() {
  local mem disk cpu load
  mem=$(free 2>/dev/null | awk '/^Mem:/{printf "%d",($2-$7)*100/$2}')
  disk=$(df -P / | awk 'NR==2{gsub("%","");print $5}')
  load=$(cut -d' ' -f1-3 /proc/loadavg)
  cpu=$(awk -v n="$(nproc)" '{p=int($1*100/n); if(p>100)p=100; print p}' /proc/loadavg)
  printf '  %-8s %s\n' Load "$(bar "$cpu")"
  printf '  %-8s %s\n' RAM  "$(bar "${mem:-0}")"
  printf '  %-8s %s\n' Disk "$(bar "${disk:-0}")"
  echo
  note "CPU: $(nproc) core   Load avg: $load"
  note "Uptime: $(uptime -p 2>/dev/null)"
  note "Kernel: $(uname -r)"
}
live_dashboard() {
  [ -t 0 ] || { stats; return; }
  while :; do
    header "Live Dashboard"; stats; echo; note "Press any key to go back"
    read -rsn1 -t 2 && return
  done
}

# -------------------------------- security ----------------------------------
ssh_ports() {
  { "$(command -v sshd || echo /usr/sbin/sshd)" -T 2>/dev/null | awk '$1=="port"{print $2}'
    [ -n "${SSH_CONNECTION:-}" ] && awk '{print $4}' <<<"$SSH_CONNECTION"; } | sort -un
}
sshd_val() { sshd -T 2>/dev/null | awk -v k="$1" '$1==k{print $2; exit}'; }
audit() {
  header "Security Audit (read-only)"
  local score=100 v
  check() { if [ "$1" = 0 ]; then good "$2"; else warn "$3"; score=$((score-$4)); fi; }
  if have sshd && [ "${EUID:-1}" -eq 0 ]; then
    v=$(sshd_val passwordauthentication); [ "$v" = no ]; check $? "SSH password login is off" "SSH password login is on" 15
    v=$(sshd_val permitrootlogin); [ "$v" != yes ]; check $? "Root password login is limited" "Root can log in with a password" 20
  else note "Root is needed to check SSH"; fi
  { have ufw && grep -q 'Status: active' <<<"$(ufw status 2>/dev/null)"; } || { have firewall-cmd && firewall-cmd --state >/dev/null 2>&1; }
  check $? "Firewall is on" "Firewall is off" 20
  have fail2ban-client && systemctl is-active --quiet fail2ban 2>/dev/null; check $? "Fail2ban is running" "Fail2ban is not running" 10
  if [ -S /var/run/docker.sock ]; then
    v=$(stat -c %a /var/run/docker.sock); (( (8#$v & 2) == 0 )); check $? "docker.sock is protected" "docker.sock is world-writable ($v)!" 25
  fi
  [ -f /etc/apt/apt.conf.d/20auto-upgrades ]; check $? "Auto security updates are set" "Auto security updates are not set" 10
  echo; say "${B}Security score: $score/100${N}"
  echo; note "Ports open to the outside:"
  have ss && ss -tulnH 2>/dev/null | awk '$5 !~ /^(127\.|\[::1\])/{print "    "$1"  "$5}' | sort -u | head -25
  pause
}
ufw_setup() {
  need_root && ensure ufw || return
  local p ports; ports=$(ssh_ports); ports=${ports:-22}
  say "SSH port: $(echo $ports)  (these are allowed first)"
  [ "$DRY_RUN" = 1 ] || yes_no "Enable UFW?" || return 0
  for p in $ports; do run ufw allow "$p/tcp" || return; done
  run ufw allow 80/tcp; run ufw allow 443/tcp
  run ufw --force enable
  warn "Ports published by Docker bypass UFW."; pause
}
f2b_setup() {
  need_root && ensure fail2ban-client fail2ban || return
  local p backend=auto; p=$(ssh_ports | paste -sd, -); p=${p:-ssh}
  if [ -d /run/systemd/system ]; then backend=systemd; pkg python3-systemd || return; fi
  if [ "$DRY_RUN" = 1 ]; then note "(dry-run) would write the jail and start fail2ban (port $p)"; pause; return; fi
  printf '[sshd]\nenabled = true\nport = %s\nbackend = %s\nmaxretry = 5\nfindtime = 10m\nbantime = 1h\n' "$p" "$backend" >/etc/fail2ban/jail.d/tr1qz.local
  if ! fail2ban-client -t >/dev/null 2>&1; then
    : >/etc/fail2ban/jail.d/tr1qz.local   # do not leave a config that stops fail2ban from starting
    err "Fail2ban config test failed, change reverted"; pause; return
  fi
  svc_up fail2ban
  if [ "$backend" = systemd ]; then run systemctl restart fail2ban; else run service fail2ban restart; fi
  sleep 2
  if fail2ban-client ping >/dev/null 2>&1; then good "Fail2ban is running (port $p)"
  else err "Fail2ban did not start. Log:  /var/log/fail2ban.log"; fi
  pause
}
ssh_harden() {
  need_root || return
  local keys=/root/.ssh/authorized_keys conf=/etc/ssh/sshd_config.d/00-tr1qz.conf
  if ! grep -qE '^(ssh|ecdsa|sk)-' "$keys" 2>/dev/null; then
    err "root has no SSH key. Add one first or you will be locked out."; pause; return
  fi
  warn "Password login will be disabled. Keep this session open and test key login in another window."
  [ "$DRY_RUN" = 1 ] && { note "(dry-run) would write $conf"; return; }
  yes_no "Continue?" || return 0
  grep -qE '^\s*Include\s+/etc/ssh/sshd_config\.d/' /etc/ssh/sshd_config || { err "This sshd_config does not read drop-in files, nothing changed"; pause; return; }
  printf 'PasswordAuthentication no\nKbdInteractiveAuthentication no\nPermitRootLogin prohibit-password\nMaxAuthTries 4\n' >"$conf"
  if sshd -t; then
    run systemctl reload ssh 2>/dev/null || run systemctl reload sshd
    good "Hardening enabled. To undo:  rm $conf && systemctl reload ssh"
  else rm -f "$conf"; err "Config test failed, change reverted"; fi
  pause
}
auto_updates() { need_root && pkg unattended-upgrades && { [ "$DRY_RUN" = 1 ] || printf 'APT::Periodic::Update-Package-Lists "1";\nAPT::Periodic::Unattended-Upgrade "1";\n' >/etc/apt/apt.conf.d/20auto-upgrades; good "Auto security updates enabled"; }; pause; }
m_security() {
  menu "Security Center" "Security Audit::audit" "Firewall (lock-out safe)::ufw_setup" \
    "Fail2ban::f2b_setup" "SSH Hardening (key only)::ssh_harden" "Auto Security Updates::auto_updates"
}

# --------------------------------- tools ------------------------------------
t_docker() {
  need_root || return
  if have docker; then good "$(docker --version)"; else remote sh https://get.docker.com; fi
  if ! have docker && [ "$DRY_RUN" != 1 ]; then
    warn "The official script did not install Docker."
    yes_no "Install docker.io from the OS repo?" && pkg docker.io
    have docker || { err "Docker was not installed"; pause; return; }
    good "$(docker --version)"
  fi
  svc_up docker; pause
}
t_docker_mgr() {
  have docker || { warn "Docker is not installed"; pause; return; }
  local c n
  while :; do
    header "Docker Manager"
    docker ps -a --format 'table {{.Names}}\t{{.Status}}\t{{.Image}}' 2>/dev/null | head -30
    echo; item 1 "Logs"; item 2 "Restart"; item 3 "Stop"; item 4 "Start"; item 5 "Stats"; item 6 "Remove unused images"; item 0 "Back"; echo
    ask "Select:" c
    case $c in
      1|2|3|4) ask "Container name:" n; [ -n "$n" ] || continue
         case $c in 1) run docker logs --tail 80 "$n" ;; 2) run docker restart "$n" ;; 3) run docker stop "$n" ;; 4) run docker start "$n" ;; esac; pause ;;
      5) run docker stats --no-stream; pause ;;
      6) run docker image prune; pause ;;
      0|'') return ;;
    esac
  done
}
t_services() {
  local n a
  run systemctl --failed --no-pager
  ask "Service name (Enter to go back):" n; [ -n "$n" ] || return 0
  ask "[s]tatus [r]estart [l]ogs [x] stop:" a
  case $a in s) run systemctl status "$n" --no-pager ;; r) need_root && run systemctl restart "$n" ;; l) run journalctl -u "$n" -n 80 --no-pager ;; x) need_root && yes_no "Stop $n?" && run systemctl stop "$n" ;; esac
  pause
}
t_swap() {
  need_root || return
  if [ -n "$(swapon --show 2>/dev/null)" ]; then swapon --show; pause; return; fi
  [ -e /swapfile ] && { err "/swapfile already exists, leaving it alone"; pause; return; }
  local s; ask "Swap size GB [2]:" s; s=${s:-2}
  [[ $s =~ ^[1-9][0-9]?$ ]] || { err "Enter a number from 1 to 99 GB"; pause; return; }
  if ! { run fallocate -l "${s}G" /swapfile && run chmod 600 /swapfile && run mkswap /swapfile && run swapon /swapfile; }; then
    rm -f /swapfile   # we created it above; leaving it would block the next try
    err "Swap was not enabled (container/OpenVZ VPS cannot add swap)"; pause; return
  fi
  [ "$DRY_RUN" = 1 ] || grep -q '^/swapfile ' /etc/fstab || echo '/swapfile none swap sw 0 0' >>/etc/fstab
  good "${s}G swap enabled"; pause
}
t_bbr() {
  need_root || return
  have modprobe && run modprobe tcp_bbr 2>/dev/null
  [ "$DRY_RUN" = 1 ] || printf 'net.core.default_qdisc=fq\nnet.ipv4.tcp_congestion_control=bbr\n' >/etc/sysctl.d/99-tr1qz-bbr.conf
  run sysctl --system >/dev/null 2>&1
  local cc; cc=$(sysctl -n net.ipv4.tcp_congestion_control 2>/dev/null)
  if [ "$cc" = bbr ] || [ "$DRY_RUN" = 1 ]; then good "BBR enabled"; else warn "BBR not enabled (current: ${cc:-unknown}). This kernel does not support it."; fi
  pause
}
t_clean() {
  need_root || return
  say "Removes package cache, old packages and journal entries older than 7 days."
  [ "$DRY_RUN" = 1 ] || yes_no "Run it?" || return 0
  if have apt-get; then run apt-get autoremove -y; run apt-get clean; elif have dnf; then run dnf autoremove -y; run dnf clean all; fi
  run journalctl --vacuum-time=7d; df -h /; pause
}
t_update() {
  need_root || return
  [ "$DRY_RUN" = 1 ] || yes_no "Upgrade all packages?" || return 0
  if have apt-get; then run apt-get update && run apt-get upgrade -y; else run dnf upgrade -y; fi
  [ -f /var/run/reboot-required ] && warn "A reboot is needed"; pause
}
t_speed()   { ensure speedtest-cli && { run speedtest-cli --secure || err "Could not reach a speedtest server"; }; pause; }
t_monitor() {
  local m
  for m in btop htop; do have "$m" && { "$m"; return 0; }; done
  need_root || return
  pkg btop || pkg htop
  [ "$DRY_RUN" = 1 ] && return 0
  for m in btop htop; do have "$m" && { "$m"; return 0; }; done
  err "Could not install btop/htop"; return 1
}
t_dns() {
  local d; ask "Domain:" d; [[ $d =~ ^[A-Za-z0-9.-]+$ ]] || return 0
  local me; me=$(curl -4 -fsS -m 8 https://api.ipify.org 2>/dev/null) || me=$(ip4)
  say "This server: ${me:-unknown}"
  say "$d → $(getent ahostsv4 "$d" | awk '{print $1}' | sort -u | paste -sd' ' -)"; pause
}
t_certbot() {
  need_root && ensure certbot || return
  [ "$DRY_RUN" = 1 ] || certbot --version >/dev/null 2>&1 || { err "certbot does not run (broken Python packages):  certbot --version"; pause; return; }
  local d; ask "Domain (press Enter to only install):" d
  [[ $d =~ ^[A-Za-z0-9.-]+$ ]] || { pause; return; }
  if have nginx && pgrep -x nginx >/dev/null 2>&1; then
    pkg python3-certbot-nginx && run certbot --nginx -d "$d"
  elif port_busy 80; then
    err "Port 80 is used by another service, stop it first"
  else
    run certbot certonly --standalone -d "$d"
  fi
  pause
}
t_node() {
  need_root || return
  remote bash https://deb.nodesource.com/setup_lts.x && pkg nodejs
  [ "$DRY_RUN" = 1 ] && { pause; return; }
  if ! have node; then
    warn "Node.js did not install from NodeSource."
    yes_no "Install nodejs + npm from the OS repo? (may be an older version)" && pkg nodejs npm
  fi
  if have node; then good "Node.js $(node --version)"; else err "Node.js was not installed"; fi
  pause
}
t_tailscale() {
  need_root || return
  have tailscale || remote sh https://tailscale.com/install.sh || { pause; return; }
  run systemctl enable --now tailscaled
  yes_no "Start the node (tailscale up --ssh)?" && run tailscale up --ssh
  pause
}
CF_ENV=${CF_ENV:-$ETC_DIR/tunnel.env}
CF_UNIT=${CF_UNIT:-/etc/systemd/system/tr1qz-tunnel.service}
cf_install() {
  need_root || return
  if have cloudflared; then good "$(cloudflared --version)"; return 0; fi
  local a f url
  case $(uname -m) in
    x86_64|amd64) a=amd64 ;; aarch64|arm64) a=arm64 ;; armv7l|armv6l) a=arm ;;
    *) err "Unsupported CPU: $(uname -m)"; return 1 ;;
  esac
  url=https://github.com/cloudflare/cloudflared/releases/latest/download/cloudflared-linux-$a
  note "Source : $url"
  [ "$DRY_RUN" = 1 ] && { note "(dry-run) would install /usr/local/bin/cloudflared"; return 0; }
  ensure curl || return 1
  f=$(mktemp /tmp/tr1qz.XXXXXX) || return 1
  if curl -fsSL --proto '=https' --tlsv1.2 "$url" -o "$f" && chmod 755 "$f" && "$f" --version >/dev/null 2>&1; then
    install -m 755 "$f" /usr/local/bin/cloudflared; rm -f "$f"; good "$(cloudflared --version)"
  else rm -f "$f"; err "cloudflared download/verify failed"; return 1; fi
}
cf_token() {
  need_root || return
  [ "$DRY_RUN" = 1 ] || [ -d /run/systemd/system ] || { err "A 24/7 tunnel needs systemd"; return 1; }
  cf_install || return
  note "Paste the token or full command from Cloudflare Zero Trust → Networks → Tunnels → your tunnel."
  local raw tok
  printf '  %s❯%s Token (hidden while typing): ' "$C4" "$N"; read -rs raw || raw=''; echo
  tok=$(grep -oE 'eyJ[A-Za-z0-9+/_=-]{20,}' <<<"$raw" | tail -n 1)
  [ -n "$tok" ] || { err "No valid token found"; return 1; }
  [ "$DRY_RUN" = 1 ] && { note "(dry-run) would start the tr1qz-tunnel service"; pause; return; }
  mkdir -p "$(dirname "$CF_ENV")"
  ( umask 077; printf 'TUNNEL_TOKEN=%s\n' "$tok" >"$CF_ENV" ); chmod 600 "$CF_ENV"
  printf '[Unit]\nDescription=TR1QZ Cloudflare Tunnel\nAfter=network-online.target\nWants=network-online.target\n\n[Service]\nEnvironmentFile=%s\nExecStart=%s --no-autoupdate tunnel run\nRestart=always\nRestartSec=5\n\n[Install]\nWantedBy=multi-user.target\n' \
    "$CF_ENV" "$(command -v cloudflared)" >"$CF_UNIT"
  run systemctl daemon-reload && run systemctl enable tr1qz-tunnel && run systemctl restart tr1qz-tunnel || { err "Service did not start"; return 1; }
  sleep 6
  if grep -q 'Registered tunnel connection' <<<"$(journalctl -u tr1qz-tunnel -n 40 --no-pager 2>/dev/null)"; then
    good "Tunnel connected. Add the public hostname in the Cloudflare dashboard."
  else warn "Connection not confirmed yet. Check the logs (a wrong token is reported there)."; fi
  pause
}
cf_has()     { [ -f "$CF_UNIT" ] || [ "$DRY_RUN" = 1 ] || { err "Tunnel is not set up yet"; return 1; }; }
cf_status()  { cf_has || return; run systemctl status tr1qz-tunnel --no-pager; pause; }
cf_logs()    { cf_has || return; run journalctl -u tr1qz-tunnel -n 60 --no-pager; pause; }
cf_restart() { cf_has && need_root || return; run systemctl restart tr1qz-tunnel && good "Restarted"; pause; }
cf_remove() {
  cf_has && need_root || return
  yes_no "Stop the tunnel and delete the token?" || return 0
  run systemctl disable --now tr1qz-tunnel
  run rm -f "$CF_UNIT" "$CF_ENV" && run systemctl daemon-reload && good "Removed"; pause
}
cf_setup() { cf_install && { note "Next step: start it with your token"; pause; }; }
t_cloudflared() {
  menu "Cloudflare Tunnel" "Install cloudflared::cf_setup" "Start with token (24/7)::cf_token" "Status::cf_status" \
    "Logs::cf_logs" "Restart::cf_restart" "Stop and remove::cf_remove"
}
t_sshx() {
  need_root || return
  warn "Anyone with the sshx link gets your root terminal. Do not share it."
  yes_no "Start it?" || return 0
  have sshx || remote sh https://sshx.io/get || { pause; return; }
  note "Press Ctrl+C to stop"; run sshx; pause
}
m_tools() {
  menu "Server Management" \
    "#Docker and Services" "Docker Install::t_docker" "Docker Manager::t_docker_mgr" "Service Manager::t_services" \
    "#Maintenance" "System Update::t_update" "Safe Cleanup::t_clean" "Fix Broken APT::x_fix" "Cron Jobs::x_cron" \
    "#Performance" "System Monitor::t_monitor" "Swap Manager::t_swap" "BBR Network Boost::t_bbr" "Speedtest::t_speed" "Disk Benchmark::x_disk" \
    "#Information" "System Info::x_info" "Open Ports::x_ports" "Find Large Folders::x_big" "IP Address::x_ip" "DNS Checker::t_dns" \
    "#Settings and Users" "Timezone::x_zone" "Hostname::x_host" "Add Sudo User::x_user" "Add SSH Key::x_key" "SSL Certificate::t_certbot" \
    "Node.js LTS::t_node" "Password Generator::x_pass" "Saved Login Details::x_cred"
}

# --------------------------------- backup -----------------------------------
# AES-256 (gpg) encrypted archives. Uploads only to a remote the user configured.
bk_pass="$ETC_DIR/backup.pass"
bk_setup() {
  need_root && ensure gpg gnupg || return 1
  [ "$DRY_RUN" = 1 ] && return 0
  mkdir -p "$ETC_DIR" "$BK_DIR" && chmod 700 "$ETC_DIR" "$BK_DIR"
  [ -s "$bk_pass" ] && return 0
  local a b
  printf '  Backup password (restore is impossible if forgotten): '; read -rs a; echo
  printf '  Type it again: '; read -rs b; echo
  [ "$a" = "$b" ] && [ ${#a} -ge 10 ] || { err "Passwords differ or are shorter than 10 characters"; return 1; }
  ( umask 077; printf '%s\n' "$a" >"$bk_pass" )
}
notify() {
  [ -s "$ETC_DIR/webhook" ] || return 0
  local m=${1//\\/}; m=${m//\"/}
  curl -fsS -m 15 -H 'Content-Type: application/json' -d "{\"content\":\"TR1QZ • $(hostname): $m\"}" "$(cat "$ETC_DIR/webhook")" >/dev/null 2>&1 || warn "Discord notification failed"
}
bk_create() {
  bk_setup || return 1
  local paths=() p out rc list="$ETC_DIR/paths" tag=${BK_TAG:-server}
  if [ $# -gt 0 ]; then paths=("$@"); elif [ -s "$list" ]; then mapfile -t paths <"$list"; else paths=(/etc /home /root /var/www /opt /srv); fi
  local rel=()
  for p in "${paths[@]}"; do [ -e "$p" ] && rel+=("${p#/}"); done
  [ ${#rel[@]} -gt 0 ] || { err "Nothing to back up"; return 1; }
  out="$BK_DIR/$(hostname)-$tag-$(date +%Y%m%d-%H%M%S).tar.gz.gpg"
  say "Backup: ${rel[*]}"
  [ "$DRY_RUN" = 1 ] && { note "(dry-run) → $out"; return 0; }
  ( umask 077
    tar -C / --exclude="${BK_DIR#/}/*.gpg" --exclude="${ETC_DIR#/}/backup.pass" -czf - -- "${rel[@]}" |
      gpg --batch --yes --pinentry-mode loopback --passphrase-file "$bk_pass" --cipher-algo AES256 -c -o "$out"
    st=("${PIPESTATUS[@]}"); [ "${st[0]}" -le 1 ] && [ "${st[1]}" -eq 0 ] )
  rc=$?
  if [ $rc -ne 0 ]; then rm -f "$out"; err "Backup failed"; notify "backup FAILED"; return 1; fi
  good "$out  ($(du -h "$out" | cut -f1))"
  if [ -s "$ETC_DIR/remote" ] && have rclone; then
    if run rclone copy "$out" "$(cat "$ETC_DIR/remote")"; then good "Uploaded to cloud"; else err "Upload failed"; notify "upload FAILED"; return 1; fi
  fi
  # keep the newest 7 local archives
  find "$BK_DIR" -maxdepth 1 -name "*-$tag-*.tar.gz.gpg" -printf '%T@ %p\n' | sort -rn | tail -n +8 | cut -d' ' -f2- | xargs -r -d '\n' rm -f
  notify "backup OK: $(basename "$out")"
}
bk_restore() {
  bk_setup || return
  local files=() i c f dest tmp
  mapfile -t files < <(find "$BK_DIR" -maxdepth 1 -name '*.gpg' 2>/dev/null | sort -r)
  for i in "${!files[@]}"; do item $((i+1)) "$(basename "${files[i]}")"; done
  note "For a backup from another server, type the full file path"
  ask "Number or path:" c; [ -n "$c" ] || return 0
  if [[ $c =~ ^[0-9]{1,3}$ ]] && ((10#$c>=1 && 10#$c<=${#files[@]})); then f=${files[10#$c-1]}; else f=$c; fi
  [ -f "$f" ] || { err "File not found"; pause; return; }
  dest="/root/tr1qz-restore/$(date +%Y%m%d-%H%M%S)"
  [ "$DRY_RUN" = 1 ] && { note "(dry-run) $f → $dest"; pause; return; }
  tmp=$(mktemp "$BK_DIR/.dec.XXXXXX") || return
  if ! gpg --batch --yes --pinentry-mode loopback --passphrase-file "$bk_pass" -o "$tmp" -d "$f"; then
    rm -f "$tmp"; err "Decrypt failed (if the password differs: gpg -d FILE > backup.tar.gz)"; pause; return
  fi
  mkdir -p "$dest" && chmod 700 "$dest"
  if tar -C "$dest" -xzpf "$tmp"; then
    good "Unpacked into a safe folder: $dest"
    note "Check the files and copy what you need yourself."
  else err "Extraction failed"; fi
  rm -f "$tmp"; pause
}
bk_schedule() {
  bk_setup || return
  [ -x "$BIN" ] || { warn "Install the command first: sudo bash tr1qz.sh --install"; pause; return; }
  local t; ask "What time each day? (HH:MM) [03:00]:" t; t=${t:-03:00}
  [[ $t =~ ^([01][0-9]|2[0-3]):[0-5][0-9]$ ]] || { err "Invalid time"; pause; return; }
  [ "$DRY_RUN" = 1 ] && { note "(dry-run) timer $t"; return; }
  printf '[Unit]\nDescription=TR1QZ backup\n\n[Service]\nType=oneshot\nEnvironment=HOME=/root\nExecStart=%s backup\n' "$BIN" >/etc/systemd/system/tr1qz-backup.service
  printf '[Unit]\nDescription=TR1QZ daily backup\n\n[Timer]\nOnCalendar=*-*-* %s:00\nPersistent=true\n\n[Install]\nWantedBy=timers.target\n' "$t" >/etc/systemd/system/tr1qz-backup.timer
  run systemctl daemon-reload && run systemctl enable --now tr1qz-backup.timer && good "Backup will run daily at $t"
  pause
}
bk_cloud() {
  need_root || return
  ensure rclone || { pause; return; }
  say "Run rclone config to add Google Drive, Dropbox, S3 and so on."
  yes_no "Run it now?" && run rclone config
  local r; ask "Remote path (e.g. gdrive:vps-backup, empty to disable):" r
  [ "$DRY_RUN" = 1 ] && return
  mkdir -p "$ETC_DIR"; chmod 700 "$ETC_DIR"; printf '%s' "$r" >"$ETC_DIR/remote"; good "Saved"; pause
}
bk_webhook() {
  need_root || return
  local w; ask "Discord webhook URL (empty to disable):" w
  [ -z "$w" ] || [[ $w =~ ^https://(discord|discordapp)\.com/api/webhooks/ ]] || { err "This is not a Discord webhook"; pause; return; }
  [ "$DRY_RUN" = 1 ] && return
  mkdir -p "$ETC_DIR"; chmod 700 "$ETC_DIR"; ( umask 077; printf '%s' "$w" >"$ETC_DIR/webhook" )
  [ -n "$w" ] && notify "notification connected"; good "Saved"; pause
}
bk_now() { bk_create; pause; }
m_backup() {
  menu "Backup Vault (encrypted)" "Backup Now::bk_now" "Restore::bk_restore" "Daily Auto Backup::bk_schedule" \
    "Cloud Upload (rclone)::bk_cloud" "Discord Notification::bk_webhook"
}

# -------------------------- PHP (Laravel) panels -----------------------------
STATE_DIR=/var/lib/tr1qz
# id -> url | directory | php | web port | admin command
lv_meta() {
  case $1 in
    paymenter) echo "https://github.com/Paymenter/Paymenter/releases/latest/download/paymenter.tar.gz|/var/www/paymenter|8.3|8085|app:user:create" ;;
    pelican)   echo "https://github.com/pelican-dev/panel/releases/latest/download/panel.tar.gz|/var/www/pelican|8.4|8087|" ;;
    jexactyl)  echo "https://github.com/jexactyl/jexactyl/releases/latest/download/panel.tar.gz|/var/www/jexactyl|8.4|8082|p:user:make" ;;
    reviactyl) echo "https://github.com/reviactyl/panel/releases/latest/download/panel.tar.gz|/var/www/reviactyl|8.3|8084|p:user:make" ;;
    ctrlpanel) echo "git:https://github.com/Ctrlpanel-gg/panel.git|/var/www/ctrlpanel|8.3|8086|" ;;
    *) return 1 ;;
  esac
}
rand_pw() { tr -dc 'A-Za-z0-9' </dev/urandom | head -c 28; }
port_busy() { [ -n "$(ss -Hltn "sport = :$1" 2>/dev/null)" ]; }
svc_up() { if [ -d /run/systemd/system ]; then run systemctl enable --now "$@"; else local s; for s in "$@"; do run service "$s" start; done; fi; }
env_set() {   # env_set file KEY value
  if grep -qE "^$2=" "$1"; then sed -i "s|^$2=.*|$2=$3|" "$1"; else printf '%s=%s\n' "$2" "$3" >>"$1"; fi
}
php_stack() {   # php_stack <version>
  local v=$1
  have apt-get || { err "This installer only works on Debian/Ubuntu"; return 1; }
  run apt-get update -qq || return 1
  if ! apt-cache show "php$v-fpm" >/dev/null 2>&1; then
    warn "PHP $v needs an extra repository (ondrej/sury)"
    if grep -q '^ID=ubuntu' /etc/os-release; then
      pkg software-properties-common && run add-apt-repository -y ppa:ondrej/php || return 1
    else
      pkg curl ca-certificates lsb-release || return 1
      run curl -fsSLo /tmp/sury.deb https://packages.sury.org/debsuryorg-archive-keyring.deb && run dpkg -i /tmp/sury.deb || return 1
      echo "deb [signed-by=/usr/share/keyrings/debsuryorg-archive-keyring.gpg] https://packages.sury.org/php/ $(lsb_release -sc) main" >/etc/apt/sources.list.d/php-sury.list
    fi
  fi
  pkg "php$v-cli" "php$v-fpm" "php$v-gd" "php$v-mysql" "php$v-mbstring" "php$v-bcmath" "php$v-xml" "php$v-curl" \
      "php$v-zip" "php$v-intl" "php$v-sqlite3" "php$v-redis" mariadb-server nginx redis-server composer cron tar unzip git curl
}
make_db() {   # make_db <name> -> sets DB_PASS
  DB_PASS=$(rand_pw)
  mariadb <<SQL
CREATE DATABASE IF NOT EXISTS \`$1\` CHARACTER SET utf8mb4;
CREATE USER IF NOT EXISTS '$1'@'127.0.0.1' IDENTIFIED BY '$DB_PASS';
ALTER USER '$1'@'127.0.0.1' IDENTIFIED BY '$DB_PASS';
GRANT ALL PRIVILEGES ON \`$1\`.* TO '$1'@'127.0.0.1';
FLUSH PRIVILEGES;
SQL
}
vhost() {   # vhost <id> <docroot> <port> <phpver>
  cat >"/etc/nginx/sites-available/tr1qz-$1.conf" <<NGINX
server {
    listen $3;
    server_name _;
    root $2;
    index index.php;
    client_max_body_size 100m;
    location / { try_files \$uri \$uri/ /index.php?\$query_string; }
    location ~ \.php\$ {
        include snippets/fastcgi-php.conf;
        fastcgi_pass unix:/run/php/php$4-fpm.sock;
    }
    location ~ /\.(?!well-known) { deny all; }
}
NGINX
  ln -sfn "/etc/nginx/sites-available/tr1qz-$1.conf" "/etc/nginx/sites-enabled/tr1qz-$1.conf"
  run nginx -t && { run systemctl reload nginx 2>/dev/null || run service nginx restart; }
}
art() { local d=$1 v=$2; shift 2; ( cd "$d" && "php$v" artisan "$@" ); }

laravel_panel() {
  local id=$1 url dir v port admin
  IFS='|' read -r url dir v port admin <<<"$(lv_meta "$id")"
  say "${B}$id${N}: PHP $v, MariaDB, Redis, Nginx, port $port, folder $dir"
  if [ "$DRY_RUN" = 1 ]; then note "(dry-run) nothing was changed  ($url)"; return 0; fi
  need_root || return 1
  local part="$STATE_DIR/$id.partial"
  if [ -e "$part" ]; then warn "Resuming the earlier unfinished install"
  elif [ -e "$dir" ] && [ -n "$(ls -A "$dir" 2>/dev/null)" ]; then err "$dir already exists, leaving it alone."; return 1
  elif port_busy "$port"; then err "Port $port is busy"; return 1; fi
  [ "$AUTO" = 1 ] || yes_no "Start the install?" || return 1
  php_stack "$v" || return 1
  svc_up mariadb redis-server "php$v-fpm" nginx cron || return 1
  run mkdir -p "$dir" "$STATE_DIR" && : >"$part" || return 1
  if [ -e "$dir/artisan" ]; then :
  elif [[ $url == git:* ]]; then
    run git clone --depth 1 "${url#git:}" "$dir" || return 1
  else
    local tmp; tmp=$(mktemp) || return 1
    run curl -fsSL --proto '=https' "$url" -o "$tmp" && run tar -xzf "$tmp" -C "$dir" || { rm -f "$tmp"; return 1; }
    rm -f "$tmp"
  fi
  local envf="$dir/.env"
  [ -f "$envf" ] || cp "$dir/.env.example" "$envf" || return 1
  chmod 640 "$envf"
  if [ ! -f "$dir/vendor/autoload.php" ]; then
    ( cd "$dir" && run env COMPOSER_ALLOW_SUPERUSER=1 "php$v" "$(command -v composer)" install --no-dev --optimize-autoloader --no-interaction ) || { err "composer failed"; return 1; }
  fi
  make_db "tr1qz_$id" || { err "Database was not created"; return 1; }
  env_set "$envf" APP_ENV production; env_set "$envf" APP_DEBUG false
  env_set "$envf" APP_URL "http://$(ip4):$port"
  if [ "$id" != pelican ]; then   # Pelican's web installer writes these itself
    env_set "$envf" DB_CONNECTION "$([ "$id" = paymenter ] && echo mariadb || echo mysql)"
    env_set "$envf" DB_HOST 127.0.0.1; env_set "$envf" DB_PORT 3306
    env_set "$envf" DB_DATABASE "tr1qz_$id"; env_set "$envf" DB_USERNAME "tr1qz_$id"; env_set "$envf" DB_PASSWORD "$DB_PASS"
  fi
  grep -qE '^APP_KEY=.+' "$envf" || art "$dir" "$v" key:generate --force || return 1
  case $id in
    pelican|ctrlpanel) ;;
    *) art "$dir" "$v" migrate --seed --force || { err "Migration failed"; return 1; } ;;
  esac
  art "$dir" "$v" storage:link >/dev/null 2>&1
  chown -R www-data:www-data "$dir"
  vhost "$id" "$dir/public" "$port" "$v" || return 1
  echo "* * * * * www-data php$v $dir/artisan schedule:run >/dev/null 2>&1" >"/etc/cron.d/tr1qz-$id"
  cat >"/etc/systemd/system/tr1qz-q-$id.service" <<UNIT
[Unit]
Description=TR1QZ queue worker ($id)
After=redis-server.service mariadb.service

[Service]
User=www-data
Restart=always
RestartSec=5
ExecStart=/usr/bin/php$v $dir/artisan queue:work --queue=high,standard,default,low --sleep=3 --tries=3

[Install]
WantedBy=multi-user.target
UNIT
  if [ -d /run/systemd/system ]; then run systemctl daemon-reload; run systemctl enable --now "tr1qz-q-$id"
  else warn "No systemd, so the queue worker was not started"; fi
  ( umask 077; printf 'db=tr1qz_%s\nuser=tr1qz_%s\npassword=%s\n' "$id" "$id" "$DB_PASS" >"$STATE_DIR/$id.db" )
  rm -f "$part"
  good "Install finished:  http://$(ip4):$port"
  note "Database details: $STATE_DIR/$id.db"
  warn "Save the APP_KEY from $dir/.env somewhere safe"
  case $id in
    pelican)   note "Open http://$(ip4):$port/installer in a browser to finish" ;;
    ctrlpanel) note "Open http://$(ip4):$port/installer in a browser to finish" ;;
    *) [ -t 0 ] && yes_no "Create the admin account now?" && { [ "$id" = paymenter ] && art "$dir" "$v" app:init; art "$dir" "$v" "$admin"; } ;;
  esac
  return 0
}

i_paymenter() { laravel_panel paymenter; }
i_pelican()   { laravel_panel pelican; }
i_jexactyl()  { laravel_panel jexactyl; }
i_reviactyl() { laravel_panel reviactyl; }
i_ctrlpanel() { laravel_panel ctrlpanel; }

i_convoy() {
  local d=/var/www/convoy
  say "Convoy v4: Docker, folder $d (do not install directly on a Proxmox host)"
  [ "$DRY_RUN" = 1 ] && return 0
  need_root && need_docker || return 1
  [ -e "$d/artisan" ] && { err "$d already exists"; return 1; }
  run mkdir -p "$d" && ( cd "$d" &&
    run curl -fsSLo panel.tar.gz https://github.com/convoypanel/panel/releases/latest/download/panel.tar.gz &&
    run tar -xzf panel.tar.gz && run chmod -R o+w storage bootstrap/cache &&
    cp .env.example .env && chmod 600 .env &&
    env_set .env APP_URL "http://$(ip4)" && env_set .env APP_ENV production && env_set .env APP_DEBUG false &&
    env_set .env DB_DATABASE convoy && env_set .env DB_USERNAME convoy && env_set .env DB_PASSWORD "$(rand_pw)" && env_set .env REDIS_PASSWORD "$(rand_pw)" &&
    run docker compose up -d --build &&
    run docker compose exec -T workspace composer install --no-dev --optimize-autoloader &&
    run docker compose exec -T workspace php artisan key:generate --force &&
    run docker compose exec -T workspace php artisan migrate --force &&
    run docker compose exec -T workspace php artisan optimize && run docker compose restart ) || return 1
  note "To create an admin:  cd $d && docker compose exec workspace php artisan c:user:make"
}
i_ogp() {
  say "OpenGamePanel official easy installer (.deb)"
  [ "$DRY_RUN" = 1 ] && return 0
  need_root && have apt-get && ensure curl || return 1
  local f=/tmp/ogp-panel-latest.deb
  run curl -fsSLo "$f" https://github.com/OpenGamePanel/Easy-Installers/raw/master/Linux/Debian-Ubuntu/ogp-panel-latest.deb || return 1
  yes_no "Install it?" && run apt-get install -y "$f"
}
i_multicraft() {
  say "Multicraft (needs a license key, and Apache/PHP first)"
  [ "$DRY_RUN" = 1 ] && return 0
  need_root && ensure curl || return 1
  local d; d=$(mktemp -d /opt/multicraft-setup.XXXXXX) || return 1
  run curl -fsSL --proto '=https' -o "$d/mc.tar.gz" https://www.multicraft.org/download/linux64 && run tar -xzf "$d/mc.tar.gz" -C "$d" || return 1
  yes_no "Run setup.sh?" && ( cd "$d/multicraft" && ./setup.sh )
}
i_whmcs() {
  say "WHMCS is paid software: you need the zip downloaded from your account."
  [ "$DRY_RUN" = 1 ] && return 0
  need_root || return 1
  local z d=/var/www/whmcs; ask "Path to the WHMCS zip:" z
  [ -f "$z" ] || { err "File not found"; return 1; }
  [ -e "$d" ] && { err "$d already exists"; return 1; }
  port_busy 8088 && { err "Port 8088 is busy"; return 1; }
  php_stack 8.3 && svc_up mariadb php8.3-fpm nginx || return 1
  run mkdir -p "$d" "$STATE_DIR" && run unzip -q "$z" -d "$d" || return 1
  make_db tr1qz_whmcs || return 1
  ( umask 077; printf 'db=tr1qz_whmcs\nuser=tr1qz_whmcs\npassword=%s\n' "$DB_PASS" >"$STATE_DIR/whmcs.db" )
  local root=$d; [ -d "$d/whmcs" ] && root=$d/whmcs
  chown -R www-data:www-data "$d"; vhost whmcs "$root" 8088 8.3
  warn "Install ionCube Loader yourself, then open http://$(ip4):8088/install"
  note "Database details: $STATE_DIR/whmcs.db"
}

# ----------------------------- per-panel toolkit -----------------------------
method_of() { local r; r=$(panel_row "$1") && IFS='|' read -r _ _ _ r _ <<<"$r" && echo "$r"; }
svc_of()    { local r; r=$(panel_row "$1") && IFS='|' read -r _ _ _ _ _ _ r _ <<<"$r" && echo "$r"; }
port_of() {
  local r u d v p a
  if r=$(lv_meta "$1"); then IFS='|' read -r u d v p a <<<"$r"; echo "$p"; return; fi
  r=$(panel_row "$1") && IFS='|' read -r _ _ _ _ _ p _ <<<"$r" && echo "$p"
}
is_container() { [[ $(svc_of "$1") == d:* ]]; }
pkg_of() {
  case $1 in webmin) echo webmin ;; cockpit) echo cockpit ;; pufferpanel) echo pufferpanel ;; hestia) echo hestia ;; *) return 1 ;; esac
}
# Data that belongs to each panel.
paths_of() {
  local r u d v p a
  if r=$(lv_meta "$1"); then IFS='|' read -r u d v p a <<<"$r"; echo "$d /etc/nginx/sites-available/tr1qz-$1.conf$([ -e "$STATE_DIR/$1.db" ] && echo " $STATE_DIR/$1.db")"; return; fi
  case $1 in
    pterodactyl) echo "/var/www/pterodactyl /etc/pterodactyl /var/lib/pterodactyl/volumes" ;;
    pufferpanel) echo "/etc/pufferpanel /var/lib/pufferpanel" ;;
    crafty)      echo "/var/opt/minecraft/crafty" ;;
    mcsmanager)  echo "/opt/mcsmanager" ;;
    amp)         echo "/home/amp/.ampdata" ;;
    hestia)      echo "/usr/local/hestia/conf /usr/local/hestia/data /home" ;;
    webmin|virtualmin) echo "/etc/webmin /etc/usermin /home" ;;
    cyberpanel)  echo "/etc/cyberpanel /usr/local/lsws/conf /home" ;;
    aapanel)     echo "/www/server/panel/data /www/server/panel/vhost /www/wwwroot" ;;
    1panel)      echo "/opt/1panel" ;;
    cloudpanel)  echo "/home/clp/htdocs/app/data /home" ;;
    froxlor)     echo "/var/www/html/froxlor /var/customers" ;;
    coolify)     echo "/data/coolify" ;;
    dokploy)     echo "/etc/dokploy" ;;
    caprover)    echo "/captain" ;;
    casaos)      echo "/etc/casaos /var/lib/casaos /DATA/AppData" ;;
    dokku)       echo "/home/dokku /var/lib/dokku" ;;
    easypanel)   echo "/etc/easypanel" ;;
    runtipi)     echo "/root/runtipi /opt/runtipi" ;;
    convoy)      echo "/var/www/convoy" ;;
    whmcs)       echo "/var/www/whmcs" ;;
    cockpit)     echo "/etc/cockpit" ;;
    portainer|uptimekuma|npm|dockge|netdata|n8n|gitea|rancher|traefik) : ;;
    *) echo "/etc /var/www /home" ;;
  esac
}
tk_backup() {
  local id=$1 list=() p c="" v
  bk_setup || return 1
  for p in $(paths_of "$id"); do list+=("$p"); done
  if is_container "$id"; then
    c=$(svc_of "$id"); c=${c#d:}
    if have docker; then
      while read -r v; do [ -n "$v" ] && list+=("$v"); done < <(docker inspect -f '{{range .Mounts}}{{if eq .Type "volume"}}{{println .Source}}{{end}}{{end}}' "$c" 2>/dev/null)
    fi
  fi
  [ "$DRY_RUN" = 1 ] && { note "(dry-run) backup: ${list[*]:-nothing}"; return 0; }
  if [ -s "$STATE_DIR/$id.db" ]; then
    mkdir -p "$STATE_DIR/dumps" && chmod 700 "$STATE_DIR" "$STATE_DIR/dumps"
    ( umask 077; mariadb-dump --single-transaction "tr1qz_$id" >"$STATE_DIR/dumps/$id.sql" ) || { err "Database dump failed, backup cancelled"; return 1; }
    list+=("$STATE_DIR/dumps/$id.sql")
  elif [ "$id" = pterodactyl ] && have mariadb-dump; then
    mkdir -p "$STATE_DIR/dumps" && chmod 700 "$STATE_DIR/dumps"
    ( umask 077; mariadb-dump --single-transaction panel >"$STATE_DIR/dumps/$id.sql" ) || { err "Database dump failed, backup cancelled"; return 1; }
    list+=("$STATE_DIR/dumps/$id.sql")
  elif [[ $id == convoy || $id == pelican ]]; then
    warn "Dump this panel database separately, the archive only has files"
  fi
  [ ${#list[@]} -gt 0 ] || { err "No data found to back up"; return 1; }
  [ -n "$c" ] && have docker && run docker stop "$c"
  BK_TAG=$id bk_create "${list[@]}"; local rc=$?
  [ -n "$c" ] && have docker && run docker start "$c"
  return $rc
}
confirm_word() {   # destructive actions need the panel id typed back
  [ "$DRY_RUN" = 1 ] && return 0
  local a; ask "Type '$1' to confirm:" a; [ "$a" = "$1" ]
}
tk_update() {
  local id=$1 r u d v p a c img tmp
  need_root || return 1
  if r=$(lv_meta "$id"); then
    IFS='|' read -r u d v p a <<<"$r"
    [ "$DRY_RUN" = 1 ] && { note "(dry-run) backup → new release → composer → migrate"; return 0; }
    [ -e "$d/artisan" ] || { err "Not installed"; return 1; }
    tk_backup "$id" || { err "Will not update without a backup"; return 1; }
    art "$d" "$v" down
    if [[ $u == git:* ]]; then run git -C "$d" -c safe.directory="$d" pull --ff-only
    else tmp=$(mktemp); run curl -fsSL "$u" -o "$tmp" && run tar -xzf "$tmp" -C "$d"; fi || { rm -f "${tmp:-}"; art "$d" "$v" up; return 1; }
    rm -f "${tmp:-}"
    ( cd "$d" && COMPOSER_ALLOW_SUPERUSER=1 "php$v" "$(command -v composer)" install --no-dev --optimize-autoloader --no-interaction ) ||
      warn "composer did not finish, see the error above"
    art "$d" "$v" migrate --force && art "$d" "$v" optimize:clear
    local rc=$?
    chown -R www-data:www-data "$d"; art "$d" "$v" up
    run systemctl restart "tr1qz-q-$id" 2>/dev/null
    [ $rc -eq 0 ] && good "Update finished"; return $rc
  fi
  if is_container "$id" && [[ $(method_of "$id") == fn ]] && [ "$id" != easypanel ]; then
    c=$(svc_of "$id"); c=${c#d:}
    [ "$DRY_RUN" = 1 ] && { note "(dry-run) $c: would pull the image and recreate"; return 0; }
    img=$(docker inspect -f '{{.Config.Image}}' "$c" 2>/dev/null) || { err "Container not found"; return 1; }
    run docker pull "$img" && tk_backup "$id" || return 1
    warn "The container will be recreated, volume data is kept"
    yes_no "Continue?" || return 1
    run docker rm -f "$c" && panel_install "$id"; return
  fi
  if p=$(pkg_of "$id"); then run apt-get update && run apt-get install --only-upgrade -y "$p"; return; fi
  case $id in
    cloudpanel) run clp-update ;;
    cpanel)     run /scripts/upcp ;;
    plesk)      run plesk installer --select-release-current --upgrade-installed-components ;;
    convoy)     say "Follow the official update guide (back up first)" ;;
    *) say "$id updates from its own dashboard or installer." ;;
  esac
}
tk_ssl() {
  local id=$1 d port dom
  need_root || return 1
  dom=${2:-}; [ -n "$dom" ] || ask "Domain:" dom
  [[ $dom =~ ^[A-Za-z0-9.-]+\.[A-Za-z]{2,}$ ]] || { err "Invalid domain"; return 1; }
  if [ -e "/etc/nginx/sites-available/tr1qz-$id.conf" ]; then
    [ "$DRY_RUN" = 1 ] && { note "(dry-run) certbot --nginx -d $dom"; return 0; }
    pkg certbot python3-certbot-nginx || return 1
    local conf="/etc/nginx/sites-available/tr1qz-$id.conf"
    sed -i "s/server_name .*;/server_name $dom;/; s/listen [0-9]\+;/listen 80;/" "$conf"
    d=$(lv_meta "$id" | cut -d'|' -f2); [ -f "$d/.env" ] && env_set "$d/.env" APP_URL "http://$dom"
    nginx_apply && fw_allow 80 443 && run certbot --nginx -d "$dom" || return 1
    d=$(lv_meta "$id" | cut -d'|' -f2); [ -f "$d/.env" ] && env_set "$d/.env" APP_URL "https://$dom"
    good "https://$dom"
  else
    port=$(port_of "$id")
    ensure certbot || return 1
    run certbot certonly --standalone -d "$dom"
    note "Certificate: /etc/letsencrypt/live/$dom/  (set this path in the panel ${port:+on port $port})"
  fi
}
tk_health() {
  local id=$1 s port code
  s=$(svc_of "$id"); port=$(port_of "$id")
  case $s in
    d:*) if [ "$(docker inspect -f '{{.State.Running}}' "${s#d:}" 2>/dev/null)" = true ]; then good "Container is running"; else err "Container is not running"; fi ;;
    s:*) if systemctl is-active --quiet "${s#s:}" 2>/dev/null; then good "Service is running"; else err "Service is not running"; fi ;;
  esac
  if [ -n "$port" ]; then
    if port_busy "$port"; then good "Port $port is listening"; else err "Port $port is closed"; fi
    code=$(curl -ks -o /dev/null -m 8 -w '%{http_code}' "http://127.0.0.1:$port" 2>/dev/null)
    [ "$code" = 000 ] && code=$(curl -ks -o /dev/null -m 8 -w '%{http_code}' "https://127.0.0.1:$port" 2>/dev/null)
    if [[ $code =~ ^[234] ]]; then good "Web response: HTTP $code"; else warn "Web response: HTTP ${code:-000}"; fi
  fi
  note "Disk: $(df -h / | awk 'NR==2{print $4" free ("$5" used)"}')"
}
tk_firewall() {
  local port a; port=$(port_of "$1")
  [ -n "$port" ] || { warn "Port unknown"; return; }
  need_root && ensure ufw || return 1
  ask "Port $port: [a] open  [d] close:" a
  case $a in a) run ufw allow "$port/tcp" ;; d) run ufw delete allow "$port/tcp" ;; esac
  note "If UFW is off, enable it from Security Center"
}
tk_uninstall() {
  local id=$1 r u d v p a c
  need_root || return 1
  [ "$id" = pterodactyl ] && { ptero_remove; return; }
  if r=$(lv_meta "$id"); then
    IFS='|' read -r u d v p a <<<"$r"
    warn "$d, the nginx site and worker will be removed. The database stays."
    confirm_word "$id" || { warn "Cancelled"; return 1; }
    [ "$DRY_RUN" = 1 ] && { note "(dry-run)"; return 0; }
    [ -d "$d" ] || { err "Not installed"; return 1; }
    run systemctl disable --now "tr1qz-q-$id" 2>/dev/null
    run rm -f "/etc/systemd/system/tr1qz-q-$id.service" "/etc/cron.d/tr1qz-$id" "/etc/nginx/sites-enabled/tr1qz-$id.conf" "/etc/nginx/sites-available/tr1qz-$id.conf"
    mkdir -p "$BK_DIR/removed" && chmod 700 "$BK_DIR" "$BK_DIR/removed"
    run mv "$d" "$BK_DIR/removed/$id-$(date +%Y%m%d-%H%M%S)"
    run systemctl reload nginx 2>/dev/null || run service nginx reload
    good "Removed (files are kept in $BK_DIR/removed)"
  elif is_container "$id" && [[ $(method_of "$id") == fn ]]; then
    c=$(svc_of "$id"); c=${c#d:}
    warn "Container '$c' will be removed, the volume stays."
    confirm_word "$id" && run docker rm -f "$c"
  elif p=$(pkg_of "$id"); then
    confirm_word "$id" && run apt-get remove -y "$p"
  else
    warn "No safe one-click uninstall for $id."
    note "Use the vendor uninstaller or reinstall the OS."
  fi
}

# ------------------------------- Discord bot ---------------------------------
BOT_DIR=/opt/tr1qz-bot
bot_code() {
  cat <<'PYBOT'
#!/usr/bin/env python3
"""TR1QZ Discord bot: fixed admin commands only, never a free-form shell."""
import asyncio, json, os, re, shlex

ETC = os.environ.get("TR1QZ_ETC", "/etc/tr1qz")
TR1QZ = "/usr/local/bin/tr1qz"
NAME_RE = re.compile(r"[A-Za-z0-9][A-Za-z0-9_.@-]{0,63}")
HOST_RE = re.compile(r"[A-Za-z0-9_][A-Za-z0-9_.-]*@[A-Za-z0-9][A-Za-z0-9.-]*")
ANSI = re.compile(r"\x1b\[[0-9;?]*[A-Za-z]")


def load(name, default):
    try:
        with open(os.path.join(ETC, name), encoding="utf-8") as f:
            return json.load(f)
    except (OSError, ValueError):
        return default


def allowed(user_id):
    return int(user_id) in [int(i) for i in load("bot.json", {}).get("admins", [])]


def valid_name(s):
    return bool(NAME_RE.fullmatch(s or ""))


def build(argv, vps="local"):
    """Return the argv to execute locally, or on a registered host over SSH."""
    if vps in ("", "local"):
        return argv
    host = load("hosts.json", {}).get(vps)
    if not host or not HOST_RE.fullmatch(host.get("target", "")):
        raise ValueError("unknown VPS: " + vps)
    return ["ssh", "-i", os.path.join(ETC, "bot_key"), "-p", str(int(host.get("port", 22))),
            "-o", "BatchMode=yes", "-o", "ConnectTimeout=10", "-o", "StrictHostKeyChecking=accept-new",
            "-o", "UserKnownHostsFile=" + os.path.join(ETC, "known_hosts"),
            host["target"], shlex.join(argv)]


async def sh(argv, vps="local", timeout=60):
    try:
        cmd = build(argv, vps)
        p = await asyncio.create_subprocess_exec(*cmd, stdin=asyncio.subprocess.DEVNULL,
                                                 stdout=asyncio.subprocess.PIPE, stderr=asyncio.subprocess.STDOUT)
        try:
            out, _ = await asyncio.wait_for(p.communicate(), timeout)
        except asyncio.TimeoutError:
            p.kill()
            await p.wait()
            return 124, "timeout"
        return p.returncode, ANSI.sub("", out.decode("utf-8", "replace")).strip()
    except (OSError, ValueError) as e:
        return 1, str(e)


def block(text):
    text = (text or "(no output)").replace("```", "'''")
    return "```\n" + text[-1800:] + "\n```"


def main():
    import discord
    from discord import app_commands

    cfg = load("bot.json", {})
    red = discord.Colour(0x8B0000)

    class Bot(discord.Client):
        def __init__(self):
            super().__init__(intents=discord.Intents.default())
            self.tree = app_commands.CommandTree(self)

        async def setup_hook(self):
            guild = discord.Object(id=int(cfg["guild"]))
            self.tree.copy_global_to(guild=guild)
            await self.tree.sync(guild=guild)

    bot = Bot()

    async def guard(i):
        if i.guild_id == int(cfg["guild"]) and allowed(i.user.id):
            return True
        await i.response.send_message("You are not allowed to use TR1QZ.", ephemeral=True)
        return False

    async def reply(i, title, argv, vps, timeout=60):
        await i.response.defer(ephemeral=True, thinking=True)
        rc, out = await sh(argv, vps, timeout)
        e = discord.Embed(title=f"TR1QZ • {title} • {vps}", description=block(out), colour=red)
        e.set_footer(text="OK" if rc == 0 else f"exit code {rc}")
        await i.followup.send(embed=e, ephemeral=True)

    async def hosts_ac(i, cur):
        if not allowed(i.user.id):
            return []
        names = ["local", *load("hosts.json", {})]
        return [app_commands.Choice(name=n, value=n) for n in names if cur.lower() in n.lower()][:25]

    def cmd(name, desc):
        def wrap(fn):
            fn = app_commands.autocomplete(vps=hosts_ac)(fn)
            bot.tree.command(name=name, description=desc)(fn)
            return fn
        return wrap

    @cmd("status", "CPU, memory, disk and uptime")
    async def status(i: discord.Interaction, vps: str = "local"):
        if await guard(i):
            await reply(i, "status", ["sh", "-c", "uptime; echo; free -h; echo; df -h /"], vps)

    @cmd("failed", "List failed services")
    async def failed(i: discord.Interaction, vps: str = "local"):
        if await guard(i):
            await reply(i, "failed services", ["systemctl", "--failed", "--no-pager"], vps)

    @cmd("service", "Status, logs or restart of one service")
    @app_commands.choices(action=[app_commands.Choice(name=a, value=a) for a in ("status", "logs", "restart")])
    async def service(i: discord.Interaction, action: str, name: str, vps: str = "local"):
        if not await guard(i):
            return
        if not valid_name(name):
            return await i.response.send_message("Invalid service name.", ephemeral=True)
        argv = {"status": ["systemctl", "status", name, "--no-pager"],
                "logs": ["journalctl", "-u", name, "-n", "30", "--no-pager"],
                "restart": ["systemctl", "restart", name]}[action]
        await reply(i, f"{action} {name}", argv, vps)

    @cmd("containers", "List Docker containers")
    async def containers(i: discord.Interaction, vps: str = "local"):
        if await guard(i):
            await reply(i, "containers", ["docker", "ps", "-a", "--format", "table {{.Names}}\t{{.Status}}"], vps)

    @cmd("container", "Logs, restart, start or stop one container")
    @app_commands.choices(action=[app_commands.Choice(name=a, value=a) for a in ("logs", "restart", "start", "stop")])
    async def container(i: discord.Interaction, action: str, name: str, vps: str = "local"):
        if not await guard(i):
            return
        if not valid_name(name):
            return await i.response.send_message("Invalid container name.", ephemeral=True)
        argv = ["docker", "logs", "--tail", "30", name] if action == "logs" else ["docker", action, name]
        await reply(i, f"{action} {name}", argv, vps)

    @cmd("audit", "Security audit (TR1QZ must be installed on that VPS)")
    async def audit(i: discord.Interaction, vps: str = "local"):
        if await guard(i):
            await reply(i, "audit", [TR1QZ, "--no-anim", "audit"], vps)

    @cmd("backup", "Encrypted backup (set it up on that VPS first)")
    async def backup(i: discord.Interaction, vps: str = "local"):
        if await guard(i):
            await reply(i, "backup", [TR1QZ, "backup"], vps, timeout=840)

    @cmd("reboot", "Reboot a VPS. Type REBOOT to confirm")
    async def reboot(i: discord.Interaction, confirm: str, vps: str = "local"):
        if not await guard(i):
            return
        if confirm != "REBOOT":
            return await i.response.send_message("Cancelled. Type REBOOT to confirm.", ephemeral=True)
        await reply(i, "reboot", ["systemctl", "reboot"], vps)

    bot.run(cfg["token"])


if __name__ == "__main__":
    main()
PYBOT
}
bot_setup() {
  need_root || return 1
  [ "$DRY_RUN" = 1 ] && { note "(dry-run) would create the bot in $BOT_DIR"; return 0; }
  say "You need a bot token from discord.com/developers, your Server ID and User ID."
  local tok guild admins
  printf '  Bot token: '; read -rs tok; echo
  ask "Server (guild) ID:" guild
  ask "Admin user ID (comma separated if several):" admins
  [ -n "$tok" ] && [[ $tok =~ ^[A-Za-z0-9_.-]+$ ]] && [[ $guild =~ ^[0-9]{15,21}$ ]] && [[ $admins =~ ^[0-9]{15,21}(,[0-9]{15,21})*$ ]] || { err "Invalid details"; pause; return 1; }
  pkg python3 python3-venv openssh-client || return 1
  run python3 -m venv "$BOT_DIR/venv" && run "$BOT_DIR/venv/bin/pip" install -q 'discord.py>=2.4,<3' || { err "discord.py was not installed"; pause; return 1; }
  bot_code >"$BOT_DIR/bot.py"
  mkdir -p "$ETC_DIR" && chmod 700 "$ETC_DIR"
  ( umask 077; printf '{"token":"%s","guild":"%s","admins":[%s]}\n' "$tok" "$guild" "$admins" >"$ETC_DIR/bot.json" )
  [ -x "$BIN" ] || self_install
  printf '[Unit]\nDescription=TR1QZ Discord bot\nAfter=network-online.target\nWants=network-online.target\n\n[Service]\nEnvironment=HOME=/root\nExecStart=%s/venv/bin/python %s/bot.py\nRestart=on-failure\nRestartSec=10\n\n[Install]\nWantedBy=multi-user.target\n' "$BOT_DIR" "$BOT_DIR" >/etc/systemd/system/tr1qz-bot.service
  run systemctl daemon-reload && run systemctl enable --now tr1qz-bot && run systemctl restart tr1qz-bot && good "Bot started"
  note "Invite scopes: bot, applications.commands"
  pause
}
bot_addhost() {
  need_root && ensure ssh-keygen openssh-client || return 1
  local name target port
  ask "Short name for the VPS:" name; [[ $name =~ ^[a-z0-9-]{1,20}$ && $name != local ]] || { err "Use a-z, 0-9, -"; pause; return; }
  ask "user@ip:" target; [[ $target =~ ^[A-Za-z0-9_][A-Za-z0-9_.-]*@[A-Za-z0-9][A-Za-z0-9.-]*$ ]] || { err "Invalid format"; pause; return; }
  ask "SSH port [22]:" port; port=${port:-22}; [[ $port =~ ^[0-9]{1,5}$ ]] || return
  [ "$DRY_RUN" = 1 ] && return 0
  mkdir -p "$ETC_DIR" && chmod 700 "$ETC_DIR"
  [ -f "$ETC_DIR/bot_key" ] || run ssh-keygen -q -t ed25519 -N '' -C tr1qz-bot -f "$ETC_DIR/bot_key" || return
  python3 -I - "$ETC_DIR/hosts.json" "$name" "$target" "$port" <<'PY'
import json, os, sys
path, name, target, port = sys.argv[1:]
data = json.load(open(path)) if os.path.exists(path) else {}
data[name] = {"target": target, "port": int(port)}
with open(path, "w") as f:
    json.dump(data, f, indent=1)
os.chmod(path, 0o600)
PY
  good "Added: $name"
  say "Add this line to ~/.ssh/authorized_keys on that VPS:"
  cat "$ETC_DIR/bot_key.pub"; pause
}
bot_ctl() { case $1 in status) run systemctl status tr1qz-bot --no-pager ;; logs) run journalctl -u tr1qz-bot -n 60 --no-pager ;; off) need_root && run systemctl disable --now tr1qz-bot ;; esac; pause; }
m_bot() {
  menu "Discord Bot" "Setup / Update::bot_setup" "Add a VPS::bot_addhost" "Status::bot_ctl status" "Logs::bot_ctl logs" "Stop::bot_ctl off"
}

# ============================ express automation ============================
# TR1QZ_ASK=1 brings back the confirmation prompts.
AUTO=1; [ "${TR1QZ_ASK:-0}" = 1 ] && AUTO=0
CRED_DIR=/root/tr1qz-credentials

save_cred() {   # save_cred <name> <lines...>
  local n=$1; shift
  mkdir -p "$CRED_DIR" && chmod 700 "$CRED_DIR"
  ( umask 077; printf '%s\n' "$@" >"$CRED_DIR/$n.txt" )
  note "Login details saved: $CRED_DIR/$n.txt"
}
public_ip() { curl -4 -fsS -m 8 https://api.ipify.org 2>/dev/null || ip4; }
has_systemd() { [ -d /run/systemd/system ]; }
try3() { local i; for i in 1 2 3; do "$@" && return 0; warn "Retrying ($i/3)"; sleep $((i*3)); done; return 1; }
apt_in() { try3 run env DEBIAN_FRONTEND=noninteractive NEEDRESTART_MODE=a apt-get -o DPkg::Lock::Timeout=300 install -y "$@"; }
step() { printf '\n  %s▶ [%s]%s %s\n' "$C4" "$1" "$N" "$2"; log "STEP $1 $2"; }
fw_allow() {   # only touches a firewall that is already on
  have ufw && grep -q 'Status: active' <<<"$(ufw status 2>/dev/null)" || return 0
  local p; for p in "$@"; do run ufw allow "$p/tcp"; done
}

# ---------------------------- Pterodactyl (full) ----------------------------
PT_DIR=/var/www/pterodactyl
PT_VERSION=${PT_VERSION:-v2.0.0}
PT_STATE=/var/lib/tr1qz/ptero

# ask_valid <var> <label> <regex>; keeps a value already given by environment
ask_valid() {
  local cur=${!1:-}
  while ! [[ $cur =~ $3 ]]; do
    [ -t 0 ] || { err "$1 is invalid or missing"; return 1; }
    [ -n "$cur" ] && warn "Not valid, try again"
    ask "$2:" cur
    [ -n "$cur" ] || cur=' '
  done
  printf -v "$1" '%s' "$cur"
}
pt_questions() {
  local mail='^[^@[:space:]]+@[^@[:space:]]+\.[A-Za-z]{2,}$'
  say "Enter these 6 details, everything else is automatic."
  ask_valid PT_EMAIL  "Email (for SSL and the panel)" "$mail" &&
  ask_valid PT_ADMIN  "Admin email (login)" "$mail" &&
  ask_valid PT_FQDN   "FQDN (e.g. panel.example.com)" '^([A-Za-z0-9-]+\.)+[A-Za-z0-9-]+$' &&
  ask_valid PT_USER   "Username" '^[a-z0-9]([a-z0-9_.-]*[a-z0-9])?$' &&
  ask_valid PT_FIRST  "First name" '^[^[:space:]].*$' &&
  ask_valid PT_LAST   "Last name" '^[^[:space:]].*$'
}
pt_preflight() {
  local id ver
  id=$(. /etc/os-release; echo "$ID"); ver=$(. /etc/os-release; echo "${VERSION_ID:-}")
  case "$id:$ver" in
    ubuntu:22.04|ubuntu:24.04|ubuntu:26.04|debian:12|debian:13) ;;
    *) err "Pterodactyl needs Ubuntu 22.04/24.04/26.04 or Debian 12/13 (found: $id $ver)"; return 1 ;;
  esac
  if [ ! -e "$PT_STATE/started" ]; then
    [ ! -e "$PT_DIR/artisan" ] || { err "$PT_DIR already exists, leaving it alone"; return 1; }
    if port_busy 80 && ! pgrep -x nginx >/dev/null 2>&1; then err "Port 80 is used by another service"; return 1; fi
  fi
}
pt_database() {
  if [ ! -s "$PT_STATE/dbpass" ]; then ( umask 077; rand_pw >"$PT_STATE/dbpass" ); fi
  local pw; pw=$(cat "$PT_STATE/dbpass")
  mariadb <<SQL
CREATE DATABASE IF NOT EXISTS panel;
CREATE USER IF NOT EXISTS 'pterodactyl'@'127.0.0.1' IDENTIFIED BY '$pw';
ALTER USER 'pterodactyl'@'127.0.0.1' IDENTIFIED BY '$pw';
GRANT ALL PRIVILEGES ON panel.* TO 'pterodactyl'@'127.0.0.1' WITH GRANT OPTION;
FLUSH PRIVILEGES;
SQL
}
pt_nginx() {
  cat >/etc/nginx/sites-available/pterodactyl.conf <<NGINX
server {
    listen 80;
    server_name $PT_FQDN;
    root $PT_DIR/public;
    index index.php;
    client_max_body_size 100m;
    client_body_timeout 120s;
    sendfile off;
    location / { try_files \$uri \$uri/ /index.php?\$query_string; }
    location ~ \.php\$ {
        include fastcgi_params;
        fastcgi_pass unix:/run/php/php$1-fpm.sock;
        fastcgi_index index.php;
        fastcgi_param SCRIPT_FILENAME \$document_root\$fastcgi_script_name;
        fastcgi_param PHP_VALUE "upload_max_filesize=100M \n post_max_size=100M";
        fastcgi_param HTTP_PROXY "";
    }
    location ~ /\.ht { deny all; }
}
NGINX
  ln -sfn /etc/nginx/sites-available/pterodactyl.conf /etc/nginx/sites-enabled/pterodactyl.conf
  rm -f /etc/nginx/sites-enabled/default
  run nginx -t || return 1
  if has_systemd; then run systemctl reload-or-restart nginx; else run service nginx restart; fi
}
pt_ssl() {   # sets PT_SCHEME
  PT_SCHEME=http
  [[ $PT_FQDN =~ ^[0-9.]+$ ]] && { warn "SSL is not possible on an IP address, staying on HTTP"; return 0; }
  local me dns; me=$(public_ip)
  dns=$(getent ahostsv4 "$PT_FQDN" | awk '{print $1}' | sort -u)
  if ! grep -qxF "$me" <<<"$dns"; then
    warn "$PT_FQDN does not point to this server ($me), using HTTP for now"
    note "Fix DNS and run again: tr1qz pterodactyl (turn off the Cloudflare proxy)"
    return 0
  fi
  apt_in certbot python3-certbot-nginx || return 0
  if run certbot --nginx -d "$PT_FQDN" -m "$PT_EMAIL" --agree-tos --non-interactive --redirect; then PT_SCHEME=https
  else warn "SSL failed (ports 80/443 may be blocked), staying on HTTP"; fi
}
pt_wings() {
  if ! has_systemd; then warn "No systemd, skipping Wings"; return 1; fi
  if ! have docker; then remote sh https://get.docker.com || return 1; fi
  run systemctl enable --now docker || return 1
  docker info >/dev/null 2>&1 || { warn "Docker is not running (possibly an OpenVZ/LXC VPS)"; return 1; }
  local arch=amd64; [ "$(uname -m)" = x86_64 ] || arch=arm64
  run mkdir -p /etc/pterodactyl
  try3 run curl -fsSL -o /usr/local/bin/wings.new "https://github.com/pterodactyl/wings/releases/latest/download/wings_linux_$arch" || return 1
  run chmod 755 /usr/local/bin/wings.new && run mv -f /usr/local/bin/wings.new /usr/local/bin/wings || return 1
  local mem disk node loc
  mem=$(free -m | awk '/^Mem:/{m=$2-1024; if(m<512)m=512; print m}')
  disk=$(df -Pm /var/lib | awk 'NR==2{d=$4-5120; if(d<1024)d=1024; print d}')
  node=$(mariadb -N panel -e "SELECT id FROM nodes WHERE fqdn='$PT_FQDN' LIMIT 1")
  if [ -z "$node" ]; then
    loc=$(mariadb -N panel -e "SELECT id FROM locations WHERE short='main' LIMIT 1")
    if [ -z "$loc" ]; then
      art "$PT_DIR" "$PT_PHP" p:location:make --short=main --long="Main" --no-interaction || return 1
      loc=$(mariadb -N panel -e "SELECT id FROM locations WHERE short='main' LIMIT 1")
    fi
    art "$PT_DIR" "$PT_PHP" p:node:make --name=Node01 --description="TR1QZ node" --locationId="$loc" \
      --fqdn="$PT_FQDN" --public=1 --scheme="$PT_SCHEME" --proxy=0 --maintenance=0 \
      --maxMemory="$mem" --overallocateMemory=0 --maxDisk="$disk" --overallocateDisk=0 \
      --uploadSize=100 --daemonListeningPort=8080 --daemonSFTPPort=2022 \
      --daemonBase=/var/lib/pterodactyl/volumes --no-interaction || return 1
    node=$(mariadb -N panel -e "SELECT id FROM nodes WHERE fqdn='$PT_FQDN' LIMIT 1")
  fi
  [ -n "$node" ] || return 1
  ( umask 077; art "$PT_DIR" "$PT_PHP" p:node:configuration "$node" >/etc/pterodactyl/config.yml ) || return 1
  # game ports 25565-25575
  local p ip; ip=$(ip4)
  for p in $(seq 25565 25575); do
    mariadb panel -e "INSERT IGNORE INTO allocations (node_id,ip,port,created_at,updated_at) VALUES ($node,'$ip',$p,NOW(),NOW())" || break
  done
  cat >/etc/systemd/system/wings.service <<UNIT
[Unit]
Description=Pterodactyl Wings Daemon
After=docker.service
Requires=docker.service
PartOf=docker.service

[Service]
User=root
WorkingDirectory=/etc/pterodactyl
LimitNOFILE=4096
ExecStart=/usr/local/bin/wings
Restart=on-failure
StartLimitInterval=180
StartLimitBurst=30
RestartSec=5s

[Install]
WantedBy=multi-user.target
UNIT
  run systemctl daemon-reload && run systemctl enable wings && run systemctl restart wings || return 1
  sleep 5
  systemctl is-active --quiet wings || { warn "Wings did not start:  journalctl -u wings -n 50"; return 1; }
  fw_allow 8080 2022; fw_allow $(seq 25565 25575)
  good "Wings online (Node01, port 8080, SFTP 2022)"
}
pt_install() {
  local env=$PT_DIR/.env
  step 1/9 "System package"
  PT_PHP=8.3
  pkg ca-certificates curl tar unzip git lsb-release openssl || return 1
  php_stack "$PT_PHP" || return 1
  step 2/9 "Starting services"
  svc_up mariadb redis-server "php$PT_PHP-fpm" nginx cron || return 1
  step 3/9 "Panel $PT_VERSION download"
  run mkdir -p "$PT_DIR" || return 1
  if [ ! -e "$PT_DIR/artisan" ]; then
    local t; t=$(mktemp) || return 1
    try3 run curl -fsSL "https://github.com/pterodactyl/panel/releases/download/$PT_VERSION/panel.tar.gz" -o "$t" &&
      run tar -xzf "$t" -C "$PT_DIR" || { rm -f "$t"; return 1; }
    rm -f "$t"
  fi
  run chmod -R 755 "$PT_DIR/storage" "$PT_DIR/bootstrap/cache"
  [ -f "$env" ] || cp "$PT_DIR/.env.example" "$env" || return 1
  step 4/9 "Database"
  pt_database || { err "Database was not created"; return 1; }
  step 5/9 "PHP dependencies (may take a few minutes)"
  ( cd "$PT_DIR" && try3 run env COMPOSER_ALLOW_SUPERUSER=1 "php$PT_PHP" "$(command -v composer)" install --no-dev --optimize-autoloader --no-interaction ) || return 1
  grep -qE '^APP_KEY=.+' "$env" || art "$PT_DIR" "$PT_PHP" key:generate --force || return 1
  step 6/9 "Web server and SSL"
  pt_nginx "$PT_PHP" || return 1
  fw_allow 80 443
  pt_ssl
  step 7/9 "Configuration and migration"
  local tz; tz=$(timedatectl show -p Timezone --value 2>/dev/null); tz=${tz:-UTC}
  art "$PT_DIR" "$PT_PHP" p:environment:setup --author="$PT_EMAIL" --url="$PT_SCHEME://$PT_FQDN" --timezone="$tz" \
    --cache=redis --session=redis --queue=redis --redis-host=127.0.0.1 --redis-pass=null --redis-port=6379 \
    --settings-ui=true --telemetry=false --no-interaction || return 1
  art "$PT_DIR" "$PT_PHP" p:environment:database --host=127.0.0.1 --port=3306 --database=panel \
    --username=pterodactyl --password="$(cat "$PT_STATE/dbpass")" --no-interaction || return 1
  art "$PT_DIR" "$PT_PHP" migrate --seed --force || return 1
  step 8/9 "Admin account, queue, cron"
  if [ -z "$(mariadb -N panel -e 'SELECT id FROM users WHERE root_admin=1 LIMIT 1')" ]; then
    local pw; pw="Tq9-$(rand_pw | head -c 16)"
    # printed command is suppressed so the password does not reach the screen log
    art "$PT_DIR" "$PT_PHP" p:user:make --email="$PT_ADMIN" --username="$PT_USER" --name-first="$PT_FIRST" \
      --name-last="$PT_LAST" --password="$pw" --admin=1 --no-interaction || return 1
    save_cred pterodactyl "URL: $PT_SCHEME://$PT_FQDN" "Email: $PT_ADMIN" "Username: $PT_USER" "Password: $pw"
  fi
  chown -R www-data:www-data "$PT_DIR"
  echo "* * * * * www-data php$PT_PHP $PT_DIR/artisan schedule:run >/dev/null 2>&1" >/etc/cron.d/pterodactyl
  cat >/etc/systemd/system/pteroq.service <<UNIT
[Unit]
Description=Pterodactyl Queue Worker
After=redis-server.service

[Service]
User=www-data
Group=www-data
Restart=always
ExecStart=/usr/bin/php$PT_PHP $PT_DIR/artisan queue:work --queue=high,standard,low --sleep=3 --tries=3
StartLimitInterval=180
StartLimitBurst=30
RestartSec=5s

[Install]
WantedBy=multi-user.target
UNIT
  if has_systemd; then run systemctl daemon-reload; run systemctl enable --now pteroq || return 1
  else warn "No systemd, queue worker not started"; fi
  step 9/9 "Wings"
  local wings=ok
  if [ "${PT_WINGS:-1}" = 1 ] && has_systemd; then pt_wings || wings=failed; else wings=skipped; fi
  echo; good "Panel ready:  $PT_SCHEME://$PT_FQDN"
  [ "$wings" = failed ] && warn "The panel is fine but Wings failed. Check the error above and run again."
  [ -s "$CRED_DIR/pterodactyl.txt" ] && cat "$CRED_DIR/pterodactyl.txt" | sed 's/^/    /'
  warn "Save the APP_KEY from $env somewhere safe"
  rm -f "$PT_STATE/started"
  [ "$wings" != failed ] || { : >"$PT_STATE/started"; return 1; }
}
i_pterodactyl() {
  say "${B}Pterodactyl Panel + Wings${N} (automatic)"
  if [ "$DRY_RUN" = 1 ]; then note "(dry-run) 6 questions → PHP, MariaDB, Redis, Nginx, SSL, panel, admin, Wings"; return 0; fi
  need_root && pt_preflight && pt_questions || return 1
  ensure curl && domain_check "$PT_FQDN" || return 1
  mkdir -p "$PT_STATE" && chmod 700 "$PT_STATE" && : >"$PT_STATE/started"
  pt_install || { err "Stopped. Run the same command again to retry from where it left off."; return 1; }
}

# ----------------------------- one-click apps -------------------------------
# id|name|image|host port|container port|data path|public(1)/local(0)|extra
APPS=(
"filebrowser|File Browser|filebrowser/filebrowser:latest|8101|80|/srv|0|"
"vaultwarden|Vaultwarden|vaultwarden/server:latest|8102|80|/data|0|"
"nextcloud|Nextcloud|nextcloud:stable|8103|80|/var/www/html|1|"
"jellyfin|Jellyfin|jellyfin/jellyfin:latest|8104|8096|/config|1|"
"heimdall|Heimdall|lscr.io/linuxserver/heimdall:latest|8105|80|/config|0|"
"ittools|IT Tools|corentinth/it-tools:latest|8106|80||1|"
"stirlingpdf|Stirling PDF|stirlingtools/stirling-pdf:latest|8107|8080|/configs|0|"
"memos|Memos|neosmemo/memos:stable|8108|5230|/var/opt/memos|1|"
"linkding|Linkding|sissbruecker/linkding:latest|8109|9090|/etc/linkding/data|1|LD_SUPERUSER_NAME=admin LD_SUPERUSER_PASSWORD=@PASS@"
"actual|Actual Budget|actualbudget/actual-server:latest|8110|5006|/data|0|"
"trilium|Trilium Notes|triliumnext/trilium:latest|8111|8080|/home/node/trilium-data|0|"
"codeserver|VS Code (code-server)|codercom/code-server:latest|8112|8080|/home/coder|1|PASSWORD=@PASS@"
"excalidraw|Excalidraw|excalidraw/excalidraw:latest|8113|80||1|"
"syncthing|Syncthing|syncthing/syncthing:latest|8114|8384|/var/syncthing|0|"
"grafana|Grafana|grafana/grafana:latest|8115|3000|/var/lib/grafana|1|GF_SECURITY_ADMIN_PASSWORD=@PASS@"
"nodered|Node-RED|nodered/node-red:latest|8116|1880|/data|0|"
"changedetect|Change Detection|ghcr.io/dgtlmoon/changedetection.io:latest|8117|5000|/datastore|0|"
"navidrome|Navidrome Music|deluan/navidrome:latest|8118|4533|/data|0|"
"audiobooks|Audiobookshelf|ghcr.io/advplyr/audiobookshelf:latest|8119|80|/config|0|"
"freshrss|FreshRSS|freshrss/freshrss:latest|8120|80|/var/www/FreshRSS/data|0|"
"mealie|Mealie Recipes|ghcr.io/mealie-recipes/mealie:latest|8121|9000|/app/data|0|"
"wallos|Wallos|bellamy/wallos:latest|8122|80|/var/www/html/db|0|"
"openspeedtest|OpenSpeedTest|openspeedtest/latest|8123|3000||1|"
"dozzle|Dozzle Docker Logs|amir20/dozzle:latest|8124|8080|sock|0|"
"adminer|Adminer|adminer:latest|8125|8080||0|"
"phpmyadmin|phpMyAdmin|phpmyadmin:latest|8126|80||0|PMA_ARBITRARY=1"
"mariadb|MariaDB|mariadb:11|3307|3306|/var/lib/mysql|0|MARIADB_ROOT_PASSWORD=@PASS@"
"postgres|PostgreSQL|postgres:17|5433|5432|/var/lib/postgresql/data|0|POSTGRES_PASSWORD=@PASS@"
"redis|Redis|redis:7|6380|6379|/data|0|"
"mongo|MongoDB|mongo:7|27018|27017|/data/db|0|MONGO_INITDB_ROOT_USERNAME=admin MONGO_INITDB_ROOT_PASSWORD=@PASS@"
"minecraft|Minecraft Server (accepts EULA)|itzg/minecraft-server:latest|25580|25565|/data|1|EULA=TRUE"
"yacht|Yacht Panel|selfhostedpro/yacht:latest|8131|8000|/config|0|"
"beszel|Beszel Monitor|henrygd/beszel:latest|8132|8090|/beszel_data|1|"
"cloudbeaver|CloudBeaver DB Panel|dbeaver/cloudbeaver:latest|8133|8978|/opt/cloudbeaver/workspace|0|"
"dashy|Dashy Dashboard|lissy93/dashy:latest|8134|8080||0|"
"kavita|Kavita Reader|jvmilazz0/kavita:latest|8135|5000|/kavita/config|0|"
"pairdrop|PairDrop File Share|lscr.io/linuxserver/pairdrop:latest|8136|3000|/config|1|"
"kanboard|Kanboard|kanboard/kanboard:latest|8137|80|/var/www/app/data|0|"
)
app_install() {
  local r id name img hp cp data pub extra args=() kv pw b
  for r in "${APPS[@]}"; do [ "${r%%|*}" = "$1" ] && break; r=''; done
  [ -n "$r" ] || { err "App not found: $1"; return 1; }
  IFS='|' read -r id name img hp cp data pub extra <<<"$r"
  b=127.0.0.1; [ "$pub" = 1 ] && [ "${TR1QZ_PRIVATE:-0}" != 1 ] && b=0.0.0.0
  if [ "$DRY_RUN" = 1 ]; then note "(dry-run) $name: $img → $b:$hp"; return 0; fi
  need_root && need_docker || return 1
  if docker inspect "tr1qz-$id" >/dev/null 2>&1; then warn "$name already exists"; return 0; fi
  port_busy "$hp" && { err "Port $hp is busy"; return 1; }
  args=(-p "$b:$hp:$cp")
  case $data in '') ;; sock) args+=(-v /var/run/docker.sock:/var/run/docker.sock:ro) ;; *) args+=(-v "tr1qz-$id:$data") ;; esac
  pw=$(rand_pw)
  for kv in $extra; do args+=(-e "${kv//@PASS@/$pw}"); done
  try3 docker pull "$img" || return 1
  docker run -d --name "tr1qz-$id" --restart unless-stopped "${args[@]}" "$img" >/dev/null || { docker rm -f "tr1qz-$id" >/dev/null 2>&1; return 1; }
  sleep 3
  [ "$(docker inspect -f '{{.State.Running}}' "tr1qz-$id")" = true ] || { err "$name does not stay running:  docker logs tr1qz-$id"; return 1; }
  good "$name is running"
  [[ $extra == *@PASS@* ]] && save_cred "$id" "App: $name" "Port: $hp" "Password: $pw"
  if [ "$b" = 0.0.0.0 ]; then fw_allow "$hp"; note "Open: http://$(public_ip):$hp"; warn "Open it now and set the admin account/password"
  else note "Local only for safety. From your PC:  ssh -L $hp:127.0.0.1:$hp root@$(public_ip)"; fi
  case $id in
    filebrowser) note "First password:  docker logs tr1qz-filebrowser" ;;
    codeserver|linkding|grafana) note "Password is in the file above" ;;
  esac
}
app_one() { app_install "$1"; pause; }
APP_GROUPS=(
"Files and Cloud|filebrowser nextcloud syncthing pairdrop"
"Media and Reading|jellyfin navidrome audiobooks kavita freshrss"
"Productivity|memos linkding actual trilium excalidraw mealie wallos kanboard stirlingpdf"
"Developer Tools|codeserver ittools nodered"
"Monitoring and Dashboards|beszel grafana dozzle changedetect openspeedtest heimdall dashy yacht"
"Databases|mariadb postgres redis mongo adminer phpmyadmin cloudbeaver"
"Security and Games|vaultwarden minecraft"
)
app_group() {   # app_group <title> <ids>
  local e=() i r id name
  for i in $2; do for r in "${APPS[@]}"; do IFS='|' read -r id name _ <<<"$r"; [ "$id" = "$i" ] && e+=("$name::app_one $id"); done; done
  menu "$1" "${e[@]}"
}
app_group_n() { app_group "${APP_GROUPS[$1]%%|*}" "${APP_GROUPS[$1]#*|}"; }
m_apps() {
  local e=() i
  for i in "${!APP_GROUPS[@]}"; do e+=("${APP_GROUPS[i]%%|*}::app_group_n $i"); done
  menu "One-Click Apps (${#APPS[@]})" "${e[@]}"
}

# ------------------------------ remote access -------------------------------
t_upterm() {
  need_root && ensure curl && ensure ssh-keygen openssh-client || return
  if ! have upterm; then
    local a=amd64 d; [ "$(uname -m)" = x86_64 ] || a=arm64
    d=$(mktemp -d) || return
    if try3 run curl -fsSL -o "$d/u.tgz" "https://github.com/owenthereal/upterm/releases/latest/download/upterm_linux_$a.tar.gz" &&
       run tar -xzf "$d/u.tgz" -C "$d" && run install -m 755 "$d/upterm" /usr/local/bin/upterm; then rm -rf "$d"
    else rm -rf "$d"; [ "$DRY_RUN" = 1 ] || { err "upterm was not installed"; pause; return; }; fi
  fi
  [ -f /root/.ssh/id_ed25519 ] || { run mkdir -p /root/.ssh; run ssh-keygen -q -t ed25519 -N '' -f /root/.ssh/id_ed25519; }
  warn "Anyone with the SSH link gets a root terminal."
  yes_no "Start it?" || return 0
  note "Type exit in the shell to stop"
  run upterm host --accept -- bash; pause
}
t_tmate() {
  need_root && ensure tmate || return
  warn "Anyone with the link gets a root terminal."
  yes_no "Start a background session?" || return 0
  [ "$DRY_RUN" = 1 ] && return 0
  local s=/run/tr1qz-tmate.sock
  tmate -S "$s" has-session 2>/dev/null || tmate -S "$s" new-session -d
  timeout 30 tmate -S "$s" wait tmate-ready || { err "Could not connect to the tmate server"; pause; return; }
  say "SSH: $(tmate -S "$s" display -p '#{tmate_ssh}')"
  say "Web: $(tmate -S "$s" display -p '#{tmate_web}')"
  note "To stop:  tmate -S $s kill-server"; pause
}
t_tmate_stop() { run tmate -S /run/tr1qz-tmate.sock kill-server; pause; }
t_ttyd() {
  need_root && ensure ttyd || return
  [ "$DRY_RUN" = 1 ] && return 0
  local pw; pw=$(rand_pw)
  say "User: admin   Password: $pw"
  note "Only 127.0.0.1:7681. From your PC:  ssh -L 7681:127.0.0.1:7681 root@$(public_ip)"
  note "Press Ctrl+C to stop"
  ttyd -W -i 127.0.0.1 -p 7681 -c "admin:$pw" bash; pause
}
m_access() {
  menu "Remote Access / SSH Sharing" "SSHX (web terminal)::t_sshx" "Upterm (SSH share)::t_upterm" \
    "tmate (background share)::t_tmate" "Stop tmate::t_tmate_stop" "ttyd (browser terminal)::t_ttyd" \
    "Tailscale::t_tailscale" "Cloudflare Tunnel::t_cloudflared"
}

# ------------------------------- more tools ---------------------------------
x_info()  { run uname -a; run lscpu; run free -h; run df -h; pause; }
x_ports() { run ss -tulnp; pause; }
x_big()   { say "Largest folders:"; du -xh --max-depth=2 / 2>/dev/null | sort -rh | head -20; pause; }
x_ip()    { say "Public IP: $(public_ip)"; say "Local IP : $(ip4)"; pause; }
x_disk()  { local f; f=$(mktemp /var/tmp/tr1qz.XXXXXX) || return; say "Disk write test (256MB):"; dd if=/dev/zero of="$f" bs=1M count=256 conv=fdatasync 2>&1 | tail -1; rm -f "$f"; pause; }
x_pass()  { say "New password: $(rand_pw)"; pause; }
x_zone()  { need_root || return; local z; ask "Timezone [Asia/Dhaka]:" z; run timedatectl set-timezone "${z:-Asia/Dhaka}"; pause; }
x_host()  { need_root || return; local h; ask "New hostname:" h; [[ $h =~ ^[A-Za-z0-9.-]+$ ]] && run hostnamectl set-hostname "$h"; pause; }
x_user()  { need_root || return; local u; ask "New sudo user:" u; [[ $u =~ ^[a-z_][a-z0-9_-]*$ ]] || return 0; run adduser "$u" && run usermod -aG sudo "$u"; pause; }
x_key()   { need_root || return; local k; ask "Paste the SSH public key:" k; [[ $k =~ ^(ssh|ecdsa|sk)- ]] || { err "This is not a public key"; pause; return; }
            [ "$DRY_RUN" = 1 ] && return 0; mkdir -p /root/.ssh; chmod 700 /root/.ssh; printf '%s\n' "$k" >>/root/.ssh/authorized_keys; chmod 600 /root/.ssh/authorized_keys; good "Added"; pause; }
x_fix()   { need_root || return; run dpkg --configure -a; run apt-get -f install -y; run apt-get update; pause; }
x_cron()  { run crontab -l; run ls /etc/cron.d; pause; }
x_cred()  { need_root || return; local f; for f in "$CRED_DIR"/*.txt; do [ -f "$f" ] && { echo; cat "$f"; }; done; pause; }
m_extra() {
  menu "System Extras" "System Info::x_info" "Open Ports::x_ports" "Find Large Folders::x_big" "IP Address::x_ip" \
    "Disk Benchmark::x_disk" "Password Generator::x_pass" "Timezone::x_zone" "Hostname::x_host" "Add Sudo User::x_user" \
    "Add SSH Key::x_key" "Fix Broken APT::x_fix" "Cron Jobs::x_cron" "Saved Login Details::x_cred"
}
pt_one() { i_pterodactyl; pause; }

# -------------------------------- tool store --------------------------------
# apt package:command
TOOLS=(
htop:htop btop:btop ncdu:ncdu tmux:tmux screen:screen neovim:nvim nano:nano mc:mc ranger:ranger
git:git curl:curl wget:wget aria2:aria2c jq:jq zip:zip unzip:unzip p7zip-full:7z rsync:rsync
rclone:rclone restic:restic borgbackup:borg tree:tree ripgrep:rg fzf:fzf bat:batcat fd-find:fdfind
net-tools:netstat dnsutils:dig mtr-tiny:mtr traceroute:traceroute nmap:nmap iperf3:iperf3
iftop:iftop nethogs:nethogs vnstat:vnstat tcpdump:tcpdump whois:whois socat:socat iotop:iotop
sysstat:iostat glances:glances lsof:lsof strace:strace ffmpeg:ffmpeg imagemagick:convert
sqlite3:sqlite3 python3-pip:pip3 python3-venv:python3 golang-go:go default-jdk-headless:javac
openjdk-21-jre-headless:java ruby:ruby build-essential:gcc cmake:cmake shellcheck:shellcheck
nginx:nginx apache2:apache2ctl certbot:certbot fail2ban:fail2ban-client ufw:ufw lynis:lynis
rkhunter:rkhunter clamav:clamscan wireguard-tools:wg openvpn:openvpn tmate:tmate ttyd:ttyd mosh:mosh
neofetch:neofetch speedtest-cli:speedtest-cli stress-ng:stress-ng yt-dlp:yt-dlp tig:tig httpie:http
micro:micro duf:duf eza:eza zoxide:zoxide atop:atop nmon:nmon bmon:bmon nload:nload
iptraf-ng:iptraf-ng ncat:ncat ngrep:ngrep arping:arping masscan:masscan sshfs:sshfs sshpass:sshpass
autossh:autossh lftp:lftp parallel:parallel pv:pv progress:progress moreutils:sponge entr:entr
direnv:direnv hyperfine:hyperfine cloc:cloc git-lfs:git-lfs gh:gh pipx:pipx php-cli:php age:age
testdisk:testdisk gdisk:gdisk parted:parted smartmontools:smartctl hdparm:hdparm unison:unison
duplicity:duplicity rdiff-backup:rdiff-backup pandoc:pandoc poppler-utils:pdftotext
tesseract-ocr:tesseract libimage-exiftool-perl:exiftool figlet:figlet cmatrix:cmatrix bastet:bastet
nudoku:nudoku ninvaders:ninvaders greed:greed moon-buggy:moon-buggy nethack-console:nethack
)
tool_install() {   # tool_install <package>
  local t p=''
  for t in "${TOOLS[@]}"; do [ "${t%:*}" = "$1" ] && p=$t; done
  [ -n "$p" ] || { err "Tool not found: $1"; return 1; }
  if have "${p#*:}"; then good "$1 is already installed"; return 0; fi
  if [ "$DRY_RUN" = 1 ]; then note "(dry-run) apt install $1"; return 0; fi
  need_root && have apt-get || { err "Needs Debian/Ubuntu and root"; return 1; }
  spin "Installing $1" apt_in "$1" && have "${p#*:}" && good "$1 installed" || { err "$1 was not installed"; return 1; }
}
tool_all() {
  local t bad=()
  [ "$DRY_RUN" = 1 ] || { need_root && run apt-get update -qq; } || return 1
  for t in "${TOOLS[@]}"; do tool_install "${t%:*}" || bad+=("${t%:*}"); done
  echo; say "Total ${#TOOLS[@]}, failed ${#bad[@]} ${bad[*]}"
  [ ${#bad[@]} -eq 0 ]
}
tool_one() { tool_install "$1"; pause; }
tool_every() { tool_all; pause; }
TOOL_GROUPS=(
"Monitoring|htop btop iotop sysstat glances duf ncdu stress-ng fastfetch neofetch atop nmon progress smartmontools hdparm"
"Network|net-tools dnsutils mtr-tiny traceroute nmap iperf3 iftop nethogs vnstat tcpdump whois socat mosh speedtest-cli httpie curl wget aria2 bmon nload iptraf-ng ncat ngrep arping masscan sshfs sshpass autossh lftp"
"Security|fail2ban ufw lynis rkhunter clamav wireguard-tools openvpn certbot age"
"Terminal and Editors|tmux screen neovim nano micro mc ranger tree fzf ripgrep bat fd-find eza zoxide tmate ttyd parallel pv moreutils entr direnv figlet cmatrix"
"Development|git tig jq python3-pip python3-venv golang-go default-jdk-headless openjdk-21-jre-headless ruby build-essential cmake shellcheck sqlite3 strace lsof hyperfine cloc git-lfs gh pipx php-cli"
"Files and Backup|zip unzip p7zip-full rsync rclone restic borgbackup testdisk gdisk parted unison duplicity rdiff-backup"
"Terminal Games|bastet nudoku ninvaders greed moon-buggy nethack-console"
"Web and Media|nginx apache2 ffmpeg imagemagick yt-dlp pandoc poppler-utils tesseract-ocr libimage-exiftool-perl"
)
tool_group() {
  local e=() i t
  for i in ${TOOL_GROUPS[$1]#*|}; do
    for t in "${TOOLS[@]}"; do [ "${t%:*}" = "$i" ] && e+=("$i::tool_one $i"); done
  done
  menu "${TOOL_GROUPS[$1]%%|*}" "${e[@]}"
}
m_store() {
  local e=() i
  for i in "${!TOOL_GROUPS[@]}"; do e+=("${TOOL_GROUPS[i]%%|*}::tool_group $i"); done
  menu "Tool Store (${#TOOLS[@]})" "${e[@]}" "Install everything::tool_every"
}

# --------------------------------- self test --------------------------------
# Runs on a real VPS. Removes only what this test itself created.
REPORT=${REPORT:-/root/tr1qz-test-report.txt}
rec() { printf '%-5s %-14s %s\n' "$1" "$2" "$3" >>"$REPORT"; if [ "$1" = PASS ]; then good "$2  $3"; else warn "$1 $2  $3"; fi; }
test_apps() {
  local r id name img hp cp data rest free code i c had_img had_vol had_cred out
  need_docker || { rec FAIL docker "not installed"; return 1; }
  docker info >/dev/null 2>&1 || { rec FAIL docker "daemon is not running"; return 1; }
  for r in "${APPS[@]}"; do
    IFS='|' read -r id name img hp cp data rest <<<"$r"
    c="tr1qz-$id"
    docker inspect "$c" >/dev/null 2>&1 && { rec SKIP "$id" "already exists"; continue; }
    free=$(df -Pm /var/lib | awk 'NR==2{print $4}')
    [ "$free" -ge 5000 ] || { rec SKIP "$id" "low disk (${free}MB free)"; continue; }
    had_img=0; docker image inspect "$img" >/dev/null 2>&1 && had_img=1
    had_vol=0; docker volume inspect "$c" >/dev/null 2>&1 && had_vol=1
    had_cred=0; [ -e "$CRED_DIR/$id.txt" ] && had_cred=1
    if out=$(TR1QZ_PRIVATE=1 app_install "$id" 2>&1 </dev/null); then
      code=000
      case $id in
        mariadb|postgres|redis|mongo|minecraft) sleep 20 ;;
        *) for i in $(seq 1 30); do
             code=$(curl -ks -o /dev/null -m 5 -w '%{http_code}' "http://127.0.0.1:$hp"); [ "$code" != 000 ] && break
             code=$(curl -ks -o /dev/null -m 5 -w '%{http_code}' "https://127.0.0.1:$hp"); [ "$code" != 000 ] && break
             sleep 3
           done ;;
      esac
      if [ "$(docker inspect -f '{{.State.Running}} {{.RestartCount}}' "$c" 2>/dev/null)" != "true 0" ]; then rec FAIL "$id" "container keeps restarting"
      elif [[ $id =~ ^(mariadb|postgres|redis|mongo|minecraft)$ ]]; then rec PASS "$id" "container is running"
      elif [[ $code =~ ^[234] ]]; then rec PASS "$id" "HTTP $code"
      else rec FAIL "$id" "HTTP $code"; fi
      [ "$(tail -n 1 "$REPORT" | cut -c1-4)" = FAIL ] && docker logs --tail 5 "$c" 2>&1 | sed 's/^/      /' >>"$REPORT"
    else
      rec FAIL "$id" "$(tail -n 1 <<<"$out")"
    fi
    docker rm -f "$c" >/dev/null 2>&1
    [ "$had_vol" = 1 ] || docker volume rm "$c" >/dev/null 2>&1
    [ "$had_img" = 1 ] || docker image rm "$img" >/dev/null 2>&1
    [ "$had_cred" = 1 ] || rm -f "$CRED_DIR/$id.txt"
  done
}
test_ptero() {
  local url host s code
  [ -e "$PT_DIR/artisan" ] || { rec SKIP pterodactyl "not installed"; return 0; }
  url=$(sed -n 's/^APP_URL=//p' "$PT_DIR/.env" | tr -d "\"'"); host=${url#*://}; host=${host%%/*}
  for s in nginx mariadb redis-server pteroq wings; do
    if systemctl is-active --quiet "$s"; then rec PASS "$s" "service is running"; else rec FAIL "$s" "service is down"; fi
  done
  if [[ $url == https://* ]]; then
    code=$(curl -s -o /dev/null -m 10 -w '%{http_code}' --resolve "$host:443:127.0.0.1" "$url/auth/login")
    if [ "$code" = 200 ]; then rec PASS ssl "certificate OK, HTTP 200"; else rec FAIL ssl "HTTP $code"; fi
    code=$(curl -s -o /dev/null -m 10 -w '%{http_code}' "https://$host:8080/api/system")
    if [ "$code" = 401 ]; then rec PASS wings-ssl "port 8080 HTTPS is responding"; else rec FAIL wings-ssl "HTTP $code"; fi
  else
    rec FAIL ssl "panel is on HTTP (fix DNS, then run tr1qz pterodactyl)"
  fi
}
self_test() {   # self_test all|apps|ptero
  local what=${1:-all}
  [[ $what =~ ^(all|apps|ptero)$ ]] || { err "Usage: tr1qz test [all|apps|ptero]"; return 1; }
  [ "$DRY_RUN" = 1 ] && { note "(dry-run) test: $what"; return 0; }
  need_root || return 1
  ensure curl || return 1
  : >"$REPORT"
  [ "$what" = apps ] || test_ptero
  [ "$what" = ptero ] || test_apps
  echo; say "PASS $(grep -c '^PASS' "$REPORT")   FAIL $(grep -c '^FAIL' "$REPORT")   SKIP $(grep -c '^SKIP' "$REPORT")"
  note "Full report: $REPORT"
  ! grep -q '^FAIL' "$REPORT"
}

# ------------------------------ uninstall manager ---------------------------
app_installed() { have docker && docker inspect "tr1qz-$1" >/dev/null 2>&1; }
app_remove() {
  local id=$1 vol
  need_root || return 1
  app_installed "$id" || { err "App is not installed: $id"; return 1; }
  yes_no "Remove app $id?" || { warn "Cancelled"; return 0; }
  vol=$(docker inspect -f '{{range .Mounts}}{{if eq .Type "volume"}}{{.Name}} {{end}}{{end}}' "tr1qz-$id" 2>/dev/null)
  run docker rm -f "tr1qz-$id" || return 1
  if [ -n "${vol// /}" ]; then
    if yes_no "Also delete its data forever?"; then run docker volume rm $vol; rm -f "$CRED_DIR/$id.txt"
    else note "Data kept in volume: $vol"; fi
  else rm -f "$CRED_DIR/$id.txt"; fi
  good "$id removed"
}
tool_remove() {
  local t p='' gone
  for t in "${TOOLS[@]}"; do [ "${t%:*}" = "$1" ] && p=$t; done
  [ -n "$p" ] || { err "Tool not found: $1"; return 1; }
  case $1 in curl|wget|git|unzip|zip|nano|lsof|python3-venv|python3-pip) err "$1 is needed by the system or TR1QZ, not removing"; return 1 ;; esac
  case $1 in nginx|certbot) [ -e "$PT_DIR/artisan" ] && { err "$1 is used by Pterodactyl, remove the panel first"; return 1; } ;; esac
  need_root && have apt-get || return 1
  gone=$(apt-get -s remove "$1" 2>/dev/null | awk '$1=="Remv"{print $2}' | paste -sd' ' -)
  [ -n "$gone" ] || { warn "$1 is not installed"; return 0; }
  say "These packages will be removed: $gone"
  yes_no "Continue?" || { warn "Cancelled"; return 0; }
  run env DEBIAN_FRONTEND=noninteractive apt-get remove -y "$1" && good "$1 removed"
}
ptero_remove() {
  need_root || return 1
  [ -e "$PT_DIR/artisan" ] || [ -e /usr/local/bin/wings ] || { err "Pterodactyl is not installed"; return 1; }
  warn "This removes the panel, its database and Wings. A backup is saved first."
  confirm_word pterodactyl || { warn "Cancelled"; return 0; }
  [ "$DRY_RUN" = 1 ] && return 0
  local d; d="$BK_DIR/removed/pterodactyl-$(date +%Y%m%d-%H%M%S)"
  ( umask 077; mkdir -p "$d" ) || return 1
  if [ -e "$PT_DIR/artisan" ]; then
    ( umask 077; mariadb-dump --single-transaction panel >"$d/panel.sql" ) || { err "Database backup failed, nothing removed"; return 1; }
  fi
  if has_systemd; then run systemctl disable --now wings pteroq 2>/dev/null; fi
  if [ -d "$PT_DIR" ]; then run mv "$PT_DIR" "$d/panel" || return 1; fi
  [ -d /etc/pterodactyl ] && run mv /etc/pterodactyl "$d/wings-config"
  run rm -f /etc/systemd/system/wings.service /etc/systemd/system/pteroq.service /usr/local/bin/wings \
    /etc/cron.d/pterodactyl /etc/nginx/sites-enabled/pterodactyl.conf /etc/nginx/sites-available/pterodactyl.conf \
    "$CRED_DIR/pterodactyl.txt" "$PT_STATE/started" "$PT_STATE/dbpass"
  have mariadb && mariadb -e "DROP DATABASE IF EXISTS panel; DROP USER IF EXISTS 'pterodactyl'@'127.0.0.1';"
  if has_systemd; then run systemctl daemon-reload; run systemctl reload nginx; elif have nginx; then run service nginx reload; fi
  good "Pterodactyl removed. Backup: $d"
  note "Game server files stay in /var/lib/pterodactyl. PHP, Nginx, MariaDB and Docker stay installed."
}
panel_installed() {
  local r u d v p a s
  if r=$(lv_meta "$1"); then IFS='|' read -r u d v p a <<<"$r"; [ -e "$d/artisan" ]; return; fi
  s=$(svc_of "$1")
  case $s in
    d:*) have docker && docker inspect "${s#d:}" >/dev/null 2>&1 ;;
    s:*) has_systemd && systemctl cat "${s#s:}" >/dev/null 2>&1 ;;
    *) return 1 ;;
  esac
}
rm_one() { case $1 in ptero) ptero_remove ;; app) app_remove "$2" ;; panel) tk_uninstall "$2" ;; tool) tool_remove "$2" ;; bin) run rm -f "/usr/local/bin/$2" && good "$2 removed"; [ "$2" != kushofetch ] || { mkdir -p "$ETC_DIR" && : >"$ETC_DIR/no-kushofetch"; } ;; self) yes_no "Remove the tr1qz command?" && self_uninstall ;; esac; pause; }
m_uninstall() {
  local e r id name t c
  while :; do
    e=()
    { [ -e "$PT_DIR/artisan" ] || [ -e /usr/local/bin/wings ]; } && e+=("Pterodactyl + Wings::ptero")
    for r in "${APPS[@]}"; do IFS='|' read -r id name _ <<<"$r"; app_installed "$id" && e+=("App: $name::app $id"); done
    for r in "${PANELS[@]}"; do IFS='|' read -r id name _ <<<"$r"; [ "$id" != pterodactyl ] && panel_installed "$id" && e+=("Panel: $name::panel $id"); done
    for t in sshx upterm cloudflared kushofetch; do [ -x "/usr/local/bin/$t" ] && e+=("Binary: $t::bin $t"); done
    for t in "${TOOLS[@]}"; do have "${t#*:}" && e+=("Tool: ${t%:*}::tool ${t%:*}"); done
    e+=("The tr1qz command::self")
    header "Uninstall Manager (${#e[@]})"
    for c in "${!e[@]}"; do item $((c+1)) "${e[c]%%::*}"; done
    item 0 "Back"; echo
    ask "Select:" c
    { [ -z "$c" ] || [ "$c" = 0 ]; } && return 0
    [[ $c =~ ^[0-9]{1,3}$ ]] && ((10#$c>=1 && 10#$c<=${#e[@]})) && rm_one ${e[10#$c-1]##*::}
  done
}

# ----------------------------- package explorer -----------------------------
# Search the whole OS package library, then install or remove.
pkg_explore() {
  have apt-cache || { err "Needs Debian/Ubuntu"; return 1; }
  local q found=() i c p
  while :; do
    header "Package Explorer"
    ask "Search (empty to go back):" q
    [ -n "$q" ] || return 0
    mapfile -t found < <(apt-cache search --names-only -- "$q" 2>/dev/null | sort | head -40)
    [ ${#found[@]} -gt 0 ] || { warn "Nothing found (run System Update first on a new server)"; pause; continue; }
    for i in "${!found[@]}"; do item $((i+1)) "${found[i]:0:70}"; done
    ask "Number (empty to search again):" c
    [[ $c =~ ^[0-9]{1,3}$ ]] && ((10#$c>=1 && 10#$c<=${#found[@]})) || continue
    p=${found[10#$c-1]%% *}
    ask "$p: [i] install  [r] remove:" c
    need_root || { pause; continue; }
    case $c in
      i) apt_in "$p" ;;
      r) say "Will be removed: $(apt-get -s remove "$p" 2>/dev/null | awk '$1=="Remv"{print $2}' | paste -sd' ' -)"
         yes_no "Continue?" && run apt-get remove -y "$p" ;;
    esac
    pause
  done
}

# --------------------------- game servers (LinuxGSM) ------------------------
LGSM_RAW=https://raw.githubusercontent.com/GameServerManagers/LinuxGSM/master
lgsm_list() {   # lines: shortname,servername,gamename
  local f=/tmp/tr1qz-games.$(id -u).csv
  [ -s "$f" ] || curl -fsSL --proto '=https' "$LGSM_RAW/lgsm/data/serverlist.csv" -o "$f" || return 1
  tail -n +2 "$f" | cut -d, -f1-3
}
game_user() { echo "gs-$1"; }
game_install() {   # game_install <shortname>
  local id=$1 row srv name u home ver deps
  [[ $id =~ ^[a-z0-9]+$ ]] || { err "Invalid game id"; return 1; }
  row=$(lgsm_list | awk -F, -v g="$id" '$1==g'); [ -n "$row" ] || { err "Game not found: $id"; return 1; }
  IFS=, read -r _ srv name <<<"$row"; u=$(game_user "$id"); home=/home/$u
  say "${B}$name${N}  (Linux user: $u)"
  if [ "$DRY_RUN" = 1 ]; then note "(dry-run) dependencies, user $u, LinuxGSM auto-install"; return 0; fi
  need_root && have apt-get || return 1
  ver=$(. /etc/os-release; echo "$ID-$VERSION_ID")
  deps=$(curl -fsSL "$LGSM_RAW/lgsm/data/$ver.csv") || { err "LinuxGSM does not support $ver"; return 1; }
  deps=$(awk -F, -v g="$id" '$1=="all"||$1=="steamcmd"||$1==g{for(i=2;i<=NF;i++)print $i}' <<<"$deps" | tr -d '\r')
  warn "Downloads can be several GB. Auto-install also accepts the game EULA and the Steam license."
  yes_no "Install $name?" || return 0
  run dpkg --add-architecture i386
  if grep -q '^ID=ubuntu' /etc/os-release; then apt_in software-properties-common && run add-apt-repository -y multiverse; fi
  echo 'steamcmd steam/question select I AGREE' | debconf-set-selections 2>/dev/null
  echo 'steamcmd steam/license note ' | debconf-set-selections 2>/dev/null
  run apt-get update -qq
  # shellcheck disable=SC2086
  apt_in $deps || { err "Dependencies failed"; return 1; }
  id "$u" >/dev/null 2>&1 || run useradd -m -s /bin/bash "$u" || return 1
  run curl -fsSL --proto '=https' "$LGSM_RAW/linuxgsm.sh" -o "$home/linuxgsm.sh" || return 1
  run chown "$u:$u" "$home/linuxgsm.sh"; run chmod 755 "$home/linuxgsm.sh"
  [ -x "$home/$srv" ] || run su - "$u" -c "./linuxgsm.sh $srv" || return 1
  run su - "$u" -c "./$srv auto-install" || { err "Game install failed, see the messages above"; return 1; }
  run su - "$u" -c "./$srv start" && good "$name started"
  note "Manage: Game Servers > Manage installed"
}
game_search() {
  local q found=() i c
  ask "Game name (empty lists all):" q
  mapfile -t found < <(lgsm_list | grep -i -F -- "$q")
  [ ${#found[@]} -gt 0 ] || { err "Nothing found (or the list could not be downloaded)"; pause; return; }
  for i in "${!found[@]}"; do item $((i+1)) "${found[i]##*,}"; done
  ask "Number to install (empty to go back):" c
  [[ $c =~ ^[0-9]{1,3}$ ]] && ((10#$c>=1 && 10#$c<=${#found[@]})) || return 0
  game_install "${found[10#$c-1]%%,*}"; pause
}
game_manage() {
  need_root || { pause; return; }
  local h users=() i c u id srv a
  for h in /home/gs-*; do [ -d "$h" ] && users+=("${h##*/}"); done
  [ ${#users[@]} -gt 0 ] || { warn "No game servers installed"; pause; return; }
  for i in "${!users[@]}"; do item $((i+1)) "${users[i]#gs-}"; done
  ask "Server:" c; [[ $c =~ ^[0-9]{1,3}$ ]] && ((10#$c>=1 && 10#$c<=${#users[@]})) || return 0
  u=${users[10#$c-1]}; id=${u#gs-}; srv=$(lgsm_list | awk -F, -v g="$id" '$1==g{print $2}')
  ask "[1] start [2] stop [3] restart [4] details [5] update [6] DELETE:" a
  case $a in
    1) run su - "$u" -c "./$srv start" ;;
    2) run su - "$u" -c "./$srv stop" ;;
    3) run su - "$u" -c "./$srv restart" ;;
    4) run su - "$u" -c "./$srv details" ;;
    5) run su - "$u" -c "./$srv update" ;;
    6) confirm_word "$id" && { su - "$u" -c "./$srv stop" >/dev/null 2>&1; pkill -u "$u"; sleep 2; run userdel -r "$u" && good "Deleted"; } ;;
  esac
  pause
}
m_games() { menu "Game Servers (LinuxGSM, free)" "Search and install::game_search" "Manage installed::game_manage"; }

# ------------------------------- extra features -----------------------------
export PATH="$PATH:/usr/games"
PACKS=(
"Essentials|htop btop ncdu tmux git curl wget nano unzip zip jq tree"
"Security|fail2ban ufw lynis rkhunter age"
"Network|net-tools dnsutils mtr-tiny nmap iperf3 iftop nload bmon"
"Developer|git gh git-lfs build-essential python3-pip python3-venv pipx jq sqlite3 shellcheck"
"Backup|rsync rclone restic borgbackup duplicity"
"Terminal Games|bastet nudoku ninvaders greed moon-buggy nethack-console cmatrix"
)
pack_install() {
  local name=${PACKS[$1]%%|*} list=${PACKS[$1]#*|} t bad=()
  say "$name: $list"
  yes_no "Install this pack?" || return 0
  [ "$DRY_RUN" = 1 ] || { need_root && run apt-get update -qq; } || { pause; return; }
  for t in $list; do tool_install "$t" || bad+=("$t"); done
  say "Done. Failed: ${#bad[@]} ${bad[*]}"
  [ "$name" != Security ] || note "Nothing is enabled yet. Use Security Center to turn on the firewall and Fail2ban."
  pause
}
m_packs() {
  local e=() i
  for i in "${!PACKS[@]}"; do e+=("${PACKS[i]%%|*} Pack::pack_install $i"); done
  menu "Quick Setup Packs" "${e[@]}"
}

doctor() {
  header "Server Doctor"
  local bad=0 v s
  chk() { if [ "$1" = 0 ]; then good "$2"; else warn "$2  →  $3"; bad=$((bad+1)); fi; }
  v=$(df -P / | awk 'NR==2{print $5+0}');                  chk $((v>=90)) "Disk ${v}% used" "run Safe Cleanup"
  v=$(free | awk '/^Mem:/{printf "%d",($2-$7)*100/$2}');   chk $((v>=90)) "RAM ${v}% used" "add swap or stop apps"
  v=$(free -m | awk '/^Swap:/{print $2}');                 chk $((v==0)) "Swap ${v} MB" "use Swap Manager"
  getent hosts github.com >/dev/null 2>&1;                 chk $? "DNS lookup" "check /etc/resolv.conf"
  curl -fsS -m 8 -o /dev/null https://github.com;          chk $? "Internet (HTTPS)" "check network or firewall"
  [ ! -f /var/run/reboot-required ];                       chk $? "Reboot status" "reboot is needed"
  if has_systemd; then
    s=$(systemctl --failed --no-legend --plain 2>/dev/null | awk '{print $1}' | paste -sd' ' -)
    [ -z "$s" ]; chk $? "Services" "failed: $s"
  fi
  if have dpkg; then [ -z "$(dpkg --audit 2>/dev/null)" ]; chk $? "Packages" "use Fix Broken APT"; fi
  if have docker; then
    s=$(docker ps -a --filter status=restarting --filter status=exited --format '{{.Names}}' 2>/dev/null | paste -sd' ' -)
    [ -z "$s" ]; chk $? "Containers" "not running: $s"
  fi
  echo; say "Problems found: $bad"
}
doctor_one() { doctor; pause; }

search_all() {
  local q found=() cmds=() r id name t i c
  header "Search Everything"
  ask "Search:" q; [ -n "$q" ] || return 0
  q=${q,,}
  for r in "${PANELS[@]}"; do IFS='|' read -r id name _ <<<"$r"; [[ "$id ${name,,}" == *"$q"* ]] && { found+=("Panel: $name"); cmds+=("toolkit $id"); }; done
  for r in "${APPS[@]}"; do IFS='|' read -r id name _ <<<"$r"; [[ "$id ${name,,}" == *"$q"* ]] && { found+=("App: $name"); cmds+=("app_one $id"); }; done
  for t in "${TOOLS[@]}"; do [[ ${t%:*} == *"$q"* ]] && { found+=("Tool: ${t%:*}"); cmds+=("tool_one ${t%:*}"); }; done
  [ ${#found[@]} -gt 0 ] || { warn "Nothing found. Try Package Explorer or Game Hosting."; pause; return; }
  for i in "${!found[@]}"; do item $((i+1)) "${found[i]}"; done
  ask "Number (empty to go back):" c
  [[ $c =~ ^[0-9]{1,3}$ ]] && ((10#$c>=1 && 10#$c<=${#found[@]})) && ${cmds[10#$c-1]}
  return 0
}

self_update() {
  need_root || return 1
  local tmp new
  tmp=$(mktemp) || return 1
  curl -fsSL --proto '=https' "$SELF_URL" -o "$tmp" && bash -n "$tmp" || { rm -f "$tmp"; err "Download failed"; return 1; }
  new=$(sed -n 's/^TR_VERSION="\([0-9.]*\)"$/\1/p' "$tmp")
  if [ -z "$new" ]; then err "Downloaded file is not TR1QZ"
  elif [ "$new" = "$TR_VERSION" ]; then good "Already up to date (v$TR_VERSION)"
  elif [ "$(printf '%s\n%s\n' "$new" "$TR_VERSION" | sort -V | tail -1)" = "$TR_VERSION" ]; then warn "GitHub has an older version (v$new), keeping v$TR_VERSION"
  elif yes_no "Update v$TR_VERSION → v$new?"; then run install -m 755 "$tmp" "$BIN" && good "Updated. Run: tr1qz"; fi
  rm -f "$tmp"
}
update_one() { self_update; pause; }

# ---------------------------------- spinner ---------------------------------
spin() {   # spin "message" command... ; output goes to a log, shown on failure
  local msg=$1; shift
  local out pid rc i=0 t=$SECONDS f='⠋⠙⠹⠸⠼⠴⠦⠧⠇⠏'
  out=$(mktemp) || return 1
  "$@" >"$out" 2>&1 </dev/null & pid=$!
  if [ -t 1 ] && [ "$NO_ANIM" != 1 ]; then
    while kill -0 "$pid" 2>/dev/null; do
      printf '\r  %s%s%s %s %s%ss%s\e[K' "$C4" "${f:i%10:1}" "$N" "$msg" "$DIM" $((SECONDS-t)) "$N"
      i=$((i+1)); sleep 0.09
    done
    printf '\r\e[K'
  fi
  wait "$pid"; rc=$?
  log "SPIN rc=$rc $msg"
  [ $rc -eq 0 ] || tail -n 12 "$out" | sed 's/^/    /'
  rm -f "$out"; return $rc
}
gauge() {   # gauge label percent
  local p=$2 n col=$OK
  [ "$p" -ge 70 ] && col=$WARN; [ "$p" -ge 90 ] && col=$C4
  n=$((p/10)); [ $n -gt 10 ] && n=10
  printf '%s%s%s %s%s%s%s%s %s%3d%%%s' "$DIM" "$1" "$N" "$col" "$(rep '■' $n)" "$C1" "$(rep '■' $((10-n)))" "$N" "$TX" "$p" "$N"
}
status_bar() {
  local m d
  m=$(awk '/^MemTotal/{t=$2} /^MemAvailable/{a=$2} END{if(t)printf "%d",(t-a)*100/t; else print 0}' /proc/meminfo 2>/dev/null)
  d=$(df -P / 2>/dev/null | awk 'NR==2{print $5+0}')
  printf '  '; gauge RAM "${m:-0}"; printf '   '; gauge DISK "${d:-0}"
  [ "$(cols)" -ge 72 ] && printf '   %sLOAD %s%s%s' "$DIM" "$TX" "$(cut -d' ' -f1 /proc/loadavg 2>/dev/null)" "$N"
  printf '\n'
}

# --------------------------------- SSH center -------------------------------
SSH_PORTS_CONF=/etc/ssh/sshd_config.d/10-tr1qz-ports.conf
SSH_HOSTS=/etc/tr1qz/ssh-hosts
sshd_bin() { command -v sshd || echo /usr/sbin/sshd; }
ssh_apply() {
  if has_systemd; then
    run systemctl daemon-reload
    if systemctl is-active --quiet ssh.socket; then run systemctl restart ssh.socket; else run systemctl reload-or-restart ssh 2>/dev/null || run systemctl reload-or-restart sshd; fi
  else run service ssh restart; fi
}
s_install() { need_root && apt_in openssh-server openssh-client && { has_systemd && run systemctl enable --now ssh || run service ssh start; }; pause; }
s_status() {
  say "Ports: $(ssh_ports | paste -sd' ' -)"
  "$(sshd_bin)" -T 2>/dev/null | grep -E '^(permitrootlogin|passwordauthentication|pubkeyauthentication) ' | sed 's/^/    /'
  say "Logged in now:"; who | sed 's/^/    /'; pause
}
ssh_write_ports() {   # ssh_write_ports <port...> ; validates and rolls back
  local old='' main p had=0
  [ -f "$SSH_PORTS_CONF" ] && { old=$(cat "$SSH_PORTS_CONF"); had=1; }
  grep -qE '^\s*Include\s+/etc/ssh/sshd_config\.d/' /etc/ssh/sshd_config || { err "sshd_config does not read drop-in files"; return 1; }
  main=$(awk 'tolower($1)=="port"{print $2}' /etc/ssh/sshd_config)
  : >"$SSH_PORTS_CONF"
  for p in "$@"; do grep -qxF "$p" <<<"$main" || echo "Port $p" >>"$SSH_PORTS_CONF"; done
  mkdir -p /run/sshd
  if ! "$(sshd_bin)" -t; then
    if [ $had = 1 ]; then echo "$old" >"$SSH_PORTS_CONF"; else rm -f "$SSH_PORTS_CONF"; fi
    err "Config test failed, change reverted"; return 1
  fi
  ssh_apply
}
s_port_add() {
  need_root || return 1
  local p; ask "Extra SSH port (1-65535):" p
  [[ $p =~ ^[1-9][0-9]{0,4}$ ]] && ((p<=65535)) || { err "Invalid port"; pause; return; }
  port_busy "$p" && { err "Port $p is already in use"; pause; return; }
  [ "$DRY_RUN" = 1 ] && return 0
  fw_allow "$p"
  ssh_write_ports $(ssh_ports) "$p" && good "SSH now also listens on $p. Old ports still work."
  note "Open $p in your VPS provider firewall too, and test it before removing an old port."; pause
}
s_port_remove() {
  need_root || return 1
  local p keep=() x
  say "Current ports: $(ssh_ports | paste -sd' ' -)"
  ask "Port to remove:" p
  ssh_ports | grep -qxF "$p" || { err "Not an SSH port"; pause; return; }
  for x in $(ssh_ports); do [ "$x" = "$p" ] || keep+=("$x"); done
  [ ${#keep[@]} -gt 0 ] || { err "This is the only port, not removing"; pause; return; }
  awk 'tolower($1)=="port"{print $2}' /etc/ssh/sshd_config | grep -qxF "$p" && { err "Port $p is set in /etc/ssh/sshd_config, edit that line yourself"; pause; return; }
  warn "Make sure you can log in on: ${keep[*]}"
  yes_no "Remove port $p?" && ssh_write_ports "${keep[@]}" && good "Port $p removed"; pause
}
s_keys() { local f=${HOME:-/root}/.ssh/authorized_keys; [ -s "$f" ] && awk '{printf "  %d) %s %s\n",NR,$1,$NF}' "$f" || warn "No authorized keys"; pause; }
s_key_del() {
  local f=${HOME:-/root}/.ssh/authorized_keys n
  [ -s "$f" ] || { warn "No authorized keys"; pause; return; }
  awk '{printf "  %d) %s %s\n",NR,$1,$NF}' "$f"
  ask "Number to delete:" n; [[ $n =~ ^[1-9][0-9]*$ ]] && ((n<=$(wc -l <"$f"))) || return 0
  warn "If this is your only key and password login is off, you will be locked out."
  yes_no "Delete key $n?" || return 0
  cp "$f" "$f.bak" && sed -i "${n}d" "$f" && good "Deleted (old file: $f.bak)"; pause
}
s_key_gen() {
  local d=${HOME:-/root}/.ssh f
  ask "Key file name [id_ed25519]:" f; f=${f:-id_ed25519}
  [[ $f =~ ^[A-Za-z0-9._-]+$ ]] || return 0
  [ ! -e "$d/$f" ] || { warn "$d/$f already exists"; cat "$d/$f.pub"; pause; return; }
  mkdir -p "$d" && chmod 700 "$d" && ssh-keygen -q -t ed25519 -N '' -f "$d/$f" && { good "Created $d/$f"; cat "$d/$f.pub"; }; pause
}
s_key_github() {
  local u t n d=${HOME:-/root}/.ssh k
  ask "GitHub username:" u; [[ $u =~ ^[A-Za-z0-9-]+$ ]] || return 0
  t=$(curl -fsSL --proto '=https' "https://github.com/$u.keys") || { err "Could not download keys"; pause; return; }
  n=$(grep -cE '^(ssh|ecdsa|sk)-' <<<"$t")
  [ "$n" -gt 0 ] || { warn "$u has no public keys"; pause; return; }
  warn "The owner of GitHub account $u will be able to log in here ($n keys)."
  yes_no "Add them?" || return 0
  mkdir -p "$d"; chmod 700 "$d"; touch "$d/authorized_keys"; chmod 600 "$d/authorized_keys"
  while IFS= read -r k; do grep -qxF "$k" "$d/authorized_keys" || printf '%s\n' "$k" >>"$d/authorized_keys"; done <<<"$t"
  good "Keys added"; pause
}
s_sessions() {
  who; local t; ask "Terminal to disconnect, e.g. pts/1 (empty to go back):" t
  [[ $t =~ ^(pts/|tty)[0-9]+$ ]] || return 0
  need_root && yes_no "Disconnect $t?" && run pkill -KILL -t "$t"; pause
}
s_logins() { say "Recent logins:"; last -n 15 2>/dev/null; say "Failed attempts:"; { journalctl -u ssh -n 500 --no-pager 2>/dev/null || cat /var/log/auth.log 2>/dev/null; } | grep -i 'failed password' | tail -15; pause; }

ssh_target() { ask "Server (user@host):" T; [[ $T =~ ^[A-Za-z0-9._-]+@[A-Za-z0-9._:-]+$ ]] || { err "Use user@host"; return 1; }; ask "SSH port [22]:" P; P=${P:-22}; [[ $P =~ ^[0-9]+$ ]]; }
s_tunnel() {   # s_tunnel L|R|D
  local T P a b
  ssh_target || { pause; return; }
  if [ "$1" = D ]; then
    ask "Local SOCKS port [1080]:" a; a=${a:-1080}; [[ $a =~ ^[0-9]+$ ]] || return 0
    run ssh -f -N -D "127.0.0.1:$a" -o ExitOnForwardFailure=yes -p "$P" "$T" && good "SOCKS5 proxy on 127.0.0.1:$a"
  else
    ask "$([ "$1" = L ] && echo 'Local port here' || echo 'Port to open on the server'):" a
    ask "$([ "$1" = L ] && echo 'Port on the server' || echo 'Local port to share'):" b
    [[ $a =~ ^[0-9]+$ && $b =~ ^[0-9]+$ ]] || return 0
    run ssh -f -N "-$1" "$a:127.0.0.1:$b" -o ExitOnForwardFailure=yes -p "$P" "$T" && good "Tunnel is running"
  fi
  pause
}
s_tunnels() {
  pgrep -af '^ssh -f -N' || { warn "No tunnels running"; pause; return; }
  local p; ask "PID to stop (empty to go back):" p
  [[ $p =~ ^[0-9]+$ ]] && pgrep -f '^ssh -f -N' | grep -qx "$p" && run kill "$p"; pause
}
s_host_add() {
  need_root || return 1
  local T P n; ask "Short name:" n; [[ $n =~ ^[A-Za-z0-9_-]+$ ]] || return 0
  ssh_target || { pause; return; }
  mkdir -p "$(dirname "$SSH_HOSTS")"; echo "$n $T $P" >>"$SSH_HOSTS"; good "Saved"; pause
}
s_host_use() {   # s_host_use connect|copy|sftp|delete
  [ -s "$SSH_HOSTS" ] || { warn "No saved servers"; pause; return; }
  local c n T P
  awk '{printf "  %d) %-14s %s:%s\n",NR,$1,$2,$3}' "$SSH_HOSTS"
  ask "Number:" c; [[ $c =~ ^[1-9][0-9]*$ ]] || return 0
  read -r n T P < <(sed -n "${c}p" "$SSH_HOSTS"); [ -n "$T" ] || return 0
  case $1 in
    connect) run ssh -p "$P" "$T" ;;
    copy) run ssh-copy-id -p "$P" "$T" ;;
    sftp) run sftp -P "$P" "$T" ;;
    delete) yes_no "Delete $n?" && sed -i "${c}d" "$SSH_HOSTS" ;;
  esac
  pause
}
m_ssh() {
  menu "SSH Center" \
    "#SSH SERVER" "Status~Ports and login rules::s_status" "Install or Repair OpenSSH::s_install" "Add SSH Port::s_port_add" \
    "Remove SSH Port::s_port_remove" "Key-only Login~Turn off passwords::ssh_harden" "Active Sessions::s_sessions" "Login History::s_logins" \
    "#SSH KEYS" "List Keys::s_keys" "Paste a Public Key::x_key" "Import Keys from GitHub::s_key_github" "Generate Key Pair::s_key_gen" "Delete a Key::s_key_del" \
    "#CONNECT TO OTHER SERVERS" "Save a Server::s_host_add" "Connect::s_host_use connect" "Copy My Key There::s_host_use copy" "SFTP Files::s_host_use sftp" "Delete Saved::s_host_use delete" \
    "#TUNNELS" "Local Forward::s_tunnel L" "Remote Forward::s_tunnel R" "SOCKS Proxy::s_tunnel D" "Running Tunnels::s_tunnels" \
    "#SHARE THIS SERVER" "SSHX~Web terminal link::t_sshx" "Upterm~SSH share link::t_upterm" "tmate~Background share::t_tmate" "Stop tmate::t_tmate_stop" \
    "ttyd~Browser terminal::t_ttyd" "Tailscale SSH::t_tailscale" "Cloudflare Tunnel::t_cloudflared"
}

# ------------------------------ website manager ------------------------------
SITE_AV=/etc/nginx/sites-available
SITE_EN=/etc/nginx/sites-enabled
SITE_ROOT=/var/www/sites
valid_domain() { [[ $1 =~ ^[A-Za-z0-9]([A-Za-z0-9-]*[A-Za-z0-9])?(\.[A-Za-z0-9]([A-Za-z0-9-]*[A-Za-z0-9])?)+$ ]]; }
nginx_apply() {
  run nginx -t || return 1
  if has_systemd; then run systemctl reload-or-restart nginx
  elif pgrep -x nginx >/dev/null 2>&1; then run nginx -s reload
  else run service nginx start; fi
}
site_write() {   # site_write <domain> <server-body>
  local f="$SITE_AV/tr1qz-site-$1.conf" v6=''
  [ -e "$f" ] && { err "This domain already exists"; return 1; }
  [ -s /proc/net/if_inet6 ] && v6='    listen [::]:80;'
  [ "$DRY_RUN" = 1 ] && { note "(dry-run) would write $f"; return 0; }
  printf 'server {\n    listen 80;\n%s\n    server_name %s;\n%s\n}\n' "$v6" "$1" "$2" >"$f"
  ln -sfn "$f" "$SITE_EN/tr1qz-site-$1.conf"
  if ! nginx_apply; then
    rm -f "$SITE_EN/tr1qz-site-$1.conf" "$SITE_AV/tr1qz-site-$1.conf"
    err "Nginx rejected the config, change reverted"; return 1
  fi
  fw_allow 80
  good "Site ready: http://$1  (point the domain DNS to this server)"
}
site_proxy() {
  need_root && ensure nginx || return 1
  local d p body
  ask "Domain:" d; valid_domain "$d" || { err "Invalid domain"; return 1; }
  ask "Which port is the app on:" p
  [[ $p =~ ^[1-9][0-9]{0,4}$ ]] && ((p<=65535)) || { err "Invalid port"; return 1; }
  # shellcheck disable=SC2016
  body=$(printf '    location / {\n        proxy_pass http://127.0.0.1:%s;\n        proxy_http_version 1.1;\n        proxy_set_header Host $host;\n        proxy_set_header X-Real-IP $remote_addr;\n        proxy_set_header X-Forwarded-For $proxy_add_x_forwarded_for;\n        proxy_set_header X-Forwarded-Proto $scheme;\n        proxy_set_header Upgrade $http_upgrade;\n        proxy_set_header Connection "upgrade";\n    }' "$p")
  site_write "$d" "$body" || return 1
  pause
}
site_static() {
  need_root && ensure nginx || return 1
  local d r body; ask "Domain:" d; valid_domain "$d" || { err "Invalid domain"; return 1; }
  r="$SITE_ROOT/$d"
  if [ "$DRY_RUN" != 1 ]; then
    mkdir -p "$r" || return 1
    [ -e "$r/index.html" ] || printf '<!doctype html><meta charset="utf-8"><title>%s</title><h1>%s is live</h1>\n' "$d" "$d" >"$r/index.html"
  fi
  # shellcheck disable=SC2016
  body=$(printf '    root %s;\n    index index.html;\n    location / { try_files $uri $uri/ =404; }' "$r")
  site_write "$d" "$body" || return 1
  note "Put your files in: $r"; pause
}
site_list() {
  local f n=0
  for f in "$SITE_AV"/tr1qz-site-*.conf; do
    [ -e "$f" ] || continue; n=$((n+1)); f=${f##*/tr1qz-site-}; say "${f%.conf}"
  done
  [ $n -gt 0 ] || note "No sites yet"; pause
}
site_ssl() {
  need_root || return 1
  local d; ask "Domain:" d; valid_domain "$d" || { err "Invalid domain"; return 1; }
  [ "$DRY_RUN" = 1 ] || [ -e "$SITE_AV/tr1qz-site-$d.conf" ] || { err "No such TR1QZ site"; return 1; }
  pkg certbot python3-certbot-nginx && run certbot --nginx -d "$d" && fw_allow 443 || return 1
  pause
}
site_remove() {
  need_root || return 1
  local d; ask "Domain to remove:" d; valid_domain "$d" || { err "Invalid domain"; return 1; }
  [ -e "$SITE_AV/tr1qz-site-$d.conf" ] || { err "No such TR1QZ site"; return 1; }
  yes_no "Remove $d? (website files are kept)" || return 0
  run rm -f "$SITE_EN/tr1qz-site-$d.conf" "$SITE_AV/tr1qz-site-$d.conf" && nginx_apply && good "Removed"; pause
}
m_sites() {
  menu "Website Manager" "Reverse Proxy~Domain to app port::site_proxy" "Static Website::site_static" \
    "Free SSL::site_ssl" "Site List::site_list" "Remove a Site::site_remove"
}

# ------------------------------ database manager -----------------------------
db_ready() {
  need_root || return 1
  have mariadb || pkg mariadb-server || return 1
  [ "$DRY_RUN" = 1 ] && return 0
  mariadb -e 'SELECT 1' >/dev/null 2>&1 || svc_up mariadb
  mariadb -e 'SELECT 1' >/dev/null 2>&1 || { err "The database server does not start"; return 1; }
}
db_ask() {   # sets DBN to a safe, non-system name
  ask "Database name:" DBN
  [[ $DBN =~ ^[a-z][a-z0-9_]{0,30}$ ]] || { err "Use a-z, 0-9 and _"; return 1; }
  case $DBN in mysql|sys|information_schema|performance_schema|root|mariadb) err "That is a system name"; return 1 ;; esac
}
db_exists() { [ -n "$(mariadb -N -e "SHOW DATABASES LIKE '${1//_/\\_}'" 2>/dev/null)" ]; }
db_list() { db_ready || return 1; run mariadb -e 'SHOW DATABASES'; pause; }
db_create() {
  db_ready && db_ask || return 1
  [ "$DRY_RUN" = 1 ] && { note "(dry-run) would create database and user $DBN"; return 0; }
  # never reset the password of something that already exists
  if db_exists "$DBN" || [ "$(mariadb -N -e "SELECT COUNT(*) FROM mysql.user WHERE user='$DBN'")" != 0 ]; then
    err "A database or user with this name already exists"; return 1
  fi
  make_db "$DBN" || { err "Not created"; return 1; }
  save_cred "db-$DBN" "Database: $DBN" "User: $DBN" "Host: 127.0.0.1" "Password: $DB_PASS"
  good "Database and user created: $DBN"; pause
}
db_dump() {   # db_dump <name> : encrypted archive in the backup vault
  local d rc=1
  bk_setup || return 1
  d=$(mktemp -d "$BK_DIR/.db.XXXXXX") || return 1
  if mariadb-dump --single-transaction "$1" >"${d:?}/dump.sql"; then BK_TAG="db-$1" bk_create "${d:?}/dump.sql"; rc=$?
  else err "Dump failed"; fi
  rm -f "${d:?}/dump.sql"; rmdir "${d:?}"; return $rc
}
db_backup() {
  db_ready && db_ask || return 1
  [ "$DRY_RUN" = 1 ] && { note "(dry-run) would back up $DBN"; return 0; }
  db_exists "$DBN" || { err "No such database"; return 1; }
  db_dump "$DBN" || return 1; pause
}
db_drop() {
  db_ready && db_ask || return 1
  [ "$DRY_RUN" = 1 ] && { note "(dry-run) would back up and delete $DBN"; return 0; }
  db_exists "$DBN" || { err "No such database"; return 1; }
  confirm_word "$DBN" || { warn "Cancelled"; return 0; }
  db_dump "$DBN" || { err "Backup failed, so nothing was deleted"; return 1; }
  mariadb -e "DROP DATABASE \`$DBN\`; DROP USER IF EXISTS '$DBN'@'127.0.0.1';" && good "Deleted (a backup was saved)"; pause
}
m_database() {
  menu "Database Manager" "List::db_list" "New Database and User::db_create" \
    "Backup (encrypted)::db_backup" "Delete~Backs up first::db_drop"
}

# ------------------------------- offline bundle ------------------------------
# Official release binaries in one file, to set up servers without downloading again.
BUNDLE_FILES="cloudflared wings docker-compose yt-dlp ttyd upterm.tgz"
bundle_arch() { case $(uname -m) in x86_64|amd64) echo amd64 ;; aarch64|arm64) echo arm64 ;; *) return 1 ;; esac; }
bundle_url() {   # bundle_url <name> <amd64|arm64>
  local m=x86_64 y=yt-dlp_linux gh=https://github.com
  [ "$2" = arm64 ] && { m=aarch64; y=yt-dlp_linux_aarch64; }
  case $1 in
    cloudflared)    echo "$gh/cloudflare/cloudflared/releases/latest/download/cloudflared-linux-$2" ;;
    wings)          echo "$gh/pterodactyl/wings/releases/latest/download/wings_linux_$2" ;;
    docker-compose) echo "$gh/docker/compose/releases/latest/download/docker-compose-linux-$m" ;;
    yt-dlp)         echo "$gh/yt-dlp/yt-dlp/releases/latest/download/$y" ;;
    ttyd)           echo "$gh/tsl0922/ttyd/releases/latest/download/ttyd.$m" ;;
    upterm.tgz)     echo "$gh/owenthereal/upterm/releases/latest/download/upterm_linux_$2.tar.gz" ;;
    *) return 1 ;;
  esac
}
bundle_make() {
  local a d f out rc=0
  a=$(bundle_arch) || { err "Unsupported CPU"; return 1; }
  out=${1:-/root/tr1qz-offline-$a.tar}
  if [ "$DRY_RUN" = 1 ]; then for f in $BUNDLE_FILES; do note "(dry-run) $(bundle_url "$f" "$a")"; done; return 0; fi
  need_root && ensure curl || return 1
  d=$(mktemp -d /var/tmp/tr1qz-bundle.XXXXXX) || return 1
  for f in $BUNDLE_FILES; do
    say "Downloading $f"
    try3 curl -fsSL --proto '=https' --tlsv1.2 "$(bundle_url "$f" "$a")" -o "${d:?}/$f" || { err "Download failed: $f"; rc=1; break; }
  done
  # shellcheck disable=SC2086
  if [ $rc = 0 ]; then
    ( cd "${d:?}" && sha256sum $BUNDLE_FILES >SHA256SUMS && tar -cf "$out" $BUNDLE_FILES SHA256SUMS ) || rc=1
  fi
  for f in $BUNDLE_FILES SHA256SUMS; do rm -f "${d:?}/$f"; done; rmdir "${d:?}"
  [ $rc = 0 ] || return 1
  good "Bundle ready: $out  ($(du -h "$out" | cut -f1))"
}
bundle_install() {   # bundle_install [file]
  local file=${1:-} d f rc=0
  [ -n "$file" ] || ask "Path to the bundle file:" file
  [ -f "$file" ] || { err "File not found"; return 1; }
  [ "$DRY_RUN" = 1 ] && { note "(dry-run) would install the tools from $file"; return 0; }
  need_root || return 1
  warn "Only install a bundle you made yourself. The checksums find damage, not tampering."
  yes_no "Install it?" || return 0
  d=$(mktemp -d /var/tmp/tr1qz-bundle.XXXXXX) || return 1
  # only the expected names are extracted
  # shellcheck disable=SC2086
  if tar -xf "$file" -C "${d:?}" $BUNDLE_FILES SHA256SUMS && ( cd "${d:?}" && sha256sum -c --quiet SHA256SUMS ); then
    for f in $BUNDLE_FILES; do
      [ "$f" = upterm.tgz ] && continue
      if have "$f"; then note "$f is already installed, keeping it"
      else install -m 755 "${d:?}/$f" "/usr/local/bin/$f" && good "$f installed" || rc=1; fi
    done
    if have upterm; then note "upterm is already installed, keeping it"
    else tar -xzf "${d:?}/upterm.tgz" -C "${d:?}" upterm && install -m 755 "${d:?}/upterm" /usr/local/bin/upterm && good "upterm installed" || rc=1; fi
  else err "The bundle is damaged or not a TR1QZ bundle"; rc=1; fi
  for f in $BUNDLE_FILES SHA256SUMS upterm; do rm -f "${d:?}/$f"; done; rmdir "${d:?}"
  return $rc
}
bundle_make_one() { bundle_make && pause; }
bundle_install_one() { bundle_install && pause; }
m_bundle() {
  menu "Offline Bundle" "Build~Download tools into one file::bundle_make_one" "Install from a bundle::bundle_install_one"
}

# -------------------------------- kushofetch ---------------------------------
KF_EMBED=1.1.0
KF_BIN=/usr/local/bin/kushofetch
kushofetch_code() {
cat <<'KUSHO_EOF'
#!/usr/bin/env bash
# kushofetch - lightweight, honest system and VPS information. Pure bash + /proc.
KF_VERSION="1.1.0"
export LC_ALL=C
shopt -s nullglob

usage() {
  cat <<EOF
kushofetch $KF_VERSION
  kushofetch              full report
  kushofetch -s, --short  the important lines only
  kushofetch --net        also show public IP, provider and location (asks ipinfo.io)
  kushofetch --expose     check for fake specs and measure real CPU, RAM, disk
  kushofetch --ramtest=MB  with --expose: really allocate this much RAM
  kushofetch --json       machine readable output
  kushofetch --no-logo    no logo
  kushofetch --no-color   no colour
  kushofetch -v | -h      version / help
EOF
}

SHORT=0 NET=0 JSON=0 LOGO=1 COLOR=1 EXPOSE=0 RAMTEST=0
for a in "$@"; do
  case $a in
    -s|--short) SHORT=1 ;;
    --net) NET=1 ;;
    --expose) EXPOSE=1; NET=1 ;;
    --ramtest=[1-9]*) RAMTEST=${a#*=}; [[ $RAMTEST =~ ^[0-9]{1,6}$ ]] || { echo "bad size" >&2; exit 1; }; EXPOSE=1; NET=1 ;;
    --json) JSON=1 ;;
    --no-logo) LOGO=0 ;;
    --no-color) COLOR=0 ;;
    -v|--version) echo "kushofetch $KF_VERSION"; exit 0 ;;
    -h|--help) usage; exit 0 ;;
    *) echo "unknown option: $a" >&2; usage >&2; exit 1 ;;
  esac
done
[ -t 1 ] && [ -z "${NO_COLOR:-}" ] || COLOR=0

ROWS=()   # section|key|value|short(1/0)
add() { local v=${3//[[:cntrl:]]/}; v=${v//|//}; v=${v#"${v%%[![:space:]]*}"}; v=${v%"${v##*[![:space:]]}"}; [ -n "$v" ] && ROWS+=("$1|$2|$v|${4:-0}"); }
have() { command -v "$1" >/dev/null 2>&1; }
rd() { [ -r "$1" ] && IFS= read -r REPLY 2>/dev/null <"$1" && [ -n "$REPLY" ]; }
human() {   # human <KiB>
  local k=$1
  if ((k >= 1073741824)); then printf '%d.%d TiB' $((k/1073741824)) $(((k%1073741824)*10/1073741824))
  elif ((k >= 1048576)); then printf '%d.%d GiB' $((k/1048576)) $(((k%1048576)*10/1048576))
  elif ((k >= 1024)); then printf '%d MiB' $((k/1024))
  else printf '%d KiB' "$k"; fi
}
bar() {   # bar <percent>
  local p=$1 i s=''
  ((p > 100)) && p=100
  for ((i=0; i<10; i++)); do if ((i < (p+5)/10)); then s+='#'; else s+='.'; fi; done
  printf '[%s] %d%%' "$s" "$p"
}

# ------------------------------------ system ---------------------------------
sys_info() {
  local os='' up d h m k v
  if [ -r /etc/os-release ]; then
    while IFS='=' read -r k v; do [ "$k" = PRETTY_NAME ] && os=${v//\"/}; done </etc/os-release
  fi
  add System OS "${os:-$(uname -s)}" 1
  rd /proc/sys/kernel/osrelease && add System Kernel "$REPLY" 1
  add System Arch "$(uname -m)"
  rd /proc/sys/kernel/hostname && add System Hostname "$REPLY" 1
  if rd /proc/uptime; then
    up=${REPLY%%.*}; d=$((up/86400)); h=$((up%86400/3600)); m=$((up%3600/60))
    add System Uptime "${d}d ${h}h ${m}m" 1
  fi
  if [ -r /proc/1/comm ]; then rd /proc/1/comm && add System Init "$REPLY"; fi
  add System Shell "${SHELL##*/}"
  add System Terminal "${TERM:-}"
  local n=''
  if [ -r /var/lib/dpkg/status ]; then n="$(grep -c '^Status: install ok installed' /var/lib/dpkg/status) (dpkg)"
  elif [ -r /lib/apk/db/installed ]; then n="$(grep -c '^P:' /lib/apk/db/installed) (apk)"
  elif have rpm; then local l; mapfile -t l < <(rpm -qa 2>/dev/null); n="${#l[@]} (rpm)"
  elif [ -d /var/lib/pacman/local ]; then local p=(/var/lib/pacman/local/*/); n="${#p[@]} (pacman)"
  fi
  add System Packages "$n"
  [ -e /etc/timezone ] && rd /etc/timezone && add System Timezone "$REPLY"
}

# --------------------------- host / virtualisation ---------------------------
VIRT=none CPU_MODEL='' STEAL_BOOT=0
detect_virt() {
  local v='' vendor='' product=''
  if have systemd-detect-virt; then v=$(systemd-detect-virt 2>/dev/null); fi
  rd /sys/class/dmi/id/sys_vendor && vendor=$REPLY
  rd /sys/class/dmi/id/product_name && product=$REPLY
  if [ -z "$v" ] || [ "$v" = none ]; then
    if [ -e /.dockerenv ]; then v=docker
    elif [ -e /proc/user_beancounters ] || { [ -d /proc/vz ] && [ ! -d /proc/bc ]; }; then v=openvz
    elif grep -qi microsoft /proc/version 2>/dev/null; then v=wsl
    elif grep -qa 'container=lxc' /proc/1/environ 2>/dev/null; then v=lxc
    else
      case "$vendor $product" in
        *QEMU*|*KVM*) v=kvm ;; *VMware*) v=vmware ;; *VirtualBox*) v=oracle ;;
        *Xen*) v=xen ;; *"Virtual Machine"*) v=microsoft ;;
        *) if grep -qw hypervisor /proc/cpuinfo 2>/dev/null; then v=unknown-hypervisor; else v=none; fi ;;
      esac
    fi
  fi
  VIRT=$v
}
provider() {
  local s='' f
  for f in sys_vendor product_name chassis_asset_tag bios_vendor board_vendor; do
    rd /sys/class/dmi/id/$f && s+=" $REPLY"
  done
  case $s in
    *Hetzner*) echo Hetzner ;;
    *DigitalOcean*) echo DigitalOcean ;;
    *"Amazon EC2"*|*amazon*) echo "Amazon EC2" ;;
    *Google*) echo "Google Cloud" ;;
    *7783-7084-3265-9085-8269-3286-77*) echo "Microsoft Azure" ;;
    *OracleCloud*) echo "Oracle Cloud" ;;
    *Vultr*) echo Vultr ;;
    *Linode*|*Akamai*) echo "Akamai (Linode)" ;;
    *Alibaba*) echo "Alibaba Cloud" ;;
    *Scaleway*) echo Scaleway ;;
    *"OpenStack"*) echo "OpenStack based cloud" ;;
  esac
}
host_info() {
  detect_virt
  local label vendor='' product=''
  case $VIRT in
    none) label="None (bare metal)" ;;
    kvm) label="KVM virtual machine" ;; qemu) label="QEMU (software emulation)" ;;
    openvz) label="OpenVZ container" ;; lxc) label="LXC container" ;; docker) label="Docker container" ;;
    microsoft) label="Hyper-V virtual machine" ;; oracle) label="VirtualBox" ;;
    *) label=$VIRT ;;
  esac
  add Host Virtualization "$label" 1
  add Host Provider "$(provider)" 1
  rd /sys/class/dmi/id/sys_vendor && vendor=$REPLY
  rd /sys/class/dmi/id/product_name && product=$REPLY
  add Host Machine "$vendor $product"
}
plan_info() {   # needs CPU_MODEL and STEAL_BOOT
  local t
  case $VIRT in
    none) t="Dedicated hardware (no hypervisor detected)" ;;
    openvz|lxc|docker) t="Container: the kernel is shared with the host" ;;
    *) t="Virtual machine: shared or dedicated CPU cannot be proven from inside" ;;
  esac
  add Host "Plan type" "$t" 1
  case $CPU_MODEL in
    *"QEMU Virtual"*|*"Common KVM"*|*"Common 32-bit"*) add Host Note "The host hides the real CPU model" 1 ;;
  esac
  ((STEAL_BOOT >= 50)) && add Host Warning "High CPU steal: the host looks oversold" 1
}

# ------------------------------------- cpu -----------------------------------
cpu_sample() {   # sets C_TOTAL C_IDLE C_STEAL
  local _ u n s i w q sq st
  read -r _ u n s i w q sq st _ </proc/stat
  C_TOTAL=$((u+n+s+i+w+q+sq+${st:-0})); C_IDLE=$((i+w)); C_STEAL=${st:-0}
}
cpu_info() {
  local k v n=0 mhz='' cache='' flags='' cores='' sib=''
  while IFS=':' read -r k v; do
    k=${k%%$'\t'*}; v=${v# }
    case $k in
      processor) n=$((n+1)) ;;
      "model name"|Hardware) CPU_MODEL=${CPU_MODEL:-$v} ;;
      "cpu MHz") mhz=${mhz:-${v%%.*}} ;;
      "cache size") cache=${cache:-$v} ;;
      flags|Features) flags=${flags:-" $v "} ;;
      "cpu cores") cores=${cores:-$v} ;;
      siblings) sib=${sib:-$v} ;;
    esac
  done </proc/cpuinfo
  if [ -z "$CPU_MODEL" ] && have lscpu; then
    while IFS=':' read -r k v; do [ "$k" = "Model name" ] && CPU_MODEL=${v#"${v%%[![:space:]]*}"}; done < <(lscpu 2>/dev/null)
  fi
  add CPU Model "${CPU_MODEL:-not reported}" 1
  add CPU "vCPU / threads" "$n" 1
  [ -n "$cores" ] && [ -n "$sib" ] && ((cores > 0)) && add CPU "Threads per core" "$((sib/cores))"
  [ -n "$mhz" ] && add CPU Speed "$mhz MHz (as reported)"
  add CPU Cache "$cache"
  local f have_f=''
  for f in aes avx avx2 avx512f vmx svm; do [[ $flags == *" $f "* ]] && have_f+="${f} "; done
  add CPU Features "${have_f% }"
  if [[ $flags == *" vmx "* || $flags == *" svm "* ]]; then add CPU "Nested virt" "available"; fi
  cpu_sample; local t1=$C_TOTAL i1=$C_IDLE s1=$C_STEAL
  ((t1 > 0)) && STEAL_BOOT=$((s1*1000/t1))   # per mille
  sleep 0.2
  cpu_sample; local dt=$((C_TOTAL-t1))
  ((dt > 0)) && add CPU Usage "$(bar $(((dt-(C_IDLE-i1))*100/dt)))" 1
  add CPU "Steal since boot" "$((STEAL_BOOT/10)).$((STEAL_BOOT%10))%" 1
  local l1 l5 l15 procs
  read -r l1 l5 l15 procs _ </proc/loadavg
  add CPU "Load 1/5/15m" "$l1 $l5 $l15"
  add CPU Processes "${procs#*/} threads total"
}

# ----------------------------------- memory ----------------------------------
mem_info() {
  local k v total=0 avail=0 st=0 sf=0 cached=0
  while read -r k v _; do
    case $k in
      MemTotal:) total=$v ;; MemAvailable:) avail=$v ;; Cached:) cached=$v ;;
      SwapTotal:) st=$v ;; SwapFree:) sf=$v ;;
    esac
  done </proc/meminfo
  ((total > 0)) || return
  add Memory RAM "$(human $((total-avail))) / $(human $total)  $(bar $(((total-avail)*100/total)))" 1
  add Memory Available "$(human $avail)"
  add Memory Cached "$(human $cached)"
  if ((st > 0)); then add Memory Swap "$(human $((st-sf))) / $(human $st)  $(bar $(((st-sf)*100/st)))" 1
  else add Memory Swap "none" 1; fi
  # limits set on a container (cgroup v2, then v1)
  local lim='' q per
  if rd /sys/fs/cgroup/memory.max; then lim=$REPLY
  elif rd /sys/fs/cgroup/memory/memory.limit_in_bytes; then lim=$REPLY; fi
  [[ $lim =~ ^[0-9]{1,15}$ ]] && ((lim/1024 < total)) && add Memory "Container limit" "$(human $((lim/1024)))" 1
  if rd /sys/fs/cgroup/cpu.max; then
    read -r q per <<<"$REPLY"
    [[ $q =~ ^[0-9]+$ ]] && ((per > 0)) && add CPU "Container limit" "$((q/per)).$((q%per*10/per)) CPU" 1
  fi
  [ -d /sys/bus/virtio/drivers/virtio_balloon ] && {
    local b=(/sys/bus/virtio/drivers/virtio_balloon/virtio*)
    ((${#b[@]})) && add Memory Balloon "driver active (host can reclaim RAM)"
  }
}

# ---------------------------------- storage ----------------------------------
disk_info() {
  local dev type total used _ pct mnt seen=' ' first=1 s
  while read -r dev type total used _ pct mnt; do
    [[ $total =~ ^[0-9]+$ ]] && ((total > 0)) || continue
    case $type in fuse*) continue ;; tmpfs|devtmpfs|squashfs|overlay|efivarfs|ramfs) [ "$mnt" = / ] || continue ;; esac
    [[ $seen == *" $dev "* ]] && continue; seen+="$dev "
    s=0; [ "$mnt" = / ] && s=1
    add Storage "Disk $mnt" "$(human "$used") / $(human "$total")  $(bar "${pct%\%}")  $type" $s
    first=0
  done < <(df -PT -k 2>/dev/null | tail -n +2)
  ((first)) && add Storage Disk "not reported"
  local i
  i=$(df -Pi / 2>/dev/null | awk 'NR==2{print $5}')
  add Storage "Inodes /" "$i"
  local b r kind
  for b in /sys/block/{sd,vd,nvme,xvd}*; do
    rd "$b/size" || continue
    local kib=$((REPLY/2))
    ((kib >= 1048576)) || continue   # skip tiny helper disks
    rd "$b/queue/rotational"; r=$REPLY
    kind="SSD/NVMe"; [ "$r" = 1 ] && kind="rotational"
    [ "$VIRT" = none ] || kind="virtual disk"
    add Storage "Drive ${b##*/}" "$(human $kib)  $kind"
  done
}

# ---------------------------------- network ----------------------------------
net_info() {
  local dev='' gw='' a ip ip6 rx tx
  if have ip; then
    read -r _ _ gw _ dev _ < <(ip -4 route show default 2>/dev/null)
    add Network Interface "$dev"
    add Network Gateway "$gw"
    ip=$(ip -4 -o addr show scope global 2>/dev/null | awk '{print $4}' | paste -sd' ' -)
    ip6=$(ip -6 -o addr show scope global 2>/dev/null | awk '{print $4}' | paste -sd' ' -)
  else
    ip=$(hostname -I 2>/dev/null)
  fi
  add Network "Local IPv4" "$ip" 1
  add Network IPv6 "${ip6:-none}"
  local dns=''
  [ -r /etc/resolv.conf ] && while read -r a ip _; do [ "$a" = nameserver ] && dns+="$ip "; done </etc/resolv.conf
  add Network DNS "${dns% }"
  if [ -n "$dev" ] && rd "/sys/class/net/$dev/statistics/rx_bytes"; then
    rx=$REPLY; rd "/sys/class/net/$dev/statistics/tx_bytes"; tx=$REPLY
    add Network "Traffic since boot" "down $(human $((rx/1024)))  up $(human $((tx/1024)))"
  fi
  rd /proc/sys/net/ipv4/tcp_congestion_control && add Network "TCP control" "$REPLY"
  if [ $NET = 1 ]; then
    if have curl; then
      local j k
      j=$(curl -fsS -m 6 https://ipinfo.io/json 2>/dev/null)
      for k in ip org city region country; do
        a=$(sed -n "s/.*\"$k\": *\"\([^\"]*\)\".*/\1/p" <<<"$j")
        case $k in ip) add Network "Public IP" "$a" 1 ;; org) add Network "Network owner" "$a" 1 ;; *) add Network "${k^}" "$a" ;; esac
      done
      [ -n "$j" ] || add Network "Public IP" "lookup failed"
    else add Network "Public IP" "curl is not installed"; fi
  fi
}

# ---------------------------------- health -----------------------------------
health_info() {
  if have ss; then
    local p
    p=$(ss -Hltn 2>/dev/null | awk '$4 !~ /^(127\.|\[::1\])/{n=$4; sub(/.*:/,"",n); print n}' | sort -nu | paste -sd' ' -)
    add Health "Open TCP ports" "${p:-none}" 1
  fi
  if [ -d /run/systemd/system ]; then
    local f; mapfile -t f < <(systemctl --failed --no-legend --plain 2>/dev/null)
    add Health "Failed services" "${#f[@]}" 1
  fi
  if have docker; then
    local r all
    mapfile -t r < <(timeout 3 docker ps -q 2>/dev/null)
    mapfile -t all < <(timeout 3 docker ps -aq 2>/dev/null)
    add Health Docker "${#r[@]} running / ${#all[@]} total"
  fi
  local port=''
  [ -r /etc/ssh/sshd_config ] && port=$(awk 'tolower($1)=="port"{print $2}' /etc/ssh/sshd_config /etc/ssh/sshd_config.d/*.conf 2>/dev/null | sort -nu | paste -sd' ' -)
  have sshd || [ -x /usr/sbin/sshd ] && add Health "SSH port" "${port:-22}"
  local u; mapfile -t u < <(who 2>/dev/null)
  add Health "Logged in" "${#u[@]}"
  [ -f /var/run/reboot-required ] && add Health Reboot "required" 1
}

# ---------------------------------- expose -----------------------------------
# Cross-checks what the system claims and measures what it can really do.
in_container() {
  case $VIRT in openvz|lxc|lxc-libvirt|docker|podman|systemd-nspawn|wsl) return 0 ;; esac
  [ -e /.dockerenv ] || [ -e /run/.containerenv ] && return 0
  local dev mnt type
  while read -r dev mnt type _; do [ "$mnt" = / ] && [ "$type" = overlay ] && return 0; done </proc/mounts
  return 1
}
mem_limit_kib() {   # prints the cgroup memory limit, if there is a real one
  local lim=''
  if rd /sys/fs/cgroup/memory.max; then lim=$REPLY
  elif rd /sys/fs/cgroup/memory/memory.limit_in_bytes; then lim=$REPLY; fi
  [[ $lim =~ ^[0-9]{1,15}$ ]] && echo $((lim/1024))
}
now_ms() { local n; n=$(date +%s%N); echo $((n/1000000)); }
hash_work() { head -c "$1" /dev/zero | sha256sum >/dev/null; }
expose_info() {
  local total=0 avail=0 k v lim vcpu threads own rss used st i pids=()
  while read -r k v _; do case $k in MemTotal:) total=$v ;; MemAvailable:) avail=$v ;; esac; done </proc/meminfo
  used=$((total-avail))

  # 1. what kind of box is this
  if in_container; then
    add Expose "Real type" "Container on a shared kernel, not your own machine" 1
    rd /sys/class/dmi/id/sys_vendor && add Expose "Hardware under it" "$REPLY (QEMU/KVM here means the host is itself a VM)" 1
  fi
  case $VIRT in
    none|kvm|qemu|vmware|microsoft|oracle|xen|openvz|lxc|lxc-libvirt|docker|podman|systemd-nspawn|wsl|amazon|bochs|parallels|bhyve|unknown-hypervisor|zvm|uml|powervm|apple|sre|acrn|rkt|proot|pouch) ;;
    *) add Expose "Fake sign" "virtualization reports '$VIRT', which is not a standard value" 1 ;;
  esac

  # 2. memory
  lim=$(mem_limit_kib)
  if [ -n "$lim" ] && ((lim < total)); then
    add Expose "Real RAM limit" "$(human "$lim") (the system claims $(human $total))" 1
  fi
  rss=$(cat /proc/[0-9]*/status 2>/dev/null | awk '$1=="VmRSS:"{s+=$2} END{print s+0}')
  ((rss > used*2 && rss > 102400)) && add Expose "Fake sign" "programs use $(human "$rss") but only $(human $used) shows as used: memory numbers are rewritten" 1

  # 3. are load and process numbers the host's
  read -r _ _ _ threads _ </proc/loadavg; threads=${threads#*/}
  own=0; for i in /proc/[0-9]*/task/[0-9]*; do own=$((own+1)); done
  ((threads > own*3+200)) && add Expose "Shared host" "$threads threads counted, only $own are yours: load figures belong to the host" 1

  # 4. disk
  local dev mnt type
  while read -r dev mnt type _; do
    [ "$mnt" = / ] && [ "$type" = overlay ] && add Expose "Disk" "shared with the host: size and usage are not your own quota" 1
  done </proc/mounts

  # 5. measured CPU power
  vcpu=$(nproc 2>/dev/null || echo 1)
  local n=$vcpu size=$((200*1024*1024)) t0 one all r1 rn eff
  ((n > 64)) && n=64
  echo "measuring CPU, RAM and disk, a few seconds..." >&2
  t0=$(now_ms); hash_work $size; one=$(($(now_ms)-t0)); ((one > 0)) || one=1
  t0=$(now_ms); for ((i=0; i<n; i++)); do hash_work $size & pids+=($!); done; wait "${pids[@]}"; all=$(($(now_ms)-t0)); ((all > 0)) || all=1
  r1=$((200*1000/one)); rn=$((200*n*1000/all)); eff=$((n*one*10/all))
  add Expose "Single core speed" "$r1 MiB/s (sha256)" 1
  add Expose "All core speed" "$rn MiB/s with $n threads" 1
  add Expose "Real CPU estimate" "about $((eff/10)).$((eff%10)) cores of work (claimed $vcpu vCPU)" 1
  ((eff < n*6)) && add Expose "CPU verdict" "much less than claimed: shared threads, a CPU limit or a busy host" 1

  # 6. memory copy speed and disk write speed
  t0=$(now_ms); dd if=/dev/zero of=/dev/null bs=1M count=4096 2>/dev/null; st=$(($(now_ms)-t0)); ((st > 0)) || st=1
  add Expose "RAM copy speed" "about $((4096*1000/st/1024)) GiB/s" 1
  local free f
  free=$(df -Pk /var/tmp 2>/dev/null | awk 'NR==2{print $4}')
  if ((${free:-0} > 1048576)) && f=$(mktemp /var/tmp/kushofetch.XXXXXX); then
    t0=$(now_ms)
    if dd if=/dev/zero of="$f" bs=1M count=256 conv=fdatasync 2>/dev/null; then
      st=$(($(now_ms)-t0)); ((st > 0)) || st=1
      add Expose "Disk write speed" "$((256*1000/st)) MiB/s" 1
    fi
    rm -f "${f:?}"
  fi

  # 7. optional: can the promised RAM really be used
  if ((RAMTEST > 0)); then
    local cap=${lim:-$total} want=$((RAMTEST*1024))
    ((cap > total)) && cap=$total
    ((want > avail*8/10)) && want=$((avail*8/10))
    ((want > cap*8/10)) && want=$((cap*8/10))
    # tail keeps input without newlines in memory; mark it as the first to be killed
    if (echo 1000 >/proc/self/oom_score_adj 2>/dev/null; head -c $((want*1024)) /dev/zero | tail >/dev/null); then
      add Expose "RAM test" "$(human $want) allocated successfully" 1
    else add Expose "RAM test" "FAILED at $(human $want): the RAM is not really available" 1; fi
  fi
  add Expose "Not visible" "the physical server's name and full hardware stay hidden from any guest" 1
}

# ---------------------------------- output -----------------------------------
json_out() {
  local r s k v sep=''
  printf '{\n  "kushofetch": "%s"' "$KF_VERSION"
  for s in System Host CPU Memory Storage Network Health Expose; do
    printf ',\n  "%s": {' "$s"; sep=''
    for r in "${ROWS[@]}"; do
      [[ $r == "$s|"* ]] || continue
      IFS='|' read -r _ k v _ <<<"$r"
      k=${k//\\/\\\\}; k=${k//\"/\\\"}; v=${v//\\/\\\\}; v=${v//\"/\\\"}
      printf '%s\n    "%s": "%s"' "$sep" "$k" "$v"; sep=,
    done
    printf '\n  }'
  done
  printf '\n}\n'
}
text_out() {
  local C1='' C2='' T='' D='' B='' N=''
  if [ $COLOR = 1 ]; then
    C1=$'\e[38;5;124m' C2=$'\e[38;5;196m' T=$'\e[38;5;254m' D=$'\e[38;5;244m' B=$'\e[1m' N=$'\e[0m'
  fi
  if [ $LOGO = 1 ]; then
    printf '\n%s%s' "$C2" "$B"
    cat <<'ART'
   _  __         _           __     _       _
  | |/ /  _  ___| |__   ___ / _|___| |_ ___| |__
  | ' / | | |(_-< '_ \ / _ \  _/ -_)  _/ _|| '_ \
  |_|\_\ \_,_/__/_| |_|\___/_| \___|\__\__||_| |_|
ART
    printf '%s  %s%s@%s%s\n' "$N" "$D" "${USER:-$(id -un)}" "${HOSTNAME}" "$N"
  fi
  local r s k v short sec shown
  for sec in System Host CPU Memory Storage Network Health Expose; do
    shown=0
    for r in "${ROWS[@]}"; do
      IFS='|' read -r s k v short <<<"$r"
      [ "$s" = "$sec" ] || continue
      [ $SHORT = 1 ] && [ "$short" != 1 ] && continue
      if [ $shown = 0 ]; then printf '\n  %s%s:: %s%s\n' "$C1" "$B" "${sec^^}" "$N"; shown=1; fi
      printf '  %s%-18s%s %s%s%s\n' "$C2" "$k" "$N" "$T" "$v" "$N"
    done
  done
  echo
}

sys_info
host_info
cpu_info
plan_info
mem_info
disk_info
net_info
health_info
[ $EXPOSE = 1 ] && expose_info
if [ $JSON = 1 ]; then json_out; else text_out; fi
KUSHO_EOF
}
kushofetch_install() {
  need_root || return 1
  [ "$DRY_RUN" = 1 ] && { note "(dry-run) would install $KF_BIN"; return 0; }
  local t; t=$(mktemp) || return 1
  kushofetch_code >"$t" && install -m 755 "$t" "$KF_BIN"; local rc=$?
  rm -f "${t:?}"
  [ $rc -eq 0 ] && good "kushofetch installed. Type:  kushofetch"
  return $rc
}
kushofetch_ensure() {   # quiet auto install when tr1qz starts as root
  [ "$DRY_RUN" = 1 ] || [ "${TR1QZ_NO_FETCH:-0}" = 1 ] || [ -e "$ETC_DIR/no-kushofetch" ] && return 0
  [ "${EUID:-1}" -eq 0 ] || return 0
  if [ -x "$KF_BIN" ]; then grep -q "^KF_VERSION=\"$KF_EMBED\"$" "$KF_BIN" && return 0
  elif have kushofetch; then return 0; fi   # installed with apt
  kushofetch_install
}
fetch_run() { if have kushofetch; then kushofetch "$@"; else bash <(kushofetch_code) "$@"; fi; }
fetch_one() { fetch_run; pause; }

# ------------------------------ self manage ---------------------------------
self_install() {
  need_root || return 1
  local src=${BASH_SOURCE[0]}
  local tmp=''
  if [ ! -f "$src" ]; then   # started through bash <(curl ...): fetch a real copy
    tmp=$(mktemp) || return 1
    if ! curl -fsSL --proto '=https' "$SELF_URL" -o "$tmp" || ! bash -n "$tmp"; then rm -f "$tmp"; err "Download failed"; return 1; fi
    src=$tmp
  fi
  run install -m 755 "$src" "$BIN" && good "Done. Now just type:  tr1qz"; local rc=$?
  [ "${TR1QZ_NO_FETCH:-0}" = 1 ] || kushofetch_install
  [ -z "$tmp" ] || rm -f "$tmp"
  return $rc
}
self_uninstall() {
  need_root || return 1
  run systemctl disable --now tr1qz-backup.timer 2>/dev/null
  run rm -f "$BIN" /etc/systemd/system/tr1qz-backup.service /etc/systemd/system/tr1qz-backup.timer
  good "Command removed (backups and $ETC_DIR are kept)"
}
usage() {
  cat <<EOF
TR1QZ GUI - AIO v$TR_VERSION
  tr1qz                  open the menu
  tr1qz info             system status
  tr1qz audit            security audit
  tr1qz list             all panels
  tr1qz install <id>     panel install
  tr1qz pterodactyl      Panel + Wings automatic
  tr1qz app <id>         one-click app
  tr1qz tool <name|all>  tool install
  tr1qz game [id]        free game servers
  tr1qz doctor           check server problems
  tr1qz update           update TR1QZ
  tr1qz remove           uninstall manager
  tr1qz test [apps|ptero] test on the VPS and report
  tr1qz backup           encrypted backup
  tr1qz health <id>      panel health check
  tr1qz update <id>      panel update
  tr1qz uninstall <id>   remove a panel
  tr1qz bot              Discord bot setup
  tr1qz fetch            system report (kushofetch)
  tr1qz bundle           build the offline tool bundle (bundle install <file>)
  --dry-run              only show what would happen, change nothing
  --no-anim              turn off animation
  --install | --uninstall | --version | --help
EOF
}
m_main() {
  menu "Main Menu" \
    "#INSTALL" "Game Hosting~Pterodactyl, game panels, servers::m_gamehub" "Web and App Panels~Websites, apps, billing::m_hosting" \
    "One-Click Apps~Docker apps::m_apps" "Tool Store~Handy server tools::m_store" "Package Explorer~Search every apt package::pkg_explore" \
    "Quick Setup Packs~Many tools in one click::m_packs" "Search Everything~Panels, apps, tools::search_all" \
    "#MANAGE" "Server Doctor~Find common problems::doctor_one" "Server Management~Updates, services, users::m_tools" "SSH Center~Server, keys, tunnels, sharing::m_ssh" \
    "Website Manager~Proxy, static sites, SSL::m_sites" "Database Manager~Create, back up, delete::m_database" "System Fetch~kushofetch report::fetch_one" "Live Dashboard~CPU, RAM, disk::live_dashboard" "Discord Bot~Control from Discord::m_bot" \
    "#PROTECT" "Security Center~Firewall, Fail2ban, SSH::m_security" "Backup Vault~Encrypted backups::m_backup" \
    "#SYSTEM" "Uninstall Manager~Remove anything installed::m_uninstall" "Update TR1QZ~Get the latest version::update_one" "Offline Bundle~100+ MB tool pack::m_bundle" "Install tr1qz command~Run as: tr1qz::install_here"
}
install_here() { self_install; pause; }

main() {
  local args=()
  while [ $# -gt 0 ]; do
    case $1 in
      --dry-run) DRY_RUN=1 ;;
      --no-anim) NO_ANIM=1 ;;
      *) args+=("$1") ;;
    esac
    shift
  done
  set -- "${args[@]}"
  case ${1:-} in
    '') [ -t 0 ] || [ -n "${TR1QZ_ALLOW_PIPE:-}" ] || { err "Run this from a terminal"; return 1; }
        kushofetch_ensure; intro; m_main; printf '\n  %sTR1QZ closed. See you again.%s\n\n' "$C4" "$N" ;;
    info) stats ;;
    audit) audit ;;
    list) local r; for r in "${PANELS[@]}"; do IFS='|' read -r a b c _ <<<"$r"; printf '  %-13s %-22s %s\n' "$a" "$b" "$c"; done ;;
    install) [ -n "${2:-}" ] || { usage; return 1; }; panel_install "$2" ;;
    backup) bk_create ;;
    bot) bot_setup ;;
    fetch) shift; fetch_run "$@" ;;
    bundle) case ${2:-make} in make) bundle_make "${3:-}" ;; install) bundle_install "${3:-}" ;; *) err "Usage: tr1qz bundle [make [file] | install <file>]"; return 1 ;; esac ;;
    pterodactyl) i_pterodactyl ;;
    doctor) doctor ;;
    update) self_update ;;
    game) if [ -n "${2:-}" ]; then game_install "$2"; else lgsm_list | awk -F, '{printf "  %-10s %s\n",$1,$3}'; fi ;;
    remove) case ${2:-} in '') m_uninstall ;; pterodactyl) ptero_remove ;; app) app_remove "${3:-}" ;; tool) tool_remove "${3:-}" ;; *) err "Usage: tr1qz remove [pterodactyl | app <id> | tool <name>]"; return 1 ;; esac ;;
    test) self_test "${2:-all}" ;;
    tool) case ${2:-} in '') local x; for x in "${TOOLS[@]}"; do echo "  ${x%:*}"; done ;; all) tool_all ;; *) tool_install "$2" ;; esac ;;
    app) [ -n "${2:-}" ] || { local x; for x in "${APPS[@]}"; do echo "  ${x%%|*}"; done; return 1; }; app_install "$2" ;;
    health|update|uninstall)
      panel_row "${2:-}" >/dev/null || { err "Give a panel id (tr1qz list)"; return 1; }; "tk_$1" "$2" ;;
    --install) self_install ;;
    --uninstall) self_uninstall ;;
    --version|-v) echo "TR1QZ GUI - AIO v$TR_VERSION" ;;
    --help|-h) usage ;;
    *) usage; return 1 ;;
  esac
}
main "$@"
