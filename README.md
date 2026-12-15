# Deramble

Dictation for the Mac menu bar. Hold a key, speak, let go, and your words appear at the cursor in whatever app you are using.

Speech is recognised on your Mac with NVIDIA's Parakeet model. Audio never leaves the machine and is never written to disk.

**Status:** early. Raw dictation is built. A personal dictionary, history and text cleanup are next.

## Requirements

- A Mac with Apple Silicon, on macOS 14 or later
- Xcode 26 or later, signed in with an Apple ID (a free one works)
- About 500 MB of disk space for the speech model

The Xcode command line tools alone can also build it, but the app comes out larger and macOS forgets its permissions after each build.

## Set up

1. In Xcode, open Settings, then Accounts, add your Apple ID, and choose Manage Certificates. Add an Apple Development certificate.
2. Run `./scripts/build-app.sh --install`.
3. Grant the two permissions the app asks for.

The speech model (about 480 MB) downloads from Hugging Face the first time, into `~/Library/Application Support/Deramble/models`.

## Use

Hold `§` (left of `1` on UK and ISO keyboards), speak, and let go. On keyboards without a `§` key the default is Caps Lock. You can choose another key in Settings.

Quick taps are ignored. `Shift` + `§` still types `±`.

## Permissions

| Permission | Why |
|---|---|
| Microphone | Records while you hold the key. The microphone opens as soon as the key goes down, so your first word is not cut off. If it was only a quick tap, the audio is thrown away. |
| Accessibility | Detects the hold key in any app, keeps its character out of your text, and pastes the result. It also reads the focused text field to check that the paste worked. |

## Development

```
./scripts/build-app.sh     # build/Deramble.app
./scripts/test.sh          # unit tests
build/Deramble.app/Contents/MacOS/Deramble --transcribe speech.wav   # speech engine only, 16 kHz mono
```

## Licence

MIT. Speech recognition uses [FluidAudio](https://github.com/FluidInference/FluidAudio) (Apache 2.0) and NVIDIA's Parakeet TDT 0.6B v3 (CC BY 4.0).
