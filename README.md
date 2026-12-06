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
  box and press Add. The time is filled in for you and the line is marked "RF".
  (See *What it cannot see* below.)
- **Check in button:** lots of stations link during a net and drop off a few minutes later
  without checking in. They are logged, but only the ones you tap **Check in** on (when they
  check in on the air) go in the roster's **Checked in** list. RF check-ins you type are
  checked in already.
- **Regulars buttons:** the 12 call signs that checked in on **RF** most often in your earlier
  nets *of the same name* show as buttons under the RF box. Tap one to check them in. (Linked
  stations never need this; they are logged by themselves.)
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
- **Sort by first name** (A to Z) or by the order they came in, with one tap. Stations
  with no name go at the bottom. The choice is remembered.
- Fix a name, add a note ("mobile", "traffic"), or leave a line off the roster with the
  **Edit** button on any line.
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

Nothing is downloaded during a net. The page reads, if they are on your node:

1. The AllStarLink node list (`astdb.txt`) for each node's call sign and location.
2. **StumpyWare** (if installed), for people's names, places and EchoLink call signs.
3. Asterisk's own EchoLink list, saved by the logger the moment an EchoLink station links.

StumpyWare is **not** needed. Without it you still get call signs and locations; names
can be typed with Edit.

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

Fingerprint (sha256) of `install-net-logger.sh` 0.5.0:

```
90e0ade3dac8ce056bb2ac80157840d7451bd93e11edbdbb89548c1786b86e0f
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
4. When a linked station checks in on the air, tap **Check in** on its line.
5. RF check-ins: type the call sign in the **RF check-in** box and press **Add**, or tap their
   button under *Regulars*.
6. Press **End Net**. The roster opens. Press **Print**, or **Save as spreadsheet**.

If the node reboots during a net, the net keeps going when it comes back, and the roster
says which minutes were not logged.

## Change the page password

```
sudo bash /tmp/install-net-logger.sh --password
```

(If `/tmp` was emptied by a reboot, download the installer again first, as above.)

## Update

Run the quick install line again. Your password, call sign and saved nets are kept, and
the old version is saved to `/var/backups/net-logger/` first. See [ROLLBACK.md](ROLLBACK.md)
to go back.

## Remove

**DO NOT RUN NOW** (only when you want to remove the Net Logger):

```
sudo bash /tmp/install-net-logger.sh --uninstall
```

Saved nets are kept in `/var/lib/net-logger/`. To delete them too:

**DO NOT RUN NOW** (deletes every saved roster):

```
sudo bash /tmp/install-net-logger.sh --uninstall --delete-nets
```

## What it adds to your node

| Path | What it is |
| --- | --- |
| `/var/www/html/net-logger/` | the web page |
| `/var/lib/net-logger/` | saved nets and My regulars (kept when you update or remove) |
| `/usr/local/sbin/net-logger-poll` | the background logger |
| `/etc/systemd/system/net-logger.service` | starts the logger at boot |
| `/etc/net-logger.conf` | your node number(s) and call sign |

The background logger runs as the `asterisk` user. When no net is started it does not talk
to Asterisk at all; it only checks once every 5 seconds whether a net was started. During a
net it asks Asterisk which nodes are linked (`rpt nodes`, `rpt lstats`), the same read-only
questions Allmon and Supermon ask.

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
