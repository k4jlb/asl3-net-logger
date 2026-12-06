# Changelog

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
