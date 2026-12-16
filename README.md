# Deramble

Dictation for the Mac menu bar. Hold a key, speak, let go, and your words appear at the cursor in whatever app you are using.

![Animated demo: one day of dictating on a packed train, in an office with no Wi-Fi, in a noisy café, at home while someone talks, and quietly in bed](docs/demo.gif)

*An animation, sped up, but the typed text is real. Each line was spoken by an AI voice, mixed with that scene's noise and run through Deramble offline on an M1 Pro, with the light cleanup model.*

Speech is recognised on your Mac with Parakeet Ultra. Audio never leaves the machine and is never written to disk. A second model on your Mac tidies the text. You can use Claude Haiku instead with your own API key. Unless you choose that, nothing you say is sent anywhere.

**Status:** early. Dictation, a personal dictionary, snippets, history and cleanup are built.

## Requirements

- A Mac with Apple Silicon, on macOS 14 or later
- Xcode 26 or later, signed in with an Apple ID (a free one works)
- About 650 MB of disk space for the speech model
- For on-device cleanup, another 640 MB for the light model, or 5.2 GB and at least 16 GB of memory for the full one

The Xcode command line tools alone can also build it, but the app comes out larger and macOS forgets its permissions after each build.

## Set up

1. In Xcode, open Settings, then Accounts, add your Apple ID, and choose Manage Certificates. Add an Apple Development certificate.
2. Run `./scripts/build-app.sh --install`.
3. Grant the two permissions the app asks for.

The speech model (about 630 MB) downloads from Hugging Face the first time, into `~/Library/Application Support/Deramble/models`.

## Use

Hold `§` (left of `1` on UK and ISO keyboards), speak, and let go. On keyboards without a `§` key the default is Caps Lock. You can choose another key in Settings.

If your Mac is set to use a Bluetooth microphone, Deramble uses the built-in one instead, because Bluetooth microphones start slowly and miss the first words. You can choose a microphone in Settings.

Quick taps are ignored. `Shift` + `§` still types `±`.

`Ctrl` + `Option` + `V` pastes your last dictation again.

## Cleanup

Choose and download a cleanup model under Settings, Cleanup. It removes fillers, fixes punctuation and follows corrections you say out loud:

| You say | You get |
|---|---|
| "Um, let's meet Tuesday, no, actually Wednesday" | Let's meet Wednesday. |
| "Use the blue one. No, scrap that. Use the green one." | Use the green one. |
| "Send me the report. And copy in finance. Okay, scrap the last bit." | Send me the report. |

Say only "scrap that" or "I didn't mean that" straight after a dictation and the last paste is undone.

Clear commands such as "okay, scrap that" are carried out by plain code, so they work even without a model. Sentences like "we should scrap that idea" are left alone.

### Full or light

| | Full | Light |
|---|---|---|
| Model | Gemma 4 E4B | Cleanup 1 by Spokenly |
| Download | 5.2 GB | 640 MB |
| Memory while dictating | about 6 GB | about 1.3 GB |
| Typical time to tidy (M1 Pro) | 0.6 s | 0.1 s |
| Test dictations passed | 84 of 91 | 83 of 91 |

They do about as well on short, clear dictation. Light is less careful with names, rambling sentences and sentences broken up by long pauses. It can't follow instructions, so code handles fillers, "new line", numbered lists and currency around it. That code was written with most of these tests in view, so expect the gap to be a little wider in real use.

Either model unloads after 10 idle minutes.

### Using Claude instead

Choose Claude Haiku under Settings, Cleanup and add an Anthropic API key, which is kept in your keychain.

Each request sends Anthropic the text you spoke, your vocabulary list, the app's name and window title, any selected text, and up to 500 characters before the cursor. If Claude can't be reached, a model on your Mac takes over if you have downloaded one.

### Styles

If a model is slow or returns something that doesn't look like a tidy-up, its reply is ignored and your own words are pasted.

The style depends on the app: light punctuation in chat apps, paragraphs in email, lists in documents, and no cleanup in terminals and code editors. To change it for an app, add its bundle ID to `app-modes.json` with `raw`, `chat`, `email`, `document` or `prompt`.

## Dictionary and snippets

Choose Open Dictionary in the menu to find the files you can edit in any text editor. Changes apply from your next dictation.

`dictionary.json` fixes words the speech model gets wrong. Matching ignores capitals and only replaces whole words. Deramble listens out for the words in `vocabulary` and leans towards them when a sound is unclear.

To fill it quickly, open Settings, Words. Paste some messages, choose text files or use your Claude Code chats, and pick from the names and terms it suggests. Everything is read on your Mac, and only the words you approve are kept.

If a name still comes out wrong, add the wrong version to `replacements`.

```json
{
  "replacements": { "git hub": "GitHub" },
  "vocabulary": ["GitHub", "Parakeet"]
}
```

### Symbols

Say "slash", "backslash", "underscore" or "hashtag" between or before words, and "dot" before a common ending such as "com" or "md":

| You say | You get |
|---|---|
| "Run slash review" | Run /review |
| "A coat and slash or an umbrella" | A coat and/or an umbrella |
| "docs slash api slash readme dot md" | docs/api/readme.md |

"Slash prices" and "add a slash" are left as words. This works in every app, including terminals.

### Snippets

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
build/Deramble.app/Contents/MacOS/Deramble --suggest-words notes.txt   # lists names and terms found in your writing
build/Deramble.app/Contents/MacOS/Deramble --check-cleanup evals/public/cases.json   # scores cleanup, add --light or --claude to test those
```

## Licence

MIT. Speech recognition uses [FluidAudio](https://github.com/FluidInference/FluidAudio) (Apache 2.0) and [Parakeet Ultra](https://huggingface.co/FluidInference/parakeet-ultra-coreml), Moondream's retraining of NVIDIA's Parakeet TDT 0.6B v3 (CC BY 4.0). Cleanup uses [llama.cpp](https://github.com/ggml-org/llama.cpp) (MIT) with Google's Gemma 4 E4B (Apache 2.0) or [Cleanup 1](https://huggingface.co/spokenly/cleanup-1) by Spokenly (Apache 2.0).
