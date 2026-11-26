# Pocket Surface

A multi-touch **Play Surface for iPhone** that plays Logic Pro (or anything that accepts MIDI) wirelessly.
It copies the layout of Logic Pro 13's Play Surface, the keyboard you get on an iPad through Sidecar, so
it works on iPhones that can't use Sidecar, including iOS 18.

Nothing to install on the Mac. It uses Apple's built-in **Network MIDI**.

## What's in it

| Play Surface piece | Pocket Surface |
| --- | --- |
| Keyboard with 10-finger multi-touch | Yes, scrollable 88-key range via the mini keyboard in the top bar |
| Chord pads (notes / minor / major × 12) | Yes, with **7 · Sus · Dim · Alt** modifiers |
| Velocity, Mod, Pitch strips | Yes. Velocity sets the fixed value, or the ceiling in dynamic modes; Mod → CC1; Pitch → bend, springs back |
| Sustain (+ lock) | Yes, hold the button or latch it with the lock |
| Poly Pitch | Yes, via MPE: slide a finger sideways to bend only that note |
| Arpeggiator | Up / Down / Up-Down / Random, 1/8–1/32, 1–4 octaves |
| Drum pads + Note Repeat | Yes, 4×4 GM layout |

### Velocity on a phone with no pressure sensor
iPhones can't measure force, so Pocket Surface estimates it:

- **Key position**: higher on the key = softer, lower = harder.
- **Touch size**: a harder tap flattens the fingertip and its contact patch grows. The note is held back a few ms
  (default 10) to read the patch before sending Note On.
- **Position + size** (default) blends both. **Fixed** sends the Velocity-strip value.

Tune it in **⋯ → Velocity**; the test pad shows your measured radius and the resulting velocity.
iPads and Apple Pencil that report real force use that instead.

## Run it (free Apple ID is enough)

```bash
brew install xcodegen      # only needed if you change project.yml
open PocketSurface.xcodeproj
```

1. In Xcode select the **PocketSurface** target → *Signing & Capabilities* → choose your personal team.
   If signing complains, change the bundle identifier to something unique.
2. Plug in your iPhone, pick it as the run destination, press ▶︎.
3. On the phone: *Settings → General → VPN & Device Management* → trust your developer profile.
   Allow **Local Network** when the app asks. Free-account builds expire after 7 days; just re-run from Xcode.

## Connect to Logic

1. iPhone and Mac on the same Wi-Fi.
2. Mac: **Audio MIDI Setup → Window → Show MIDI Studio → MIDI Network Setup**.
3. Select the iPhone under *Directory* and click **Connect**.
4. Open Logic and arm a software-instrument track. The iPhone appears as a MIDI source automatically.

The Mac-side cost is the built-in CoreMIDI network driver, so there is no extra app and almost no CPU.

## Develop

```bash
xcodegen generate
xcodebuild -project PocketSurface.xcodeproj -scheme PocketSurface \
  -destination 'platform=iOS Simulator,name=iPhone 17' CODE_SIGNING_ALLOWED=NO test
```

Layout: `MIDI/` CoreMIDI engine · `Model/` music theory, velocity, playing state · `Touch/` UIKit multi-touch ·
`Views/` SwiftUI surface. Deployment target iOS 18.0; landscape only.

## Notes and limits

- The iOS Simulator cannot create CoreMIDI virtual sources, so MIDI output itself must be verified on a real device
  (the engine tolerates this and keeps working).
- Logic's exact chord-pad voicings aren't documented; the modifier voicings here are a close approximation.
- Not affiliated with Apple. "Logic Pro" and "Sidecar" are Apple trademarks.

## Ideas

Bluetooth LE MIDI as an alternative transport, MIDI-clock sync for the arpeggiator, chord-track following,
guitar/fret layout, per-pad drum mapping.

## License

MIT
