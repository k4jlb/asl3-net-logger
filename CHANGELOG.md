# Changelog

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
