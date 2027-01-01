# Maintainer notes

## Where the code lives

- `src/` holds the real files: the background logger, the systemd unit, the web pages and
  `install-template.sh`.
- `install-net-logger.sh` is **built** from them. Never edit it by hand. After any change in
  `src/`, run:

```
bash tools/build-installer.sh
```

## Tests

```
bash tests/test-poll.sh
```

```
bash tests/test-lookup.sh
```

```
bash tests/test-trivia.sh
```

```
bash tests/test-sync.sh
```

```
bash tests/test-checkout.sh
```

```
bash tests/test-net-name.sh
```

The helper flash runs in the browser. This one opens two real browsers (needs php and
Playwright, about a minute):

```
node tests/test-sync-browser.js
```

The start page (0.8.1): End Net, the Start page button, and coming back to the roster after
15 minutes away. Also needs php and Playwright (a few seconds):

```
node tests/test-start-page-browser.js
```

One-line rows, the phone's sideways list and the jump after RF Add (0.8.3). Needs php and
Playwright (a few seconds):

```
node tests/test-one-line-browser.js
```

The "just connected" notice under End Net (0.8.18). Needs php and Playwright (about half a
minute, it waits for the page's own refresh):

```
node tests/test-joined-browser.js
```

The 0.8.24 fixes (the browser one needs php and Playwright, about 45 seconds):

```
bash tests/test-0824.sh
```

The 0.8.32 fixes (My regulars, the finished roster, the lock, and remove):

```
bash tests/test-0832.sh
```

The installer on a pretend node in a temp folder: first install, update, full disk, a step that fails:

```
bash tests/test-installer.sh
```

```
node tests/test-0824-browser.js
```

Changes show on another screen within about 2 seconds, and a check-out has no note (0.8.25).
Needs php and Playwright (about 20 seconds):

```
node tests/test-0825-browser.js
```

Background taps, the waiting request, permanent line numbers and going back to 0.8.26 (0.8.27). The
browser one runs its parts side by side (about 45 seconds):

```
bash tests/test-0827.sh
```

```
node tests/test-0827-browser.js
```

The Chat box and the count of screens (0.8.28), two real browsers, about 30 seconds:

```
node tests/test-chat-browser.js
```

The chat is `src/web/chat.php`, kept in `nets/ID.chat` with its own lock, never in the net's file. Its
news rides on `?part=sync` (`c` newest message, `s` screens shown, `pid` this open page). Each open
page touches `nets/screens/<pid>`; one not heard from for 16 seconds is off.

How it works: `?part=sync` in `index.php` holds each page's request up to 5 seconds (one Apache worker
per open page) and never holds a lock. Every tap is a POST with `ajax=1`, its own id `op`, the net's id
`net` and its `age`; answers are kept in the net's file under `ops` for 10 minutes, saved together with
the change. In memory the keys of `walkins` are permanent line numbers (`wn` = the next one); in the file the lines stand
one after the other with that number in `n`, so 0.8.26 can still work on the file. `nl_load_net` and
`nl_save_net` turn one into the other: always go through them.

`test-lookup.sh` tests the instant lookup of the web page (Add / Edit) against fake HamDB and
QRZ sites (`tests/fake-sites.py`) on 127.0.0.1. Never put a real QRZ login in the repo.

It runs the background logger against a fake Asterisk (`tests/fake-asterisk.sh`) and a fake
curl for the name lookup (`tests/fake-curl.sh`) in a temp folder, checks the PHP pages for
errors, and changes nothing on the machine. It never goes online.

## Release steps

1. Change the number in `VERSION`.
2. Run `bash tools/build-installer.sh` and copy the sha256 it prints.
3. Put that sha256 in `README.md` (Fingerprint box).
4. Add a `CHANGELOG.md` entry.
5. Commit all of it together.

## Rules this project keeps

- Never edit `rpt.conf` or another program's files. StumpyWare already uses the
  `connpgm`/`discpgm` lines, and its installer refuses to run if someone else does.
- The web pages write only in `/var/lib/net-logger/nets`; the logger writes only in
  `/var/lib/net-logger/live` and `/var/lib/net-logger/lookup` (names looked up online). Each can only read the other's folder.
- Every file the installer writes has the line `net-logger-installer-v1`, so it never
  overwrites a file it did not make.
- Commands in docs go in their own code box, one per box. Undo or later-only boxes get a
  bold **DO NOT RUN NOW** line above them.

0.8.29: `data-j` on a line holds its links that are on and came after the net started, each with its time
(`K4JLB-W@1767202726`); the page tells by that who just came on. `act` in a roster row = the ways they are on
right now, `gone` = every link gone. The poller reads StumpyWare's `/run/connect-lookup/links.txt` (never
writes it) as a hint to look at once; without it the half-second look counts. Tests: test-joined-browser.js.
