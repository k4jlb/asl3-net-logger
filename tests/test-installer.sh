#!/bin/bash
# Tests the installer on a pretend node in a temp folder: a first install, an update, and what is left when the disk
# is full or a step fails (0.8.32): the old version must stay whole. Changes nothing outside the temp folder.
#   bash tests/test-installer.sh
set -u
here=$(cd "$(dirname "$0")" && pwd)
T=$(mktemp -d); trap 'rm -rf "$T"' EXIT
fail=0
ok()  { echo "ok   $1"; }
bad() { echo "FAIL $1"; fail=1; }
R=$T/root; B=$T/bin; mkdir -p "$B" "$R/etc/apache2/mods-enabled" "$R/etc/asterisk" "$R/etc/systemd/system" "$R/usr/sbin" "$R/usr/local/sbin" "$R/var/www/html" "$R/var/lib" "$R/var/backups"
touch "$R/etc/apache2/mods-enabled/php8.load"; echo '[684973]' > "$R/etc/asterisk/rpt.conf"
for c in apache2ctl chown systemctl; do printf '#!/bin/sh\nexit 0\n' > "$B/$c"; done
printf '#!/bin/sh\necho Net Logger\n' > "$B/curl"; printf '#!/bin/sh\nexit 0\n' > "$R/usr/sbin/asterisk"
# install without the owner and group (those users are not on every test machine)
cat > "$B/install" <<'X'
#!/bin/bash
a=(); while [ $# -gt 0 ]; do case $1 in -o|-g) shift 2 ;; *) a+=("$1"); shift ;; esac; done; exec /usr/bin/install "${a[@]}"
X
chmod +x "$B"/* "$R/usr/sbin/asterisk"
I=$T/inst.sh
sed "1,/^emit_poll()/{s|=/var/|=$R/var/|;s|=/etc/|=$R/etc/|;s|=/usr/|=$R/usr/|}; s|\$(id -u)|0|; s|^id asterisk .*||; s|^id www-data .*||; s|-d /etc/apache2|-d $R/etc/apache2|; s|/etc/apache2/mods-enabled|$R/etc/apache2/mods-enabled|g" "$here/../install-net-logger.sh" > "$I"
grep -q "^WEB=$R/" "$I" && grep -q "^UNIT=$R/" "$I" && grep -q "^BK=$R/" "$I" || { echo "FAIL could not point the installer at the temp folder"; exit 1; }
W=$R/var/www/html/net-logger; P=$R/usr/local/sbin/net-logger-poll; U=$R/etc/systemd/system/net-logger.service; C=$R/etc/net-logger.conf; BK=$R/var/backups/net-logger
run() { PATH="$B:$PATH" bash "$I" 684973 --yes > "$T/out" 2>&1; }
sum() { (cd "$R" && find var/www usr/local etc/systemd etc/net-logger.conf -type f | sort | xargs md5sum); }
left() { find "$R" -name '*.new' -o -name '.new' -o -name '*.tmp'; }

# 1. first install
run && [ "$(ls "$W" | tr '\n' ' ')" = 'chat.php common.php index.php regulars.php roster.php style.css ' ] && [ -x "$P" ] && [ -f "$U" ] && grep -q '^NODES="684973"$' "$C" && ok "first install: every file is in place" || bad "first install ($(tail -3 "$T/out"))"
for f in "$here"/../src/web/*; do n=$(basename "$f"); [ "$n" = common.php ] && continue; cmp -s "$f" "$W/$n" || bad "$n is not the same as in src/"; done
cmp -s "$here/../src/net-logger-poll.sh" "$P" && cmp -s "$here/../src/net-logger.service" "$U" && ok "the files are whole" || bad "logger or service file differs"
[ "$(stat -c %a "$W/index.php" "$P" "$U" "$C" | tr '\n' ' ')" = '644 755 644 644 ' ] && [ -z "$(left)" ] && ok "right permissions, no leftovers" || bad "permissions or leftovers ($(left))"

# an old, small version, with settings someone changed by hand
old() { rm -rf "$BK"; for f in index common roster regulars chat; do echo "<?php // net-logger-installer-v1 old $f" > "$W/$f.php"; done; echo old > "$W/style.css"
  printf '# net-logger-installer-v1\n# old\n' | tee "$P" > "$U"; printf '# net-logger-installer-v1\nNODES="684973"\nNETCONTROL="K4JLB"\nLOOKUP="off"\n' > "$C"; }

# 2. update
old; b=$(sum); run && grep -q NL_VERSION "$W/common.php" && grep -q 'NETCONTROL="K4JLB"' "$C" && grep -q '^LOOKUP="off"' "$C" && ok "update: new files, call sign and settings kept" || bad "update ($(tail -3 "$T/out"))"
mkdir "$T/x"; tar -xzf "$BK"/*.tgz -C "$T/x" && grep -q 'old index' "$T/x$W/index.php" && ok "update: the backup holds the old version" || bad "update: backup"

# 2b. it cannot be set to start at boot: it says so plainly
printf '#!/bin/sh\n[ "$1" != enable ]\n' > "$B/systemctl"; run; grep -q 'NOT set to start by itself' "$T/out" && grep -q 'sudo systemctl enable net-logger' "$T/out" && ok "not set to start at boot: it says so" || bad "start at boot ($(tail -4 "$T/out"))"
printf '#!/bin/sh\nexit 0\n' > "$B/systemctl"

# 3. the disk is full: no backup possible, or the new files do not fit
for lim in 0 40; do
  old; b=$(sum)
  ( trap '' XFSZ; ulimit -f $lim; PATH="$B:$PATH" bash "$I" 684973 --yes 2>&1 ) | cat > "$T/out"
  w=$([ $lim = 0 ] && echo "no room for the backup" || echo "no room for the new files")
  [ "$b" = "$(sum)" ] && [ -z "$(left)" ] && ! grep -q 'Logger [0-9.]* is installed' "$T/out" && grep -qE 'old version is still in place' "$T/out" && ! grep -q 'part-way' "$T/out" && ok "$w: the old version stays whole, and it says so" || bad "$w ($(left) $(tail -4 "$T/out"))"
done

# 4. a step fails while the new files take their place: it says how to get the old version back, and that works
old; b=$(sum)
printf '#!/bin/bash\ncase "$*" in *net-logger-poll) exit 1 ;; esac\nexec /bin/mv "$@"\n' > "$B/mv"; chmod +x "$B/mv"; run; rm "$B/mv"
grep -q "sudo tar -xzf $BK/.*tgz -C /" "$T/out" && tar -xzf "$BK"/*.tgz -C / && [ "$b" = "$(sum)" ] && [ -z "$(left)" ] && ok "a step fails: the way back it shows works" || bad "a step fails ($(tail -5 "$T/out"))"

[ $fail = 0 ] && echo "All installer tests passed." || { echo "Some installer tests FAILED."; exit 1; }
