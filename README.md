# Pocket Surface

A multi-touch **Play Surface for iPhone** that plays Logic Pro (or anything that accepts MIDI).
It copies the layout and chord voicings of Logic Pro 13's Play Surface, the keyboard you get on an iPad
through Sidecar, so it works on iPhones that can't use Sidecar, including iOS 18.

Nothing to install on the Mac. It sends **Network MIDI over Wi-Fi** or plain **USB**.

## What's in it

| Play Surface piece | Pocket Surface |
| --- | --- |
| Keyboard with 10-finger multi-touch | Yes. Octave ◀ ▶ buttons and a draggable 88-key overview |
| Top pad row **C5 … B5** | **Power chords** (root + fifth), exactly as Logic voices them |
| Minor and major chord pads | Voiced like Logic: every tone folded into the octave starting at C2 |
| **7 · Sus · Dim · Alt** | 7 = major 7th (major) / minor 7th (minor); Sus = sus2 (major) / sus4 (minor); Dim = diminished; Alt = augmented |
| Velocity, Mod, Pitch strips | Velocity = fixed value or ceiling; Mod → CC1; Pitch bends and springs back |
| Sustain (+ lock) | Hold the button, or latch it with the lock |
| Poly Pitch | Via MPE: slide a finger sideways to bend only that note |
| Arpeggiator | Up / Down / Up-Down / Random, 1/8–1/32, 1–4 octaves, on a steady clock |
| Drum pads + Note Repeat | 4×4 GM layout; Repeat is off by default |

The chord voicings were measured by pressing every kind of pad in Logic Pro 13 and reading which keys lit up.

### Velocity on a phone with no pressure sensor
iPhones can't measure force, so velocity is estimated from where you hit the key and how big your fingertip patch is.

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

## Run it (a free Apple ID is enough)

```bash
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
Apple's built-in Network MIDI adds random timing spread (about 25–35 ms, measured), even over a cable. Pocket Bridge
avoids it: the phone sends notes over a plain TCP link and the helper exposes them to Logic as a MIDI source.

1. On the Mac run `./scripts/install-bridge.sh`. It builds Pocket Bridge, installs it to `~/Applications`, and opens it
   (a small piano-keys icon in the menu bar). Add it to *System Settings → General → Login Items* to start at login.
2. Plug the iPhone into the Mac with a cable for the steadiest link (it is used automatically), or just stay on the
   same Wi-Fi. In the app leave **Output** on *Mac helper* and **Link** on *Automatic*.
3. In Logic the MIDI input is **Pocket Surface**.

Measured with the 300-note self-test: **300 of 300 notes arrived, with 0.4–0.7 ms deviation** between notes sent
exactly 60 ms apart (Network MIDI: 25–37 ms).

### Alternative: Wi-Fi Network MIDI (no Mac app)
1. iPhone and Mac on the same network.
2. Mac: **Audio MIDI Setup → Window → Show MIDI Studio → MIDI Network Setup**.
3. Create a Session (RTP-MIDI), tick *Enabled*, select the iPhone under *Directory*, click **Connect**.
4. Logic picks it up automatically.

Delivery is reliable (300 of 300), but timing wobbles by tens of ms. Don't add a "keep-alive" signal to fix that: I
measured it making the Mac drop ~3% of notes.

### Experimental (not offered in Settings)
- **USB MIDI source** and **Bluetooth MIDI** exist in the code behind the `-usb` / `-bt` launch switches. The Mac
  connects over Bluetooth but never subscribes to notes, and no notes arrive over the USB MIDI source, so neither works yet.

### Check your timing
**⋯ → Connection → Run timing test** sends 60 silent messages exactly 100 ms apart. Compare the arrival
spacing on the Mac for Wi-Fi vs USB.

For a note-loss check, launch with `-selftest` (e.g. `xcrun devicectl device process launch --device <id>
app.pocketsurface.PocketSurface -- -selftest`). It sends 300 fast notes through the normal path; a listener on
the Mac should see 300 Note Ons and 300 Note Offs.

## Develop

```bash
brew install xcodegen      # only needed if you change project.yml
xcodegen generate
xcodebuild -project PocketSurface.xcodeproj -scheme PocketSurface \
  -destination 'platform=iOS Simulator,name=iPhone 17' CODE_SIGNING_ALLOWED=NO test
```

Layout: `MIDI/` CoreMIDI engine · `Model/` music theory, velocity, playing state, sequencer · `Touch/` UIKit
multi-touch · `Views/` SwiftUI surface. Deployment target iOS 18.0; landscape only.

## Notes and limits

- The iOS Simulator cannot create CoreMIDI virtual sources, so MIDI output itself must be verified on a real device.
- The arpeggiator and Note Repeat run on a dedicated real-time queue; their tempo is set in the app (BPM), not synced
  to Logic.
- Not affiliated with Apple. "Logic Pro" and "Sidecar" are Apple trademarks.

## Ideas

Bluetooth LE MIDI, MIDI-clock sync for the arpeggiator, chord-track following, guitar/fret layout.

## License

MIT
