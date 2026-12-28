# Limit

Puts a pause between you and distracting apps and sites, on iPhone, iPad and Mac. An open app makes you breathe first and choose how long. When that time is over, a sunset slowly covers the page and suggests something else to do. A closed one (schedule, used-up limit, focus session) makes you tell your Gatekeeper why; it grants a short Pass or asks you to hold. Inspired by the feature set of Threshold, with its own name, code and artwork, and no hosted AI, account or subscription.

## Start it on the Mac

```
swift build -c release
.build/release/limit-server             # http://127.0.0.1:8430
```

The first time, it shows a six-digit code. Then in Dia: open `dia://extensions`, turn on Developer mode, "Load unpacked", choose the `Extension` folder. A welcome page asks for the code and sets up the rest. The same works in Chrome.

Every further browser profile, phone or tablet: "Add a device" in the settings of one that is connected shows a new code, valid for 10 minutes. Do this in every Dia profile, and turn on "Allow in Incognito" there, or that window is a way around it.

Other commands: `limit-server add <device>` (prints a key instead of using a code), `limit-server devices`, `limit-server remove <device>`.

| Variable | Default |
| --- | --- |
| `LIMIT_DATA` | `~/Library/Application Support/Limit Server` |
| `LIMIT_HOST`, `LIMIT_PORT` | `127.0.0.1`, `8430`. Use `0.0.0.0` so other devices can connect. |
| `LIMIT_MODEL_URL`, `LIMIT_MODEL`, `LIMIT_MODEL_KEY` | unset: Apple's on-device model, on a Mac |

## AI model

On the iPhone, choose under Gatekeeper, AI model: Apple's on-device model, or your own server (Ollama, LM Studio, or anything with an OpenAI-style `/v1/chat/completions`). Keys are kept in the Keychain. Nothing switches between them by itself. Strictness caps the length of a Pass in code, whatever the model answers.

## Rules on several devices

- Rules, passes, chosen time and time used are the same everywhere. The model choice stays on each device.
- A rule that is closing something right now can't be changed on any device.
- Without the server the browser keeps guarded sites closed, and the iPhone goes by what it last knew.

## Artwork and font

The landscape is drawn in code: `Extension/scene.*` and `App/Components/Scenery.swift`. The extension uses [Nunito](https://github.com/googlefonts/nunito) (SIL Open Font License, `Extension/Nunito-OFL.txt`), the apps use Apple's rounded system font.

## Schemes

| Scheme | Apple account | How apps are closed |
| --- | --- | --- |
| `Limit` | Free Personal Team | A Shortcuts automation per app runs "Guard App" when it opens. Easy to switch off, and it can't close an app that is already open. |
| `LimitScreenTime` | Paid Apple Developer Program | Apple's Screen Time shields, plus the browser extension for Safari. Not connected to the server yet. |
| `LimitMac` | Paid Apple Developer Program | A network filter that closes sites in every browser and app. |

Apple doesn't give these entitlements to Personal Teams. Apps signed with one also expire after 7 days and have to be installed again.

## Layout

- `Shared/`: data model, the rules that decide what is open (`Gate.swift`), changes between devices (`Change.swift`), Screen Time enforcement
- `App/`: iPhone and iPad screens, Gatekeeper, Shortcuts actions
- `Server/`: the server. Compiles `Shared/` and `App/Gatekeeper`, so every device decides alike.
- `Extension/`: browser extension for Dia, Chrome and Safari
- `Extensions/`: Screen Time monitor, block screen and Safari wrapper
- `Mac/`: network filter and its setup app
- `Tests/`: run with the `Limit` scheme

In debug builds, launch with `-sampleData` to look around without saving anything.
