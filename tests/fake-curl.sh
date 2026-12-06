#!/bin/bash
# A stand-in for curl used by the tests. The last argument is the lookup URL (.../CALL/json/app).
# It answers from $FAKE_DIR/hamdb/CALL.json; no file = no internet (exit 6, like curl).
# Every call is written to $FAKE_DIR/curl.log so the tests can count them.
url=${!#}
c=${url%/json/*}; c=${c##*/}
echo "$c" >> "$FAKE_DIR/curl.log"
[ -f "$FAKE_DIR/hamdb/$c.json" ] || exit 6
cat "$FAKE_DIR/hamdb/$c.json"
