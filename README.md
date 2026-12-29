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

## Run the server in a container

Then limits also hold and sync while the Mac sleeps. The image is `ghcr.io/w1zardxyz/limit`, for Intel and AMD:

```
docker run -d --name limit --restart unless-stopped -p 8430:8430 -e TZ=Etc/UTC -v /path/to/data:/data ghcr.io/w1zardxyz/limit
```

1. Set `TZ` to your time zone, schedules and daily limits follow it. The data folder has to belong to user and group 568, or add `--user` with another one.
2. The container's log shows a six-digit code for the first device.
3. In Limit on the Mac: This Mac, "Use another…", the address with port 8430, and the code. The Mac's rules and history are copied to a server that has none, and the Mac stops running its own.
4. Connect every browser and phone again with "Get a code": in the extension Devices, "Change server", on the iPhone Devices.
5. Under Gatekeeper, AI model, connect a model. The container has none of its own. Without a model everything works except check-ins, chat and passes from them. The Emergency Pass still works.

Away from home the server needs an https address, for example through a VPN or a reverse proxy. Set that up after the first device is connected. Without a scheme, Limit uses https for internet names and http for numeric addresses, names with a port and `.local`. Over http the device key can be read by others on the same network.

Everything is in the data folder. `state.json` holds rules and history, `log.jsonl` the log, `devices.json` hashes of the device keys, `model.json` the model and its key. To go back to an earlier version, use one of the `sha-…` tags instead of `latest`.

## AI model

Choose under Gatekeeper, AI model. A connected iPhone, the Mac app and the browsers share the one of the server, and a choice made there wins over the variables above: Apple's on-device model, OpenRouter with your own API key, or your own server (Ollama, LM Studio, or anything with an OpenAI-style `/v1/chat/completions`). The iPhone can also answer by itself with a model of its own. It keeps that key in the Keychain, the server in a file only its own user can read. No device can read a saved key back, and it is dropped when the address changes. Nothing switches between them by itself. Strictness caps the length of a Pass in code, whatever the model answers. The prompt the Gatekeeper starts with can be edited under Starting prompt. Questions that have nothing to do with your time are turned down in every version of it: the model marks them, and the refusal is written without the question.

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
