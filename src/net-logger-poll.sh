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
