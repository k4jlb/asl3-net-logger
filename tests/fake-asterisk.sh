#!/bin/bash
# A stand-in for "asterisk -rx" used by the tests. It answers from files in $FAKE_DIR:
#   nodes.txt   = the answer to "rpt nodes N"   (missing file = Asterisk did not answer)
#   lstats.txt  = the answer to "rpt lstats N"
#   xnode.txt   = the answer to "rpt xnode N"   (0.8.22: who is talking)
#   echolink.txt = the answer to "echolink dbdump"
[ "$1" = -rx ] || exit 1
case "$2" in
  "rpt nodes "*)   [ -f "$FAKE_DIR/nodes.txt" ] && cat "$FAKE_DIR/nodes.txt" || exit 1 ;;
  "rpt lstats "*)  cat "$FAKE_DIR/lstats.txt" 2>/dev/null ;;
  "rpt xnode "*)   [ -f "$FAKE_DIR/xnode.txt" ] && cat "$FAKE_DIR/xnode.txt" || exit 1 ;;
  "echolink dbdump") cat "$FAKE_DIR/echolink.txt" 2>/dev/null ;;
  "core show version") echo "Asterisk 22 (fake)" ;;
  "rpt localnodes") printf 'Node\n----\n684973\n' ;;
  *) exit 1 ;;
esac
