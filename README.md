# Dev Tools

*🇬🇧 English · 🇻🇳 [Tiếng Việt](README.vi.md)*

**Dev Tools** is one macOS menu bar app for everyday developer chores:

- **Status item:** CPU, RAM and your Claude quota at a glance; right-click for the dashboard.
- **Tools page** (⌃⌥T): JSON, timestamps, encode/decode (Base64, URL, JWT), generators, open ports, system info, a ⌘K command palette and a local vault.
- **Clipboard stack** (⌘⇧V): hold ⌘⇧ and press V to walk back through what you copied, release to paste.
- **Selection panel** (⌃⇧T T): select text anywhere, then translate it (Apple Translation offline, or Claude Haiku) or decode it.
- **NOW tab:** your NOW boards, open Claude sessions and quota for Claude, Cursor and Antigravity, served by the local NOW server in [`now/`](now/README.md).
- **Desktop widget** with CPU and RAM.

## Install

```bash
curl -fsSL https://raw.githubusercontent.com/archi-ai-labs/dev-toolkit-mac/main/get.sh | zsh
```

It needs a Mac with Apple Silicon and macOS 26 or later. No Xcode, no password.

[`get.sh`](get.sh) downloads the newest release, checks its checksum and that it is signed with this project's certificate, puts **Dev Tools** in `~/Applications` and opens it. The app is not notarized by Apple, so use the command instead of downloading the zip in a browser: macOS blocks that copy until you allow it in System Settings › Privacy & Security.

The NOW server comes with the app and is off. It is the part behind the AI tab, the AI port, MCP, and translating with Claude Haiku or OpenRouter. To turn it on in Settings › General you need [Node.js](https://nodejs.org) 18.10 or later.

## What it puts on your Mac

Settings › About lists this with what is there right now, and has the button to remove it.

| What | Name you may see | When |
|---|---|---|
| The app and its widget | Dev Tools in `~/Applications`; DevTools in Activity Monitor | On install |
| NOW server | Dev Tools NOW Server in Login Items; `node` in Activity Monitor; LaunchAgent `io.github.archi-ai-labs.now-dash` | When you turn it on |
| Mac Health readings | Dev Tools Mac Health in Login Items; LaunchAgent `local.devtools.mac-health`, the `mac-health` command in `~/.local/bin`, a log in `~/Library/Logs` | When you turn on automatic readings |
| Data | `~/Library/Application Support/Dev Tools`, `~/.now-dashboard` | As you use it |
| API keys and secret Vault items | Keychain items starting with “Dev Tools” | When you save one |

macOS shows “can run in the background” once for each of the two services, when you turn it on.

Once a day the downloaded app asks GitHub for the list of releases, to offer an update. Nothing about your Mac is sent.

## First run

The panel opens by itself. The first time, it opens on **Settings › General**, where you grant the permissions and can turn on "Open when the Mac starts".

- **Accessibility:** paste for you and read the text you select.
- **Notifications:** a Claude session is waiting for you, or a Mac Health alert. Each has its own switch.

Until they are granted, the Settings button shows how many are missing.

- **Translate with Claude Haiku** needs your Anthropic API key. Enter it in Dev Tools › Clip › Settings; it is stored in the macOS Keychain, never in a file. Only the text you select is sent to Anthropic. The Apple Translation engine works offline and needs no key.
- **Language:** English by default; switch to Vietnamese in Settings › Language.

## Open, quit, turn off

| To | Do this |
|---|---|
| Open it again after quitting | ⌘Space, type Dev Tools, press Return |
| Show the panel while it is running | ⌃⌥T, or click the menu bar icon |
| Quit | Settings › General › Quit Dev Tools, or right-click the icon. The NOW server and Mac Health readings keep running. |
| Remove it | Settings › About › Remove Dev Tools…. The app goes to the Trash and its services are removed; your data and keys stay. |
| Turn everything off | Settings › General › Turn off completely…. This also stops NOW and Mac Health, and they stay off after a restart until you open Dev Tools again. |

## Shortcuts

| Keys | What it does |
|---|---|
| ⌃⌥T | Open Dev Tools |
| ⌘K | Command palette (inside Dev Tools) |
| ⌘⇧V | Clipboard stack: hold ⌘⇧, press V to go back, release to paste |
| ⌃⇧T T | Translate or decode the selected text |

## Update

When a new version is out, Dev Tools sends one notification with **Update** and **Later**. The version also stays offered in the right-click menu and in Settings › About. Nothing is installed until you press Update; then Dev Tools downloads it, checks it, closes and reopens by itself.

Running the install command again does the same. Versions before 1.4.0 update through Terminal.

## Build from source

| | |
|---|---|
| Xcode | Full Xcode, not only the Command Line Tools: the build calls `xcodebuild` and `appintentsmetadataprocessor`. Open it once to accept the license. |
| Node.js | 18.10 or later, for the NOW server. nvm and Homebrew installs are both found. |
| Python 3 | The one that ships with Xcode is enough. |

```bash
git clone https://github.com/archi-ai-labs/dev-toolkit-mac.git ~/Projects/dev-toolkit-mac && ~/Projects/dev-toolkit-mac/install.sh
```

`install.sh` lists whatever is missing, then builds the app, installs it in `~/Applications` and opens it. To update: `git pull && ./install.sh`.

- Keep the folder where it is. The NOW server runs from it, so after moving it run `install.sh` again.
- The installer adds a self-signed certificate, “Dev Tools local signing”, to your login keychain. It stays on this Mac and lets macOS remember the Accessibility permission across builds.
- For another port: `NOW_PORT=4500 ./install.sh`.
- Switching between a source build and the download changes the signature: grant Accessibility once more.

To make the download, run [`devtools/macos/package.sh`](devtools/macos/package.sh). It writes the zip and its checksum to `build/` and prints the command that publishes them.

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
- **The NOW tab is empty:** check the server with `curl -s localhost:4400 >/dev/null && echo up`. If it is down, turn it on in Settings › General. If that fails, run `now/bin/install-service`, which also finds Node from nvm.
- **Auto-paste stopped after a rebuild:** you are building without the signing certificate. Run `make-cert.sh`, rebuild, and grant Accessibility one last time.

## Repo layout

| Folder | What it is |
|---|---|
| [`devtools/`](devtools/) | The Dev Tools app: `index.html` (the tools page) and `macos/` (Swift sources, `build.sh`) |
| [`now/`](now/README.md) | NOW: local Node server for the NOW tab and the `/now` Claude Code plugin |
| [`ministats/`](ministats/README.md) | Standalone CPU/RAM menu bar app, now merged into Dev Tools |
| `design-review/` | Design explorations and screenshots |
