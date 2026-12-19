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
- `control --private` no longer reuses a mirrored window of the same machine,
  and a plain `control` no longer reuses a private one.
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
