# Step-by-step: first test on a test node

This is how to try ASL3 Net Logger safely on a test node before any other node.
Each command is in its own box. Copy one box at a time.

## 1. Log in to the test node with SSH

## 2. Download and check (changes nothing)

```
cd /tmp
```

```
curl -fLO https://raw.githubusercontent.com/k4jlb/asl3-net-logger/main/install-net-logger.sh
```

```
sha256sum install-net-logger.sh
```

Compare the long line with the fingerprint in the README.

Look-only check. Put your test node's number in place of 684973:

```
sudo bash install-net-logger.sh 684973 --check
```

## 3. Install

```
sudo bash install-net-logger.sh 684973
```

Type **y**, your call sign, and a password (twice).

## 4. Practice net

1. Open the address it printed, with `/net-logger/` on the end, and log in.
2. Start a net called "Test".
3. From another of your nodes, connect to the test node. Wait about 10 seconds: it shows up.
4. Tap **Check in** on that node's line. It turns to a green tick. (On a long list, type part
   of the call sign in **Search call sign** first; only matching lines stay.)
5. Type a call sign in the RF check-in box and press Add.
6. Disconnect the other node. Its line turns grey with a time out.
7. Press End Net. The roster shows *Checked in* and *Also linked*. Press Print.

## 5. Check the logger is running

```
systemctl status net-logger --no-pager
```

It should say **active (running)**.

## 6. Make sure nothing else changed

Open StumpyWare, AllScan and Allmon as usual. They should look and work exactly as before.

## Undo

> [!CAUTION]
> **🛑 DO NOT RUN NOW.** Only to remove the Net Logger from the test node.
>
> ```
> sudo bash /tmp/install-net-logger.sh --uninstall
> ```
