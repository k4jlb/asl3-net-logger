#!/bin/bash
# A stand-in for curl used by the tests. The last argument is the lookup URL (.../v1/CALL/json/app).
# It answers from $FAKE_DIR/hamdb/CALL.json; no file = no internet (exit 6, like curl).
# Like the real HamDB, the old address without /v1/ only answers with a "moved" page (no names).
# Every call is written to $FAKE_DIR/curl.log so the tests can count them.
url=${!#}
# the AllStarLink node list download (-o FILE): answered from $FAKE_DIR/allmondb.txt
if [[ $url == *allmondb* ]]; then
  echo "ALLMONDB" >> "$FAKE_DIR/curl.log"
  out=""; prev=""; for a in "$@"; do [ "$prev" = "-o" ] && out=$a; prev=$a; done
  [ -f "$FAKE_DIR/allmondb.txt" ] && [ -n "$out" ] || exit 6
  cat "$FAKE_DIR/allmondb.txt" > "$out"; exit 0
fi
# the daily version check: answered from $FAKE_DIR/VERSION
if [[ $url == */VERSION ]]; then
  echo "VERSION" >> "$FAKE_DIR/curl.log"
  [ -f "$FAKE_DIR/VERSION" ] || exit 6
  cat "$FAKE_DIR/VERSION"; exit 0
fi
c=${url%/json/*}; c=${c##*/}
echo "$c" >> "$FAKE_DIR/curl.log"
[ -f "$FAKE_DIR/hamdb/$c.json" ] || exit 6
case $url in
  */v1/*) cat "$FAKE_DIR/hamdb/$c.json" ;;
  *) echo '<html><body>301 Moved Permanently</body></html>' ;;
esac
