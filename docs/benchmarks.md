# Benchmarks

> Historical notes from the former virtual-display implementation.

What ScreenCrop costs while it runs, measured on one machine.

## Setup

- MacBook Pro 14-inch, M4 Max (16 CPU cores, 40 GPU cores), macOS 26.6.2.
- Built-in screen only, crop area 1300 × 982 points (2600 × 1964 pixels).
- Charger connected.
- Each phase runs for 60 seconds and reports averages of 2-second samples.

`scripts/bench.sh` takes the samples:

| Column | Source |
|---|---|
| CPU % | `top`, share of one core (100% = one full core) |
| GPU % | `ioreg`, `IOAccelerator` "Device Utilization %" |
| Memory | `top`, resident memory at the end of the phase |
| System W | `ioreg`, `AppleSmartBattery` `PowerTelemetryData.SystemLoad` |

The System W column was not usable on the charger. It jumped between about
11 W and 85 W when the battery started or stopped charging, so the tables
leave it out.

## Desktop use

Hand-driven: idle desktop, then dragging windows and scrolling. Queue depth 5,
cursor fence polled at 120 Hz.

| Phase | ScreenCrop CPU | WindowServer CPU | WindowServer memory |
|---|---|---|---|
| Crop off, idle | — | 2.6% | 1084 MB |
| Crop on, idle | 0.7% | 4.8% | 1240 MB |
| Crop off, motion | — | 27.6% | 1088 MB |
| Crop on, motion | 2.4% | 40.3% | 1240 MB |

When idle, the crop costs about 3% of one core. ScreenCaptureKit sends a frame
only when the screen changes. During motion it costs about 15% of one core.
The motion was by hand, so treat that number as rough.

## Factorio, round 1

Factorio in full screen on the virtual display, same save, no input. Queue
depth 3, cursor fence polled at 120 Hz, virtual display at 60 Hz in every
phase.

| Phase | Capture | GPU % | WindowServer CPU | ScreenCrop CPU | WindowServer memory |
|---|---|---|---|---|---|
| Crop off | — | 22 | 11.0% | — | 608 MB |
| hidpi-60 | 2600 × 1964, 60 fps | 40 | 47.2% | 4.1% | 1258 MB |
| hidpi-30 | 2600 × 1964, 30 fps | 33 | 48.1% | 3.1% | 1258 MB |
| lowres-60 | 1300 × 982, 60 fps | 24 | 52.6% | 4.7% | 968 MB |
| lowres-30 | 1300 × 982, 30 fps | 21 | 49.1% | 3.2% | 948 MB |

## Factorio, round 2

Same save. Queue depth 3, event-based cursor fence. In the 30 Hz phases the
virtual display itself ran at 30 Hz, and Factorio ran at half speed, so those
two rows do not compare with the others.

| Phase | Capture | Display | GPU % | WindowServer CPU | ScreenCrop CPU | WindowServer memory |
|---|---|---|---|---|---|---|
| Crop off | — | — | 22 | 10.9% | — | 833 MB |
| hidpi-60 | 2600 × 1964, 60 fps | 60 Hz | 37 | 48.8% | 4.2% | 1232 MB |
| capture-1fps | 2600 × 1964, 1 fps | 60 Hz | 27 | 30.3% | 0.0% | 1225 MB |
| lowres-60 | 1300 × 982, 60 fps | 60 Hz | 24 | 50.6% | 4.1% | 948 MB |
| hidpi-30 | 2600 × 1964, 30 fps | 30 Hz | 21 | 39.9% | 2.7% | 1255 MB |
| lowres-30 | 1300 × 982, 30 fps | 30 Hz | 17 | 34.5% | 1.8% | 944 MB |

## Other apps that redraw all the time

A hot laptop during normal desktop use led to this check. Same machine, on
the charger, many apps open. Each row averages 2-second `top` samples over
20 to 30 seconds, with no input.

| State | WindowServer CPU | ScreenCrop CPU |
|---|---|---|
| Crop on, 60 fps, all apps open | 52–60% | 7% |
| Crop on, 30 fps | 50% | 4% |
| Crop on, 15 fps | 48% | 2% |
| Crop off, all apps open | 38–40% | — |
| Crop off, all apps hidden except the terminal | 2.8% | — |
| Crop off, only Notes shown | 31.6% | — |
| Crop off, Notes and Docker Desktop closed | 4.4% | — |
| Crop on, Notes and Docker Desktop closed | 6.9% | 0.5% |

Findings:

- Notes kept WindowServer busy all the time. The open note had only a table
  of text and links, no GIF or video. Each of the other 15 open apps, shown
  alone, kept WindowServer at 1.9–5.6%.
- The crop makes such redraws more expensive. Each redraw on the virtual
  display causes a full-frame capture and a composite on the built-in
  screen. With Notes open, the crop cost about 25 points of one core. With
  Notes closed, it cost about 3 points, the same as the idle desktop above.
- A lower capture frame rate barely helped. 60 to 15 fps saved about 7
  points of WindowServer.
- The Docker Desktop VM (`com.apple.Virtualization`) used about 34% of one
  core by itself. It has no window, so it does not add to the crop cost, but
  it adds heat.

When the laptop gets hot with the crop on, look at WindowServer in Activity
Monitor first. If it is high on a calm desktop, hide apps one at a time
until it drops. The app that brings it back is the cause.

## Conclusions

- During a game, the crop costs WindowServer about 38 points of one core.
  About half comes from the virtual display running at 60 Hz (capture-1fps
  still costs 19 points). The other half comes from the capture.
- The WindowServer cost is per frame, not per pixel. Low resolution and a
  30 fps capture barely change it.
- The default mode costs about 15 points of GPU and 400 MB of WindowServer
  memory. Low resolution brings the GPU back to the uncropped level and saves
  about 285 MB, but text looks soft. It was tried and removed.
- A 30 Hz virtual display halves the cost, but games that tie their
  simulation to the refresh rate, such as Factorio, run at half speed. It was
  tried and removed. The frame rate setting changes only the capture.
- ScreenCrop itself uses about 4% of one core at 60 fps, for its per-frame
  work. The cursor fence was not a measurable part of it.
- A queue depth of 3 saved about 40 MB but made scrolling and cursor movement
  stutter. The queue depth is 5.

## Running a benchmark

```bash
scripts/bench.sh 60 my-label
```

Run it once with the crop on and once with it off, doing the same thing in
both runs. For power numbers, unplug the charger.
