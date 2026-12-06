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
#  It only READS from Asterisk ("rpt nodes", "rpt lstats", "echolink
#  dbdump"). It never changes a setting, never connects or disconnects
#  anything, and never writes outside /var/lib/net-logger/live.
#
#  Event lines (one per line, newest last):
#    <epoch> START <node>     the first round of a new net
#    <epoch> J <station>      a station was seen linked (joined)
#    <epoch> L <station>      a station was no longer linked (left)
#    <epoch> GAP <epoch2>     nothing was logged from epoch2 until now
#                             (the node or this service was restarted)
# ======================================================================
set -u
umask 027

BASE=${NL_BASE:-/var/lib/net-logger}
AST=${NL_ASTERISK:-/usr/sbin/asterisk}
EVERY=${NL_EVERY:-5}          # seconds between rounds while a net runs
IDLE=${NL_IDLE:-5}            # seconds between looks when no net runs
ONCE=${NL_ONCE:-0}            # tests only: do one round, then stop
ACTIVE=$BASE/nets/active
LIVE=$BASE/live

cur_id=""
last_good=0
declare -A have=()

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
  [ -n "$c" ] && printf '%s|%s\n' "$n" "$c" >> "$names"
  return 0
}

nap() { [ "$ONCE" = 1 ] && exit 0; sleep "$1"; }

while :; do
  id=""; node=""
  if [ -f "$ACTIVE" ] && [ ! -L "$ACTIVE" ]; then
    read -r id node _ < "$ACTIVE" 2>/dev/null || true
  fi
  # the web page writes this file; accept only the exact shapes it writes
  if ! [[ $id =~ ^[0-9]{8}-[0-9]{6}$ && $node =~ ^[0-9]{3,7}$ ]]; then
    cur_id=""; have=(); last_good=0
    nap "$IDLE"; continue
  fi
  ev=$LIVE/$id.events
  nowf=$LIVE/$id.now

  if [ "$id" != "$cur_id" ]; then
    # a net we have not followed yet in this run: a new net, or the same net after a restart
    cur_id=$id; have=(); last_good=0
    if [ -f "$nowf" ]; then
      { read -r last_good; while read -r x; do [ -n "$x" ] && have[$x]=1; done; } < "$nowf"
    fi
    [[ $last_good =~ ^[0-9]+$ ]] || last_good=0
    t=$(date +%s)
    if [ ! -s "$ev" ]; then
      printf '%s START %s\n' "$t" "$node" >> "$ev"
    elif [ "$last_good" -gt 0 ] && [ $((t - last_good)) -gt $((EVERY * 6)) ]; then
      printf '%s GAP %s\n' "$t" "$last_good" >> "$ev"
    fi
  fi

  if list=$(linked "$node"); then
    t=$(date +%s)
    unset now; declare -A now=()
    while read -r x; do [ -n "$x" ] && now[$x]=1; done <<< "$list"
    for x in "${!now[@]}"; do
      if [ -z "${have[$x]:-}" ]; then
        printf '%s J %s\n' "$t" "$x" >> "$ev"
        [[ $x =~ ^3[0-9]{6}$ ]] && el_name "$x"
      fi
    done
    for x in "${!have[@]}"; do
      [ -n "${now[$x]:-}" ] || printf '%s L %s\n' "$t" "$x" >> "$ev"
    done
    have=()
    for x in "${!now[@]}"; do have[$x]=1; done
    last_good=$t
    { printf '%s\n' "$t"; for x in "${!have[@]}"; do printf '%s\n' "$x"; done; } > "$nowf.tmp" && mv -f "$nowf.tmp" "$nowf"
  fi
  nap "$EVERY"
done
