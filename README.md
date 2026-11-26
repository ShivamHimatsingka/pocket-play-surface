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
iPhones can't measure force, so velocity is estimated from:

- **Key position**: higher on the key = softer, lower = harder.
- **Touch size**: a harder tap flattens the fingertip so its contact patch grows. Note On is held back by a fixed
  few ms (default 6) to read the patch, so every note is delayed equally.
- **Position + size** (default) blends both. **Fixed** sends the Velocity-strip value.

Tune it in **⋯ → Velocity**; the test pad shows your measured radius and the resulting velocity.

### Fast playing
- **Minimum note length (default 40 ms):** the Note Off for a very fast tap is held back on a real-time queue so
  the note always sounds for a constant minimum, even if iOS delivers touch-down and touch-up together.
- **Quietest velocity (default 28):** a fast, light tap is never inaudible.
- **Auto-calibrate touch size:** learns your soft/hard contact sizes from your own playing.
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

Pick the transport in **⋯ → Connection → Output**. Use one at a time or notes will double.

### Wi-Fi (Network MIDI)
1. iPhone and Mac on the same network.
2. Mac: **Audio MIDI Setup → Window → Show MIDI Studio → MIDI Network Setup**.
3. Create a Session (RTP-MIDI), tick *Enabled*, select the iPhone under *Directory*, click **Connect**.
4. Logic picks it up automatically.

**Smoothing out jitter:** Wi-Fi adds random delay between notes. In MIDI Network Setup select the iPhone under
*Connected Peers* and raise **Latency** (40–60 ms is a good start). Every note then arrives a constant few ms
later instead of at random times. Lower it until you notice the delay.

> Don't add a "keep-alive" signal to stop the phone's Wi-Fi napping: I tried it, and measured that it made the
> Mac drop about 3% of notes (290 of 300) versus none without it.

### USB cable
A cable gives a very steady link: pinging the phone over USB averaged **1.2 ms with 0.2 ms jitter**, versus
**~107 ms with ~65 ms jitter** over Wi-Fi.

- **Network MIDI over the cable (recommended):** plug the phone in, then in MIDI Network Setup use **Add** to
  create a directory entry with the phone's USB address (find it with
  `dns-sd -G v6 <phone-name>.local`; it ends in `%en6` or similar), tick it, and connect. Keep Output on
  *Wi-Fi (Network MIDI)*; the name is historical, it rides whichever link the connection uses.
- **USB MIDI source (experimental):** Output = *USB cable* creates a CoreMIDI virtual source (this needs the
  `audio` background mode, which the project declares). On the Mac, enable the phone under **Audio Devices**.
  I could not get notes to arrive through this path on macOS 26, so treat it as unverified.

> Measured limits: the app itself sends notes with 0.4 ms deviation, and a wired link is steady, yet notes still
> reach the Mac with ~25–35 ms of spread. That spread sits inside Apple's RTP-MIDI driver, not in the app or the
> network. Raising the peer Latency did not remove it.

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
