#!/bin/bash
# A stand-in for curl used by the tests. The last argument is the lookup URL (.../v1/CALL/json/app).
# It answers from $FAKE_DIR/hamdb/CALL.json; no file = no internet (exit 6, like curl).
# Like the real HamDB, the old address without /v1/ only answers with a "moved" page (no names).
# Every call is written to $FAKE_DIR/curl.log so the tests can count them.
url=${!#}
c=${url%/json/*}; c=${c##*/}
echo "$c" >> "$FAKE_DIR/curl.log"
[ -f "$FAKE_DIR/hamdb/$c.json" ] || exit 6
case $url in
  */v1/*) cat "$FAKE_DIR/hamdb/$c.json" ;;
  *) echo '<html><body>301 Moved Permanently</body></html>' ;;
esac
