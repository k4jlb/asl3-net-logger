#!/bin/bash
# ======================================================================
#  ASL3 Net Logger - installer for AllStarLink 3 (ASL3) nodes
#
#  Adds a web page to your node for running a net: press Start Net, and
#  every station that links to your node is logged with call sign, name,
#  location, time in and time out. Press End Net for a roster you can
#  print or save as a spreadsheet. Built by K4JLB.
#
#  Install:     sudo bash install-net-logger.sh YOURNODE
#  Check only:  sudo bash install-net-logger.sh YOURNODE --check
#  Remove:      sudo bash install-net-logger.sh --uninstall
#
#  Run it with --help for the options.
#
#  It never edits rpt.conf, StumpyWare, AllScan, Allmon or Apache's own
#  settings. It only adds its own files (listed by --check).
#
#  ASL3 Net Logger - Copyright (C) 2026 K4JLB
#  This program is free software: you can redistribute it and/or modify it
#  under the terms of the GNU General Public License as published by the Free
#  Software Foundation, either version 3 of the License, or (at your option)
#  any later version. It is distributed in the hope that it will be useful,
#  but WITHOUT ANY WARRANTY; without even the implied warranty of
#  MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE. See the GNU General
#  Public License for details: the LICENSE file, or https://www.gnu.org/licenses/
# ======================================================================
case "$(head -c 3000 "$0" 2>/dev/null)" in *$'\r'*) echo "This file was saved with Windows line endings. Fix it with:  sed -i 's/\r\$//' $0   and run it again."; exit 1;; esac

VERSION="@VERSION@"
MARK="net-logger-installer-v1"
WEB=/var/www/html/net-logger
DATA=/var/lib/net-logger
NETS=$DATA/nets
LIVE=$DATA/live
LOOK=$DATA/lookup
HASH=$DATA/access.hash
CONF=/etc/net-logger.conf
QRZCONF=/etc/net-logger-qrz.conf
POLL=/usr/local/sbin/net-logger-poll
UNIT=/etc/systemd/system/net-logger.service
BK=/var/backups/net-logger
RPT=/etc/asterisk/rpt.conf
AST=/usr/sbin/asterisk
STAMP=$(date +%Y%m%d-%H%M%S)

NODES=()
YES=0
PWSET=0
QRZSET=""
DELNETS=0
MODE=install
CHANGED=0
UPDATE=0
STAGED=0      # new files lie beside the old ones, not in use yet
BKFILE=""

# ----------------------------------------------------------------------
#  Small helpers
# ----------------------------------------------------------------------
say()  { printf '%s\n' "$*"; }
note() { printf '  - %s\n' "$*"; }
warn() { printf '  WARNING: %s\n' "$*"; }
die() {
  printf '\nERROR: %s\n' "$*" >&2
  if [ "$STAGED" = 1 ]; then rm -rf "$WEB/.new" "$POLL.new" "$UNIT.new"; fi
  if [ "$CHANGED" = 1 ] && [ -n "$BKFILE" ]; then   # 0.8.32: an update: the way back is the backup, not remove
    printf '\nThe update stopped part-way. Your saved nets are not touched. To put the old version back, run:\n  sudo tar -xzf %s -C /\n  sudo systemctl daemon-reload\n  sudo systemctl restart net-logger\n' "$BKFILE" >&2
  elif [ "$UPDATE" = 1 ]; then
    printf 'The old version is still in place and works as before.\n' >&2
  elif [ "$CHANGED" = 1 ] && [ "$MODE" = install ]; then
    printf '\nThe install stopped part-way. To remove what was added, run:\n  sudo bash %s --uninstall\n' "$0" >&2
  elif [ "$CHANGED" = 0 ]; then
    printf 'Nothing on this node was changed.\n' >&2
  fi
  exit 1
}
ask() {
  [ "$YES" = 1 ] && return 0
  local a
  printf '\n  %s\n  Type  y  and press Enter to go ahead, or just press Enter to cancel: ' "$1"
  read -r a </dev/tty 2>/dev/null || { printf '\n'; return 1; }
  case "$a" in y|Y|yes|YES|Yes) return 0 ;; *) return 1 ;; esac
}
usage() {
  cat <<'EOF_USAGE'
ASL3 Net Logger installer

  Install:     sudo bash install-net-logger.sh YOURNODE [MORE NODES]
  Check only:  sudo bash install-net-logger.sh YOURNODE --check
               (looks at your node and changes nothing)
  Remove:      sudo bash install-net-logger.sh --uninstall

Options:
  --check         run the checks only, change nothing
  --password      set a new password for the Net Logger page (needs it installed)
  --qrz           look up names on QRZ.com: asks for your QRZ user name and
                  password (needs it installed). Without it, names come from
                  HamDB.org (free, no account)
  --qrz-off       stop using QRZ.com and forget the QRZ login
  --yes           do not ask for confirmation
  --uninstall     remove everything this installer added, and the names it looked
                  up online (saved nets are kept)
  --delete-nets   with --uninstall: also delete the saved nets and rosters
  --help          show this text
EOF_USAGE
}
# 0.8.32: put a file with a password in it in place, whole or not at all, and never readable by others on the way
put_private() {
  ( umask 077; printf '%s\n' "$2" > "$1.tmp" ) 2>/dev/null && chown root:www-data "$1.tmp" && chmod 640 "$1.tmp" && mv -f "$1.tmp" "$1" && return 0
  rm -f "$1.tmp"; return 1
}
# a file we may replace: missing, or written by this installer
ours() { [ ! -e "$1" ] || grep -q "$MARK" "$1" 2>/dev/null; }

# ----------------------------------------------------------------------
#  The files this installer writes (from the src/ folder of the repo)
# ----------------------------------------------------------------------
emit_poll() { cat <<'NL_EOF_POLL'
@@FILE:src/net-logger-poll.sh@@
NL_EOF_POLL
}
emit_unit() { cat <<'NL_EOF_UNIT'
@@FILE:src/net-logger.service@@
NL_EOF_UNIT
}
emit_common() { cat <<'NL_EOF_COMMON'
@@FILE:src/web/common.php@@
NL_EOF_COMMON
}
emit_index() { cat <<'NL_EOF_INDEX'
@@FILE:src/web/index.php@@
NL_EOF_INDEX
}
emit_roster() { cat <<'NL_EOF_ROSTER'
@@FILE:src/web/roster.php@@
NL_EOF_ROSTER
}
emit_regulars() { cat <<'NL_EOF_REGULARS'
@@FILE:src/web/regulars.php@@
NL_EOF_REGULARS
}
emit_chat() { cat <<'NL_EOF_CHAT'
@@FILE:src/web/chat.php@@
NL_EOF_CHAT
}
emit_css() { cat <<'NL_EOF_CSS'
@@FILE:src/web/style.css@@
NL_EOF_CSS
}

# ----------------------------------------------------------------------
#  Arguments
# ----------------------------------------------------------------------
for a in "$@"; do
  case "$a" in
    --check) MODE=check ;;
    --uninstall) MODE=uninstall ;;
    --password) PWSET=1 ;;
    --qrz) QRZSET=on ;;
    --qrz-off) QRZSET=off ;;
    --delete-nets) DELNETS=1 ;;
    --yes|-y) YES=1 ;;
    --help|-h) usage; exit 0 ;;
    *) if [[ $a =~ ^[0-9]{3,7}$ ]]; then NODES+=("$a"); else usage; die "Not understood: $a"; fi ;;
  esac
done
[ "$(id -u)" = 0 ] || die "Run it with sudo, for example:  sudo bash $0 YOURNODE"

# ----------------------------------------------------------------------
#  Uninstall
# ----------------------------------------------------------------------
if [ "$MODE" = uninstall ]; then
  say "ASL3 Net Logger: remove"
  say "This removes the Net Logger page, its background service and its settings file."
  # 0.8.32: looked at first, so another program's service is never stopped, and nothing is removed from under it
  ours "$UNIT" || die "$UNIT was not made by this installer, so nothing was removed. Another program may be using that name."
  if [ "$DELNETS" = 1 ]; then say "It ALSO deletes every saved net and roster in $DATA."; else say "Your saved nets in $DATA are kept (add --delete-nets to delete them too)."; fi
  ask "Remove ASL3 Net Logger?" || { say "Cancelled. Nothing was changed."; exit 0; }
  CHANGED=1
  if [ -f "$UNIT" ]; then
    systemctl disable --now net-logger.service >/dev/null 2>&1
    rm -f "$UNIT" && note "removed the background service"
    systemctl daemon-reload
  fi
  ours "$POLL" && rm -f "$POLL"
  if [ -d "$WEB" ] && grep -q "$MARK" "$WEB/index.php" 2>/dev/null; then rm -rf "$WEB" && note "removed the web page $WEB"; fi
  ours "$CONF" && rm -f "$CONF"
  if [ -f "$QRZCONF" ] && ours "$QRZCONF"; then rm -f "$QRZCONF" && note "removed the QRZ login"; fi
  rm -f "$NETS/qrz-session"
  if [ -d "$LOOK" ]; then rm -rf "$LOOK" && note "removed the names it looked up online"; fi
  if [ "$DELNETS" = 1 ] && [ -d "$DATA" ]; then rm -rf "$DATA" && note "deleted the saved nets"; fi
  say ""
  say "ASL3 Net Logger is removed. Backups from earlier updates stay in $BK (delete that folder if you do not want them)."
  exit 0
fi

# ----------------------------------------------------------------------
#  Password only
# ----------------------------------------------------------------------
set_password() {
  local p1 p2
  while :; do
    printf '\n  Choose a password for the Net Logger page (at least 6 characters): '
    read -rs p1 </dev/tty || die "No password was typed."
    printf '\n  Type it again: '
    read -rs p2 </dev/tty || die "No password was typed."
    printf '\n'
    [ "$p1" = "$p2" ] || { say "  They did not match. Try again."; continue; }
    [ ${#p1} -ge 6 ] || { say "  Too short. Try again."; continue; }
    break
  done
  # the password goes to PHP on standard input, never on a command line
  p1=$(printf '%s' "$p1" | php -r 'echo password_hash(stream_get_contents(STDIN), PASSWORD_DEFAULT);')
  [ ${#p1} -ge 50 ] || die "Could not save the password."
  put_private "$HASH" "$p1" || die "Could not save the password (is the disk full?). An earlier password still works."
  note "password saved"
}
if [ "$PWSET" = 1 ] && [ "$MODE" = install ] && [ ${#NODES[@]} = 0 ]; then
  [ -d "$DATA" ] || die "ASL3 Net Logger is not installed yet."
  command -v php >/dev/null || die "PHP is missing."
  set_password; exit 0
fi

# ----------------------------------------------------------------------
#  QRZ.com login only (for looking up names when a call sign is typed in)
# ----------------------------------------------------------------------
if [ -n "$QRZSET" ]; then
  [ -d "$WEB" ] && [ -d "$NETS" ] || die "ASL3 Net Logger is not installed yet."
  ours "$QRZCONF" || die "$QRZCONF is already there and was not made by this installer. Nothing was changed."
  if [ "$QRZSET" = off ]; then
    rm -f "$QRZCONF" "$NETS/qrz-session"
    say "QRZ.com is no longer used. Names are looked up on HamDB.org (free, no account)."
    exit 0
  fi
  command -v php >/dev/null || die "PHP is missing."
  say "Look up names on QRZ.com"
  say "  Full names and towns need a QRZ 'XML Logbook Data' subscription. With a free QRZ"
  say "  account QRZ sends only part of the details; HamDB.org fills in when QRZ has no name."
  printf '\n  Your QRZ.com user name (usually your call sign): '
  read -r QU </dev/tty || die "No user name was typed."
  QU=$(printf '%s' "$QU" | tr -cd 'A-Za-z0-9._@/-' | cut -c1-60)
  [ -n "$QU" ] || die "No user name was typed."
  printf '  Your QRZ.com password (not shown): '
  IFS= read -rs QP </dev/tty || die "No password was typed."
  printf '\n'
  [ -n "$QP" ] || die "No password was typed."
  case $QP in *'"'*|*'\'*) die "Passwords with a \" or \\ in them cannot be used here." ;; esac
  # check the login with QRZ now (the password goes to PHP on standard input, never on a command line)
  R=$(printf '%s\n%s' "$QU" "$QP" | php -r '
    $in = explode("\n", stream_get_contents(STDIN), 2);
    $o = ["http" => ["method" => "POST", "timeout" => 10, "header" => "Content-Type: application/x-www-form-urlencoded\r\n",
          "content" => http_build_query(["username" => $in[0], "password" => $in[1] ?? "", "agent" => "asl3-net-logger"])]];
    $x = @file_get_contents("https://xmldata.qrz.com/xml/current/", false, stream_context_create($o));
    if ($x === false) { echo "NONET"; exit; }
    if (preg_match("/<Key>/", $x)) { preg_match("/<SubExp>(.*?)<\/SubExp>/", $x, $m); echo "OK|", trim($m[1] ?? ""); exit; }
    preg_match("/<Error>(.*?)<\/Error>/", $x, $m); echo "BAD|", trim($m[1] ?? "no answer");' 2>/dev/null)
  case $R in
    OK*) S=${R#OK|}
         if [ "$(printf '%s' "$S" | tr A-Z a-z)" = non-subscriber ]; then note "QRZ login works (free account: QRZ sends only part of the details)"
         else note "QRZ login works (subscription until $S)"; fi ;;
    NONET) warn "QRZ.com could not be reached just now. The login is saved anyway; check the internet on this node." ;;
    *) die "QRZ did not accept that login (${R#BAD|}). Nothing was saved." ;;
  esac
  Q=$(echo "# $MARK"; echo "# QRZ.com login for ASL3 Net Logger name lookups. Only root and the web page can read it."
    echo "# Remove it with:  sudo bash install-net-logger.sh --qrz-off"
    printf 'QRZ_USER="%s"\nQRZ_PASS="%s"' "$QU" "$QP")
  put_private "$QRZCONF" "$Q" || die "Could not save the QRZ login (is the disk full?)."
  rm -f "$NETS/qrz-session"
  note "QRZ login saved in $QRZCONF (readable only by root and the web page)"
  say "Done. Call signs you type in on the net page are now looked up on QRZ.com first."
  exit 0
fi

# ----------------------------------------------------------------------
#  Checks (change nothing)
# ----------------------------------------------------------------------
[ ${#NODES[@]} -gt 0 ] || { usage; die "Type your node number after the file name."; }
say "ASL3 Net Logger $VERSION: checking this node"
[ -x "$AST" ] || die "Asterisk was not found at $AST. Is this an AllStarLink 3 node?"
"$AST" -rx "core show version" >/dev/null 2>&1 || die "Asterisk is not running, or cannot be reached. Start it and try again."
note "Asterisk is running"
for n in "${NODES[@]}"; do
  if grep -qE "^\[$n\]" "$RPT" 2>/dev/null || "$AST" -rx "rpt localnodes" 2>/dev/null | grep -qx "[[:space:]]*${n}[[:space:]]*"; then note "node $n found"
  else die "Node $n is not set up on this server ($RPT has no [$n] section)."; fi
done
id asterisk >/dev/null 2>&1 || die "There is no 'asterisk' user on this node."
command -v systemctl >/dev/null || die "systemd is needed."
NEEDPKG=()
[ -d /etc/apache2 ] && command -v apache2ctl >/dev/null || NEEDPKG+=(apache2)
command -v php >/dev/null || NEEDPKG+=(php)
if command -v php >/dev/null && ! ls /etc/apache2/mods-enabled/php*.load >/dev/null 2>&1; then NEEDPKG+=(libapache2-mod-php); fi
if [ ${#NEEDPKG[@]} -gt 0 ]; then note "missing: ${NEEDPKG[*]} (the installer can add them)"; else note "Apache and PHP are installed"; fi
if command -v curl >/dev/null; then note "curl is installed (for looking up missing names online)"
else NEEDPKG+=(curl); note "missing: curl (for looking up missing names online; the installer can add it)"; fi
id www-data >/dev/null 2>&1 || [ ${#NEEDPKG[@]} -gt 0 ] || die "There is no 'www-data' user (the web server's user)."
for f in "$POLL" "$UNIT" "$CONF" "$WEB/index.php"; do
  ours "$f" || die "$f is already there and was not made by this installer. Nothing was changed."
done
UPDATE=0; [ -f "$UNIT" ] && UPDATE=1
if [ -s "$QRZCONF" ]; then note "name lookup: QRZ.com (login set up), HamDB.org when QRZ has no name"
else note "name lookup: HamDB.org (free). To use QRZ.com too: sudo bash $0 --qrz"; fi
if [ "$UPDATE" = 1 ]; then note "Net Logger is already installed: this will update it to $VERSION (your password and saved nets are kept)"; fi

say ""
say "It will add only these:"
say "  $WEB/   (the web page)"
say "  $DATA/   (saved nets; kept when you update or remove)"
say "  $LOOK/   (names and towns looked up online, once per call sign, a node list if this node has none,"
say "            and the newest version number on GitHub, read once a day; removed with --uninstall)"
say "  $POLL   (the background logger)"
say "  $UNIT   (starts it at boot; it sleeps when no net is started)"
say "  $CONF   (your node number and call sign)"
[ ${#NEEDPKG[@]} -gt 0 ] && say "  and the packages: ${NEEDPKG[*]}"
say "It does not change rpt.conf, StumpyWare, AllScan, Allmon or Apache's settings."

if [ "$MODE" = check ]; then say ""; say "Check only: nothing was changed."; exit 0; fi

ask "Install ASL3 Net Logger $VERSION for node ${NODES[*]}?" || { say "Cancelled. Nothing was changed."; exit 0; }

# ----------------------------------------------------------------------
#  Install
# ----------------------------------------------------------------------
if [ ${#NEEDPKG[@]} -gt 0 ]; then
  say "Adding ${NEEDPKG[*]} ..."
  CHANGED=1
  DEBIAN_FRONTEND=noninteractive apt-get install -y "${NEEDPKG[@]}" >/dev/null || die "Could not install ${NEEDPKG[*]}."
  id www-data >/dev/null 2>&1 || die "There is no 'www-data' user after installing Apache."
fi

# keep the call sign from an earlier install
NC=""
[ -f "$CONF" ] && NC=$(sed -n 's/^NETCONTROL="\{0,1\}\([A-Za-z0-9\/-]*\)"\{0,1\}$/\1/p' "$CONF" | head -1)
if [ -z "$NC" ] && [ "$YES" = 0 ]; then
  printf '\n  Your call sign, shown as net control (you can change it when you start a net).\n  Type it, or just press Enter to skip: '
  read -r NC </dev/tty || NC=""
  NC=$(printf '%s' "$NC" | tr -cd 'A-Za-z0-9/-' | tr a-z A-Z | cut -c1-15)
fi

if [ "$UPDATE" = 1 ]; then
  # 0.8.32: no update without a good backup to go back to
  B=(); for f in "$WEB" "$POLL" "$UNIT" "$CONF"; do [ -e "$f" ] && B+=("$f"); done
  mkdir -p "$BK" && chmod 700 "$BK" && tar -czf "$BK/net-logger-before-$STAMP.tgz" "${B[@]}" 2>/dev/null \
    || { rm -f "$BK/net-logger-before-$STAMP.tgz"; die "Could not save a backup of the old version in $BK (is the disk full?)."; }
  note "backup of the old version: $BK/net-logger-before-$STAMP.tgz"
else CHANGED=1; fi

# data folders: nets = the web page's, live = the background logger's (the web page can only read it)
install -d -o root -g root -m 755 "$DATA"
install -d -o www-data -g asterisk -m 2750 "$NETS"   # the logger (asterisk group) reads which net is running
install -d -o asterisk -g www-data -m 2750 "$LIVE"
install -d -o asterisk -g www-data -m 2750 "$LOOK"   # names the logger looked up online; the web page reads them

# 0.8.32: every new file is first written beside the old ones and checked. Only when all of them are good do they
# take the place of the old ones, so a full disk can never leave half a page or half a logger.
install -d -o root -g root -m 755 "$WEB"
STAGED=1; rm -rf "$WEB/.new"; install -d -o root -g root -m 700 "$WEB/.new"   # the web server cannot read it
NOROOM="Could not write the new files (is the disk full?)."
for f in common index roster regulars chat; do
  "emit_$f" > "$WEB/.new/$f.php" && php -l "$WEB/.new/$f.php" >/dev/null 2>&1 || die "$NOROOM"
done
emit_css  > "$WEB/.new/style.css" || die "$NOROOM"
emit_poll > "$POLL.new" && bash -n "$POLL.new" 2>/dev/null && chmod 755 "$POLL.new" || die "$NOROOM"
emit_unit > "$UNIT.new" && chmod 644 "$UNIT.new" || die "$NOROOM"
chmod 644 "$WEB/.new"/* || die "$NOROOM"

# settings (a LOOKUP="off" or UPDATE_CHECK="off" line someone added by hand is kept)
LK=""; UC=""
[ -f "$CONF" ] && grep -qiE '^[[:space:]]*LOOKUP[[:space:]]*=[[:space:]]*"?off"?[[:space:]]*$' "$CONF" && LK=off
[ -f "$CONF" ] && grep -qiE '^[[:space:]]*UPDATE_CHECK[[:space:]]*=[[:space:]]*"?off"?[[:space:]]*$' "$CONF" && UC=off
CT=$(echo "# $MARK"; echo "# ASL3 Net Logger settings. Run the installer again to change the nodes."; echo "NODES=\"${NODES[*]}\""; echo "NETCONTROL=\"$NC\""
  if [ "$LK" = off ]; then echo 'LOOKUP="off"   # online name lookup turned off'; fi
  if [ "$UC" = off ]; then echo 'UPDATE_CHECK="off"   # daily "newer version" check turned off'; fi)
printf '%s\n' "$CT" > "$CONF.tmp" && chmod 644 "$CONF.tmp" || { rm -f "$CONF.tmp"; die "$NOROOM"; }

# all good: now they take the old ones' place
CHANGED=1; [ "$UPDATE" = 1 ] && BKFILE=$BK/net-logger-before-$STAMP.tgz
mv -f "$WEB/.new"/* "$WEB"/ && rmdir "$WEB/.new" && mv -f "$CONF.tmp" "$CONF" && mv -f "$POLL.new" "$POLL" && mv -f "$UNIT.new" "$UNIT" \
  || die "Could not put the new files in place."
STAGED=0
note "web page installed in $WEB"

# the background logger
systemctl daemon-reload || die "systemd did not take the new service file."
systemctl restart net-logger.service || die "The background logger did not start. See: journalctl -u net-logger"
note "background logger started"
BOOT=1; systemctl enable net-logger.service >/dev/null 2>&1 || BOOT=0

if [ ! -s "$HASH" ] || [ "$PWSET" = 1 ]; then
  if [ "$YES" = 1 ] && [ ! -s "$HASH" ]; then warn "no password set yet. Run: sudo bash $0 --password"
  elif [ "$YES" = 0 ]; then set_password; fi
fi

# a quick look that the web server really runs the page
# a quick look that the web server really runs the page. Many nodes send http to https, and use their own
# certificate, so follow the redirect and accept the node's own certificate for this local check only.
PAGEOK=0
if command -v curl >/dev/null; then
  for u in http://127.0.0.1/net-logger/ https://127.0.0.1/net-logger/; do
    if curl -skL -m 5 "$u" 2>/dev/null | grep -q "Net Logger"; then PAGEOK=1; break; fi
  done
fi
if [ "$PAGEOK" = 1 ]; then note "the page answers"
else warn "could not open the page from this node (tried http and https on 127.0.0.1). Check that Apache is running and serves PHP."; fi

say ""
say "ASL3 Net Logger $VERSION is installed."
if [ "$BOOT" = 0 ]; then   # 0.8.32
  warn "the background logger runs now, but it is NOT set to start by itself after a reboot. To set that, run:"
  say "   sudo systemctl enable net-logger"
fi
say "Open it in a browser at:  http://THIS-NODE/net-logger/"
for ip in $(hostname -I 2>/dev/null); do [[ $ip == *:* ]] || say "   http://$ip/net-logger/"; done
say "To remove it later:  sudo bash $0 --uninstall"
