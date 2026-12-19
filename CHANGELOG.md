# Changelog

## 0.1.1 (unreleased)

- Reuse static SSH routes between picker calls. Peer availability stays live.
- **Screen Control** in the app launcher opens the machine picker for
  `control`. Run `./install.sh` again to add it.
- The picker offers the machines reached before that are online now, and keeps
  the others behind a last row, **Other machines**.
- `install.sh` no longer leaves temporary files behind in `/tmp`.
- A new host key is trusted without asking only for a peer of the tailnet
  Tailscale is connected to, not for any address in Tailscale's range.
- `control` gives a machine with no monitor plugged in a screen of its own,
  sized to the window, instead of shrinking its virtual screen to fit. The
  picture is sharp and there is less video to send. `--mirror` mirrors anyway.
  A virtual connector (vkms, a VM's screen) does not count as a monitor:
  Gliff gets no frames from vkms.
- `control` gives each machine's Gliff window a config of its own
  (`~/.local/state/omarchy/screen/gliff/`), so it no longer reopens and
  streams every machine that was open last time (gliff#149). A private and a
  mirrored window of one machine each have their own.
- `control` mirrors a screen larger than this one with Gliff's
  `--low-bandwidth` (one 4:2:0 stream). `OMARCHY_SCREEN_LOW_BANDWIDTH=1` or
  `=0` asks for it always or never.
- `control --private` no longer reuses a mirrored window of the same machine,
  and `control --mirror` no longer reuses a private one.
- Quoted `Include` paths and `Host` aliases in `~/.ssh/config` are read, and
  machines behind one gateway on different ports each get a row.
- The menu rows have ids of their own (`trigger.share.screen-share.*`), so they
  no longer hide Omarchy's own Screen rows once it ships them. Run `./install.sh`
  again to update the rows.
- Fix a race in the relay test that failed about one run in four.

## 0.1.0 (2026-12-15)

- `omarchy-screen control`, `extend` and `present`, with a machine picker fed by
  the tailnet and `~/.ssh/config`.
- Menu rows under Trigger > Share > Screen.
- `install.sh` and `uninstall.sh`, with `--check` and `--dry-run`.
