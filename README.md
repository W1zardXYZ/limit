# Limit

Puts a pause between you and distracting apps and sites, on iPhone, iPad and Mac. An open app makes you breathe first and choose how long. When that time is over, a sunset slowly covers the page and suggests something else to do. A closed one (schedule, used-up limit, focus session) makes you tell your Gatekeeper why; it grants a short Pass or asks you to hold. Inspired by the feature set of Threshold, with its own name, code and artwork, and no hosted AI, account or subscription.

## Start it on the Mac

```
Mac/build.sh             # makes .build/Limit.app
```

Move `Limit.app` to Applications and open it. It lives in the menu bar and runs the server. Its window has the same screens as the iPhone app. Under This Mac, "Get a code" connects browsers and devices, and "Allow" lets Limit look at a browser's front tab, so it can cover guarded sites where the extension is missing or switched off.

Limit covers only the window it is about, so an app in the background never interrupts you. The cover can close or minimize that window, or quit its app. macOS asks once to allow closing and minimizing (Accessibility). Without that, Limit hides the app instead.

Needs Xcode with an Apple account, a free one is enough.

Only the server, without the app: `swift build -c release`, then `.build/release/limit-server`. It shows the first code in the terminal. Don't run both: the app uses a server that is already running.

Then in Dia: open `dia://extensions`, turn on Developer mode, "Load unpacked", choose the `Extension` folder. A welcome page asks for the code and sets up the rest. The same works in Chrome.

Every further browser profile, phone or tablet: "Add a device" in the settings of one that is connected shows a new code, valid for 10 minutes. Do this in every Dia profile, and turn on "Allow in Incognito" there, or that window is a way around it.

Other commands: `limit-server add <device>` (prints a key instead of using a code), `limit-server devices`, `limit-server remove <device>`.

| Variable | Default |
| --- | --- |
| `LIMIT_DATA` | `~/Library/Application Support/Limit Server` |
| `LIMIT_HOST`, `LIMIT_PORT` | `127.0.0.1`, `8430`. Use `0.0.0.0` so other devices can connect. |
| `LIMIT_MODEL_URL`, `LIMIT_MODEL`, `LIMIT_MODEL_KEY` | unset: Apple's on-device model, on a Mac |

## AI model

Choose under Gatekeeper, AI model. The iPhone has its own choice. The Mac app and the browsers share the one of the server, and a choice made there wins over the variables above: Apple's on-device model, or your own server (Ollama, LM Studio, or anything with an OpenAI-style `/v1/chat/completions`). The iPhone keeps its key in the Keychain, the server in a file only its own user can read. No device can read a saved key back, and it is dropped when the address changes. Nothing switches between them by itself. Strictness caps the length of a Pass in code, whatever the model answers.

## Rules on several devices

- Limits, insights, sessions, the Gatekeeper and its memory can be seen and changed on the iPhone, the Mac and in the browser. A change shows up on the others within about 5 seconds while they are open.
- A rule that is closing something right now can't be changed on any device.
- Without the server the browser keeps guarded sites closed, and the iPhone goes by what it last knew.

## Artwork and font

The landscape is drawn in code: `Extension/scene.*` and `Look/Scenery.swift`. The extension uses [Nunito](https://github.com/googlefonts/nunito) (SIL Open Font License, `Extension/Nunito-OFL.txt`), the apps use Apple's rounded system font.

## Schemes

| Scheme | Apple account | How apps are closed |
| --- | --- | --- |
| `Limit` | Free Personal Team | A Shortcuts automation per app runs "Guard App" when it opens. Easy to switch off, and it can't close an app that is already open. |
| `LimitScreenTime` | Paid Apple Developer Program | Apple's Screen Time shields, plus the browser extension for Safari. Not connected to the server yet. |
| `LimitMac` | Free Personal Team | A menu bar app covers guarded apps, and sites in browsers you allowed. Quitting it ends that. |
| `LimitMacFilter` | Paid Apple Developer Program | The same, plus a network filter that closes sites in every browser and app. |

Apple doesn't give the paid entitlements to Personal Teams. iPhone apps signed with one also expire after 7 days and have to be installed again.

## Layout

- `Shared/`: data model, the rules that decide what is open (`Gate.swift`), changes between devices (`Change.swift`), Screen Time enforcement
- `Screens/`: the screens of the iPhone, iPad and Mac app
- `Gatekeeper/`: prompts, verdicts and models
- `App/`: what only the iPhone and iPad have: pause, setup, connection, Shortcuts actions
- `Server/`: the server. Compiles `Shared/` and `Gatekeeper/`, so every device decides alike.
- `Extension/`: browser extension for Dia, Chrome and Safari
- `Extensions/`: Screen Time monitor, block screen and Safari wrapper
- `Mac/`: menu bar app with the cover, its build script and the network filter
- `Look/`: landscape, colors and the pause, shared by all apps
- `Tests/`: run with the `Limit` scheme

In debug builds, launch with `-sampleData` to look around without saving anything.
