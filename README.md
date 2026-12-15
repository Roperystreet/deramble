# Deramble

Dictation for the Mac menu bar. Hold a key, speak, let go, and your words appear at the cursor in whatever app you are using.

Speech is recognised on your Mac with NVIDIA's Parakeet model. Audio never leaves the machine and is never written to disk.

**Status:** early. Dictation, a personal dictionary, snippets and history are built. Text cleanup (removing fillers and false starts) is next.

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

If your Mac is set to use a Bluetooth microphone, Deramble uses the built-in one instead, because Bluetooth microphones start slowly and miss the first words. You can choose a microphone in Settings.

Quick taps are ignored. `Shift` + `§` still types `±`.

`Ctrl` + `Option` + `V` pastes your last dictation again.

## Dictionary and snippets

Choose Open Dictionary in the menu to find two files you can edit in any text editor. Changes apply from your next dictation.

`dictionary.json` fixes words the speech model gets wrong. Matching ignores capitals and only replaces whole words. The `vocabulary` list is saved for the cleanup step and does nothing yet.

```json
{
  "replacements": { "git hub": "GitHub" },
  "vocabulary": ["GitHub", "Parakeet"]
}
```

`snippets.json` swaps a spoken phrase for longer text. It only works when the phrase is all you say.

```json
{ "insert email": "me@example.com" }
```

## History

The text of your dictations is kept for 14 days in a file only your user account can read. You can change that, turn it off or delete everything under Settings, Privacy. Audio is never saved.

Dictionary, snippets and history are stored in `~/Library/Application Support/Deramble`.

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
