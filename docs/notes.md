# Notes

What was measured while building this, and why the code is the way it is.
Tested on Omarchy 4.6.1, Hyprland 0.57.2 and Gliff 0.5.1, between a 2012
MacBook Air (Ivy Bridge, 1366x768) and an 11th-gen Intel laptop (2520x1680 at
scale 2), December 2026.

## Results

| Check | Result |
|---|---|
| control: live desktop in a window, pointer and keys arrive there | pass |
| control again: focuses the window, no second session | pass |
| control `--private --fullscreen`: this display becomes the far machine's monitor | pass |
| extend: far display becomes a monitor here, at the far display's size and scale | pass, about 1 s to appear |
| present: this screen fullscreen on the far display | pass |
| stop (run again, `--stop`, or close the window there) | pass: no `gliff-N` output, no process, no temp directory on either side; about 0.5 s |
| far machine's own Gliff config after extend or present | untouched |
| remote-session mark in the bar while a screen is served | lit |
| window tagged `noidle` reports `inhibitingIdle` | yes |
| unreachable host, unknown option, option-shaped machine name | refused with a message |
| extend onto a machine that is open in a window here | refused |
| all of the above across Tailscale's relay (no direct path, about 65 ms) | pass |
| far machine locked (extend, present) | covered by test with a stub, not tried live |
| unlocking a locked machine through control | not tried; Gliff's README says it works |
| five minutes of extend with nobody touching the far machine | not tried; rests on the `noidle` result above |

## Findings

**Gliff asks `ssh -G` before it connects.** Since 0.4.2 the client runs
`ssh -G -- <host>` first, to see how host keys are checked. A stand-in `ssh`
that treats every call as the connection takes that question for the session:
the stream is swallowed, no output is created, and the window waits forever.
Tried with the shim as written in gliff#103: it hangs against 0.5.1. The shim
here answers `-G` with nothing and exits, and relays only on the second call.

**Gliff reopens last time's machines with this time's flags** (gliff#149). A
`gliff --headless <name>` started to show a pushed screen would also reconnect
every machine that was open before, as private screens. It is therefore given
an `XDG_CONFIG_HOME` that mirrors the real one, by symlinks, without `gliff/`.
The theme is unaffected: Gliff reads it from `~/.local/state/omarchy`.

**A second `gliff <host>` is a second session.** Gliff does not hand a host to
a running instance, so `control` looks for a window that already shows the
machine (by title, or by the ssh session a background tab holds) and focuses it.

**Nothing keeps a machine awake while it is a screen.** Gliff does not inhibit
idle. Omarchy has a `noidle` window tag for this, and tagging the window makes
Hyprland report it as inhibiting idle.

**Over SSH there is no session environment.** `HYPRLAND_INSTANCE_SIGNATURE` and
`WAYLAND_DISPLAY` are not set in an ssh command, so the remote script finds the
newest instance that answers under `$XDG_RUNTIME_DIR/hypr` and reads the
display name from its lock file.

**Stopping in order matters.** Cutting the ssh leaves the window on the other
machine until its SSH server notices: 5 to 19 seconds were measured through
Tailscale SSH. So a stop ends `gliff-server` first. ssh then sees the stream
end and passes that on, the stand-in `ssh` there closes the window, and the
real ssh returns by itself; only if it has not within four seconds is it
ended. Measured that way, the window is gone when the stop command returns,
about half a second after it was given. The unit runs with `KillMode=mixed` so
that systemd signals only the relay and leaves this order to it.

**On Ivy Bridge graphics the server can stall.** With the 2012 MacBook Air
serving (extend onto the other laptop, 2520x1680), `gliff-server` 0.5.1 stopped
sending frames in three of four runs: its main thread sat in the kernel's
`i915_request_wait_timeout` and stayed there, deaf to SIGTERM and to the end of
its stream. The picture on the other machine freezes, and the server's
`gliff-N` screen outlives it. In one run this followed the server scaling the
stream down for a slow link. With `GLIFF_VIDEO=cpu` the same runs went through
and stopped in under a second. `gliff-probe` passes on this machine, so the
probe does not catch it. This is Gliff's to fix; here a stop waits three
seconds for the server, then kills it and removes the screen it made (tried
for real by freezing the server with SIGSTOP: the stop took 3.5 s and left
nothing).

**Headless output names cost workspaces.** Each new output name gets a block of
ten workspaces in `~/.local/state/omarchy/monitors/workspaces`, and the row
stays (omarchy#18274). Gliff 0.5 names its outputs `gliff-N` and reuses them,
so each machine gains one row, not one per session.

## Not done

- View-only presenting: Gliff has no such mode.
- Choosing the side the extra monitor sits on: it lands to the right. Gliff#102
  would allow a choice.
- A pairing command. Omarchy's SSH setup turns off password logins, so there is
  no safe way to push a key from here; the key has to be authorized there.
- Once Gliff has `--stdio` and `--fullscreen` (gliff#101), the stand-in `ssh`
  can go.
