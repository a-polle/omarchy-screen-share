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

## Speed between the machines

Measured on 2026-12-19 with `gliff-probe stream-bench` through an `ssh -L`
tunnel, 12 s per run, a scrolling terminal on the far screen, 3 runs per
setting. The 2012 MacBook Air sat on a café's 2.4 GHz Wi-Fi (1 to 7 Mbit/s
from home through Tailscale SSH), the Mac minis at home.

| Client from server | mirror 1080p 4:4:4 | mirror 4:2:0 | private 1366x768 | private 4:2:0 |
|---|---|---|---|---|
| MacBook Air from Mac mini 2018 | 15 fps, 20 gaps | 31 fps, 5 gaps | 43 fps, 6 gaps | 36 fps, 7 gaps |
| 11th-gen laptop from Mac mini 2018 | 28 fps, 7 gaps | 31 fps, 2 gaps | 53 fps, 3 gaps | 56 fps, 1 gap |
| MacBook Air from Mac mini 2012 (Ivy Bridge) | 16 fps, 27 gaps | 21 fps, 14 gaps | 21 fps, 16 gaps | 27 fps, 5 gaps |

A gap is a frame interval over 100 ms. What follows from it:

- A private screen sized to the window gives two to three times the frame
  rate of mirroring a 1920x1080 virtual screen into it. Even on the home
  network, mirroring the minis' headless output stayed near 32 fps, while a
  private screen reached 56.
- On a mirror, one 4:2:0 stream (`--low-bandwidth`) raised the frame rate in
  all six pairs measured more than once, by 1.1 to 2 times, most over slow
  links. Single runs between machines on the home network showed no
  difference, and one (the 11th-gen laptop from the Ivy Bridge mini) was 17 %
  slower. On a private screen it made no steady difference, so the kit sends
  4:2:0 only for mirrors larger than this screen, where the colour detail is
  lost in the shrinking anyway.
- Gliff's own adaptation keeps 4:4:4 and lowers the frame rate cap to 15 on a
  slow link. That is its stated choice (sharpness before frame rate).
- Ivy Bridge (i965) encodes 1080p 4:4:4 in 35 to 40 ms a frame and prints
  "Unrepairable overflow!" in CBR, which Gliff works around only on Haswell.
  An Ivy Bridge machine is a slow server whatever the link.
- A machine whose Hyprland runs on vkms (no GPU driver bound) gives no frames
  when mirrored, even with `--capture shm`, and 5 to 12 fps as a private
  screen on the CPU.
- stream-bench's latency figure is off by twice the clock offset when a clock
  is not synchronised (a machine 750 ms fast showed 1.5 s). Use it only
  between machines with NTP.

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
`control` has the same problem in a quieter form: every reopened tab keeps
streaming in the background. Opening a Mac mini from the café also streamed
the laptop's 2520x1680 screen over the same Wi-Fi. So each machine's window gets a config
directory of its own under `~/.local/state/omarchy/screen/gliff/`, kept
between runs, and only ever reopens that machine. A private window has a
directory apart from a mirrored one, since both can be open at once. A Gliff
may still run from the directory when the next one starts, so its links are
never taken down and made again: dead ones go, missing ones come, and a
wrong one is swapped by a rename.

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

**Ivy Bridge graphics cannot serve a big screen.** With the 2012 MacBook Air
serving a screen sized for the other laptop (extend, 2520x1680), `gliff-server`
0.5.1 on its GPU pipeline ground to a halt in four of five runs: its main
thread was in the kernel's `i915_request_wait_timeout` nearly every time it was
looked at, one run queued no frame for over twenty seconds, and it did not
react to SIGTERM or to the end of its stream for as long as it was left (20 s).
The picture on the other machine freezes, and the server's `gliff-N` screen
outlives it. With `GLIFF_VIDEO=cpu` the same run went through and stopped in
under a second. Serving its own 1366x768 screen on the GPU (the other laptop
controlling it) was fine. `gliff-probe` passes on this machine, so the probe
does not catch it. This is Gliff's to fix; here a stop waits three seconds for
the server, then kills it and removes the screen it made. That path was tried
both with the real stall (4.4 s, nothing left) and by freezing a healthy
server with SIGSTOP (3.5 s, nothing left).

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
