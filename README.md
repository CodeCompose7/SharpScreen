# SharpScreen

Use an Android tablet as a real second display for your Mac, over USB-C or Wi-Fi.

SharpScreen is a hard fork of [Side Screen](https://github.com/tranvuongquocdat/SideScreen)
by Tran Vuong Quoc Dat (MIT). It keeps everything Side Screen does (virtual display,
HiDPI, rotation, custom resolutions, up to 120 Hz, touch input, USB via `adb reverse`,
Wi-Fi pairing) and owns both ends of the stream, so the Mac host and the Android client
can change together.

## Download

Grab the Mac app (`SharpScreen-<version>.dmg`) and the Android app
(`SharpScreen-<version>.apk`) from [Releases](https://github.com/CodeCompose7/SharpScreen/releases).

- **Mac** (macOS 13+): open the DMG and drag SharpScreen to Applications. Builds are
  signed with a Developer ID and notarized by Apple. Grant Screen Recording when
  asked.
- **Android** (8+): enable "Install unknown apps" for your browser or file manager and
  open the APK.

### USB without ADB

Start streaming in USB mode and plug in the tablet. The Mac asks once whether to connect
that tablet without ADB; the tablet then switches into USB accessory mode (Android Open
Accessory), asks once whether SharpScreen should open, and connects by itself. No
developer options on the tablet and no `adb` on the Mac. The tablet stays in accessory
mode until the cable comes out (Android does not leave it for anything less), and the
next stream picks it up again. Unplug it once to use it as a normal USB device again.

Tablets you keep on ADB still work as before (Developer options > USB debugging on the
tablet, `adb` on the Mac). With several tablets plugged in, one streams at a time; pick
it in the menu or in Settings > Connection.

### Moving between networks

Pair a tablet over Wi-Fi once: when the Mac's address changes (home, office),
Reconnect finds it again, at an address that worked before or on the local
network, where the Mac announces itself while it streams over Wi-Fi. Networks
that block multicast work through the remembered addresses; pair again by code
only on a network the Mac has never been reached on.

### Smoother Wi-Fi

AirDrop, Handoff, Universal Control and iPhone Mirroring share the Mac's Wi-Fi through
AWDL, which takes the Mac off its channel about twice a second (~70-80 ms each); on
Wi-Fi the tablet then freezes briefly and catches up in a rush. The best fix is to set
your router's 5 GHz channel to **149** (44 in some countries), the channel AWDL uses:
the Mac then never has to leave it, and those features keep working. Measured here,
idle pings over 40 ms went from 7% to none and the longest display pause while
dragging from ~90 ms to ~35 ms. Otherwise turn those features off while streaming, or
run `sudo ifconfig awdl0 down` (macOS turns AWDL back on after a restart or when
AirDrop is used), connect the Mac by Ethernet, or use USB.

### Battery over USB

A Mac's USB-C port gives the tablet at most 15 W (5 V / 3 A), whatever charger the Mac
itself is on, and the tablet cannot fast-charge from it. A large OLED tablet streaming
white content at full brightness can need a little more than that, so it drains slowly
while plugged in. The cable is not the limit.

Measured on a Galaxy Tab S11 Ultra (14.6" OLED, 2960×1848) over USB 3 (5 Gbps), with
Samsung's battery protection holding the battery at 90%. Input power covers the tablet
until the load exceeds it; past that, the battery supplies the rest. About -10 mA is the
gauge's resting reading (no drain). Anything more negative is drain.

| Refresh | Brightness (0-255) | Screen content | Battery current | From the battery |
|---|---|---|---|---|
| 120 Hz | 255 (max) | white, moving | **-110 to -125 mA** | **0.48-0.55 W** (about 1% per hour) |
| 120 Hz | 230 | white, moving | -38 mA | 0.17 W |
| 120 Hz | 205 | white, moving | -28 mA | 0.12 W |
| 120 Hz | 180 | white, moving | -13 mA | none |
| 120 Hz | 128 | white, moving | -12 mA | none |
| 120 Hz | 255 | white, busy (64 Mbps) | -36 mA | 0.16 W |
| 120 Hz | 255 | white, still | -11 mA | none |
| 120 Hz | 255 | black, moving | -11 mA | none |
| 60 Hz | 255 | white, moving | -29 mA | 0.13 W |
| 60 Hz | 255 | white, busy (34 Mbps) | -10 mA | none |
| 60 Hz | 255 | black, busy | -12 mA | none |

Watts are current × the battery's 4.36 V. Readings within a few mA of -10 count as
none.

- **White at full brightness is the main cost.** The same moving screen in black, or
  white at brightness 180, does not drain.
- **120 Hz is the second factor.** Going to 60 Hz cut the full-brightness drain from about
  -120 mA (0.5 W) to -29 mA (0.13 W).
- **A still screen does not drain** even at full brightness: with no changes, the stream
  drops to a few frames per second.
- **Bitrate matters less than the panel.** The busy pattern's dark blocks cover about a
  third of the screen, so it lights less white than "moving" and drains less despite
  50-80× the bitrate.

To stay charged over USB, lower the brightness a notch (180 of 255 was enough), stream
at 60 Hz, or use dark mode on the Mac. If you want full brightness all day, stream over
Wi-Fi and charge the tablet from its own charger.

How it was measured (0.4.10, Mac on a 65 W charger), with
[`scripts/measure_usb_power.sh`](scripts/measure_usb_power.sh): a full-screen test
pattern on the SharpScreen display. "Moving" is one 240 px box moving every frame,
which keeps the stream at the full frame rate at under 1 Mbps; "busy" is 600 small
blocks moving across the screen. After 25 s to settle, `adb shell dumpsys battery` "current now" was sampled
every 2 s for 60 s. These figures show deficits only: when the input covers the load,
the battery is held at its protection limit, so the spare headroom does not show.
As a rough guide to the headroom: just before the battery reached 90%, a 120 Hz session
at full brightness (everyday content, not the test pattern) charged at +1.0 to +1.26 A,
about 4.4-5.5 W to spare.

## Goal

Pixel-sharp text without giving up smooth motion:

- **Moving content** (scrolling, video): hardware HEVC, as in Side Screen.
- **Still content**: changed regions re-sent losslessly (LZ4), so text and UI match the
  Mac pixel for pixel instead of carrying 4:2:0 video artifacts.

## Status

| Milestone | Scope | State |
|---|---|---|
| M0 | Fork, own identity (`io.sharpscreen.mac`, `io.sharpscreen.app`), baseline measurements | done ([measurements](docs/measurements.md)) |
| M1 | Lossless LZ4 tiles over HEVC on Mac and Android ([design](docs/design/M1-lossless-tiles.md)) | done in 0.2.0 |
| M2 | Tuning, separate tile capture, rotation support | planned |

## Build

Mac host (macOS 13+):

```bash
./scripts/build_mac.sh        # SharpScreen.app + DMG, ad-hoc signed
```

Android client (Android 8+, JDK 17+ and Android SDK 36):

```bash
cd AndroidClient
./gradlew installDebug        # installs io.sharpscreen.app.debug on the connected device
```

SharpScreen uses its own bundle id, package name, pairing scheme (`sharpscreen://`)
and log file (`/tmp/sharpscreen.log`), so it installs next to Side Screen. Both use
port 54321, so run one at a time.

## License

MIT. See [LICENSE](LICENSE); the original Side Screen copyright is kept.
