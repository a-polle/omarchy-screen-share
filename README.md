# omarchy-screen-share

Use another [Omarchy](https://omarchy.org) machine from the one you are sitting
at: work on its desktop as if you were there, borrow its display as an extra
monitor, or put your screen on it. From the same desk or from another country.

It is a thin layer over [Gliff](https://github.com/omacom/gliff), the remote
desktop that already ships with Omarchy. Gliff does the hard part. This adds
what is missing around it: commands, a machine picker, menu rows, and the
direction Gliff cannot do by itself (sending a screen *to* another machine).

| Command | What happens |
|---|---|
| `omarchy-screen control [machine]` | That machine's live desktop opens in a window here. Your keyboard, pointer and clipboard work on it. |
| `omarchy-screen extend [machine]` | That machine's display becomes one more monitor of this desktop. Run it again to give it back. |
| `omarchy-screen present [machine]` | This screen is shown, fullscreen, on that machine's display. Run it again to stop. |

Leave the machine out and a menu asks which one. **Screen Control** in the app
launcher opens that menu for `control`, and all three are in the Omarchy menu
under **Trigger > Share > Screen**. The rows hide once Omarchy ships its own
`omarchy-screen-control`, and never replace Omarchy's rows.

The menu offers the machines you have reached before that are online now, with
a last row for the others. Pick a new machine there once and it joins the
short list.

The rule for all three: you act from the machine you are at, and `machine` is
the other one. Only this machine connects out, over SSH. The other one never
has to reach back.

## Install

On each machine you want to act *from*:

```
git clone https://github.com/a-polle/omarchy-screen-share
cd omarchy-screen-share
./install.sh
```

That copies seven commands to `~/.local/bin`, adds the menu rows, between two
marker lines, to `~/.config/omarchy/extensions/omarchy-menu.jsonc` (a backup is
kept beside it), and puts Screen Control in the app launcher
(`~/.local/share/applications/omarchy-screen-control.desktop`).
`./install.sh --check` shows what is missing, `--dry-run` what would change,
and `./uninstall.sh` takes out exactly what was put in.

The machine you connect *to* needs nothing from this kit: only Omarchy with
Gliff, which it has.

## Set up once

On the machine you want to reach:

1. Allow SSH logins with a key: **Setup > Security > SSHD** in the Omarchy menu
   (`omarchy setup security sshd`), and authorize the key of the machine you
   will come from. Password logins are turned off by that setup, so the key has
   to be accepted.
2. Check from the other machine: `ssh <machine> true` must work without asking
   for anything.

## From anywhere

There is nothing local about the connection. Whatever name SSH can reach works,
so the question is only how the two machines find each other:

- **Tailscale** is the easy answer. Install it on both (**Install > Service >
  Tailscale**) and sign in to the same account. The picker then lists every
  Linux machine that is online on your tailnet, and it works the same from home
  Wi-Fi, a phone hotspot or a hotel. When the two cannot connect directly,
  Tailscale relays the traffic; that is slower, and still fine for working.
- **Any other SSH route** works too: a public address, a port forward, a jump
  host. Put it in `~/.ssh/config` as a `Host` and it shows up in the picker.

The machine you reach has to be on and awake. A suspended laptop cannot be
woken from far away. A locked one is fine for `control`: you get its lock
screen and unlock it there, as Gliff describes.

## Good to know

- **Control** mirrors the screen in use, so someone at that machine sees what
  you do. `--private` gives you a screen of your own there instead, and
  `--private --fullscreen` turns the machine you are at into one more monitor
  of the far one. A machine with no monitor plugged in gets a screen of its
  own anyway, sized to your window, so its picture is not shrunk to fit.
  `--mirror` mirrors it regardless. A mirrored screen larger than yours is
  sent with less colour detail (Gliff's `--low-bandwidth`), which it loses in
  the shrinking anyway, and moves up to twice as smoothly on a slow link.
  `OMARCHY_SCREEN_LOW_BANDWIDTH=1` asks for that always, `=0` never. While the
  pointer is over the picture, shortcuts go to the far machine too;
  Shift+Escape hands them back.
- **Present is not view-only.** Whoever sits at the far machine can use its
  keyboard and mouse on your desktop while you present.
- **Extend and present need the far machine unlocked**, since a window has to
  open there. You are told when it is locked.
- The far machine stays awake while it shows your screen, and Omarchy's red
  remote-session mark is lit on the machine being shown.
- Behind its last row, the picker lists every Linux machine it knows of,
  Omarchy or not. One without Gliff, or that does not accept your key, is
  refused with a message that says which. The machines reached before are
  listed in `~/.local/state/omarchy/screen/known`; take a line out to forget one.
- A machine cannot show a screen on one it is already controlling in a window:
  the two would end up inside each other.
- **Very old Intel graphics cannot serve a big screen.** A 2012 MacBook Air
  (Ivy Bridge) extending onto a HiDPI display froze the picture most of the
  time: Gliff's GPU encoder is overwhelmed at that size. Gliff's CPU encoder
  is not: put `export GLIFF_VIDEO=cpu` in a file in `~/.config/uwsm/env.d/` on
  the old machine and log in again. Being controlled, and being the extra
  monitor, are fine on such a machine, and a stop cleans up after a stalled
  server either way.
- Each private or extended screen claims a block of ten workspaces on the
  machine it belongs to, and Omarchy keeps the claim
  ([omarchy#18274](https://github.com/omacom/omarchy/issues/18274)). Gliff
  reuses its screen names, so this grows by one block, not one per session.

## How extend and present work

Gliff connects from the viewer to the machine being viewed. Extend and present
need the opposite: the screen lives here and has to be shown there. So a
`gliff-server` is started here, and its stream travels through one ordinary
`ssh` to the other machine, where a stock `gliff` shows it. For the length of
the session that `gliff` finds a stand-in `ssh` on its `PATH` that just relays
the stream it was handed. It runs with a config directory of its own, so it
neither reopens the machines you used last nor remembers this one. Stopping
closes the window there and removes the extra screen here.

The technique comes from [gliff#103](https://github.com/omacom/gliff/pull/103)
by Andrés Villagrán. `docs/notes.md` has what was measured and what differs.

## Tests

```
test/run
```

Plain bash with stubbed commands; no desktop needed.

## License

MIT. See `LICENSE` and `NOTICE`.
