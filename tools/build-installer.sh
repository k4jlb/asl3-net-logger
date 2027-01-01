#!/bin/bash
# Builds install-net-logger.sh from src/install-template.sh and the files in src/.
# Run from the top of the repo after changing anything in src/:  bash tools/build-installer.sh
set -euo pipefail
cd "$(dirname "$0")/.."
V=$(tr -d ' \r\n' < VERSION)
out=install-net-logger.sh
python3 -I - "$V" "$out" <<'PY'
import re, sys
v, out = sys.argv[1], sys.argv[2]
t = open('src/install-template.sh').read()
def emb(m):
    s = open(m.group(1)).read()
    if not s.endswith('\n'): s += '\n'
    return s.rstrip('\n')
t = re.sub(r'^@@FILE:([^@]+)@@$', emb, t, flags=re.M)
t = t.replace('@VERSION@', v)
open(out + '.tmp', 'w').write(t)
PY
chmod 755 "$out.tmp"
bash -n "$out.tmp"
mv -f "$out.tmp" "$out"   # only a whole, good file takes the old one's place
echo "Built $out (version $V)"
sha256sum "$out"
