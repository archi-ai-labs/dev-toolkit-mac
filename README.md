# dev-toolkit-mac

*🇬🇧 English · 🇻🇳 [Tiếng Việt](README.vi.md)*

**Dev Tools** is one macOS menu bar app for everyday developer chores:

- **Status item:** CPU, RAM and your Claude quota at a glance; right-click for the dashboard.
- **Tools page** (⌃⌥T): JSON, timestamps, encode/decode (Base64, URL, JWT), generators, open ports, system info, a ⌘K command palette and a local vault.
- **Clipboard stack** (⌘⇧V): hold ⌘⇧ and press V to walk back through what you copied, release to paste.
- **Selection panel** (⌃⇧T T): select text anywhere, then translate it (Apple Translation offline, or Claude Haiku) or decode it.
- **NOW tab:** your NOW boards, open Claude sessions and quota for Claude, Cursor and Antigravity, served by the local NOW server in [`now/`](now/README.md).
- **Desktop widget** with CPU and RAM.

Everything is built from source on your Mac. There are no prebuilt downloads.

## Requirements

| | |
|---|---|
| Mac | Apple Silicon (arm64) |
| macOS | 26 or later (the translator uses the Translation framework) |
| Xcode | Full Xcode, not only the Command Line Tools: the build calls `xcodebuild` and `appintentsmetadataprocessor`. Open it once to accept the license. |
| Node.js | 18.10 or later, for the NOW server. nvm and Homebrew installs are both found. |
| Python 3 | The one that ships with Xcode is enough. |

## Install

1. Clone the repo somewhere it will stay. The NOW server runs from this folder, so moving or deleting it breaks the NOW tab until you build again.

   ```bash
   git clone https://github.com/archi-ai-labs/dev-toolkit-mac.git ~/Projects/dev-toolkit-mac
   ```

2. Optional but recommended: create a local signing certificate, once. Without it macOS forgets the Accessibility permission (needed for auto-paste) after every rebuild.

   ```bash
   ~/Projects/dev-toolkit-mac/devtools/macos/make-cert.sh
   ```

   It works offline and only adds a self-signed certificate named "dev-toolkit-mac local signing" to your login keychain.

3. Build and install:

   ```bash
   ~/Projects/dev-toolkit-mac/devtools/macos/build.sh
   ```

   The script runs the unit tests, builds `~/Applications/Dev Tools.app` with its widget, installs the NOW server as a LaunchAgent (`io.github.archi-ai-labs.now-dash`, port 4400), then launches the app. The icon appears in the menu bar.

   To use another port for NOW, run `NOW_PORT=4500 ./build.sh`.

## First run

- **Open:** ⌃⌥T, or click the menu bar icon.
- **Auto-paste** from the clipboard stack needs Accessibility. Grant it when the app asks, or in System Settings › Privacy & Security › Accessibility.
- **Translate with Claude Haiku** needs your Anthropic API key. Enter it in Dev Tools › Clip › Settings; it is stored in the macOS Keychain, never in a file. Only the text you select is sent to Anthropic. The Apple Translation engine works offline and needs no key.
- **Start at login:** right-click the menu bar icon and turn on "Open at Login".
- **Language:** English by default; switch to Vietnamese with the language button in the panel.

## Shortcuts

| Keys | What it does |
|---|---|
| ⌃⌥T | Open Dev Tools |
| ⌘K | Command palette (inside Dev Tools) |
| ⌘⇧V | Clipboard stack: hold ⌘⇧, press V to go back, release to paste |
| ⌃⇧T T | Translate or decode the selected text |

## Update

```bash
cd ~/Projects/dev-toolkit-mac && git pull && devtools/macos/build.sh
```

Run `build.sh` again after any change to the Swift sources, `devtools/index.html` or `now/public/styles.css`. The NOW server reads its own files live; restart it only after changing `now/src`:

```bash
launchctl kickstart -k gui/$(id -u)/io.github.archi-ai-labs.now-dash
```

## AI port

NOW also answers an OpenAI-style chat API on the same port (`127.0.0.1:4400`). Point another tool's base URL at `http://127.0.0.1:4400/v1`.

Each source is one of two kinds:

- **key** — OpenRouter (`OPENROUTER_API_KEY`, model `openrouter/free`), Groq (`GROQ_API_KEY`, models `openai/gpt-oss-120b`, `openai/gpt-oss-20b`, `qwen/qwen3.8-27b`) and Claude (`ANTHROPIC_API_KEY`, model `claude-haiku-5-5`). When you translate from Dev Tools, the app also hands the Keychain key to the port in memory. The secret is not written to a file. Groq is a port on this gate; Clip's translators stay on Apple, Haiku and OpenRouter.
- **local** — no key. The popover shows this node as **Ollama local**. It talks to `http://127.0.0.1:11434/v1`. Call a model as `local/<name>` (the name Ollama already has).

`GET /v1/models` lists models with a capability chosen ahead of time: `language`, `image`, or `video`. Filter with `?capability=image`. No image or video model is wired until you name its upstream id.

In the popover, AI port is two columns: nodes on the left, the port on the right. Drag a node onto the port, or press Plug in. A node that still needs a key has Enter key…. Add node… creates another port. `~/.now-dashboard/ai.json` still works; the shape is [`now/ai.example.json`](now/ai.example.json): `mode` is `key` or `local`, `adapter` is `openai` (any OpenAI-compatible port) or `anthropic`. Clip's Haiku and OpenRouter translators use this port. Apple Translation stays on the Mac.

## Uninstall

```bash
pkill -x DevTools; rm -rf ~/Applications/"Dev Tools.app"
```

```bash
launchctl bootout gui/$(id -u)/io.github.archi-ai-labs.now-dash; rm -f ~/Library/LaunchAgents/io.github.archi-ai-labs.now-dash.plist
```

If you created the signing certificate, delete "dev-toolkit-mac local signing" in Keychain Access › login. The API key is the "local.clipstack" item in the same keychain.

## Troubleshooting

- **`xcodebuild` or `appintentsmetadataprocessor` not found:** install full Xcode, then `sudo xcode-select -s /Applications/Xcode.app`.
- **The build stops at the tests:** a test failed; its output names the case. Nothing installed has been touched yet.
- **The NOW tab is empty:** check the server with `curl -s localhost:4400 >/dev/null && echo up`. If it is down, run `now/bin/install-service`, which also finds Node from nvm.
- **Auto-paste stopped after a rebuild:** you are building without the signing certificate. Run `make-cert.sh`, rebuild, and grant Accessibility one last time.

## Repo layout

| Folder | What it is |
|---|---|
| [`devtools/`](devtools/) | The Dev Tools app: `index.html` (the tools page) and `macos/` (Swift sources, `build.sh`) |
| [`now/`](now/README.md) | NOW: local Node server for the NOW tab and the `/now` Claude Code plugin |
| [`ministats/`](ministats/README.md) | Standalone CPU/RAM menu bar app, now merged into Dev Tools |
| `design-review/` | Design explorations and screenshots |
