# Deramble

Dictation for the Mac menu bar. Hold a key, speak, let go, and your words appear at the cursor in whatever app you are using.

Speech is recognised on your Mac with NVIDIA's Parakeet model. Audio never leaves the machine and is never written to disk. A second model on your Mac, Gemma 4, tidies the text. You can use Claude Haiku instead with your own API key. Unless you choose that, nothing you say is sent anywhere.

**Status:** early. Dictation, a personal dictionary, snippets, history and cleanup are built.

## Requirements

- A Mac with Apple Silicon, on macOS 14 or later
- Xcode 26 or later, signed in with an Apple ID (a free one works)
- About 500 MB of disk space for the speech model, and 5.2 GB for the cleanup model if you want it
- 16 GB of memory or more for on-device cleanup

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

## Cleanup

Download the cleanup model under Settings, Cleanup. It removes fillers, fixes punctuation and follows corrections you say out loud:

| You say | You get |
|---|---|
| "Um, let's meet Tuesday, no, actually Wednesday" | Let's meet Wednesday. |
| "Use the blue one. No, scrap that. Use the green one." | Use the green one. |
| "Send me the report. And copy in finance. Okay, scrap the last bit." | Send me the report. |

Say only "scrap that" or "I didn't mean that" straight after a dictation and the last paste is undone.

Clear commands such as "okay, scrap that" are carried out by plain code, so they work even without a model. Sentences like "we should scrap that idea" are left alone.

The model uses about 5 GB of memory while you are dictating and unloads after 10 idle minutes.

### Using Claude instead

Choose Claude Haiku under Settings, Cleanup and add an Anthropic API key, which is kept in your keychain.

Each request sends Anthropic the text you spoke, your vocabulary list, the app's name and window title, any selected text, and up to 500 characters before the cursor. If Claude can't be reached, the on-device model takes over if you have downloaded it.

### Styles

If a model is slow or returns something that doesn't look like a tidy-up, its reply is ignored and your own words are pasted.

The style depends on the app: light punctuation in chat apps, paragraphs in email, lists in documents, and no cleanup in terminals and code editors. To change it for an app, add its bundle ID to `app-modes.json` with `raw`, `chat`, `email`, `document` or `prompt`.

## Dictionary and snippets

Choose Open Dictionary in the menu to find the files you can edit in any text editor. Changes apply from your next dictation.

`dictionary.json` fixes words the speech model gets wrong. Matching ignores capitals and only replaces whole words. The `vocabulary` list tells the cleanup step how to spell names and terms.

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
| Accessibility | Detects the hold key in any app, keeps its character out of your text, and pastes the result. It also reads the focused text field to check that the paste worked, add a space where one is needed, and give cleanup some context. |

## Development

```
./scripts/build-app.sh     # build/Deramble.app
./scripts/test.sh          # unit tests
build/Deramble.app/Contents/MacOS/Deramble --transcribe speech.wav   # speech engine only, 16 kHz mono
build/Deramble.app/Contents/MacOS/Deramble --check-cleanup evals/public/cases.json   # scores cleanup, add --claude to test Claude
```

## Licence

MIT. Speech recognition uses [FluidAudio](https://github.com/FluidInference/FluidAudio) (Apache 2.0) and NVIDIA's Parakeet TDT 0.6B v3 (CC BY 4.0). Cleanup uses [llama.cpp](https://github.com/ggml-org/llama.cpp) (MIT) and Google's Gemma 4 E4B (Apache 2.0).
