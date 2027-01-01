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

VERSION="0.8.32"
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
#!/bin/bash
# net-logger-installer-v1
# ======================================================================
#  ASL3 Net Logger - background service (runs as the asterisk user)
#
#  While a net is started (the web page writes the file
#  /var/lib/net-logger/nets/active), this asks Asterisk every few seconds
#  which nodes are linked, and writes who joined and who left to
#  /var/lib/net-logger/live/<net id>.events.
#
#  When no net is started it only looks for that one file and sleeps;
#  it does not talk to Asterisk at all.
#
#  It only READS from Asterisk ("rpt nodes", "rpt lstats", "rpt xnode",
#  "echolink dbdump"). It never changes a setting, never connects or disconnects
#  anything, and never writes outside /var/lib/net-logger/live and
#  /var/lib/net-logger/lookup.
#
#  Name lookup (turned off only by LOOKUP="off" in /etc/net-logger.conf): when
#  a call sign shows up that it has not asked about before, it asks HamDB.org
#  (free, no login; US, Canada, Australia and a few more) ONCE for the
#  name and town, and keeps the answer in /var/lib/net-logger/lookup/names.txt
#  for good. The same call sign is never asked twice. At most one question
#  at a time, at most LOOKUPS_PER_MIN a minute, each given up after a few
#  seconds, and after a failure (no internet) it waits 10 minutes. The
#  lookup runs beside the logger, so it never slows the logging.
#
#  Once a day it also reads the newest published version number (one short
#  line from GitHub) into /var/lib/net-logger/lookup/latest-version.txt, so the
#  page can show "newer version available". Nothing is downloaded or installed,
#  and nothing about this node is sent. UPDATE_CHECK="off" in the settings file
#  turns it off.
#
#  Event lines (one per line, newest last):
#    <epoch> START <node>     the first round of a new net
#    <epoch> J <station>      a station was seen linked (joined)
#    <epoch> L <station>      a station was no longer linked (left)
#    <epoch> GAP <epoch2>     nothing was logged from epoch2 until now
#                             (the node or this service was restarted)
#
#  Who is talking (0.8.22): while a net runs it also asks "rpt xnode" about
#  twice a second and writes /var/lib/net-logger/live/<net id>.talk, one line:
#    <epoch> <rf 0|1> <node> <node> ...
#  the stations linked STRAIGHT to the node that are keyed up right now. A
#  link with other nodes behind it (a hub) is never listed: the node cannot
#  tell who behind it is talking. rf is 1 while the node's own receiver
#  (the repeater) hears someone; who that is cannot be known.
# ======================================================================
set -u
umask 027

BASE=${NL_BASE:-/var/lib/net-logger}
AST=${NL_ASTERISK:-/usr/sbin/asterisk}
EVERY=${NL_EVERY:-5}          # seconds between rounds while a net runs
TALK=${NL_TALK:-0.5}          # 0.8.22: seconds between looks at who is talking and who linked in (0 = do not look; 0.8.29: half a second, was 1)
# 0.8.29: a node with StumpyWare: its own watcher (one open line to Asterisk) writes this small file the moment the links
# change. When it changes, the links are looked at right away. Only read, never needed: without it the half second counts.
SWLINKS=${NL_SWLINKS:-/run/connect-lookup/links.txt}
IDLE=${NL_IDLE:-5}            # seconds between looks when no net runs
ONCE=${NL_ONCE:-0}            # tests only: do one round, then stop
ACTIVE=$BASE/nets/active
LIVE=$BASE/live
LOOK=$BASE/lookup
CACHE=$LOOK/names.txt
CONF=${NL_CONF:-/etc/net-logger.conf}   # LOOKUP="off" in it turns the online name lookup off (it is always on otherwise)
CURL=${NL_CURL:-curl}
LOOKUP_URL=${NL_LOOKUP_URL:-https://api.hamdb.org}
LOOKUPS_PER_MIN=${NL_LOOKUPS_PER_MIN:-10}
PAST_NETS=${NL_PAST_NETS:-30}          # at start, look up typed check-ins of this many recent nets
LOOKUP_PAUSE=${NL_LOOKUP_PAUSE:-600}   # seconds to wait after a lookup failed (offline)
NAMEFILES=${NL_NAMEFILES:-"/var/log/asterisk/node-history/people.txt"}
NODELISTS=${NL_NODELISTS:-"/var/www/html/connect-lookup/names.txt /var/lib/asterisk/astdb.txt /var/log/asterisk/astdb.txt /var/lib/net-logger/lookup/astdb.txt"}
# Our own copy of the AllStarLink node list (node|call|description|location), so linked nodes get a call
# sign on any ASL3 node, with or without StumpyWare or Allmon3. Fetched only when the node's own copy
# (/var/lib/asterisk/astdb.txt, kept by asl3-update-astdb) is missing or more than 2 days old.
ASTDB_URL=${NL_ASTDB_URL:-https://allmondb.allstarlink.org/allmondb.php}
ASTDB_OWN=$LOOK/astdb.txt
ASTDB_SYS=${NL_ASTDB_SYS:-/var/lib/asterisk/astdb.txt}
# Once a day: the newest published version number (a one-line file on GitHub), so the page can show a
# red "newer version available". Read-only notice: nothing is downloaded or installed. UPDATE_CHECK="off"
# in /etc/net-logger.conf turns it off.
VER_URL=${NL_VER_URL:-https://raw.githubusercontent.com/k4jlb/asl3-net-logger/main/VERSION}
VER_FILE=$LOOK/latest-version.txt

cur_id=""
last_good=0
declare -A have=()

# 0.8.32: add one whole line to a file, or nothing at all: after a write that failed (disk full) the piece that did
# get in is cut off again. Returns 1 when the line is not in, so it can be tried again later.
add_line() {
  local s
  s=$(stat -c %s "$1" 2>/dev/null) || s=0
  { printf '%s\n' "$2" >> "$1"; } 2>/dev/null && return 0
  truncate -c -s "$s" "$1" 2>/dev/null
  return 1
}

# the stations linked to node $1, one per line. Returns 1 when Asterisk did not answer,
# so a missed answer is never taken to mean "everyone left".
linked() {
  local node=$1 raw lst l f x dir
  local -a parts
  local -A s=()
  raw=$("$AST" -rx "rpt nodes $node" 2>/dev/null) || return 1
  [[ $raw == *"CONNECTED NODES"* ]] || return 1
  while IFS= read -r l; do
    [[ $l == *'*'* ]] && continue
    IFS=',' read -r -a parts <<< "$l"
    for f in "${parts[@]}"; do
      f=${f//[$' \t\r']/}
      [[ $f =~ ^[TR]([0-9A-Za-z-]{1,20})$ ]] || continue
      x=${BASH_REMATCH[1]}
      [ "$x" = "$node" ] && continue
      s[$x]=1
    done
  done <<< "$raw"
  # a listen-only (monitor) link is left out of "rpt nodes" but is in "rpt lstats"
  if lst=$("$AST" -rx "rpt lstats $node" 2>/dev/null); then
    while read -r x _ _ dir l; do
      [ "$dir" = IN ] || [ "$dir" = OUT ] || continue
      [[ $l == *ESTABLISHED* ]] || continue
      [[ $x =~ ^[0-9A-Za-z-]{1,20}$ ]] || continue
      [ "$x" = "$node" ] && continue
      s[$x]=1
    done <<< "$lst"
  fi
  for x in "${!s[@]}"; do printf '%s\n' "$x"; done
  return 0
}

# EchoLink stations show as 3 + their 6-digit EchoLink number. Save the call sign that
# Asterisk's EchoLink module knows for it, so the roster can show it after they leave.
el_name() {
  local n=$1 id c names=$LIVE/$cur_id.names
  id=$((10#${n:1}))
  grep -q "^$n|" "$names" 2>/dev/null && return 0
  c=$("$AST" -rx "echolink dbdump" 2>/dev/null | awk -F'|' -v i="$id" '$1 == i { print $2; exit }')
  c=${c//[^0-9A-Za-z\/-]/}
  [ -n "$c" ] && add_line "$names" "$n|$c"
  return 0
}

# ---------------------------------------------------------------- name lookup
declare -a queue=()
declare -A queued=()
declare -A tries=()
lk_pid=""; lk_call=""; lk_last=0; lk_wait_until=0
net_mtime=""

lookup_on() {
  [ -x "$(command -v "$CURL" 2>/dev/null)" ] || return 1
  ! grep -qiE '^[[:space:]]*LOOKUP[[:space:]]*=[[:space:]]*"?off"?[[:space:]]*$' "$CONF" 2>/dev/null
}

# the call sign in a label: first word, EchoLink -L/-R taken off, only if it looks like a call sign
callsign() {
  local w p
  local -a parts
  w=${1%%[ ,]*}; IFS=/ read -r -a parts <<< "$w"
  for p in "${parts[@]}"; do w=$(callsign_part "$p"); [ -n "$w" ] && { printf '%s' "$w"; return 0; }; done   # 0.8.32: VP9/K4JLB is K4JLB
  return 1
}
callsign_part() {
  local w=$1
  w=${w^^}; w=${w%-[A-Z0-9]}; w=${w%-[A-Z0-9][A-Z0-9]}
  [[ $w =~ ^([A-Z][A-Z0-9]{0,2}|[0-9][A-Z][A-Z0-9]?|[0-9]{2}[A-Z])[0-9][A-Z]{1,4}$ ]] && printf '%s' "$w"
}

want() {   # put a call sign in line for a lookup: once ever per call sign (the answer, name AND town, is kept)
  local c
  c=$(callsign "$1") || return 0
  [ -n "$c" ] && [ -z "${queued[$c]:-}" ] || return 0
  queued[$c]=1
  # every call sign is asked once, even when StumpyWare or My regulars already has a name,
  # because those often have no town. The name you already have still wins on the page.
  grep -q "^$c|" "$CACHE" 2>/dev/null || queue+=("$c")
}

# a station that linked: find its call sign (node list, EchoLink, or the label itself)
want_station() {
  local x=$1 c="" f
  if [[ $x =~ ^3[0-9]{6}$ ]]; then
    c=$(grep -m1 "^$x|" "$LIVE/$cur_id.names" 2>/dev/null | cut -d'|' -f2)
  elif [[ $x =~ ^[0-9]+$ ]]; then
    for f in $NODELISTS; do
      c=$(grep -m1 "^$x|" "$f" 2>/dev/null | cut -d'|' -f2)
      [ -n "$c" ] && break
    done
  else
    c=$x
  fi
  [ -n "$c" ] && want "$c"
  return 0
}

# the typed-in call signs of a net's file that still have no name (the web page looks most of them up
# itself when Add is pressed; this catches the ones it could not reach, and older nets)
typed_calls() {
  php -r '$n = json_decode((string)@file_get_contents($argv[1]), true);
    if (!is_array($n)) exit;
    foreach (($n["walkins"] ?? []) as $w) if (is_array($w) && (trim((string)($w["name"] ?? "")) === "" || trim((string)($w["loc"] ?? "")) === "")) echo preg_replace("/[^A-Za-z0-9\/-]/", "", (string)($w["call"] ?? "")), "\n";
    foreach (($n["edits"] ?? []) as $e) if (is_array($e) && ($e["call"] ?? "") !== "" && (trim((string)($e["name"] ?? "")) === "" || trim((string)($e["loc"] ?? "")) === "")) echo preg_replace("/[^A-Za-z0-9\/-]/", "", (string)$e["call"]), "\n";' "$1" 2>/dev/null
}

# RF check-ins net control typed: their call signs come from the net's file (read only when it changed)
want_typed() {
  local f=$BASE/nets/$cur_id.json m c
  m=$(stat -c '%.Y %i %s' "$f" 2>/dev/null) || return 0   # 0.8.32: to the smallest part of a second: two saves in one second are two
  [ "$m" = "$net_mtime" ] && return 0
  net_mtime=$m
  while read -r c; do want "$c"; done < <(typed_calls "$f")
}

# once when the logger starts: RF check-ins typed in the last nets that still have no name
# (for example from before this lookup worked) are put in line too. Same once-per-call-sign rule.
want_past() {
  local f c
  for f in $(ls -1 "$BASE"/nets/[0-9]*-[0-9]*.json 2>/dev/null | sort | tail -n "$PAST_NETS"); do
    while read -r c; do want "$c"; done < <(typed_calls "$f")
  done
  return 0
}

# keep our own node list fresh (at most one try every 6 hours, in the background, never slows the logging)
nl_pid=""; nl_last=0
nodelist_step() {
  local t
  if [ -n "$nl_pid" ]; then kill -0 "$nl_pid" 2>/dev/null && return 0; wait "$nl_pid" 2>/dev/null; nl_pid=""; fi
  t=$(date +%s)
  [ $((t - nl_last)) -ge 21600 ] || return 0
  nl_last=$t
  lookup_on || return 0
  [ -d "$LOOK" ] && [ -w "$LOOK" ] || return 0
  # the node's own list is fresh: nothing to do
  [ -s "$ASTDB_SYS" ] && [ -n "$(find "$ASTDB_SYS" -mmin -2880 2>/dev/null)" ] && return 0
  # ours is less than a day old: nothing to do
  [ -s "$ASTDB_OWN" ] && [ -n "$(find "$ASTDB_OWN" -mmin -1440 2>/dev/null)" ] && return 0
  (
    tmp=$ASTDB_OWN.tmp.$$
    "$CURL" -fsS --compressed -L --max-redirs 3 --max-time 60 --connect-timeout 10 --max-filesize 20000000 \
      -A "asl3-net-logger" -o "$tmp" "$ASTDB_URL" 2>/dev/null || { rm -f "$tmp"; exit 1; }
    # only plain node|call|... lines; a short or odd answer is thrown away
    LC_ALL=C tr -d '\000-\011\013\014\016-\037\177-\377' < "$tmp" | grep -E '^[0-9]{3,7}\|' > "$tmp.ok" || { rm -f "$tmp" "$tmp.ok"; exit 1; }   # 0.8.32: also when it could not be written whole
    rm -f "$tmp"
    if [ "$(wc -l < "$tmp.ok")" -ge 25 ]; then mv -f "$tmp.ok" "$ASTDB_OWN"; else rm -f "$tmp.ok"; exit 1; fi
  ) & nl_pid=$!
  if [ "$ONCE" = 1 ]; then wait "$nl_pid" || true; nl_pid=""; fi
}

# the newest published version, at most once a day (after a failure: again in an hour), in the background
vc_pid=""; vc_last=0
vercheck_step() {
  local t
  if [ -n "$vc_pid" ]; then kill -0 "$vc_pid" 2>/dev/null && return 0; wait "$vc_pid" 2>/dev/null; vc_pid=""; fi
  t=$(date +%s)
  [ $((t - vc_last)) -ge 3600 ] || return 0
  vc_last=$t
  [ -x "$(command -v "$CURL" 2>/dev/null)" ] || return 0
  grep -qiE '^[[:space:]]*UPDATE_CHECK[[:space:]]*=[[:space:]]*"?off"?[[:space:]]*$' "$CONF" 2>/dev/null && { rm -f "$VER_FILE"; return 0; }
  [ -d "$LOOK" ] && [ -w "$LOOK" ] || return 0
  [ -s "$VER_FILE" ] && [ -n "$(find "$VER_FILE" -mmin -1440 2>/dev/null)" ] && return 0
  (
    v=$("$CURL" -fsS -L --max-redirs 3 --max-time 15 --connect-timeout 8 --max-filesize 1000 -A "asl3-net-logger" "$VER_URL" 2>/dev/null \
        | head -c 64 | head -n 1 | tr -d '\r[:space:]')
    [[ $v =~ ^[0-9]+(\.[0-9]+){1,3}$ ]] || exit 1
    printf '%s\n' "$v" > "$VER_FILE.tmp" && mv -f "$VER_FILE.tmp" "$VER_FILE"
  ) & vc_pid=$!
  if [ "$ONCE" = 1 ]; then wait "$vc_pid" || true; vc_pid=""; fi
}

# ask HamDB about one call sign; writes "CALL|name|place|time" (empty name = not found). Runs in the background.
ask_one() {
  local c=$1 j line
  # HamDB answers on /v1/...; the old short address only sends a "moved" note (no names), so follow
  # at most a few moves (-L), in case the site moves again.
  j=$("$CURL" -fsS -L --max-redirs 3 --proto-redir http,https --max-time 6 --connect-timeout 4 --max-filesize 20000 \
        -A "asl3-net-logger" "$LOOKUP_URL/v1/$c/json/asl3-net-logger" 2>/dev/null) || return 1
  line=$(printf '%s' "$j" | php -r '
    $d = json_decode(stream_get_contents(STDIN), true);
    $h = $d["hamdb"] ?? null;
    if (!is_array($h)) exit(1);
    $st = strtoupper((string)($h["messages"]["status"] ?? ""));
    $cs = $h["callsign"] ?? [];
    $t = function ($s) { $s = trim(preg_replace("/[^\p{L}\p{N} .,\x27-]+/u", " ", (string)$s)); $s = preg_replace("/\s+/", " ", $s);
                         return $s === "" ? "" : ucwords(strtolower($s), " -\x27"); };
    if ($st === "NOT_FOUND" || !is_array($cs) || strtoupper((string)($cs["call"] ?? "")) === "NOT_FOUND") { echo "|"; exit(0); }
    if ($st !== "OK") exit(1);
    $name = trim($t($cs["fname"] ?? "") . " " . $t($cs["name"] ?? ""));
    $town = $t($cs["addr2"] ?? ""); $state = strtoupper(trim((string)($cs["state"] ?? "")));
    $ctry = trim((string)($cs["country"] ?? ""));
    $place = $town;
    if (preg_match("/^[A-Z]{2}$/", $state)) $place = trim($place . ", " . $state, ", ");
    elseif ($ctry !== "" && stripos($ctry, "united states") === false) $place = trim($place . ", " . $t($ctry), ", ");
    echo substr($name, 0, 60), "|", substr($place, 0, 60);
  ' 2>/dev/null) || return 1
  [[ $line == *"|"* ]] || return 1
  ( flock -w 5 9 || exit 1; add_line "$CACHE" "$c|$line|$(date +%s)" ) 9>> "$CACHE.lock"
}

# one step of the lookup line: collect the last answer, start the next question if allowed
lookup_step() {
  local t
  if [ -n "$lk_pid" ]; then
    kill -0 "$lk_pid" 2>/dev/null && return 0          # still asking
    if ! wait "$lk_pid"; then
      # no answer (no internet, or the site is down): wait a while, and try this call sign at most 3 times
      lk_wait_until=$(( $(date +%s) + LOOKUP_PAUSE ))
      tries[$lk_call]=$(( ${tries[$lk_call]:-0} + 1 ))
      [ "${tries[$lk_call]}" -ge 3 ] || queue=("$lk_call" "${queue[@]}")
    fi
    lk_pid=""; lk_call=""
  fi
  [ ${#queue[@]} -gt 0 ] || return 0
  lookup_on || return 0
  [ -d "$LOOK" ] && [ -w "$LOOK" ] || return 0
  t=$(date +%s)
  [ "$t" -ge "$lk_wait_until" ] || return 0
  [ $((t - lk_last)) -ge $(( 60 / (LOOKUPS_PER_MIN > 0 ? LOOKUPS_PER_MIN : 1) )) ] || return 0
  lk_call=${queue[0]}; queue=("${queue[@]:1}")
  grep -q "^$lk_call|" "$CACHE" 2>/dev/null && { lk_call=""; return 0; }   # answered meanwhile
  lk_last=$t
  ask_one "$lk_call" & lk_pid=$!
  if [ "$ONCE" = 1 ]; then wait "$lk_pid" || true; lk_pid=""; fi
}

# a net deleted on the web page leaves its log here (the page cannot delete in this folder):
# remove the logs of nets that no longer exist. Only while no net runs, at most every 10 minutes.
last_tidy=0
tidy() {
  local t f id
  t=$(date +%s)
  [ $((t - last_tidy)) -ge 600 ] || [ "$ONCE" = 1 ] || return 0
  last_tidy=$t
  # 0.8.32: when the nets cannot be seen (folder missing or not readable) none is taken for deleted
  [ -r "$BASE/nets" ] && [ -x "$BASE/nets" ] || return 0
  for f in "$LIVE"/*.events; do
    [ -f "$f" ] || continue
    id=$(basename "$f" .events)
    [[ $id =~ ^[0-9]{8}-[0-9]{6}$ ]] || continue
    [ -e "$BASE/nets/$id.json" ] && continue
    [ -n "$(find "$f" -mmin +60 2>/dev/null)" ] || continue   # never a net that is just starting
    rm -f "$LIVE/$id.events" "$LIVE/$id.names" "$LIVE/$id.now" "$LIVE/$id.talk"
  done
}

nap() { [ "$ONCE" = 1 ] && exit 0; sleep "$1"; }

# 0.8.22: who is keyed up right now, from "rpt xnode": RPT_ALINKS lists the links straight to this node
# as NAME + mode (T/R/C) + K (keyed) or U, and RPT_LINKS lists every node in the network, each straight
# link followed by the nodes behind it. A straight link with nodes behind it is a hub: left out.
net_set=""
talk_step() {
  local node=$1 f=$2 raw l al="" ln="" rf=0 e x cur="" out=""
  local -a parts
  local -A adj=() hub=() key=() all=()
  raw=$("$AST" -rx "rpt xnode $node" 2>/dev/null) || { rm -f "$f"; return 0; }
  while IFS= read -r l; do
    l=${l//$'\r'/}
    case "$l" in
      RPT_ALINKS=*) al=${l#RPT_ALINKS=} ;;
      RPT_LINKS=*) ln=${l#RPT_LINKS=} ;;
      RPT_RXKEYED=1) rf=1 ;;
    esac
  done <<< "$raw"
  IFS=',' read -r -a parts <<< "$al"
  for e in "${parts[@]:1}"; do
    e=${e//[[:space:]]/}
    [[ $e =~ ^([0-9A-Za-z-]{1,20})([TRC])([KU])$ ]] || continue
    x=${BASH_REMATCH[1]}
    [ "$x" = "$node" ] && continue
    adj[$x]=1; [ "${BASH_REMATCH[2]}" = C ] && all[c$x]=1 || all[$x]=1
    [ "${BASH_REMATCH[2]}" != C ] && [ "${BASH_REMATCH[3]}" = K ] && key[$x]=1
  done
  IFS=',' read -r -a parts <<< "$ln"
  for e in "${parts[@]:1}"; do
    e=${e//[[:space:]]/}
    [[ $e =~ ^([TRC])([0-9A-Za-z-]{1,20})$ ]] || continue
    x=${BASH_REMATCH[2]}
    [ "${BASH_REMATCH[1]}" = C ] && all[c$x]=1 || all[$x]=1
    if [ -n "${adj[$x]:-}" ]; then cur=$x
    elif [ -n "$cur" ] && [ "$x" != "$node" ]; then hub[$cur]=1
    fi
  done
  for x in "${!key[@]}"; do [ -z "${hub[$x]:-}" ] && out+=" $x"; done
  # 0.8.27: every node in this answer (c = still connecting). When that changes, someone linked in or left (net_nap)
  net_set="${!all[*]}"
  printf '%s %s%s\n' "$(date +%s)" "$rf" "$out" > "$f.tmp" && mv -f "$f.tmp" "$f"
}
# the wait between rounds while a net runs: a look at who is talking twice a second
net_nap() {
  local node=$1 f=$2 end=$((SECONDS + EVERY)) was first=1
  if [ "$TALK" = 0 ]; then rm -f "$f"; nap "$EVERY"; return; fi
  while :; do
    was=$net_set
    talk_step "$node" "$f"
    [ "$ONCE" = 1 ] && exit 0
    # 0.8.27: the links changed since the last look: do the full look at who is linked now, not at the end
    # of the 5 seconds, so a station that links in or leaves shows on the page at once
    [ "$net_set" = "$was" ] || { [ "$first" = 0 ] || sleep 0.2; return 0; }
    first=0
    [ "$SECONDS" -lt "$end" ] || return 0
    quick_wait || return 0
  done
}
# 0.8.29: wait TALK seconds, but stop at once (1) when StumpyWare's list of links changes. Looks 10 times a second with
# bash's own tools (no program is started).
WFD=""; { exec {WFD}<> <(:); } 2>/dev/null || WFD=""
sw_now() { SW=""; [ -r "$SWLINKS" ] && SW=$(<"$SWLINKS"); } 2>/dev/null
quick_wait() {
  local was i n=5
  if [ -z "$WFD" ] || [ "$TALK" != 0.5 ] || [ ! -r "$SWLINKS" ]; then sleep "$TALK"; return 0; fi
  for ((i = 0; i < n; i++)); do
    read -r -t 0.1 -u "$WFD" _
    was=$SW_SEEN; sw_now; SW_SEEN=$SW
    [ "$SW" = "$was" ] || [ -z "$SW" ] || return 1
  done
  return 0
}
SW_SEEN=""

want_past

while :; do
  id=""; node=""
  if [ -f "$ACTIVE" ] && [ ! -L "$ACTIVE" ]; then
    read -r id node _ < "$ACTIVE" 2>/dev/null || true
  fi
  # the web page writes this file; accept only the exact shapes it writes
  if ! [[ $id =~ ^[0-9]{8}-[0-9]{6}$ && $node =~ ^[0-9]{3,7}$ ]]; then
    cur_id=""; have=(); last_good=0; net_mtime=""
    lookup_step   # finish the ones still in line after End Net
    nodelist_step
    vercheck_step
    tidy
    nap "$IDLE"; continue
  fi
  ev=$LIVE/$id.events
  nowf=$LIVE/$id.now

  if [ "$id" != "$cur_id" ]; then
    # a net we have not followed yet in this run: a new net, or the same net after a restart
    cur_id=$id; have=(); last_good=0; net_mtime=""
    if [ -f "$nowf" ]; then
      { read -r last_good; while read -r x; do [ -n "$x" ] && have[$x]=1; done; } < "$nowf"
    fi
    [[ $last_good =~ ^[0-9]+$ ]] || last_good=0
    # after a restart (an update), stations already linked are looked up too (once ever, as always)
    for x in "${!have[@]}"; do want_station "$x"; done
    t=$(date +%s)
    if [ ! -s "$ev" ]; then
      add_line "$ev" "$t START $node" || { cur_id=""; nap "$IDLE"; continue; }   # 0.8.32: the disk is full: try again, lose nothing
    elif [ "$last_good" -gt 0 ] && [ $((t - last_good)) -gt $((EVERY * 6)) ]; then
      add_line "$ev" "$t GAP $last_good" || { cur_id=""; nap "$IDLE"; continue; }
    fi
  fi

  if list=$(linked "$node"); then
    t=$(date +%s)
    unset now; declare -A now=()
    while read -r x; do [ -n "$x" ] && now[$x]=1; done <<< "$list"
    for x in "${!now[@]}"; do
      if [ -z "${have[$x]:-}" ]; then
        add_line "$ev" "$t J $x" || { unset "now[$x]"; continue; }   # 0.8.32: not written down: still new at the next look
        [[ $x =~ ^3[0-9]{6}$ ]] && el_name "$x"
        want_station "$x"
      fi
    done
    for x in "${!have[@]}"; do
      [ -n "${now[$x]:-}" ] || add_line "$ev" "$t L $x" || now[$x]=1   # not written down: looked at again at the next round
    done
    have=()
    for x in "${!now[@]}"; do have[$x]=1; done
    last_good=$t
    l=$t; for x in "${!have[@]}"; do l+=$'\n'$x; done
    { printf '%s\n' "$l" > "$nowf.tmp"; } 2>/dev/null && mv -f "$nowf.tmp" "$nowf"
  fi
  want_typed
  lookup_step
  nodelist_step
  vercheck_step
  net_nap "$node" "$LIVE/$id.talk"
done
NL_EOF_POLL
}
emit_unit() { cat <<'NL_EOF_UNIT'
# net-logger-installer-v1
[Unit]
Description=ASL3 Net Logger (logs who links during a net; idle when no net is started)
After=asterisk.service

[Service]
User=asterisk
ExecStart=/usr/local/sbin/net-logger-poll
Restart=always
RestartSec=5
NoNewPrivileges=yes
ProtectSystem=full
ProtectHome=yes
PrivateTmp=yes
ReadWritePaths=/var/lib/net-logger/live /var/lib/net-logger/lookup

[Install]
WantedBy=multi-user.target
NL_EOF_UNIT
}
emit_common() { cat <<'NL_EOF_COMMON'
<?php
// net-logger-installer-v1
// ASL3 Net Logger - shared code for the web pages.
// The pages only write in /var/lib/net-logger/nets (owned by the web server).
// They READ the background service's files in /var/lib/net-logger/live and, when they
// are there, the node lists other programs keep (AllStarLink astdb.txt, StumpyWare's
// name files). They never change any of those.

const NL_VERSION = '0.8.32';
const NL_BASE  = '/var/lib/net-logger';
const NL_NETS  = NL_BASE . '/nets';
const NL_LIVE  = NL_BASE . '/live';
define('NL_LATEST', getenv('NL_TEST_LATEST') ?: NL_BASE . '/lookup/latest-version.txt');   // newest published version, saved once a day by the background logger
const NL_UPDATE_URL = 'https://github.com/k4jlb/asl3-net-logger#update';
const NL_LOOKUP = NL_BASE . '/lookup/names.txt';   // names the background logger looked up online (CALL|name|place|time)
const NL_HASH  = NL_BASE . '/access.hash';
const NL_CONF  = '/etc/net-logger.conf';
// optional QRZ.com login (root:www-data, 640), made by: install-net-logger.sh --qrz. (The getenv() values are for the tests only.)
define('NL_QRZ_CONF', getenv('NL_TEST_QRZ_CONF') ?: '/etc/net-logger-qrz.conf');
define('NL_QRZ_KEY', getenv('NL_TEST_QRZ_KEY') ?: NL_NETS . '/qrz-session');   // QRZ's session key, kept so we log in only once in a while
define('NL_QRZ_URL', getenv('NL_TEST_QRZ_URL') ?: 'https://xmldata.qrz.com/xml/current/');
define('NL_HAMDB_URL', getenv('NL_TEST_HAMDB_URL') ?: 'https://api.hamdb.org');
const NL_LOOKUP_SECS = 4;                          // each online question is given up after this many seconds
const NL_ID_RE = '/^[0-9]{8}-[0-9]{6}$/';
const NL_TRIVIA_GAP = 15;     // 0.8.6 (20 s in 0.8.17, 15 s since 0.8.21): a second +1 for the same call sign within 15 seconds (from any screen) is not counted
const NL_EVERY_GRACE = 15;    // stations seen in the first 15 seconds were already there at Start Net

// ---------------------------------------------------------------- time zone
// PHP often defaults to UTC; use the node's own time zone so times match the clock on the wall.
(function () {
    $tz = '';
    if (is_readable('/etc/timezone')) $tz = trim((string)@file_get_contents('/etc/timezone'));
    if ($tz === '' && is_link('/etc/localtime')) {
        $l = (string)@readlink('/etc/localtime');
        $p = strpos($l, 'zoneinfo/');
        if ($p !== false) $tz = substr($l, $p + 9);
    }
    if ($tz === '' || !@date_default_timezone_set($tz)) date_default_timezone_set('UTC');
})();

function h($s) { return htmlspecialchars((string)$s, ENT_QUOTES | ENT_SUBSTITUTE, 'UTF-8'); }

// 0.8.24: text that is always good UTF-8. Node lists other programs keep can hold accented letters in the old
// one-byte style (Latin-1); those are turned into normal letters. A letter cut in half at the end is dropped.
function nl_utf8($s) {
    $s = (string)$s;
    if (preg_match('//u', $s)) return $s;
    $cut = preg_replace('/[\xC0-\xFF][\x80-\xBF]{0,2}$/', '', $s);
    if (strlen($s) > 50 && preg_match('//u', $cut)) return $cut;   // only a long text can have been cut
    return preg_replace_callback('/[\x80-\xFF]/', function ($m) { $o = ord($m[0]); return chr(0xC0 | ($o >> 6)) . chr(0x80 | ($o & 0x3F)); }, $s);
}
// the first $max letters, never half a letter (works without PHP's mbstring)
function nl_cut($s, $max) { return preg_match('/^.{0,' . (int)$max . '}/us', nl_utf8($s), $m) ? $m[0] : ''; }

// ---------------------------------------------------------------- settings
function nl_conf() {
    static $c = null;
    if ($c !== null) return $c;
    $c = ['NODES' => []];
    if (is_readable(NL_CONF)) {
        foreach (file(NL_CONF, FILE_IGNORE_NEW_LINES | FILE_SKIP_EMPTY_LINES) as $ln) {
            if (preg_match('/^\s*NODES\s*=\s*"?([0-9 ]+)"?\s*$/', $ln, $m))
                $c['NODES'] = array_values(array_filter(preg_split('/\s+/', trim($m[1])), function ($n) { return preg_match('/^[0-9]{3,7}$/', $n); }));
            elseif (preg_match('/^\s*NETCONTROL\s*=\s*"?([A-Za-z0-9\/-]{0,15})"?\s*$/', $ln, $m))
                $c['NETCONTROL'] = strtoupper($m[1]);
        }
    }
    return $c;
}

// ---------------------------------------------------------------- login
function nl_session() {
    if (session_status() === PHP_SESSION_ACTIVE) return;
    session_name('netlogger');
    session_set_cookie_params(['lifetime' => 0, 'path' => '/net-logger/', 'httponly' => true, 'samesite' => 'Strict',
                               'secure' => (!empty($_SERVER['HTTPS']) && $_SERVER['HTTPS'] !== 'off')]);
    session_start();
    if (empty($_SESSION['csrf'])) $_SESSION['csrf'] = bin2hex(random_bytes(16));
}

function nl_logged_in() { nl_session(); return !empty($_SESSION['ok']); }

function nl_try_login($pw) {
    nl_session();
    $hash = is_readable(NL_HASH) ? trim((string)@file_get_contents(NL_HASH)) : '';
    if ($hash !== '' && password_verify((string)$pw, $hash)) {
        session_regenerate_id(true);
        $_SESSION['ok'] = 1;
        $_SESSION['csrf'] = bin2hex(random_bytes(16));
        return true;
    }
    sleep(2);   // slows down anyone guessing
    return false;
}

function nl_csrf_ok() {
    nl_session();
    return isset($_POST['csrf']) && is_string($_POST['csrf']) && hash_equals($_SESSION['csrf'], $_POST['csrf']);
}

function nl_require_login() {
    if (nl_logged_in()) return;
    header('Location: ./');
    exit;
}

// ---------------------------------------------------------------- nets
function nl_net_file($id) { return NL_NETS . '/' . $id . '.json'; }

function nl_load_net($id) {
    if (!preg_match(NL_ID_RE, (string)$id)) return null;
    $f = nl_net_file($id);
    if (!is_readable($f)) return null;
    $n = json_decode((string)@file_get_contents($f), true);
    if (!is_array($n)) return null;
    // 0.8.27: in the file the lines stand one after the other, each with its own permanent number "n". Here they are
    // put under that number. (Lines from an older version have none: they get their place, or the next free number.)
    $w = is_array($n['walkins'] ?? null) ? $n['walkins'] : []; $by = []; $new = [];
    $next = (int)($n['wn'] ?? 0);
    foreach ($w as $x) if (is_array($x) && isset($x['n'])) $next = max($next, (int)$x['n'] + 1);
    foreach ($w as $i => $x) {
        if (!is_array($x)) continue;
        if (isset($x['call'])) $x['call'] = nl_fix_call($x['call']);   // 0.8.30: also in nets saved before
        if (isset($x['n']) && !isset($by[(int)$x['n']])) $k = (int)$x['n'];
        else $k = $next ? $next++ : null;
        if ($k === null) $new[(int)$i] = $x; else $by[$k] = $x;
    }
    $n['walkins'] = $by ?: $new;
    foreach (is_array($n['trivia'] ?? null) ? $n['trivia'] : [] as $c => $p) if (($g = nl_callsign((string)$c)) !== '' && $g !== (string)$c) {   // 0.8.30: points given to K04YOB go to KO4YOB
        $n['trivia'][$g] = min(999, (int)($n['trivia'][$g] ?? 0) + (int)$p); unset($n['trivia'][$c]);
    }
    if ($next) $n['wn'] = $next;
    return $n;
}

// one change to the nets and My regulars at a time (released when the request ends).
// 0.8.32: false when the lock cannot be had. Then the caller must change nothing: without it two screens could
// save over each other.
const NL_NOSAVE = 'That could not be saved, so nothing was changed. The node\'s disk may be full.';
const NL_NOREGS = 'My regulars could not be updated. The node\'s disk may be full. Change My regulars by hand later.';
const NL_NOLOCK = 'Nothing was changed: the node could not lock the net\'s files. Try again. If it keeps happening, run the installer again.';
function nl_lock() {
    $h = @fopen(NL_NETS . '/.lock', 'c');
    if ($h && @flock($h, LOCK_EX)) return $h;
    if ($h) fclose($h);
    return false;
}

// 0.8.32: put a whole new file in place of the old one, or leave the old one as it is (disk full, nothing to write)
function nl_put($tmp, $text, $file) {
    if (is_string($text) && $text !== '' && @file_put_contents($tmp, $text) === strlen($text) && @rename($tmp, $file)) return true;
    @unlink($tmp);
    return false;
}
// 0.8.32: a file that is there but cannot be read must not be replaced by a list that starts from nothing
function nl_unreadable($f) { return is_file($f) && @file_get_contents($f) === false; }

// $quiet: nothing on the list changed (only a tap's id is kept), so the other screens need not redraw
function nl_save_net(array &$n, $quiet = false) {
    if (!preg_match(NL_ID_RE, $n['id'] ?? '')) return false;
    if (!$quiet) $n['sv'] = (int)($n['sv'] ?? 0) + 1;   // 0.8.25: goes up with every save, so the other screens know at once that the list changed
    $f = nl_net_file($n['id']);
    $tmp = $f . '.tmp' . getmypid();
    // 0.8.24: never put an empty or half-written file in place of a good one (before, one badly stored letter
    // made the whole net unreadable, and the empty result was saved over it)
    // the lines are written one after the other (0, 1, 2 ...) with their number in "n", so 0.8.26 and older, which
    // find a line by its place, stay right when someone goes back to them in the middle of a net
    $f0 = $n; $f0['walkins'] = [];
    foreach ($n['walkins'] ?? [] as $i => $w) if (is_array($w)) $f0['walkins'][] = ['n' => (int)$i] + array_diff_key($w, ['n' => 1]);
    $j = json_encode($f0, JSON_PRETTY_PRINT | JSON_UNESCAPED_SLASHES | JSON_INVALID_UTF8_SUBSTITUTE);
    if (!is_string($j) || $j === '') return false;
    return nl_put($tmp, $j, $f);
}

// [id, node] of the net running now, or null
function nl_active() {
    $f = NL_NETS . '/active';
    if (!is_file($f) || is_link($f)) return null;
    $p = preg_split('/\s+/', trim((string)@file_get_contents($f)));
    if (count($p) < 2 || !preg_match(NL_ID_RE, $p[0]) || !preg_match('/^[0-9]{3,7}$/', $p[1])) return null;
    return [$p[0], $p[1]];
}

// every saved net, newest first
function nl_all_nets() {
    $out = [];
    foreach (glob(NL_NETS . '/*.json') ?: [] as $f) {
        $id = basename($f, '.json');
        if (!preg_match(NL_ID_RE, $id)) continue;
        $n = nl_load_net($id);
        if ($n) $out[] = $n;
    }
    usort($out, function ($a, $b) { return strcmp($b['id'], $a['id']); });
    return $out;
}

// ---------------------------------------------------------------- names
// node => ['call'=>, 'name'=>, 'loc'=>, 'desc'=>] from every list this node already has.
// Each file is read only if it is there; nothing is downloaded.
function nl_name_map($netId = null) {
    $m = [];
    $put = function ($node, $call, $desc, $loc) use (&$m) {
        $node = trim($node); if ($node === '') return;
        $e = $m[$node] ?? ['call' => '', 'name' => '', 'loc' => '', 'desc' => ''];
        if ($e['call'] === '' && trim($call) !== '') $e['call'] = trim($call);
        if ($e['desc'] === '' && trim($desc) !== '') $e['desc'] = trim($desc);
        if ($e['loc'] === '' && trim($loc) !== '') $e['loc'] = trim($loc);
        $m[$node] = $e;
    };
    $lines = function ($f) { return is_readable($f) ? (file($f, FILE_IGNORE_NEW_LINES | FILE_SKIP_EMPTY_LINES) ?: []) : []; };

    // the background service saved EchoLink call signs while the net ran
    if ($netId && preg_match(NL_ID_RE, $netId))
        foreach ($lines(NL_LIVE . "/$netId.names") as $ln) { $p = explode('|', $ln); if (count($p) >= 2) $put($p[0], $p[1], '', ''); }
    // StumpyWare (if installed): its name list and EchoLink list
    foreach ($lines('/var/www/html/connect-lookup/names.txt') as $ln) { $p = explode('|', $ln); if (count($p) >= 2) $put($p[0], $p[1], '', $p[3] ?? ''); }
    foreach ($lines('/var/log/asterisk/node-history/elnames.txt') as $ln) { $p = explode('|', $ln); if (count($p) >= 2) $put('3' . trim($p[0]), $p[1], '', ''); }
    // the AllStarLink node list (node|call|description|location), wherever this node keeps it
    foreach (['/var/lib/asterisk/astdb.txt', '/var/log/asterisk/astdb.txt', NL_BASE . '/lookup/astdb.txt'] as $f)
        foreach ($lines($f) as $ln) { $p = explode('|', $ln); if (count($p) >= 2) $put($p[0], $p[1], $p[2] ?? '', $p[3] ?? ''); }
    return $m;
}

// call sign => [person's name, place] from StumpyWare's lookups, if it is installed
function nl_people() {
    static $o = null;
    if ($o !== null) return $o;
    $o = [];
    foreach (['/var/log/asterisk/node-history/people.txt' => 0, '/var/log/asterisk/node-history/peopleloc.txt' => 1] as $f => $k) {
        if (!is_readable($f)) continue;
        foreach (file($f, FILE_IGNORE_NEW_LINES | FILE_SKIP_EMPTY_LINES) ?: [] as $ln) {
            $p = explode('|', $ln);
            if (count($p) < 2) continue;
            $c = strtoupper(trim($p[0]));
            if (!isset($o[$c])) $o[$c] = ['', ''];
            $o[$c][$k] = nl_utf8(trim($p[1]));
        }
    }
    return $o;
}

// call sign => [name, place] that the background logger looked up online (HamDB.org). Not-found answers are left out.
function nl_looked_up() {
    static $o = null;
    if ($o !== null) return $o;
    $o = [];
    if (!is_readable(NL_LOOKUP)) return $o;
    foreach (file(NL_LOOKUP, FILE_IGNORE_NEW_LINES | FILE_SKIP_EMPTY_LINES) ?: [] as $ln) {
        $p = explode('|', $ln);
        if (count($p) < 3 || trim($p[1]) === '') continue;
        $o[strtoupper(trim($p[0]))] = [nl_clean($p[1]), nl_clean($p[2])];
    }
    return $o;
}

// [name, place from StumpyWare, place looked up online] for a call sign from what this node knows, best first:
// My regulars (typed by net control) > StumpyWare's lookups > the online lookup. Hand edits on a line win over all of it.
function nl_who($call) {
    $c = nl_callsign($call);
    if ($c === '') return ['', '', ''];
    $mine = nl_my_regulars()[$c] ?? '';
    $pp = nl_people()[$c] ?? ['', ''];
    $lk = nl_looked_up()[$c] ?? ['', ''];
    return [$mine !== '' ? $mine : ($pp[0] !== '' ? $pp[0] : $lk[0]), $pp[1], $lk[1]];
}

// the call sign in the first word of a label ("KN4TRV HUB" -> KN4TRV), else ''. 0.8.32: also behind a prefix
// (VP9/K4JLB -> K4JLB) and the longer ones from other countries (VI2025AB): everything a check-in takes is known by it.
// The logger (callsign) and the page (plain) read a call sign the same way.
const NL_CALL_ANY = '^([A-Z][A-Z0-9]{0,2}|[0-9][A-Z][A-Z0-9]?|[0-9]{2}[A-Z])[0-9][A-Z]{1,4}$';
function nl_callsign($s) {
    foreach (explode('/', strtoupper(preg_split('/[\s,]+/', trim((string)$s))[0] ?? '')) as $w) {
        $w = preg_replace('/-[A-Z0-9]{1,2}$/', '', $w);   // EchoLink -L / -R
        $w = preg_replace('/^([A-Z])0(?=[0-9][A-Z]{1,4}$)/', '$1O', $w);   // 0.8.30: K04YOB (a zero) is KO4YOB: no call sign has a zero there
        if (preg_match('/' . NL_CALL_ANY . '/', $w) || preg_match('/' . NL_CALL_DX . '/', $w)) return $w;
    }
    return '';
}
// 0.8.30: a call sign as someone typed it, put right: a zero for the letter O (K04YOB), or a space or dot in it
// (KO4 YOB). Otherwise the same station could stand on the list twice, typed and linked. Anything else stays as typed.
function nl_fix_call($s) {
    $s = strtoupper(trim((string)$s));
    if (nl_callsign($s) === '') { $j = preg_replace('/[\s._]+/', '', $s); return nl_callsign($j) !== '' ? nl_callsign($j) : $s; }
    return preg_replace('/(^|\/)([A-Z])0(?=[0-9][A-Z]{1,4}(?![A-Z0-9]))/', '$1$2O', $s);
}
// 0.8.31 (Jerry's ask): is what was typed for a check-in a whole call sign? "JLB" is not. Only the form is checked, never
// online, so it works without internet: USA calls are 1 or 2 letters, one number, 1 to 3 letters; other countries
// have more forms (2E0ABC, VI2025AB). K4JLB/M, VP9/K4JLB, K4JLB-L and KO4 YOB are fine too. The page has the same two
// patterns and looks first, so the typing stays in the box.
const NL_CALL_US = '^([KNW][A-Z]?|A[A-L])[0-9][A-Z]{1,3}$';
const NL_CALL_DX = '^(?![KNW]|A[A-L])([A-Z]{1,2}|[A-Z][0-9]|[0-9][A-Z]{1,2})[0-9]{1,4}[A-Z]{1,4}$';
function nl_real_call($s) {
    $s = nl_fix_call($s);
    foreach (explode('/', preg_split('/[\s,]+/', $s)[0]) as $w) {
        $w = preg_replace('/-[A-Z0-9]{1,2}$/', '', $w);
        if (preg_match('/' . NL_CALL_US . '/', $w) || preg_match('/' . NL_CALL_DX . '/', $w)) return true;
    }
    return false;
}

// ---------------------------------------------------------------- the roster
// Rows in check-in order: one per station (all its visits merged) plus the hand-added check-ins.
function nl_roster(array $net, $merge = null, $markNew = true) {
    $id = $net['id'];
    $start = (int)$net['start'];
    $end = isset($net['end']) ? (int)$net['end'] : 0;
    $until = $end ?: time();
    $visits = [];   // station => list of [in, out|0]
    $gaps = [];
    $f = NL_LIVE . "/$id.events";
    if (is_readable($f)) {
        foreach (file($f, FILE_IGNORE_NEW_LINES | FILE_SKIP_EMPTY_LINES) ?: [] as $ln) {
            $p = explode(' ', trim($ln));
            if (count($p) < 3 || !ctype_digit($p[0])) continue;
            $t = (int)$p[0];
            if ($end && $t > $end) break;   // the service may log once more after End Net
            if ($p[1] === 'J') { $visits[$p[2]][] = [$t, 0]; }
            elseif ($p[1] === 'L' && isset($visits[$p[2]])) {
                $k = count($visits[$p[2]]) - 1;
                if ($visits[$p[2]][$k][1] === 0) $visits[$p[2]][$k][1] = $t;
            }
            elseif ($p[1] === 'GAP' && ctype_digit($p[2])) { $gaps[] = [(int)$p[2], $t]; }
        }
    }
    $names = nl_name_map($id);
    $edits = $net['edits'] ?? [];
    $rows = [];
    foreach ($visits as $st => $vs) {
        $st = (string)$st;   // PHP turns number-like keys into integers
        $first = $vs[0][0];
        $last = 0; $secs = 0; $on = false;
        foreach ($vs as $v) {
            $o = $v[1] ?: $until;
            if (!$v[1]) $on = !$end;
            $secs += max(0, $o - $v[0]);
            $last = max($last, $o);
        }
        $nm = $names[$st] ?? ['call' => '', 'name' => '', 'loc' => '', 'desc' => ''];
        $nm = array_map('nl_utf8', $nm);
        $call = nl_callsign($nm['call']) ?: nl_callsign($nm['desc']);
        if ($call === '' && !ctype_digit($st)) $call = nl_callsign($st) ?: strtoupper($st);   // web transceiver / phone portal names
        if ($call === '' && $nm['call'] !== '') $call = strtoupper($nm['call']);   // an EchoLink conference (*NAME*) or a club label
        $pp = nl_who($call);
        $r = [
            'key' => $st, 'node' => ctype_digit($st) ? $st : '', 'call' => $call,
            'name' => $pp[0], 'loc' => $pp[1] ?: $nm['loc'] ?: $pp[2], 'desc' => $nm['desc'],
            'in' => $first, 'out' => $on ? 0 : $last, 'mins' => (int)round($secs / 60),
            'lastin' => $vs[count($vs) - 1][0],   // when they last linked (a station can leave and come back)
            'vs' => $vs, 'lo' => $on ? 0 : $last,   // every time they were on: [from, until or 0]; and when they left
            'visits' => count($vs), 'on' => $on, 'note' => '', 'hand' => false, 'ci' => !empty($edits[$st]['ci']),
            'via' => preg_match('/^3[0-9]{6}$/', $st) ? 'EchoLink' : (ctype_digit($st) ? $st : 'web'),
            'echolink' => (bool)preg_match('/^3[0-9]{6}$/', $st),
        ];
        if (isset($edits[$st]) && is_array($edits[$st]))
            foreach (['call', 'name', 'loc', 'note'] as $k) if (($edits[$st][$k] ?? '') !== '') $r[$k] = $k === 'call' ? nl_fix_call($edits[$st][$k]) : $edits[$st][$k];
        if (!empty($edits[$st]['hide'])) continue;
        // 0.8.8: a private AllStar node (a number under 2000, like 1100 or 1500) cannot be looked up, so it is
        // left off the list, unless net control already checked it in or typed a call sign on it with Edit.
        if (ctype_digit($st) && (int)$st < 2000 && empty($edits[$st]['ci']) && ($edits[$st]['call'] ?? '') === '') continue;
        // 0.8.8: a checked-in linked station (EchoLink, AllStar, web) checks out like RF: net control taps
        // its green check, the time out is stamped then (even if it stays linked). Tap Out = back in.
        $co = (int)($edits[$st]['co'] ?? 0);
        $r['rfout'] = $r['ci'] && $co > 0;
        if ($r['rfout']) {
            $cs = 0; foreach ($vs as $v) $cs += max(0, min($v[1] ?: $until, $co) - $v[0]);   // minutes up to the check-out
            $r['out'] = max($co, $first); $r['mins'] = (int)round($cs / 60); $r['linked'] = $on; $r['on'] = false;
        }
        $rows[] = $r;
    }
    foreach ($net['walkins'] ?? [] as $i => $w) {
        // typed in by net control: RF check-ins through the repeater, or anyone the logger cannot see
        $c = $w['call'] ?? '';
        $pp = nl_who($c);
        // checked out with the RF button, or still in at End Net (then out = the end of the net)
        // a line put on the list ahead of time ("wait") is not checked in until net control taps Check in
        $waiting = !empty($w['wait']);
        $wi = (int)($w['time'] ?? $start);
        $wo = (int)($w['out'] ?? 0);
        $wout = $waiting ? 0 : ($wo > 0 ? max($wo, $wi) : ($end ? max($end, $wi) : 0));
        $rows[] = ['key' => 'w' . $i, 'node' => '', 'call' => $c, 'name' => ($w['name'] ?? '') ?: $pp[0], 'loc' => ($w['loc'] ?? '') ?: $pp[1] ?: $pp[2],
                   'desc' => '', 'in' => $wi, 'lastin' => 0, 'out' => $wout, 'mins' => $waiting ? null : (int)round((($wout ?: time()) - $wi) / 60),
                   'rfout' => !$waiting && $wo > 0, 'waiting' => $waiting, 'lk' => !empty($w['lk']), 'visits' => 1, 'on' => false,
                   'note' => $w['note'] ?? '', 'hand' => true, 'ci' => !$waiting,
                   // 0.8.13: a line only waiting on the list (carried over from last time) is not "RF" yet: it shows how
                   // they came in once they do (RF when net control taps Check in, EchoLink or the node when they link)
                   'via' => $waiting ? '' : (($w['via'] ?? 'RF') === 'RF' ? 'RF' : 'by hand'), 'echolink' => false];
    }
    usort($rows, function ($a, $b) { return $a['in'] <=> $b['in'] ?: strcmp((string)$a['key'], (string)$b['key']); });
    foreach ($rows as &$x) { $x['key'] = (string)$x['key']; $x['keys'] = [$x['key']]; } unset($x);
    // newcomers: a call sign never seen in any earlier net (only when there is an earlier net to compare with)
    // 0.8.29: every link that is on now and came after the net started, with the time it linked (K4JLB-W@1767202726.2 = their 2nd time on).
    // The page tells by this who just came on, also when that call sign has other links on, or was here before.
    foreach ($rows as &$x) $x['lnk'] = !$x['hand'] && ($x['on'] || !empty($x['linked'])) && $x['lastin'] > $start + NL_EVERY_GRACE ? [$x['key'] . '@' . $x['lastin'] . '.' . $x['visits']] : []; unset($x);
    // how they are on right now: the links that are on, and RF when net control checked them in there ('act').
    // Empty = not on any more. 'via' stays the whole story for the roster: every way they came in.
    foreach ($rows as &$x) $x['act'] = $x['hand'] ? ($x['ci'] && empty($x['rfout']) ? [$x['via']] : []) : ($x['on'] || !empty($x['linked']) ? [$x['via']] : []); unset($x);
    $prev = $markNew ? nl_known(200, (int)$net['start']) : [];
    foreach ($rows as &$x) { $c = nl_callsign($x['call']); $x['new'] = $prev && $c !== '' && !isset($prev[$c]); } unset($x);
    if ($merge === null) $merge = !isset($net['merge']) || $net['merge'];   // one line per call sign unless switched off
    if ($merge) $rows = nl_merge_rows($rows);
    // "Just in": linked AFTER the net started (not there at Start Net), still linked, and not checked in yet.
    // Only while the net runs. The page makes the line yellow for a few seconds when it first sees it (0.8.29).
    foreach ($rows as &$x)
        {
        // Checked in (or out) already, then left, and now on again: a new arrival too (0.8.29, Jerry's ask)
        $x['back'] = !$end && $x['ci'] && $x['lnk'] && nl_came_back($x);
        $x['justin'] = !$end && $x['lnk'] && (!$x['ci'] || $x['back']);
        // 0.8.29 (Jerry's ask): linked before, and now every link of theirs is gone: the button is a red "Left", checked in,
        // checked out or neither. It goes back by itself when they come on again. (Checked in on RF too: still here.)
        $x['gone'] = !$end && !$x['hand'] && !$x['act'];
    }
    unset($x);
    return ['rows' => $rows, 'gaps' => $gaps];
}

// Did this station come on again after every link of theirs was gone (the button said "Left")? Looks at the start of the
// time they are on now: they were on before it, and nothing of theirs was on at that moment.
function nl_came_back(array $x) {
    if (array_intersect(['RF', 'by hand'], $x['act'])) return false;   // here on RF all along
    $t = 0; foreach ($x['vs'] as $v) if (!$v[1] && ($t === 0 || $v[0] < $t)) $t = $v[0];   // the first of the links that are on now
    if (!$t) return false;
    do {   // another one was still on when that one started: go back to where the other one started
        $more = false;
        foreach ($x['vs'] as $v) if ($v[0] < $t && $v[1] > $t) { $t = $v[0]; $more = true; }
    } while ($more);
    $before = false;
    foreach ($x['vs'] as $v) if ($v[1] && $v[1] <= $t) $before = true;   // (also when they left and came back within one second)
    return $before;
}

// One line per call sign: a station that came in on two nodes (or on a node and on RF) is shown once.
// Time in = the earliest, time out = the latest (or "on now"), minutes = the longest single line, nodes listed together.
function nl_merge_rows(array $rows) {
    $out = []; $at = [];
    foreach ($rows as $x) {
        $c = nl_callsign($x['call']) ?: '';
        if ($c === '' || !isset($at[$c])) { if ($c !== '') $at[$c] = count($out); $out[] = $x; continue; }
        $m = &$out[$at[$c]];
        $m['keys'][] = $x['key'];
        // 0.8.24: a line only waiting on the list has no real time in (it carries the start of the net):
        // when that station links, the time in is when it linked
        if (!empty($m['waiting']) && empty($x['waiting'])) $m['in'] = $x['in'];
        if ($m['name'] === '') $m['name'] = $x['name'];
        if ($m['loc'] === '') $m['loc'] = $x['loc'];
        if ($x['note'] !== '' && strpos($m['note'], $x['note']) === false) $m['note'] = trim($m['note'] . '; ' . $x['note'], '; ');
        if ($m['via'] === '') $m['via'] = $x['via'];   // 0.8.13: a waiting line has no "how" yet
        elseif ($x['via'] !== '' && strpos(', ' . $m['via'] . ',', ', ' . $x['via'] . ',') === false) $m['via'] .= ', ' . $x['via'];
        $m['on'] = $m['on'] || $x['on'];
        $m['linked'] = !empty($m['linked']) || !empty($x['linked']);
        $m['out'] = $m['on'] ? 0 : max($m['out'], $x['out']);
        if ($x['mins'] !== null) $m['mins'] = max((int)$m['mins'], $x['mins']);
        $m['rfout'] = !empty($m['rfout']) || !empty($x['rfout']);
        $m['waiting'] = !empty($m['waiting']) && !empty($x['waiting']);
        $m['hand'] = $m['hand'] && $x['hand'];
        $m['ci'] = $m['ci'] || $x['ci'];
        $m['lastin'] = max($m['lastin'], $x['lastin']);
        $m['lnk'] = array_merge($m['lnk'], $x['lnk']);
        $m['vs'] = array_merge($m['vs'] ?? [], $x['vs'] ?? []); $m['lo'] = max($m['lo'] ?? 0, $x['lo'] ?? 0);
        $m['act'] = array_values(array_unique(array_merge($m['act'], $x['act'])));
        $m['new'] = !empty($m['new']) && !empty($x['new']);
        $m['echolink'] = $m['echolink'] && $x['echolink'];
        unset($m);
    }
    usort($out, function ($a, $b) { return $a['in'] <=> $b['in'] ?: strcmp((string)$a['key'], (string)$b['key']); });
    return $out;
}

// ---------------------------------------------------------------- past nets: regulars and call sign fill-in
// What each finished net logged, kept in its file after End Net so old rosters need not be worked out again.
// Each line: [call, name, location, how they came in]
function nl_summary(array &$net) {
    if (isset($net['summary']) && is_array($net['summary'])) return $net['summary'];
    $sum = [];
    foreach (nl_roster($net, false, false)['rows'] as $x)
        if (empty($x['waiting']) && ($c = nl_callsign($x['call'])) !== '') $sum[] = [$c, $x['name'], $x['loc'], $x['hand'] ? $x['via'] : 'link'];
    $net['summary'] = $sum;
    // nets from 0.1 get their summary kept the first time. 0.8.32: only when nobody is changing a net right now, and on
    // the net as it is now (a page that is only looked at must never undo a change). Busy: it is kept another time.
    if (!empty($net['end']) && ($h = @fopen(NL_NETS . '/.lock', 'c')) && @flock($h, LOCK_EX | LOCK_NB)) {
        $now = nl_load_net($net['id']);
        if ($now && !empty($now['end']) && !isset($now['summary']) && ($now['edits'] ?? null) == ($net['edits'] ?? null) && $now['walkins'] == $net['walkins']) { $now['summary'] = $net['summary']; nl_save_net($now); }
        fclose($h);
    }
    return $sum;
}

// a net's name, made comparable: "2 Cent Net" and "2 CENT NET " are the same net
function nl_netkey($name) { return strtolower(preg_replace('/\s+/', ' ', trim((string)$name))); }

// call sign => ['name', 'loc', 'rf' => RF check-ins, 'nets' => nets seen, 'last' => last net start], from finished nets.
// $before: only nets that started before this time. $netName: only nets with this name.
function nl_known($maxNets = 100, $before = null, $netName = null) {
    static $cache = [];
    $ck = $maxNets . '|' . $before . '|' . ($netName === null ? "\0" : nl_netkey($netName));
    if (isset($cache[$ck])) return $cache[$ck];
    $k = [];
    $n = 0;
    foreach (nl_all_nets() as $net) {
        if (empty($net['end'])) continue;
        if ($before !== null && (int)$net['start'] >= $before) continue;
        if ($netName !== null && nl_netkey($net['name'] ?? '') !== nl_netkey($netName)) continue;
        if (++$n > $maxNets) break;
        $seen = [];
        foreach (nl_summary($net) as $l) {
            [$c, $name, $loc, $via] = $l + ['', '', '', ''];
            $c = nl_fix_call($c);   // 0.8.30
            if (!isset($k[$c])) $k[$c] = ['name' => $name, 'loc' => $loc, 'rf' => 0, 'nets' => 0, 'last' => (int)$net['start']];
            if ($k[$c]['name'] === '') $k[$c]['name'] = $name;   // nets come newest first, so the newest name wins
            if ($k[$c]['loc'] === '') $k[$c]['loc'] = $loc;
            if ($via === 'RF') $k[$c]['rf']++;
            if (empty($seen[$c])) { $k[$c]['nets']++; $seen[$c] = 1; }
        }
    }
    // My regulars (typed in by net control) are always known: never "New", in the fill-in and the buttons
    foreach (nl_my_regulars() as $c => $name) {
        if (!isset($k[$c])) $k[$c] = ['name' => $name, 'loc' => '', 'rf' => 1, 'nets' => 0, 'last' => 0];
        elseif ($k[$c]['name'] === '') $k[$c]['name'] = $name;
        $k[$c]['mine'] = true;
    }
    return $cache[$ck] = $k;
}

// ---------------------------------------------------------------- My regulars
// A list net control keeps: one call sign per line, a name after it if wanted ("KD4KOY Jerry").
const NL_REGFILE = NL_NETS . '/regulars.txt';

// parse the typed list: call sign => name. Lines that do not start with a call sign are left out.
function nl_parse_regulars($text) {
    $out = [];
    foreach (preg_split('/\r\n|\r|\n/', (string)$text) as $ln) {
        $ln = trim(preg_replace('/[\x00-\x1F\x7F]+/', ' ', $ln));
        if ($ln === '' || $ln[0] === '#') continue;
        $p = preg_split('/[\s,;:|\-]+/', $ln, 2);
        $c = nl_callsign($p[0]);
        if ($c === '') continue;
        $name = nl_clean(trim($p[1] ?? '', " \t,;:|-"));
        if (!isset($out[$c]) || $out[$c] === '') $out[$c] = $name;
    }
    return $out;
}
function nl_my_regulars() {
    static $r = null;
    if ($r === null) $r = is_readable(NL_REGFILE) ? nl_parse_regulars((string)@file_get_contents(NL_REGFILE)) : [];
    return $r;
}
// 0.8.13: RF check-ins go on My regulars at End Net (a name already there is kept), and a call sign
// deleted from the net list with Edit comes off My regulars too. Only these two change the list besides its own page.
// the station's real name as looked up online (QRZ.com if set up with --qrz, else HamDB.org), else StumpyWare's
function nl_real_name($call) {
    $c = nl_callsign($call);
    if ($c === '') return '';
    $lk = nl_looked_up()[$c][0] ?? '';
    return $lk !== '' ? $lk : (nl_people()[$c][0] ?? '');
}
function nl_regulars_add_rf(array $net) {
    $list = nl_my_regulars(); $add = 0;
    foreach ($net['walkins'] ?? [] as $w) {
        $c = nl_callsign($w['call'] ?? '');
        if ($c === '' || !empty($w['wait']) || ($w['via'] ?? 'RF') !== 'RF' || isset($list[$c])) continue;
        $list[$c] = trim((string)($w['name'] ?? '')) ?: nl_real_name($c); $add++;   // 0.8.14: the looked-up name if none on the line
    }
    return $add ? nl_save_my_regulars($list) : true;
}
function nl_regulars_remove($call) {
    $c = nl_callsign($call); $list = nl_my_regulars();
    if ($c === '' || !isset($list[$c])) return true;
    unset($list[$c]);
    return nl_save_my_regulars($list);
}
// 0.8.32: the My regulars page was opened some time ago, and the list may have changed since (End Net adds the RF
// check-ins, Edit adds or removes one, the other screen saves). So only what was changed on the page is done
// to the list as it is now. $was = the list the page showed, $new = the list as it was sent back.
function nl_merge_regulars(array $now, array $was, array $new) {
    foreach ($was as $c => $name) if (!isset($new[$c])) unset($now[$c]);   // taken off on the page
    foreach ($new as $c => $name) {
        if (isset($was[$c]) && $was[$c] === $name) continue;   // not touched on the page
        if (!isset($was[$c]) && $name === '' && isset($now[$c])) continue;   // added on both: keep the one with the name
        $now[$c] = $name;
    }
    return $now;
}
function nl_save_my_regulars(array $list) {
    if (nl_unreadable(NL_REGFILE)) return false;
    ksort($list);
    $t = "# My regulars (ASL3 Net Logger): one call sign per line, a name after it if wanted\n";
    foreach ($list as $c => $n) $t .= $c . ($n !== '' ? ' ' . $n : '') . "\n";
    $tmp = NL_REGFILE . '.tmp' . getmypid();
    return nl_put($tmp, $t, NL_REGFILE);
}

// the regulars for a net: from earlier nets with the same name, or from all nets when this name is new
function nl_known_for(array $net) {
    $k = nl_known(100, null, $net['name'] ?? '');
    foreach ($k as $v) if ($v['rf'] > 0 && $v['nets'] > 0) return $k;   // My regulars alone do not count as history
    return nl_known();
}

// The last saved net before this one (whenever it was, whatever its name, ended or not).
// Returns [net, call sign => [name, loc]] of the ones typed in there (checked in or only put on the
// list; linked stations show up by themselves when they link), or null.
function nl_last_net_rf(array $net) {
    $pick = null;
    foreach (nl_all_nets() as $n) {   // newest first
        if ($n['id'] === $net['id'] || (int)$n['start'] >= (int)$net['start']) continue;
        $pick = $n; break;
    }
    if (!$pick) return null;
    $out = [];
    foreach ($pick['walkins'] ?? [] as $w) {
        $c = nl_callsign($w['call'] ?? '');
        if ($c === '' || isset($out[$c])) continue;
        $out[$c] = ['name' => (string)($w['name'] ?? ''), 'loc' => (string)($w['loc'] ?? '')];
    }
    return $out ? [$pick, $out] : null;
}

// the RF regulars to show as tap buttons: called in on RF before, not checked in tonight, most often first
function nl_regulars(array $known, array $rows, $max = 12) {
    $here = [];
    foreach ($rows as $x) if (($c = nl_callsign($x['call'])) !== '') $here[$c] = 1;
    $r = [];
    foreach ($known as $c => $v) if ($v['rf'] > 0 && empty($here[$c])) $r[$c] = $v;
    uksort($r, function ($a, $b) use ($r) { return [$r[$b]['rf'], $r[$b]['last']] <=> [$r[$a]['rf'], $r[$a]['last']] ?: strcmp($a, $b); });
    return array_slice($r, 0, $max, true);
}

// ---------------------------------------------------------------- page settings kept between nets
function nl_settings() {
    $f = NL_NETS . '/settings.json';
    $s = is_readable($f) ? json_decode((string)@file_get_contents($f), true) : null;
    return is_array($s) ? $s : [];
}
function nl_save_setting($k, $v) {
    $s = nl_settings(); $s[$k] = $v;
    $f = NL_NETS . '/settings.json'; $tmp = $f . '.tmp' . getmypid();
    if (nl_unreadable($f)) return false;
    return nl_put($tmp, json_encode($s, JSON_INVALID_UTF8_SUBSTITUTE), $f);
}
// how the lists are sorted: 'name' (by first name, the default since 0.6.6) or 'time' (order they came in).
// Only the Sort button saves a choice, so a node where someone picked 'time' keeps it.
function nl_sort_mode() { return (nl_settings()['sort'] ?? 'name') === 'time' ? 'time' : 'name'; }

// By first name, A to Z: the first word of the Name. Stations with no name go last, sorted by call sign.
function nl_sort_by_name(array $rows) {
    usort($rows, function ($a, $b) {
        $fa = strtolower(trim(preg_split('/\s+/', trim($a['name']))[0] ?? ''));
        $fb = strtolower(trim(preg_split('/\s+/', trim($b['name']))[0] ?? ''));
        if (($fa === '') !== ($fb === '')) return $fa === '' ? 1 : -1;
        return [$fa, strtolower($a['name']), $a['call'], $a['in']] <=> [$fb, strtolower($b['name']), $b['call'], $b['in']];
    });
    return $rows;
}

// ---------------------------------------------------------------- trivia scores
// Net control taps a station's trivia button for each correct answer. Scores are kept in the net's own
// file, by call sign ("trivia" => ["K4JLB" => 3, ...]), so they belong to that net only: a new net starts at 0.
// The Trivia switch (on unless turned off) is a page setting kept in nets/settings.json; turning it off
// only hides the column, the scores stay saved.
function nl_trivia_on() { return (nl_settings()['trivia'] ?? 'on') !== 'off'; }
function nl_trivia_score(array $net, $call) {
    $c = nl_callsign($call);
    return $c !== '' ? max(0, (int)($net['trivia'][$c] ?? 0)) : 0;
}
// +1 or -1 (never below 0). Returns the new score, or null when the call sign is not a call sign.
function nl_trivia_add(array &$net, $call, $d) {
    $c = nl_callsign($call);
    if ($c === '') return null;
    if (!isset($net['trivia']) || !is_array($net['trivia'])) $net['trivia'] = [];
    $n = max(0, min(999, nl_trivia_score($net, $c) + ($d < 0 ? -1 : 1)));
    if ($n === 0) unset($net['trivia'][$c]); else $net['trivia'][$c] = $n;
    return $n;
}
// a call sign fixed with Edit takes its points along
function nl_trivia_move(array &$net, $from, $to) {
    $f = nl_callsign($from); $t = nl_callsign($to);
    if ($f === '' || $t === '' || $f === $t || empty($net['trivia'][$f])) return;
    $net['trivia'][$t] = min(999, nl_trivia_score($net, $t) + nl_trivia_score($net, $f));
    unset($net['trivia'][$f]);
}
// Leaders, best first: [[place, call, name, score], ...] for the top 4 places (3 before 0.8.21). Ties share a place
// (two at 5 are both 1st, the next is 3rd) and a tie at the last place shows everyone in it.
// $rows (the net's roster lines) gives names and leaves out call signs deleted from the list.
function nl_trivia_leaders(array $net, ?array $rows = null, $places = 4) {
    $names = []; $on = null;
    if ($rows !== null) { $on = []; foreach ($rows as $x) if (($c = nl_callsign($x['call'] ?? '')) !== '') { $on[$c] = 1; if (($x['name'] ?? '') !== '' && !isset($names[$c])) $names[$c] = $x['name']; } }
    $s = [];
    foreach ((array)($net['trivia'] ?? []) as $c => $n) { $c = nl_callsign((string)$c); if ($c !== '' && (int)$n > 0 && ($on === null || isset($on[$c]))) $s[$c] = (int)$n; }
    uksort($s, function ($a, $b) use ($s) { return $s[$b] <=> $s[$a] ?: strcmp($a, $b); });
    $out = []; $i = 0; $place = 0; $prev = null;
    foreach ($s as $c => $n) {
        $i++;
        if ($n !== $prev) { $place = $i; $prev = $n; }
        if ($place > $places) break;
        $out[] = [$place, $c, $names[$c] ?? '', $n];
    }
    return $out;
}
// the leaders box: "Trivia leaders" while the net runs, "Trivia winner" (or winners, on a tie) when it ended
function nl_trivia_box(array $net, array $rows) {
    $l = nl_trivia_leaders($net, $rows);
    $ended = !empty($net['end']);
    $o = '<div class="trivia-box"><h2>' . ($ended ? 'Trivia results' : 'Trivia leaders') . '</h2>';
    if (!$l) return $o . '<p class="dim">No correct answers yet. Tap a station\'s green trivia button each time they answer right.</p></div>';
    $win = array_values(array_filter($l, function ($x) { return $x[0] === 1; }));
    $who = function ($x) { return '<b>' . h($x[1]) . '</b>' . ($x[2] !== '' ? ' ' . h($x[2]) : ''); };
    $pts = function ($n) { return $n . ' correct'; };
    $o .= '<p class="trivia-win">' . ($ended ? (count($win) > 1 ? 'Tie! Winners: ' : 'Winner: ') : (count($win) > 1 ? 'Tied for the lead: ' : 'Winning now: '))
        . implode(', ', array_map($who, $win)) . ' with ' . $pts($win[0][3]) . '</p><ol class="trivia-top">';
    $ord = [1 => '1st', 2 => '2nd', 3 => '3rd', 4 => '4th'];
    foreach ($l as $x) $o .= '<li><span class="pl">' . $ord[$x[0]] . '</span> ' . $who($x) . ' <span class="sc">' . $pts($x[3]) . '</span></li>';
    return $o . '</ol></div>';
}

// ---------------------------------------------------------------- who is talking (0.8.22)
// The background logger writes live/<net id>.talk about once a second: "<epoch> <rf 0|1> <node> ...", the
// stations linked straight to the node that are keyed up now (never a hub, never someone behind a hub).
// An answer older than a few seconds (the logger stopped) means nobody.
const NL_TALK_STALE = 5;
function nl_talk(array $net) {
    $none = ['k' => []];
    $id = (string)($net['id'] ?? '');
    if (!preg_match('/^[0-9]{8}-[0-9]{6}$/', $id)) return $none;
    $ln = @file_get_contents(NL_LIVE . "/$id.talk");
    if ($ln === false) return $none;
    $p = preg_split('/\s+/', trim($ln));
    if (count($p) < 2 || !ctype_digit($p[0]) || abs(time() - (int)$p[0]) > NL_TALK_STALE) return $none;
    return ['k' => array_values(array_filter(array_slice($p, 2, 20), function ($x) { return (bool)preg_match('/^[0-9A-Za-z-]{1,20}$/', $x); }))];
}

// 0.8.30 (Jerry's ask): net control's own call sign. Net control talks all the time, so the page does not go to
// that line when they key up. It is the call sign typed at Start Net; if that was left empty, the node's own.
function nl_nc_call(array $net) {
    foreach (preg_split('/\s+/', (string)($net['netcontrol'] ?? '')) as $w) if (($c = nl_callsign($w)) !== '') return $c;
    $c = nl_callsign(nl_fix_call($net['netcontrol'] ?? ''));
    return $c !== '' ? $c : nl_callsign(nl_name_map()[(string)($net['node'] ?? '')]['call'] ?? '');
}

// ---------------------------------------------------------------- helper sync (0.8.0)
// A helper in another town can log in with the same password and use the same page. Each change
// to a line (added, checked in, checked out, taken back, deleted) is noted in the net's own file
// with a change number and WHO made it: a random id each browser keeps (sent as "src" with the form).
// Each screen's 10-second refresh then flashes the lines someone ELSE changed. The person who did it
// sees nothing special. The "Sync notices" switch (on unless turned off) is kept in nets/settings.json;
// turning it off only stops the flash and the banner, the changes themselves are the same.
const NL_SYNC_KEEP = 40;   // the last 40 changes are kept in the net's file (a refresh needs only the newest)
function nl_sync_on() { return (nl_settings()['sync'] ?? 'on') !== 'off'; }
// who sent this change: the browser's own id, or (no JavaScript) an id made from the login
function nl_src() {
    $s = (string)($_POST['src'] ?? '');
    if (preg_match('/^[a-z0-9]{8,32}$/', $s)) return $s;
    nl_session();
    return 's' . substr(hash('sha256', (string)session_id()), 0, 15);
}
// 0.8.24: typing a call sign and pressing Add also takes back the check-out of that station's linked line
// (EchoLink, AllStar), so it does not stay "Out". Returns true when there was one.
function nl_link_back_in(array &$net, $call) {
    $c = nl_callsign($call); $did = false;
    if ($c === '') return false;
    foreach (nl_roster($net, false, false)['rows'] as $x) {
        $k = $x['key'];
        if ($x['hand'] || nl_callsign($x['call']) !== $c || empty($net['edits'][$k]['co'])) continue;
        unset($net['edits'][$k]['co']); $did = true;
    }
    return $did;
}
// note one change: what = add | in | out | undo | del. Call it before nl_save_net().
function nl_note_change(array &$net, $call, $what) {
    $c = nl_callsign($call) ?: strtoupper(nl_clean($call, 15));
    if ($c === '') return;
    $net['rev'] = (int)($net['rev'] ?? 0) + 1;
    $chg = is_array($net['chg'] ?? null) ? $net['chg'] : [];
    $chg[] = [$net['rev'], nl_src(), $c, (string)$what];
    $net['chg'] = array_slice($chg, -NL_SYNC_KEEP);
}
// what a screen needs to flash other people's changes: on/off, the newest change number, the recent changes
function nl_sync_info(array $net) {
    return ['on' => nl_sync_on(), 'rev' => (int)($net['rev'] ?? 0), 'sv' => (int)($net['sv'] ?? 0),
            'ops' => array_slice(array_map('strval', array_keys(is_array($net['ops'] ?? null) ? $net['ops'] : [])), -40),   // 0.8.27: the taps already in this list
            'chg' => array_values(is_array($net['chg'] ?? null) ? $net['chg'] : [])];
}
// One line per call sign for typed check-ins: the line already on the list for this call sign
// (waiting, checked in, or checked out), or null. Call signs are compared the way the rest of the
// page compares them (nl_callsign: any case, "/M" and EchoLink "-L" left off); names never count.
function nl_find_walkin(array $net, $call) {
    $c = nl_callsign($call);
    if ($c === '') { $c = strtoupper(trim((string)$call)); if ($c === '') return null;
        foreach ($net['walkins'] ?? [] as $i => $w) if (strtoupper(trim((string)($w['call'] ?? ''))) === $c) return $i;
        return null; }
    foreach ($net['walkins'] ?? [] as $i => $w) if (nl_callsign($w['call'] ?? '') === $c) return $i;
    return null;
}

// 0.8.27: a line's number is its own for the whole net (w3 stays w3): it is not moved up when another line is
// deleted, and a deleted line's number is never given to someone else. 'wn' = the next free number.
function nl_next_line(array $net) {
    $k = array_filter(array_keys($net['walkins'] ?? []), 'is_int');
    return max((int)($net['wn'] ?? 0), $k ? max($k) + 1 : 0);
}
function nl_add_line(array &$net, array $w) {
    $i = nl_next_line($net);
    $net['walkins'][$i] = $w; $net['wn'] = $i + 1;
    return $i;
}
function nl_drop_line(array &$net, $i) {
    $net['wn'] = nl_next_line($net);
    unset($net['walkins'][$i]);
}
// the typed-in line a tap is meant for: its number must still be there AND still have the call sign the person
// saw. Otherwise null, and nobody else's line is touched. ($call '' = a page from before 0.8.27.)
function nl_tapped_line(array $net, $key, $call) {
    if (!preg_match('/^w([0-9]{1,6})$/', (string)$key, $m) || !isset($net['walkins'][(int)$m[1]])) return null;
    $same = function ($s) { return nl_callsign($s) ?: strtoupper(trim((string)$s)); };
    if ((string)$call !== '' && $same($call) !== $same($net['walkins'][(int)$m[1]]['call'] ?? '')) return null;
    return (int)$m[1];
}
// 0.8.27: one short text that changes whenever the list would look different: a save, a station linking in or
// out, a name found, a page setting. The time part redraws the minutes about every 20 seconds.
function nl_list_sig(array $net) {
    clearstatcache();
    $st = function ($f) { $s = @stat($f); return $s ? $s['mtime'] . '.' . $s['size'] . '.' . $s['ino'] : '0'; };
    return (int)($net['sv'] ?? 0) . '-' . substr(md5(implode('|', [$net['id'], $st(NL_LIVE . '/' . $net['id'] . '.events'), $st(NL_LIVE . '/' . $net['id'] . '.names'),
        $st(NL_LOOKUP), $st(NL_NETS . '/settings.json'), $st(NL_REGFILE), intdiv(time(), 20)])), 0, 12);
}

function nl_clean($s, $max = 60) {
    $s = preg_replace('/[\x00-\x1F\x7F]+/', ' ', nl_utf8($s));
    return nl_cut(trim($s), $max);
}

// ---------------------------------------------------------------- newer version notice
// The background logger saves the newest published version number once a day. Only digits and dots
// are accepted. Shown in the header: the version number gently fades in and out in red, with a link
// to the update steps. Nothing is asked online here, so it never slows the page.
function nl_newer_version() {
    if (!is_readable(NL_LATEST)) return null;
    $v = trim((string)@file_get_contents(NL_LATEST, false, null, 0, 64));
    if (!preg_match('/^[0-9]+(\.[0-9]+){1,3}$/', $v)) return null;
    return version_compare($v, NL_VERSION, '>') ? $v : null;
}
function nl_ver_html() {
    $n = nl_newer_version();
    if ($n === null) return '<span class="ver">' . h(NL_VERSION) . '</span>';
    return '<a class="ver upd" href="' . h(NL_UPDATE_URL) . '" target="_blank" rel="noopener noreferrer" title="Newer version available: '
        . h($n) . ' is on GitHub. Click for how to update.">' . h(NL_VERSION) . ' &middot; ' . h($n) . ' available</a>';
}

function nl_time($t) { return $t ? date('g:i A', $t) : ''; }
function nl_page_head($title) {
    echo '<!DOCTYPE html><html lang="en"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width, initial-scale=1">';
    echo '<title>' . h($title) . '</title><link rel="stylesheet" href="style.css?v=' . h(NL_VERSION) . '"></head><body>';
}

// ---------------------------------------------------------------- instant name lookup (when a call sign is typed in)
// Asked right when net control presses Add (or fixes a call sign with Edit), so the name shows at once.
// QRZ.com first if a QRZ login was set up with --qrz, else (or if QRZ fails) HamDB.org (free, no account).
// Returns [name, place], ['', ''] when nobody knows the call sign, or null when no site answered.

function nl_http($url, $post = null) {
    static $t0 = null;
    if ($t0 === null) $t0 = microtime(true);
    if (microtime(true) - $t0 > 2 * NL_LOOKUP_SECS) return null;   // never keep net control waiting more than ~8 seconds in all
    $o = ['http' => ['method' => $post === null ? 'GET' : 'POST', 'timeout' => NL_LOOKUP_SECS, 'ignore_errors' => false,
                     'follow_location' => 1, 'max_redirects' => 3, 'user_agent' => 'asl3-net-logger/' . NL_VERSION,
                     'header' => $post === null ? '' : "Content-Type: application/x-www-form-urlencoded\r\n",
                     'content' => $post === null ? '' : http_build_query($post)]];
    $r = @file_get_contents($url, false, stream_context_create($o), 0, 60000);
    return $r === false ? null : $r;
}

// a name or town as people write it: "ROBERT  POORE" -> "Robert Poore"
function nl_tidy_name($s) {
    $s = trim(preg_replace('/\s+/', ' ', preg_replace('/[^\p{L}\p{N} .,\'-]+/u', ' ', (string)$s)));
    return $s === '' ? '' : ucwords(strtolower($s), " -'");
}

function nl_place($town, $state, $country) {
    $p = nl_tidy_name($town); $state = strtoupper(trim((string)$state)); $country = trim((string)$country);
    if (preg_match('/^[A-Z]{2}$/', $state)) $p = trim($p . ', ' . $state, ', ');
    elseif ($country !== '' && stripos($country, 'united states') === false) $p = trim($p . ', ' . nl_tidy_name($country), ', ');
    return nl_cut($p, 60);
}

function nl_ask_hamdb($c) {
    $j = nl_http(NL_HAMDB_URL . '/v1/' . rawurlencode($c) . '/json/asl3-net-logger');
    if ($j === null) return null;
    $h = json_decode($j, true)['hamdb'] ?? null;
    if (!is_array($h)) return null;
    $st = strtoupper((string)($h['messages']['status'] ?? ''));
    $cs = $h['callsign'] ?? [];
    if ($st === 'NOT_FOUND' || !is_array($cs) || strtoupper((string)($cs['call'] ?? '')) === 'NOT_FOUND') return ['', ''];
    if ($st !== 'OK') return null;
    $name = trim(nl_tidy_name($cs['fname'] ?? '') . ' ' . nl_tidy_name($cs['name'] ?? ''));
    return [nl_cut($name, 60), nl_place($cs['addr2'] ?? '', $cs['state'] ?? '', $cs['country'] ?? '')];
}

// the QRZ login from /etc/net-logger-qrz.conf (QRZ_USER="..." and QRZ_PASS="..."), or null
function nl_qrz_login() {
    if (!is_readable(NL_QRZ_CONF)) return null;
    $u = $p = '';
    foreach (file(NL_QRZ_CONF, FILE_IGNORE_NEW_LINES) ?: [] as $ln) {
        if (preg_match('/^\s*QRZ_USER\s*=\s*"?([^"]*)"?\s*$/', $ln, $m)) $u = trim($m[1]);
        if (preg_match('/^\s*QRZ_PASS\s*=\s*"(.*)"\s*$/', $ln, $m) || preg_match('/^\s*QRZ_PASS\s*=\s*(\S+)\s*$/', $ln, $m)) $p = $m[1];
    }
    return ($u !== '' && $p !== '') ? [$u, $p] : null;
}

function nl_xml_tag($x, $t) { return preg_match('/<' . $t . '>(.*?)<\/' . $t . '>/s', $x, $m) ? html_entity_decode(trim($m[1]), ENT_QUOTES | ENT_XML1, 'UTF-8') : ''; }

// log in to QRZ (the password is sent in the body of an HTTPS POST, never in the address); returns the session key or ''
function nl_qrz_key($fresh = false) {
    if (!$fresh && is_readable(NL_QRZ_KEY)) { $k = trim((string)@file_get_contents(NL_QRZ_KEY)); if ($k !== '') return $k; }
    $l = nl_qrz_login();
    if (!$l) return '';
    $x = nl_http(NL_QRZ_URL, ['username' => $l[0], 'password' => $l[1], 'agent' => 'asl3-net-logger']);
    $k = $x === null ? '' : nl_xml_tag($x, 'Key');
    if ($k !== '' && preg_match('/^[0-9A-Za-z]{8,80}$/', $k)) { $old = umask(077); @file_put_contents(NL_QRZ_KEY, $k); umask($old); return $k; }
    @unlink(NL_QRZ_KEY);
    return '';
}

function nl_ask_qrz($c) {
    for ($try = 0; $try < 2; $try++) {
        $k = nl_qrz_key($try > 0);
        if ($k === '') return null;
        $x = nl_http(NL_QRZ_URL, ['s' => $k, 'callsign' => $c, 'agent' => 'asl3-net-logger']);
        if ($x === null) return null;
        if (strpos($x, '<Callsign>') !== false) {
            $name = trim(nl_tidy_name(nl_xml_tag($x, 'fname')) . ' ' . nl_tidy_name(nl_xml_tag($x, 'name')));
            return [nl_cut($name, 60), nl_place(nl_xml_tag($x, 'addr2'), nl_xml_tag($x, 'state'), nl_xml_tag($x, 'country'))];
        }
        $err = nl_xml_tag($x, 'Error');
        if (stripos($err, 'not found') !== false) return ['', ''];
        if (nl_xml_tag($x, 'Key') !== '') return null;   // some other answer while still logged in: let HamDB try
        // no key in the answer = the session ended: log in again once
    }
    return null;
}

function nl_lookup_now($call, $who = null) {   // $who: [name, place, place] the node knows (tests pass it in)
    $c = nl_callsign($call);
    if ($c === '') return null;
    $w = $who ?? nl_who($c);
    $place = $w[1] ?: $w[2];
    if ($w[0] !== '' && $place !== '') return [$w[0], $place];   // the node already knows name and place: no need to ask
    // (a name known without a place, e.g. from StumpyWare, still asks online for the town)
    if (is_readable(NL_CONF) && preg_match('/^\s*LOOKUP\s*=\s*"?off"?\s*$/mi', (string)@file_get_contents(NL_CONF))) return null;   // turned off
    $q = nl_qrz_login() ? nl_ask_qrz($c) : null;
    $r = ($q !== null && $q[0] !== '' && $q[1] !== '') ? $q : null;
    if ($r === null) {
        $h = nl_ask_hamdb($c);
        if ($h !== null && $q !== null) $h = [$q[0] ?: $h[0], $q[1] ?: $h[1]];   // QRZ's name with HamDB's town if QRZ had none
        $r = $h ?? $q;
    }
    if ($r === null) return $w[0] !== '' ? [$w[0], ''] : null;
    return [$w[0] !== '' ? $w[0] : $r[0], $r[1]];   // a name the node already knows wins; the town comes from online
}
NL_EOF_COMMON
}
emit_index() { cat <<'NL_EOF_INDEX'
<?php
// net-logger-installer-v1
// ASL3 Net Logger - the main page: log in, Start Net, the live check-in list, End Net, past nets.
require __DIR__ . '/common.php';
require __DIR__ . '/chat.php';   // 0.8.28: the Chat box
nl_session();
header('Cache-Control: no-store');
header('X-Frame-Options: DENY');

$msg = '';

// ---------------------------------------------------------------- actions (all POST, all need the page's token)
if ($_SERVER['REQUEST_METHOD'] === 'POST' && ($_POST['do'] ?? '') === 'lookup') {
    // asked by the page itself, in the background, right after a call sign was added: net control
    // never waits for it. Looks up the name and town online, then fills in the blanks of that line.
    header('Content-Type: application/json');
    ignore_user_abort(true);   // the page may reload (the next Add) while this runs: finish and save anyway
    $act = nl_active();
    $key = (string)($_POST['key'] ?? ''); $call = nl_callsign($_POST['call'] ?? '');
    if (!nl_logged_in() || !nl_csrf_ok() || !$act || !preg_match('/^w([0-9]+)$/', $key, $km) || $call === '') { echo '{"ok":false}'; exit; }
    session_write_close();   // other requests from this page (the next Add) do not wait for this one
    $lk = nl_lookup_now($call);
    $lock = nl_lock();
    if (!$lock) { echo '{"ok":false}'; exit; }   // 0.8.32
    $net = nl_load_net($act[0]);
    $i = (int)$km[1];
    if ($net && isset($net['walkins'][$i]) && is_array($net['walkins'][$i]) && nl_callsign($net['walkins'][$i]['call'] ?? '') === $call) {
        if ($lk) {
            if (trim((string)($net['walkins'][$i]['name'] ?? '')) === '') $net['walkins'][$i]['name'] = $lk[0];
            if (trim((string)($net['walkins'][$i]['loc'] ?? '')) === '') $net['walkins'][$i]['loc'] = $lk[1];
        }
        $net['walkins'][$i]['lk'] = 1;   // asked once; the background logger keeps trying if no site answered
        if (!nl_save_net($net)) { echo '{"ok":false}'; exit; }
    }
    echo json_encode(['ok' => true, 'found' => (bool)($lk && $lk[0] !== '')]);
    exit;
}

// 0.8.27: the login has nothing to do with the net's file, so it does not wait in line with the taps: someone
// typing a wrong password (it waits 2 seconds) never holds up anybody else
if ($_SERVER['REQUEST_METHOD'] === 'POST' && ($_POST['do'] ?? '') === 'login') {
    if (!nl_try_login($_POST['pw'] ?? '')) $msg = 'Wrong password.';
    else { header('Location: ./'); exit; }
} elseif ($_SERVER['REQUEST_METHOD'] === 'POST' && ($_POST['do'] ?? '') === 'logout' && nl_logged_in() && nl_csrf_ok()) {
    $_SESSION = []; session_destroy();
    header('Location: ./'); exit;
} elseif ($_SERVER['REQUEST_METHOD'] === 'POST') {
    // 0.8.27: Check in, Out, Add, trivia and Edit are sent in the background (ajax=1). Every tap has its own id
    // ("op"): when the answer got lost and the page sends the tap again, it is answered again but never done
    // twice. "net" says which net the tap was for, "age" how long ago (in ms) the finger was on the button.
    $ajax = !empty($_POST['ajax']);
    ignore_user_abort(true);
    $say = function (array $r) { header('Content-Type: application/json'); echo json_encode($r); exit; };
    $inNow = nl_logged_in(); $csrfOk = $inNow && nl_csrf_ok();
    if ($ajax && !$csrfOk) $say(['ok' => false, 'why' => $inNow ? 'csrf' : 'login']);
    if ($ajax) session_write_close();   // the page's other requests do not wait for this one
    $op = preg_match('/^[a-z0-9-]{8,60}$/', (string)($_POST['op'] ?? '')) ? (string)$_POST['op'] : '';
    $when = time() - (int)round(min(120000, max(0, (int)($_POST['age'] ?? 0))) / 1000);
    $lock = nl_lock();   // one change at a time, so a background lookup and an Add never overwrite each other
    $do = $_POST['do'] ?? '';
    // the end of every tap: save (with the tap's id in the same save), then answer the page or go back to it
    $fin = function (array &$net, array $r = [], $url = './', $changed = true, $again = false, $after = null) use ($ajax, $op, $say) {
        $r += ['ok' => true];
        // 0.8.27: a tap that changed nothing (not counted, line gone) is remembered too: when its answer gets lost and it
        // is sent again later, it must not count then
        if ($changed || ($op !== '' && !$again)) {
            if ($op !== '') {
                $ops = array_filter(is_array($net['ops'] ?? null) ? $net['ops'] : [], function ($o) { return is_array($o) && time() - (int)($o[0] ?? 0) < 600; });
                $ops[$op] = [time(), $r];
                $net['ops'] = array_slice($ops, -300, null, true);
            }
            if (!nl_save_net($net, !$changed)) $r = ['ok' => false, 'why' => 'save'];
        }
        // 0.8.32: what belongs to this change but is kept in another file (My regulars): only once the net is saved
        if ($after && $r['ok']) { [$more, $url] = $after($url); $r += $more; }
        if ($ajax) $say($r + ['sv' => (int)($net['sv'] ?? 0)]);
        header('Location: ' . (($r['why'] ?? '') === 'save' ? './?nosave=1' : $url)); exit;
    };
    if (!$inNow) {
        $msg = 'Please log in.';
    } elseif (!$csrfOk) {
        $msg = 'The page was out of date. Please try again.';
    } elseif (!$lock) {   // 0.8.32: never change anything without the lock
        if ($ajax) $say(['ok' => false, 'why' => 'lock']);
        $msg = NL_NOLOCK;
    } else {
        $act = nl_active();
        $late = isset($_POST['net']) && (!$act || $act[0] !== $_POST['net']);   // for a net that has ended: never put in the next one
        if ($ajax && (!$act || $late)) $say(['ok' => false, 'why' => 'ended']);
        if ($late) {
            $msg = 'That net has ended, so nothing was changed.';
        } elseif ($do === 'start' && !$act) {
            $nodes = nl_conf()['NODES'];
            $node = (string)($_POST['node'] ?? '');
            if (!in_array($node, $nodes, true)) $msg = 'Pick one of your nodes.';
            else {
                $t = time();
                $net = ['id' => date('Ymd-His', $t), 'name' => nl_clean($_POST['name'] ?? '') ?: 'Net', 'node' => $node,
                        'netcontrol' => strtoupper(nl_clean($_POST['nc'] ?? '', 15)), 'start' => $t, 'walkins' => [], 'edits' => []];
                // My regulars go on the list, NOT checked in: net control taps Check in when each one comes on the air
                // 0.8.16: only My regulars go on the list ahead of time (no longer everyone typed in at the last net).
                // Stations connected right now (the ones Connect Lookup shows) come on by themselves as linked lines.
                $pre = [];
                foreach (nl_my_regulars() as $c => $name) $pre[$c] = ['name' => $name, 'loc' => ''];
                foreach ($pre as $c => $v)
                    $net['walkins'][] = ['call' => $c, 'name' => $v['name'], 'loc' => $v['loc'], 'note' => '', 'via' => 'RF', 'time' => $t, 'wait' => true];
                if (nl_clean($_POST['name'] ?? '') !== '') nl_save_setting('netname', $net['name']);   // 0.8.9: kept for the next net
                if (nl_load_net($net['id'])) $msg = 'Please wait a second and press Start Net again.';
                elseif (!nl_save_net($net) || !nl_put(NL_NETS . '/active.tmp', $net['id'] . ' ' . $node . "\n", NL_NETS . '/active')) {
                    @unlink(nl_net_file($net['id']));   // 0.8.32: a net that did not start is not left in the list
                    $msg = 'Could not start the net (cannot write ' . NL_NETS . '). The node\'s disk may be full.';
                }
                else { header('Location: ./'); exit; }
            }
        } elseif ($do === 'delnet') {
            // delete one past net (its file in nets/; the logger tidies its own log of it later)
            $id = (string)($_POST['id'] ?? '');
            if (!preg_match(NL_ID_RE, $id) || ($act && $act[0] === $id)) $msg = 'That net cannot be deleted while it is running.';
            elseif (!is_file(nl_net_file($id)) || !@unlink(nl_net_file($id))) $msg = 'Could not delete that net.';
            else { header('Location: ./'); exit; }
        } elseif ($act && ($net = nl_load_net($act[0]))) {
            if ($op !== '' && isset($net['ops'][$op][1])) $fin($net, (array)$net['ops'][$op][1] + ['again' => true], './', false, true);   // this tap is already in
            if ($do === 'end') {
                $net['end'] = time();
                unset($net['summary'], $net['ops']);
                nl_summary($net);   // what it logged, for next time's regulars and fill-in
                if (!nl_save_net($net)) $msg = 'The net could not be saved, so it is still running. Check that the node\'s disk is not full, then press End Net again.';   // 0.8.24
                else {
                    $rgok = nl_regulars_add_rf($net);   // 0.8.13: tonight's RF check-ins go on My regulars
                    if (!@unlink(NL_NETS . '/active') && is_file(NL_NETS . '/active')) $msg = 'The net is saved, but it could not be closed. Press End Net again.';   // 0.8.32
                    else {
                    nl_chat_clear($net['id']);   // 0.8.28: the chat ends with the net
                    header('Location: roster.php?id=' . urlencode($net['id']) . ($rgok ? '' : '&regs=0')); exit;   // 0.8.32: not saved: the roster says so
                    }
                }
            } elseif ($do === 'walkin') {
                $c = nl_fix_call(nl_clean($_POST['call'] ?? '', 15));
                if ($c === '') { $msg = 'Type a call sign for the check-in.'; if ($ajax) $say(['ok' => false, 'why' => 'gone']); }
                elseif (!nl_real_call($c)) { $msg = $c . ' is not a full call sign, so it was not added.'; if ($ajax) $say(['ok' => false, 'why' => 'call']); }   // 0.8.31
                else {
                    // a call sign seen in an earlier net gets its name and place filled in
                    $kn = nl_known()[nl_callsign($c)] ?? null;
                    if ($kn && nl_clean($_POST['name'] ?? '') === '') $_POST['name'] = $kn['name'];
                    if ($kn && nl_clean($_POST['loc'] ?? '') === '') $_POST['loc'] = $kn['loc'];
                    // still no name: look it up online right now (QRZ if set up, else HamDB), so it shows at once
                    // what this node already knows is filled in at once (no internet); anything missing is
                    // looked up online by the page in the background right after, so net control never waits
                    $kw = nl_who($c);
                    if (nl_clean($_POST['name'] ?? '') === '') $_POST['name'] = $kw[0];
                    if (nl_clean($_POST['loc'] ?? '') === '') $_POST['loc'] = $kw[1] ?: $kw[2];
                    $wl = ['call' => $c, 'name' => nl_clean($_POST['name'] ?? ''), 'loc' => nl_clean($_POST['loc'] ?? ''),
                           'note' => nl_clean($_POST['note'] ?? ''), 'via' => (($_POST['via'] ?? 'RF') === 'RF' ? 'RF' : 'hand'), 'time' => max((int)$net['start'], $when)];
                    // One line per call sign: a call sign already on the list (waiting, checked in or checked out)
                    // never gets a second line. Waiting or checked out: that line is checked in now. Already
                    // checked in: nothing changes (blank name or town filled in). Two people pressing Add at the
                    // same moment are safe: every change waits its turn (nets/.lock), so the second one finds the first.
                    $dup = nl_find_walkin($net, $c);
                    $already = '';
                    $back = nl_link_back_in($net, $c);   // 0.8.24: checked out as a linked station, now back in
                    $go = $c;   // 0.8.3: the page jumps down to this call sign's line after Add
                    if ($dup !== null) {
                        $d = &$net['walkins'][$dup];
                        if (trim((string)($d['name'] ?? '')) === '' && $wl['name'] !== '') $d['name'] = $wl['name'];
                        if (trim((string)($d['loc'] ?? '')) === '' && $wl['loc'] !== '') $d['loc'] = $wl['loc'];
                        if (!empty($d['wait']) || !empty($d['out'])) {
                            if (!empty($d['wait'])) $d['time'] = max((int)$net['start'], $when);
                            unset($d['wait'], $d['out']);
                            nl_note_change($net, $d['call'] ?? $c, 'in');
                        } elseif ($back) nl_note_change($net, $d['call'] ?? $c, 'in');
                        else $already = nl_callsign($d['call'] ?? '') ?: strtoupper((string)($d['call'] ?? ''));
                        $go = strtoupper((string)($d['call'] ?? $c));
                        unset($d);
                    } else {
                        nl_add_line($net, $wl);
                        nl_note_change($net, $c, $back ? 'in' : 'add');
                    }
                    $fin($net, ['go' => $go] + ($already !== '' ? ['already' => $already] : []),
                        './?rf=1&go=' . rawurlencode($go) . ($already !== '' ? '&already=' . rawurlencode($already) : ''));   // the RF box is ready for the next call sign
                }
            } elseif ($do === 'rfout') {
                // an RF (typed-in) check-in checks out: the time out is stamped now. Tap again = back in.
                // 0.8.8: a checked-in linked station (EchoLink, AllStar, web) checks out the same way.
                $keys = array_slice(array_filter(explode(',', (string)($_POST['key'] ?? ''))), 0, 20);
                $out = !empty($_POST['out']);
                $lc = (string)($_POST['call'] ?? ''); $lch = false; $hit = false;
                foreach ($keys as $k) if ($k[0] !== 'w' && preg_match('/^[0-9A-Za-z-]{1,20}$/', $k) && !empty($net['edits'][$k]['ci'])) {
                    $hit = true;
                    $e = &$net['edits'][$k];
                    if ($out && empty($e['co'])) { $e['co'] = $when; $lch = true; }
                    elseif (!$out && !empty($e['co'])) { unset($e['co']); $lch = true; }
                    unset($e);
                }
                if ($lch) nl_note_change($net, $lc, $out ? 'out' : 'in');
                foreach ($keys as $k) if (($wi = nl_tapped_line($net, $k, $lc)) !== null) {
                    $hit = true;
                    $w = &$net['walkins'][$wi];
                    $wc = (string)($w['call'] ?? '');
                    if (!empty($w['wait'])) { if (!$out) { unset($w['wait'], $w['out']); $w['time'] = max((int)$net['start'], $when); nl_note_change($net, $wc, 'in'); } }   // on the list: Check in now
                    elseif ($out) { if (empty($w['out'])) { nl_note_change($net, $wc, 'out'); $w['out'] = max((int)($w['time'] ?? 0), $when, 1); } }
                    elseif (!empty($w['out'])) { unset($w['out']); nl_note_change($net, $wc, 'in'); }
                    unset($w);
                }
                $fin($net, $hit ? [] : ['ok' => false, 'why' => 'gone'], './', $hit);
            } elseif ($do === 'ci') {
                // tap to mark a linked station as an official check-in (tap again to take it back)
                $keys = array_slice(array_filter(explode(',', (string)($_POST['key'] ?? ''))), 0, 20);
                $on = !empty($_POST['on']);
                $was = false;
                foreach ($keys as $k) if (preg_match('/^[0-9A-Za-z-]{1,20}$/', $k)) { $was = $was || !empty($net['edits'][$k]['ci']); $net['edits'][$k] = array_merge($net['edits'][$k] ?? [], ['ci' => $on]); unset($net['edits'][$k]['co']); }
                if ($keys && $was !== $on) nl_note_change($net, (string)($_POST['call'] ?? ''), $on ? 'in' : 'undo');
                $fin($net);
            } elseif ($do === 'trivia') {
                // a trivia point for a correct answer (d=1), or one taken back (d=-1). The page sends it in the
                // background (ajax=1) so there is no reload; without JavaScript it is a normal form.
                // 0.8.6: two screens (net control and a helper) tapping the same station for one answer count once:
                // a +1 for a call sign within NL_TRIVIA_GAP seconds of the last +1 (from any screen) is not added.
                // Every change waits its turn (nets/.lock), so two taps at the same moment are safe too.
                $tc = nl_callsign((string)($_POST['call'] ?? '')); $td = (int)($_POST['d'] ?? 1) < 0 ? -1 : 1; $dup = false;
                if (!isset($net['tvlast']) || !is_array($net['tvlast'])) $net['tvlast'] = [];
                // 0.8.17: a checked-out station is out of the trivia game: no more points (it keeps the ones it has).
                // Its button is gone; this catches a tap from a screen that has not refreshed yet.
                $tvout = false;
                if ($tc !== '' && $td > 0) foreach (nl_roster($net, true, false)['rows'] as $x) if (nl_callsign($x['call']) === $tc && !empty($x['rfout'])) $tvout = true;
                if ($tvout) $sc = nl_trivia_score($net, $tc);
                elseif ($tc !== '' && $td > 0 && abs($when - (int)($net['tvlast'][$tc] ?? 0)) < NL_TRIVIA_GAP) { $dup = true; $sc = nl_trivia_score($net, $tc); }
                else {
                    $sc = nl_trivia_add($net, $tc, $td);
                    if ($sc !== null) {
                        if ($td > 0) $net['tvlast'][$tc] = max($when, (int)($net['tvlast'][$tc] ?? 0)); else unset($net['tvlast'][$tc]);   // taken back: a new tap counts at once
                        nl_note_change($net, $tc, $td > 0 ? 'trivia' : 'untrivia');
                    }
                }
                $fin($net, ['ok' => $sc !== null, 'score' => (int)$sc, 'dup' => $dup] + ($tvout ? ['out' => true] : []) + ($sc === null ? ['why' => 'gone'] : []), './', $sc !== null && !$dup && !$tvout);
            } elseif ($do === 'trivia_set') {
                $ok = nl_save_setting('trivia', !empty($_POST['on']) ? 'on' : 'off');   // only hides or shows the column; scores are kept
                if ($ok) { header('Location: ./'); exit; }
                $msg = NL_NOSAVE;
            } elseif ($do === 'sync_set') {
                $ok = nl_save_setting('sync', !empty($_POST['on']) ? 'on' : 'off');   // only the flash and banner; changes are noted either way
                if ($ok) { header('Location: ./'); exit; }
                $msg = NL_NOSAVE;
            } elseif ($do === 'sort') {
                $ok = nl_save_setting('sort', ($_POST['by'] ?? '') === 'name' ? 'name' : 'time');   // remembered for the next nets too
                if ($ok) { header('Location: ./'); exit; }
                $msg = NL_NOSAVE;
            } elseif ($do === 'merge') {
                $net['merge'] = !empty($_POST['on']);
                $ok = nl_save_net($net);
                if ($ok) { header('Location: ./'); exit; }
                $msg = NL_NOSAVE;
            } elseif ($do === 'edit') {
                $keys = array_slice(array_filter(explode(',', (string)($_POST['key'] ?? ''))), 0, 20);
                $vals = ['call' => nl_fix_call(nl_clean($_POST['call'] ?? '', 15)), 'name' => nl_clean($_POST['name'] ?? ''),
                         'loc' => nl_clean($_POST['loc'] ?? ''), 'note' => nl_clean($_POST['note'] ?? '')];
                // one line can stand for several (one line per call sign): change them all.
                // Delete: a typed check-in is removed; a linked station is left off this net's list and roster
                // (its link times stay in the log, so nothing else changes).
                $del = !empty($_POST['remove']);
                // a call sign fixed with Edit and no name typed: look the new call sign up right away
                if (!$del && $vals['call'] !== '') {   // known on this node: filled in at once; otherwise looked up in the background
                    $kw = nl_who($vals['call']);
                    if ($vals['name'] === '') $vals['name'] = $kw[0];
                    if ($vals['loc'] === '') $vals['loc'] = $kw[1] ?: $kw[2];
                }
                $oc = (string)($_POST['oldcall'] ?? ''); $hit = false;
                foreach ($keys as $k) {
                    if ($k[0] === 'w' && ctype_digit(substr($k, 1))) {
                        if (($wi = nl_tapped_line($net, $k, $oc)) === null) continue;   // deleted or changed on another screen meanwhile
                        $hit = true;
                        if ($del) nl_drop_line($net, $wi);
                        else { foreach ($vals as $f => $v) $net['walkins'][$wi][$f] = $v; unset($net['walkins'][$wi]['lk']); }
                    } elseif (preg_match('/^[0-9A-Za-z-]{1,20}$/', $k)) {
                        $hit = true;
                        $net['edits'][$k] = $del ? array_merge($net['edits'][$k] ?? [], ['hide' => true, 'ci' => false])
                                                 : array_merge($net['edits'][$k] ?? [], $vals, ['hide' => false]);
                    }
                }
                if (!$hit) $fin($net, ['ok' => false, 'why' => 'gone'], './', false);
                if (!$del && $vals['call'] !== '') nl_trivia_move($net, (string)($_POST['oldcall'] ?? ''), $vals['call']);   // points follow the fixed call sign
                if ($del && $keys) nl_note_change($net, (string)($_POST['oldcall'] ?? '') ?: (string)($_POST['call'] ?? ''), 'del');
                // My regulars, after the net is saved (0.8.32): when the net cannot be saved, this list stays as it is too
                $regs = function ($url) use ($del, $keys, $vals) {
                    $old = (string)($_POST['oldcall'] ?? '');
                    if ($del) return $keys && !nl_regulars_remove($old ?: (string)($_POST['call'] ?? '')) ? [['noregs' => true], './?regs=0'] : [[], $url];   // 0.8.13: off My regulars too
                    // 0.8.14: Add to My regulars (the call sign and name in the box; a name already there is kept unless one is typed)
                    if (empty($_POST['addreg']) || ($rc = nl_callsign($vals['call'] ?: $old)) === '') return [[], $url];
                    $rl = nl_my_regulars();
                    $rn = $vals['name'] !== '' ? $vals['name'] : nl_real_name($rc);   // the name in the box, else the looked-up name (QRZ or HamDB)
                    if (!isset($rl[$rc]) || $rn !== '') $rl[$rc] = $rn !== '' ? $rn : ($rl[$rc] ?? '');
                    return nl_save_my_regulars($rl) ? [['reg' => $rc], './?reg=' . rawurlencode($rc)] : [['noregs' => true], './?regs=0'];
                };
                $fin($net, [], './', true, false, $regs);
            }
        }
    }
}

$in = nl_logged_in();
$act = $in ? nl_active() : null;
$net = $act ? nl_load_net($act[0]) : null;

// ---------------------------------------------------------------- the live list (also sent alone for the page's auto-refresh)
function live_table(array $net) {
    global $ROWS;
    $r = nl_roster($net);
    $rows = $ROWS = $r['rows'];
    $myRegs = nl_my_regulars();   // 0.8.14: the Edit box shows whether a station is on My regulars
    $tv = nl_trivia_on();
    if (nl_sort_mode() === 'name') $rows = nl_sort_by_name($rows);
    // 0.8.29 (Jerry's ask): whoever has left goes to the bottom, the newest at the very end; back on = back in their place
    $left = array_filter($rows, function ($x) { return $x['gone']; });
    usort($left, function ($a, $b) { return $a['lo'] <=> $b['lo']; });
    $rows = array_merge(array_values(array_filter($rows, function ($x) { return !$x['gone']; })), $left);
    $on = 0; $ci = 0; $nw = 0; foreach ($rows as $x) { if ($x['on'] || !empty($x['linked'])) $on++; if ($x['ci']) $ci++; if (!empty($x['new'])) $nw++; }
    ob_start();
    echo '<p class="count"><b>' . $ci . '</b> checked in, <b>' . $on . '</b> linked now, <b>' . count($rows) . '</b> stations in all' . ($nw ? ', <b class="newc">' . $nw . ' new</b>' : '') . '. Updated ' . h(date('g:i:s A')) . '.</p>';
    echo '<p class="dim">Tap <b>Check in</b> when a linked station checks in on the air. Lines put on the list ahead of time are not checked in until you tap their <b>Check in</b>. Tap a checked-in station\'s green <b>&#10003;</b> to check them out (tap <b>Out</b> to check back in). This works for RF, EchoLink and AllStar.</p>';
    if (!$rows) { echo '<p class="dim">No one yet. Stations show up here a few seconds after they link to node ' . h($net['node']) . '.</p>'; return ob_get_clean(); }
    echo '<table class="list live"><thead><tr><th>#</th><th></th><th>Call</th><th>Name</th><th>Location</th><th>Node</th><th>In</th><th>Out</th><th>Min</th><th></th>' . ($tv ? '<th class="tvh">Trivia</th>' : '') . '<th class="endc">Call</th></tr></thead><tbody>';
    // the link that came on last, for the notice at the top
    $newest = function ($l) {
        usort($l, function ($a, $b) { return (int)substr(strrchr($b, '@'), 1) <=> (int)substr(strrchr($a, '@'), 1); });
        $n = (string)strstr($l[0] ?? '', '@', true);
        return preg_match('/^3[0-9]{6}$/', $n) ? 'EchoLink' : (ctype_digit($n) ? 'AllStar ' . $n : 'web');
    };
    $i = 0;
    foreach ($rows as $x) {
        $i++;
        $cls = $x['on'] ? 'on' : ($x['hand'] ? 'hand' . (!empty($x['rfout']) ? ' rfout' : '') . (!empty($x['waiting']) ? ' waiting' : '') : 'left' . (!empty($x['rfout']) ? ' rfout' : ''));
        $call = $x['call'] !== '' ? '<a href="https://www.qrz.com/db/' . rawurlencode($x['call']) . '" target="_blank" rel="noopener">' . h($x['call']) . '</a>' : '<span class="dim">?</span>';
        $tok = '<input type="hidden" name="csrf" value="' . h($_SESSION['csrf']) . '"><input type="hidden" name="do" value="ci"><input type="hidden" name="key" value="' . h(implode(',', $x['keys'])) . '"><input type="hidden" name="call" value="' . h($x['call']) . '">';
        $rfk = h(implode(',', array_filter($x['keys'], function ($k) { return $k[0] === 'w'; })));
        $rft = '<input type="hidden" name="csrf" value="' . h($_SESSION['csrf']) . '"><input type="hidden" name="do" value="rfout"><input type="hidden" name="key" value="' . $rfk . '"><input type="hidden" name="call" value="' . h($x['call']) . '">';
        $rfa = '<input type="hidden" name="csrf" value="' . h($_SESSION['csrf']) . '"><input type="hidden" name="do" value="rfout"><input type="hidden" name="key" value="' . h(implode(',', $x['keys'])) . '"><input type="hidden" name="call" value="' . h($x['call']) . '">';
        $rfl = strpos($x['via'], 'RF') !== false ? 'RF' : 'In';
        if ($x['hand'] && !empty($x['waiting'])) $cib = '<form method="post">' . $rft . '<button class="ci" title="Not in yet. Tap when they are on the air">Check in<small>out now</small></button></form>';
        elseif ($x['hand'] && !empty($x['rfout'])) $cib = '<form method="post">' . $rft . '<button class="ci out" title="Checked out. Tap to check back in">Out<small>tap = back in</small></button></form>';
        elseif ($x['hand']) $cib = '<form method="post">' . $rft . '<input type="hidden" name="out" value="1"><button class="ci yes" title="Checked in. Tap to check out">&#10003; ' . $rfl . '<small>tap = out</small></button></form>';
        // 0.8.8: linked stations (EchoLink, AllStar, web) check out like RF once checked in
        // 0.8.29: every connection of theirs is gone: a red "Left", whatever they were. A tap does what it did before
        elseif ($x['gone'] && !empty($x['rfout'])) $cib = '<form method="post">' . $rfa . '<button class="ci out gone" title="Checked out, and has left (not linked any more). Tap to check back in">Left<small>checked out</small></button></form>';
        elseif ($x['ci'] && !empty($x['rfout'])) $cib = '<form method="post">' . $rfa . '<button class="ci out" title="Checked out. Tap to check back in">Out<small>tap = back in</small></button></form>';
        elseif ($x['ci'] && $x['gone']) $cib = '<form method="post">' . $rfa . '<input type="hidden" name="out" value="1"><button class="ci yes gone" title="Checked in, and has left (not linked any more). Tap to check out">Left<small>&#10003; checked in</small></button></form>';
        elseif ($x['gone']) $cib = '<form method="post">' . $tok . '<input type="hidden" name="on" value="1"><button class="ci gone" title="Has left (not linked any more), was not checked in. Tap to check in">Left<small>tap = check in</small></button></form>';
        elseif ($x['ci']) $cib = '<form method="post">' . $rfa . '<input type="hidden" name="out" value="1"><button class="ci yes" title="Checked in. Tap to check out">&#10003; In<small>tap = out</small></button></form>';
        else $cib = '<form method="post">' . $tok . '<input type="hidden" name="on" value="1"><button class="ci">Check in</button></form>';
        if (!empty($x['new'])) $call .= ' <span class="newtag">New</span>';
        if (!empty($x['justin'])) $call .= ' <span class="justtag">' . ($x['back'] ? 'Back on' : 'Just in: tap Check in') . '</span>';
        // a typed-in line with no name or town that was not asked about yet: the page looks it up in the background
        $lkk = ($x['hand'] && empty($x['lk']) && nl_callsign($x['call']) !== '' && ($x['name'] === '' || $x['loc'] === '')) ? implode(',', array_filter($x['keys'], function ($k) { return $k[0] === 'w'; })) : '';
        echo '<tr' . ($lkk !== '' ? ' data-lk="' . h($lkk) . '"' : '') . ' class="' . $cls . ($x['ci'] ? ' isci' : '') . (!empty($x['new']) ? ' isnew' : '') . (!empty($x['justin']) ? ' justin" data-n="' . h($x['name']) . '" data-v="' . h($newest($x['lnk'])) : '') . '" data-j="' . h(implode(',', $x['lnk'])) . '" data-k="' . h(implode(',', $x['keys'])) . '" data-c="' . h(strtoupper($x['call'])) . '"><td>' . $i . '</td><td>' . $cib . '</td><td>' . $call . ($x['note'] !== '' ? '<div class="note">' . h($x['note']) . '</div>' : '') . '</td>';
        echo '<td>' . h($x['name']) . '</td><td>' . h($x['loc']) . '</td>';
        echo '<td>' . ($x['hand'] ? '<span class="via">' . h($x['via']) . '</span>' : h($x['act'] ? implode(', ', $x['act']) : $x['via'])) . '</td>';   // 0.8.29: only what is on now ("web" goes away when the phone app does); left = all of it
        echo '<td>' . (!empty($x['waiting']) ? '' : h(nl_time($x['in']))) . '</td><td>' . ($x['on'] ? '<b>on now</b>' : (!empty($x['waiting']) ? '<span class="dim">not in yet</span>' : h(nl_time($x['out'])))) . '</td>';
        echo '<td>' . h($x['mins'] === null ? '' : $x['mins']) . '</td>';
        echo '<td><button type="button" class="small" data-edit="' . h(json_encode(['key' => implode(',', $x['keys']), 'call' => $x['call'], 'name' => $x['name'], 'loc' => $x['loc'], 'note' => $x['note'], 'reg' => isset($myRegs[nl_callsign($x['call'])])])) . '">Edit</button></td>';
        if ($tv) {
            // trivia: the big green button shows the correct answers so far; each tap adds one. The small minus takes one back.
            $tc = nl_callsign($x['call']);
            if ($tc === '' || !empty($x['waiting']) || !$x['ci'] || !empty($x['rfout'])) echo '<td class="tvc"></td>';   // 0.8.4: only after Check in, never just for being linked; 0.8.17: none once checked out (points kept)
            else {
                $sc = nl_trivia_score($net, $tc);
                $tvl = NL_TRIVIA_GAP - (time() - (int)($net['tvlast'][$tc] ?? 0));   // 0.8.7: seconds left in the 15 that the button stays blue
                echo '<td class="tvc"><form method="post" class="tvf">' . '<input type="hidden" name="csrf" value="' . h($_SESSION['csrf']) . '"><input type="hidden" name="do" value="trivia"><input type="hidden" name="call" value="' . h($tc) . '">'
                   . '<button class="tv' . ($sc ? ' has' : '') . ($tvl > 0 ? ' recent" data-left="' . $tvl : '') . '" name="d" value="1" title="Correct answer: tap to add 1 for ' . h($tc) . '">&#10003; <b>' . $sc . '</b></button>'
                   . '<button class="tvm" name="d" value="-1" title="Take 1 back (tapped by mistake)" aria-label="Take one trivia point back from ' . h($tc) . '"' . ($sc ? '' : ' disabled') . '>&minus;</button></form></td>';
            }
        }
        // 0.8.11: the call sign again at the right end (plain text), so a tap out there lands on the right line
        // 0.8.12: the name in small letters just above it, to read at a glance
        echo '<td class="endc">' . ($x['name'] !== '' ? '<small>' . h($x['name']) . '</small>' : '') . h($x['call']) . '</td>';
        echo '</tr>';
    }
    echo '</tbody></table>';
    if ($r['gaps']) {
        foreach ($r['gaps'] as $g) echo '<p class="warn">Not logged from ' . h(nl_time($g[0])) . ' to ' . h(nl_time($g[1])) . ' (the node or the logger restarted).</p>';
    }
    return ob_get_clean();
}

// tap-to-check-in buttons for RF regulars from earlier nets (each button sends its call sign as an RF check-in)
function regulars_html(array $rows) {
    // (0.6.2) the old tap-to-check-in buttons are gone: last time's call signs are put on the list,
    // not checked in, when the net starts, and each line has its own Check in button.
    return '';
}

// 0.8.22: who is talking right now (asked about once a second by the page)
// 0.8.25: the same answer carries the net's save number: when it changed, the page gets the new list at once
if ($in && $net && ($_GET['part'] ?? '') === 'talk') {
    if (session_status() === PHP_SESSION_ACTIVE) session_write_close();   // never hold up the other requests
    header('Content-Type: application/json'); header('Cache-Control: no-store');
    echo json_encode(nl_talk($net) + ['sv' => (int)($net['sv'] ?? 0)]);
    exit;
}
// 0.8.27: the one request that keeps a screen up to date ("long poll"). The page says which list it has (v) and who
// it shows as talking (k). Nothing new: the answer waits here, up to 5 seconds, looking about 7 times a second.
// The moment anything changes the answer goes out with the new list in it, so there is no second trip.
// It only reads: no lock is held, and the login session is let go first, so a tap never waits for it.
if (($_GET['part'] ?? '') === 'sync') {
    if (session_status() === PHP_SESSION_ACTIVE) session_write_close();
    header('Content-Type: application/json');
    if (!$in) { echo '{"login":true}'; exit; }
    if (!$net || $net['id'] !== ($_GET['net'] ?? '')) { echo '{"ended":true}'; exit; }
    nl_screen_on($_GET['pid'] ?? '');   // 0.8.28: this screen is on; the chat's newest message (c) and the screens counted (s) wait here too (a page opened before 0.8.28 does not send them)
    $c = max(0, (int)($_GET['c'] ?? 0));
    $till = microtime(true) + min(5, max(0, (int)($_GET['hold'] ?? 0)));
    for (;;) {
        $v = nl_list_sig($net);   // worked out before the list, so a change in between is seen the next time
        $k = nl_talk($net)['k'];
        $ch = nl_chat_news($net['id']);
        if ($v !== ($_GET['v'] ?? '') || implode(',', $k) !== ($_GET['k'] ?? '') || (isset($_GET['s']) && ($ch['no'] > $c || (string)$ch['on'] !== $_GET['s'])) || microtime(true) >= $till) break;
        usleep(150000);
        clearstatcache();
        $a = nl_active();
        if (!$a || $a[0] !== $net['id']) { echo '{"ended":true}'; exit; }
        $net = nl_load_net($net['id']) ?: $net;
    }
    $o = ['v' => $v, 'k' => $k, 'chat' => $ch['no'] > $c ? nl_chat_since($net['id'], $c) : $ch];
    if ($v !== ($_GET['v'] ?? '')) {
        $t = live_table($net);
        $o['full'] = ['table' => $t, 'regs' => regulars_html($ROWS), 'trivia' => nl_trivia_on() ? nl_trivia_box($net, $ROWS) : '', 'sync' => nl_sync_info($net)];
    }
    if (extension_loaded('zlib') && !ini_get('zlib.output_compression')) ob_start('ob_gzhandler');   // about a tenth of the size on a slow link
    echo json_encode($o);
    exit;
}
if ($in && $net && ($_GET['part'] ?? '') === 'table') {   // (pages opened before 0.8.27 still ask for this)
    if (session_status() === PHP_SESSION_ACTIVE) session_write_close();
    header('Content-Type: application/json');
    $t = live_table($net);
    echo json_encode(['table' => $t, 'regs' => regulars_html($ROWS), 'trivia' => nl_trivia_on() ? nl_trivia_box($net, $ROWS) : '', 'sync' => nl_sync_info($net)]);
    exit;
}

// ---------------------------------------------------------------- page
nl_page_head($net ? $net['name'] . ' - Net Logger' : 'Net Logger');
echo '<header><h1>Net Logger</h1>' . nl_ver_html();
if ($in) echo '<a class="hlink" href="regulars.php">My regulars</a>';
if ($in) echo '<form method="post" class="logout"><input type="hidden" name="csrf" value="' . h($_SESSION['csrf']) . '"><button name="do" value="logout" class="link">Log out</button></form>';
echo '</header><main>';
if ($msg !== '') echo '<p class="warn">' . h($msg) . '</p>';
if ($in && $msg === '' && ($rg = nl_callsign($_GET['reg'] ?? '')) !== '') echo '<p class="ok">' . h($rg) . ' is on My regulars now.</p>';   // 0.8.14
if ($in && $msg === '' && !empty($_GET['nosave'])) echo '<p class="warn">' . h(NL_NOSAVE) . '</p>';   // 0.8.32
if ($in && $msg === '' && ($_GET['regs'] ?? '') === '0') echo '<p class="warn">' . h(NL_NOREGS) . '</p>';   // 0.8.32
if ($in && $msg === '' && ($al = nl_callsign($_GET['already'] ?? '')) !== '') echo '<p class="warn">' . h($al) . ' was already checked in. Nothing was added (one line per call sign).</p>';
$tok = '<input type="hidden" name="csrf" value="' . h($_SESSION['csrf'] ?? '') . '">' . ($net ? '<input type="hidden" name="net" value="' . h($net['id']) . '">' : '');

if (!$in) {
    echo '<form method="post" class="box"><h2>Log in</h2><input type="hidden" name="do" value="login">';
    echo '<label>Password <input type="password" name="pw" autofocus autocomplete="current-password"></label> <button>Log in</button></form>';
} elseif ($net) {
    $mins = (int)floor((time() - $net['start']) / 60);
    // the page settings. 0.8.23: one thin line in small print at the very top (Jerry's pick), so the net box,
    // RF check-in, Search and Trivia leaders under it can all stay on the screen
    echo '<div class="box settings" aria-label="Settings">';
    $merge = !isset($net['merge']) || $net['merge'];
    echo '<form method="post" class="switch">' . $tok . '<input type="hidden" name="do" value="merge"><input type="hidden" name="on" value="' . ($merge ? '' : '1') . '">';
    echo 'One line per call sign: <b>' . ($merge ? 'On' : 'Off') . '</b> <button class="small">' . ($merge ? 'Show every node' : 'Turn on') . '</button></form>';
    echo '<p class="switch">Sound when someone links in: <b id="sndstate">On</b> <button type="button" class="small" id="sndbtn">Turn off</button></p>';
    // 0.8.22: go to the line of who is talking (kept on this phone/computer, like the sound)
    echo '<p class="switch">Go to who is talking: <b id="tgostate">On</b> <button type="button" class="small" id="tgobtn">Turn off</button></p>';
    $tvOn = nl_trivia_on();
    echo '<form method="post" class="switch">' . $tok . '<input type="hidden" name="do" value="trivia_set"><input type="hidden" name="on" value="' . ($tvOn ? '' : '1') . '">';
    echo 'Trivia scores: <b>' . ($tvOn ? 'On' : 'Off') . '</b> <button class="small">' . ($tvOn ? 'Turn off' : 'Turn on') . '</button>' . ($tvOn ? '' : ' <span class="dim">(scores already given are kept)</span>') . '</form>';
    $syOn = nl_sync_on();
    echo '<form method="post" class="switch">' . $tok . '<input type="hidden" name="do" value="sync_set"><input type="hidden" name="on" value="' . ($syOn ? '' : '1') . '">';
    echo 'Sync notices: <b>' . ($syOn ? 'On' : 'Off') . '</b> <button class="small">' . ($syOn ? 'Turn off' : 'Turn on') . '</button> <span class="dim">(a line flashes when a helper on another screen adds or checks in a call sign)</span></form>';
    $byName = nl_sort_mode() === 'name';
    echo '<form method="post" class="switch">' . $tok . '<input type="hidden" name="do" value="sort"><input type="hidden" name="by" value="' . ($byName ? 'time' : 'name') . '">';
    echo 'Sort: <b>' . ($byName ? 'by first name (A to Z)' : 'order they came in') . '</b> <button class="small">' . ($byName ? 'Sort by time in' : 'Sort by first name') . '</button></form>';
    // 0.8.26: End Net is at the very end of this line, red, as small as the other buttons (Jerry's pick), so the net box has more room for the notes
    echo '<form method="post" class="switch endnet" onsubmit="return confirm(\'End the net now?\')">' . $tok . '<button name="do" value="end" class="small end">End Net</button></form>';
    echo '</div>';
    echo '<div class="stick">';
    echo '<section class="box running"><h2>' . h($net['name']) . '</h2>';
    echo '<p>Started ' . h(date('D M j, g:i A', $net['start'])) . ' on node ' . h($net['node']) . ' (' . $mins . ' min ago)';
    if (!empty($net['netcontrol'])) echo '. Net control: <b>' . h($net['netcontrol']) . '</b>';
    echo '.</p>';
    // 0.8.0 blue note (a helper's change, a trivia point already given): 0.8.21 shows it here, in the white space
    // right of "Net control" (Jerry's pick). Scrolled down, it floats at the top of the screen as before.
    // 0.8.23: all the notes (blue, green, yellow) sit together in the white space right of "Net control",
    // and this box stays on the screen with RF check-in, Search and Trivia leaders
    echo '<div class="notes">';
    // 0.8.24: shown when the page cannot reach the node, so an old list is never taken for a live one
    echo '<div id="offnote" class="offnote" role="alert" hidden></div>';
    // 0.8.27: taps that could not be sent yet (they are kept and sent by themselves)
    echo '<div id="waitnote" class="offnote waitnote" role="status" hidden></div>';
    // 0.8.29: the notes that come and go have their own place, so the list under it never moves when one shows
    echo '<div class="pops"><div class="popin">';
    // 0.8.18: "just connected" notice (AllStar / EchoLink only), 5 seconds, yellow since 0.8.21
    echo '<p id="joined" class="joined" role="status" hidden></p>';
    echo '<div id="syncnote" class="syncnote" role="status" aria-live="polite" hidden></div>';
    echo '</div></div>';
    echo '</div>';
    echo '</section>';
    $sig = nl_list_sig($net);
    $live = live_table($net);
    // 0.8.3: RF check-in, Search call sign (half as wide) and Trivia leaders side by side (one under the other on a phone)
    echo '<div class="pair">';
    // RF check-ins: stations on the repeater are not nodes, so Asterisk cannot see them. Net control types the call sign here.
    echo '<form method="post" class="box rf">' . $tok . '<input type="hidden" name="do" value="walkin"><input type="hidden" name="via" value="RF">';
    echo '<label>RF check-in (through the repeater) <span class="row"><input name="call" maxlength="15" autocapitalize="characters" autocomplete="off" placeholder="Call sign" list="calls" required' . (!empty($_GET['rf']) && empty($_GET['go']) ? ' autofocus' : '') . '>';
    echo '<button>Add</button></span></label><p class="dim">Type the call sign and press Add (or Enter): they are checked in now. Your regulars are already on the list: just tap their <b>Check in</b>.</p></form>';
    echo nl_chat_html();   // 0.8.28: right end of the row on a computer, under RF check-in on a phone
    // find a call sign in a long list: filters right here in the browser (no page load), kept through the 10-second refresh
    echo '<div class="box findbox"><label for="sq">Search call sign</label><span class="row"><input type="search" id="sq" maxlength="15" autocapitalize="characters" autocomplete="off" autocorrect="off" spellcheck="false" placeholder="Like 4JL" enterkeyhint="search">';
    echo '<button type="button" class="small" id="sqx">Clear</button></span><p class="dim" id="sqn">Shows only the stations that match. Clear the box to see everyone.</p></div>';
    // who is winning the trivia (refreshed with the list)
    echo '<section class="box trivia" id="trivbox">' . (nl_trivia_on() ? nl_trivia_box($net, $ROWS) : '') . '</section>';
    echo '</div>';
    echo '</div>';   // .stick
    echo '<form method="post" class="box regbox" id="regs">' . $tok . '<input type="hidden" name="do" value="walkin"><input type="hidden" name="via" value="RF"><div id="regin">' . regulars_html($ROWS) . '</div></form>';
    echo '<section id="live" data-net="' . h($net['id']) . '" data-v="' . h($sig) . '" data-sync="' . h(json_encode(nl_sync_info($net))) . '" data-nc="' . h(nl_nc_call($net)) . '">' . $live . '</section>';
    // fill-in list for the call sign boxes: everyone seen in earlier nets
    echo '<datalist id="calls">';
    foreach (nl_known() as $c => $v) echo '<option value="' . h($c) . '">' . h(trim($v['name'] . ', ' . $v['loc'], ', ')) . '</option>';
    echo '</datalist>';
    echo '<details class="box"><summary>Add a check-in with more details</summary><form method="post" class="grid">' . $tok . '<input type="hidden" name="do" value="walkin">';
    echo '<label>Call sign <input name="call" maxlength="15" autocapitalize="characters" list="calls" required></label><label>Name <input name="name" maxlength="60" placeholder="filled in if known"></label>';
    echo '<label>Location <input name="loc" maxlength="60"></label><label>Note <input name="note" maxlength="60" placeholder="mobile, traffic, short time"></label>';
    echo '<label>How they checked in <select name="via"><option value="RF">RF (repeater)</option><option value="hand">Other (phone, late, by email)</option></select></label>';
    echo '<button>Add</button></form></details>';
    echo '<dialog id="ed"><form method="post" class="grid">' . $tok . '<input type="hidden" name="do" value="edit"><input type="hidden" name="key"><input type="hidden" name="oldcall">';
    echo '<h3>Fix this check-in</h3><label>Call sign <input name="call" maxlength="15"></label><label>Name <input name="name" maxlength="60"></label>';
    echo '<label>Location <input name="loc" maxlength="60"></label><label>Note <input name="note" maxlength="60"></label>';
    echo '<div><button>Save</button> <button type="button" class="link" onclick="this.closest(\'dialog\').close()">Cancel</button></div>';
    // 0.8.14: one tap puts this station on My regulars (saves the call sign and name shown above, and any fix typed)
    echo '<div class="regrow"><button name="addreg" value="1" class="addreg" id="regbtn">Add to My regulars</button> <span class="dim" id="regis" hidden>&#10003; Already on My regulars</span></div>';
    echo '<div class="delrow"><button name="remove" value="1" class="del" id="delbtn">Delete this check-in</button>';
    echo '<p class="dim">Takes this line off tonight\'s list and the roster. Use it for a call sign typed in by mistake.</p></div></form></dialog>';
} else {
    $c = nl_conf();
    echo '<form method="post" class="box grid">' . $tok . '<input type="hidden" name="do" value="start"><h2>Start a net</h2>';
    // 0.8.9: the net name box keeps the last name typed (e.g. 2 CENT NET) until someone types a new one
    $lastName = (string)(nl_settings()['netname'] ?? '');
    if ($lastName === '') foreach (nl_all_nets() as $pn) { $lastName = (string)($pn['name'] ?? ''); break; }   // before 0.8.9: the newest saved net
    echo '<label>Net name <input name="name" maxlength="60" placeholder="Tuesday Night Net" value="' . h($lastName) . '" required></label>';
    echo '<label>Net control <input name="nc" maxlength="15" autocapitalize="characters" value="' . h($c['NETCONTROL'] ?? '') . '"></label>';
    if (count($c['NODES']) > 1) {
        echo '<label>Node <select name="node">';
        foreach ($c['NODES'] as $n) echo '<option>' . h($n) . '</option>';
        echo '</select></label>';
    } elseif ($c['NODES']) {
        echo '<input type="hidden" name="node" value="' . h($c['NODES'][0]) . '"><p>Node ' . h($c['NODES'][0]) . '</p>';
    } else {
        echo '<p class="warn">No node is set in ' . h(NL_CONF) . '. Run the installer again.</p>';
    }
    echo '<button class="start">Start Net</button><p class="dim">Stations that link (AllStar, EchoLink, web) are logged, but are not checked in until you tap their <b>Check in</b>.</p></form>';
    // past nets, newest first, with a search box (date, net name or call sign)
    $q = trim((string)($_GET['q'] ?? ''));
    $all = array_values(array_filter(nl_all_nets(), function ($n) { return !empty($n['end']); }));
    echo '<section class="box"><h2>Past nets</h2>';
    if ($all) {
        echo '<form method="get" class="search"><input name="q" value="' . h($q) . '" placeholder="Search: net name, call sign, or date like Dec 6" autocapitalize="off">';
        echo '<button>Search</button>' . ($q !== '' ? ' <a href="./">Show all</a>' : '') . '</form>';
    }
    if ($q !== '') {
        $qq = strtolower($q);
        $all = array_values(array_filter($all, function ($n) use ($qq) {
            $hay = strtolower($n['name'] . ' ' . date('D M j Y F l n/j/Y Y-m-d', $n['start']));
            if (strpos($hay, $qq) !== false) return true;
            foreach (nl_summary($n) as $l) if (strtolower($l[0]) === $qq || ($l[1] !== '' && strpos(strtolower($l[1]), $qq) !== false)) return true;
            return false;
        }));
    }
    $shown = array_slice($all, 0, 40);
    if (!$all) echo '<p class="dim">' . ($q !== '' ? 'No net matches that.' : 'None yet.') . '</p>';
    else {
        echo '<ul class="past">';
        foreach ($shown as $n) {
            $cnt = count(array_unique(array_map(function ($l) { return $l[0]; }, nl_summary($n))));
            $label = date('D M j, Y g:i A', $n['start']) . ' - ' . $n['name'];
            echo '<li><a href="roster.php?id=' . h(urlencode($n['id'])) . '">' . h($label) . '</a> <span class="dim">(' . $cnt . ' stations)</span>';
            echo ' <form method="post" class="inl" onsubmit="return confirm(' . h(json_encode('Delete this net for good?' . "\n\n" . $label . "\n\nIts roster will be gone. This cannot be undone.")) . ')">' . $tok
               . '<input type="hidden" name="do" value="delnet"><input type="hidden" name="id" value="' . h($n['id']) . '"><button class="small del">Delete</button></form></li>';
        }
        echo '</ul>';
        if (count($all) > count($shown)) echo '<p class="dim">Showing the newest ' . count($shown) . ' of ' . count($all) . '. Search to find older nets.</p>';
    }
    echo '</section>';
}
echo '</main>';
if ($net) { echo nl_chat_js(); ?>
<script>
(function () {
  var ed = document.getElementById('ed');
  document.addEventListener('click', function (e) {
    var b = e.target.closest('[data-edit]'); if (!b) return;
    var d = JSON.parse(b.getAttribute('data-edit')), f = ed.querySelector('form');
    ['key', 'call', 'name', 'loc', 'note'].forEach(function (k) { f.elements[k].value = d[k] || ''; });
    f.elements.oldcall.value = d.call || '';
    document.getElementById('regbtn').hidden = !!d.reg; document.getElementById('regis').hidden = !d.reg;   // 0.8.14
    ed.showModal();
  });
  // Delete asks first, and names the call sign
  document.getElementById('delbtn').addEventListener('click', function (e) {
    var c = ed.querySelector('form').elements.call.value || 'this check-in';
    if (!confirm('Delete ' + c + ' from tonight\'s net?\n\nIt comes off the list and the roster.')) e.preventDefault();
  });
  // a short beep and a flash when a station links in after the net started (sound can be turned off; kept on this phone/computer)
  var seen = null, snd = localStorage.getItem('nlSound') !== 'off', ac = null;
  // 0.8.20: the page reloads after every Add, Check in or Out. The stations already announced are kept
  // for this tab (with the time), so one that connected just before the reload still gets its notice and
  // beep after it. Only a list saved in the last 60 seconds is used (a page opened fresh announces nobody).
  var seenKey = 'nlSeen' + ((document.getElementById('live') || { getAttribute: function () { return ''; } }).getAttribute('data-net') || '');
  try {
    var sv = JSON.parse(sessionStorage.getItem(seenKey) || 'null');
    if (sv && typeof sv.t === 'number' && Date.now() - sv.t < 60000 && sv.k && typeof sv.k === 'object') seen = sv.k;
  } catch (e) {}
  function showSnd() { document.getElementById('sndstate').textContent = snd ? 'On' : 'Off'; document.getElementById('sndbtn').textContent = snd ? 'Turn off' : 'Turn on'; }
  document.getElementById('sndbtn').addEventListener('click', function () { snd = !snd; localStorage.setItem('nlSound', snd ? 'on' : 'off'); showSnd(); if (snd) beep(); });
  function beep() {
    try {
      ac = ac || new (window.AudioContext || window.webkitAudioContext)();
      var o = ac.createOscillator(), g = ac.createGain();
      o.frequency.value = 880; g.gain.value = 0.15; o.connect(g); g.connect(ac.destination);
      o.start(); o.stop(ac.currentTime + 0.25);
    } catch (e) {}
  }
  // 0.8.21: a station that just linked in is bright yellow for 5 seconds (kept through the list's redraws).
  // 0.8.29 (Jerry's ask): then the yellow and the "Just in" tag fade away in 1.5 seconds, like the green of who is
  // talking, so with several linking in the yellow is always the newest. (It stayed pale yellow until Check in.)
  // Told apart by the link and the time it linked (data-j), not by the line: before, someone who left and came on
  // again got no notice while the same call sign had another link on (Jerry's own nodes and the phone app).
  var brightAt = {}, JN_MS = 6500, heard = {};
  try { if (seen) brightAt = JSON.parse(sessionStorage.getItem(seenKey)).b || {}; } catch (e) {}
  function links(tr) { return (tr.getAttribute('data-j') || '').split(',').filter(Boolean); }
  function justIn() {
    var now = {}, ring = false, who = [], t = Date.now(), away = document.hidden && seen;
    document.querySelectorAll('#live tr[data-j]').forEach(function (tr) {
      var ks = links(tr), isNew = false, at = 0, just = tr.classList.contains('justin');
      ks.forEach(function (k) {
        now[k] = 1;
        if (!seen || seen[k] || !just) return;
        isNew = true; if (!heard[k]) { heard[k] = 1; ring = true; }
        if (!away) brightAt[k] = t;
      });
      if (away) return;
      if (isNew) who.push(tr);
      ks.forEach(function (k) { if (brightAt[k] && t - brightAt[k] < JN_MS) at = Math.max(at, brightAt[k]); });
      if (just && at) { if (!tr.classList.contains('flash')) tr.style.setProperty('--jn', (at - t) + 'ms'); setTimeout(justIn, at + JN_MS - t + 20); }   // a redrawn line picks up where it was
      tr.classList.toggle('flash', just && at > 0);
    });
    if (ring && snd) beep();
    if (away) return;   // nobody is looking (another tab or window is in front): beep now, show it when they are back
    if (who.length) joined(who);
    seen = now;
    Object.keys(brightAt).forEach(function (k) { if (t - brightAt[k] >= JN_MS) delete brightAt[k]; });
    try { sessionStorage.setItem(seenKey, JSON.stringify({ t: t, k: now, b: brightAt })); } catch (e) {}
  }
  document.addEventListener('visibilitychange', function () { if (!document.hidden) justIn(); });
  // 0.8.18: a station that just connected over the internet (AllStar or EchoLink, never RF) is named for 5 seconds
  // in the blank space under End Net. Their line still waits for net control to tap Check in, as before.
  // 0.8.19: 5 seconds. Each station gets its own line and its own 5 seconds, so when two or three connect
  // close together they are stacked one under the other and none is cut short (up to 4 lines).
  function joined(rows) {
    var j = document.getElementById('joined'); if (!j) return;
    var h2 = document.querySelector('.box.running h2'), net = h2 ? h2.textContent : 'the net';
    rows.forEach(function (tr) {
      var d = document.createElement('span'), b = document.createElement('b');
      b.textContent = tr.getAttribute('data-c') || 'A station';   // no call sign known yet: the node number shows in ( )
      var n = tr.getAttribute('data-n') || '', v = tr.getAttribute('data-v') || '';
      var tx = document.createElement('span'); tx.style.display = 'inline';
      // 0.8.21: the line number they are on in the list (Jerry's ask), beside the call sign
      var no = tr.cells && tr.cells[0] ? tr.cells[0].textContent.trim() : '';
      if (/^[0-9]+$/.test(no)) { var ln = document.createElement('span'); ln.className = 'ln'; ln.textContent = 'Line ' + no; tx.appendChild(ln); tx.appendChild(document.createTextNode(' ')); }
      tx.appendChild(b);
      tx.appendChild(document.createTextNode((n ? ' ' + n : '') + ' just connected to the ' + net + (v ? ' (' + v + ')' : '')));
      d.appendChild(tx);
      // 0.8.21: "Show line" takes the page to their line (it stays in its place in the list) and lights it up
      var k = tr.getAttribute('data-k'), go = document.createElement('button');
      go.type = 'button'; go.className = 'go'; go.textContent = 'Show line';
      go.addEventListener('click', function () {
        var r = null; document.querySelectorAll('#live tr.justin, #live tr[data-k]').forEach(function (x) { if (!r && x.getAttribute('data-k') === k) r = x; });
        if (r) { r.scrollIntoView({ block: 'center', behavior: 'smooth' }); r.classList.remove('flash'); void r.offsetWidth; links(r).forEach(function (x) { brightAt[x] = Date.now(); }); justIn(); }   // yellow again from the start
      });
      d.appendChild(go);
      j.appendChild(d);
      while (j.children.length > 4) j.removeChild(j.firstChild);   // more than 4 at once: the newest 4 (the notice stays in its space)
      setTimeout(function () { d.remove(); if (!j.firstChild) j.hidden = true; }, 5000);
    });
    j.hidden = !j.firstChild;
    floatJoined();
  }
  // 0.8.21: scrolled down so the net box is off the screen (phone): the notes float at the top of the screen.
  // 0.8.29: all of them together, one under the other (before, each floated by itself and the yellow one covered the blue one)
  function floatJoined() {
    var s = document.querySelector('.box.running'), n = document.querySelector('.box.running .notes');
    if (s && n) n.classList.toggle('float', s.getBoundingClientRect().bottom < 0);
  }
  addEventListener('scroll', floatJoined, { passive: true });
  // 0.8.22: who is talking. The node tells the page at once (0.8.27) which stations linked STRAIGHT to the node are
  // keyed up (never a hub or anyone behind one: the node cannot tell who that is). Their line turns green with
  // a "Talking" tag for 5 seconds, then fades (0.8.23: the green bar at the top is gone). When someone starts
  // talking, the page goes to their line, but only if nobody touched the page in the last 5 seconds (so it
  // never moves while you type or tap). "Go to who is talking" turns that off on this phone/computer.
  var talkK = [], talkGo = localStorage.getItem('nlTalkGo') !== 'off', lastTouch = 0;
  ['pointerdown', 'keydown', 'wheel', 'touchstart'].forEach(function (ev) { addEventListener(ev, function () { lastTouch = Date.now(); }, { passive: true, capture: true }); });
  function showTgo() { document.getElementById('tgostate').textContent = talkGo ? 'On' : 'Off'; document.getElementById('tgobtn').textContent = talkGo ? 'Turn off' : 'Turn on'; }
  document.getElementById('tgobtn').addEventListener('click', function () { talkGo = !talkGo; localStorage.setItem('nlTalkGo', talkGo ? 'on' : 'off'); showTgo(); });
  showTgo();
  // 0.8.23 (Jerry's pick): no bar at the top. When someone keys up, their line is green with the Talking tag
  // for 5 seconds, then the green fades out (in about 1.5 seconds) even if they are still talking. Each new
  // key-up starts it again. The page goes to their line as before.
  var talkFrom = {}, TALK_MS = 6500, NC = document.getElementById('live').getAttribute('data-nc') || '';
  function applyTalk(fresh) {
    var t = Date.now(), jump = null;
    fresh.forEach(function (k) { talkFrom[k] = t; });
    Object.keys(talkFrom).forEach(function (k) { if (talkK.indexOf(k) < 0) delete talkFrom[k]; });
    document.querySelectorAll('#live tr[data-k]').forEach(function (tr) {
      var ks = (tr.getAttribute('data-k') || '').split(','), from = 0;
      ks.forEach(function (k) { if (talkFrom[k] && t - talkFrom[k] < TALK_MS) from = Math.max(from, talkFrom[k]); });
      var on = from > 0;
      if (on && !tr.classList.contains('talking')) tr.style.setProperty('--tk', -(t - from) + 'ms');   // a redrawn line picks up where it was
      tr.classList.toggle('talking', on);
      var tag = tr.querySelector('.talktag');
      if (on && !tag) { tag = document.createElement('span'); tag.className = 'talktag'; tag.textContent = '\uD83C\uDF99 Talking'; tr.cells[2].appendChild(tag); }
      if (!on && tag) tag.remove();
      if (on && !jump && ks.some(function (k) { return fresh.indexOf(k) >= 0; }) && !(NC && plain(tr.getAttribute('data-c')) === NC)) jump = tr;   // 0.8.30: never to net control's own line
    });
    if (jump && talkGo && t - lastTouch > 5000 && !ed.open) jump.scrollIntoView({ block: 'center', behavior: 'smooth' });
  }
  setInterval(function () { if (Object.keys(talkFrom).length) applyTalk([]); }, 500);   // the green ends by itself
  function talking(list) {
    var k = (list || []).map(String), fresh = k.filter(function (x) { return talkK.indexOf(x) < 0; });
    talkK = k; applyTalk(fresh);
  }
  // 0.8.3: after an RF Add the page goes down to that station's line and lights it up for 2 seconds.
  // The cursor still waits in the RF box (without scrolling back up), ready for the next call sign.
  var goCall = '', goUntil = 0;
  function relight() {   // the list is redrawn every few seconds: keep the light on that line until the 2 seconds are up
    var lit = Date.now() < goUntil, tr = null;
    document.querySelectorAll('#live tr[data-c]').forEach(function (r) {
      var me = lit && !tr && r.getAttribute('data-c') === goCall;
      if (me) tr = r;
      r.classList.toggle('gohere', me);
    });
    return tr;
  }
  (function () {
    var u = new URL(location.href), go = (u.searchParams.get('go') || '').toUpperCase();
    if (!go) return;
    u.searchParams.delete('go');
    try { history.replaceState(null, '', u.pathname + u.search + u.hash); } catch (e) {}   // a reload does not jump again
    goCall = go; goUntil = Date.now() + 2000;
    var tr = relight();
    if (tr && !tr.hidden) tr.scrollIntoView({ block: 'center' });
    setTimeout(relight, 2050);
    var rf = document.querySelector('form.box.rf input[name=call]');
    if (rf) { try { rf.focus({ preventScroll: true }); } catch (e) { rf.focus(); if (tr) tr.scrollIntoView({ block: 'center' }); } }
  })();
  // Search call sign: hides rows that do not match. The text is kept on this phone/computer for this tab,
  // so the 10-second refresh and the Sort/switch buttons do not wipe it. Tapping Check in clears it for the next station.
  var sq = document.getElementById('sq'), sqn = document.getElementById('sqn'), sqHelp = sqn.textContent;
  try { sq.value = sessionStorage.getItem('nlFind') || ''; } catch (e) {}
  function find() {
    var q = sq.value.toUpperCase().replace(/[^A-Z0-9\/]/g, ''), n = 0, all = 0, hit = null;
    document.querySelectorAll('#live tr[data-c]').forEach(function (tr) {
      all++;
      var show = !q || tr.getAttribute('data-c').replace(/[^A-Z0-9\/]/g, '').indexOf(q) >= 0;
      tr.hidden = !show; tr.classList.toggle('found', !!q && show);
      if (show) { n++; if (!hit) hit = tr; }
    });
    sqn.textContent = q ? (n ? n + ' of ' + all + ' stations match "' + q + '". Clear the box to see everyone.' : 'No station matches "' + q + '". Clear the box to see everyone.') : sqHelp;
    sqn.className = q && !n ? 'warn' : 'dim';
    return hit;
  }
  function saveFind() { try { if (sq.value) sessionStorage.setItem('nlFind', sq.value); else sessionStorage.removeItem('nlFind'); } catch (e) {} }
  sq.addEventListener('input', function () { saveFind(); find(); });
  sq.addEventListener('keydown', function (e) { if (e.key === 'Enter') { e.preventDefault(); var h = find(); if (h) h.scrollIntoView({ block: 'center' }); } });
  document.getElementById('sqx').addEventListener('click', function () { sq.value = ''; saveFind(); find(); sq.focus(); });
  document.getElementById('live').addEventListener('submit', function (e) {
    if (!sq.value) return;
    sq.value = ''; saveFind(); find();
    var tr = e.target.closest('tr'); if (tr) tr.scrollIntoView({ block: 'center' });   // everyone is back on the list: stay with this line
  });
  find();
  showSnd(); justIn();
  // names and towns for call signs just typed in: asked in the background (up to 3 at once), then the list is
  // refreshed at once. Net control can keep typing the next call sign meanwhile.
  var CALL_US = new RegExp(<?= json_encode(NL_CALL_US) ?>), CALL_DX = new RegExp(<?= json_encode(NL_CALL_DX) ?>), CALL_ANY = new RegExp(<?= json_encode(NL_CALL_ANY) ?>);
  var csrf = (document.querySelector('input[name=csrf]') || {}).value || '', asking = {}, busy = 0;
  function lookups() {
    document.querySelectorAll('#live tr[data-lk]').forEach(function (tr) {
      var k = tr.getAttribute('data-lk').split(',')[0], c = tr.getAttribute('data-c');
      if (!k || asking[k + c] || busy >= 3) return;
      asking[k + c] = 1; busy++;
      var b = new URLSearchParams(); b.append('do', 'lookup'); b.append('csrf', csrf); b.append('key', k); b.append('call', c);
      fetch('./', { method: 'POST', body: b, credentials: 'same-origin', cache: 'no-store' })
        .then(function () { busy--; }, function () { busy--; });   // the new name comes with the next list
    });
  }
  // 0.8.24: "Not updating": when no answer has come from the node for about 15 seconds (25 before 0.8.27), a red note says so and
  // since when the list is old. It goes away by itself with the next answer. Time the page was asleep (phone
  // locked, another tab) does not count.
  var lastGood = Date.now(), lastTick = Date.now(), OFF_MS = 15000;
  function gotAnswer() { lastGood = Date.now(); document.getElementById('offnote').hidden = true; }
  function offCheck() {
    var t = Date.now(), n = document.getElementById('offnote');
    if (t - lastTick > 15000 || document.hidden) { if (n.hidden) lastGood = t; }
    lastTick = t;
    if (t - lastGood < OFF_MS || !n.hidden) return;
    n.textContent = 'Not updating: this page cannot reach the node. The list is from ' + new Date(lastGood).toLocaleTimeString([], { hour: 'numeric', minute: '2-digit' }) + '. It keeps trying.';
    n.hidden = false; floatJoined();
  }
  setInterval(offCheck, 2000);
  document.addEventListener('visibilitychange', function () { if (!document.hidden) { lastTick = 0; offCheck(); wake(); } });
  // 0.8.24: a brand-new call sign gets its name a moment after Add, and its line then moves to its A to Z place:
  // the page goes along and lights it up again, unless someone already touched the page (typed, tapped, scrolled).
  var goLine = -1, goLoad = Date.now();
  function goRow() { var r = null; if (goCall) document.querySelectorAll('#live tr[data-c]').forEach(function (x) { if (!r && x.getAttribute('data-c') === goCall) r = x; }); return r; }
  function goFollow() {
    var r = goRow(), i = r ? r.rowIndex : -1;
    if (goLine >= 0 && i >= 0 && i !== goLine && lastTouch <= goLoad && !r.hidden && Date.now() - goLoad < 15000) {
      goUntil = Date.now() + 2000; relight(); r.scrollIntoView({ block: 'center' }); setTimeout(relight, 2050);
    }
    goLine = i;
  }
  goFollow();
  var lastSv = 0;   // 0.8.25: the save number of the list on the screen
  // Helper sync: this browser's own id (kept on this phone/computer) goes with every change it sends.
  // Each new list compares the net's change numbers: lines someone ELSE added or checked in flash about
  // 2 seconds, with a short note at the top. Changes made here never flash here.
  var me = null, live = document.getElementById('live'), revKey = 'nlRev' + live.getAttribute('data-net'), lastRev = null, flashUntil = {};
  try { me = localStorage.getItem('nlMe'); } catch (e) {}
  if (!me || !/^[a-z0-9]{8,32}$/.test(me)) {
    try { me = sessionStorage.getItem('nlMe'); } catch (e) {}
    if (!me || !/^[a-z0-9]{8,32}$/.test(me)) {
      var a = new Uint8Array(8);
      try { crypto.getRandomValues(a); } catch (e) { for (var i = 0; i < 8; i++) a[i] = Math.floor(Math.random() * 256); }
      me = 'b' + Array.prototype.map.call(a, function (x) { return ('0' + x.toString(16)).slice(-2); }).join('');
    }
    try { localStorage.setItem('nlMe', me); } catch (e) { try { sessionStorage.setItem('nlMe', me); } catch (e2) {} }
  }
  // 0.8.27: keeping up to date. One request is always waiting at the node; the moment anything changes it answers
  // with the new list in it, and the next one goes out. A request that gets stuck is given up after 9 seconds.
  // When the node cannot be reached: try again after 0.5, 1, 2, 4, then every 5 seconds.
  var NET = live.getAttribute('data-net'), ver = live.getAttribute('data-v') || '', cur = null, again = 0, fails = 0, leaving = false;
  function leave() { if (!leaving) { leaving = true; location.reload(); } }   // the net ended or the login ran out
  function drop() { if (cur) { cur.dead = true; clearTimeout(cur.t); if (cur.ab) cur.ab.abort(); cur = null; } }
  function ask() {
    clearTimeout(again); drop();
    if (leaving) return;
    var me1 = { ab: window.AbortController ? new AbortController() : null, at: Date.now() }; cur = me1;
    me1.t = setTimeout(function () { bad(me1); }, 9000);
    fetch('./?part=sync&hold=5&net=' + NET + '&v=' + encodeURIComponent(ver) + '&k=' + encodeURIComponent(talkK.join(',')) + (window.nlChat ? nlChat.ask() : ''), { credentials: 'same-origin', cache: 'no-store', signal: me1.ab ? me1.ab.signal : undefined })
      .then(function (r) { if (!r.ok) throw 0; return r.text(); })
      .then(function (t) {
        if (me1.dead) return;
        var d; try { d = JSON.parse(t); } catch (e) { leave(); return; }
        cur = null; clearTimeout(me1.t); fails = 0; gotAnswer();
        if (d.login || d.ended) { leave(); return; }
        again = setTimeout(ask, 10);
        if (d.full) { ver = d.v; list = d.full; if (list.sync) lastSv = list.sync.sv; draw(); }
        talking(d.k);
        if (window.nlChat) nlChat.news(d.chat);   // 0.8.28
      }, function () { bad(me1); });
  }
  function bad(m) {
    if (m.dead) return;
    if (cur === m) drop();
    again = setTimeout(ask, [500, 1000, 2000, 4000, 5000][Math.min(fails++, 4)]);
  }
  function wake() { fails = 0; ask(); qFails = 0; clearTimeout(qT); send(); }   // the phone woke up or the internet is back: do not wait
  addEventListener('online', wake);
  addEventListener('pageshow', function (e) { if (e.persisted) wake(); });
  // The list is never replaced while a finger or the mouse button is down on it (the tap would be lost).
  // The newest list waits and is put up as soon as the button is let go.
  var list = { table: live.innerHTML, regs: document.getElementById('regin').innerHTML, trivia: document.getElementById('trivbox').innerHTML, sync: null }, press = 0, waiting = false;
  live.addEventListener('pointerdown', function () { press = Date.now(); }, true);
  ['pointerup', 'pointercancel'].forEach(function (ev) { addEventListener(ev, function () { if (press) setTimeout(letGo, 60); }, true); });
  // Two people tap Check in for the same station: the first tap turns the button on both screens, and the second
  // finger, already on its way, would then check the station out. So a button that was just turned by the OTHER
  // screen does not listen for 1.5 seconds.
  var flipAt = {}, mineAt = {};
  function faces() { var f = {}; live.querySelectorAll('tr[data-c]').forEach(function (tr) { var b = tr.querySelector('button.ci'); if (b) f[tr.getAttribute('data-c')] = /\bout\b/.test(b.className) ? 'out' : /\byes\b/.test(b.className) ? 'in' : 'no'; }); return f; }
  function letGo() { press = 0; if (waiting) draw(); }
  function draw() {
    if (press && Date.now() - press < 3000) { waiting = true; setTimeout(function () { if (waiting && press && Date.now() - press >= 3000) letGo(); }, 3050); return; }
    waiting = false;
    var was = faces();
    // 0.8.24: on a phone the list slides sideways: it stays where it was slid to (before, each redraw put it back)
    var lt = document.querySelector('#live table.live'), slid = lt ? lt.scrollLeft : 0;
    live.innerHTML = list.table;
    if (slid && (lt = document.querySelector('#live table.live'))) lt.scrollLeft = slid;
    document.getElementById('regin').innerHTML = list.regs;
    document.getElementById('trivbox').innerHTML = list.trivia || '';
    done = done.filter(function (o) { return o.sv > lastSv && Date.now() - o.did < 15000; });   // the list has these now
    overlay();
    var is = faces(), t0 = Date.now();
    Object.keys(is).forEach(function (c) { if (was[c] && was[c] !== is[c] && t0 - (mineAt[c] || 0) > 3000) flipAt[c] = t0; });
    find(); justIn(); lookups(); if (list.sync) sync(list.sync); goNow(); relight(); goFollow(); tvBlue(); applyTalk([]);
  }
  // 0.8.27: every tap (Check in, Out, Add, trivia, Edit) shows at once, then waits its turn in a line that is sent
  // in the background, one after the other, in the order tapped. The line is kept through a reload. Without an
  // answer a tap is sent again; it has its own id, so the node never counts it twice. A tap that could not be
  // sent for 2 minutes is dropped, and the page says so.
  var Q_KEEP = 120000, q = [], done = [], sending = false, qFails = 0, qT = 0, qKey = 'nlQ' + NET, qNo = 0, tapped = {}, lastBtn = null, myNote = {};
  try { q = (JSON.parse(sessionStorage.getItem(qKey) || '[]') || []).filter(function (o) { return o && o.id && o.b; }); } catch (e) { q = []; }
  function keepQ() { try { if (q.length) sessionStorage.setItem(qKey, JSON.stringify(q)); else sessionStorage.removeItem(qKey); } catch (e) {} }
  function send() {
    if (sending || !q.length || leaving) return;
    var o = q[0], p = new URLSearchParams(o.b), over = false;
    p.set('csrf', csrf); p.set('ajax', '1'); p.set('op', o.id); p.set('net', NET); p.set('src', me); p.set('age', Math.max(0, Date.now() - o.at));
    sending = true;
    var ab = window.AbortController ? new AbortController() : null;
    var t = setTimeout(function () { if (ab) ab.abort(); fail(); }, 10000);
    function fail() { if (over) return; over = true; clearTimeout(t); sending = false; qT = setTimeout(send, [500, 1000, 2000, 4000, 5000][Math.min(qFails++, 4)]); }
    fetch('./', { method: 'POST', body: p, credentials: 'same-origin', cache: 'no-store', signal: ab ? ab.signal : undefined })
      .then(function (r) { if (!r.ok) throw 0; return r.json(); })
      .then(function (j) {
        if (over) return;
        if (!j || typeof j.ok !== 'boolean') { fail(); return; }
        over = true; clearTimeout(t); sending = false; qFails = 0;
        if (j.why === 'login' || j.why === 'csrf' || j.why === 'ended') { leave(); return; }   // the line is kept; the next page sends it or says it was not used
        q.shift(); keepQ();
        if (j.ok && !j.dup && !j.out) { o.sv = j.sv; o.did = Date.now(); if (j.sv > lastSv) done.push(o); }
        else draw();   // not used: the button goes back to what the node has
        answer(o, j); qTick(); send();
      }, fail);
  }
  function answer(o, j) {
    if (myNote[o.id]) { if (!j.ok || j.dup || j.out) unNote(myNote[o.id]); delete myNote[o.id]; }   // not counted after all
    var c = o.b.call || o.b.oldcall || 'That station';
    if (j.why === 'gone') addNote(c + ': that line was changed or deleted on another screen, so your tap was not used. Look at the list and tap again.', false, 8000);
    else if (j.why === 'call') notCall(c);
    else if (j.why === 'lock') addNote(c + ': ' + <?= json_encode(NL_NOLOCK) ?>, false, 10000);
    else if (j.why === 'save') addNote(c + ' could not be saved. The node\'s disk may be full.', false, 10000);
    else if (j.out) tvNote(c, c + ' is checked out, so no more trivia points. The points they have are kept.');
    else if (j.dup) tvDup(c, 0);
    if (j.already) addNote(j.already + ' was already checked in. Nothing was added (one line per call sign).', false, 6000);
    if (j.noregs) addNote(c + ': ' + <?= json_encode(NL_NOREGS) ?>, false, 10000);   // 0.8.32
    if (j.reg) addNote(j.reg + ' is on My regulars now.', false, 6000);
    if (j.go && j.ok) { goCall = String(j.go).toUpperCase(); goWant = Date.now(); goNow(); }
  }
  // the line of the call sign just added: go there and light it up, but never pull the page away from the next call sign being typed
  var goWant = 0;
  function goNow() {
    if (!goWant) return;
    if (Date.now() - goWant > 15000) { goWant = 0; return; }
    var r = goRow(); if (!r) return;
    var rf = document.querySelector('form.box.rf input[name=call]'), typing = rf && rf.value !== '';
    goWant = 0; goLoad = Date.now(); goLine = r.rowIndex; goUntil = Date.now() + 2000; relight(); setTimeout(relight, 2050);
    if (!r.hidden && !typing) r.scrollIntoView({ block: 'center' }); else if (typing) goLoad = 0;
  }
  // a tap whose answer got lost may be in the list already: it is not shown a second time
  function overlay() { var has = (list.sync && list.sync.ops) || []; done.concat(q).forEach(function (o) { if (has.indexOf(o.id) < 0) show(o); }); }
  // what a waiting tap does to the line on this screen, before the node has answered
  function show(o) {
    var b = o.b, tr = null, ks = (b.key || '').split(',');
    live.querySelectorAll('tr[data-k]').forEach(function (x) {
      if (tr) return;
      if (b.key ? x.getAttribute('data-k').split(',').some(function (k) { return ks.indexOf(k) >= 0; }) : plain(x.getAttribute('data-c')) === plain(b.call)) tr = x;
    });
    if (!tr) return;
    if (b.do === 'trivia') {
      var n = tr.querySelector('button.tv b'), bt = tr.querySelector('button.tv'), m = tr.querySelector('button.tvm'); if (!n) return;
      var v = Math.max(0, (parseInt(n.textContent, 10) || 0) + (b.d === '-1' ? -1 : 1));
      n.textContent = v; bt.classList.toggle('has', v > 0); m.disabled = v === 0;
      if (b.d === '-1') bt.classList.remove('recent'); else if (!bt.classList.contains('recent')) { bt.classList.add('recent'); bt.setAttribute('data-left', '15'); tvBlue(); }
    } else if (b.do === 'edit') { if (b.remove) tr.classList.add('going'); }
    else {
      var out = b.do === 'rfout' && !!b.out, f = tr.cells[1].querySelector('form'), g = f && f.querySelector('button.ci'); if (!g) return;
      var rf = b.do === 'walkin' || f.elements['do'].value === 'rfout' && (tr.classList.contains('waiting') || /RF/.test(tr.cells[5].textContent));
      f.elements['do'].value = 'rfout';
      var ou = f.querySelector('input[name=out]'), on = f.querySelector('input[name=on]'); if (on) on.remove();
      if (out) { if (ou) ou.remove(); } else if (!ou) { ou = document.createElement('input'); ou.type = 'hidden'; ou.name = 'out'; ou.value = '1'; f.appendChild(ou); }
      g.className = 'ci ' + (out ? 'out' : 'yes'); g.textContent = out ? 'Out' : '\u2713 ' + (rf ? 'RF' : 'In');
      var sm = document.createElement('small'); sm.textContent = out ? 'tap = back in' : 'tap = out'; g.appendChild(sm);
      tr.classList.remove('waiting', 'justin', 'flash'); tr.classList.add('isci'); tr.classList.toggle('rfout', out);
      var tag = tr.querySelector('.justtag'); if (tag) tag.remove();
      var ny = tr.cells[7] && tr.cells[7].querySelector('.dim'); if (ny) ny.remove();   // "not in yet"
    }
  }
  // taps still waiting: said on the page after 3 seconds, dropped after 2 minutes
  function qTick() {
    var t = Date.now(), n = document.getElementById('waitnote'), gone = [];
    q = q.filter(function (o, i) { if (t - o.at < Q_KEEP || (sending && i === 0)) return true; gone.push(o.b.call || o.b.oldcall || '?'); return false; });
    if (gone.length) { keepQ(); draw(); addNote('No answer from the node for 2 minutes. Check these lines and tap again if needed: ' + gone.join(', '), false, 60000); }
    var old = q.length && t - q[0].at > 3000;
    if (old) n.textContent = 'Slow connection: ' + (q.length === 1 ? '1 tap is' : q.length + ' taps are') + ' waiting (' + q.slice(0, 4).map(function (o) { return o.b.call || o.b.oldcall || '?'; }).join(', ') + (q.length > 4 ? ', ...' : '') + '). Sent by itself as soon as the node answers.';
    if (n.hidden === !!old) { n.hidden = !old; floatJoined(); }
  }
  setInterval(qTick, 1000);
  document.addEventListener('click', function (e) { var b = e.target.closest && e.target.closest('button'); if (b) lastBtn = b; }, true);
  document.addEventListener('submit', function (e) {
    var f = e.target; if (e.defaultPrevented || !window.fetch || !window.URLSearchParams || !f.elements) return;
    var btn = e.submitter || (lastBtn && lastBtn.form === f ? lastBtn : null), p = {};
    new FormData(f).forEach(function (v, k) { p[k] = String(v); });
    if (btn && btn.name) p[btn.name] = btn.value;
    if (p['do'] === 'end' && q.length) { e.preventDefault(); addNote('Still sending your last tap. Press End Net again in a moment.', false, 6000); return; }
    if (['walkin', 'rfout', 'ci', 'trivia', 'edit'].indexOf(p['do']) < 0) {
      // End Net, a setting or Log out: the browser is on its way to the next page. The waiting request must not answer
      // "the net has ended" now and reload this page instead of the roster. (Still here after 15 seconds: go on.)
      leaving = true; clearTimeout(again); drop();
      setTimeout(function () { leaving = false; ask(); send(); }, 15000);
      return;
    }
    e.preventDefault();
    delete p.csrf; delete p.src; delete p.net;
    var t = Date.now();
    if (p['do'] === 'rfout' || p['do'] === 'ci') {   // the button turns at once: a nervous double tap must not check in and right out again
      if (t - (tapped[p.key] || 0) < 500) return;
      var pc = (p.call || '').toUpperCase();
      if (t - (flipAt[pc] || 0) < 1500) { addNote(pc + ' was just changed on the other screen, so your tap was not used. Tap again if you still want to.', false, 5000); return; }
      mineAt[pc] = t;
      tapped[p.key] = t;
    }
    if (p['do'] === 'trivia') {
      if (!p.d) p.d = '1';
      var tv = f.querySelector('button.tv');
      if (p.d !== '-1' && tv.classList.contains('recent')) { tvDup(p.call, tv.tvEnd); return; }   // 0.8.29: still blue = that answer already counted; not sent again
      if (p.d === '-1' && !(parseInt(tv.textContent.replace(/[^0-9]/g, ''), 10) > 0)) return;   // already 0
      tv.classList.remove('pop'); void f.offsetWidth; if (p.d !== '-1') tv.classList.add('pop');
    }
    if (p['do'] === 'walkin') {
      if (!(p.call || '').trim()) return;
      if (!realCall(p.call)) {   // 0.8.31: not sent, and it stays in the box, marked, to type over or fix
        notCall(p.call.trim().toUpperCase());
        var bx = f.querySelector('input[name=call]:not([type=hidden])'); if (bx) { bx.focus({ preventScroll: true }); bx.select(); bx.classList.remove('nocall'); void bx.offsetWidth; bx.classList.add('nocall'); }
        return;
      }
      p.call = p.call.trim().toUpperCase(); mineAt[p.call] = t;
      f.reset(); if (f.classList.contains('rf')) { var c = f.querySelector('input[name=call]'); c.value = ''; try { c.focus({ preventScroll: true }); } catch (er) { c.focus(); } }
    }
    if (p['do'] === 'edit') { ed.close(); }
    var o = { id: me.slice(0, 20) + '-' + t.toString(36) + '-' + (qNo++).toString(36) + Math.floor(Math.random() * 1e6).toString(36), at: t, b: p };
    // 0.8.29 (Jerry's ask): your own trivia tap says so at the top too, at once, in the same words as the other
    // screen gets.
    q.push(o); keepQ(); show(o);
    if (p['do'] === 'trivia' && (!list.sync || list.sync.on)) {
      var w = p.d === '-1' ? 'untrivia' : 'trivia', x = who(plain(p.call), w);
      myNote[o.id] = addNote(x[0] + ' ' + WHAT[w] + x[1], false, 6000, 'tv ' + plain(p.call));
    }
    send();
  });
  // 0.8.7: a trivia button stays blue for the 15 seconds after a point (given here or on another screen),
  // so everyone sees that answer already counted. The node says how many seconds are left (data-left).
  function tvBlue() {
    live.querySelectorAll('button.tv.recent[data-left]').forEach(function (bt) {
      var s = parseInt(bt.getAttribute('data-left'), 10) || 0;
      bt.removeAttribute('data-left'); bt.tvEnd = Date.now() + s * 1000;
      setTimeout(function () { bt.classList.remove('recent'); }, s * 1000);
    });
  }
  function tvNote(c, t) { return addNote(t, false, 4000, 'tv ' + plain(c)); }
  // one box, with the seconds that are really left, counting down
  function tvDup(c, end) {
    if (!end) live.querySelectorAll('tr[data-c]').forEach(function (tr) { var b = tr.querySelector('button.tv.recent'); if (b && plain(tr.getAttribute('data-c')) === plain(c)) end = b.tvEnd; });
    function text() { var s = Math.ceil(((end || 0) - Date.now()) / 1000); return c + ' already got that point. Counted once.' + (s > 0 ? ' ' + s + (s === 1 ? ' second' : ' seconds') + ' left.' : ''); }
    var d = tvNote(c, text());
    d.count = setInterval(function () { if (d.parentNode) d.textContent = text(); else clearInterval(d.count); }, 250);
  }
  document.addEventListener('submit', function (e) {   // every form on the page says which browser sent it
    var f = e.target; if (!f || (f.method || '').toLowerCase() !== 'post') return;
    var s = f.querySelector('input[name=src]');
    if (!s) { s = document.createElement('input'); s.type = 'hidden'; s.name = 'src'; f.appendChild(s); }
    s.value = me;
  }, true);
  try { var st = sessionStorage.getItem(revKey); if (st !== null && /^[0-9]+$/.test(st)) lastRev = parseInt(st, 10); } catch (e) {}
  // 0.8.21: the note says plainly what happened to whom, with the station's name and (trivia) the new score,
  // like "KD4ABC Alan was given a trivia point (now 5)" (Jerry's wording)
  var WHAT = { add: 'was added', 'in': 'was checked in', undo: 'check-in was taken back', del: 'was deleted', trivia: 'was given a trivia point', untrivia: 'had a trivia point taken back' };
  function who(c, what) {
    var tr = null; live.querySelectorAll('tr[data-c]').forEach(function (r) { if (!tr && plain(r.getAttribute('data-c')) === c) tr = r; });
    var nm = tr && tr.querySelector('td.endc small') ? ' ' + tr.querySelector('td.endc small').textContent : '';
    var sc = (what === 'trivia' || what === 'untrivia') && tr && tr.querySelector('button.tv b') ? ' (now ' + tr.querySelector('button.tv b').textContent + ')' : '';
    return [c + nm, sc];
  }
  function tidyCall(w) { return w.replace(/-[A-Z0-9]{1,2}$/, '').replace(/^([A-Z])0(?=[0-9][A-Z]{1,4}$)/, '$1O'); }
  // the call sign on a line, read as the node does (nl_callsign): VP9/K4JLB and K4JLB/M are K4JLB
  function plain(c) {
    var p = String(c || '').toUpperCase().trim().split(/[\s,]/)[0].split('/').map(tidyCall);
    return p.filter(function (w) { return CALL_ANY.test(w) || CALL_DX.test(w); })[0] || p[0];
  }
  // 0.8.31 (Jerry's ask): only a whole call sign is checked in, never just "JLB" (same test as nl_real_call on the node)
  function realCall(s) {
    s = String(s).trim().toUpperCase();
    return [s.split(/[\s,]+/)[0], s.replace(/[\s._]+/g, '')].some(function (v) {
      return v.split('/').some(function (w) {
        w = tidyCall(w);
        return CALL_US.test(w) || CALL_DX.test(w);
      });
    });
  }
  function notCall(c) { addNote(c + ' is not a full call sign, so it was not added.', false, 8000, 'notcall'); }
  document.addEventListener('input', function (e) { if (e.target.classList) e.target.classList.remove('nocall'); });   // typing again: the red goes away
  function applyFlash() {
    var now = Date.now();
    live.querySelectorAll('tr[data-c]').forEach(function (tr) {
      var u = flashUntil[plain(tr.getAttribute('data-c'))];
      tr.classList.toggle('synced', !!u && u > now);
    });
  }
  function sync(s) {
    if (!s || typeof s.rev !== 'number') return;
    if (typeof s.sv === 'number') lastSv = s.sv;
    var mine = lastRev, said = [];
    if (lastRev === null || s.rev < lastRev) mine = s.rev;   // first look at this net (or a new net): nothing to flash
    if (s.on) (s.chg || []).forEach(function (c) {
      if (!c || c[0] <= mine || c[1] === me) return;
      if (c[3] !== 'del') flashUntil[c[2]] = Date.now() + 2200;
      if (c[3] === 'out') return;   // 0.8.25 (Jerry's ask): no note for a check-out; the line itself still shows it
      var w = who(c[2], c[3]);
      said.push([w[0] + ' ' + (WHAT[c[3]] || 'was changed') + w[1], c[3] === 'in' || c[3] === 'add' || c[3] === 'undo', /trivia/.test(c[3]) ? 'tv ' + c[2] : '']);
    });
    lastRev = s.rev;
    try { sessionStorage.setItem(revKey, String(lastRev)); } catch (e) {}
    applyFlash();
    if (said.length) {
      said.slice(-3).forEach(function (x) { addNote(x[0], x[1], 6000, x[2]); });   // 0.8.21: 6 seconds (was 4)
      setTimeout(applyFlash, 2300);   // take the outline off again
    }
  }
  // 0.8.25: each note has its own color (check-ins green, trivia points and the rest blue) and its own time on the
  // screen. Changes now come in one by one within a second, so a new note stands beside the last one, never over it.
  // 0.8.29 (Jerry's ask): one box for one thing. The same note again (or, for trivia, the same station again: key)
  // goes in the box that is already there, with its time started over.
  function addNote(t, ci, ms, key) {
    var n = document.getElementById('syncnote'), d = null;
    key = key || t;
    [].forEach.call(n.children, function (x) { if (x.noteKey === key) d = x; });
    if (d) { clearTimeout(d.noteT); clearInterval(d.count); } else { d = document.createElement('span'); d.noteKey = key; n.appendChild(d); }
    d.className = 'sn' + (ci ? ' chk' : ''); d.textContent = t;
    while (n.children.length > 3) n.removeChild(n.firstChild);   // the newest 3
    n.hidden = false; floatJoined();
    d.noteT = setTimeout(function () { unNote(d); }, ms);
    return d;
  }
  function unNote(d) { var n = document.getElementById('syncnote'); d.remove(); if (!n.firstChild) n.hidden = true; }
  try { list.sync = JSON.parse(live.getAttribute('data-sync')); sync(list.sync); } catch (e) {}
  tvBlue();
  lookups();
  overlay(); ask(); send();   // taps kept from before a reload go out now
})();
</script>
<?php }
if ($in) { ?>
<script>
// 0.8.27: taps still waiting when their net ended (or another one started) are never put in another net: say so once
(function () {
  try {
    var l = document.getElementById('live'), now = 'nlQ' + (l ? l.getAttribute('data-net') : ''), no = [];
    Object.keys(sessionStorage).forEach(function (k) {
      if (k.indexOf('nlQ') !== 0 || k === now) return;
      (JSON.parse(sessionStorage.getItem(k) || '[]') || []).forEach(function (o) { no.push((o.b && (o.b.call || o.b.oldcall)) || '?'); });
      sessionStorage.removeItem(k);
    });
    if (!no.length) return;
    var p = document.createElement('p'); p.className = 'warn'; p.id = 'notused';
    p.textContent = 'That net has ended. ' + (no.length === 1 ? 'This tap was' : 'These taps were') + ' still waiting and not used: ' + no.join(', ') + '.';
    document.querySelector('main').prepend(p);
  } catch (e) {}
})();
</script>
<?php }
echo '</body></html>';
NL_EOF_INDEX
}
emit_roster() { cat <<'NL_EOF_ROSTER'
<?php
// net-logger-installer-v1
// ASL3 Net Logger - the roster of one net, ready to print, or as a spreadsheet file (?csv=1).
// Two lists: "Checked in" (stations net control marked, and every RF check-in typed in), then
// "Also linked" (stations that linked but did not check in), leaving out quick visits under ?min= minutes.
require __DIR__ . '/common.php';
nl_require_login();
header('Cache-Control: no-store');

$net = nl_load_net($_GET['id'] ?? '');
$msg = ($_GET['regs'] ?? '') === '0' ? 'The net is saved. But ' . NL_NOREGS : '';   // 0.8.32, from End Net
if (!$net) { http_response_code(404); nl_page_head('Not found'); echo '<main><p>That net was not found. <a href="./">Back</a></p></main></body></html>'; exit; }
// marking a station as checked in (or taking it back) after the net, from this page
if ($_SERVER['REQUEST_METHOD'] === 'POST' && ($_POST['do'] ?? '') === 'ci' && nl_csrf_ok()) {
    // 0.8.32: one change at a time, on the net as it is now, so two people marking stations never undo each other.
    // The copy read before the lock is never saved: the net may have been deleted on another screen meanwhile.
    $lock = nl_lock(); $id = $net['id'];
    $now = $lock ? nl_load_net($id) : null;
    if ($lock && !$now) { http_response_code(404); nl_page_head('Not found'); echo '<main><p>That net was deleted on another screen, so nothing was changed. <a href="./">Back</a></p></main></body></html>'; exit; }
    if ($now) {
        foreach (array_slice(array_filter(explode(',', (string)($_POST['key'] ?? ''))), 0, 20) as $k)
            if (preg_match('/^[0-9A-Za-z-]{1,20}$/', $k)) {
                $now['edits'][$k] = array_merge($now['edits'][$k] ?? [], ['ci' => !empty($_POST['on'])]);
                unset($now['edits'][$k]['co']);   // 0.8.32: a check-out from before is over, as on the live list
            }
        if (nl_save_net($now)) { header('Location: ' . ($_SERVER['REQUEST_URI'] ?? 'roster.php?id=' . urlencode($id))); exit; }
    }
    $msg = $lock ? NL_NOSAVE : NL_NOLOCK;
}
$all = !empty($_GET['all']);   // every node on its own line, instead of one line per call sign
$MINS = [0, 2, 5, 10, 15, 30];
$min = isset($_GET['min']) && in_array((int)$_GET['min'], $MINS, true) ? (int)$_GET['min'] : 5;
$r = nl_roster($net, $all ? false : null);
$sort = in_array($_GET['sort'] ?? '', ['name', 'time'], true) ? $_GET['sort'] : nl_sort_mode();
$rows = $sort === 'name' ? nl_sort_by_name($r['rows']) : $r['rows'];
$rows = array_values(array_filter($rows, function ($x) { return empty($x['waiting']); }));   // put on the list but never checked in: not on the roster
$end = $net['end'] ?? 0;
$ci = array_values(array_filter($rows, function ($x) { return $x['ci']; }));
$linked = array_values(array_filter($rows, function ($x) { return !$x['ci']; }));
$short = array_values(array_filter($linked, function ($x) use ($min) { return (int)$x['mins'] < $min; }));
$linkedShown = array_values(array_filter($linked, function ($x) use ($min) { return (int)$x['mins'] >= $min; }));

$tv = !empty(array_filter((array)($net['trivia'] ?? [])));   // trivia was played at this net: show the scores
$how = function ($x) { return $x['echolink'] ? 'EchoLink' : $x['via']; };

if (!empty($_GET['csv'])) {
    // the spreadsheet has every station, with a "Checked in" column, so nothing is lost
    header('Content-Type: text/csv; charset=utf-8');
    header('Content-Disposition: attachment; filename="net-' . $net['id'] . '.csv"');
    $o = fopen('php://output', 'w');
    $cell = function ($v) { $v = (string)$v; return preg_match('/^[=+\-@]/', $v) ? "'" . $v : $v; };   // no spreadsheet formulas
    fputcsv($o, ['#', 'Checked in', 'New', 'Call', 'Name', 'Location', 'Node / how', 'Time in', 'Time out', 'Minutes', 'Note', 'Trivia']);
    $i = 0;
    foreach (array_merge($ci, $linked) as $x) {
        $i++;
        fputcsv($o, array_map($cell, [$i, $x['ci'] ? 'yes' : 'no', !empty($x['new']) ? 'yes' : '', $x['call'], $x['name'], $x['loc'], $x['echolink'] ? 'EchoLink ' . substr($x['key'], 1) : $x['via'],
                     date('H:i', $x['in']), $x['out'] ? date('H:i', $x['out']) : '', $x['mins'] ?? '', $x['note'], nl_trivia_score($net, $x['call']) ?: '']));
    }
    fclose($o);
    exit;
}

$self = function (array $set) use ($net, $all, $min) {
    global $sort;
    $q = ['id' => $net['id'], 'min' => $min, 'sort' => $sort] + ($all ? ['all' => 1] : []);
    foreach ($set as $k => $v) { if ($v === null) unset($q[$k]); else $q[$k] = $v; }
    return 'roster.php?' . http_build_query($q);
};
$table = function (array $list) use ($how, $tv, $net) {
    if (!$list) { echo '<p class="dim">None.</p>'; return; }
    echo '<table class="list"><thead><tr><th>#</th><th>Call</th><th>Name</th><th>Location</th><th>Node / how</th><th>In</th><th>Out</th><th>Min</th><th>Note</th>' . ($tv ? '<th>Trivia</th>' : '') . '</tr></thead><tbody>';
    $i = 0;
    foreach ($list as $x) {
        $i++;
        $btn = '';
        if (!$x['hand']) {
            $btn = '<form method="post" class="noprint inl"><input type="hidden" name="csrf" value="' . h($_SESSION['csrf']) . '"><input type="hidden" name="do" value="ci">'
                 . '<input type="hidden" name="key" value="' . h(implode(',', $x['keys'])) . '">' . ($x['ci'] ? '<button class="ci yes" title="Move back to Also linked">&#10003;</button>'
                 : '<input type="hidden" name="on" value="1"><button class="ci">Check in</button>') . '</form> ';
        }
        $cl = trim((!empty($x['new']) ? 'isnew ' : '') . ($x['hand'] ? 'rf' : ''));
        echo '<tr' . ($cl !== '' ? ' class="' . $cl . '"' : '') . '><td>' . $i . '</td><td>' . $btn . '<b>' . h($x['call'] ?: '?') . '</b>' . (!empty($x['new']) ? ' <span class="newtag">New</span>' : '') . '</td><td>' . h($x['name']) . '</td><td>' . h($x['loc']) . '</td>';
        echo '<td>' . h($how($x)) . '</td><td>' . h(nl_time($x['in'])) . '</td><td>' . h($x['on'] ? 'on' : nl_time($x['out'])) . '</td><td>' . h($x['mins'] ?? '') . '</td><td>' . h($x['note']) . '</td>' . ($tv ? '<td><b>' . (nl_trivia_score($net, $x['call']) ?: '') . '</b></td>' : '') . '</tr>';
    }
    echo '</tbody></table>';
};

nl_page_head($net['name'] . ' roster');
echo '<main class="roster">';
if ($msg !== '') echo '<p class="warn">' . h($msg) . '</p>';
echo '<div class="noprint box"><p><a class="home" href="./">&larr; Start page</a> &nbsp; <button onclick="window.print()">Print</button> &nbsp; <a href="' . h($self(['csv' => 1])) . '">Save as spreadsheet (CSV)</a></p>';
echo '<p>Leave off stations that only linked for less than: ';
foreach ($MINS as $m) echo $m === $min ? ' <b>' . ($m ?: 'show all') . ($m ? ' min' : '') . '</b>' : ' <a href="' . h($self(['min' => $m])) . '">' . ($m ?: 'show all') . ($m ? ' min' : '') . '</a>';
echo '<br>Sort: <b>' . ($sort === 'name' ? 'by first name' : 'order they came in') . '</b> <a href="' . h($self(['sort' => $sort === 'name' ? 'time' : 'name'])) . '">' . ($sort === 'name' ? 'Sort by time in' : 'Sort by first name') . '</a>';
echo '<br><a href="' . h($self(['all' => $all ? null : 1])) . '">' . ($all ? 'One line per call sign' : 'Show every node on its own line') . '</a></p></div>';

echo '<h1>' . h($net['name']) . '</h1>';
echo '<p>' . h(date('l, F j, Y', $net['start'])) . ' &nbsp;|&nbsp; ' . h(nl_time($net['start'])) . ' to ' . ($end ? h(nl_time($end)) : '<b>still running</b>');
if ($end) echo ' (' . (int)round(($end - $net['start']) / 60) . ' min)';
echo ' &nbsp;|&nbsp; Node ' . h($net['node']);
if (!empty($net['netcontrol'])) echo ' &nbsp;|&nbsp; Net control: <b>' . h($net['netcontrol']) . '</b>';
echo '</p>';

if ($tv) echo nl_trivia_box($net, $rows);
$nw = count(array_filter($rows, function ($x) { return !empty($x['new']); }));
echo '<h2 class="sec">Checked in: ' . count($ci) . '</h2>';
if ($nw) echo '<p><span class="newtag">New</span> = first time on this net log (' . $nw . ' tonight). Welcome them!</p>';
if (!$ci && $linked) echo '<p class="dim noprint">No linked station was marked as checked in. Use the Check in button on the net page while the net runs, or look at the list below.</p>';
$table($ci);

echo '<h2 class="sec">Also linked, did not check in: ' . count($linkedShown) . '</h2>';
$table($linkedShown);
if ($short) echo '<p class="dim">' . count($short) . ' more linked for less than ' . $min . ' minutes and are left off. <a class="noprint" href="' . h($self(['min' => 0])) . '">Show them</a></p>';

foreach ($r['gaps'] as $g) echo '<p class="warn">Not logged from ' . h(nl_time($g[0])) . ' to ' . h(nl_time($g[1])) . ' (the node or the logger restarted).</p>';
echo '<p class="noprint"><a class="home" href="./">&larr; Start page</a></p>';
echo '<p class="foot">Logged by ASL3 Net Logger ' . h(NL_VERSION) . '. Linked stations are logged by node (a node with several people on it counts once). RF check-ins through the repeater were typed in by net control and show "RF".</p>';
echo '</main>';
// Phones and browsers reopen the last page that was open. Coming back to this roster after
// 15 minutes or more away (tab reopened, reloaded, or brought back to the screen) goes to the
// start page instead, so the Net Logger always opens on the start page. A roster opened from
// the start page (End Net, past nets) shows as always.
echo '<script>(function () {
  var AWAY = 15 * 60 * 1000, K = "nlRosterSeen", hid = 0;
  function now() { return Date.now(); }
  function seen() { try { localStorage.setItem(K, String(now())); } catch (e) {} }
  function home() { location.replace("./"); }
  var t = "navigate";
  try { var nv = performance.getEntriesByType("navigation")[0]; if (nv && nv.type) t = nv.type; } catch (e) {}
  if (t === "reload" || t === "back_forward") {
    var last = 0; try { last = parseInt(localStorage.getItem(K) || "0", 10) || 0; } catch (e) {}
    if (last && now() - last >= AWAY) { home(); return; }
  }
  seen();
  window.addEventListener("pageshow", function (e) { if (e.persisted && hid && now() - hid >= AWAY) home(); });
  window.addEventListener("pagehide", function () { hid = now(); seen(); });
  document.addEventListener("visibilitychange", function () {
    if (document.visibilityState === "hidden") { hid = now(); seen(); }
    else if (hid && now() - hid >= AWAY) home();
    else hid = 0;
  });
})();</script></body></html>';
NL_EOF_ROSTER
}
emit_regulars() { cat <<'NL_EOF_REGULARS'
<?php
// net-logger-installer-v1
// ASL3 Net Logger - My regulars: the stations net control already knows (one call sign per line, a name after it if wanted).
// They are never tagged New, they pop up while typing, and they can show as tap buttons for RF check-ins.
require __DIR__ . '/common.php';
nl_require_login();
header('Cache-Control: no-store');
header('X-Frame-Options: DENY');

$msg = '';
if ($_SERVER['REQUEST_METHOD'] === 'POST') {
    if (!nl_csrf_ok()) $msg = 'The page was out of date. Please try again.';
    else {
        $list = nl_parse_regulars($_POST['list'] ?? '');
        $lock = nl_lock();
        // 0.8.32: only what was changed on this page, so stations added meanwhile (End Net, the other screen) stay
        if (isset($_POST['was'])) $list = nl_merge_regulars(nl_my_regulars(), nl_parse_regulars($_POST['was']), $list);
        if (!$lock) $msg = NL_NOLOCK;
        elseif (nl_save_my_regulars($list)) { header('Location: regulars.php?saved=' . count($list)); exit; }
        else $msg = 'Could not save the list (cannot write ' . NL_NETS . ').';
    }
}

nl_page_head('My regulars - Net Logger');
echo '<header><h1>Net Logger</h1>' . nl_ver_html() . '</header><main>';
echo '<p><a href="./">&larr; Back to the net</a></p>';
if ($msg !== '') echo '<p class="warn">' . h($msg) . '</p>';
if (isset($_GET['saved'])) echo '<p class="ok">Saved. ' . (int)$_GET['saved'] . ' call signs on your list.</p>';
$cur = nl_my_regulars();
$text = '';
foreach ($cur as $c => $n) $text .= $c . ($n !== '' ? ' ' . $n : '') . "\n";
$was = $text;
if ($msg !== '' && isset($_POST['list'])) { $text = (string)$_POST['list']; $was = (string)($_POST['was'] ?? $was); }   // not saved: the typing stays
echo '<form method="post" class="box grid"><input type="hidden" name="was" value="' . h($was) . '"><input type="hidden" name="csrf" value="' . h($_SESSION['csrf']) . '">';
echo '<h2>My regulars (' . count($cur) . ')</h2>';
echo '<p>Type or paste the stations that check in with you, <b>one per line</b>: the call sign, then a name if you want.</p>';
echo '<p class="dim">People on this list are never marked <span class="newtag">New</span>. They pop up when you type in the RF box, and the RF ones can show as tap buttons. Anyone who was on an earlier net is already known; you only need to add the rest. RF check-ins are added here when you press End Net, and a call sign you delete from the net list with Edit comes off this list too.</p>';
echo '<textarea name="list" rows="14" autocapitalize="characters" spellcheck="false">' . h($text) . '</textarea>';
echo '<button>Save my regulars</button></form>';
echo '</main></body></html>';
NL_EOF_REGULARS
}
emit_chat() { cat <<'NL_EOF_CHAT'
<?php
// net-logger-installer-v1
// ASL3 Net Logger - the Chat box (0.8.28): short messages between the screens that have the net open, and how
// many screens are on. index.php includes this file; the page also asks it directly to read and send messages.
// The chat lives beside the net's own file (nets/ID.chat), never in it, so a message can never touch the list,
// the roster or a save. It is thrown away at End Net.
require_once __DIR__ . '/common.php';

const NL_CHAT_KEEP = 100;     // the newest 100 messages of the net are kept
const NL_CHAT_IDS = 500;      // the ids of the newest 500 are remembered longer, so one sent again is never saved twice
const NL_CHAT_MAX = 200;      // letters in one message
const NL_CHAT_NAME = 20;      // letters in a name
const NL_SCREEN_SECS = 16;    // a screen not heard from for this long is off
const NL_SCREENS = NL_NETS . '/screens';   // one empty file per open screen; its time is when the screen last asked

function nl_chat_file($id) { return NL_NETS . '/' . $id . '.chat'; }

// ['no' => number of the newest message, 'm' => [[no, time, who sent it (browser id), name, text, message id], ...],
//  'ids' => [message id => its number]]
function nl_chat_load($id) {
    $d = preg_match(NL_ID_RE, (string)$id) ? json_decode((string)@file_get_contents(nl_chat_file($id)), true) : null;
    return is_array($d) && is_array($d['m'] ?? null) ? ['no' => (int)($d['no'] ?? 0), 'm' => $d['m'], 'ids' => is_array($d['ids'] ?? null) ? $d['ids'] : []] : ['no' => 0, 'm' => [], 'ids' => []];
}

// saves one message; returns its number, or 0 when it could not be saved. The same message id sent again
// (the answer got lost on the way, so the page tried once more) is not saved twice.
function nl_chat_say($id, $src, $name, $text, $uid) {
    if (!preg_match(NL_ID_RE, (string)$id)) return 0;
    $lock = @fopen(NL_NETS . '/.chatlock', 'c');   // its own lock: chat never holds up a check in
    if (!$lock || !flock($lock, LOCK_EX)) return 0;
    $act = nl_active();
    if (!$act || $act[0] !== $id) return 0;        // the net ended meanwhile
    $d = nl_chat_load($id);
    if (isset($d['ids'][$uid])) return (int)$d['ids'][$uid];
    $d['no'] = max($d['no'] + 1, (int)(microtime(true) * 1000));   // always higher than any number before it, even if the file was lost
    $d['m'][] = [$d['no'], time(), $src, $name, $text, $uid];
    $d['m'] = array_slice($d['m'], -NL_CHAT_KEEP);
    $d['ids'][$uid] = $d['no'];
    $d['ids'] = array_slice($d['ids'], -NL_CHAT_IDS, null, true);
    $j = json_encode($d, JSON_UNESCAPED_SLASHES | JSON_INVALID_UTF8_SUBSTITUTE);
    $f = nl_chat_file($id); $tmp = $f . '.tmp';
    if (!is_string($j) || @file_put_contents($tmp, $j) !== strlen($j) || !@rename($tmp, $f)) { @unlink($tmp); return 0; }
    return $d['no'];
}

// End Net: the chat goes
function nl_chat_clear($id) {
    if (!preg_match(NL_ID_RE, (string)$id)) return;
    $lock = @fopen(NL_NETS . '/.chatlock', 'c');
    if (!$lock || !@flock($lock, LOCK_EX)) return;   // 0.8.32: an old net's chat is never shown again, so leaving it does no harm
    @unlink(nl_chat_file($id));
}

// this screen is on (called each time it asks for news; written at most every 3 seconds)
function nl_screen_on($pid) {
    if (!is_string($pid) || !preg_match('/^[a-z0-9]{8,32}$/', $pid)) return;
    if (!is_dir(NL_SCREENS)) @mkdir(NL_SCREENS, 0750);
    $f = NL_SCREENS . '/' . $pid;
    clearstatcache(true, $f);
    if (!is_file($f) || time() - (int)@filemtime($f) >= 3) @touch($f);
}
// this screen was closed. A reload says the same a moment before it is back, so it counts for 3 more seconds.
function nl_screen_off($pid) {
    if (!is_string($pid) || !preg_match('/^[a-z0-9]{8,32}$/', $pid)) return;
    $f = NL_SCREENS . '/' . $pid;
    if (is_file($f)) @touch($f, time() - NL_SCREEN_SECS + 3);
}
function nl_screens() {
    $n = 0; $t = time();
    foreach (@scandir(NL_SCREENS) ?: [] as $x) {
        if ($x[0] === '.') continue;
        $f = NL_SCREENS . '/' . $x;
        clearstatcache(true, $f);
        $age = $t - (int)@filemtime($f);
        if ($age < NL_SCREEN_SECS) $n++;
        elseif ($age > 600) @unlink($f);
    }
    return $n;
}

// the short news every screen gets with its usual answer: newest message number, screens on
function nl_chat_news($id) { return ['no' => nl_chat_load($id)['no'], 'on' => max(1, nl_screens())]; }

// messages newer than $since, ready for the page
function nl_chat_since($id, $since) {
    $d = nl_chat_load($id); $out = [];
    foreach ($d['m'] as $x) if ((int)$x[0] > $since) $out[] = ['no' => (int)$x[0], 't' => nl_time((int)$x[1]), 'src' => (string)$x[2], 'name' => (string)$x[3], 'text' => (string)$x[4], 'id' => (string)$x[5]];
    return ['no' => $d['no'], 'on' => max(1, nl_screens()), 'm' => $out];
}

// the box itself; the messages are filled in by the page
function nl_chat_html() {
    return '<section class="box chat" id="chat" aria-label="Chat"><h2>Chat <button type="button" class="link chatwho" id="chatwho" hidden></button>'
        . '<span class="scr" id="chaton"></span><button type="button" class="small" id="chatclr" title="Clear the chat on this screen" hidden>Clear</button></h2>'
        . '<div class="msgs" id="chatmsgs" role="log" aria-live="polite" tabindex="0"></div>'
        . '<form class="row" id="chatf" autocomplete="off"><input id="chatin" maxlength="' . NL_CHAT_MAX . '" autocomplete="off" enterkeyhint="send" aria-label="Message"><button id="chatgo">Send</button></form></section>';
}

// the page's side of the chat. index.php puts nlChat.ask() in the request that waits at the node (0.8.27) and
// calls nlChat.news() with what comes back, so a message arrives as fast as a tap does.
function nl_chat_js() { return <<<'JS'
<script>
var nlChat = (function () {
  var box = document.getElementById('chat'), live = document.getElementById('live');
  if (!box || !live || !window.fetch) { if (box) box.hidden = true; return { ask: function () { return ''; }, news: function () {} }; }
  var net = live.getAttribute('data-net'), list = document.getElementById('chatmsgs'), form = document.getElementById('chatf'),
      inp = document.getElementById('chatin'), go = document.getElementById('chatgo'), whoB = document.getElementById('chatwho'), onEl = document.getElementById('chaton');
  function get(s, k) { try { return s.getItem(k) || ''; } catch (e) { return ''; } }
  function put(s, k, v) { try { s.setItem(k, v); } catch (e) {} }
  function rnd() {
    var a = new Uint8Array(8);
    try { crypto.getRandomValues(a); } catch (e) { for (var i = 0; i < 8; i++) a[i] = Math.floor(Math.random() * 256); }
    return 'c' + Array.prototype.map.call(a, function (x) { return ('0' + x.toString(16)).slice(-2); }).join('');
  }
  var pid = get(sessionStorage, 'nlScreen') || rnd();   // this open page (for the count of screens): the same after a reload, never shared with a copied tab
  try { sessionStorage.removeItem('nlScreen'); } catch (e) {}
  var name = get(localStorage, 'nlChatName'), naming = false;
  var last = 0, shown = '', seen = parseInt(get(sessionStorage, 'nlChatSeen' + net), 10), waiting = {}, order = Promise.resolve();
  var first = isNaN(seen);                           // just opened: older messages are shown, but not as new
  seen = seen || 0;
  // 0.8.30 (Jerry's ask): Clear empties the chat on this phone/computer only, so a helper never loses a message not read yet
  var clr = document.getElementById('chatclr'), gone = parseInt(get(localStorage, 'nlChatClr' + net), 10) || 0;
  function showClr() { clr.hidden = !list.querySelector('p:not(.wait), p.bad'); }
  clr.addEventListener('click', function () {
    gone = last; put(localStorage, 'nlChatClr' + net, String(gone)); calm();
    Object.keys(waiting).forEach(function (k) { if (waiting[k].classList.contains('bad')) delete waiting[k]; });
    [].slice.call(list.children).forEach(function (p) { if (!p.classList.contains('wait') || p.classList.contains('bad')) p.remove(); });   // one still being sent stays
    showClr();
  });
  // 0.8.30 (Jerry's ask): when the other end writes, the box flashes softly for 6 seconds, then keeps a purple frame until
  // it is tapped or typed in (a minute at most). Behind another window it waits until someone looks.
  var calmT = 0, due = false;
  function calm() { due = false; clearTimeout(calmT); box.classList.remove('ring', 'unread'); }
  function ring() {
    if (document.hidden) { due = true; return; }
    calm(); void box.offsetWidth; box.classList.add('ring', 'unread'); calmT = setTimeout(calm, 60000);
  }
  document.addEventListener('visibilitychange', function () { if (due && !document.hidden) ring(); });
  box.addEventListener('pointerdown', calm); box.addEventListener('keydown', calm);

  function me() { return get(localStorage, 'nlMe') || get(sessionStorage, 'nlMe'); }   // this browser's id, made by the main script
  function post(o, ms) {
    var b = new URLSearchParams(); o.net = net; o.src = me();
    o.csrf = (document.querySelector('input[name=csrf]') || {}).value || '';
    Object.keys(o).forEach(function (k) { b.append(k, o[k]); });
    return call('chat.php', { method: 'POST', body: b }, ms);
  }
  function call(url, o, ms) {                        // a stuck connection is given up, so the chat never hangs on it
    var ab = window.AbortController ? new AbortController() : null, t = ab ? setTimeout(function () { ab.abort(); }, ms || 8000) : 0;
    o.credentials = 'same-origin'; o.cache = 'no-store'; if (ab) o.signal = ab.signal;
    return fetch(url, o).then(function (r) { return r.json(); }).then(function (d) { clearTimeout(t); return d; }, function (e) { clearTimeout(t); throw e; });
  }

  // ---- the name: typed once, kept on this phone/computer (everyone uses the same password, so the node cannot know)
  function showName() {
    var ask = naming || !name;
    whoB.hidden = ask; whoB.textContent = name; whoB.title = 'Change your name'; whoB.setAttribute('aria-label', 'Your name is ' + name + '. Change it');
    inp.placeholder = ask ? 'Your name, once' : 'Type a message';
    inp.setAttribute('aria-label', ask ? 'Your name' : 'Message'); inp.maxLength = ask ? 20 : 200;
    inp.value = ask ? name : get(sessionStorage, 'nlChatDraft'); go.textContent = ask ? 'OK' : 'Send';
  }
  whoB.addEventListener('click', function () { naming = true; showName(); inp.focus(); inp.select(); });
  inp.addEventListener('input', function () { if (name && !naming) put(sessionStorage, 'nlChatDraft', inp.value); });   // kept if the page reloads

  form.addEventListener('submit', function (e) {
    e.preventDefault();
    var v = inp.value.replace(/\s+/g, ' ').trim();
    if (naming || !name) {
      if (v) { name = v; put(localStorage, 'nlChatName', v); }
      if (!name) return;
      naming = false; showName(); inp.focus(); return;
    }
    if (!v) return;
    inp.value = ''; put(sessionStorage, 'nlChatDraft', '');
    var m = { id: rnd(), name: name, text: v, src: me(), t: 'sending' };
    waiting[m.id] = line(m); waiting[m.id].classList.add('wait'); list.scrollTop = list.scrollHeight;
    queue(m, waiting[m.id]);
  });
  function queue(m, el) { var t = Date.now(); order = order.then(function () { return send(m, el, t); }); }   // in the order they were typed
  function send(m, el, from) {
    if (!waiting[m.id]) return Promise.resolve();     // it came back with the news meanwhile: it is saved
    return post({ 'do': 'say', id: m.id, name: m.name, text: m.text, since: last }).then(function (d) {
      if (d.ok) { take(d); sent(d.saved); return; }
      if (d.why === 'save') throw 0;
      fail(m, el, d.why === 'ended' ? 'not sent, the net ended' : 'not sent, reload the page', false);
    }).catch(function () {
      if (Date.now() - from > 60000) { fail(m, el, 'not sent, tap to try again', true); return; }
      return new Promise(function (r) { setTimeout(r, 2000); }).then(function () { return send(m, el, from); });
    });
  }
  function sent(id) {                                // saved, but no longer among the newest 100: it stays here as an ordinary line
    var el = waiting[id]; if (!el) return;
    delete waiting[id]; el.onclick = null; el.classList.remove('wait', 'bad'); el.querySelector('small').textContent = 'sent'; showClr();
  }
  function fail(m, el, t, retry) {
    if (!waiting[m.id]) return;
    el.classList.add('bad'); showClr(); el.querySelector('small').textContent = t;
    if (retry) el.onclick = function () { el.onclick = null; el.classList.remove('bad'); el.querySelector('small').textContent = 'sending'; queue(m, el); };
  }

  // ---- the messages (always put on the page as plain text)
  function line(m) {
    var p = document.createElement('p'), b = document.createElement('b'), s = document.createElement('small');
    b.textContent = m.name; s.textContent = m.t;
    if (m.src === me()) p.className = 'me';
    p.appendChild(b); p.appendChild(document.createTextNode(' ' + m.text + ' ')); p.appendChild(s);
    list.appendChild(p);
    return p;
  }
  function take(d) {
    if (!d || !d.m) return;
    var low = list.scrollHeight - list.scrollTop - list.clientHeight < 30, fresh = [];
    d.m.forEach(function (m) {
      if (m.no <= last) return;
      last = m.no;
      if (waiting[m.id]) { waiting[m.id].remove(); delete waiting[m.id]; }
      if (m.no <= gone) return;                      // cleared on this screen
      var p = line(m);
      if (m.src !== me() && !first && m.no > seen) { fresh.push(m); p.classList.add('new'); setTimeout(function () { p.classList.remove('new'); }, 15000); }
    });
    Object.keys(waiting).forEach(function (k) { if (waiting[k].parentNode) list.appendChild(waiting[k]); });   // still on their way: at the end
    if (low || fresh.length) list.scrollTop = list.scrollHeight;
    first = false; seen = Math.max(last, seen); put(sessionStorage, 'nlChatSeen' + net, String(seen));
    showClr();
    if (fresh.length) { ring(); pop(fresh); }
    screens(d.on);
  }
  // the chat box is off the screen (a phone scrolled down): the message shows at the top for 8 seconds; a tap goes to the chat
  function pop(ms) {
    var r = box.getBoundingClientRect(), h = window.innerHeight;
    if (r.top >= 0 && r.bottom <= h) return;
    var n = document.getElementById('chatpop');
    if (!n) { n = document.createElement('div'); n.id = 'chatpop'; n.setAttribute('role', 'status'); (document.querySelector('.box.running .pops') || document.body).appendChild(n); }   // 0.8.29: under the other notes, not over them
    ms.slice(-3).forEach(function (m) {
      var b = document.createElement('button'), w = document.createElement('b');
      b.type = 'button'; w.textContent = m.name + ': '; b.appendChild(w); b.appendChild(document.createTextNode(m.text));
      b.addEventListener('click', function () { n.textContent = ''; box.scrollIntoView({ block: 'center', behavior: 'smooth' }); });
      n.appendChild(b); while (n.children.length > 3) n.removeChild(n.firstChild);
      setTimeout(function () { b.remove(); }, 8000);
    });
  }
  function screens(n) {
    if (typeof n !== 'number') return;
    shown = String(n);
    onEl.textContent = n === 1 ? 'Only this screen on' : n + ' screens on'; onEl.classList.toggle('alone', n === 1);
  }
  addEventListener('resize', function () { list.scrollTop = list.scrollHeight; });
  addEventListener('pageshow', function (e) { if (e.persisted) try { sessionStorage.removeItem('nlScreen'); } catch (x) {} });
  addEventListener('pagehide', function () {
    put(sessionStorage, 'nlScreen', pid);
    try { var b = new URLSearchParams(); b.append('do', 'bye'); b.append('pid', pid); b.append('csrf', (document.querySelector('input[name=csrf]') || {}).value || ''); navigator.sendBeacon('chat.php', b); } catch (e) {}
  });
  showName();
  return {
    ask: function () { return '&pid=' + pid + '&c=' + last + '&s=' + shown; },
    news: function (c) { if (!c) return; if (c.m) take(c); else { if (first) { first = false; put(sessionStorage, 'nlChatSeen' + net, String(seen)); } screens(c.on); } }
  };
})();
</script>
JS;
}

// ---------------------------------------------------------------- asked by the page
if (realpath((string)($_SERVER['SCRIPT_FILENAME'] ?? '')) === __FILE__) {
    header('Content-Type: application/json'); header('Cache-Control: no-store'); header('X-Frame-Options: DENY');
    $in = nl_logged_in(); $post = ($_SERVER['REQUEST_METHOD'] ?? '') === 'POST'; $good = $post && nl_csrf_ok();
    $src = nl_src();
    session_write_close();   // never hold up this browser's other requests
    $act = nl_active();
    if (!$in) { http_response_code(403); echo '{"ok":false,"why":"login"}'; exit; }
    if ($post && !$good) { http_response_code(403); echo '{"ok":false,"why":"old"}'; exit; }
    $net = (string)($_REQUEST['net'] ?? '');
    if ($post && ($_POST['do'] ?? '') === 'bye') { nl_screen_off($_POST['pid'] ?? ''); echo '{"ok":true}'; exit; }
    if (!$act || $act[0] !== $net) { http_response_code(409); echo '{"ok":false,"why":"ended"}'; exit; }
    $saved = [];
    if ($post) {
        $name = nl_clean(is_string($_POST['name'] ?? '') ? $_POST['name'] ?? '' : '', NL_CHAT_NAME);
        $text = nl_clean(is_string($_POST['text'] ?? '') ? $_POST['text'] ?? '' : '', NL_CHAT_MAX);
        $uid = is_string($_POST['id'] ?? '') ? $_POST['id'] ?? '' : '';
        if ($name === '' || $text === '' || !preg_match('/^[a-z0-9]{8,40}$/', $uid)) { http_response_code(400); echo '{"ok":false,"why":"empty"}'; exit; }
        if (!nl_chat_say($net, $src, $name, $text, $uid)) { http_response_code(503); echo '{"ok":false,"why":"save"}'; exit; }
        $saved = ['saved' => $uid];   // said in so many words: the message itself may be older than what this screen asks for
    }
    echo json_encode(['ok' => true] + $saved + nl_chat_since($net, max(0, (int)($_REQUEST['since'] ?? 0))), JSON_INVALID_UTF8_SUBSTITUTE);
}
NL_EOF_CHAT
}
emit_css() { cat <<'NL_EOF_CSS'
/* net-logger-installer-v1 */
* { box-sizing: border-box; }
/* 0.8.10: page, boxes and list backgrounds a touch darker (buttons unchanged) so the pointer is easier to see */
body { margin: 0; font: 16px/1.4 system-ui, -apple-system, "Segoe UI", Roboto, sans-serif; color: #1d2330; background: #e4e8ee; }
header { display: flex; align-items: baseline; gap: .6em; padding: .6em 1em; background: #1f3a5f; color: #fff; }
header h1 { margin: 0; font-size: 1.3em; white-space: nowrap; }
header .ver { opacity: .6; font-size: .8em; }
header a.ver.upd { opacity: 1; color: #ff7b7b; font-weight: 600; text-decoration: underline; animation: nlpulse 4s ease-in-out infinite; }
header a.ver.upd:hover, header a.ver.upd:focus { animation: none; opacity: 1; }
@keyframes nlpulse { 0%, 100% { opacity: .35; } 50% { opacity: 1; } }
@media (prefers-reduced-motion: reduce) { header a.ver.upd { animation: none; } }
header .hlink { margin-left: auto; color: #fff; }
header .logout { margin-left: 1em; }
textarea { font: 1.05em/1.4 ui-monospace, Menlo, Consolas, monospace; padding: .5em; border: 1px solid #b8c2d2; border-radius: 6px; width: 100%; }
pre.ex { background: #e4e8ee; padding: .5em .8em; border-radius: 6px; }
.ok { color: #1e6b3f; background: #e6f4ea; padding: .5em .8em; border-radius: 6px; }
header .link { color: #fff; }
main { max-width: 1100px; margin: 0 auto; padding: 1em; }
h2 { margin: 0 0 .5em; font-size: 1.15em; }
.box { background: #f5f6f8; border: 1px solid #d5dbe5; border-radius: 8px; padding: 1em; margin: 0 0 1em; }
.running { border-left: 6px solid #2e8b57; }
.grid { display: grid; gap: .6em; }
label { display: grid; gap: .2em; font-weight: 600; font-size: .9em; }
label.chk { display: flex; align-items: center; gap: .4em; font-weight: 400; }
input, select { font: inherit; padding: .5em; border: 1px solid #b8c2d2; border-radius: 6px; width: 100%; }
input[type=checkbox] { width: auto; }
button { font: inherit; padding: .55em 1.1em; border: 0; border-radius: 6px; background: #1f3a5f; color: #fff; cursor: pointer; }
button.start { background: #2e8b57; font-size: 1.15em; padding: .7em 1.4em; }
button.end { background: #b03030; font-size: 1.1em; }
button.small { padding: .25em .7em; font-size: .85em; background: #5a6b85; }
button.link { background: none; color: #1f3a5f; text-decoration: underline; padding: 0; }
.list { width: 100%; border-collapse: collapse; background: #f5f6f8; }
.list th, .list td { text-align: left; padding: .45em .5em; border-bottom: 1px solid #d9dee6; vertical-align: top; }
.list th { font-size: .85em; color: #5a6b85; }
.list tr.on td:first-child { border-left: 4px solid #2e8b57; }
.list tr.left { color: #6b7587; }
.list tr.hand td:first-child { border-left: 4px solid #c9a227; }
.list tr.hand td, .list tr.rf td { background: #d8e8f8; }   /* RF check-ins: light blue (0.8.10: a touch darker) */
.note { font-size: .8em; color: #8a6d00; }
.dim { color: #7a8496; }
.warn { color: #8a2b00; background: #fff3e6; padding: .5em .8em; border-radius: 6px; }
.rf { border-left: 6px solid #c9a227; }
.rf .row { display: flex; gap: .5em; }
.rf .row input { font-size: 1.2em; text-transform: uppercase; }
.via { color: #8a6d00; font-weight: 600; }
.regbox { border-left: 6px solid #c9a227; padding-top: .4em; }
.regbox:has(#regin:empty) { display: none; }
.regs { display: flex; flex-wrap: wrap; gap: .5em; }
.regs button { background: #fff8e1; color: #1d2330; border: 1px solid #c9a227; font-weight: 700; padding: .5em .8em; display: grid; line-height: 1.1; text-align: center; }
.regs button small { font-weight: 400; font-size: .75em; color: #6b7587; }
.switch { margin: 0 0 .6em; font-size: .9em; }
.ci { padding: .35em .6em; font-size: .85em; background: #2e8b57; white-space: nowrap; }
.ci small { display: block; font-size: .72em; font-weight: 400; opacity: .8; }
button.ci.out { background: #eef0f3; color: #4a5568; border: 1px solid #9aa3b0; border-radius: 6px; display: inline-block; font-weight: 700; }
.list tr.rfout td { color: #6b7587; }
.list tr.waiting td { background: #e9ecf0; color: #6b7587; }
button.ci.yes, span.ci.yes { background: #e6f4ea; color: #1e6b3f; border: 1px solid #2e8b57; border-radius: 6px; display: inline-block; font-weight: 700; }
button.ci.gone { background: #b03030; color: #fff; border: 1px solid #8f2222; border-radius: 6px; display: inline-block; font-weight: 700; }   /* 0.8.29: they left */
button.ci.gone small { opacity: 1; }
.list tr.isci td { font-weight: 600; }
.list tr.isci .note, .list tr.isci .dim { font-weight: 400; }
form.inl { display: inline; }
.newtag { display: inline-block; background: #1565c0; color: #fff; font-size: .7em; font-weight: 700; padding: .1em .45em; border-radius: 4px; vertical-align: middle; }
.list tr.isnew td:first-child { box-shadow: inset 5px 0 0 #1565c0; }   /* New: blue tag and a blue bar */
.justtag { display: inline-block; background: #f2b705; color: #3d2e00; font-size: .7em; font-weight: 700; padding: .1em .45em; border-radius: 4px; vertical-align: middle; }
/* 0.8.29: a station that just linked in: bright yellow with a gold edge for 5 seconds, then it fades out in 1.5 seconds */
.list tr.justin:not(.flash) .justtag { display: none; }
.list tr.justin.flash .justtag { animation: nljt 6.5s linear var(--jn, 0ms) 1 both; }
@keyframes nljt { 0%, 77% { opacity: 1; } 100% { opacity: 0; } }
.list tr.justin.flash td { animation: nljn 6.5s linear var(--jn, 0ms) 1 both; }
@keyframes nljn { 0%, 77% { box-shadow: inset 0 3px 0 #c99700, inset 0 -3px 0 #c99700, inset 0 0 0 9999px #ffd84d; } 100% { box-shadow: inset 0 3px 0 transparent, inset 0 -3px 0 transparent, inset 0 0 0 9999px transparent; } }
.newc { color: #1565c0; }
.search { display: flex; gap: .5em; align-items: center; margin-bottom: .6em; }
h2.sec { margin-top: 1.2em; }
.count { margin: .2em 0 .6em; }
.past { padding-left: 1.2em; }
.past li { margin: .3em 0; }
dialog { border: 1px solid #b8c2d2; border-radius: 8px; max-width: 420px; width: 92%; }
dialog h3 { margin: 0; }
.foot { font-size: .8em; color: #7a8496; margin-top: 1.5em; }
@media (max-width: 700px) {
  .live th:nth-child(5), .live td:nth-child(5), .live th:nth-child(9), .live td:nth-child(9) { display: none; }
  main { padding: .6em; }
}
@media print {
  body { background: #fff; font-size: 11pt; }
  .box, .list { background: #fff; }   /* printed pages stay white */
  header, .noprint { display: none; }
  main { max-width: none; padding: 0; }
  .list th, .list td { padding: 3pt 5pt; border-bottom: 1px solid #999; }
  .list tr { page-break-inside: avoid; }
  .list tr.hand td, .list tr.rf td { background: #e3f0fd; -webkit-print-color-adjust: exact; print-color-adjust: exact; }
  .newtag { -webkit-print-color-adjust: exact; print-color-adjust: exact; border: 1px solid #1565c0; }
}
button.del { background: #b3261e; }
.findbox { border-left: 6px solid #1f3a5f; padding: .6em 1em; position: sticky; top: 0; z-index: 2; }
.findbox .row { display: flex; gap: .5em; align-items: center; }
.findbox input { font-size: 1.2em; text-transform: uppercase; }
.findbox p { margin: .3em 0 0; font-size: .85em; }
.list tr.found td { background: #e8f5e9; }
@media print { .findbox { display: none; } .list tr[hidden] { display: table-row; } }
.delrow { border-top: 1px solid #ddd; margin-top: .6em; padding-top: .6em; }
ul.past form.inl button.del { margin-left: .4em; padding: .3em .8em; font-size: .8em; }
/* trivia: big green tap button with the score on it, small minus to take one back, leaders box */
.list td.tvc { white-space: nowrap; vertical-align: middle; }
.tvf { display: inline-flex; gap: .35em; align-items: center; margin: 0; }
button.tv { min-width: 3.6em; min-height: 2.75em; padding: .35em .7em; font-size: 1.05em; background: #fff; color: #1e6b3f; border: 2px solid #2e8b57; font-weight: 700; touch-action: manipulation; }
button.tv.has { background: #2e8b57; color: #fff; }
button.tv b { font-size: 1.15em; }
button.tv.pop { animation: tvpop .35s ease-out; }
@keyframes tvpop { 40% { transform: scale(1.15); } }
button.tvm { min-width: 2.4em; min-height: 2.4em; padding: .2em .5em; background: #eef0f3; color: #4a5568; border: 1px solid #9aa3b0; font-weight: 700; touch-action: manipulation; }
button.tvm:disabled { opacity: .35; cursor: default; }
.trivia { border-left: 6px solid #2e8b57; padding: .6em 1em; }
.trivia:has(#trivbox:empty), #trivbox:empty { display: none; }
.trivia-box h2 { margin: 0 0 .3em; }
.trivia-win { margin: 0 0 .3em; font-size: 1.1em; color: #1e6b3f; font-weight: 600; }
.trivia-top { list-style: none; margin: 0; padding: 0; display: flex; flex-wrap: wrap; gap: .3em 1.4em; }
.trivia-top .pl { display: inline-block; min-width: 2.2em; font-weight: 700; color: #5a6b85; }
.trivia-top .sc { color: #1e6b3f; font-weight: 700; }
.roster .trivia-box { border: 1px solid #2e8b57; border-left-width: 6px; border-radius: 8px; padding: .6em 1em; margin: .6em 0; }
@media print { .roster .trivia-box { -webkit-print-color-adjust: exact; print-color-adjust: exact; } }
/* helper sync (0.8.0): a line someone else just added or checked in, and the short note at the top */
.list tr.synced td { animation: nlsync 2s ease-in-out 1; }
.list tr.synced { outline: 3px solid #1565c0; outline-offset: -3px; }
@keyframes nlsync { 0%, 60% { background: #bbdefb; } }
.syncnote { flex: 1 1 18em; display: flex; flex-wrap: wrap; justify-content: center; gap: .3em .5em; font-weight: 700; text-align: center; }
/* 0.8.25: each note has its own color: check-ins green, trivia points and the rest blue */
.syncnote .sn { flex: 1 1 auto; background: #1565c0; color: #fff; padding: .45em 1em; border-radius: 8px; }
.syncnote .sn.chk { background: #2e8b57; }   /* 0.8.26: the same green as the Check in button (was orange) */
.syncnote[hidden] { display: none; }
/* 0.8.21: in the net box, right of "Net control"; floats at the top of the screen when the net box is scrolled off */
.box.running:has(.syncnote:not([hidden])) > p:first-of-type { flex: 0 1 auto; }
.box.running .syncnote { font-size: 1.05rem; }
/* the Start page button on the roster (the screen after End Net) */
a.home { display: inline-block; background: #1f3a5f; color: #fff; padding: .55em 1.1em; border-radius: 6px; text-decoration: none; font-weight: 700; }
/* 0.8.2: the net's box at the top is one short line; the settings sit right under it in neat columns; RF check-in has gold all around */
.box.running { display: flex; flex-wrap: wrap; align-items: center; gap: .2em 1em; padding: .55em .9em; margin-bottom: .9em; }
.box.running h2 { margin: 0; font-size: 1.1em; }
.box.running p { margin: 0; font-size: .88em; color: #4a5568; flex: 1 1 16em; }
.settings { display: grid; grid-template-columns: auto auto auto; justify-content: start; gap: .35em .8em; align-items: center; font-size: .88em; padding: .6em .9em; }
.settings .switch { display: contents; }
.settings .switch button { justify-self: start; }
.settings .dim { display: none; }   /* the long notes are left off here, so every line is the same: name, On or Off, button */
form.box.rf { border: 3px solid #c9a227; border-left-width: 6px; }
/* 0.8.3: every line of the live list is one line (no names, towns, times or buttons on two lines); the page is a bit wider for it */
main:has(table.live) { max-width: 1440px; }
.list.live th, .list.live td { white-space: nowrap; vertical-align: middle; }
.list.live td { padding-top: .6em; padding-bottom: .6em; }   /* rows a little taller; the Check in buttons keep their old size */
.list tr.gohere td { background: #fff1a8 !important; transition: background .4s; }   /* the line just added with RF Add, for 2 seconds */
.list tr.gohere { outline: 3px solid #c9a227; outline-offset: -3px; }
@media (max-width: 700px) {
  table.list.live { display: block; overflow-x: auto; -webkit-overflow-scrolling: touch; }   /* phone: the list slides sideways, the rest of the page stays put */
}
/* 0.8.3: RF check-in (left) and Search call sign (right) side by side; the call sign boxes are only as wide as a call sign needs */
.pair { display: flex; gap: 1em; align-items: stretch; position: sticky; top: 0; z-index: 2; background: #e4e8ee; padding-top: .3em; margin-bottom: 1em; }
.pair > .box { flex: 2 1 0; margin: 0; min-width: 0; }
.pair > .findbox { flex: 1 1 0; }   /* Search: about half as wide as the others */
.pair .row input[type=search] { width: 100%; flex: 1 1 auto; min-width: 5em; }
.pair .trivia h2 { font-size: 1em; }
.pair .trivia-top { font-size: .9em; }
.pair .findbox { position: static; }
.pair .row { display: flex; gap: .5em; align-items: center; }
.pair .row input { width: 11em; flex: 0 0 auto; font-size: 1.2em; }
.pair .rf .row button { padding: .55em 1.3em; }
.pair p.dim { font-size: .82em; margin: .35em 0 0; }
@media (max-width: 700px) {
  .pair { display: contents; }   /* phone: one under the other, Search stays at the top of the screen as before */
  .pair > .box { margin: 0 0 1em; }
  .pair .findbox { position: sticky; top: 0; }
}
@media print { .pair { display: block; position: static; } }
/* 0.8.4: names a little bolder, the same on every line (white checked-in lines and gray waiting / RF lines alike) */
/* 0.8.5: and the same dark color on every line, so gray lines' names stand out just like white lines' */
.list.live tr td:nth-child(4) { font-weight: 650; color: #1d2330; }
/* 0.8.6: a trivia point given on another screen: the score button flashes blue with the line */
.list tr.synced button.tv { background: #1565c0; border-color: #1565c0; color: #fff; }
/* 0.8.7: the trivia button is blue for 15 seconds (30 before 0.8.17, 20 before 0.8.21) after a point (any screen); the blue note at the top is a bit bigger */
button.tv.recent, button.tv.has.recent { background: #1565c0; border-color: #1565c0; color: #fff; }
.syncnote { font-size: 1.2em; }
/* 0.8.11: the call sign again at the right end of each line (plain text, not a link) */
.list tr td.endc { white-space: nowrap; vertical-align: middle; font-weight: 700; color: #1d2330; letter-spacing: .02em; }
.list th.endc { white-space: nowrap; }
.list tr td.endc small { display: block; max-width: 11em; overflow: hidden; text-overflow: ellipsis; font-size: .72em; font-weight: 600; color: #4a5568; line-height: 1.15; letter-spacing: 0; }   /* 0.8.12: name above the call sign */
.regrow { margin-top: .2em; }   /* 0.8.14: Add to My regulars in the Edit box */
button.addreg { background: #fff8e1; color: #1d2330; border: 1px solid #c9a227; font-weight: 700; }
/* 0.8.18: "just connected" notice (AllStar / EchoLink), 5 seconds, in the blank space right of the settings */
.settings { position: relative; }
/* 0.8.21: yellow like their line, bigger, with a "Show line" button; floats at the top of the screen when scrolled down */
.joined { margin: 0; padding: .4em .9em; border-radius: 10px; background: #ffe680; border: 3px solid #c99700; color: #3d2e00; font-size: 1.15rem; font-weight: 600; }
.joined[hidden] { display: none; }
.joined span { display: flex; align-items: center; gap: .6em; flex-wrap: wrap; padding: .15em 0; }
.joined b { font-size: 1.15em; }
.joined .ln { display: inline-block; background: #1d2330; color: #ffe680; font-size: .85em; font-weight: 700; padding: .05em .5em; border-radius: 6px; vertical-align: .1em; }   /* 0.8.21: the line number */
.joined button.go { font-size: .8rem; padding: .35em .8em; background: #1d2330; color: #fff; }
/* 0.8.22: who is talking (stations linked straight to the node only): green line with a tag (0.8.23: about 5 seconds, no bar) */
/* 0.8.23: green 5 seconds, then it fades out in 1.5 seconds (the line goes back to its own color) */
.list tr.talking td { animation: nltalk 6.5s linear var(--tk, 0ms) 1 both; }
@keyframes nltalk { 0%, 77% { background-color: #bdeccc; box-shadow: inset 0 0 0 9999px #bdeccc; } 100% { background-color: transparent; box-shadow: inset 0 0 0 9999px transparent; } }
.list tr.talking td:first-child { animation-name: nltalk1; }
@keyframes nltalk1 { 0%, 77% { box-shadow: inset 7px 0 0 #1e8e4e, inset 0 0 0 9999px #bdeccc; } 100% { box-shadow: inset 7px 0 0 transparent, inset 0 0 0 9999px transparent; } }
.talktag { display: inline-block; background: #1e8e4e; color: #fff; font-size: .72em; font-weight: 700; padding: .12em .5em; border-radius: 10px; vertical-align: middle; margin-left: .3em; }

/* ======================================================================
   0.8.23: the net box stays on the screen (with RF check-in, Search and Trivia leaders),
   the settings are one thin line in small print at the very top, and a cleaner look.
   ====================================================================== */
.box { border-radius: 10px; box-shadow: 0 1px 2px rgba(16, 24, 40, .06), 0 1px 3px rgba(16, 24, 40, .05); }
header { box-shadow: 0 2px 6px rgba(16, 24, 40, .25); padding: .55em 1.2em; }
header h1 { letter-spacing: .01em; }
/* settings: one thin line, small print */
.settings { display: flex; flex-wrap: wrap; align-items: center; gap: .3em 1.4em; font-size: .78em; padding: .35em .9em; margin: 0 0 .6em; background: #eef1f5; box-shadow: none; color: #4a5568; }
.settings .switch { display: inline-flex; align-items: center; gap: .35em; margin: 0; }
.settings .switch b { color: #1d2330; }
.settings button.small { font-size: .9em; padding: .15em .6em; }
/* the part that stays on the screen */
.stick { position: sticky; top: 0; z-index: 3; background: #e4e8ee; margin: 0 -1em 1em; padding: .4em 1em .5em; border-bottom: 1px solid #d5dbe5; box-shadow: 0 6px 10px -8px rgba(16, 24, 40, .35); }
.stick .pair { position: static; margin: 0; padding: 0; background: none; }
.box.running { margin-bottom: .6em; padding: .5em .9em; }
.box.running > p:first-of-type { flex: 0 1 auto; }
.box.running .notes { flex: 1 1 20em; display: flex; flex-direction: column; gap: .3em; min-width: 0; }
.box.running .notes > * { flex: 0 0 auto; }
.box.running .notes > [hidden] { display: none !important; }
/* the boxes' titles: small, even, quiet */
.pair label, .pair .trivia h2 { font-size: .78rem; font-weight: 700; text-transform: uppercase; letter-spacing: .05em; color: #4a5568; }
.pair label .row { text-transform: none; letter-spacing: 0; font-size: 1rem; }
/* the list: a clean header row */
.list.live { border-radius: 10px; overflow: hidden; box-shadow: 0 1px 2px rgba(16, 24, 40, .06); }
.list.live th { background: #eef1f5; font-size: .74em; text-transform: uppercase; letter-spacing: .05em; color: #4a5568; }
.count { font-size: .95em; }
#live > p.dim { font-size: .85em; }
@media (max-width: 700px) {
  .stick { position: static; margin: 0; padding: 0; background: none; border: 0; box-shadow: none; }   /* phone: as before, only Search stays at the top */
}
@media print { .stick { position: static; box-shadow: none; border: 0; } .settings { display: none; } }

/* 0.8.24: "Not updating" (the page cannot reach the node): red, in the net box; floats at the top when that is off the screen */
.offnote { background: #b03030; color: #fff; font-weight: 700; padding: .45em 1em; border-radius: 8px; text-align: center; }
@media print { .offnote { display: none; } }
/* 0.8.26: End Net at the far right end of the settings line, well away from the Sort button */
.settings .endnet { margin-left: auto; }
.settings button.end { background: #b03030; }   /* stays red (small buttons are gray) */
.waitnote { background: #ffe0b0; color: #3d2600; }
/* 0.8.27: a line being deleted, until the node has answered */
.list tr.going td { opacity: .4; }
/* 0.8.28: the Chat box (purple), beside Trivia leaders; on a phone between RF check-in and Search */
.pair > .chat { flex: 2 1 0; border-left: 6px solid #6b3fa0; padding: .6em .9em; display: flex; flex-direction: column; gap: .4em; }
.pair > .rf { flex: 1.7 1 0; } .pair > .trivia { flex: 1.5 1 0; } .pair > .findbox { flex: 1.1 1 0; }
.pair .chat h2 { margin: 0; font-size: .78rem; font-weight: 700; text-transform: uppercase; letter-spacing: .05em; color: #4a5568; display: flex; align-items: baseline; gap: .6em; }
.chat .scr { margin-left: auto; text-transform: none; letter-spacing: 0; font-size: .82rem; color: #1e6b3f; }
.chat .scr:not(:empty)::before { content: ""; display: inline-block; width: .65em; height: .65em; border-radius: 50%; background: #2e8b57; margin-right: .35em; }
.chat .msgs { flex: 1 0 6.2em; height: 0; overflow-y: auto; overflow-wrap: anywhere; background: #fff; border: 1px solid #d5dbe5; border-radius: 6px; padding: .2em; font-size: 1rem; line-height: 1.3; font-weight: 500; color: #10131a; }
.chat .msgs p { margin: 0; padding: .2em .4em; border-radius: 5px; }
.chat .msgs p:not(.me) { color: #4a1d80; }   /* 0.8.30: the other end's whole message is purple, not only the name */
.chat .msgs b { margin-right: .25em; } .chat .msgs .me b { color: #1f3a5f; }
.chat .msgs small { color: #4a5568; margin-left: .5em; white-space: nowrap; font-size: .75em; }
.chat .msgs .new { background: #e6d9f7; font-weight: 600; }
.pair .chat .row input { flex: 1 1 auto; width: auto; min-width: 0; font-size: 1rem; }
.pair .chat .row button { background: #6b3fa0; }
.chat .scr.alone { color: #5a6b85; } .chat .scr.alone::before { background: #9aa3b0; }
.chat .chatwho { font-size: .82rem; text-transform: none; letter-spacing: 0; font-weight: 600; max-width: 8em; overflow: hidden; text-overflow: ellipsis; white-space: nowrap; }
.chat .msgs .wait { opacity: .6; } .chat .msgs .bad { opacity: 1; background: #fff3e6; cursor: pointer; } .chat .msgs .bad small { color: #8a2b00; }
#chatpop { position: fixed; z-index: 65; top: .5rem; left: 50%; transform: translateX(-50%); width: max-content; max-width: calc(100% - 1rem); display: grid; gap: .3em; }
#chatpop button { background: #6b3fa0; color: #fff; text-align: left; border-radius: 8px; box-shadow: 0 6px 20px rgba(0,0,0,.3); overflow-wrap: anywhere; }
@media (min-width: 701px) { .pair .rf .row input { width: 9.5em; } .pair > .chat { order: 1; } }
@media print { .chat, #chatpop { display: none; } }
/* 0.8.30: a message came in: a soft flash, once a second for 6 seconds, then the frame stays until the box is touched */
.pair > .chat.unread { box-shadow: 0 0 0 3px #6b3fa0; }
.pair > .chat.ring { animation: chatring 1s ease-in-out 6; }
@keyframes chatring { 50% { background: #d9c4f5; box-shadow: 0 0 0 5px #8a55cc; } }
@media (prefers-reduced-motion: reduce) { .pair > .chat.ring { animation: none; } }
.pair .chat h2 button.small { padding: .15em .7em; font-size: .78rem; text-transform: none; letter-spacing: 0; align-self: center; background: #5a6b85; }
/* 0.8.28: a tablet or a narrow window: two and two, without the small help lines, so all four boxes still fit */
@media (min-width: 701px) and (max-width: 1180px) {
  .pair { display: grid; grid-template-columns: 1fr 1fr; gap: .6em 1em; }
  .pair > .box { padding-top: .45em; padding-bottom: .45em; }
  .pair .rf p.dim, .pair .findbox p.dim { display: none; }
}
/* 0.8.29: the notes that come and go (yellow "just connected", trivia, check-ins). Their place in the net box is always one
   note high, so the list never moves while someone is about to tap a button. Two or three at once stand side by side over
   the whole net box, on top of the net's name (Jerry's pick), so Trivia leaders and Chat stay free. */
.pops { height: 2.6rem; }
.popin { display: flex; flex-direction: column; gap: .3em; }
.box.running .popin > * { flex: 0 0 auto; }
.popin > [hidden] { display: none !important; }
.pops .sn, .pops .joined { box-shadow: 0 2px 8px rgba(0,0,0,.25); }
.pops .joined { padding: .1em .8em; border-width: 2px; }
.notes.float { position: fixed; z-index: 70; top: .5rem; left: .5rem; right: .5rem; pointer-events: none; }
.notes.float .offnote, .pops .joined, .pops #chatpop { pointer-events: auto; }
.pops .syncnote { pointer-events: none; }   /* a tap goes through to what is under it */
.notes.float .pops, .pops #chatpop { position: static; height: auto; transform: none; max-width: none; width: auto; }
@media (min-width: 701px) {
  .box.running { position: relative; z-index: 4; }
  .pops:has(.sn + .sn) .popin, .pops:has(.joined > span + span) .popin, .pops:has(.joined:not([hidden])):has(.syncnote:not([hidden])) .popin {
    position: absolute; left: .5rem; right: .5rem; display: grid; grid-template-columns: repeat(auto-fit, minmax(20rem, 1fr)); gap: .3em .5em; align-items: start; }
  .pops .popin > .syncnote:not([hidden]) { display: contents; }
  .pops .joined { order: 1; }   /* yellow stays at the right */
  .pops .joined:has(> span + span) { display: flex; flex-wrap: wrap; gap: 0 1.5em; }
}
@media (max-width: 700px) {   /* phone: at the top of the screen, also when the net box is on the screen */
  .pops { position: fixed; z-index: 70; top: .5rem; left: .5rem; right: .5rem; height: auto; pointer-events: none; display: flex; flex-direction: column; gap: .3em; }
}
@media print { .pops { display: none; } }

/* 0.8.31 (Jerry's ask): not a full call sign: the box shakes for half a second and stays red until something is typed */
input.nocall, input.nocall:focus { border-color: #c62828; outline: 2px solid #c62828; background: #fdecea; animation: nocall .5s; }
@keyframes nocall { 0%, 100% { transform: none; } 15%, 45%, 75% { transform: translateX(-8px); } 30%, 60%, 90% { transform: translateX(8px); } }
@media (prefers-reduced-motion: reduce) { input.nocall { animation: none; } }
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
