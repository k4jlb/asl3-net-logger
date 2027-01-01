# Changelog

## 0.8.32 (2027-01-01)

Every place that saves, locks or deletes a file was checked. Nothing new on the page; the faults were in earlier versions too.

- **My regulars no longer loses stations.** When the page was open from before End Net (or before a change on the
  other screen) and then saved, the stations added meanwhile were lost. Now only what you changed on the page is saved.
- **Finished roster:** two people marking stations at the same moment both count, and a net deleted on one screen
  does not come back when the other screen marks a station on it.
- **Full disk or a file that cannot be locked:** nothing is changed, the old file stays whole, and the page says so. That
  goes for nets, My regulars, the settings, Start Net and End Net.
- **The background logger** writes down who came or left later when the disk was full, instead of never, and never
  throws away a net's log because the nets could not be seen.
- **VP9/K4JLB is K4JLB everywhere:** one line, trivia, My regulars and name lookup. Long special calls (VI2025AB) too.
- **Roster:** checking a station in again clears its old check-out time.
- **Edit:** My regulars is only changed once the net itself is saved.
- **Names:** two stations added within one second both get their name looked up by the logger.
- **Updating** first makes sure the backup is good and every new file is whole, and only then replaces the old ones. If a
  step fails, it says how to go back. It also says so when the logger could not be set to start at boot.
- **Remove** stops before changing anything when the service file is another program's with the same name.

## 0.8.31 (2027-01-01)

- **Only a whole call sign can be checked in.** Typing *JLB* and pressing Add put a line on the list. Now it is not
  added: the box shakes and turns red, a note says why, and what was typed stays there to fix. Only the form of
  the call sign is checked, not whether it was ever issued, so it works without internet. Calls from other countries
  and endings like /M are fine. Lines already on the list stay as they are.

## 0.8.30 (2026-12-31)

- **No second line for a call sign typed with a zero or a space.** A station on the web phone as KO4YOB and
  typed for RF as K04YOB (a zero instead of the letter O) or KO4 YOB stood on the list twice. Those are now
  put right when typed, and in nets and My regulars saved before. Their trivia points go together.
- **Chat:** what the other end writes is purple, all of it, and the print is bigger and darker.
- **Chat flash:** when the other end writes, the box flashes softly for 6 seconds and then keeps a purple frame
  until you tap it or type in it (a minute at most).
- **Chat Clear button** beside *2 screens on*: empties the chat on that screen only.
- **The page stays put when net control keys up.** The line still turns green, but the page does not go to it.
  Net control is the call sign typed at Start Net (if left empty, the node's own). Others still get the jump.

## 0.8.29 (2026-12-31)

- **The yellow "just connected" notice comes up every time.** Before, someone who left and came on again got
  no notice while the same call sign had another connection on (your own nodes and the phone app), and
  their line stayed yellow. A notice that comes while the page is behind another window waits until you look.
- **The yellow on a line fades after 5 seconds**, with its *Just in* tag (it stayed until Check in), so the
  yellow is always the newest.
- **Faster:** the logger looks twice a second who linked in (it was once). On a node with StumpyWare it
  also watches the small file StumpyWare writes the moment the links change. StumpyWare is only read.
- **Your own trivia taps say so at the top too,** at once, in the same words the other screen gets.
- **One box for one thing.** Tapping a blue trivia button again and again shows one box, with the seconds
  that are really left, not two or three. The extra taps are not sent, so the score never flickers.
- **Notices never cover each other,** and the list no longer moves down when one shows. Two or
  three at once stand side by side over the net's name, so Trivia leaders and Chat stay free. On a phone they are at the top of the screen.
- **A red "Left"** on the button when every connection of a station is gone, checked in, checked out or
  neither. They stay on the list, move to the bottom, and stay counted. When they come on again they are a
  new arrival: notice, beep and yellow line, and their button is what it was before.
- **The Node column shows how they are on right now:** *web* goes away when the phone app does. The roster
  still lists every way they came in.

## 0.8.28 (2026-12-31)

- **A Chat box between the screens.** Type a short message and it shows on the other screen almost at
  once. On a computer it is the purple box beside Trivia leaders and stays on the screen; on a phone
  it is between RF check-in and Search. A message that comes in while the box is off the screen pops
  up at the top for 8 seconds; tap it to go to the chat.
- **"2 screens on"** in the Chat box says how many screens have the net open right now.
- The first time, the box asks for your name, once on each phone or computer. Tap your name to
  change it.
- A message typed while the connection is down is sent by itself when it comes back, and is never
  there twice, even when the node's answer got lost. After a minute it says *not sent, tap to try again*.
- The chat is erased at End Net. It is never in the roster or the saved net.
- On a tablet or in a narrow window the four boxes at the top are two and two.

## 0.8.27 (2026-12-31)

Made for two people on one net over the internet: faster both ways, and no lost taps.

- **Changes show on the other screen almost at once.** Each page now keeps one request waiting at
  the node. The moment anything changes, the answer goes out with the new list in it.
- **Stations that link in show up in a second or two** (up to about 15 seconds before), with
  their notice and beep.
- **Your own tap shows at once.** Check in, Out, Add, trivia and Edit are sent in the background.
  The page no longer reloads, so a second quick tap, or the next call sign you are already
  typing, is not lost, and notes stay up.
- **A bad connection loses nothing.** Taps wait in line, in order, and are sent by themselves when
  the node answers again. A tap that is sent twice counts once. After 2 minutes without an answer
  a tap is dropped, and the page says which one.
- **A tap can not land on the wrong station.** Every typed-in line has its own number for the whole
  net, and the node checks the call sign too. A tap for a net that has ended is never put in the
  next one.
- **The list is not redrawn while your finger is on it**, so that tap still counts.
- **A wrong password no longer holds up everyone else's taps** for 2 seconds.
- The red "Not updating" note comes after about 15 seconds (it was 25).
- **No accidental check-outs.** A nervous double tap on Check in counts as one tap. And when both of
  you tap Check in for the same station, the second tap does not check it out: a button that the
  other screen just turned does not listen for 1.5 seconds, and the page says so.

## 0.8.26 (2026-12-27)

- **End Net is on the thin settings line at the very top**, at the far right end, red and as small
  as the other buttons there. It still asks *End the net now?* first. When you scroll down the
  list it goes off the screen with that line.
- **More room for the notes.** The check-in, trivia and "just connected" notes now use the whole
  right side of the net box.
- **Check-in notes are green**, the same green as the **Check in** button (they were orange).
  Trivia notes stay blue.

## 0.8.25 (2026-12-27)

- **Changes show on the other screens within about a second.** A check in, check out, trivia
  point, new call sign or edit made on one computer or phone used to wait for the other
  screen's 10-second refresh. The page already asks the node once a second who is talking; that
  answer now also says when the list has changed, so the new list is fetched right away.
- **No blue note at the top for a check-out.** The line still turns to **Out** (with the short
  blue outline) on the other screens. The notes for trivia points, check-ins and new call signs
  stay.
- **Check-in notes are orange, trivia notes stay blue**, so you can tell them apart at a glance.
  When two changes come close together their notes stand side by side, each for its 6 seconds.

## 0.8.24 (2026-12-26)

- **A net can no longer be lost when it is saved.** Before, one accented letter stored in an old
  text style (for example in the town of a linked station) could leave an empty file after End
  Net. Those letters now show right, and a saved net is only ever replaced by a good one. If the
  node's disk is full, End Net says so and the net keeps running.
- **Right Time in for regulars who link.** A station on *My regulars* that comes in on EchoLink
  or AllStar now shows the time it linked, not the start of the net.
- **Add brings a station back in.** A linked station that was checked out no longer stays *Out*
  when you type its call sign and press Add.
- **On a phone the list stays where you slid it.** It no longer goes back to the left every 10
  seconds and after every trivia tap.
- **The page follows a brand-new call sign.** When its name is found just after Add and the line
  moves to its A to Z place, the page goes along, unless you already touched the page.
- **New: "Not updating" note.** If the page cannot reach the node for about 25 seconds, a red note
  says so and how old the list is. It goes away by itself when the node answers again.

## 0.8.23 (2026-12-18)

- **The top part stays on the screen.** When you scroll down the list, the net box (with End
  Net and the blue and yellow notes) stays at the top together with RF check-in, Search and
  Trivia leaders, so you never miss a note. On a phone only Search stays, as before.
- **Settings are one thin line in small print** at the very top of the page.
- **All the notes sit in the net box**, between *Net control* and **End Net**: the blue note
  (what was done on another screen) and the yellow "just connected" notice.
- **Who is talking: no green bar at the top any more.** Their line is green with a
  **Talking** tag for 5 seconds, then the green fades out, even if they keep talking. The
  page still goes to their line as before.
- **A cleaner look**: small, even titles on the boxes, a neat header row on the list, soft
  shadows. Same layout and colors.

## 0.8.22 (2026-12-18)

- **Who is talking.** When a station linked straight to your node (AllStar or EchoLink) keys
  up, its line turns light green with a **Talking** tag, and a green bar next to **End Net**
  says *Talking now: Line 9 WB4TOP Sam (EchoLink)*. When they unkey, it goes away. The logger
  asks the node about once a second.
- **The page goes to their line** when they start talking, but only if you have not touched
  the page (typed, tapped, clicked or scrolled with the wheel) in the last 5 seconds, so it
  never moves under your finger. **Go to who is talking** in the settings turns that off on
  that phone or computer.
- **Only straight connects.** A hub linked to your node, and the stations behind it, are never
  marked (the node only knows that the hub is keyed, not who). RF through the repeater is never
  marked either (the node cannot tell who it is).
- Nothing else changed from 0.8.21.

## 0.8.21 (2026-12-18)

- **The "just connected" notice is now big and yellow** (the small blue one is gone), like the
  station's line, with their line number (like **Line 9**) beside the call sign and a **Show line** button that takes the page right to their line. Two,
  three or four stations at once each get their own line in it. If you are scrolled down the
  list, the notice floats at the top of the screen so you still see it. It stays 5 seconds.
- **Their line stays in its place in the list** (by first name). It is bright yellow for
  the first 5 seconds, then pale yellow with a **Just in: tap Check in** tag until you tap
  **Check in** (before, the yellow went away after 30 seconds). The pale yellow is paler
  than before: easy to notice, without standing out. If they unlink without
  checking in, the yellow goes away.
- **The blue note from the other screen moved** into the net box, in the white space between
  *Net control* and **End Net**, and it now says plainly what was done, with the name and the
  new score, like *KD4ABC Alan was given a trivia point (now 5)* or *N4FV Bobby was checked in*. It stays 6
  seconds (was 4). If you are scrolled down, it shows at the top of the screen as before.
- **Trivia leaders shows 4 places** (it was 3). Ties for 4th all show.
- **Trivia double-tap time is now 15 seconds (was 20).** A second point for the same call
  sign within 15 seconds, from any screen, is counted once, and the trivia button stays blue
  for 15 seconds after a point.
- The beep is the same as before.

## 0.8.20 (2026-12-17)

- **The "just connected" notice and beep are no longer missed.** The page reloads after every
  Add, Check in or Out. Before, a station that connected in the few seconds just before that
  reload got its yellow "Just in" but no notice and no beep. Now the page remembers which
  stations it already announced, so that station still gets its notice and beep right after
  the reload, once.
- Nothing else changed from 0.8.19.

## 0.8.19 (2026-12-16)

- **The "just connected" notice now stays up 5 seconds** (3 was too short).
- **Two or three stations connecting close together each get their own line** in the notice,
  one under the other, and each stays its full 5 seconds (before, a newer one replaced the
  older one). Up to 4 lines show at once.
- A station whose call sign is not known yet shows as *A station just connected to the 2 CENT
  NET (AllStar 612345)* instead of a blank.
- Nothing else changed from 0.8.18.

## 0.8.18 (2026-12-16)

- **"Just connected" notice.** When a station connects over the internet (AllStar or
  EchoLink), a blue notice shows for 3 seconds in the blank space under End Net, like
  *KD4HZN Charles D. Gibson just connected to the 2 CENT NET (EchoLink)*. On a phone it shows
  at the top of the settings box. RF check-ins never show it. Their line still goes on the
  list as before and waits for you to tap **Check in**.
- Nothing else changed from 0.8.17.

## 0.8.17 (2026-12-16)

- **Trivia double-tap time is now 20 seconds (was 30).** A second trivia point for the same
  call sign within 20 seconds, from any screen, is counted once, and the trivia button stays
  blue for 20 seconds after a point.
- **A checked-out station is out of the trivia game.** When you tap a station **Out** (the
  check-in button on the left), its trivia button goes away. The points it already earned stay
  in Trivia leaders and count at End Net. Tap **Out** again (back in) and the button comes back.
- Nothing else changed from 0.8.16.

## 0.8.16 (2026-12-13)

- **A new net starts with My regulars only.** When you press Start Net, the list ahead of
  time is just the stations on My regulars (not everyone typed in at the last net).
  Stations connected to the node right now, the ones Connect Lookup shows, come on the list
  by themselves a few seconds later, as before. RF check-ins still go on My regulars at End
  Net, and Edit can add anyone with **Add to My regulars**.
- Nothing else changed from 0.8.15.

## 0.8.15 (2026-12-13)

- **My regulars page: the gray example box is gone** (KD4KOY Jerry / KD4HZN Charles /
  WA1TDH), and so is the gray example in the empty list. It looked like real entries.
- Nothing else changed from 0.8.14.

## 0.8.14 (2026-12-13)

- **Add to My regulars from the Edit box.** Tap **Edit** on a line, then **Add to My
  regulars**: that call sign and name go on My regulars with one tap (no typing on the My
  regulars page). If the station is already there, the box says so instead.
- **My regulars get the real name.** A station added to My regulars (with this button, or at
  End Net) gets the name on its line, which is the name looked up online: QRZ.com if you set
  up a QRZ login (`--qrz`), otherwise HamDB.org. If the line has no name, the looked-up name
  is used.
- Nothing else changed from 0.8.13.

## 0.8.13 (2026-12-13)

- **Last time's stations are not marked RF until they come in.** The call signs put on the
  list ahead of time (from your last net and My regulars) used to all say "RF" in the Node
  column, even stations too far away for RF. Now that column is blank while they are "not in
  yet". When you tap their **Check in**, it says RF. When they link by EchoLink or AllStar,
  it says EchoLink or the node number (not "RF, EchoLink").
- **RF check-ins go on My regulars.** When you press End Net, everyone who checked in on RF
  tonight is added to My regulars (a name already there is kept).
- **Delete takes them off My regulars too.** When you delete a line with **Edit**, that call
  sign also comes off My regulars, so it is not put on the list again next time.
- Nothing else changed from 0.8.12.

## 0.8.12 (2026-12-13)

- **Name above the call sign at the end of each line.** The call sign at the right end now
  has the station's name just above it in smaller gray letters, so you can read who it is at
  a glance without looking back to the left. Lines are no taller; a very long name is cut
  off with "..." so the line does not get wider.
- Nothing else changed from 0.8.11.

## 0.8.11 (2026-12-13)

- **Just in lasts 30 seconds** (was 2 minutes). A station that links after the net started
  still flashes bright yellow 3 times with the beep, then keeps the pale yellow line and the
  Just in tag for 30 seconds (it goes away at the next list refresh after that, every 10
  seconds), or until you tap Check in.
- **Call sign at the end of each line.** Each line now ends with the station's call sign in
  bold (plain text, not a link), right after the trivia buttons, so you and a helper can see
  you are on the right line before you tap a trivia point.
- Nothing else changed from 0.8.10.

## 0.8.10 (2026-12-13)

- **Backgrounds a touch darker,** so the mouse pointer is easier to see: the page behind
  everything, the white boxes, the list, and the light blue RF and gray waiting lines. The
  buttons did not change, and printed rosters stay white.
- Nothing else changed from 0.8.9.

## 0.8.9 (2026-12-13)

- **The net name stays.** The Net name box on the start page now keeps the last name you
  typed (like 2 CENT NET) for the next net, on any phone or computer, until someone types a
  new one. Right after this update it shows the name of your newest saved net.
- Nothing else changed from 0.8.8.

## 0.8.8 (2026-12-13)

- **EchoLink and AllStar stations check out like RF.** After you tap **Check in** on a linked
  station, its green check says **tap = out**. Tap it and they are **Out** (time out is stamped
  then, even if they stay linked). Tap **Out** and they are back in. They still count as
  checked in on the roster at End Net.
- **Private AllStar nodes are left off the list.** A node number under 2000 (like 1100 or
  1500) cannot be looked up, so it no longer shows as a line. One you already checked in, or
  typed a call sign on with Edit, stays.
- Linked stations still do not count as checked in until you tap Check in, and the trivia
  button still shows only after Check in.

## 0.8.7 (2026-12-11)

- **Trivia button turns blue** for the 30 seconds after a point is given, on every screen
  (yours and your helper's), so you can both see that answer already counted.
- **The blue note at the top is a bit bigger** and easier to read.
- Nothing else changed from 0.8.6.

## 0.8.6 (2026-12-11)

- **Trivia points count once with a helper.** When you and a helper are both signed in and
  both tap the same station's trivia button for one answer, it counts once. A second tap for
  the same call sign within 30 seconds, from any screen, is not added; that screen shows a
  short note and the right score. Another station right after still counts, and after a
  minus (take back) a new tap counts at once.
- **The other screen sees the point:** the line and its score button flash blue for about 2
  seconds, with a short note at the top (when Sync notices is on).
- Nothing else changed from 0.8.5.

## 0.8.5 (2026-12-10)

- **Names look the same on every line.** On the gray lines (waiting, RF, checked out, left)
  the name is now the same dark color and the same boldness as on the white checked-in lines.
  The white and gray line colors stay as they were.
- Nothing else changed from 0.8.4.

## 0.8.4 (2026-12-10)

- **Linked is not checked in.** A station that links (AllStar node, EchoLink, web
  transceiver, the same ones Connect Lookup shows) is logged, but it is only checked in when
  you tap its **Check in**. Some stations just pass through.
- The trivia button now shows only after **Check in**. Before, it also showed on a linked
  station that was not checked in, which made it look checked in.
- The note under Start Net and the README now say this (they used to say anyone already
  linked counts as checked in, which the page has not done for a while).
- **Names a little bolder**, the same on every line: white (checked in) and gray (waiting
  or RF) lines alike. The white and gray colors stay as they were.
- Nothing else changed from 0.8.3.

## 0.8.3 (2026-12-10)

- **One line per row.** On the net page every line of the list stays on one line: long
  names (like Michael D Patterson), towns (like Rogersville Tennessee), times (like 4:16 PM)
  and "not in yet" no longer wrap onto a second line. The page is a bit wider on a big
  screen to make room (1440 instead of 1100 dots).
- **Rows a little taller**, not double. The Check in buttons keep the same size and shape as
  before, so they are just as easy to hit.
- **On a phone** the list slides sideways with your finger to see the rest of each line. The
  rest of the page stays put.
- **Jump after RF Add.** After you type an RF call sign and press Add, the page goes down to
  that station's line and lights it up gold for about 2 seconds. The cursor still waits in
  the RF box, ready for the next call sign.
- **RF check-in, Search and Trivia leaders side by side.** RF check-in on the left, Search
  call sign (about half as wide) in the middle, Trivia leaders on the right. The call sign
  boxes are about as wide as a call sign, not the whole page. The three stay at the top of
  the screen as you scroll down the list. Enter still adds, same as Add. On a phone they sit
  one under the other. My regulars is right under them.
- Nothing else changed: saved nets, password, settings, the helper flash, trivia and one
  line per call sign work the same as 0.8.2.

## 0.8.2 (2026-12-10)

New layout of the net page (from Jerry's mock-ups):

- **Smaller box at the top.** The net's name, the Started line and End Net now take one short
  line on a computer (about three on a phone). End Net still asks before it ends the net.
- **Settings right under it.** One line per call sign, Sound, Trivia scores, Sync notices and
  Sort now sit in a small box right under the net's name, in neat columns (name, On or Off,
  button), a bit smaller. The long note after Sync notices is left off to keep the rows even.
- **Gold all around the RF check-in box**, so it is easy to find.
- RF check-in, Trivia leaders, Search and the list follow below, in the same order as before.
- Only the look changed. Saved nets, password, settings, the helper flash, one line per call
  sign and the Start page button work the same as 0.8.1.

## 0.8.1 (2026-12-10)

- **Always opens on the start page.** After End Net the roster shows as before. But when you
  come back to the Net Logger later (the phone or browser reopens the last page, or you
  reload it), and you have been away from the roster 15 minutes or more, it goes to the start
  page instead of the roster. A roster you open from the start page (End Net or past nets)
  shows as always.
- **Start page button** on the roster, at the top and at the bottom, so you can go back to
  the start page without logging out or closing the page. Not printed.
- Nothing else changed: saved nets, password, settings, the helper flash and one line per
  call sign are the same as 0.8.0.

## 0.8.0 (2026-12-08)

- **A helper in another town.** A helper can log in to the same page with the same password
  (for example over your Tailscale) and add or check in call signs during the net. When the
  OTHER person adds, checks in, checks out or deletes a call sign, that line flashes with a blue
  outline for about 2 seconds, and a short note at the top says, for example,
  **Added by another controller: K7XYZ**. It works both ways; the person who typed it sees
  nothing special. It rides on the list's own 10-second refresh, so it adds no extra load.
- How it knows who did it: each browser keeps its own random id, sent with every change, and
  the net's file keeps the last 40 changes with a change number. (A browser without JavaScript
  is known by its login.)
- **Sync notices: On / Turn off** switch under the list, on unless turned off, kept on the node
  with the other page settings. Off only stops the flash and the note.
- **One line per call sign, always.** Typing a call sign that is already on the list (waiting,
  checked in or checked out) never makes a second line: waiting or checked out is checked in
  on that line; already checked in stays as it is, and the page says
  "K7XYZ was already checked in". Before, a call sign already checked in could get a second
  line. Matched by call sign only (any case, `/M` and EchoLink `-L` left off), never by name.
  Two screens pressing Add at the same moment still get one line (each change waits its turn).
- Trivia, waiting lines, RF check-out, lookups and sorting work as before.
- To go back to 0.7.0, see *Update* in the README. New tests: `bash tests/test-sync.sh` and
  `node tests/test-sync-browser.js`.

## 0.7.0 (2026-12-08)

- **Trivia scores.** A new **Trivia** column at the far right of the live list. Each checked-in
  station has a big green button that shows how many questions they got right so far
  (for example **✓ 3**). Tap it each time they answer right: the number goes up at once, with no
  page reload. Tapped by mistake? The small **−** button next to it takes one back (never below 0).
- **Trivia leaders** box near the top of the page: who is winning now, and the top 3 places with
  their scores. Ties share a place ("Tied for the lead"). It updates with the list.
- When the net ends, the roster shows **Trivia results** with the winner (or **Tie! Winners:**),
  a **Trivia** column, and the score is in the spreadsheet (CSV) too. A net with no trivia played
  shows no trivia on its roster.
- Scores belong to that net only: a new net starts at 0. Each tap is saved on the node right
  away, so the 10-second refresh, another phone, or a reload never loses them. A call sign fixed
  with **Edit** keeps its points.
- **Trivia scores: On / Turn off** switch under the list for nets that do not play. It is on
  unless turned off, and turning it off only hides the column; scores are kept.
- Still read-only toward Asterisk: scores are kept in the net's own file in
  `/var/lib/net-logger/nets`.
- New tests: `bash tests/test-trivia.sh`.

## 0.6.6 (2026-12-08)

- **Sorted by first name to start with.** The live list and the roster now open sorted by first
  name (A to Z) instead of the order stations came in. The **Sort by time in** button is still
  there to switch, and your choice is remembered on the node. If you already tapped
  **Sort by time in** on an earlier version, that choice is kept; tap **Sort by first name** once
  to change it.
- Stations with no name yet stay at the bottom, sorted by call sign, and move into place as soon
  as their name comes in.

## 0.6.5 (2026-12-08)

- **Newer version notice.** When a newer Net Logger is on GitHub, the version number at the top
  left of the page turns red and gently fades in and out ("0.6.4 · 0.6.5 available"). Tap it for
  the update steps in the README. It stays still for people who turned off motion on their
  phone or computer.
- How it checks: the background logger reads the `VERSION` file on GitHub once a day (one short
  line, 15 seconds at most, in the background, so the page and the logging are never slowed).
  It keeps the answer in `/var/lib/net-logger/lookup/latest-version.txt`. Nothing is downloaded
  or installed, nothing about your node is sent, and if GitHub cannot be reached the page simply
  shows the plain version number. Works with or without StumpyWare.
- `UPDATE_CHECK="off"` in `/etc/net-logger.conf` turns the check off (the installer keeps that line).

## 0.6.4 (2026-12-08)

- **Add is instant.** Pressing **Add** for an RF check-in no longer waits for the internet. The
  line is saved and the page is back at once, with the cursor already in the RF box for the next
  call sign. A name and town your node already knows show right away; anything missing is looked
  up by the page in the background (usually a second or two) and appears on the line by itself.
  You can keep typing the next check-ins meanwhile. A fixed call sign (Edit) works the same way.
- **Works on its own.** Net Logger does not need StumpyWare Connect Lookup or Allmon3. If the node
  has no AllStarLink node list (`/var/lib/asterisk/astdb.txt`) or it is more than 2 days old, the
  logger keeps its own copy (from AllStarLink, at most once a day, in the background), so linked
  nodes still get a call sign, name and town. With Connect Lookup installed, its names and
  towns are still used first, and linked AllStar and EchoLink stations show up the same as before.

## 0.6.3 (2026-12-08)

- **Towns filled in, not only names.** When a name came from StumpyWare Connect Lookup or My
  regulars (which often have no town), the online lookup was skipped, so the Location stayed
  blank. Now every call sign, linked (EchoLink too) or typed in, is looked up once for its town;
  a name your node already had is kept. Lines already on tonight's list fill in by themselves
  within a few minutes after the update (stations already linked when the logger restarts are
  looked up too).
- Typing a call sign (or fixing one with Edit) now also looks up the town when the name is
  already known.
- Lines loaded from last time that are not in yet now say so plainly: a green **Check in**
  button marked "out now", and "not in yet" in the Out column.
- The background lookup asks at most 10 a minute (was 6), so a busy net fills in sooner.

## 0.6.2 (2026-12-08)

- **Name lookup fixed: RF check-ins now get names.** HamDB.org moved its address, and the old
  one only answers "moved" with no names, so on 0.6.0 and 0.6.1 every online lookup failed
  quietly. Linked stations still showed names because those came from StumpyWare Connect
  Lookup, not from the online lookup. The logger now uses HamDB's new address (and follows a
  move if it happens again). Nothing to set up and no account needed.
- **Typed call signs are looked up at once.** When you press **Add** for an RF check-in (or a
  check-in with more details), or fix a call sign with **Edit**, the page looks the name and
  town up right then, so they are on the line when the page comes back. If no site answers
  (at most about 8 seconds), the background logger tries again later.
- **QRZ.com (optional).** `sudo bash install-net-logger.sh --qrz` asks for your QRZ user name
  and password, checks them with QRZ, and saves them in `/etc/net-logger-qrz.conf` (only root
  and the web page can read it). Then typed call signs are looked up on QRZ first, with HamDB
  as the backup. `--qrz-off` forgets the login; `--uninstall` removes it. Full QRZ details
  need a QRZ XML Logbook Data subscription.
- **RF check-ins can check out.** Tap the green **✓ RF** on a typed-in check-in to check them
  out: the time out is stamped and the minutes are worked out, like a linked station. The
  button then shows **Out**; tap it to check them back in. RF check-ins still in when you press
  End Net get the end of the net as their time out, so every line on the roster has minutes.
- **Last time's list, not checked in.** Start Net puts every call sign typed in at your last
  saved net (whenever it was, whatever its name), plus *My regulars*, on the list as **not
  checked in**: no time, not counted, not on the roster. Each line has a green **Check in**
  button; tap it when that station comes on the air. No retyping.
- Typing a call sign and pressing **Add** still checks them in right away. If that call sign is
  already waiting on the list, that line is checked in (no second line).
- The tap buttons under the RF box are gone: the list itself has the Check in buttons now.
- **Blank names from before are filled in.** When the logger starts (an update restarts it), RF
  check-ins from the last 30 nets that still have no name are looked up too, once each, a few
  a minute. Names show on the net page and on old rosters by themselves; no need to retype.
- Note: HamDB covers US, Canada and a few other countries. A call sign it does not know (or a
  typo) stays blank; use **Edit** on that line or add it to **My regulars**.

## 0.6.1 (2026-12-07)

- **Search call sign.** A box just above the list on the net page. Type part of a call sign
  (any case, like `4JL`) and only the matching stations show, at once, with no page load and
  nothing sent to the node. Tap **Check in** on that line. The search is kept through the
  10-second refresh (and the Sort and switch buttons); tapping **Check in** or **Clear** empties
  it so the whole list comes back. Press Enter to jump to the first match. Works on a phone.
- **Name lookup is always on.** The *Look up missing names online* switch is gone from the net
  page. If it was switched off on 0.6.0, it is on again. To turn it off for good, add
  `LOOKUP="off"` to `/etc/net-logger.conf` (an update keeps that line).

## 0.6.0 (2026-12-06)

- **Names looked up for you.** When a station links during a net (or you type an RF check-in)
  and your node has no name for that call sign, the logger asks HamDB.org (free, no account)
  for the name and town **one time**, and keeps the answer on the node for good. No more
  typing in a name that QRZ already knows. It runs in the background (never when the page
  loads), asks at most 6 a minute, gives up after 6 seconds, and waits 10 minutes when there
  is no internet. A name you typed (Edit, or My regulars) always wins. Turn it off with the
  new **Look up missing names online** switch on the net page.
- **Delete a check-in.** The Edit box now has a red **Delete this check-in** button for a call
  sign typed in by mistake. It asks "Are you sure?" first, and removes only that line, from
  the list and the roster. (It replaces the old "Leave off the roster" tick box.)
- **Delete a past net.** Each net in the *Past nets* list has a red **Delete** button (for
  practice nets). It asks first, names the net, and cannot be undone. A deleted net no
  longer counts for regulars or New. The logger tidies its own log of that net later.
- Remove (`--uninstall`) now also removes the names looked up online. The installer adds
  `curl` if it is missing.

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
