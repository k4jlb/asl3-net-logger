# Changelog

## 0.5.0 (2026-12-06)

- **My regulars** page (link at the top of the net page): type or paste your regulars, one call
  sign per line, a first name after it if wanted ("KD4KOY Jerry"). They are never tagged New,
  they pop up while typing, and they can show as RF tap buttons, from the very first net.
  Saved in `/var/lib/net-logger/nets/regulars.txt` (kept on update and uninstall).
- **New** now means: not on any earlier net **and** not on My regulars. A New line has the blue
  tag and a blue bar at the left.
- **RF check-ins** now have a light blue line (on screen and on paper), so they are easy to tell
  apart from linked stations. This blue does not mean New.

## 0.4.0 (2026-12-06)

- **Sort by first name**: a switch on the net page, under "One line per call sign":
  *Sort: order they came in* or *by first name (A to Z)*. Stations sign in by first name, so
  net control can look near the top for Arnold and the middle for Jerry. The first word of
  the Name is used; stations with no name go at the bottom, by call sign. In, Out and Min
  stay the same. The choice is remembered for the next nets, and the roster page uses it
  too (with its own link to switch).
- **Just in**: a station that links in after the net started (AllStar, EchoLink or web) gets
  a light yellow line and a yellow **Just in** tag for 2 minutes, or until you tap Check in.
  The line flashes and the page beeps once (the sound can be turned off; the choice is kept on
  that phone or computer). Works with either sort. Blue **New** still means first time ever.

## 0.3.0 (2026-12-06)

- **Newcomers** show in light blue with a blue **New** tag, on the net page and on the printed
  roster, with a count at the top ("2 new"), so net control can welcome them. New means the
  call sign is in none of the earlier nets on this node. The spreadsheet has a "New" column.
- **Regulars** buttons: only the top 12 are shown, counted from earlier nets with the **same
  net name** (so one net's regulars do not mix with another's). A net name used for the first
  time uses all nets. Everyone else is found by typing in the RF box.
- **Past nets** list: a search box (net name, call sign, a name, or a date like "Dec 6"),
  the number of stations beside each net, and the newest 40 shown.

## 0.2.0 (2026-12-06)

- **Check in** button on each linked station. The roster now has two lists: "Checked in" and
  "Also linked, did not check in". Quick visits under 5 minutes are left off the second list
  (choose 0, 2, 5, 10, 15 or 30 on the roster page). The spreadsheet keeps everyone, with a
  "Checked in" column. Check in can also be tapped on the roster after the net.
- **Regulars** buttons: RF check-ins from earlier nets, one tap to check them in again.
- **Fill-in while typing** call signs, from earlier nets; name and place filled in for you.
- **One line per call sign** (on by default): a station on two nodes, or on a node and RF,
  shows once. Can be switched off on the net page or the roster.
- Each finished net now keeps a short list of who it logged, for the regulars and fill-in.
  Nets from 0.1 get theirs the first time they are needed.
- Fixed: number-like node keys are handled as text everywhere (no PHP 8.1+ notices).

## 0.1.1 (2026-12-06)

- The installer's last self-check now follows a redirect from http to https and also tries https, so nodes
  that only serve https no longer show a false "could not open" warning. Nothing else changed:
  the page, the logger and saved nets are the same as 0.1.0.

## 0.1.0 (2026-12-06)

First version.

- Start Net / End Net page, live check-in list that updates every 10 seconds.
- Logs AllStar nodes, EchoLink stations (call sign saved when they link) and web
  transceiver users automatically, including listen-only (monitor) links.
- RF check-in box for stations on the repeater, marked "RF".
- Edit any line: call sign, name, location, note, or leave it off the roster.
- Printable roster and spreadsheet (CSV) download; past nets kept.
- Survives a reboot during a net; the roster shows the minutes that were not logged.
- Reads names from astdb.txt and, when installed, StumpyWare. Never changes their files.
- One-line install, `--check`, `--password`, `--uninstall`; backup before every update.
