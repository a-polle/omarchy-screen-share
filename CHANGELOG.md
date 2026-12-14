# Changelog

## Unreleased

- The menu rows have ids of their own (`trigger.share.screen-share.*`), so they
  no longer hide Omarchy's own Screen rows once it ships them. Run `./install.sh`
  again to update the rows.
- Fix a race in the relay test that failed about one run in four.

## 0.1.0 (2026-12-15)

- `omarchy-screen control`, `extend` and `present`, with a machine picker fed by
  the tailnet and `~/.ssh/config`.
- Menu rows under Trigger > Share > Screen.
- `install.sh` and `uninstall.sh`, with `--check` and `--dry-run`.
