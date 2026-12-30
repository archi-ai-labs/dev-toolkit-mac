# Dev Buddy

*🇬🇧 English · 🇻🇳 [Tiếng Việt](README.vi.md)*

*Called Dev Tools until version 1.18. Updating renames the app and keeps its permissions, keys and data.*

[![Watch the 55-second video](devtools/media/dev-buddy-poster.jpg)](https://github.com/user-attachments/assets/03cd59a1-7aef-4141-8543-0f128a63c7a8)

*▶ [Watch the 55-second video](https://github.com/user-attachments/assets/03cd59a1-7aef-4141-8543-0f128a63c7a8) (Vietnamese on-screen text).*

**Dev Buddy** is one macOS menu bar app for everyday developer chores:

- **Status item:** CPU, RAM and your Claude quota at a glance, or what you pick in **Personal › Menu bar**; right-click for the dashboard.
- **Tools page**: JSON, timestamps, encode/decode (Base64, URL, JWT), generators, open ports, system info, a ⌘K command palette and a local vault.
- **Clipboard stack** (⌘⇧V): hold ⌘⇧ and press V to walk back through what you copied, release to paste.
- **⌘C twice**: hold ⌘ and press C twice, and a small card beside the pointer shows what you copied, with its translation or decoding right under it. Click the text to correct it before you paste. Secrets show only their ends and length, and can be masked. For an IP address or a link it says what it is, whose, and how far it can be trusted, with the reasons. ⌘C once only copies. No permission needed.
- **Selection panel** (⌃⇧T T, off at first): select text anywhere, then translate it (Apple Translation offline, or Claude Haiku) or decode it.
- **Keyboard and secrets** (Clip › Settings): brings back the keyboard you last used in each app, off until you switch it on. Pasting a key or password from ⌘⇧V into a chat pastes it masked; `M` gives the real one. Plain ⌘V is not covered by itself.
- **NOW tab:** your NOW boards, open Claude sessions and quota for Claude, Cursor and Antigravity, served by the local NOW server in [`now/`](now/README.md).
- **Terminal** (Dev › Terminal, or ⌃⌥` from any app): a light native terminal for this Mac and the servers in your `~/.ssh/config`, made for watching heavy logs. Up to 16 screens in a tab, placed by dragging, with typing in all of them at once. Copy files to and from a server by dragging (SFTP, with keys or ssh-agent). Save servers, groups of screens and the commands you use often.
- **Desktop widget** with CPU and RAM.

## Install

You need a Mac with Apple silicon (M1 or later) and macOS 26 or later. Check in  › About This Mac.

1. **Open Terminal:** press ⌘Space, type `Terminal`, press Return.
2. **Paste this command and press Return:**

   ```bash
   curl -fsSL https://raw.githubusercontent.com/archi-ai-labs/dev-toolkit-mac/main/get.sh | zsh
   ```

   It downloads the newest release, checks it, puts **Dev Buddy** in `~/Applications` and opens it. No Xcode, no password. When it is done, Terminal says `Done. Dev Buddy … is open in the menu bar`.
3. **Find the icon:** top right of the screen, in the menu bar. The Dev Buddy panel opens by itself.
4. **Try four things:** the first time, the panel opens on **Start**. When something needs a permission, a small card says which and why, with one button. **Show everything** brings out the other pages.
5. **Switch on the floating buddy** (optional): **Settings › Experimental**.

If the command fails, read its last line:

| Last line | Do |
|---|---|
| `This Mac has an Intel chip` | Intel Macs are not supported. |
| `macOS … is too old` | Update in System Settings › General › Software Update. |
| `GitHub could not be reached`, `The download stopped` | Check the network and run the command again. |
| `The download is damaged` | Run the command again. |

Don't download the zip in a browser: the app is not notarized by Apple, so macOS blocks that copy until you allow it in System Settings › Privacy & Security. The command checks the checksum and that the app is signed with this project's certificate.

The NOW server comes with the app and is off. It is the part behind the AI tab, the AI port, MCP, and translating with Claude Haiku or OpenRouter. To turn it on in Settings › General you need [Node.js](https://nodejs.org) 18.10 or later.

## What it puts on your Mac

Settings › About lists this with what is there right now, and has the button to remove it.

| What | Name you may see | When |
|---|---|---|
| The app and its widget | Dev Buddy in `~/Applications`; DevTools in Activity Monitor | On install |
| NOW server | Dev Tools NOW Server in Login Items; `node` in Activity Monitor; LaunchAgent `io.github.archi-ai-labs.now-dash` | When you turn it on |
| Mac Health readings | Dev Tools Mac Health in Login Items; LaunchAgent `local.devtools.mac-health`, the `mac-health` command in `~/.local/bin`, a log in `~/Library/Logs` | When you turn on automatic readings |
| Data | `~/Library/Application Support/Dev Tools`, `~/.now-dashboard` | As you use it |
| API keys and secret Vault items | Keychain items starting with “Dev Tools” | When you save one |

macOS shows “can run in the background” once for each of the two services, when you turn it on.

Once a day, and whenever you press **Check for updates**, the downloaded app asks GitHub for the list of releases. Nothing about your Mac is sent. An update keeps the version before it in `~/Library/Application Support/Dev Tools/Previous version`.

## First run

The panel opens by itself, on **Start**: four things to try, with only the basic pages beside it. **Show everything** at the bottom of the column brings out the rest; Settings › General has both the switch and the start again. "Open when the Mac starts" is there too.

No permission is asked at launch. A card asks when you press something that needs one, and says what works without it:

- **Accessibility:** paste for you and read the text you select. macOS 27.0 to 27.2 calls it “Device Control and Data Access”, 27.3 and later “System & App Protection Override”. From 27.3 on you add Dev Buddy with **+** and macOS shows a red warning, because the permission covers the whole Mac; the card leads you through it. “Choose Apps” is not enough to paste. A permission you gave earlier goes on working.
- **Screen Recording:** only if you switch on tasks for the [floating buddy](#floating-buddy-experimental). Nothing else uses it.
- **Microphone and Speech Recognition:** only when you talk to the floating buddy, asked the first time you click its microphone, hold its key, or start talking back and forth. Voice calls use the microphone too.
- **Automation (Finder):** which files you selected, when you press the send-file shortcut. Asked the first time.
- **Notifications:** a Claude session is waiting for you, or a Mac Health alert. Each has its own switch.

Until they are granted, the Settings button shows how many are missing.

- **Translate with Claude Haiku** needs your Anthropic API key. Enter it in Dev Buddy › Clip › Settings; it is stored in the macOS Keychain, never in a file. Only the text you select is sent to Anthropic. The Apple Translation engine works offline and needs no key.
- **Language:** Vietnamese when your Mac is set to it, otherwise English; change it on the start page or in Settings › Language.

## Open, quit, turn off

| To | Do this |
|---|---|
| Open it again after quitting | ⌘Space, type Dev Buddy, press Return |
| Show the panel while it is running | Click the menu bar icon |
| Quit | Settings › General › Quit Dev Buddy, or right-click the icon. The NOW server and Mac Health readings keep running. |
| Remove it | Settings › About › Remove Dev Buddy…. The app goes to the Trash and its services are removed; your data and keys stay. |
| Turn everything off | Settings › General › Turn off completely…. This also stops NOW and Mac Health, and they stay off after a restart until you open Dev Buddy again. |

## Shortcuts

| Keys | What it does |
|---|---|
| ⌃⌥T | Open Dev Buddy (off at first: Settings › Shortcuts) |
| ⌘K | Command palette (inside Dev Buddy) |
| ⌘⇧V | Clipboard stack: hold ⌘⇧, press V to go back, release to paste |
| ⌘C C | Copy, and a small card beside the pointer shows it, with its translation or decoding |
| ⌃⇧T T | Translate or decode the selected text (off at first: Settings › Shortcuts) |

## Update

Settings › About always says how it stands: the newest version, a new one, or why GitHub could not be asked. **Check for updates** is there and in the right-click menu, and asks GitHub right away. A new version is also told once by a notification.

Nothing is downloaded until you press **Download and install**. You see how far the download is and can cancel it. The file is checked, then Dev Buddy closes, reopens as the new version and says what is new. If a program or connection in the terminal, a file being copied or a shared port would stop, it asks first. If the new version does not open, the one before it comes back by itself; one that opens and then hangs is not noticed.

Running the install command again also updates. Versions before 1.4.0 update through Terminal.

## Build from source

| | |
|---|---|
| Xcode | Full Xcode, not only the Command Line Tools: the build calls `xcodebuild` and `appintentsmetadataprocessor`. Open it once to accept the license. |
| Node.js | 18.10 or later, for the NOW server. nvm and Homebrew installs are both found. |
| Rust | For the NOW server, which is moving from Node to Rust: install from [rustup.rs](https://rustup.rs). No crates are downloaded. |
| Python 3 | The one that ships with Xcode is enough. |

```bash
git clone https://github.com/archi-ai-labs/dev-toolkit-mac.git ~/Projects/dev-toolkit-mac && ~/Projects/dev-toolkit-mac/install.sh
```

`install.sh` lists whatever is missing, then builds the app, installs it in `~/Applications` and opens it. To update: `git pull && ./install.sh`. In a copy built this way **Check for updates** says what the newest release is, but does not replace the app.

- Keep the folder where it is. The NOW server runs from it, so after moving it run `install.sh` again.
- The installer adds a self-signed certificate, “Dev Tools local signing”, to your login keychain. It stays on this Mac and lets macOS remember the Accessibility permission across builds.
- For another port: `NOW_PORT=4500 ./install.sh`.
- Switching between a source build and the download changes the signature: grant Accessibility once more.

To make the download, run [`devtools/macos/package.sh`](devtools/macos/package.sh). It writes the zip and its checksum to `build/` and prints the command that publishes them.

Before a release, measure what the app costs while it only stands by, with the panel closed: the second time minus the first, over 120 seconds. The goal is under 1% of one core; above 2% look for the cause first. For comparison, 1.30.20 on an M1 Max took 1.0% with nobody at the Mac and 1.7% in use.

```bash
P=$(pgrep -f "Dev Buddy.app/Contents/MacOS/DevTools"); ps -o time= -p $P; sleep 120; ps -o time= -p $P
```

Run `build.sh` again after any change to the Swift sources, `devtools/index.html` or `now/public/styles.css`. Test suites that passed that day and did not change are skipped; `build.sh --all-tests` runs them all. The NOW server reads its own files live; restart it only after changing `now/src`:

```bash
launchctl kickstart -k gui/$(id -u)/io.github.archi-ai-labs.now-dash
```

## AI port

NOW also answers AI calls on the same port (`127.0.0.1:4400`), in two styles:

| Style | Base URL | Paths | Models |
|---|---|---|---|
| OpenAI | `http://127.0.0.1:4400/v1` | `/chat/completions`, `/embeddings` | every source; embeddings not on Claude |
| Anthropic | `http://127.0.0.1:4400` | `/v1/messages`, `/v1/messages/count_tokens` | Claude only |

With an Anthropic SDK, set the base URL and any text as the key: the port puts in its own.

```js
const client = new Anthropic({ baseURL: 'http://127.0.0.1:4400', apiKey: 'unused' });
```

- **`/v1/messages` passes everything through** — tools, images, thinking, caching, beta headers. Only the key and the model name change. Prefer it for Claude.
- **Claude through `/v1/chat/completions` is translated**: text, images, tools, `json_schema` output, `reasoning_effort`, `stop`. What Claude cannot do gets a 400 that names the field, for example a `temperature` other than 1.
- **A broken answer never looks complete.** If Claude fails or is cut off mid-stream, the last chunk has `finish_reason: "error"` and an `error`, and no `[DONE]` follows. In the source's own format the connection breaks, as it would without the port.
- **Limits**: a source may be silent for 10 minutes in a stream and 60 minutes for an answer in one piece, however long the whole takes. A request may be 128 MiB. When the caller disconnects, the source is stopped.
- **No retries in the port.** `retry-after`, rate limit headers and request ids are passed on, so the caller's SDK can decide.
- **Only listed models are answered.** For another Claude model, add it to `ai.json`. A source's `models` replaces its built-in list, so repeat the ones you keep.

The port answers programs on this Mac and its own pages. Requests from a web page served anywhere else, or that reach it under another host name, get a 403. When a source's address changes, the key held in memory for it is forgotten.

Each source is one of two kinds:

- **key** — OpenRouter (`OPENROUTER_API_KEY`, model `openrouter/free`), Groq (`GROQ_API_KEY`, models `openai/gpt-oss-120b`, `openai/gpt-oss-20b`, `qwen/qwen3.8-27b`) and Claude (`ANTHROPIC_API_KEY`, model `claude-haiku-5-5`). When you translate from Dev Buddy, the app also hands the Keychain key to the port in memory. The secret is not written to a file. Groq is a port on this gate; Clip's translators stay on Apple, Haiku and OpenRouter.
- **local** — no key. The popover shows this node as **Ollama local**. It talks to `http://127.0.0.1:11434/v1`. Call a model as `local/<name>` (the name Ollama already has). **oMLX** is a second one, called as `omlx/<name>`: its port is read from `~/.omlx/settings.json`, else `8000`. An address in `ai.json` wins.

`GET /v1/models` lists models with a capability chosen ahead of time: `language`, `image`, or `video`. Filter with `?capability=image`. No image or video model is wired until you name its upstream id.

In the popover, AI port is two columns: nodes on the left, the port on the right. Drag a node onto the port, or press Plug in. A node that still needs a key has Enter key…. Add node… creates another port. `~/.now-dashboard/ai.json` still works; the shape is [`now/ai.example.json`](now/ai.example.json): `mode` is `key` or `local`, `adapter` is `openai` (any OpenAI-compatible port) or `anthropic`. Clip's Haiku and OpenRouter translators use this port. Apple Translation stays on the Mac.

## Floating buddy (experimental)

A small character that floats above your windows. Pick one of fourteen characters (two of them, Cat 3D and Archi, are solid models that turn their heads to the pointer), its color and the AI that answers (none at all, Claude Code or Antigravity with your own plan, Claude, Groq or OpenRouter with an API key, or a model on this Mac) in **Settings › Experimental**, or in the chat window: click its picture to change the character, and the pill under the text box to change the AI. While it thinks, it looks things up in a book or scratches its head. Its eyes follow the pointer, and you can chat with it. Pick it up and it swings from your hand and kicks. It comes in three sizes: large, medium and small, and its windows in three looks: **Glass** (see-through), **Compact** (dark and dense, keyboard first) and **Companion** (light and warm). Right-click the buddy, or press ⋯ in the chat, for a small panel with every option; arrows, Return and Esc work in it, and in the Compact look you can type to find an option. It is an idea we are trying out: **off by default**, and you switch it on and off in **Settings › Experimental** or in the right-click panel. Switched off, nothing of it runs.

| Part | What it needs | What leaves your Mac |
|---|---|---|
| The character | nothing | nothing |
| Strip of numbers and reminders | nothing | nothing |
| Weather, news, following (three switches, all off) | nothing: no key, no account, no location permission | your city's coordinates (and a city name you type) to Open-Meteo; the words you follow to Google News; news sites, feeds and GitHub see an ordinary download. While the weather is on, the chat's "How the Mac is doing" also carries it, with the city, to the AI you picked |
| Reminders you set, focus timer, finished commands, watched ports, what you copy or drop on it | nothing | nothing; text you drop is read on this Mac, and only **Ask the chat** puts it in the text box, where you still press Return |
| Sitting on the window you work in (Lively only, its own switch) | nothing: it reads window positions, not their contents | nothing |
| Chat, offline (the default) | nothing | nothing: it answers simple questions about this Mac (CPU, RAM, battery, disk, network, ports, open apps, the time) from its own readings |
| Chat through an AI tool on this Mac (Claude Code, Antigravity; Cursor and Codex later) | the tool installed and signed in by you | what you type, the earlier turns, your instructions and what it remembers about you, and (the same switch) the Mac's readings, through that tool, to its company, billed to your own plan |
| Chat with an API key (Claude, Groq, OpenRouter) | an API key you pick from the Vault | what you type, your instructions and what it remembers about you, and (a switch, on by default) the Mac's readings, the titles of waiting Claude sessions and, with Claude, what it looks up in Dev Buddy, to that company |
| Talking instead of typing | Microphone and Speech Recognition, asked for the first time you use it | the sound, to Apple, unless macOS can turn your language into text on this Mac |
| Talking back and forth | the same two permissions; the voice kit for a Vietnamese voice | the sound of what you say, as above, and only while you speak. Your words are sent **by themselves** when you stop: to a model on this Mac when there is one, else to the AI you picked in the chat |
| Chat with a model on this Mac | [Ollama](https://ollama.com/download) or [oMLX](https://github.com/jundot/omlx) and a model, or any OpenAI-compatible server at `localhost`, no key | nothing |
| Tasks (a second switch, also off) | Screen Recording and Accessibility | the task, and screenshots while it works, to Anthropic |

Both extras have their own switch, in **Settings › Experimental** and in the right-click panel:

- **Strip of numbers** beside the buddy: up to 4 of time, CPU, RAM, battery, network, free disk space, Claude quota, Claude sessions waiting for you and the weather, as one line, a small table or one big number. Click a number to open its page.
- **Reminders** in a silent speech bubble: a Claude session waits for you, Claude quota runs out early, a Mac Health alert or very low memory, time for a break. Switch off the ones you don't want. It waits while you are away or the buddy is answering, and spaces them by how lively it is (below), except for sessions. Each one goes away by itself after 10 seconds.

**How lively it is** decides how much it does by itself, so it keeps you company without getting in the way. Pick it in **Settings › Experimental** or the right-click panel (**How lively ›**):

| | What it does by itself | At most |
|---|---|---|
| **Quiet** | nothing: only what you asked for and what needs you | — |
| **Balanced** (default) | adds quota, Mac health, breaks (after 50 minutes at the keyboard without a 5-minute pause it does a few pull-ups and drinks a glass of water, and tells you to do the same), a small sign when you copy something it can decode, a face that follows the Mac, holiday hats and scenes | 4 an hour, 10 minutes apart |
| **Lively** | adds strolls: it walks a little way along the bottom of the screen and back, legs stepping, while the readings strip stays where it is (the first about 30 seconds after you pick Lively, then every 3 to 5 minutes; only when it stands at the bottom of the screen, never while the chat is open), sitting on the window you work in, a few words about what you copy, sleepy late at night | 8 an hour, 5 minutes apart |

At every level it comes when you asked for it: a reminder you set, the end of a focus timer, a command that finished, something you dropped on it. What needs you comes too: a waiting Claude session, memory almost full, a port you watch. Whatever the level, it waits while you type, are away, on a call or showing slides; one bubble at a time, and several of the same kind become one ("3 commands finished"). Close the same kind three times in a row and it stays quiet about it until tomorrow; switch it back on in Settings. A notice you never saw makes that kind wait longer next time.

- **Reminders you set:** in the chat, write "remind me at 3:30 to call Lan", "remind me in 20 min to stand up" or "nhắc tôi 3 giờ chiều họp": a message that starts with "remind me" or "nhắc tôi" and has a time. It answers on this Mac, without the model. Today's stand with your habits on the small card beside the chat, in the order of the day: press one when it is done. Remove one from the right-click panel (**Your reminders ›**). A reminder missed while the Mac slept comes later, saying when it was due.
- **Focus for 25 minutes** and **Quiet for an hour** (or until tomorrow morning) in the right-click panel.
- **A command finished:** add `; open -g "devtools://buddy/done?code=$?&title=npm%20test"` to a long command in Terminal. Dev Buddy stays in the background; it says whether the command failed, and nothing more.
- **Weather, news and following:** switch each one on in the right-click panel (**Weather, news, following ›**); the row under each switch shows it. They have their own **Brief** tab in the chat window, with one screen each: the sky, the latest headlines, and your topics. The weather also stands in the corner of the card of today, beside the chat. The weather on the strip of numbers opens the Brief too. Switching Following on asks what to follow: press an example or type a topic. In the chat, ask "what's the weather?" or "any news?", or type `/weather Paris`, `/news`, `/follow gold price`, `/follow https://…/feed.xml`, `/follow cloudflare/cloudflared` (its releases); `/follow stop …` ends one. The app reads these itself, without the AI, and headlines never go to the AI. The weather is read every 30 minutes and what you follow every hour, only while the buddy can be seen. It tells you about likely rain once a day at most, and about new things as one notice, at least 3 hours apart. The city is guessed from the time zone until you pick one; the forecast is a rough one.
- **Ports to watch:** list up to 8 in Settings, and it says when a server on one of them starts or stops.
- **What you copy:** a JWT, a timestamp, JSON, Base64 and the like get a small sign you can click to decode; an error log gets **Ask the chat**. It never shows what you copied, and it says nothing while Dev Buddy is in front.
- **Drop something on it:** text to decode, translate or ask about; a picture to read its text (on this Mac, with Vision); a file to get its SHA-256.
- **Rub its head** back and forth with the pointer and it is happy.
- **Holiday scenes:** at Christmas, New Year, Tết and Mid-Autumn rest the pointer on the buddy for a second and it plays a short scene, another one each time you come back. It also plays one by itself now and then. On other days, press the arrow beside the switch, **How lively › Holiday hats and scenes**.

What the chat knows, each part with its own control in **Settings › Experimental**:

- **How the Mac is doing:** ask "How is my Mac doing?" and it answers from the readings Dev Buddy already takes, never guessed ones. With Claude it also looks things up in Dev Buddy when the question needs it: ports and their git projects, the busiest processes, the network, the disk, open apps, and file names in your home folder (Spotlight). Each lookup shows as a step above the answer, with a summary of its reasoning; click a step to see exactly what was sent. Command lines, the clipboard history and the Vault are never sent. Files go as paths from your home folder (`~/…`), and the network lookup sends the Mac's local addresses, router and DNS servers.
- **Buttons under an answer:** it can offer to open an app, a Dev Buddy page, an https link, or open or show a file in your home folder. The button names what it opens and nothing happens until you press it. Programs, scripts and anything in `~/Library` are never opened.
- **New conversation:** the pencil at the top of the chat starts over; Undo brings the old one back for 8 seconds.
- **Instructions** sent with every answer, and **things it remembers about you**: it remembers something only when you ask and then press Remember, and you can forget each one in Settings.
- **Changes to its own settings:** ask "make yourself smaller" and a button appears under the answer. Nothing changes until you press it, and only the buddy's size, character, look, strip and reminders can change this way.
- **The chat is kept** on this Mac between launches (`~/Library/Application Support/Dev Tools/buddy-chat.json`); switching that off deletes it.
- **Pick the AI in the chat:** the pill under the text box (AI, model, how hard it thinks), or just say it: "use groq", "kết nối AI". Commands: `/new`, `/clear`, `/task`, `/ai`, `/model`, `/offline`, `/weather`, `/news`, `/follow`, `/scene`, `/help`. `/ai other localhost:1234 qwen3` adds an OpenAI-compatible server.
- **Quiet means drowsy:** at the Quiet energy level the buddy stops bouncing, its eyes droop and it breathes slowly; 30 seconds still and it sleeps.
- **Focus with a countdown:** right-click › Focus, then pick 15, 25, 45 minutes or an hour, or type `/focus 40` in the chat. The countdown shows beside the buddy; click it to stop. `/focus stop` stops it too.
- **Idle bounce:** standing about, the buddy breathes and gives two little bounces every 7 seconds or so. Not while asleep, carried, or with Reduce Motion on.
- **Low battery:** with the "Mac health" reminders on, the buddy says to plug in at 10% and again at 5%, even while you type. Plugged in, it stays quiet.
- **Rows that show only when high:** in Settings › Experimental › Strip of numbers, set CPU, RAM, Battery, Disk or Claude to "Show only when high". The row is off while the Mac is fine, comes on after its number stays high for 10 seconds, and goes off a minute after it is back. A row in trouble says what is wrong and what to do; RAM counts as high when macOS reports it is short of memory.
- **Use the Dev Buddy AI port:** the buddy talks to the port at `127.0.0.1:4400` and can pick any model plugged in on the AI port tab, with the keys the port holds. OpenRouter and Groq on their own keys let you pick each model; the OpenRouter list has a find box and marks free ones.
- **AI tools run locked:** Dev Buddy starts your own copy of the tool, in an empty folder, with its tools switched off or read-only (Claude Code with no tools, Antigravity in plan mode). It never reads or keeps the tool's sign-in; **Sign in** opens the tool's own login in Terminal. The first time, macOS may ask whether the tool can use its Keychain item.
- **A key pasted into the chat** is not sent or kept: add it to the Vault instead.
- **Questions at hand** above the text box: one click asks them. Write your own in Settings.
- **Talk instead of typing:** click the microphone, or hold Control-Option-V anywhere. The words land in the text box and nothing is sent until you press Return. It stops listening after a minute.
- **Talk back and forth:** press the sound wave beside the microphone. You speak, the buddy answers aloud, then listens again, with nothing to press in between. Here each sentence is sent by itself when you stop speaking; the first time, and whenever that changes, it says who gets the words and where the sound goes. A model on this Mac answers when there is one (free, the words stay here); press its name to use the chat's own AI instead, which counts towards your plan or key. Speak over it and it stops. What needs your approval still needs its button: the microphone is off while it waits, and a spoken yes does not count; a task goes back to the chat with its plan. **Stop**, Esc, closing the window, a call, a locked or sleeping screen, or a minute of silence closes the microphone at once. It never starts by itself. A television or another person nearby can be taken for you.

To chat with a model on this Mac, open Ollama, download a model (for example `ollama pull gemma3:4b`, about 3 GB), then pick it from the list of models. The buddy finds it by itself at `127.0.0.1:11434`. Ollama's cloud models are left out, because they send your words to its servers. [oMLX](https://github.com/jundot/omlx) works beside it: its chat models join the same list, each under its own app, so the same name in both is never mixed up. The buddy reads two things from `~/.omlx/settings.json`, the port and whether oMLX shares its work with other Macs; if it does, the buddy does not use it, because your words could leave this Mac. For another address on this Mac: `defaults write local.devtools.menubar buddy.omlx.address http://127.0.0.1:9000`. If oMLX is set to ask for a key, save it in the Vault with `OMLX` in its name. When you change from a model on this Mac to Claude or OpenRouter, the earlier conversation is not sent along. Models on this Mac can only chat; tasks need Claude.

Tasks go in the same chat: say what to do ("Open the Downloads folder") and the buddy tells a task from a question by itself, or start with `/task`. The model name at the top of the chat changes the AI and model. They use your own Anthropic key and are billed to it. The rules are in the code, not only in the prompt (`devtools/macos/Buddy/BuddyGuard.swift` and `BuddyAgent.swift`):

- It shows a numbered plan and the apps it needs, and starts only after you approve. Before that, and while it waits for your answer, it cannot take a screenshot.
- It asks again when a step fails twice or it needs an app outside the plan. Both are enforced in code. It is also told to ask when the steps have to change, but only the model can notice that.
- It never touches password managers, Keychain Access, terminals, script editors, the password prompts of macOS, password fields or Dev Buddy itself. Those apps are also left out of the screenshots.
- It asks before buttons that send, buy, delete or allow something, and before buttons it can't read. It judges a button by its name, so a misleading name can get past it: keep an eye on it while it works.
- It stops after 30 actions or 5 minutes of work; looking at the screen is not counted as an action, and the clock waits while it waits for you. Press Esc to stop it at once.
- You come first: move the mouse and it waits, click, type or scroll and it lets go and asks before going on.

## Uninstall

```bash
pkill -x DevTools; rm -rf ~/Applications/"Dev Buddy.app" ~/Applications/"Dev Tools.app"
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

## What the card of a copied link asks

On `⌘C C` on an IP address or a link, Dev Buddy sends the bare address or the main domain, never the whole link, and only while **Look up addresses and links by itself** is on in Settings; otherwise it waits for a press. Quad9, and those asked through it, only after you switch on **Check for reported sites with Quad9** there. No account, no key; answers stay in memory.

| Asked | What it gets | For |
|---|---|---|
| The DNS this Mac uses | the main domain, or the address | its address, name, DNS and e-mail servers |
| The public registry (RDAP), found through IANA's list | the main domain, or the address | who, since when, until when, suspended or not |
| [Quad9](https://quad9.net), encrypted, off at first | the main domain | whether it is reported for phishing or malware |
| [Team Cymru](https://team-cymru.com/ip-asn-mapping), through Quad9 | the address, also the one of the site | who runs the network |
| [DroneBL](https://dronebl.org) and the [Tor Project](https://www.torproject.org), through Quad9 | the address | attackers, open proxies, Tor exits |
| The site itself, only when you press **Check the page** | its home page is opened once; it sees your IP address | title, whether it runs, certificate |

Private addresses, local names and copies with a secret in them are never asked about. The card never says that a site is safe: it says what speaks against it, or that no bad sign was found, and what could not be asked. The list of the 100,000 best-known sites is in the app and comes from the [Majestic Million](https://majestic.com/reports/majestic-million) by Majestic ([CC BY 3.0](https://creativecommons.org/licenses/by/3.0/)), cut to main domains.

## Repo layout

| Folder | What it is |
|---|---|
| [`devtools/`](devtools/) | The Dev Buddy app: `index.html` (the tools page) and `macos/` (Swift sources, `build.sh`) |
| [`now/`](now/README.md) | NOW: local Node server for the NOW tab and the `/now` Claude Code plugin |
| `design-review/` | Design explorations and screenshots |
