# ASL3 Net Logger

A web page on your own AllStarLink 3 (ASL3) node for running a net. Built by K4JLB.

In plain words: if you are net control for a ham radio net on AllStar and want the
check-in log kept for you, this is it. It works on an ASL3 node on a Raspberry Pi or
a VPS, and logs AllStar, EchoLink and RF repeater check-ins on one roster.

- Press **Start Net**. Every station that links to your node is logged by itself:
  call sign (click it for QRZ), name, location, time in, time out and minutes on.
- **EchoLink** stations are logged too, with their call sign (the -L / -R ending is
  taken off for the QRZ link) and an "EchoLink" tag.
- **Web transceiver** and phone portal users are logged by the name they connect with.
- **RF check-ins through your repeater:** type the call sign in the big **RF check-in**
  box and press **Add**: they are checked in now. The time is filled in for you and the line
  is marked "RF".
- **Last time's list is ready for you:** when you press Start Net, every call sign typed in at
  your last saved net (whenever it was), plus your *My regulars*, is already on the list,
  **not checked in**: no time, not counted, with a green **Check in** button on each line.
  Tap it when that station comes on the air; no retyping. Anyone you never tap stays off the
  roster (and is on the list again next time).
  When they check out, tap the green **✓ RF** on their line: the time out and minutes are
  filled in and the button shows **Out** (tap **Out** to check them back in).
  (See *What it cannot see* below.)
- **Check in button:** lots of stations link during a net and drop off a few minutes later
  without checking in. They are logged, but only the ones you tap **Check in** on (when they
  check in on the air) go in the roster's **Checked in** list. RF check-ins you type are
  checked in already.
- **Newcomers** (a call sign never seen in an earlier net and not on *My regulars*) get a
  blue **New** tag and a blue bar, on screen and on paper, so you can welcome them.
- **My regulars**: a page where you paste your regulars, one call sign per line with a first
  name if you want (`KD4KOY Jerry`). They are never New and pop up as you type, from the first net.
- **RF check-ins** have a light blue line, so they stand out from linked stations.
- **Fill-in while typing:** start typing a call sign and calls from earlier nets pop up, and
  their name and place are filled in.
- **One line per call sign:** a station on two nodes (or on a node and on RF) shows once.
  Switch it off on the net page, or on the roster with *Show every node on its own line*.
- **Just in**: anyone who links in after the net started flashes and gets a yellow line and
  a **Just in** tag for 2 minutes (or until you tap Check in), with a short beep you can turn
  off. Blue **New** means first time ever; yellow **Just in** means they just arrived.
- **Sorted by first name** (A to Z) to start with. One tap on **Sort by time in** shows them
  in the order they came in, and one tap on **Sort by first name** goes back. Stations with no
  name yet go at the bottom, by call sign, and move into place when their name comes in. The
  choice is remembered.
- **Names and towns looked up for you:** every call sign that links (or that you type in) is
  looked up online **once** for its name and town, and kept. A name your node already has
  (StumpyWare, My regulars) is kept, and the town is filled in from the lookup. See *Where the names come from*. It is always on (no switch on the page).
- **Search call sign** (new in 0.6.1): a box just above the list. Type part of a call sign
  (`4JL`, `kd4`, any case) and the list shows only the stations that match, right away, with
  no page load. Then tap **Check in** on that line. The search stays put through the
  10-second refresh; tapping Check in, or **Clear**, empties it and the whole list is back.
- Fix a name or add a note ("mobile", "traffic") with the **Edit** button on any line. Typed a
  call sign wrong? **Edit**, then the red **Delete this check-in** button (it asks first).
- **Delete a past net** (a practice net, say) with the red **Delete** button beside it in
  the *Past nets* list. It asks first, and it cannot be undone.
- Press **End Net**, and the roster opens, ready to **print** or **save as a spreadsheet** (CSV).
  It has two lists: **Checked in**, then **Also linked, did not check in**. Quick visits
  (under 5 minutes, which you can change to 0, 2, 10, 15 or 30) are left off the second list.
  The spreadsheet always has everyone, with a "Checked in" column. You can still tap
  **Check in** on the roster page after the net.
- Past nets are kept on the node, so you can open or print an old roster any time. Search them
  by net name, call sign or date.
- Works on a phone. The list updates by itself every 10 seconds.

It installs with **one pasted line** and removes with one line. It only adds its own
files. It never edits `rpt.conf`, StumpyWare, AllScan, Allmon or Apache's settings.

## What it cannot see

- **RF stations.** Someone talking on your repeater over the air is not a node, so
  Asterisk has no way to know who they are. Net control types their call sign in the
  RF check-in box. This is the only part that is typed by hand.
- **People behind a hub.** It logs **nodes**. If five people listen through one hub,
  that hub is one line. Add the others with the RF check-in box or the details form.
- A node that has no entry in any node list on your node shows its number with a "?"
  for the call sign. Tap **Edit** to type it in.

## Where the names come from

The page reads, if they are on your node:

1. The AllStarLink node list (`astdb.txt`) for each node's call sign and location.
2. **StumpyWare** (if installed), for people's names, places and EchoLink call signs.
3. Asterisk's own EchoLink list, saved by the logger the moment an EchoLink station links.
4. **My regulars**, with the names you typed there.
5. **The online lookup** (new in 0.6.0), for a call sign none of the above has a name for.

Which name wins: what you typed with **Edit** always wins, then **My regulars**, then
StumpyWare, then the online lookup.

### The online lookup

- When a call sign it has not asked about before shows up during a net, the background logger asks
  [HamDB.org](https://hamdb.org/) (free, no account, no key) for the name and town. It covers
  the US, Canada and Australia, plus a few more countries.
- It asks **one time per call sign, ever**. The answer (or "not found") is kept on your node in
  `/var/lib/net-logger/lookup/names.txt`, so the next net shows the name right away with no
  internet at all.
- It is small: one short question (about 1 KB) at a time, at most 10 a minute, each given up after
  6 seconds. With no internet it waits 10 minutes and tries again (3 tries per call sign).
- It runs beside the logger, never when the page loads, so the page and the logging are never slowed.
- The name shows up on the list about 10 to 20 seconds after the station links.
- It is always on. There is no switch on the net page. If you ever really need it off,
  add this line to the settings file `/etc/net-logger.conf` (an update keeps it). The names
  already looked up stay.

```
LOOKUP="off"
```
- Nothing about you or your node is sent, only the call sign being looked up.

### Call signs you type in (RF and "more details") are looked up at once

Pressing **Add** never waits: the line is saved and the page is back at once, with the cursor in
the RF box for the next call sign. A name and town your node already knows show right away.
Anything missing is looked up by the page in the background and appears on the line by itself,
usually within a second or two, while you keep typing. If no site answers, the background logger
tries again a little later. A call sign nobody knows (often a typo) stays blank: fix it with **Edit** and
the new call sign is looked up.

### Use your QRZ.com login (optional)

Without anything set up, names come from HamDB.org (free). If you have a QRZ.com account you can
have the page ask QRZ first. HamDB still fills in when QRZ has no name or cannot be reached.
QRZ gives full names and towns only with a QRZ **XML Logbook Data** subscription; with a free
QRZ account it sends only part of the details.

Run these on the node. First get the installer:

```
cd /tmp && curl -fLO https://raw.githubusercontent.com/k4jlb/asl3-net-logger/main/install-net-logger.sh
```

Then set up the QRZ login. It asks for your QRZ user name and password (the password is not
shown while you type), checks them with QRZ, and saves them in `/etc/net-logger-qrz.conf`,
which only root and the web page can read:

```
sudo bash /tmp/install-net-logger.sh --qrz
```

**DO NOT RUN NOW** (only if you want to stop using QRZ and forget the login):

```
sudo bash /tmp/install-net-logger.sh --qrz-off
```

**Net Logger works on its own.** StumpyWare Connect Lookup and Allmon3 are **not** needed: RF
check-ins, names and towns come from its own online lookup, and if the node has no AllStarLink
node list it keeps its own copy (downloaded at most once a day), so linked nodes still get call
signs. If Connect Lookup *is* installed, its names and towns are used first (a bonus, never
waited on).

## Before you install

- An AllStarLink 3 node with Asterisk running.
- Apache and PHP. Most ASL3 nodes already have them (Allmon3, StumpyWare and AllScan
  use them). If they are missing, the installer tells you and can add them.

## Quick install (one line)

Log in to your node with SSH, then paste this line and press Enter:

```
read -rp "Node number: " N; cd /tmp && curl -fLO https://raw.githubusercontent.com/k4jlb/asl3-net-logger/main/install-net-logger.sh && sha256sum install-net-logger.sh && sudo bash install-net-logger.sh $N --check && read -rp "Install on node $N? [y/N] " a && [[ $a =~ ^[Yy]$ ]] && sudo bash install-net-logger.sh $N
```

What it does, in order:

1. Asks for **your own node number**.
2. Downloads the installer into `/tmp` and prints its fingerprint. Compare it with the
   fingerprint below.
3. Runs the look-only check, which changes nothing and lists every file it would add.
4. Asks *Install on node ...?* Type **y** to go on.
5. The installer asks once more, then asks for **your call sign** (shown as net control;
   press Enter to skip) and a **password for the page** (typed twice, not shown).

Fingerprint (sha256) of `install-net-logger.sh` 0.8.2:

```
34c49c0ecc16b665d8b1f17b98c7e3d5c2b111872891bccd8e8a84bc3fd42f23
```

When it is done it prints the address of the page, for example
`http://192.168.1.50/net-logger/`. If you use Tailscale HTTPS on your node, it is also at
your secure address with `/net-logger/` on the end.

## Install by hand (step by step)

Download the installer:

```
cd /tmp
```

```
curl -fLO https://raw.githubusercontent.com/k4jlb/asl3-net-logger/main/install-net-logger.sh
```

Check the fingerprint (compare with the one above):

```
sha256sum install-net-logger.sh
```

Look only (changes nothing). Put your own node number in place of 684973:

```
sudo bash install-net-logger.sh 684973 --check
```

Install:

```
sudo bash install-net-logger.sh 684973
```

More than one node on the same server? Put them all on the line, with a space between.
The Start Net screen then lets you pick the node.

## Running a net

1. Open the page and log in.
2. Type the net name and press **Start Net**. Anyone already linked counts as checked in.
3. As stations link, they show up within a few seconds. Green bar = linked now.
4. When a linked station checks in on the air, tap **Check in** on its line. Long list? Type
   part of the call sign in **Search call sign** (just above the list), then tap **Check in**.
5. RF check-ins: last time's call signs are already on the list (not checked in). Tap
   **Check in** on a line when that station comes on the air. For someone new, type the call
   sign in the **RF check-in** box and press **Add** (that checks them in).
   When an RF station checks out, tap **✓ RF** on its line (it turns to **Out**).
6. Press **End Net**. The roster opens. Press **Print**, or **Save as spreadsheet**.

### A helper in another town (two screens on one net)

A helper can open the same page from another town (for example over your Tailscale), log in
with the same password, and add or check in call signs while you run the net.

- When the **other** person adds or checks in a call sign, that line **flashes** with a blue
  outline for about 2 seconds on your screen, and a short note at the top says, for example,
  **Added by another controller: K7XYZ**. It works both ways. The person who typed it sees
  nothing special. It shows up with the list's own refresh (within 10 seconds).
- **One line per call sign.** If a call sign is already on the list (waiting, checked in or
  checked out), typing it again never makes a second line: a waiting or checked-out line is
  checked in, and an already checked-in one stays as it is (the page says so). Call signs are
  matched in any case, and `/M`, `/P` and EchoLink `-L`/`-R` are left off. Names never count:
  two people with the same name stay two lines. Two people pressing **Add** at the same moment
  still get one line.
- **Sync notices: On / Turn off** (under the list) stops the flash and the note on every
  screen. The list itself still updates. It is on unless turned off.

If the node reboots during a net, the net keeps going when it comes back, and the roster
says which minutes were not logged.

## Change the page password

```
sudo bash /tmp/install-net-logger.sh --password
```

(If `/tmp` was emptied by a reboot, download the installer again first, as above.)

## Update

**How you know there is one:** when a newer version is on GitHub, the version number at the
top left of the Net Logger page turns red and gently fades in and out, for example
**0.6.4 · 0.6.5 available**. Tap it to come to this section. The node reads the newest
version number from GitHub once a day (one short line, nothing about your node is sent,
nothing is downloaded or installed by itself). To turn that daily check off, add the line
`UPDATE_CHECK="off"` to `/etc/net-logger.conf`.

Run the quick install line again. Your password, call sign and saved nets are kept, and
the old version is saved to `/var/backups/net-logger/` first. See [ROLLBACK.md](ROLLBACK.md)
to go back.

**Go back to 0.8.1** (the page layout before 0.8.2), if you tried 0.8.2 and do not want it.
Your saved nets, password and settings are kept. Paste this on the node:

**DO NOT RUN NOW** (only to undo 0.8.2):

```
read -rp "Node number: " N; cd /tmp && curl -fL -o install-net-logger.sh https://raw.githubusercontent.com/k4jlb/asl3-net-logger/cf21baa/install-net-logger.sh && sha256sum install-net-logger.sh && sudo bash install-net-logger.sh $N
```

It should print `122c54f0fb0855455955e3aa40d97dbcea7f79cb214d84610c2678cda4ae306d`
(the 0.8.1 fingerprint).

**Go back to 0.8.0** (before the Start page button), if you tried 0.8.1 and do not want it.
Your saved nets, password and settings are kept. Paste this on the node:

**DO NOT RUN NOW** (only to undo 0.8.1):

```
read -rp "Node number: " N; cd /tmp && curl -fL -o install-net-logger.sh https://raw.githubusercontent.com/k4jlb/asl3-net-logger/397e119/install-net-logger.sh && sha256sum install-net-logger.sh && sudo bash install-net-logger.sh $N
```

It should print `48beaa75689c0e188f040e944fed96511236d82d04e0ab88e49419e6f1e81feb`
(the 0.8.0 fingerprint).

**Go back to 0.7.0** (before the helper flash), if you tried 0.8.0 and do not want it. Your
saved nets, password and settings are kept. Paste this on the node:

**DO NOT RUN NOW** (only to undo 0.8.0):

```
read -rp "Node number: " N; cd /tmp && curl -fL -o install-net-logger.sh https://raw.githubusercontent.com/k4jlb/asl3-net-logger/6c6a5a8/install-net-logger.sh && sha256sum install-net-logger.sh && sudo bash install-net-logger.sh $N
```

It should print `5a066534e344dc69b24e4d9886b455aaea63e06a7ea3020bec4224857a53b9be`
(the 0.7.0 fingerprint). Or just turn the flash off with the **Sync notices** switch.

## Remove

**DO NOT RUN NOW** (only when you want to remove the Net Logger):

```
sudo bash /tmp/install-net-logger.sh --uninstall
```

This also removes the names it looked up online. Saved nets are kept in
`/var/lib/net-logger/`. To delete them too:

**DO NOT RUN NOW** (deletes every saved roster):

```
sudo bash /tmp/install-net-logger.sh --uninstall --delete-nets
```

## What it adds to your node

| Path | What it is |
| --- | --- |
| `/var/www/html/net-logger/` | the web page |
| `/var/lib/net-logger/` | saved nets and My regulars (kept when you update or remove) |
| `/var/lib/net-logger/lookup/` | names looked up online (kept when you update, removed when you remove) |
| `/usr/local/sbin/net-logger-poll` | the background logger |
| `/etc/systemd/system/net-logger.service` | starts the logger at boot |
| `/etc/net-logger.conf` | your node number(s) and call sign |

The background logger runs as the `asterisk` user. When no net is started it does not talk
to Asterisk at all; it only checks once every 5 seconds whether a net was started. During a
net it asks Asterisk which nodes are linked (`rpt nodes`, `rpt lstats`), the same read-only
questions Allmon and Supermon ask. It also needs `curl` for the online name lookup (the
installer adds it if it is missing). Once a day it also reads the newest version number from GitHub (one short line) for
the red "newer version" notice on the page.

## Security

- The page needs its password for everything, including old rosters.
- Anyone who can open the page and has the password can start and end nets. It cannot
  connect, disconnect or change anything on your node.
- On a node with a public IP address, keep port 80 closed to the internet and open the
  page over Tailscale or your home network.

## License

GPL v3. See [LICENSE](LICENSE).

## More ham radio tools by K4JLB

- [StumpyWare (Connect Lookup)](https://github.com/k4jlb/stumpyware): a live web page that shows who is connected to your AllStarLink node, now and in the last 24 hours.
- [ASL3 44Net + Tailscale](https://github.com/k4jlb/asl3-44net-tailscale): makes 44Net Connect (WireGuard) and Tailscale work together on an ASL3 node. Script by BUBBA KD4HZN.
