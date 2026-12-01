# Pocket Surface

A multi-touch **Play Surface for iPhone** that plays Logic Pro, or anything that accepts MIDI.
It copies the layout and chord voicings of Logic Pro 13's Play Surface (the touch keyboard you get on an iPad through
Sidecar), so it works on iPhones that can't use Sidecar, including iOS 18.

<p align="center">
  <img src="docs/screenshots/keys-playing.png" alt="Keyboard and chord pads, with a G chord held" width="820">
</p>

It has two parts:

- **Pocket Surface**, the iPhone app (this repo, iOS 18+, landscape).
- **Pocket Bridge**, a tiny menu-bar app for your Mac. It receives the notes over a USB cable or Wi-Fi and shows up in
  Logic as a MIDI input called **Pocket Surface**. It exists because Apple's built-in Network MIDI adds random timing
  spread (see [Why a Mac helper](#why-a-mac-helper)). You can still use Network MIDI if you prefer to install nothing.

## Download

1. **Mac helper:** download `PocketBridge-<version>.dmg` from the [latest release](../../releases/latest) and drag
   *Pocket Bridge* to Applications. It is not notarized, so on first launch right-click it → **Open** (or run
   `xattr -dr com.apple.quarantine "/Applications/Pocket Bridge.app"`). A piano-keys icon appears in the menu bar; tick
   **Start at login** there if you like. Universal build (Apple silicon and Intel), macOS 13+.
2. **iPhone app:** it isn't on the App Store. Build it yourself with a free Apple ID, see [Run it](#run-it-on-your-iphone).

## What's in it

| Play Surface piece | Pocket Surface |
| --- | --- |
| Keyboard with 10-finger multi-touch | Yes. Octave ◀ ▶ buttons and a draggable 88-key overview |
| Top pad row **C5 … B5** | **Power chords** (root + fifth), exactly as Logic voices them |
| Minor and major chord pads | Voiced like Logic: every tone folded into the octave starting at C2 |
| **7 · Sus · Dim · Alt** | 7 = major 7th (major) / minor 7th (minor); Sus = sus2 (major) / sus4 (minor); Dim = diminished; Alt = augmented |
| Velocity, Mod, Pitch strips | Velocity = the level of a medium touch; Mod → CC1; Pitch bends and springs back |
| Sustain (+ lock) | Hold the button, or latch it with the lock |
| Poly Pitch | Via MPE: slide a finger sideways to bend only that note |
| Arpeggiator | Up / Down / Up-Down / Random, 1/8–1/32, 1–4 octaves, on a steady clock |
| Drum pads + Note Repeat | 4×4 GM layout; Repeat is off by default |

The chord voicings were measured by pressing every kind of pad in Logic Pro 13 and reading which keys lit up. The one
thing I couldn't read is what **Alt** does on minor pads.

<p align="center">
  <img src="docs/screenshots/pads.png" alt="Drum pads" width="49%">
  <img src="docs/screenshots/settings.png" alt="Connection settings" width="49%">
</p>

The dot beside **⋯** is green when notes have somewhere to go and red when they don't; after a few seconds of red a hint
tells you what to open.

## Velocity on a phone with no pressure sensor
iPhones can't measure force, so velocity is estimated from where you hit the key and how big your fingertip patch is.
This is the least certain part of the app: it needs a short calibration and it will not feel like a weighted keyboard.

- The **Velocity strip is the level**: the velocity of a medium touch. Finger size and key position then move each
  note up or down from that level by at most the **Touch range** (default ±30; set it to 0 for fixed velocity). Raising
  the strip always makes everything louder.
- **Note On is held back a fixed 12 ms** (Size sampling window) so the contact patch can grow; the largest size seen
  in that window is used. If the device reports no size for a tap, key position is used for that tap, never a guess.
- **Modes:** *Touch size*, *Key position*, *Position + size* (default), *Fixed*.
- **Calibrate touch size…** (⋯ → Velocity) opens a full-screen pad: tap softly 8+ times, then hard 8+ times, and
  **Apply** sets your soft/hard sizes from the medians. It is full-screen on purpose: a scrolling list delays and
  steals touches, which made an earlier in-list test pad miss taps.

### Fast playing
- **Minimum note length (default 40 ms):** the Note Off for a very fast tap is held back on a real-time queue so
  the note always sounds for a constant minimum, even if iOS delivers touch-down and touch-up together.
- **Quietest velocity (default 28):** a fast, light tap is never inaudible.
- **Auto-calibrate touch size (off by default):** learns soft/hard sizes while you play; it can make the same touch
  sound different over time, so prefer the manual calibration.
- **Slide between keys is off by default:** a tap that drifts slightly across a key edge no longer ends the note
  and starts another. Turn it on in ⋯ → Surface if you want glissandos (it needs a deliberate slide).

## Run it on your iPhone

You need Xcode and a free Apple ID (no paid developer account).

```bash
brew install xcodegen      # only needed if you change project.yml
open PocketSurface.xcodeproj
```

1. Select the **PocketSurface** target → *Signing & Capabilities* → choose your personal team. If signing
   complains, change the bundle identifier to something unique.
2. Plug in the iPhone, pick it as the run destination, press ▶︎.
3. On the phone: *Settings → General → VPN & Device Management* → trust your profile, and allow **Local Network**.
   Free-account builds expire after 7 days; just re-run from Xcode.

## Connect to Logic

Pick the output in **⋯ → Connection → Output**. Use one at a time or notes double.

### Recommended: Pocket Bridge (Mac helper)
1. Install and open Pocket Bridge on the Mac (see [Download](#download)), or build it with
   `./scripts/install-bridge.sh`.
2. Plug the iPhone into the Mac with a cable for the steadiest link (it is used automatically), or just stay on the
   same Wi-Fi. In the app leave **Output** on *Mac helper* and **Link** on *Automatic*.
3. In Logic the MIDI input is **Pocket Surface**.

### Alternative: Wi-Fi Network MIDI (nothing to install on the Mac)
1. iPhone and Mac on the same network.
2. Mac: **Audio MIDI Setup → Window → Show MIDI Studio → MIDI Network Setup**.
3. Create a Session (RTP-MIDI), tick *Enabled*, select the iPhone under *Directory*, click **Connect**.
4. Logic picks it up automatically.

### Why a Mac helper
Measured with a built-in 300-note self-test (notes sent exactly 60 ms apart by the phone, which keeps that spacing to
0.4 ms):

| Path | Notes arrived | Spread of the arrival gaps |
| --- | --- | --- |
| Pocket Bridge (USB or Wi-Fi) | 300 of 300 | 0.4–0.7 ms |
| Apple Network MIDI (Wi-Fi or USB) | 300 of 300 | 25–37 ms |

The spread with Network MIDI came from inside Apple's RTP-MIDI driver, not from the network (a USB cable pinged at
1.2 ms with 0.2 ms jitter, and Wi-Fi at about 107 ms with 65 ms jitter). Raising the peer *Latency* in Audio MIDI Setup
didn't remove it. Also learned the hard way: don't add a "keep-alive" signal to stop a phone's Wi-Fi radio sleeping;
it made the Mac drop about 3% of notes.

### Experimental (not offered in Settings)
- **USB MIDI source** and **Bluetooth MIDI** exist in the code behind the `-usb` / `-bt` launch switches. The Mac
  connects over Bluetooth but never subscribes to notes, and no notes arrive over the USB MIDI source, so neither works yet.

### Check your timing
**⋯ → Connection → Run timing test** sends 60 silent messages exactly 100 ms apart. For a note-loss check, launch
with `-selftest` (e.g. `xcrun devicectl device process launch --device <id> app.pocketsurface.PocketSurface --
-selftest`). It sends 300 fast notes through the normal path; a listener on the Mac should see 300 Note Ons and
300 Note Offs.

## Develop

```bash
xcodegen generate
xcodebuild -project PocketSurface.xcodeproj -scheme PocketSurface \
  -destination 'platform=iOS Simulator,name=iPhone 17' CODE_SIGNING_ALLOWED=NO test
./scripts/make-dmg.sh      # builds dist/PocketBridge-<version>.dmg
```

Layout: `PocketSurface/` (`MIDI/` CoreMIDI engine and transports, `Model/` music theory, velocity, playing state,
sequencer, `Touch/` UIKit multi-touch, `Views/` SwiftUI surface) and `PocketBridge/` (the Mac helper).
Deployment target iOS 18.0; landscape only. 25 unit tests.

## Notes and limits

- Built and tested on an iPhone SE (2nd generation) and the iOS 27 simulator. iOS 18 itself was not available to test on;
  the code only uses APIs available in iOS 18.
- The iOS Simulator cannot create CoreMIDI virtual sources, so real MIDI output must be verified on a device.
- The arpeggiator and Note Repeat run on a dedicated real-time queue; their tempo is set in the app (BPM), not synced
  to Logic.
- Pocket Bridge is ad-hoc signed, not notarized.
- Not affiliated with Apple. "Logic Pro", "Sidecar" and "iPhone" are Apple trademarks.

## Ideas

MIDI-clock sync for the arpeggiator, chord-track following, guitar/fret layout, a working Bluetooth MIDI path.

## License

MIT
