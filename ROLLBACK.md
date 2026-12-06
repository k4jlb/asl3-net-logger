# Going back to the version you had before an update

Every update saves the old version first, in `/var/backups/net-logger/`, in a file named
`net-logger-before-DATE-TIME.tgz`. Your saved nets and password are never in danger: an
update does not touch them.

1. See which backups you have:

```
ls -l /var/backups/net-logger/
```

2. Put the old files back. Replace the file name with the newest one from step 1.

**DO NOT RUN NOW** (only if an update went wrong):

```
sudo tar -xzf /var/backups/net-logger/net-logger-before-20261206-120000.tgz -C /
```

3. Restart the background logger:

**DO NOT RUN NOW** (only after step 2):

```
sudo systemctl daemon-reload
```

**DO NOT RUN NOW** (only after step 2):

```
sudo systemctl restart net-logger
```

## Removing it completely

See *Remove* in the [README](README.md). Saved nets stay in `/var/lib/net-logger/` unless
you add `--delete-nets`.
