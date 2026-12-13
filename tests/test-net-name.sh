#!/bin/bash
# Tests the net name box (0.8.9): it keeps the last net name typed (e.g. 2 CENT NET) for the next net,
# on any browser, until someone types a new one. Runs the real pages from a temp copy, never goes online.
#   bash tests/test-net-name.sh
set -u
here=$(cd "$(dirname "$0")" && pwd)
T=$(mktemp -d); trap 'rm -rf "$T"' EXIT
fail=0
ok()  { echo "ok   $1"; }
bad() { echo "FAIL $1"; fail=1; }
mkdir -p "$T/web" "$T/base/nets" "$T/base/live" "$T/base/lookup" "$T/sess"
cp "$here"/../src/web/*.php "$T/web/"
sed -i "s|^const NL_BASE  = '/var/lib/net-logger';|const NL_BASE  = '$T/base';|; s|@VERSION@|9.9.9|; s|^const NL_CONF  = '/etc/net-logger.conf';|const NL_CONF  = '$T/net-logger.conf';|" "$T/web/common.php"
echo 'NODES="684973"' > "$T/net-logger.conf"
grep -q "NL_BASE  = '$T/base'" "$T/web/common.php" || { echo "FAIL could not point the test copy at the temp folder"; exit 1; }
page() {
  local f=$1; shift
  php -d session.save_path="$T/sess" -r '
    session_name("netlogger"); session_id("aaaaaaaa11"); session_start(); $_SESSION["ok"] = 1; $_SESSION["csrf"] = "tok";
    $f = $argv[1]; $p = array_slice($argv, 2);
    $_SERVER["REQUEST_METHOD"] = $p ? "POST" : "GET"; $_SERVER["REQUEST_URI"] = "/";
    foreach ($p as $kv) { $e = explode("=", $kv, 2); $_POST[$e[0]] = $e[1] ?? ""; }
    if ($p) $_POST["csrf"] = "tok";
    include $f;' "$T/web/$f" "$@" 2>&1
}
box() { page index.php | grep -o '<input name="name" maxlength="60" placeholder="Tuesday Night Net"[^>]*>'; }

[[ $(box) == *'value=""'* ]] && ok "first time: the box is empty" || bad "first time: the box is empty ($(box))"
page index.php do=start name="2 CENT NET" node=684973 >/dev/null
[ -s "$T/base/nets/active" ] && ok "net started" || bad "net started"
page index.php do=end >/dev/null; sleep 1
[[ $(box) == *'value="2 CENT NET"'* ]] && ok "next net: the box says 2 CENT NET" || bad "next net: the box says 2 CENT NET ($(box))"
page index.php do=start name="Tuesday Swap Net" node=684973 >/dev/null
page index.php do=end >/dev/null; sleep 1
[[ $(box) == *'value="Tuesday Swap Net"'* ]] && ok "a new name typed replaces it" || bad "a new name typed replaces it ($(box))"
# a node updated from 0.8.8: no saved name yet, so the newest saved net's name is used
rm -f "$T/base/nets/settings.json"
[[ $(box) == *'value="Tuesday Swap Net"'* ]] && ok "after the update: last net's name is used" || bad "after the update: last net's name ($(box))"

[ $fail = 0 ] && echo "All net name tests passed." || { echo "Some net name tests FAILED."; exit 1; }
