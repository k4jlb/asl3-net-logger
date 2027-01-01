# Going back to the version you had before an update

Every update saves the old version first, in `/var/backups/net-logger/`, in a file named
`net-logger-before-DATE-TIME.tgz`. Your saved nets and password are never in danger: an
update does not touch them.

1. See which backups you have:

```
ls -l /var/backups/net-logger/
```

2. Put the old files back. Replace the file name with the newest one from step 1.

> [!CAUTION]
> **🛑 DO NOT RUN NOW. Only if an update went wrong.**
>
> ```
> sudo tar -xzf /var/backups/net-logger/net-logger-before-20261206-120000.tgz -C /
> ```

3. Restart the background logger:

> [!CAUTION]
> **🛑 DO NOT RUN NOW. Only after step 2.**
>
> ```
> sudo systemctl daemon-reload
> ```

> [!CAUTION]
> **🛑 DO NOT RUN NOW. Only after step 2.**
>
> ```
> sudo systemctl restart net-logger
> ```

## Go back to an earlier version from GitHub

Each box below downloads that older version from GitHub and installs it over the one you
have. Your saved nets, password and settings are kept.

**Go back to 0.8.31** (an old My regulars page can undo newer changes), if you tried 0.8.32 and do not want it.
Your saved nets, password and settings are kept. Paste this on the node:

> [!CAUTION]
> **🛑 DO NOT RUN NOW. Only to undo 0.8.32.**
>
> ```
> read -rp "Node number: " N; cd /tmp && curl -fL -o install-net-logger.sh https://raw.githubusercontent.com/k4jlb/asl3-net-logger/51a2581/install-net-logger.sh && sha256sum install-net-logger.sh && sudo bash install-net-logger.sh $N
> ```

It should print `7692d89d9364b62e8762443a40111c3e29df091ebf502e21604c1985381f6aad`
(the 0.8.31 fingerprint).

**Go back to 0.8.30** (anything typed can be checked in), if you tried 0.8.31 and do not want it. Your saved nets,
password and settings are kept. Paste this on the node:

> [!CAUTION]
> **🛑 DO NOT RUN NOW. Only to undo 0.8.31.**
>
> ```
> read -rp "Node number: " N; cd /tmp && curl -fL -o install-net-logger.sh https://raw.githubusercontent.com/k4jlb/asl3-net-logger/b1dd7b6/install-net-logger.sh && sha256sum install-net-logger.sh && sudo bash install-net-logger.sh $N
> ```

It should print `30041a088a5bd85eae42a8804747a8e0804250c3b99dcb51505655c27c92ea44`
(the 0.8.30 fingerprint).

**Go back to 0.8.29** (no chat flash or Clear, and the page goes to net control's line too), if you tried 0.8.30
and do not want it. Your saved nets, password and settings are kept. Paste this on the node:

> [!CAUTION]
> **🛑 DO NOT RUN NOW. Only to undo 0.8.30.**
>
> ```
> read -rp "Node number: " N; cd /tmp && curl -fL -o install-net-logger.sh https://raw.githubusercontent.com/k4jlb/asl3-net-logger/8b86374/install-net-logger.sh && sha256sum install-net-logger.sh && sudo bash install-net-logger.sh $N
> ```

It should print `a529678c9dfa9660644428e6d70b2a62a636eb499daace93bcf6c132fda05e63`
(the 0.8.29 fingerprint).

**Go back to 0.8.28** (no red Left, and the yellow line stays until Check in), if you tried 0.8.29 and do
not want it. Your saved nets, password and settings are kept. Paste this on the node:

> [!CAUTION]
> **🛑 DO NOT RUN NOW. Only to undo 0.8.29.**
>
> ```
> read -rp "Node number: " N; cd /tmp && curl -fL -o install-net-logger.sh https://raw.githubusercontent.com/k4jlb/asl3-net-logger/b62281a/install-net-logger.sh && sha256sum install-net-logger.sh && sudo bash install-net-logger.sh $N
> ```

It should print `465fa5157c97bd91924e3a2fecae93892760e157831a267340703acd0e401028`
(the 0.8.28 fingerprint).

**Go back to 0.8.27** (no Chat box and no count of screens), if you tried 0.8.28 and do not want it.
Your saved nets, password and settings are kept. Paste this on the node:

> [!CAUTION]
> **🛑 DO NOT RUN NOW. Only to undo 0.8.28.**
>
> ```
> read -rp "Node number: " N; cd /tmp && curl -fL -o install-net-logger.sh https://raw.githubusercontent.com/k4jlb/asl3-net-logger/d941eac/install-net-logger.sh && sha256sum install-net-logger.sh && sudo bash install-net-logger.sh $N
> ```

It should print `1d34e3db28c3308b4f9e9aee8fb3cf392e62d416b222a68724e692c642c24a85`
(the 0.8.27 fingerprint).

**Go back to 0.8.26** (the page reloads after every tap again, and changes on another screen
take a second or two), if you tried 0.8.27 and do not want it. Your
saved nets, password and settings are kept. Paste this on the node:

> [!CAUTION]
> **🛑 DO NOT RUN NOW. Only to undo 0.8.27.**
>
> ```
> read -rp "Node number: " N; cd /tmp && curl -fL -o install-net-logger.sh https://raw.githubusercontent.com/k4jlb/asl3-net-logger/d78c55a/install-net-logger.sh && sha256sum install-net-logger.sh && sudo bash install-net-logger.sh $N
> ```

It should print `50ad82421961f351a40875618570889caf0d8281d766c09388d2f07988b641b5`
(the 0.8.26 fingerprint).

**Go back to 0.8.25** (End Net is back in the net box and check-in notes are orange again), if
you tried 0.8.26 and do not want it. Your saved nets, password and settings are kept. Paste this
on the node:

> [!CAUTION]
> **🛑 DO NOT RUN NOW. Only to undo 0.8.26.**
>
> ```
> read -rp "Node number: " N; cd /tmp && curl -fL -o install-net-logger.sh https://raw.githubusercontent.com/k4jlb/asl3-net-logger/847918a/install-net-logger.sh && sha256sum install-net-logger.sh && sudo bash install-net-logger.sh $N
> ```

It should print `122e90f9aaebc44b43fe69bceadfefa42e6f40ebca6c728e8eb1656d92a7bd0a`
(the 0.8.25 fingerprint).

**Go back to 0.8.24** (changes on another screen take up to 10 seconds to show again, and the blue
note for a check-out is back), if you tried 0.8.25 and do not want it. Your saved nets, password
and settings are kept. Paste this on the node:

> [!CAUTION]
> **🛑 DO NOT RUN NOW. Only to undo 0.8.25.**
>
> ```
> read -rp "Node number: " N; cd /tmp && curl -fL -o install-net-logger.sh https://raw.githubusercontent.com/k4jlb/asl3-net-logger/62934b9/install-net-logger.sh && sha256sum install-net-logger.sh && sudo bash install-net-logger.sh $N
> ```

It should print `26850f6d733117c2070993e779186b5b325a1de0a46aa83b2a6dd6a0faf93a8e`
(the 0.8.24 fingerprint).

**Go back to 0.8.23** (without the 0.8.24 fixes and the "Not updating" note), if you tried 0.8.24
and do not want it. Your saved nets, password and settings are kept. Paste this on the node:

> [!CAUTION]
> **🛑 DO NOT RUN NOW. Only to undo 0.8.24.**
>
> ```
> read -rp "Node number: " N; cd /tmp && curl -fL -o install-net-logger.sh https://raw.githubusercontent.com/k4jlb/asl3-net-logger/7587eb8/install-net-logger.sh && sha256sum install-net-logger.sh && sudo bash install-net-logger.sh $N
> ```

It should print `0827fb5b59af6a531d68be477f26ba422f15a2617459fb7e2d51861d55d5fe6f`
(the 0.8.23 fingerprint).

**Go back to 0.8.22** (the top part scrolls away again, the settings box is big again, and the
green "Talking now" bar is back), if you tried 0.8.23 and do not want it. Your saved nets,
password and settings are kept. Paste this on the node:

> [!CAUTION]
> **🛑 DO NOT RUN NOW. Only to undo 0.8.23.**
>
> ```
> read -rp "Node number: " N; cd /tmp && curl -fL -o install-net-logger.sh https://raw.githubusercontent.com/k4jlb/asl3-net-logger/88ada99/install-net-logger.sh && sha256sum install-net-logger.sh && sudo bash install-net-logger.sh $N
> ```

It should print `ff879fe8e0f9b6ec706f7d0e76d76ca8e56b58233205c6684cb1c88a2e6585d8`
(the 0.8.22 fingerprint).

**Go back to 0.8.21** (no green "Talking" marks and the page never goes to who is talking), if
you tried 0.8.22 and do not want it. Your saved nets, password and settings are kept. Paste this
on the node:

> [!CAUTION]
> **🛑 DO NOT RUN NOW. Only to undo 0.8.22.**
>
> ```
> read -rp "Node number: " N; cd /tmp && curl -fL -o install-net-logger.sh https://raw.githubusercontent.com/k4jlb/asl3-net-logger/bf61a09/install-net-logger.sh && sha256sum install-net-logger.sh && sudo bash install-net-logger.sh $N
> ```

It should print `5b5a01df9e5156e56a93deac453c74345ec3efcdfa35ab57d936bf136756f1fe`
(the 0.8.21 fingerprint).

**Go back to 0.8.20** (the small blue "just connected" notice with no Show line button, the blue
other-screen note back at the top of the screen, the yellow on a new station's line only 30 seconds, Trivia leaders 3 places, and the trivia double-tap time 20 seconds again), if you tried 0.8.21 and do not want it. Your saved
nets, password and settings are kept. Paste this on the node:

> [!CAUTION]
> **🛑 DO NOT RUN NOW. Only to undo 0.8.21.**
>
> ```
> read -rp "Node number: " N; cd /tmp && curl -fL -o install-net-logger.sh https://raw.githubusercontent.com/k4jlb/asl3-net-logger/2def941/install-net-logger.sh && sha256sum install-net-logger.sh && sudo bash install-net-logger.sh $N
> ```

It should print `a2570d7f98f4d6aa2ee8870509e524299f6c530ef769f00f310ae51cc69d2aa0`
(the 0.8.20 fingerprint).

**Go back to 0.8.19** (a station that connects just before you tap Add, Check in or Out may
get no notice or beep again), if you tried 0.8.20 and do not want it. Your saved nets, password
and settings are kept. Paste this on the node:

> [!CAUTION]
> **🛑 DO NOT RUN NOW. Only to undo 0.8.20.**
>
> ```
> read -rp "Node number: " N; cd /tmp && curl -fL -o install-net-logger.sh https://raw.githubusercontent.com/k4jlb/asl3-net-logger/3e29bde/install-net-logger.sh && sha256sum install-net-logger.sh && sudo bash install-net-logger.sh $N
> ```

It should print `73368ab1554d0c7f87d025e3d5ae44761a32016dc867b3232f11d3b0819e512e`
(the 0.8.19 fingerprint).

**Go back to 0.8.18** (the "just connected" notice stays up 3 seconds again, and a newer station replaces an older one in it), if you tried
0.8.19 and do not want it. Your saved nets, password and settings are kept. Paste this on the node:

> [!CAUTION]
> **🛑 DO NOT RUN NOW. Only to undo 0.8.19.**
>
> ```
> read -rp "Node number: " N; cd /tmp && curl -fL -o install-net-logger.sh https://raw.githubusercontent.com/k4jlb/asl3-net-logger/ddc3428/install-net-logger.sh && sha256sum install-net-logger.sh && sudo bash install-net-logger.sh $N
> ```

It should print `50f4058ab291aee9164129b2a0d0707843768b9e24b9deabd3ead0ff83d8d37f`
(the 0.8.18 fingerprint).

**Go back to 0.8.17** (no "just connected" notice under End Net), if you tried 0.8.18 and
do not want it. Your saved nets, password and settings are kept. Paste this on the node:

> [!CAUTION]
> **🛑 DO NOT RUN NOW. Only to undo 0.8.18.**
>
> ```
> read -rp "Node number: " N; cd /tmp && curl -fL -o install-net-logger.sh https://raw.githubusercontent.com/k4jlb/asl3-net-logger/fc88965/install-net-logger.sh && sha256sum install-net-logger.sh && sudo bash install-net-logger.sh $N
> ```

It should print `e33747714d87d4dffb2a243b9f88e3cce2053984e64b9a15bff0c0f866c86460`
(the 0.8.17 fingerprint).

**Go back to 0.8.16** (the trivia double-tap time goes back to 30 seconds, and checked-out
stations get their trivia button back), if you tried 0.8.17 and do not want it. Your saved nets, password and settings are kept. Paste this on the node:

> [!CAUTION]
> **🛑 DO NOT RUN NOW. Only to undo 0.8.17.**
>
> ```
> read -rp "Node number: " N; cd /tmp && curl -fL -o install-net-logger.sh https://raw.githubusercontent.com/k4jlb/asl3-net-logger/6162ac6/install-net-logger.sh && sha256sum install-net-logger.sh && sudo bash install-net-logger.sh $N
> ```

It should print `e48e15f5f2b8c32da4f0dd5b0713c09cffd24aa6a03377f9cf7310d2999c1f52`
(the 0.8.16 fingerprint).

**Go back to 0.8.15** (a new net starts with everyone from the last net plus My regulars
again), if you tried 0.8.16 and do not want it. Your saved nets, password and settings are kept. Paste this on the node:

> [!CAUTION]
> **🛑 DO NOT RUN NOW. Only to undo 0.8.16.**
>
> ```
> read -rp "Node number: " N; cd /tmp && curl -fL -o install-net-logger.sh https://raw.githubusercontent.com/k4jlb/asl3-net-logger/876e6d9/install-net-logger.sh && sha256sum install-net-logger.sh && sudo bash install-net-logger.sh $N
> ```

It should print `4c74b2ae1e4b17dbe13ff58f5b326610585a2585567023279334258f7f3c3592`
(the 0.8.15 fingerprint).

**Go back to 0.8.14** (the example box comes back on My regulars), if you tried 0.8.15 and
do not want it. Your saved nets, password and settings are kept. Paste this on the node:

> [!CAUTION]
> **🛑 DO NOT RUN NOW. Only to undo 0.8.15.**
>
> ```
> read -rp "Node number: " N; cd /tmp && curl -fL -o install-net-logger.sh https://raw.githubusercontent.com/k4jlb/asl3-net-logger/4a61acb/install-net-logger.sh && sha256sum install-net-logger.sh && sudo bash install-net-logger.sh $N
> ```

It should print `0c68fbf4747468967aa36b63c872fffa05c2713bbc1ef1537009f0d49ad7f9a5`
(the 0.8.14 fingerprint).

**Go back to 0.8.13** (no Add to My regulars button in the Edit box), if you tried 0.8.14
and do not want it. Your saved nets, password and settings are kept. Paste this on the node:

> [!CAUTION]
> **🛑 DO NOT RUN NOW. Only to undo 0.8.14.**
>
> ```
> read -rp "Node number: " N; cd /tmp && curl -fL -o install-net-logger.sh https://raw.githubusercontent.com/k4jlb/asl3-net-logger/31aeb1d/install-net-logger.sh && sha256sum install-net-logger.sh && sudo bash install-net-logger.sh $N
> ```

It should print `ae2b6285f039a204a8e2785b87770d96facf6425abc0e17c947db2697cddf65c`
(the 0.8.13 fingerprint).

**Go back to 0.8.12** (last time's stations say RF again before they come in), if you tried
0.8.13 and do not want it. Your saved nets, password and settings are kept. Paste this on the node:

> [!CAUTION]
> **🛑 DO NOT RUN NOW. Only to undo 0.8.13.**
>
> ```
> read -rp "Node number: " N; cd /tmp && curl -fL -o install-net-logger.sh https://raw.githubusercontent.com/k4jlb/asl3-net-logger/161b350/install-net-logger.sh && sha256sum install-net-logger.sh && sudo bash install-net-logger.sh $N
> ```

It should print `976276b21e01b89403d338b7f2b723999c84864cfe228982cad4b290fe464370`
(the 0.8.12 fingerprint).

**Go back to 0.8.11** (no name above the call sign at the end of each line), if you tried
0.8.12 and do not want it. Your saved nets, password and settings are kept. Paste this on the node:

> [!CAUTION]
> **🛑 DO NOT RUN NOW. Only to undo 0.8.12.**
>
> ```
> read -rp "Node number: " N; cd /tmp && curl -fL -o install-net-logger.sh https://raw.githubusercontent.com/k4jlb/asl3-net-logger/d4c443f/install-net-logger.sh && sha256sum install-net-logger.sh && sudo bash install-net-logger.sh $N
> ```

It should print `9d17b3834a6e0afce5aea33dcfa505fc89a3b9c32866708c049e9c2dfd52e108`
(the 0.8.11 fingerprint).

**Go back to 0.8.10** (Just in stays 2 minutes again), if you tried 0.8.11 and do not want
it. Your saved nets, password and settings are kept. Paste this on the node:

> [!CAUTION]
> **🛑 DO NOT RUN NOW. Only to undo 0.8.11.**
>
> ```
> read -rp "Node number: " N; cd /tmp && curl -fL -o install-net-logger.sh https://raw.githubusercontent.com/k4jlb/asl3-net-logger/c0ca164/install-net-logger.sh && sha256sum install-net-logger.sh && sudo bash install-net-logger.sh $N
> ```

It should print `cccebd49c1e44a9c4a369b02ccd1bb46954808a5efb8c14ea69f456168bb8537`
(the 0.8.10 fingerprint).

**Go back to 0.8.9** (the lighter backgrounds), if you tried 0.8.10 and do not want it.
Your saved nets, password and settings are kept. Paste this on the node:

> [!CAUTION]
> **🛑 DO NOT RUN NOW. Only to undo 0.8.10.**
>
> ```
> read -rp "Node number: " N; cd /tmp && curl -fL -o install-net-logger.sh https://raw.githubusercontent.com/k4jlb/asl3-net-logger/0b7b892/install-net-logger.sh && sha256sum install-net-logger.sh && sudo bash install-net-logger.sh $N
> ```

It should print `5ee6738067ea3be3a6a0d3bc09861e973bdeeb6ad57e959c7c0d39b0440472a2`
(the 0.8.9 fingerprint).

**Go back to 0.8.8** (the net name box starts empty again), if you tried 0.8.9 and do not
want it. Your saved nets, password and settings are kept. Paste this on the node:

> [!CAUTION]
> **🛑 DO NOT RUN NOW. Only to undo 0.8.9.**
>
> ```
> read -rp "Node number: " N; cd /tmp && curl -fL -o install-net-logger.sh https://raw.githubusercontent.com/k4jlb/asl3-net-logger/f62f073/install-net-logger.sh && sha256sum install-net-logger.sh && sudo bash install-net-logger.sh $N
> ```

It should print `609b6b7bcf32b83c33dc6b0918057976ec919a8252c335e64d073b6056f65d23`
(the 0.8.8 fingerprint).

**Go back to 0.8.7** (no check out for EchoLink and AllStar, private nodes show again), if
you tried 0.8.8 and do not want it. Your saved nets, password and settings are kept. Paste this on the node:

> [!CAUTION]
> **🛑 DO NOT RUN NOW. Only to undo 0.8.8.**
>
> ```
> read -rp "Node number: " N; cd /tmp && curl -fL -o install-net-logger.sh https://raw.githubusercontent.com/k4jlb/asl3-net-logger/928d49d/install-net-logger.sh && sha256sum install-net-logger.sh && sudo bash install-net-logger.sh $N
> ```

It should print `595f125b21de648a28c953373e972b5dba57ca82e742edcffade4521bd45e88d`
(the 0.8.7 fingerprint).

**Go back to 0.8.6** (no blue trivia button for the 30 seconds, smaller blue note), if you
tried 0.8.7 and do not want it. Your saved nets, password and settings are kept. Paste this on the node:

> [!CAUTION]
> **🛑 DO NOT RUN NOW. Only to undo 0.8.7.**
>
> ```
> read -rp "Node number: " N; cd /tmp && curl -fL -o install-net-logger.sh https://raw.githubusercontent.com/k4jlb/asl3-net-logger/cfe99b8/install-net-logger.sh && sha256sum install-net-logger.sh && sudo bash install-net-logger.sh $N
> ```

It should print `815f2f1a570b086a519dce711585bf54fb130c34babc4bbbf7b1a179ce5fba97`
(the 0.8.6 fingerprint).

**Go back to 0.8.5** (two screens can count the same trivia answer twice), if you tried 0.8.6
and do not want it. Your saved nets, password and settings are kept. Paste this on the node:

> [!CAUTION]
> **🛑 DO NOT RUN NOW. Only to undo 0.8.6.**
>
> ```
> read -rp "Node number: " N; cd /tmp && curl -fL -o install-net-logger.sh https://raw.githubusercontent.com/k4jlb/asl3-net-logger/6abaae9/install-net-logger.sh && sha256sum install-net-logger.sh && sudo bash install-net-logger.sh $N
> ```

It should print `94e35ea0439c5f00a46e57756d6ce811e0b37380b5877499a47749f511c847e4`
(the 0.8.5 fingerprint).

**Go back to 0.8.4** (names on gray lines lighter than on white lines), if you tried 0.8.5 and
do not want it. Your saved nets, password and settings are kept. Paste this on the node:

> [!CAUTION]
> **🛑 DO NOT RUN NOW. Only to undo 0.8.5.**
>
> ```
> read -rp "Node number: " N; cd /tmp && curl -fL -o install-net-logger.sh https://raw.githubusercontent.com/k4jlb/asl3-net-logger/cbaaa2f/install-net-logger.sh && sha256sum install-net-logger.sh && sudo bash install-net-logger.sh $N
> ```

It should print `addc55c3085aedd61443e6c2b033277c6373c615ca0e1af6f839a142d865bed9`
(the 0.8.4 fingerprint).

**Go back to 0.8.3** (trivia button also shows on linked stations that are not checked in, names not bolder), if
you tried 0.8.4 and do not want it. Your saved nets, password and settings are kept. Paste this on the node:

> [!CAUTION]
> **🛑 DO NOT RUN NOW. Only to undo 0.8.4.**
>
> ```
> read -rp "Node number: " N; cd /tmp && curl -fL -o install-net-logger.sh https://raw.githubusercontent.com/k4jlb/asl3-net-logger/b23fcd8/install-net-logger.sh && sha256sum install-net-logger.sh && sudo bash install-net-logger.sh $N
> ```

It should print `9f0bc94c9eb320546d9907c7ad990b92bdb981671cb9f37dcf6e8215ddecac0f`
(the 0.8.3 fingerprint).

**Go back to 0.8.2** (rows that can wrap onto two lines, RF check-in, Search and Trivia leaders on separate rows), if you tried
0.8.3 and do not want it. Your saved nets, password and settings are kept. Paste this on the node:

> [!CAUTION]
> **🛑 DO NOT RUN NOW. Only to undo 0.8.3.**
>
> ```
> read -rp "Node number: " N; cd /tmp && curl -fL -o install-net-logger.sh https://raw.githubusercontent.com/k4jlb/asl3-net-logger/f683ab5/install-net-logger.sh && sha256sum install-net-logger.sh && sudo bash install-net-logger.sh $N
> ```

It should print `34c49c0ecc16b665d8b1f17b98c7e3d5c2b111872891bccd8e8a84bc3fd42f23`
(the 0.8.2 fingerprint).

**Go back to 0.8.1** (the page layout before 0.8.2), if you tried 0.8.2 and do not want it.
Your saved nets, password and settings are kept. Paste this on the node:

> [!CAUTION]
> **🛑 DO NOT RUN NOW. Only to undo 0.8.2.**
>
> ```
> read -rp "Node number: " N; cd /tmp && curl -fL -o install-net-logger.sh https://raw.githubusercontent.com/k4jlb/asl3-net-logger/cf21baa/install-net-logger.sh && sha256sum install-net-logger.sh && sudo bash install-net-logger.sh $N
> ```

It should print `122c54f0fb0855455955e3aa40d97dbcea7f79cb214d84610c2678cda4ae306d`
(the 0.8.1 fingerprint).

**Go back to 0.8.0** (before the Start page button), if you tried 0.8.1 and do not want it.
Your saved nets, password and settings are kept. Paste this on the node:

> [!CAUTION]
> **🛑 DO NOT RUN NOW. Only to undo 0.8.1.**
>
> ```
> read -rp "Node number: " N; cd /tmp && curl -fL -o install-net-logger.sh https://raw.githubusercontent.com/k4jlb/asl3-net-logger/397e119/install-net-logger.sh && sha256sum install-net-logger.sh && sudo bash install-net-logger.sh $N
> ```

It should print `48beaa75689c0e188f040e944fed96511236d82d04e0ab88e49419e6f1e81feb`
(the 0.8.0 fingerprint).

**Go back to 0.7.0** (before the helper flash), if you tried 0.8.0 and do not want it. Your
saved nets, password and settings are kept. Paste this on the node:

> [!CAUTION]
> **🛑 DO NOT RUN NOW. Only to undo 0.8.0.**
>
> ```
> read -rp "Node number: " N; cd /tmp && curl -fL -o install-net-logger.sh https://raw.githubusercontent.com/k4jlb/asl3-net-logger/6c6a5a8/install-net-logger.sh && sha256sum install-net-logger.sh && sudo bash install-net-logger.sh $N
> ```

It should print `5a066534e344dc69b24e4d9886b455aaea63e06a7ea3020bec4224857a53b9be`
(the 0.7.0 fingerprint). Or just turn the flash off with the **Sync notices** switch.

## Removing it completely

See *Remove* in the [README](README.md). Saved nets stay in `/var/lib/net-logger/` unless
you add `--delete-nets`.
