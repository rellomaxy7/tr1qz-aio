#!/usr/bin/env bash
# ============================================================================
#   TR1QZ GUI - AIO   |   All-In-One VPS Control Center
#   Run:      sudo bash tr1qz.sh
#   Install:  sudo bash tr1qz.sh --install     (then just type: tr1qz)
# ============================================================================
TR_VERSION="2.1.0"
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
pause() { [ -t 0 ] || return 0; printf '\n  %sEnter চাপুন...%s' "$DIM" "$N"; read -r _; }
ask()   { local __v; printf '  %s❯%s %s ' "$C4" "$N" "$1"; read -r __v || __v=''; printf -v "$2" '%s' "$__v"; }
yes_no(){ local a; ask "$1 [y/N]:" a; [[ $a =~ ^[Yy]$ ]]; }
need_root() {
  [ "$DRY_RUN" = 1 ] && return 0
  [ "${EUID:-$(id -u)}" -eq 0 ] && return 0
  err "এই কাজের জন্য root লাগবে:  sudo tr1qz"; return 1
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
  else err "সাপোর্টেড package manager পাওয়া যায়নি"; return 1; fi
}
ensure() { have "$1" || pkg "${2:-$1}"; }

# Download a vendor script, show what it is, and run only after approval.
# usage: remote <interpreter> <url> [script args...]
remote() {
  local sh=$1 url=$2; shift 2
  note "Source : $url"
  if [ "$DRY_RUN" = 1 ]; then note "(dry-run) download করে চালানো হতো: $sh $*"; return 0; fi
  need_root || return 1
  ensure curl || return 1
  local f a rc; f=$(mktemp /tmp/tr1qz.XXXXXX) || return 1
  if ! curl -fsSL --proto '=https' --tlsv1.2 "$url" -o "$f" || [ ! -s "$f" ]; then
    err "Download ব্যর্থ"; rm -f "$f"; return 1
  fi
  note "Size   : $(wc -c <"$f") bytes"
  note "SHA256 : $(sha256sum "$f" | cut -d' ' -f1)"
  while :; do
    ask "[r] run   [v] আগে দেখবো   [c] cancel:" a
    case $a in
      v|V) if have less; then less "$f"; else cat "$f"; fi ;;
      r|R) break ;;
      *)   rm -f "$f"; warn "বাতিল করা হলো"; return 1 ;;
    esac
  done
  log "REMOTE $url"
  "$sh" "$f" "$@"; rc=$?
  rm -f "$f"
  if [ $rc -eq 0 ]; then good "শেষ হয়েছে"; else err "Installer exit code $rc"; fi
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
      "Access|$([ "${EUID:-1}" -eq 0 ] && echo root || echo 'limited (sudo নেই)')" \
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

header() {   # header "Section title"
  [ -t 1 ] && printf '\e[2J\e[H'
  local w=60 r pad
  [ "$(cols)" -lt 64 ] && w=$(( $(cols) - 4 ))
  [ "$w" -lt 30 ] && w=30
  printf '\n  %s╔%s╗%s\n' "$C2" "$(rep '═' "$w")" "$N"
  if [ "$w" -ge 42 ]; then
    pad=$(( (w - ${#LOGO[0]}) / 2 ))
    local shade=("$C4" "$C4" "$C3" "$C3" "$C2" "$C1")
    for r in "${!LOGO[@]}"; do
      printf '  %s║%*s%s%s%*s%s║%s\n' "$C2" "$pad" '' "${shade[r]}" "${LOGO[r]}" $((w-pad-${#LOGO[r]})) '' "$C2" "$N"
    done
  else
    center "$w" "T R 1 Q Z" "$C4$B"
  fi
  center "$w" "GUI - AIO  •  v$TR_VERSION" "$DIM"
  printf '  %s╠%s╣%s\n' "$C2" "$(rep '═' "$w")" "$N"
  center "$w" "${1:-Main Menu}" "$TX$B"
  printf '  %s╚%s╝%s\n' "$C2" "$(rep '═' "$w")" "$N"
  note "$(hostname)  •  $(ip4)  •  $(os_name)$([ "$DRY_RUN" = 1 ] && echo '  •  DRY-RUN')"
  echo
}
center() {   # center width text color
  local w=$1 t=$2 l; l=$(( (w - ${#t}) / 2 )); [ $l -lt 0 ] && l=0
  printf '  %s║%*s%s%s%s%*s%s║%s\n' "$C2" "$l" '' "$3" "$t" "$N" $((w-l-${#t})) '' "$C2" "$N"
}
item() { printf '  %s[%s%2s%s]%s %s%s%s\n' "$C2" "$C4" "$1" "$C2" "$N" "$TX" "$2" "$N"; }

# menu "Title" "Label::command" ...
menu() {
  local title=$1; shift
  local e=("$@") c i
  while :; do
    header "$title"
    for i in "${!e[@]}"; do item $((i+1)) "${e[i]%%::*}"; done
    item 0 "Back / Exit"
    echo
    printf '  %s❯%s Select: ' "$C4" "$N"
    read -r c || return 0
    if [ "$c" = 0 ] || [ "$c" = q ]; then return 0; fi
    if [[ $c =~ ^[0-9]{1,3}$ ]] && ((10#$c>=1 && 10#$c<=${#e[@]})); then
      echo
      # shellcheck disable=SC2086
      ${e[10#$c-1]##*::} || pause   # keep the error on screen before redraw
    else
      warn "ভুল option"; sleep 0.6
    fi
  done
}

# ----------------------------- panel registry -------------------------------
# id|name|category|method|target|port|service|note
# method: bash/sh = vendor script, fn = built-in function, docs = official guide
PANELS=(
"pterodactyl|Pterodactyl|game|bash|https://pterodactyl-installer.se|80|s:wings|Community (unofficial) installer"
"pelican|Pelican Panel|game|fn|i_pelican|8087|s:tr1qz-q-pelican|"
"pufferpanel|PufferPanel|game|fn|i_puffer|8080|s:pufferpanel|"
"crafty|Crafty Controller|game|fn|i_crafty|8443|s:crafty|"
"mcsmanager|MCSManager|game|bash|https://script.mcsmanager.com/setup.sh|23333|s:mcsm-web|"
"jexactyl|Jexactyl|game|fn|i_jexactyl|8082|s:tr1qz-q-jexactyl|"
"reviactyl|Reviactyl|game|fn|i_reviactyl|8084|s:tr1qz-q-reviactyl|"
"amp|AMP (CubeCoders)|game|bash|https://getamp.sh|8080||Paid license লাগে"
"multicraft|Multicraft|game|fn|i_multicraft|||Paid license লাগে"
"ogp|OpenGamePanel|game|fn|i_ogp|||"
"hestia|HestiaCP|web|bash|https://raw.githubusercontent.com/hestiacp/hestiacp/release/install/hst-install.sh|8083|s:hestia|Fresh OS লাগে"
"webmin|Webmin|web|fn|i_webmin|10000|s:webmin|"
"cyberpanel|CyberPanel|web|sh|https://cyberpanel.net/install.sh|8090|s:lscpd|Fresh OS লাগে"
"aapanel|aaPanel|web|fn|i_aapanel|8888|s:bt|Fresh OS লাগে"
"ispconfig|ISPConfig|web|sh|https://get.ispconfig.org|8080||Fresh OS লাগে"
"cpanel|cPanel & WHM|web|fn|i_cpanel|2087|s:cpanel|Paid license, fresh OS"
"plesk|Plesk|web|sh|https://autoinstall.plesk.com/one-click-installer|8443|s:psa|Paid license, fresh OS"
"directadmin|DirectAdmin|web|fn|i_directadmin|2222|s:directadmin|Paid license"
"cloudpanel|CloudPanel|web|fn|i_cloudpanel|8443||Fresh OS লাগে"
"1panel|1Panel|web|bash|https://resource.1panel.pro/v2/quick_start.sh||s:1panel-core|Port installer দেখাবে"
"virtualmin|Virtualmin|web|sh|https://download.virtualmin.com/virtualmin-install.sh|10000|s:webmin|Fresh OS লাগে"
"froxlor|Froxlor|web|bash|https://get.froxlor.org|80||"
"yunohost|YunoHost|web|bash|https://install.yunohost.org|443|s:yunohost-api|Debian, fresh OS"
"coolify|Coolify|app|bash|https://cdn.coollabs.io/coolify/install.sh|8000|d:coolify|"
"dokploy|Dokploy|app|sh|https://dokploy.com/install.sh|3000||"
"portainer|Portainer|app|fn|i_portainer|9443|d:portainer|"
"caprover|CapRover|app|fn|i_caprover|3000||80/443 খালি থাকতে হবে"
"casaos|CasaOS|app|bash|https://get.casaos.io|80|s:casaos-gateway|"
"rancher|Rancher|app|fn|i_rancher|8443|d:rancher|--privileged container"
"dokku|Dokku|app|fn|i_dokku|80|s:nginx|"
"easypanel|Easypanel|app|fn|i_easypanel|3000|d:easypanel|Fresh server ভালো"
"npm|Nginx Proxy Manager|app|fn|i_npm|81|d:npm|"
"runtipi|Runtipi|app|bash|https://setup.runtipi.io|80||"
"cockpit|Cockpit|app|fn|i_cockpit|9090|s:cockpit.socket|"
"traefik|Traefik|app|fn|i_traefik|80|d:traefik|"
"uptimekuma|Uptime Kuma|app|fn|i_kuma|3001|d:uptime-kuma|"
"dockge|Dockge|app|fn|i_dockge|5001|d:dockge|"
"netdata|Netdata|app|fn|i_netdata|19999|d:netdata|"
"n8n|n8n Automation|app|fn|i_n8n|5678|d:n8n|"
"gitea|Gitea|app|fn|i_gitea|3002|d:gitea|"
"convoy|Convoy|vps|fn|i_convoy|80||KVM/VM ভালো, Proxmox host নয়"
"ctrlpanel|CtrlPanel|vps|fn|i_ctrlpanel|8086|s:tr1qz-q-ctrlpanel|Pterodactyl panel লাগে"
"whmcs|WHMCS|vps|fn|i_whmcs|8088||Paid license, zip লাগে"
"paymenter|Paymenter|vps|fn|i_paymenter|8085|s:tr1qz-q-paymenter|"
)

panel_row() { local r; for r in "${PANELS[@]}"; do [ "${r%%|*}" = "$1" ] && { echo "$r"; return 0; }; done; return 1; }

# ------------------------------ installers ----------------------------------
need_docker() {
  have docker && return 0
  warn "Docker দরকার"
  [ "$DRY_RUN" = 1 ] || yes_no "এখন Docker install করবো?" || return 1
  remote sh https://get.docker.com
}
# container <name> <docker run args...>
container() {
  local name=$1; shift
  need_root && need_docker || return 1
  if [ "$DRY_RUN" != 1 ] && grep -qx "$name" <<<"$(docker ps -a --format '{{.Names}}')"; then
    warn "'$name' আগে থেকেই আছে"; return 0
  fi
  run docker run -d --name "$name" --restart unless-stopped "$@" && good "$name চালু হয়েছে"
}
# Admin UIs bind to 127.0.0.1 unless the user chooses public access.
BIND=127.0.0.1
choose_bind() {
  BIND=127.0.0.1
  [ "$DRY_RUN" = 1 ] && return 0
  if yes_no "Internet থেকে সরাসরি access দেবো? (না দিলে SSH tunnel)"; then BIND=0.0.0.0; fi
}
tunnel_hint() { [ "$BIND" = 127.0.0.1 ] && note "আপনার PC থেকে:  ssh -L $1:127.0.0.1:$1 root@$(ip4)"; return 0; }

i_portainer() { choose_bind; container portainer -p "$BIND:9443:9443" -v /var/run/docker.sock:/var/run/docker.sock -v portainer_data:/data portainer/portainer-ce:lts && tunnel_hint 9443; }
i_kuma()      { choose_bind; container uptime-kuma -p "$BIND:3001:3001" -v uptime-kuma:/app/data louislam/uptime-kuma:2 && tunnel_hint 3001; }
i_npm()       { choose_bind; container npm -p 80:80 -p 443:443 -p "$BIND:81:81" -v npm_data:/data -v npm_le:/etc/letsencrypt jc21/nginx-proxy-manager:latest && tunnel_hint 81; }
i_dockge()    { choose_bind; run mkdir -p /opt/stacks; container dockge -p "$BIND:5001:5001" -v /var/run/docker.sock:/var/run/docker.sock -v dockge_data:/app/data -v /opt/stacks:/opt/stacks -e DOCKGE_STACKS_DIR=/opt/stacks louislam/dockge:1 && tunnel_hint 5001; }
i_netdata()   { choose_bind; container netdata -p "$BIND:19999:19999" --cap-add SYS_PTRACE --security-opt apparmor=unconfined -v /proc:/host/proc:ro -v /sys:/host/sys:ro netdata/netdata && tunnel_hint 19999; }
i_n8n()       { choose_bind; container n8n -p "$BIND:5678:5678" -v n8n_data:/home/node/.n8n -e N8N_SECURE_COOKIE=false docker.n8n.io/n8nio/n8n && tunnel_hint 5678; }
i_gitea()     { choose_bind; container gitea -p "$BIND:3002:3000" -p 2221:22 -v gitea_data:/data gitea/gitea:latest && tunnel_hint 3002; }
i_traefik()   { choose_bind; container traefik -p 80:80 -p "$BIND:8081:8080" -v /var/run/docker.sock:/var/run/docker.sock:ro traefik:v3 --api.insecure=true --providers.docker=true --providers.docker.exposedbydefault=false --entrypoints.web.address=:80 && tunnel_hint 8081; }
i_rancher()   { choose_bind; container rancher --privileged -p "$BIND:8080:80" -p "$BIND:8443:443" rancher/rancher:latest && tunnel_hint 8443; }
i_caprover()  {   # one-shot bootstrap container: CapRover then manages its own services
  need_root && need_docker || return 1
  run docker run -d -e ACCEPTED_TERMS=true -p 80:80 -p 443:443 -p 3000:3000 -v /var/run/docker.sock:/var/run/docker.sock -v /captain:/captain caprover/caprover && good "CapRover চালু হচ্ছে"
  warn "প্রথম login-এর পরপরই default password বদলান"
}
i_easypanel() { need_root && need_docker || return 1; run docker run --rm -it -v /etc/easypanel:/etc/easypanel -v /var/run/docker.sock:/var/run/docker.sock:ro easypanel/easypanel setup; }
i_cockpit()   { need_root && pkg cockpit && run systemctl enable --now cockpit.socket; }
i_webmin()    { need_root && remote sh https://raw.githubusercontent.com/webmin/webmin/master/webmin-setup-repo.sh && pkg webmin; }
i_puffer()    { need_root && remote bash https://packagecloud.io/install/repositories/pufferpanel/pufferpanel/script.deb.sh && pkg pufferpanel && run systemctl enable --now pufferpanel && note "Admin বানাতে: pufferpanel user add"; }
i_aapanel()   { remote bash https://www.aapanel.com/script/install_7.0_en.sh aapanel; }
i_cpanel()    { ( cd /home 2>/dev/null; remote sh https://securedownloads.cpanel.net/latest ); }
i_cloudpanel(){ DB_ENGINE=MARIADB_11.8 remote bash https://installer.cloudpanel.io/ce/v2/install.sh; }
i_dokku()     { DOKKU_TAG=v0.38.27 remote bash https://dokku.com/install/v0.38.27/bootstrap.sh; }
i_directadmin() {
  local key=auto
  [ "$DRY_RUN" = 1 ] || { ask "License key (না জানলে Enter):" key; key=${key:-auto}; }
  remote bash https://download.directadmin.com/setup.sh "$key"
}
i_crafty() {
  need_root && ensure git || return 1
  local d=/opt/crafty-installer
  [ -d "$d" ] || run git clone https://gitlab.com/crafty-controller/crafty-installer-4.0.git "$d" || return 1
  [ "$DRY_RUN" = 1 ] && return 0
  yes_no "Crafty installer চালাবো?" && ( cd "$d" && ./install_crafty.sh )
}

# ------------------------------ panel screens -------------------------------
panel_install() {
  local id name cat method target port svc nt
  IFS='|' read -r id name cat method target port svc nt <<<"$(panel_row "$1")"
  [ -n "$id" ] || { err "Panel পাওয়া যায়নি: $1"; return 1; }
  say "${B}$name${N}"
  [ -n "$nt" ] && warn "$nt"
  case $method in
    fn)   "$target" || return 1 ;;
    *)    remote "$method" "$target" || return 1 ;;
  esac
  [ -n "$port" ] && note "সাধারণত port: $port"
  return 0
}
panel_ctl() {   # panel_ctl <service-spec> status|logs|restart
  local kind=${1%%:*} n=${1#*:}
  [ -z "$1" ] && { warn "এই panel-এর service নাম সেট করা নেই"; return; }
  if [ "$kind" = d ]; then
    have docker || { warn "Docker নেই"; return; }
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
    [ ${#ids[@]} -eq 0 ] && { warn "কিছু পাওয়া যায়নি"; pause; return; }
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
search_panels() { local q; ask "Panel-এর নাম:" q; [ -n "$q" ] && panel_list "Search: $q" search "$q"; }
m_hosting() {
  menu "Hosting & Apps (${#PANELS[@]})" \
    "Search::search_panels" \
    "Game Server Panels::panel_list Game game" \
    "Web Hosting Panels::panel_list Web web" \
    "App & Container Platforms::panel_list Apps app" \
    "VPS & Billing::panel_list Billing vps" \
    "All Panels::panel_list All all"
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
    header "Live Dashboard"; stats; echo; note "বের হতে যেকোনো key চাপুন"
    read -rsn1 -t 2 && return
  done
}

# -------------------------------- security ----------------------------------
ssh_ports() {
  { have sshd && sshd -T 2>/dev/null | awk '$1=="port"{print $2}'
    [ -n "${SSH_CONNECTION:-}" ] && awk '{print $4}' <<<"$SSH_CONNECTION"; } | sort -un
}
sshd_val() { sshd -T 2>/dev/null | awk -v k="$1" '$1==k{print $2; exit}'; }
audit() {
  header "Security Audit (read-only)"
  local score=100 v
  check() { if [ "$1" = 0 ]; then good "$2"; else warn "$3"; score=$((score-$4)); fi; }
  if have sshd && [ "${EUID:-1}" -eq 0 ]; then
    v=$(sshd_val passwordauthentication); [ "$v" = no ]; check $? "SSH password login বন্ধ" "SSH password login চালু" 15
    v=$(sshd_val permitrootlogin); [ "$v" != yes ]; check $? "Root password login সীমিত" "Root password দিয়ে login করা যায়" 20
  else note "SSH পরীক্ষা করতে root লাগবে"; fi
  { have ufw && grep -q 'Status: active' <<<"$(ufw status 2>/dev/null)"; } || { have firewall-cmd && firewall-cmd --state >/dev/null 2>&1; }
  check $? "Firewall চালু" "Firewall চালু নেই" 20
  have fail2ban-client && systemctl is-active --quiet fail2ban 2>/dev/null; check $? "Fail2ban চলছে" "Fail2ban চলছে না" 10
  if [ -S /var/run/docker.sock ]; then
    v=$(stat -c %a /var/run/docker.sock); (( (8#$v & 2) == 0 )); check $? "docker.sock সুরক্ষিত" "docker.sock সবাই লিখতে পারে ($v)!" 25
  fi
  [ -f /etc/apt/apt.conf.d/20auto-upgrades ]; check $? "Auto security update সেট করা" "Auto security update নেই" 10
  echo; say "${B}Security score: $score/100${N}"
  echo; note "বাইরে থেকে শোনা port:"
  have ss && ss -tulnH 2>/dev/null | awk '$5 !~ /^(127\.|\[::1\])/{print "    "$1"  "$5}' | sort -u | head -25
  pause
}
ufw_setup() {
  need_root && ensure ufw || return
  local p ports; ports=$(ssh_ports); ports=${ports:-22}
  say "SSH port: $(echo $ports)  (আগে এগুলো allow হবে)"
  [ "$DRY_RUN" = 1 ] || yes_no "UFW চালু করবো?" || return 0
  for p in $ports; do run ufw allow "$p/tcp" || return; done
  run ufw allow 80/tcp; run ufw allow 443/tcp
  run ufw --force enable
  warn "Docker-এর published port UFW পাশ কাটিয়ে যায়।"; pause
}
f2b_setup() {
  need_root && ensure fail2ban-client fail2ban || return
  local p backend=auto; p=$(ssh_ports | paste -sd, -); p=${p:-ssh}
  if [ -d /run/systemd/system ]; then backend=systemd; pkg python3-systemd || return; fi
  if [ "$DRY_RUN" = 1 ]; then note "(dry-run) jail লিখে fail2ban চালু হতো (port $p)"; pause; return; fi
  printf '[sshd]\nenabled = true\nport = %s\nbackend = %s\nmaxretry = 5\nfindtime = 10m\nbantime = 1h\n' "$p" "$backend" >/etc/fail2ban/jail.d/tr1qz.local
  if ! fail2ban-client -t >/dev/null 2>&1; then
    : >/etc/fail2ban/jail.d/tr1qz.local   # do not leave a config that stops fail2ban from starting
    err "Fail2ban config test ব্যর্থ, পরিবর্তন বাদ দিয়েছি"; pause; return
  fi
  svc_up fail2ban
  if [ "$backend" = systemd ]; then run systemctl restart fail2ban; else run service fail2ban restart; fi
  sleep 2
  if fail2ban-client ping >/dev/null 2>&1; then good "Fail2ban চলছে (port $p)"
  else err "Fail2ban চালু হয়নি। Log:  /var/log/fail2ban.log"; fi
  pause
}
ssh_harden() {
  need_root || return
  local keys=/root/.ssh/authorized_keys conf=/etc/ssh/sshd_config.d/00-tr1qz.conf
  if ! grep -qE '^(ssh|ecdsa|sk)-' "$keys" 2>/dev/null; then
    err "root-এর কোনো SSH key নেই। আগে key যোগ করুন, না হলে লক-আউট হবেন।"; pause; return
  fi
  warn "Password login বন্ধ হবে। এই session খোলা রেখে অন্য window-তে key login পরীক্ষা করবেন।"
  [ "$DRY_RUN" = 1 ] && { note "(dry-run) $conf লেখা হতো"; return; }
  yes_no "চালিয়ে যাবো?" || return 0
  grep -qE '^\s*Include\s+/etc/ssh/sshd_config\.d/' /etc/ssh/sshd_config || { err "এই sshd_config drop-in ফাইল পড়ে না, কিছু বদলাইনি"; pause; return; }
  printf 'PasswordAuthentication no\nKbdInteractiveAuthentication no\nPermitRootLogin prohibit-password\nMaxAuthTries 4\n' >"$conf"
  if sshd -t; then
    run systemctl reload ssh 2>/dev/null || run systemctl reload sshd
    good "Hardening চালু। ফেরাতে:  rm $conf && systemctl reload ssh"
  else rm -f "$conf"; err "Config test ব্যর্থ, পরিবর্তন বাদ"; fi
  pause
}
auto_updates() { need_root && pkg unattended-upgrades && { [ "$DRY_RUN" = 1 ] || printf 'APT::Periodic::Update-Package-Lists "1";\nAPT::Periodic::Unattended-Upgrade "1";\n' >/etc/apt/apt.conf.d/20auto-upgrades; good "Auto security update চালু"; }; pause; }
m_security() {
  menu "Security Center" "Security Audit::audit" "Firewall (lock-out safe)::ufw_setup" \
    "Fail2ban::f2b_setup" "SSH Hardening (key only)::ssh_harden" "Auto Security Updates::auto_updates"
}

# --------------------------------- tools ------------------------------------
t_docker() {
  need_root || return
  if have docker; then good "$(docker --version)"; else remote sh https://get.docker.com; fi
  if ! have docker && [ "$DRY_RUN" != 1 ]; then
    warn "Official script দিয়ে Docker আসেনি।"
    yes_no "OS repo থেকে docker.io install করবো?" && pkg docker.io
    have docker || { err "Docker install হয়নি"; pause; return; }
    good "$(docker --version)"
  fi
  svc_up docker; pause
}
t_docker_mgr() {
  have docker || { warn "Docker নেই"; pause; return; }
  local c n
  while :; do
    header "Docker Manager"
    docker ps -a --format 'table {{.Names}}\t{{.Status}}\t{{.Image}}' 2>/dev/null | head -30
    echo; item 1 "Logs"; item 2 "Restart"; item 3 "Stop"; item 4 "Start"; item 5 "Stats"; item 6 "Unused image মুছুন"; item 0 "Back"; echo
    ask "Select:" c
    case $c in
      1|2|3|4) ask "Container নাম:" n; [ -n "$n" ] || continue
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
  ask "Service নাম (ফিরতে Enter):" n; [ -n "$n" ] || return 0
  ask "[s]tatus [r]estart [l]ogs [x] stop:" a
  case $a in s) run systemctl status "$n" --no-pager ;; r) need_root && run systemctl restart "$n" ;; l) run journalctl -u "$n" -n 80 --no-pager ;; x) need_root && yes_no "$n বন্ধ করবো?" && run systemctl stop "$n" ;; esac
  pause
}
t_swap() {
  need_root || return
  if [ -n "$(swapon --show 2>/dev/null)" ]; then swapon --show; pause; return; fi
  [ -e /swapfile ] && { err "/swapfile আগে থেকেই আছে, হাত দিচ্ছি না"; pause; return; }
  local s; ask "Swap size GB [2]:" s; s=${s:-2}
  [[ $s =~ ^[1-9][0-9]?$ ]] || { err "১ থেকে ৯৯ GB-র মধ্যে সংখ্যা দিন"; pause; return; }
  if ! { run fallocate -l "${s}G" /swapfile && run chmod 600 /swapfile && run mkswap /swapfile && run swapon /swapfile; }; then
    rm -f /swapfile   # we created it above; leaving it would block the next try
    err "Swap চালু হয়নি (container/OpenVZ VPS-এ swap যোগ করা যায় না)"; pause; return
  fi
  [ "$DRY_RUN" = 1 ] || grep -q '^/swapfile ' /etc/fstab || echo '/swapfile none swap sw 0 0' >>/etc/fstab
  good "${s}G swap চালু"; pause
}
t_bbr() {
  need_root || return
  have modprobe && run modprobe tcp_bbr 2>/dev/null
  [ "$DRY_RUN" = 1 ] || printf 'net.core.default_qdisc=fq\nnet.ipv4.tcp_congestion_control=bbr\n' >/etc/sysctl.d/99-tr1qz-bbr.conf
  run sysctl --system >/dev/null 2>&1
  local cc; cc=$(sysctl -n net.ipv4.tcp_congestion_control 2>/dev/null)
  if [ "$cc" = bbr ] || [ "$DRY_RUN" = 1 ]; then good "BBR চালু"; else warn "BBR চালু হয়নি (এখন: ${cc:-অজানা}). এই kernel সাপোর্ট করে না।"; fi
  pause
}
t_clean() {
  need_root || return
  say "Package cache, পুরনো package আর ৭ দিনের পুরনো journal মুছবে।"
  [ "$DRY_RUN" = 1 ] || yes_no "চালাবো?" || return 0
  if have apt-get; then run apt-get autoremove -y; run apt-get clean; elif have dnf; then run dnf autoremove -y; run dnf clean all; fi
  run journalctl --vacuum-time=7d; df -h /; pause
}
t_update() {
  need_root || return
  [ "$DRY_RUN" = 1 ] || yes_no "সব package upgrade করবো?" || return 0
  if have apt-get; then run apt-get update && run apt-get upgrade -y; else run dnf upgrade -y; fi
  [ -f /var/run/reboot-required ] && warn "Reboot দরকার"; pause
}
t_speed()   { ensure speedtest-cli && { run speedtest-cli --secure || err "Speedtest server-এ পৌঁছানো গেল না"; }; pause; }
t_monitor() {
  local m
  for m in btop htop; do have "$m" && { "$m"; return 0; }; done
  need_root || return
  pkg btop || pkg htop
  [ "$DRY_RUN" = 1 ] && return 0
  for m in btop htop; do have "$m" && { "$m"; return 0; }; done
  err "btop/htop install করা যায়নি"; return 1
}
t_dns() {
  local d; ask "Domain:" d; [[ $d =~ ^[A-Za-z0-9.-]+$ ]] || return 0
  local me; me=$(curl -4 -fsS -m 8 https://api.ipify.org 2>/dev/null) || me=$(ip4)
  say "এই server: ${me:-অজানা}"
  say "$d → $(getent ahostsv4 "$d" | awk '{print $1}' | sort -u | paste -sd' ' -)"; pause
}
t_certbot() {
  need_root && ensure certbot || return
  [ "$DRY_RUN" = 1 ] || certbot --version >/dev/null 2>&1 || { err "certbot চলছে না (Python package ভাঙা):  certbot --version"; pause; return; }
  local d; ask "Domain (শুধু install করতে Enter):" d
  [[ $d =~ ^[A-Za-z0-9.-]+$ ]] || { pause; return; }
  if have nginx && pgrep -x nginx >/dev/null 2>&1; then
    pkg python3-certbot-nginx && run certbot --nginx -d "$d"
  elif port_busy 80; then
    err "Port 80 অন্য service ব্যবহার করছে, আগে সেটা বন্ধ করুন"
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
    warn "NodeSource থেকে Node.js আসেনি।"
    yes_no "OS repo থেকে nodejs + npm install করবো? (পুরনো version হতে পারে)" && pkg nodejs npm
  fi
  if have node; then good "Node.js $(node --version)"; else err "Node.js install হয়নি"; fi
  pause
}
t_tailscale() {
  need_root || return
  have tailscale || remote sh https://tailscale.com/install.sh || { pause; return; }
  run systemctl enable --now tailscaled
  yes_no "Node চালু করবো (tailscale up --ssh)?" && run tailscale up --ssh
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
    *) err "এই CPU সাপোর্টেড না: $(uname -m)"; return 1 ;;
  esac
  url=https://github.com/cloudflare/cloudflared/releases/latest/download/cloudflared-linux-$a
  note "Source : $url"
  [ "$DRY_RUN" = 1 ] && { note "(dry-run) /usr/local/bin/cloudflared install হতো"; return 0; }
  ensure curl || return 1
  f=$(mktemp /tmp/tr1qz.XXXXXX) || return 1
  if curl -fsSL --proto '=https' --tlsv1.2 "$url" -o "$f" && chmod 755 "$f" && "$f" --version >/dev/null 2>&1; then
    install -m 755 "$f" /usr/local/bin/cloudflared; rm -f "$f"; good "$(cloudflared --version)"
  else rm -f "$f"; err "cloudflared download/verify ব্যর্থ"; return 1; fi
}
cf_token() {
  need_root || return
  [ "$DRY_RUN" = 1 ] || [ -d /run/systemd/system ] || { err "24/7 tunnel-এর জন্য systemd লাগবে"; return 1; }
  cf_install || return
  note "Cloudflare Zero Trust → Networks → Tunnels → আপনার tunnel থেকে token বা পুরো command paste করুন।"
  local raw tok
  printf '  %s❯%s Token (স্ক্রিনে দেখা যাবে না): ' "$C4" "$N"; read -rs raw || raw=''; echo
  tok=$(grep -oE 'eyJ[A-Za-z0-9+/_=-]{20,}' <<<"$raw" | tail -n 1)
  [ -n "$tok" ] || { err "সঠিক token পাওয়া যায়নি"; return 1; }
  [ "$DRY_RUN" = 1 ] && { note "(dry-run) tr1qz-tunnel service চালু হতো"; pause; return; }
  mkdir -p "$(dirname "$CF_ENV")"
  ( umask 077; printf 'TUNNEL_TOKEN=%s\n' "$tok" >"$CF_ENV" ); chmod 600 "$CF_ENV"
  printf '[Unit]\nDescription=TR1QZ Cloudflare Tunnel\nAfter=network-online.target\nWants=network-online.target\n\n[Service]\nEnvironmentFile=%s\nExecStart=%s --no-autoupdate tunnel run\nRestart=always\nRestartSec=5\n\n[Install]\nWantedBy=multi-user.target\n' \
    "$CF_ENV" "$(command -v cloudflared)" >"$CF_UNIT"
  run systemctl daemon-reload && run systemctl enable tr1qz-tunnel && run systemctl restart tr1qz-tunnel || { err "Service চালু হয়নি"; return 1; }
  sleep 6
  if grep -q 'Registered tunnel connection' <<<"$(journalctl -u tr1qz-tunnel -n 40 --no-pager 2>/dev/null)"; then
    good "Tunnel connected। Public hostname Cloudflare dashboard থেকে যোগ করুন।"
  else warn "Connection এখনো নিশ্চিত না। Logs দেখুন (token ভুল হলে সেখানে লেখা থাকবে)।"; fi
  pause
}
cf_has()     { [ -f "$CF_UNIT" ] || [ "$DRY_RUN" = 1 ] || { err "Tunnel এখনো সেট করা হয়নি"; return 1; }; }
cf_status()  { cf_has || return; run systemctl status tr1qz-tunnel --no-pager; pause; }
cf_logs()    { cf_has || return; run journalctl -u tr1qz-tunnel -n 60 --no-pager; pause; }
cf_restart() { cf_has && need_root || return; run systemctl restart tr1qz-tunnel && good "Restart হয়েছে"; pause; }
cf_remove() {
  cf_has && need_root || return
  yes_no "Tunnel বন্ধ করে token মুছবো?" || return 0
  run systemctl disable --now tr1qz-tunnel
  run rm -f "$CF_UNIT" "$CF_ENV" && run systemctl daemon-reload && good "মুছে ফেলা হয়েছে"; pause
}
cf_setup() { cf_install && { note "পরের ধাপ: Token দিয়ে চালু করুন"; pause; }; }
t_cloudflared() {
  menu "Cloudflare Tunnel" "Install cloudflared::cf_setup" "Token দিয়ে চালু (24/7)::cf_token" "Status::cf_status" \
    "Logs::cf_logs" "Restart::cf_restart" "বন্ধ করে মুছুন::cf_remove"
}
t_sshx() {
  need_root || return
  warn "sshx link যার কাছে যাবে সে আপনার root terminal পাবে। Link শেয়ার করবেন না।"
  yes_no "চালু করবো?" || return 0
  have sshx || remote sh https://sshx.io/get || { pause; return; }
  note "বন্ধ করতে Ctrl+C"; run sshx; pause
}
m_tools() {
  menu "Server Toolbox" "Docker Install::t_docker" "Docker Manager::t_docker_mgr" "Service Manager::t_services" \
    "System Monitor::t_monitor" "System Update::t_update" "Safe Cleanup::t_clean" "Swap Manager::t_swap" \
    "BBR Network Boost::t_bbr" "Speedtest::t_speed" "DNS Checker::t_dns" "SSL Certificate::t_certbot" \
    "Node.js LTS::t_node" "Tailscale::t_tailscale" "Cloudflare Tunnel::t_cloudflared" "SSHX Web Terminal::t_sshx"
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
  printf '  Backup password (ভুলে গেলে restore হবে না): '; read -rs a; echo
  printf '  আবার দিন: '; read -rs b; echo
  [ "$a" = "$b" ] && [ ${#a} -ge 10 ] || { err "মেলেনি বা ১০ অক্ষরের কম"; return 1; }
  ( umask 077; printf '%s\n' "$a" >"$bk_pass" )
}
notify() {
  [ -s "$ETC_DIR/webhook" ] || return 0
  local m=${1//\\/}; m=${m//\"/}
  curl -fsS -m 15 -H 'Content-Type: application/json' -d "{\"content\":\"TR1QZ • $(hostname): $m\"}" "$(cat "$ETC_DIR/webhook")" >/dev/null 2>&1 || warn "Discord notify ব্যর্থ"
}
bk_create() {
  bk_setup || return 1
  local paths=() p out rc list="$ETC_DIR/paths" tag=${BK_TAG:-server}
  if [ $# -gt 0 ]; then paths=("$@"); elif [ -s "$list" ]; then mapfile -t paths <"$list"; else paths=(/etc /home /root /var/www /opt /srv); fi
  local rel=()
  for p in "${paths[@]}"; do [ -e "$p" ] && rel+=("${p#/}"); done
  [ ${#rel[@]} -gt 0 ] || { err "Backup করার মতো কিছু নেই"; return 1; }
  out="$BK_DIR/$(hostname)-$tag-$(date +%Y%m%d-%H%M%S).tar.gz.gpg"
  say "Backup: ${rel[*]}"
  [ "$DRY_RUN" = 1 ] && { note "(dry-run) → $out"; return 0; }
  ( umask 077
    tar -C / --exclude="${BK_DIR#/}/*.gpg" --exclude="${ETC_DIR#/}/backup.pass" -czf - -- "${rel[@]}" |
      gpg --batch --yes --pinentry-mode loopback --passphrase-file "$bk_pass" --cipher-algo AES256 -c -o "$out"
    st=("${PIPESTATUS[@]}"); [ "${st[0]}" -le 1 ] && [ "${st[1]}" -eq 0 ] )
  rc=$?
  if [ $rc -ne 0 ]; then rm -f "$out"; err "Backup ব্যর্থ"; notify "backup FAILED"; return 1; fi
  good "$out  ($(du -h "$out" | cut -f1))"
  if [ -s "$ETC_DIR/remote" ] && have rclone; then
    if run rclone copy "$out" "$(cat "$ETC_DIR/remote")"; then good "Cloud-এ upload হয়েছে"; else err "Upload ব্যর্থ"; notify "upload FAILED"; return 1; fi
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
  note "অন্য server-এর backup হলে ফাইলের পুরো path লিখুন"
  ask "Number বা path:" c; [ -n "$c" ] || return 0
  if [[ $c =~ ^[0-9]{1,3}$ ]] && ((10#$c>=1 && 10#$c<=${#files[@]})); then f=${files[10#$c-1]}; else f=$c; fi
  [ -f "$f" ] || { err "ফাইল নেই"; pause; return; }
  dest="/root/tr1qz-restore/$(date +%Y%m%d-%H%M%S)"
  [ "$DRY_RUN" = 1 ] && { note "(dry-run) $f → $dest"; pause; return; }
  tmp=$(mktemp "$BK_DIR/.dec.XXXXXX") || return
  if ! gpg --batch --yes --pinentry-mode loopback --passphrase-file "$bk_pass" -o "$tmp" -d "$f"; then
    rm -f "$tmp"; err "Decrypt হয়নি (password ভিন্ন হলে: gpg -d ফাইল > backup.tar.gz)"; pause; return
  fi
  mkdir -p "$dest" && chmod 700 "$dest"
  if tar -C "$dest" -xzpf "$tmp"; then
    good "নিরাপদ folder-এ খোলা হয়েছে: $dest"
    note "দেখে নিয়ে দরকারি ফাইলগুলো নিজে copy করুন।"
  else err "Extract-এ সমস্যা"; fi
  rm -f "$tmp"; pause
}
bk_schedule() {
  bk_setup || return
  [ -x "$BIN" ] || { warn "আগে command install করুন: sudo bash tr1qz.sh --install"; pause; return; }
  local t; ask "প্রতিদিন কয়টায়? (HH:MM) [03:00]:" t; t=${t:-03:00}
  [[ $t =~ ^([01][0-9]|2[0-3]):[0-5][0-9]$ ]] || { err "ভুল সময়"; pause; return; }
  [ "$DRY_RUN" = 1 ] && { note "(dry-run) timer $t"; return; }
  printf '[Unit]\nDescription=TR1QZ backup\n\n[Service]\nType=oneshot\nEnvironment=HOME=/root\nExecStart=%s backup\n' "$BIN" >/etc/systemd/system/tr1qz-backup.service
  printf '[Unit]\nDescription=TR1QZ daily backup\n\n[Timer]\nOnCalendar=*-*-* %s:00\nPersistent=true\n\n[Install]\nWantedBy=timers.target\n' "$t" >/etc/systemd/system/tr1qz-backup.timer
  run systemctl daemon-reload && run systemctl enable --now tr1qz-backup.timer && good "প্রতিদিন $t-এ backup হবে"
  pause
}
bk_cloud() {
  need_root || return
  ensure rclone || { pause; return; }
  say "Google Drive, Dropbox, S3 ইত্যাদি যোগ করতে rclone config চালান।"
  yes_no "এখন চালাবো?" && run rclone config
  local r; ask "Remote path (যেমন gdrive:vps-backup, বন্ধ করতে খালি):" r
  [ "$DRY_RUN" = 1 ] && return
  mkdir -p "$ETC_DIR"; chmod 700 "$ETC_DIR"; printf '%s' "$r" >"$ETC_DIR/remote"; good "সেভ হয়েছে"; pause
}
bk_webhook() {
  need_root || return
  local w; ask "Discord webhook URL (বন্ধ করতে খালি):" w
  [ -z "$w" ] || [[ $w =~ ^https://(discord|discordapp)\.com/api/webhooks/ ]] || { err "এটা Discord webhook না"; pause; return; }
  [ "$DRY_RUN" = 1 ] && return
  mkdir -p "$ETC_DIR"; chmod 700 "$ETC_DIR"; ( umask 077; printf '%s' "$w" >"$ETC_DIR/webhook" )
  [ -n "$w" ] && notify "notification connected"; good "সেভ হয়েছে"; pause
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
  have apt-get || { err "এই installer শুধু Debian/Ubuntu-তে চলে"; return 1; }
  run apt-get update -qq || return 1
  if ! apt-cache show "php$v-fpm" >/dev/null 2>&1; then
    warn "PHP $v-এর জন্য বাড়তি repository লাগবে (ondrej/sury)"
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
  if [ "$DRY_RUN" = 1 ]; then note "(dry-run) কিছু বদলানো হলো না  ($url)"; return 0; fi
  need_root || return 1
  local part="$STATE_DIR/$id.partial"
  if [ -e "$part" ]; then warn "আগের অসম্পূর্ণ install আবার চালানো হচ্ছে"
  elif [ -e "$dir" ] && [ -n "$(ls -A "$dir" 2>/dev/null)" ]; then err "$dir আগে থেকেই আছে, হাত দিচ্ছি না।"; return 1
  elif port_busy "$port"; then err "Port $port ব্যস্ত"; return 1; fi
  [ "${TR1QZ_YES:-0}" = 1 ] || yes_no "Install শুরু করবো?" || return 1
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
    ( cd "$dir" && run env COMPOSER_ALLOW_SUPERUSER=1 "php$v" "$(command -v composer)" install --no-dev --optimize-autoloader --no-interaction ) || { err "composer ব্যর্থ"; return 1; }
  fi
  make_db "tr1qz_$id" || { err "Database তৈরি হয়নি"; return 1; }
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
    *) art "$dir" "$v" migrate --seed --force || { err "Migration ব্যর্থ"; return 1; } ;;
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
  else warn "systemd নেই, তাই queue worker চালু হয়নি"; fi
  ( umask 077; printf 'db=tr1qz_%s\nuser=tr1qz_%s\npassword=%s\n' "$id" "$id" "$DB_PASS" >"$STATE_DIR/$id.db" )
  rm -f "$part"
  good "Install শেষ:  http://$(ip4):$port"
  note "Database তথ্য: $STATE_DIR/$id.db"
  warn "$dir/.env ফাইলের APP_KEY আলাদা জায়গায় সেভ রাখুন"
  case $id in
    pelican)   note "Browser-এ http://$(ip4):$port/installer খুলে বাকিটা শেষ করুন" ;;
    ctrlpanel) note "Browser-এ http://$(ip4):$port/installer খুলে বাকিটা শেষ করুন" ;;
    *) [ -t 0 ] && yes_no "এখন admin account বানাবো?" && { [ "$id" = paymenter ] && art "$dir" "$v" app:init; art "$dir" "$v" "$admin"; } ;;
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
  say "Convoy v4: Docker, folder $d (Proxmox host-এ সরাসরি install করবেন না)"
  [ "$DRY_RUN" = 1 ] && return 0
  need_root && need_docker || return 1
  [ -e "$d/artisan" ] && { err "$d আগে থেকেই আছে"; return 1; }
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
  note "Admin বানাতে:  cd $d && docker compose exec workspace php artisan c:user:make"
}
i_ogp() {
  say "OpenGamePanel official easy installer (.deb)"
  [ "$DRY_RUN" = 1 ] && return 0
  need_root && have apt-get && ensure curl || return 1
  local f=/tmp/ogp-panel-latest.deb
  run curl -fsSLo "$f" https://github.com/OpenGamePanel/Easy-Installers/raw/master/Linux/Debian-Ubuntu/ogp-panel-latest.deb || return 1
  yes_no "Install করবো?" && run apt-get install -y "$f"
}
i_multicraft() {
  say "Multicraft (license key লাগে, আগে Apache/PHP দরকার)"
  [ "$DRY_RUN" = 1 ] && return 0
  need_root && ensure curl || return 1
  local d; d=$(mktemp -d /opt/multicraft-setup.XXXXXX) || return 1
  run curl -fsSL --proto '=https' -o "$d/mc.tar.gz" https://www.multicraft.org/download/linux64 && run tar -xzf "$d/mc.tar.gz" -C "$d" || return 1
  yes_no "setup.sh চালাবো?" && ( cd "$d/multicraft" && ./setup.sh )
}
i_whmcs() {
  say "WHMCS paid software: আপনার account থেকে নামানো zip ফাইল লাগবে।"
  [ "$DRY_RUN" = 1 ] && return 0
  need_root || return 1
  local z d=/var/www/whmcs; ask "WHMCS zip-এর path:" z
  [ -f "$z" ] || { err "ফাইল নেই"; return 1; }
  [ -e "$d" ] && { err "$d আগে থেকেই আছে"; return 1; }
  port_busy 8088 && { err "Port 8088 ব্যস্ত"; return 1; }
  php_stack 8.3 && svc_up mariadb php8.3-fpm nginx || return 1
  run mkdir -p "$d" "$STATE_DIR" && run unzip -q "$z" -d "$d" || return 1
  make_db tr1qz_whmcs || return 1
  ( umask 077; printf 'db=tr1qz_whmcs\nuser=tr1qz_whmcs\npassword=%s\n' "$DB_PASS" >"$STATE_DIR/whmcs.db" )
  local root=$d; [ -d "$d/whmcs" ] && root=$d/whmcs
  chown -R www-data:www-data "$d"; vhost whmcs "$root" 8088 8.3
  warn "ionCube Loader নিজে install করতে হবে, তারপর http://$(ip4):8088/install খুলুন"
  note "Database তথ্য: $STATE_DIR/whmcs.db"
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
  [ "$DRY_RUN" = 1 ] && { note "(dry-run) backup: ${list[*]:-কিছু নেই}"; return 0; }
  if [ -s "$STATE_DIR/$id.db" ]; then
    mkdir -p "$STATE_DIR/dumps" && chmod 700 "$STATE_DIR" "$STATE_DIR/dumps"
    ( umask 077; mariadb-dump --single-transaction "tr1qz_$id" >"$STATE_DIR/dumps/$id.sql" ) || { err "Database dump ব্যর্থ, backup বাতিল"; return 1; }
    list+=("$STATE_DIR/dumps/$id.sql")
  elif [[ $id == pterodactyl || $id == convoy || $id == pelican ]]; then
    warn "এই panel-এর database আলাদা করে dump করতে হবে, archive-এ শুধু ফাইল থাকবে"
  fi
  [ ${#list[@]} -gt 0 ] || { err "Backup করার মতো data পাওয়া যায়নি"; return 1; }
  [ -n "$c" ] && have docker && run docker stop "$c"
  BK_TAG=$id bk_create "${list[@]}"; local rc=$?
  [ -n "$c" ] && have docker && run docker start "$c"
  return $rc
}
confirm_word() {   # destructive actions need the panel id typed back
  [ "$DRY_RUN" = 1 ] && return 0
  local a; ask "নিশ্চিত হতে '$1' লিখুন:" a; [ "$a" = "$1" ]
}
tk_update() {
  local id=$1 r u d v p a c img tmp
  need_root || return 1
  if r=$(lv_meta "$id"); then
    IFS='|' read -r u d v p a <<<"$r"
    [ "$DRY_RUN" = 1 ] && { note "(dry-run) backup → নতুন release → composer → migrate"; return 0; }
    [ -e "$d/artisan" ] || { err "Install করা নেই"; return 1; }
    tk_backup "$id" || { err "Backup ছাড়া update করবো না"; return 1; }
    art "$d" "$v" down
    if [[ $u == git:* ]]; then run git -C "$d" -c safe.directory="$d" pull --ff-only
    else tmp=$(mktemp); run curl -fsSL "$u" -o "$tmp" && run tar -xzf "$tmp" -C "$d"; fi || { rm -f "${tmp:-}"; art "$d" "$v" up; return 1; }
    rm -f "${tmp:-}"
    ( cd "$d" && COMPOSER_ALLOW_SUPERUSER=1 "php$v" "$(command -v composer)" install --no-dev --optimize-autoloader --no-interaction ) ||
      warn "composer পুরো হয়নি, উপরের error দেখুন"
    art "$d" "$v" migrate --force && art "$d" "$v" optimize:clear
    local rc=$?
    chown -R www-data:www-data "$d"; art "$d" "$v" up
    run systemctl restart "tr1qz-q-$id" 2>/dev/null
    [ $rc -eq 0 ] && good "Update শেষ"; return $rc
  fi
  if is_container "$id" && [[ $(method_of "$id") == fn ]] && [ "$id" != easypanel ]; then
    c=$(svc_of "$id"); c=${c#d:}
    [ "$DRY_RUN" = 1 ] && { note "(dry-run) $c: image pull করে নতুন করে বানানো হতো"; return 0; }
    img=$(docker inspect -f '{{.Config.Image}}' "$c" 2>/dev/null) || { err "Container নেই"; return 1; }
    run docker pull "$img" && tk_backup "$id" || return 1
    warn "Container নতুন করে বানানো হবে, volume-এর data থাকবে"
    yes_no "চালিয়ে যাবো?" || return 1
    run docker rm -f "$c" && panel_install "$id"; return
  fi
  if p=$(pkg_of "$id"); then run apt-get update && run apt-get install --only-upgrade -y "$p"; return; fi
  case $id in
    cloudpanel) run clp-update ;;
    cpanel)     run /scripts/upcp ;;
    plesk)      run plesk installer --select-release-current --upgrade-installed-components ;;
    convoy)     say "Official update guide অনুসরণ করুন (আগে Backup দিন)" ;;
    *) say "$id নিজের dashboard বা installer দিয়ে update হয়।" ;;
  esac
}
tk_ssl() {
  local id=$1 d port dom
  need_root || return 1
  ask "Domain:" dom; [[ $dom =~ ^[A-Za-z0-9.-]+\.[A-Za-z]{2,}$ ]] || { err "ভুল domain"; return 1; }
  if [ -e "/etc/nginx/sites-available/tr1qz-$id.conf" ]; then
    [ "$DRY_RUN" = 1 ] && { note "(dry-run) certbot --nginx -d $dom"; return 0; }
    pkg certbot python3-certbot-nginx || return 1
    local conf="/etc/nginx/sites-available/tr1qz-$id.conf"
    sed -i "s/server_name .*;/server_name $dom;/; s/listen [0-9]\+;/listen 80;/" "$conf"
    run nginx -t && run systemctl reload nginx && run certbot --nginx -d "$dom" || return 1
    d=$(lv_meta "$id" | cut -d'|' -f2); [ -f "$d/.env" ] && env_set "$d/.env" APP_URL "https://$dom"
    good "https://$dom"
  else
    port=$(port_of "$id")
    ensure certbot || return 1
    run certbot certonly --standalone -d "$dom"
    note "Certificate: /etc/letsencrypt/live/$dom/  (panel ${port:+port $port-এ }এই path দিন)"
  fi
}
tk_health() {
  local id=$1 s port code
  s=$(svc_of "$id"); port=$(port_of "$id")
  case $s in
    d:*) if [ "$(docker inspect -f '{{.State.Running}}' "${s#d:}" 2>/dev/null)" = true ]; then good "Container চলছে"; else err "Container চলছে না"; fi ;;
    s:*) if systemctl is-active --quiet "${s#s:}" 2>/dev/null; then good "Service চলছে"; else err "Service চলছে না"; fi ;;
  esac
  if [ -n "$port" ]; then
    if port_busy "$port"; then good "Port $port শুনছে"; else err "Port $port বন্ধ"; fi
    code=$(curl -ks -o /dev/null -m 8 -w '%{http_code}' "http://127.0.0.1:$port" 2>/dev/null)
    [ "$code" = 000 ] && code=$(curl -ks -o /dev/null -m 8 -w '%{http_code}' "https://127.0.0.1:$port" 2>/dev/null)
    if [[ $code =~ ^[234] ]]; then good "Web response: HTTP $code"; else warn "Web response: HTTP ${code:-000}"; fi
  fi
  note "Disk: $(df -h / | awk 'NR==2{print $4" খালি ("$5" ব্যবহৃত)"}')"
}
tk_firewall() {
  local port a; port=$(port_of "$1")
  [ -n "$port" ] || { warn "Port জানা নেই"; return; }
  need_root && ensure ufw || return 1
  ask "Port $port: [a] খুলুন  [d] বন্ধ করুন:" a
  case $a in a) run ufw allow "$port/tcp" ;; d) run ufw delete allow "$port/tcp" ;; esac
  note "UFW চালু না থাকলে Security Center থেকে চালু করুন"
}
tk_uninstall() {
  local id=$1 r u d v p a c
  need_root || return 1
  if r=$(lv_meta "$id"); then
    IFS='|' read -r u d v p a <<<"$r"
    warn "$d, nginx site আর worker সরবে। Database থেকে যাবে।"
    confirm_word "$id" || { warn "বাতিল"; return 1; }
    [ "$DRY_RUN" = 1 ] && { note "(dry-run)"; return 0; }
    [ -d "$d" ] || { err "Install করা নেই"; return 1; }
    run systemctl disable --now "tr1qz-q-$id" 2>/dev/null
    run rm -f "/etc/systemd/system/tr1qz-q-$id.service" "/etc/cron.d/tr1qz-$id" "/etc/nginx/sites-enabled/tr1qz-$id.conf" "/etc/nginx/sites-available/tr1qz-$id.conf"
    mkdir -p "$BK_DIR/removed" && chmod 700 "$BK_DIR" "$BK_DIR/removed"
    run mv "$d" "$BK_DIR/removed/$id-$(date +%Y%m%d-%H%M%S)"
    run systemctl reload nginx 2>/dev/null || run service nginx reload
    good "সরানো হয়েছে (ফাইল রাখা আছে $BK_DIR/removed-এ)"
  elif is_container "$id" && [[ $(method_of "$id") == fn ]]; then
    c=$(svc_of "$id"); c=${c#d:}
    warn "Container '$c' মুছবে, volume থেকে যাবে।"
    confirm_word "$id" && run docker rm -f "$c"
  elif p=$(pkg_of "$id"); then
    confirm_word "$id" && run apt-get remove -y "$p"
  else
    warn "$id-এর জন্য নিরাপদ এক-ক্লিক uninstall নেই।"
    note "Vendor-এর uninstaller ব্যবহার করুন, অথবা OS reinstall দিন।"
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
  [ "$DRY_RUN" = 1 ] && { note "(dry-run) $BOT_DIR-এ bot বানানো হতো"; return 0; }
  say "discord.com/developers থেকে bot token আর আপনার Server ID, User ID লাগবে।"
  local tok guild admins
  printf '  Bot token: '; read -rs tok; echo
  ask "Server (guild) ID:" guild
  ask "Admin user ID (একাধিক হলে comma):" admins
  [ -n "$tok" ] && [[ $tok =~ ^[A-Za-z0-9_.-]+$ ]] && [[ $guild =~ ^[0-9]{15,21}$ ]] && [[ $admins =~ ^[0-9]{15,21}(,[0-9]{15,21})*$ ]] || { err "তথ্য ঠিক নয়"; pause; return 1; }
  pkg python3 python3-venv openssh-client || return 1
  run python3 -m venv "$BOT_DIR/venv" && run "$BOT_DIR/venv/bin/pip" install -q 'discord.py>=2.4,<3' || { err "discord.py install হয়নি"; pause; return 1; }
  bot_code >"$BOT_DIR/bot.py"
  mkdir -p "$ETC_DIR" && chmod 700 "$ETC_DIR"
  ( umask 077; printf '{"token":"%s","guild":"%s","admins":[%s]}\n' "$tok" "$guild" "$admins" >"$ETC_DIR/bot.json" )
  [ -x "$BIN" ] || self_install
  printf '[Unit]\nDescription=TR1QZ Discord bot\nAfter=network-online.target\nWants=network-online.target\n\n[Service]\nEnvironment=HOME=/root\nExecStart=%s/venv/bin/python %s/bot.py\nRestart=on-failure\nRestartSec=10\n\n[Install]\nWantedBy=multi-user.target\n' "$BOT_DIR" "$BOT_DIR" >/etc/systemd/system/tr1qz-bot.service
  run systemctl daemon-reload && run systemctl enable --now tr1qz-bot && run systemctl restart tr1qz-bot && good "Bot চালু হয়েছে"
  note "Invite-এর সময় scopes: bot, applications.commands"
  pause
}
bot_addhost() {
  need_root && ensure ssh-keygen openssh-client || return 1
  local name target port
  ask "VPS-এর ছোট নাম:" name; [[ $name =~ ^[a-z0-9-]{1,20}$ && $name != local ]] || { err "a-z, 0-9, - ব্যবহার করুন"; pause; return; }
  ask "user@ip:" target; [[ $target =~ ^[A-Za-z0-9_][A-Za-z0-9_.-]*@[A-Za-z0-9][A-Za-z0-9.-]*$ ]] || { err "ভুল format"; pause; return; }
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
  good "যোগ হয়েছে: $name"
  say "ওই VPS-এর ~/.ssh/authorized_keys-এ এই লাইনটা যোগ করুন:"
  cat "$ETC_DIR/bot_key.pub"; pause
}
bot_ctl() { case $1 in status) run systemctl status tr1qz-bot --no-pager ;; logs) run journalctl -u tr1qz-bot -n 60 --no-pager ;; off) need_root && run systemctl disable --now tr1qz-bot ;; esac; pause; }
m_bot() {
  menu "Discord Bot" "Setup / Update::bot_setup" "Add a VPS::bot_addhost" "Status::bot_ctl status" "Logs::bot_ctl logs" "Stop::bot_ctl off"
}

# ------------------------------ self manage ---------------------------------
self_install() {
  need_root || return 1
  local src=${BASH_SOURCE[0]}
  [ -f "$src" ] || { err "ফাইল থেকে চালান: sudo bash tr1qz.sh --install"; return 1; }
  run install -m 755 "$src" "$BIN" && good "হয়ে গেছে। এখন শুধু লিখুন:  tr1qz"
}
self_uninstall() {
  need_root || return 1
  run systemctl disable --now tr1qz-backup.timer 2>/dev/null
  run rm -f "$BIN" /etc/systemd/system/tr1qz-backup.service /etc/systemd/system/tr1qz-backup.timer
  good "Command সরানো হয়েছে (backup আর $ETC_DIR রাখা আছে)"
}
usage() {
  cat <<EOF
TR1QZ GUI - AIO v$TR_VERSION
  tr1qz                  menu খুলবে
  tr1qz info             system status
  tr1qz audit            security audit
  tr1qz list             সব panel
  tr1qz install <id>     panel install
  tr1qz backup           encrypted backup
  tr1qz health <id>      panel health check
  tr1qz update <id>      panel update
  tr1qz uninstall <id>   panel সরানো
  tr1qz bot              Discord bot setup
  --dry-run              কী হবে শুধু দেখাবে, কিছু বদলাবে না
  --no-anim              animation বন্ধ
  --install | --uninstall | --version | --help
EOF
}
m_main() {
  menu "Main Menu" "Hosting & Apps::m_hosting" "Server Toolbox::m_tools" "Security Center::m_security" \
    "Backup Vault::m_backup" "Discord Bot::m_bot" "Live Dashboard::live_dashboard" "Install 'tr1qz' command::install_here"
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
    '') [ -t 0 ] || [ -n "${TR1QZ_ALLOW_PIPE:-}" ] || { err "Terminal থেকে চালান"; return 1; }
        intro; m_main; printf '\n  %sTR1QZ বন্ধ হলো। আবার দেখা হবে।%s\n\n' "$C4" "$N" ;;
    info) stats ;;
    audit) audit ;;
    list) local r; for r in "${PANELS[@]}"; do IFS='|' read -r a b c _ <<<"$r"; printf '  %-13s %-22s %s\n' "$a" "$b" "$c"; done ;;
    install) [ -n "${2:-}" ] || { usage; return 1; }; panel_install "$2" ;;
    backup) bk_create ;;
    bot) bot_setup ;;
    health|update|uninstall)
      panel_row "${2:-}" >/dev/null || { err "Panel id দিন (tr1qz list)"; return 1; }; "tk_$1" "$2" ;;
    --install) self_install ;;
    --uninstall) self_uninstall ;;
    --version|-v) echo "TR1QZ GUI - AIO v$TR_VERSION" ;;
    --help|-h) usage ;;
    *) usage; return 1 ;;
  esac
}
main "$@"
