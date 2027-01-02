# Changelog

Notable changes to **Dev Buddy**, the macOS menu bar app in `devtools/`. Releases are tagged
`devtools--v<version>`; the notes of 1.25.0 and earlier are in the commit messages and on the
[GitHub releases](https://github.com/archi-ai-labs/dev-toolkit-mac/releases) page.

The format follows [Keep a Changelog](https://keepachangelog.com/en/1.1.0/), and this project
adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [Unreleased]

## [1.46.0] — 2027-01-02

### Added

- **Sync between two of your Macs.** Settings › Sync pairs this Mac with another one of yours: look and language, shortcuts, characters and saved commands
  then follow each other, servers too if you switch that on. One "Agree" on the other Mac, no account; the Macs talk to each other directly. Each
  change can be undone, an edit made on both Macs keeps both versions, and "Back to before the pair" undoes all of it. A Mac that is off catches up
  later. Saved passwords, key files, the Vault and the copy history stay on each Mac, and so does a command
  that looks like it has a password or key in it (an unusual way of writing one may be missed). Servers are sent only once both Macs have them on. Both Macs need this version.
  When the first sync is over, the buddy says so once on both Macs, with the number of items. The page then shows for each group whether the two Macs
  are the same. That comes from a comparison the other Mac confirmed, never from having sent; what differs is named. The first sync is listed under
  Recent changes, and "Check again" compares anew.
- **One buddy while you look at another Mac.** With Screen Sharing or Remote Desktop in front, this Mac hides its buddy, its pointer companion and
  its words and lets go of its shortcuts, so that they reach the other Mac. They return when that window leaves the front, closes or crashes. A reminder
  you set, a call and a file somebody sends still show here. Only the Mac you sit at needs this version. On by default; the switch is in
  Settings › Sync.

### Changed

- **Dev Buddy works less while its panel is closed.** The numbers in the menu bar now change about every 5 seconds; before it was every 2. A
  warning, its colour and the "!", Claude's part, and a change of look, language or buddy still show at once. The Mac is measured as often as
  before, and the open panel and its charts keep their pace. A Scan Speed of 5 seconds stays as it is.
- The item in the menu bar looks exactly the same, and is drawn once for each change instead of about three times.
- **The panel that opens by itself after a start or an update closes by itself** after a minute when nobody used it. The pointer over it, a
  click, a key, scrolling or another tab keeps it open, and so does an update, a permission or the guide of the first days. A panel you
  opened never closes this way. Settings › Usage counts it as "By itself, as nobody used it".
- ⌘C C and the ⌥⌘ flick share one timer instead of two. They react as fast as before.
- The habit rules leave memory after 5 minutes without use, about 4 MB, and are back with the next question.

## [1.45.0] — 2027-01-02

### Fixed

- **Check for updates finds the new version when GitHub has had enough questions from your network.** It then asks GitHub's website, as the
  installer does since 1.44.0. Only when that refuses too does it say until when to wait.

## [1.44.0] — 2027-01-02

### Fixed

- **Installing no longer stops when GitHub has had enough questions.** GitHub's list of versions answers 60 times an hour for a whole network;
  after that the installer finds the newest version on GitHub's website, which has no such limit.

## [1.43.0] — 2027-01-02

### Added

- **The terminal notices when a server is gone.** Within about 25 seconds, or 5 when this Mac knows that its network went or changed, the screen
  says so below its text: first that the server does not answer yet, with the seconds, then that the connection is lost, with Connect again,
  and one button for all of them when there are several. The tab, the list beside it and the server's card show it too. What is on the screen
  stays there to read and copy, and nothing covers it.
- **What you type meanwhile never runs as a surprise.** It waits while the server may still answer, and is thrown away when the connection is
  lost; the screen says which. Nothing connects or runs by itself. A server that answers again goes on where it was.

### Changed

- Signing out of a server with the last command failed no longer says that the connection was lost.
- The terminal asks a quiet server every 8 seconds whether it is there. `ServerAliveInterval` in your own `~/.ssh/config` comes first; with 0
  there, nothing is asked and nothing noticed.

## [1.42.0] — 2027-01-01

### Changed

- **Run and Paste are there as soon as you point at a command.** In the terminal's commands, library and history, no click first. The whole
  command shows with them, and a warning when it changes something on that machine. No line moves, and the lines stand well apart. Tab
  brings the same buttons. A click still opens the command and never runs it.
- **The terminal is calmer.** Tabs, lists, screens and the line at the bottom share one colour, a soft slate in the dark theme, and only the
  panel at the right stands out a little. The edges round the screens are gone; with several, each has a bar with its name, and the one you
  type in has a line over it.

## [1.41.0] — 2027-01-01

### Changed

- **An update that did not work says what to do next.** Under the reason, Settings › About lists the steps that help with that very one:
  another network, free space, a restart, or a command to copy into Terminal. A copy built from source gets its own command.

## [1.40.0] — 2027-01-01

### Added

- **Bring a key straight into a server's form.** Choose the file, drop it on the form, or copy the key and paste it (⌘V on the key field). The
  field for its password comes up at once and is checked on this Mac, so a wrong one is told there and the first connection asks for
  nothing. A file is used where it is; a pasted key is kept by the app, for you alone, and can be given a password first. The form tells
  you when it is the public half, a PuTTY key, damaged, or open to others on this Mac, with one button to put that right.
- **The terminal remembers the password of a key file.** Type it once and say Remember on the panel, or type it in the server's form, where the
  field shows only for a key file that has a password. It is kept once for the file, in this Mac's Keychain, so every server with that key, the
  page of files and a group opened at once are served by it. It is filled in only when `ssh` itself says that it is opening that very file,
  never for a question that a server prints or a machine in between asks. A wrong one is sent once; a file that has changed does not get the old
  one. Forget it in the form or in the Station's list of keys; it goes with the last server that uses the key, and Undo brings it back.

### Changed

- **The text of a private key is left out of the clipboard history**, of the card on ⌘C C and of what the buddy looks at.

### Fixed

- The small black dot of the pointer companion never stands alone: with Reduce Motion on, on a Mac that cannot draw the companion, or after it
  left a Mac under load, your own arrow is back, and Settings › Experimental says why.

## [1.39.0] — 2026-12-30

### Added

- **AI › Overview: the quota card also holds Gemini and Codex**, with the same bars as Claude, and a small picture beside each name: the icon of
  the maker's own app when it is on this Mac, else one drawn by Dev Buddy. Gemini is asked through the `agy` tool, only while the page is open.
  An AI without a number gets one quiet line that says why. Codex has not been tried with a real account yet.
- **⌥⌘ and a flick down goes back.** With the terminal, History or Dev Buddy in front, it closes that one and you are in the app before it.
  With none of them open, down still does nothing.
- **Check for updates, in Settings › About and in the right-click menu.** A press asks GitHub right away and always ends in an answer: you have
  the newest version, a new one is out with what is in it, or why GitHub could not be asked. **Download and install** shows how far the
  download is and can be cancelled. If a program or connection in the terminal, a file being copied or a shared port would stop, it says so and
  waits for you. The new version says once what is new. A copy built from source can check too, and does not replace itself.
- **An update keeps the version before it**, and puts it back when the new one does not open: macOS refuses it, or it crashes twice within its
  first seconds.

### Changed

- **The names around the pointer on ⌥⌘ are one disc of dark glass**, each with an icon; the one you flick at lights up.

### Fixed

- After an update Dev Buddy could stay closed: macOS sometimes said that it opened the app and did not. It is now asked until the app runs.
  Versions up to 1.38.0 update with their own installer, so for the update from one of them this can still happen: open Dev Buddy by hand.
- An update that ran out of disk space could leave a broken app. The new copy is checked where it stands.
- **⌘C C right after selecting text shows its card again in Telegram.** There Dev Buddy reads a selection by pressing ⌘C itself, and while it
  did, or waited for ⌘ to be let go, it ignored your presses. Now it gives way when you hold ⌘ or have just copied, and only its own press is
  left out. What you copy at that moment stays on the clipboard and in the history; before, the old clipboard could come back over it.

## [1.38.0] — 2026-12-30

### Added

- **The card of a copied link or IP address says how far it can be trusted, and why.** One line: Danger (reported for phishing or malware, or
  suspended by the registry), Be careful (a few weeks old, a name that looks like a known one, no encryption, a source of attacks, a Tor exit), or
  No bad signs found, with what speaks for it. It never says safe, and it says what could not be asked. There are more facts too: who runs the
  server, whose DNS and e-mail, the transfer lock, the network, when an address was given out and where to report abuse.
  **Check the page** opens the site's home page, only on a press: title, speed, where it sends on to, certificate. The list of reported sites is Quad9's, which also
  asks Team Cymru, DroneBL and the Tor Project about an address. It is off until you switch on **Check for reported sites with Quad9** in Settings › Shortcuts;
  until then the card says that it was not asked. The list of well-known sites is in the app (Majestic Million, CC BY 3.0).
- **The terminal remembers a server's password.** Type it in the server's form, or sign in once and say Remember on the panel; next time it is
  filled in when that server asks. It is kept in this Mac's Keychain only, sealed for this Mac, and never on a command line, in the environment,
  a file, the history or a log. It is sent once, and only when `ssh` itself says that the server's key is the known one and that it is signing in
  to the very address, user and port it was kept for. A new key, a machine in between, a code, or a question that a server merely prints is yours to answer.
  The page of files uses it too. Forget it in the form; removing the server removes it, and Undo brings it back. After an update of the app
  one Touch ID, or the Mac's password, opens all of them.
- **When a server asks for a password although a key was chosen, the terminal says why**: the server did not take that key for that user,
  the file can be read by others, it is no key, its own password was wrong, or the server takes no keys.
- **The terminal says how a connection comes along.** No more black screen while a server has not answered: its name and address, a line
  that fills as each step is done, the step in plain words (finding the address, reaching the server, checking its key, signing in,
  opening the shell), the seconds, and Cancel. After 8 seconds it says what is probably wrong, with Try again. When it fails: why, in one
  sentence, ssh's own line, Try again and Edit server.
  All that ssh said is one click away. It goes the moment there is something to read or answer, such as a new key or a password. The tab,
  the server's card and each screen of a group turn a small wheel meanwhile, and the page of files tells the same steps. How ssh connects
  and signs in is unchanged, no time limit was added, and what it tells is kept in memory only.

### Changed

- **A lighter app.** The app is 18 MB on disk instead of 28: the names of its functions, needed only to read a crash report, are kept packed
  (`devtools/macos/crash-names.sh REPORT.ips` puts them back). The translation panel and the pictures of the buddy for the NOW page are made when
  they are first needed, not at every start: about 2 MB less memory at rest. With no page open, the NOW server counts tokens again at most every
  five minutes instead of at each look, less than half the processor time; an open page is as fresh as before.

### Fixed

- **A tab in the terminal always notices that its program is gone.** About once in a thousand times the end was missed: the tab of a server
  that had refused the connection went on waiting without a word, and a shell that was over looked as if it were still there.
- **`⌘C C` shows its card without a permission, as promised.** macOS hides from an app without Accessibility or Input Monitoring that C is
  down, so in 1.37.0 the card came only for people who had allowed Dev Buddy one of them. Without it, the two presses are now told from
  the clipboard changing twice while ⌘ is down, and from how many keys went down. macOS gives that number every half second, so the card may come
  up to half a second later than with the permission.

## [1.37.0] — 2026-12-30

### Added

- **The Archi beside the pointer is the real one.** It is now drawn from the same solid figure as the big Archi: it runs, stands guard,
  strikes with a new bolt where you click, hauls a chain, sleeps on its throne and calls a golem of burning green rock to your sliders.
- **Copy an IP address or a link and see what it is.** The card on `⌘C C` says whether an address is public, private, this Mac's own or one of the
  other special kinds, and names the main domain of a link (`kb.example.co.uk` is `example.co.uk`). The rest follows a moment later: who runs the
  address, the country it is registered in and its name; for a domain, when it was registered and expires, with whom, and its IP address. A
  click on a value copies it, and a spinner turns while an answer or a translation is on its way. It warns about a link without encryption, a name that only looks like another, and a domain a few days old.
  The first part is worked out on this Mac. For the rest it asks the DNS this Mac uses and the public registry (RDAP), free and without an account, and
  sends only the address or the main domain, never the link. Nothing is asked about private addresses, local names or a copy with a
  secret in it. Some endings, `.vn` among them, do not publish who registered. A switch in
  Settings makes it wait for a press on Look up.
- **⌥⌘ and a flick of the pointer.** Touch ⌥ and ⌘ together once and three names stand around the pointer: flick up for the terminal,
  left for History, right for Dev Buddy, down for nothing. Arrow keys work too, and holding ⌥⌘ while you flick opens it at once. Off
  until you switch it on in Settings › Shortcuts. It needs no permission and never knows which key you press; password fields are
  left alone.
- **Groups of servers that open together.** “New group” on the Station's Servers page: a name, and the servers to tick, This Mac too. The
  groups stand over the servers, and one click opens all of a group in one tab. A right click edits or removes a group, or adds a server
  to one; several servers picked with ⌘ can be saved as a group. When a server of a group was removed or renamed, the others still open
  and you are told which one is missing. Typing in all screens stays off until you turn it on.
- **Type in every screen at once, easier to find.** With two screens or more in a tab, “Type in all” stands among the tabs, and `⌘B` turns it
  on and off (`⇧⌘I` still does). While it is on, the button says how many screens get what you type, and each of them has a coloured
  head. The Run button of a command says it too: “Run in 3 screens”. It is never on by itself: opening a group, adding a screen or
  starting one again leaves you typing in one screen. Pressed with a single screen, `⌘B` tells you that it needs two.
- **Names suggested in the terminal.** Save a command, a server or a group of servers and its name is already there: leave it, type your own, or
  click one of up to two others under it. The names follow the ones the group has (“Log api”, “Log worker”, so `docker logs -f web` is
  “Log web”), in their language. A command no rule knows gets a plain name out of its own words (`ffmpeg -i a.mov a.mp4` is “ffmpeg a.mov”),
  never with a password, an address or a key's file in it. A right click on a command without a name suggests one. All by rules on this
  Mac, and nothing is sent.
  In the panel's Settings you can let a quick model help when the rules are not sure: Claude Haiku, with the key the buddy has, or a small
  model that Ollama or oMLX already has loaded on this Mac (none is ever loaded for it). It gets the command and a few commands named like
  it, never one that looks as if it had a password or a server's address in it, and has six seconds to answer with exactly three names;
  it is asked only once you leave the command's field, never while you type;
  when it can not, the name from this Mac stays. The buddy's own model is no longer asked. Servers are always named on this Mac. Or switch
  the suggestions off.
- **The terminal's buttons say their shortcut.** Rest the pointer on one and its name comes up at once, with the key that does the same.
- **Groups of commands in the terminal.** Type a new name in the Group field when you save a command and the group is made. A right click on a
  group adds a command to it, renames it or removes it; its commands stay when it goes, and an empty group stays until you remove it. In the form, the groups drop
  down as soon as you are in the field, typing searches them (“du an” finds “Dự án”), and a name that is not there can be made on the spot.
- **The terminal's right panel can be made wider or narrower.** Drag its left edge; a double click puts the usual width back, and the
  arrow keys work too. The width is remembered for every window. The terminal's text stands still while you drag.

### Changed

- **The card shows only when you press `⌘C` twice.** Hold ⌘ and press C twice, or press `⌘C` again within half a second. `⌘C` once copies as
  always, into `⌘⇧V` too, and shows nothing: no translation, no hidden secret, no warning about a dangerous command. Holding C down is one press.
  It needs no permission and never holds a key back. Since you ask for the card, it always comes, also where you often close it. It can still be
  switched off, for one app or everywhere.
- **Plainer Vietnamese across the app.** Clipped and word-by-word labels are written out in full (for example "Cỡ" is now "Kích thước", "Pill" is now "Nút giải mã").
- **Adding and editing in the terminal happens on the panel.** A command, a server or a group of servers no longer opens a box over the
  window: the panel at the right turns to the form, and Save or back brings you to where you were, with what you were searching for. The
  terminal beside it stays usable, and what you type in the form never reaches it, also with “Type in all” on. Look at another page or
  tab and your draft waits; you are asked once before it goes. The name of a field is inside it and moves onto its outline when you click.
- **No more boxes over the terminal.** Removing a command, a server, a group or a line of the history happens at once, with a line at the
  foot of the panel to undo it; `⌘Z` does the same while it stands there, and it comes back in its place and its group. The whole
  history can be cleared and brought back the same way. The name of a tab (double-click it), of a group of commands, of a file, a new
  folder and the folder to go to are typed right where they are. What went wrong is said in a line, not in a window with OK. The
  shortcuts (`⌘/`) and “View log” are pages of the panel.
- **What would be lost for good is still asked about, on the panel:** closing something with a program running or files being copied,
  removing files, replacing files. The safe answer has the keyboard, so Return never removes anything. The panel opens for the question
  and shuts again, and a form you were filling in waits under it.
- **Fewer steps.** `⌘S` saves the command at the prompt, or the one you ran last, with the cursor already at its name; the star on a line of
  the history does the same. A server's port, key file and note are folded into one line until you need them. The panel slides faster.
- **Everything about the terminal is in its right panel: commands, history, the library and the settings.** The page you are on shows
  its name beside its icon. Settings hold as soon as you pick them, with the terminal beside them to see; `⌘,` opens them, and pressed
  again goes back to what was there. It asks first when a lower limit would drop log lines you have. The settings window and the gear in
  the top bar are gone.
- **The library shows only when you press its tab.** The panel always opens at the commands or the history. A search in the commands
  finds your own, and says how many more the library has. The panel opens at the Station and beside files too, so the library can be
  reached with no terminal open: an opened command there is saved instead of typed.
- **Clicking a command in the terminal's panel never runs it.** It opens in its place with the whole command and two buttons: Run, and
  Paste, which types it and leaves Return to you. Run runs that line alone, whatever was begun at the prompt. A command with a part
  still to type has only Paste. The same goes for the history and the library. The choice “Run at once when clicked” is gone; commands
  saved with it are kept.
- **Edit and Remove are in a right click on a command**, and under “…” on the opened one, instead of buttons that came with the pointer.

### Fixed

- **⌘Q no longer makes Dev Buddy disappear.** It shuts the window or panel in front and the app stays in the menu bar. To quit, choose
  “Quit Dev Buddy” in the menu of the menu bar icon or in Settings. Why the app ended is kept in `quit.log` in its data folder.

## [1.36.0] — 2026-12-29

One card after a copy when you work on another Mac through Screen Sharing, and less work for the processor.

### Changed

- **Less work for the processor while you use the Mac.** The companion beside the pointer cost the most: it is no longer drawn again
  when nobody could see a difference, Archi's throne is worked out once instead of 60 times a second, and hidden parts are left alone.
  The sensors are asked only for what Dev Buddy shows. Everything looks and moves as before.

### Fixed

- **One card, not two, when you work on another Mac through Screen Sharing** and both have Dev Buddy: the Mac you copied on shows it.
  Both Macs need this version. The history still has the copy on both, and a warning about a dangerous command still shows on both.

## [1.35.0] — 2026-12-29

The news opens inside Dev Buddy, each app gets back the keyboard you use in it, and secrets are masked when you paste them from ⌘⇧V.

### Added

- **Read the news inside Dev Buddy.** Press a headline and the article opens in place of the list, as plain text with its pictures;
  Esc brings the list back where you left it, the arrows go to the next one, and ⌘+ and ⌘− change the size. When the whole article
  cannot be read as text, the paper's own page shows in the same window; one button switches between the two. Locked articles go
  straight to your browser. Nothing you read is stored or given to the AI. Prefer the browser? News › Your news › Open articles.
- **The right keyboard in each app.** Dev Buddy can bring back the keyboard you last used in an app when you return to it, such
  as Vietnamese in Chrome and English in Terminal, with whatever keyboards macOS has. Terminal and code editors start in
  English. A change you make yourself wins at once, password fields are left alone, and each app can have one keyboard always, or
  be left alone. It needs no permission. Off until you switch it on, in Clipboard › Settings.
- **Secrets are masked when pasted from ⌘⇧V.** Keys, tokens, private keys, passwords in `NAME=value` lines and connection
  strings, and wallet recovery phrases show masked in the stack and in the history. Into a chat or AI app the masked text is
  pasted; into a terminal, a browser or anything else, the real one. The box says which, and `M` or a click changes it. After a
  masked paste a small line says so, with the real one a click away. Plain ⌘V is macOS's own and is not covered by itself.
- **A Vietnamese keyboard of our own, to try** (Clipboard › Settings › Try it). Telex, simple Telex and VNI in one box of the
  app; it does not type into other apps. Marks show only while the letters can be a Vietnamese word, so `text`, `user` and
  `feature` stay as typed, and Esc gives back the letters. Nothing typed there is kept.
- **Thirty days in three numbers**: keyboards switched for you, how often you changed one back, masked pastes; and one
  suggestion when you keep changing the same app to the same keyboard. Counted on this Mac only, never what you type or copy.
- **Both the original and its translation can be copied**, back and forth: on the card after ⌘C a copy button stands right after the last
  word of each, and so does the pencil; the card stays, and the original comes back with its formatting. The same with a decoded value.
  In the translate panel, "Copy original" copies all of it even when the card shows only the beginning.

### Changed

- The translate and decode panel is wider and taller, with larger words and more room around them.
- Translating and decoding look the same now: a neutral panel with one accent, in place of a teal and an indigo one.

## [1.34.0] — 2026-12-28

A small card after ⌘C that shows what you copied, lets you correct it before you paste, and hides secrets; the right steps for
the permission to paste on macOS 27.3; and a terminal that holds still while you copy.

### Added

- **Copy as usual, and a small card beside the pointer shows what you copied**, with its translation or what it decodes to right
  under it, without a press. Secrets are hidden. Ordinary text shows for five seconds; a result stays long enough to read. The
  card stays while you click and type elsewhere, waits while the pointer is on it, never takes the keyboard, and needs no permission. ⌘C itself is untouched.
- Text already in your language gets **a button for each language**: English, Chinese, Japanese, Korean and French, or any of ten picked in
  Clipboard › Settings. Press one and it comes in the same card; press another to change it.
- The translation that comes by itself is Apple's, made on this Mac. Claude Haiku and OpenRouter get a copied text only when you
  press. **Listen**, **Copy** and **More** are under the result; copied files have **Send**.
- **Correct a copied text before you paste it.** Click the text on the card, or the pencil, and the whole of it can be edited.
  Return saves, ⇧Return adds a line, Esc leaves the clipboard as it was. ⌘V then pastes your text, and ⌘⇧V has the original right
  under it. Saving a change drops the formatting, and the card says so. If something else was copied meanwhile, you choose which
  one stays. A secret opens hidden until you press Show. Files and pictures have no pencil.
- **What was copied is the clearest thing on the card**, whatever came of it; the translation or the decoded value stands under it, apart
  and quieter. A small line says what it is and how much: "Copied · English · 62 characters", "Copied · Link", "Copied · JSON · 14 lines".
  A long text shows its beginning and its end, where a wrong selection shows; of a link the site and the last part stand out.
- **Check a copied password or key by its ends**: `sk-a••••••9fQ2 · 51 characters`. A short one shows less, under 12 characters only
  its length; a key file and a recovery phrase never show any of it. Several are listed by what they look like, and a guess says so.
  A space or a line break around a password is pointed out and goes with one press. Copies a password manager marks as private are
  still not looked at.
- **Mask**, for a secret, puts a masked copy on the clipboard, so ⌘V pastes it hidden. **Use the real one** beside it brings the
  real value back, and ⌘⇧V still has it.
- Close the card by hand again and again in one app and it gets rarer there; Clipboard › Settings says where it did. A right click
  on it switches it off for that app or everywhere; the settings have both too. Copies marked private, copies from password
  managers and Dev Buddy's own copies never show it.
- **⌃⌥` opens Dev Buddy's terminal from any app**, with a shell ready to type in. Press it again to hide it and go back to where
  you were; what runs in it keeps running. The keys can be changed or switched off in Settings › Shortcuts.
- Each of ⌃⌥T, ⌃⇧T T, ⌃⇧S and ⌃⇧F has a switch in Settings › Shortcuts.
- Usage counts the card (shown, used, closed, per kind and per app; never what was copied), and ⌃⇧F and ⌘K.
- **Archi has a helper for sliders.** Drag a slider or a scroll bar with Archi beside the pointer, and he stays where he is and calls a
  little golem out of the ground: dark boulders with green fire between them, a stern brow and glowing claws. It stands behind
  the knob and pushes, teeth gritted, vaults over it when you turn back, and sinks away when you let go. It needs the permission
  Dev Buddy has for pasting, to see that it is a slider and where its knob is; nothing else is asked for.

### Changed

- For somebody new, those four shortcuts start switched off, and the start teaches ⌘C and the menu bar icon instead. If you had
  Dev Buddy before, they keep working; the settings offer to switch all four off, and change nothing until you press.
- The badge after a selection and the card after a copy are drawn by the same code now. It takes the first click, stays on the
  screen near an edge, and waits while the pointer is on it.
- **The permission to paste and read selected text, as each macOS has it.** macOS 27.0 to 27.2 calls it "Device Control and
  Data Access", 27.3 "System & App Protection Override". On 27.3 macOS asks nothing and has no switch, so the card leads
  through System Settings one step at a time, with the buttons named as they are on that Mac. It says before you start that
  macOS shows a red warning, what Dev Buddy uses the permission for, and that Cancel is an answer. A permission you gave
  earlier goes on working.
- The permission to read selected text is counted as needed only while a shortcut or a feature that uses it is on, and a shortcut that is
  switched off is no longer named.
- Settings › Permissions leads to the same steps on 27.3.
- **The companion beside the pointer sleeps quietly.** Its z's stand beside its head and no longer rise. While the Mac is busy it
  holds quite still instead of moving a few times a second.
- **Terminal:** the panel at the right shows only your own commands and the history. The library stays at the Station, and turns
  up on the panel only when you search. The panel is open by itself on a server; shut it once and it stays shut.

### Fixed

- On macOS 27.3, "Choose Apps" looked like a full permission although Dev Buddy could then not paste. The card and the
  settings now say that it covers a few apps only.
- On macOS 27.3 Dev Buddy no longer clears an old permission by itself: macOS does not ask again there. The card shows how to
  take it off the list and add it again.
- The companion beside the pointer no longer stutters in its sleep: it was drawn 20 times a second, and 8 while the Mac was busy.
- Archi beside the pointer: with its back to you, or with the pointer right above or below it, the lightning came out of its
  body. It now lifts one arm, and the lightning leaves that hand.
- **Terminal:** the text no longer blinks while you select it, and the view stands still while you select and copy, however much
  a log writes meanwhile.

## [1.33.0] — 2026-12-28

A simple start for somebody new, one clear card when a permission is missing, a menu bar item that closes the panel with one
click, and solid characters that cost less to draw.

### Added

- **A start for somebody new.** The first launch opens on four things to try for real: paste something you copied earlier,
  translate in any app, see how the Mac is doing, open Dev Buddy from anywhere. Each is ticked when you have done it. Only
  the Mac, the clipboard and the settings that matter show beside it; **Show everything** brings out the rest, and a page
  opened from search stays. Settings › General has both: only the basic pages, and the start again. It starts in Vietnamese
  when the Mac does. If you had Dev Buddy before, nothing changes and nothing is hidden.
- **One card when a permission is missing**, where you press: what the feature needs, why, what works without it, and one
  button. It leads to macOS's question, or to the right page of System Settings when you refused before, or renews a
  permission given to an older copy of the app. It notices the switch by itself.

### Changed

- Nothing asks for a permission at launch, and the first launch no longer opens on the permissions.
- After **Not now**, what works without the permission goes on, with one small line instead of the card: ⌘⇧V still copies,
  sending a file still lets you pick one, news still waits in Dev Buddy. The card returns only when you ask for it.
- **Archi and Cat 3D cost less to draw.** Their pictures now stay on the graphics processor all the way to the screen, shadow and
  colours included, and look the same. Archi's little acts while it stands about come less often, after rests of 12 to 29 seconds
  instead of always 10, and its slow ones (the breath, looking over the shoulders, fists on the hips) take 20 pictures a second
  instead of 30. Standing about, drawing Archi takes about half of the processor time it did or less. A touch, a poke, a drag and
  the lightning are as quick as before.

### Fixed

- ⌘⇧V with "paste for me" on but Accessibility missing no longer copies without a word.
- **A click on the menu bar item closes the panel for good.** With a slow press, or over screen sharing, the same click opened it
  again at once.

## [1.32.0] — 2026-12-28

A light terminal of its own for servers and logs, two solid characters, a companion that runs after the pointer, notifications you
can look back at and switch off, and a Dev Buddy that draws less when the Mac is under load.

### Added

- **Fewer effects while the Mac is under load.** When the Mac is hot, short of memory, or busy for about 20 seconds, Dev Buddy
  draws less by itself, by the same limits that colour its numbers: the buddy no longer strolls or bounces, the pointer
  companion moves in fewer pictures, and the drawings on the pages come to rest. In serious trouble the buddy and the
  companion hold still too. One quiet line on System and Health says so, with the app that uses the most and **Turn back on**.
  Everything returns after three calm minutes. Settings › Experimental › **Effects** has the choice: fewer under load, always
  all, always few. Warnings, notifications, answers to a click and the terminal are never lowered. Low Power Mode counts too.
- **Pointer companion** (Settings › Experimental, off at first): the arrow becomes a small dot everywhere on the Mac, and a
  black cat, a robot or Archi runs after it. It taps where you click, holds what you drag, rolls up while you scroll, gets
  dizzy when you go round and round, and falls asleep when you leave it. It steps aside and fades when the pointer slows
  down, so buttons stay readable, and its voice has a switch. The original pointers are kept on disk first and come back when
  you switch it off, quit, or the app dies; if anything ever looks wrong, logging out and in resets them. With Reduce motion
  on, only the dot shows. Archi has manners of its own: it stands guard with crossed arms, plays with a green flame, sleeps
  on a throne of black rock and fire, strikes with a small red bolt where you click, hauls a red-hot chain out of the burning
  ground while you scroll, in a sweat, and when you go round and round it roars and strikes the pointer with lightning.
- **What is left today, on a small card beside the chat:** habits and the reminders you set, in the order of the day. Press one
  and it leaves the list; **Done** at the bottom brings it back. The list button in the chat's header hides the card, and then
  shows how many are left. The card opens on a lifelike lake under snowy mountains, a 3D view made by code in the
  light of the hour and the weather outside: the day runs across the sky, and each thing to do hangs at its time.
- **AI agents on this Mac can work with Dev Buddy**, over the MCP server that was already on port 4400: read and change goals,
  habits, what you follow and the character library; read this Mac's health, open ports, AI usage and the news. Each change
  shows at once, with the name the agent gives itself and an Undo. An agent needs the key in the app's support folder. The
  Vault, keys, the clipboard, chats, the Terminal, settings and deleting for good are not offered.
- **Talk back and forth with the buddy** (experimental, as the buddy is): the sound wave beside the chat's microphone. You
  speak, it answers aloud and listens again. Each sentence is sent by itself, to a model on this Mac when there is one, and it
  says so before the first time. Speak over it to stop it. Approvals still need their button. The microphone button works as
  before: nothing is sent until you press Return.
- **Cat 3D**, a thirteenth character for the buddy: the cat as a solid model. Its head, body and tail turn with the pointer, it
  shows its back when it sulks, and it has every mood and color of the flat cat, which stays as it was. Its arms bend at the
  elbow: it waves, swings them as it walks, and holds its book and its glass. It takes about 18 MB more memory while it moves.
  The characters are chosen on two tabs, 2D and 3D, and the button below them always stays in the window.
- **Archi**, a second solid character on the 3D tab: blue, stern and stocky, with a crest, glowing green eyes, two
  feelers at the chin, a ringed tail, the hind legs of a horse and leather armour edged with bronze. It never bounces: it
  breathes, and now and then plays with a green flame in its palm, takes a heavy breath, keeps watch over both shoulders,
  stamps a hoof or puts its fists on its hips. Picked up, it scowls and struggles. Shaken, thrown or poked until it is angry,
  it works itself up first, shaking while its eyes turn red, light gathers in its hand, and then red lightning jumps from its
  finger to the pointer (only a drawing: clicks go through). None of this in quiet mode or with Reduce motion on.
  It costs more than a flat character: about 17% of one core while it moves, next to nothing while it stands still (M1 Max).
  Settings › Experimental › Effects › always few stops what it does by itself.
- **A light terminal of its own**, under Dev › Terminal or ⌘K: tabs, find, and the servers in your `~/.ssh/config` one click
  away. "View log" writes the command for Docker, pm2, journalctl or a file, with the last 200 lines and only the errors if
  you like; you press Run. Add servers of your own (address, port, user, which key file, a note) and save the commands you use
  often: a click types one, or runs it if you say so. Only the place of a key file is kept; keys and passwords stay with
  macOS's own `ssh`. A tab keeps its last 10,000 lines in memory, never on the disk; the gear raises that to 200,000.
  The line at the bottom shows lines kept, new lines a second, and the CPU and memory the tabs use.
  A tab shows up to 16 screens side by side: drag a tab, a server or a screen's bar to where it should go, and the window
  shows how it will be divided before you let go. "Type in all" sends what you type to every screen of the tab. The New tab
  page finds a server, opens several at once, and keeps groups of screens; saved commands go in groups too. It is
  dark or light as the Mac is, until you choose one of the two or Dev Buddy's own colours.
  "Files" on a server opens this Mac and the server side by side: drag files or folders across, or press the copy button. A
  long copy shows how far it is and the time left. It asks before replacing or deleting. Works with keys and ssh-agent; a
  server that wants a password can only be used in the terminal.
  It opens from the buddy too: Terminal in the right-click panel, or "open terminal" in the chat, which only brings the
  window up. ⌃⌘F gives it the whole display, and two clicks on its top bar enlarge it as in other apps.
  It starts at the Station: servers and groups, the SSH keys in `~/.ssh` (by name only), your commands, and a library of 60
  ready ones for Docker, logs, services, network and more. A click types one and you press Return; the ones that change
  something are marked. One terminal gets the whole width; the list on the left comes by itself when a tab has two or more
  screens, to go from one to another and to add one. `⌘\` hides it.
  The button at the top right, or `⌘J`, opens a panel beside the terminal, and it stays as you left it (in a narrow window it lies over
  the terminal and leaves when you are done). It has two pages. **Commands**: your folders, and under them the library's subjects;
  each command on two small lines, its name and what it will type. **History**: what you ran, by day, for this server or all, with
  search; a click types a command again, and it can be copied or saved as a command. It is read off the screen when you press
  Return, never from the keys, so a password that is not shown is never there; commands that look like they hold a password, a
  token or a key are left out. It stays on this Mac, 1,000 commands and 90 days at most, and can be cleared or switched off.
  Folders of commands fold, and so do the Station's sections; a search still finds what is inside.
  Keys for what is done often: `⇧⌘T` opens a closed tab again, `⇧⌘D` picks what to add
  beside a screen, `⇧⌘S` opens the files of its server, and `⌘/` shows all of them on one page. A Shortcuts button is always at
  the bottom right, and a Terminal menu in the menu bar lists every action with its key.
- **The AI port takes the official Anthropic SDK**: base URL `http://127.0.0.1:4400`, any text as the key. Tools, images
  and long answers work, and an answer that breaks off says so. Details in [`now/CHANGELOG.md`](../now/CHANGELOG.md).
- **Notifications have a page** (Personal › Notifications). **Past** lists what Dev Buddy told you in the last 30 days, by day,
  with a filter by kind; the same session again on the same day is one row with a count, and a click opens what the
  notification opens. It is a file on this Mac that only you can read, and **Clear all** empties it. **On and off** has one
  switch for all and one each for a waiting Claude session, Mac Health, a shared link and a new version. What you had chosen
  is kept, and a notification has a button that turns its kind off.

### Changed

- With Reduce motion on, the drawing on the System page is drawn once for each reading instead of 15 times a second.
- **A roomier chat:** the day's list and the lines of weather and news no longer sit over the conversation (news and what you
  follow are in the **Brief** tab), the header is one line, and the box is one line until you write more. The questions at hand
  show in an empty chat, or when you type `/`. An empty chat no longer loses its tabs and its box when the list is long.
- Sharing a port refuses Dev Buddy's own port and says why: it only answers programs on this Mac.
- Health › Limits: each group in the list has an icon and a title that stands out, with its items indented under it.
- Health › Limits opens with four main measures instead of fourteen. The rest are under one button; any that is past its
  limit, changed, switched off or has a suggestion shows by itself.
- Charts have an axis with round numbers and a faint grid behind them: Limits, the last 30 days in Health, the
  CPU, GPU, network and disk cards in System, usage per day and AI spend.
- **Fewer notifications from Claude sessions:** the same session rings at most once in 15 minutes, and all sessions together at
  most once in 5. Those that waited meanwhile come together in one notification, if they still wait. Mac Health is not held back.

### Removed

- "SITTING 52 min" in the menu bar, new in 1.31.0. The buddy still reminds you to take a break.

### Fixed

- **A notification opens what it is about:** a health alert opens Health at that alert, a waiting Claude session opens the
  session (or the list of sessions), a shared link opens Ports, and an update opens About. When the panel is closed, the
  keyboard goes back to the app you were in.
- **A waiting Claude session opens even when it was archived since.** The link now names the session directly; before, Claude showed
  a general page for one that was archived, and nothing when some of its own settings were off. What the buddy says opens the
  same way: a health warning opens Health at that warning. The usage log notes which kind was clicked and what it opened, with no
  title and no id.
- **Voice said only that listening stopped by itself** when Dictation is off in macOS, and talking back and forth listened in
  vain. Both now say so and open the right page of System Settings.
- **The buddy with a model from Ollama** no longer thinks in silence before it answers: a Qwen model took over a minute, now
  a second or two.
- **A habit the buddy offered could go missing**, with the words after it, when the model closed its command with spaces. Words
  copied from the buddy's own instructions no longer become a habit.
- **A question drifting by in the chat could not be clicked** when it came up under a pointer that lay still, for example after
  an answer. The first click now works.
- **Paper theme:** the red button that confirms a delete shows its words again; they were white on white.

## [1.31.0] — 2026-12-25

Much less processor time while it stands by, warning limits you set yourself, numbers under the buddy and in the menu bar
that read at a glance, and health advice that follows the readings.

### Added

- **Set your own warning limits in Health.** *Limits* on the Health page shows each measure over its last 30 days, with two
  limits: needs attention, and serious. Drag the yellow and red markers on the chart, or type the numbers, and see at
  once on how many days they would have warned. Every measure can be switched off or put back to its default, and every
  change can be undone. The limits are the ones in `mac-health.json`, so notifications, the buddy, `mac-health` and the
  System page (swap, battery temperature and capacity) follow them. A failing SSD and a battery that needs service always
  warn.
- **The same page sets when memory, disk, CPU and battery change colour.** One number for each, read by the strip under
  the buddy, the menu bar, System, Overview, the right-click panel and the buddy's answers, and a change shows at once. They
  start at 85% and 95% of memory, 80% and 90% of the disk, 80% and 95% of the CPU, and 20% and 10% of battery left. They
  change colours only and send no notifications. macOS may still warn about memory earlier. Memory and disk build up their days
  from now on; the CPU keeps no daily history.
- **The small table under the buddy tells its numbers apart.** The CPU is a thin line of its latest readings, memory, battery
  and disk are twelve separate blocks, and only Claude's week is a continuous bar. The disk's blocks show how much is used,
  and its number is still the free space.
- **Three ways to draw that table:** *Blocks*, *Plain bars* as before, or *Columns*, upright and side by side. Pick one under
  the strip's style in the right-click panel or in Settings, or ask the buddy.
- **Blocks in the menu bar too**, for CPU and RAM and for the disk, as one more style on the Menu bar page. They are as wide as
  the bars, and Claude's week stays a continuous bar. Your own mix stays as it is.
- **Every quota bar on the AI overview has a thin red line** at the point its cycle has reached now, like Claude's week in the menu
  bar: fill past it is too fast.
- **The percent beside bars and blocks in the menu bar.** On as it comes, for CPU and RAM, Claude's week and the disk; one switch
  on the Menu bar page takes it off again for a narrower item.
- **Limits suggested from this Mac's own days.** One press asks the buddy's AI, or works them out on this Mac with no AI.
  Only numbers and the names of measures are sent, and the page shows exactly what. Nothing changes until you accept it, one
  by one or all. With fewer than seven full days of readings nothing is suggested. An answer that makes no sense is refused.
- **One bar under the buddy: Claude's week at a glance.** Used in full colour, where the week is heading in a middle one,
  a thin red line for today, and the percent used. Memory, the battery and the rest add one short line only when they
  need you, the worst on top; rest the pointer on the bar for all the numbers you chose. It is the style for anyone who never
  picked one; yours stays, and *One bar* is in the right-click panel and in Settings.

### Changed

- **Health warnings have a serious level.** Swap over 16 GB, an app over 8 GB, 400 GB a day written to the SSD, 14 days
  without a restart and the like are now serious, not only worth attention, and are notified again when they get there.
- The YouTube summary also works with an AI tool signed in on this Mac (Claude Code, Codex and others).
- The buddy's strip warns about the disk by percent used, 80% and 90%, as the System page does, not at 10 GB and 2 GB free: on
  a large disk that is earlier than before. A low battery is red from 10%, not 5%.
- The buddy's strip warns more softly: the amber and red of the menu bar, three breaths and then still. A warning is a sign and
  a colour beside the number, with no sentence under it, so the small table never changes size. What is wrong and what to do
  are in the tooltip and for VoiceOver.

### Fixed

- **Much less processor time while Dev Buddy only stands by.** The buddy drew itself thirty times a second whenever the mouse
  moved; it now draws only a turn of the eyes you could see, and looks around ten times a second while nothing moves.
  The menu bar item is drawn only when it would look different. With the panel closed, only the sensors that colour the menu bar
  are read, and Wi-Fi, addresses and free space once a minute. With no page of NOW open, its server keeps git's answers for up to
  five minutes, or until a commit, and no longer scans twice for the same news. An open page always gets fresh numbers.
- Health: a leak is an app that keeps growing reading after reading. One that loads an AI model in one step and holds it, or gives
  it back, is no longer called a leak or told to restart. A large app on a Mac with RAM to spare is an amber note that says so.
- Health: the SSD warning follows what wrote most, an app or swap, gives both numbers and says how much has no known source.
- Menu bar: sitting too long is a part of its own at the end, "SITTING 95 min", in place of a red "!" beside the Claude quota. The
  legend and the tooltip explain the dash in "—·74%".
- Dev Buddy's tile and the list of busiest apps count the processor the same way: a share of the whole Mac over the last ten
  seconds, the NOW server included.
- The habits pages are built with Vite 8.4.2, which closes CVE-2026-140097.

## [1.30.0] — 2026-12-24

A buddy that celebrates Christmas, New Year, Tết and Mid-Autumn, a menu bar item you mix yourself, open ports that show what
the internet can reach, oMLX beside Ollama, and an Overview on one page.

### Added

- **Rest the pointer on the buddy on a holiday, and its scene plays.** No click, no typing: it looks curious for a moment,
  then opens a present, or whatever the day brings, another one each time you come back. Passing over it, clicking,
  dragging and rubbing its head do what they always did. Not while you type, present, focus or have the chat open.
  It works in Remote mode too, where the buddy plays none by itself.
- **The buddy celebrates Christmas.** Now and then from 20 to 26 December a present drops in beside it: it shakes the box,
  pulls the bow undone, and holds up what was inside, one of five things in turn. In between it puts the star on a small
  tree in the snow. The first comes a few minutes after the start of the day, then hours apart, four a day at most, ten
  seconds each. Never while you type, present, focus, use a full screen window or have the chat open; a click ends it.
  With Reduce Motion it is one still picture. *Holiday hats and scenes* on the *How lively* page of the right-click
  panel switches it off, and its arrow plays one now.
- **And New Year.** On 1 January the buddy holds a sparkler, counts three, two, one, and fireworks open over the new year's
  number. With the Mac awake and nothing in the way, the first plays right at midnight.
- **And Tết.** On the first three days of the lunar year a bare branch comes into bloom, peach and apricot in turn, petals
  drift down, and the buddy holds out a red envelope for you.
- **And Mid-Autumn.** The full moon comes up out of the clouds over a plate of mooncakes, and the buddy lights a star
  lantern, red, yellow or green in turn.
- **Greetings play them too**, on any day of the year: wish it a merry Christmas, a happy new year, a happy Tết or
  Mid-Autumn in the chat, or type `/scene`. Answered on this Mac, without the AI.
- **The Claude bar in the menu bar shows where the week is.** A thin red line stands at the share of the week that has
  passed: fill short of it is quota to spare, past it is too fast. There is none while the week is unknown or NOW is off.
- **System and Health name the apps behind a busy CPU or GPU**: the ones using the most over the last seconds, with the
  time written beside them. Press the CPU or GPU number on System for its card; Health has both lists. CPU is a share of
  the whole Mac. It is measured only while one of these pages is open.
- **⌘K finds open ports.** Type `3000`, `:3000` or `port 3000` for the program and project on it, and Return opens Open
  ports on that one; a port nobody uses is said to be free.
- **oMLX beside Ollama.** The buddy finds [oMLX](https://github.com/jundot/omlx) on this Mac by itself and lists its chat
  models next to Ollama's, each under its own app; what you had chosen stays chosen. The AI port has it as `omlx/<name>`,
  Open ports calls it by its name, and AI spend counts it as free. It stays on this Mac: an oMLX that shares its work with
  other Macs is not used. A key, if oMLX asks for one, comes from the Vault and goes only to oMLX.
- **A model that was deleted is said calmly.** Settings and the chat name the one that is gone, and point to the other app
  when that one has it; nothing is switched for you. Embedding models are not offered for chat, on the AI port either, and
  an Ollama with none to chat with is no longer called "Not running".
- **Personal › Menu bar: mix what the item in the macOS menu bar shows.** Pick the icon (braces, your buddy or none), then
  switch on CPU and RAM, the Claude quota, the sessions waiting for you, the network and the disk, each as numbers, bars or
  short. Every choice is a small picture of the real thing, one press each, and the item shows at once, large on a light
  menu bar and in its real size on a dark one. Six ready-made mixes are there to start from, with a way back to yours. It says so when the item gets
  wide enough for a MacBook's notch to hide it. *Customize Menu Bar…* in the right-click menu opens the page, in place of
  the two switches that were there; what you had hidden stays hidden.
- **Tunnels with no port of their own.** cloudflared as a program or in a Docker container, Tailscale serve
  and funnel, and ngrok, each with its hostname and what is behind it. An address that is not known on this
  Mac says so, and so does Docker when it does not answer. Read only, while the page is open; tokens,
  credentials and container environments are never read or shown.
- **Dev Buddy and AI spend on the Overview.** *Dev Buddy* shows its version, whether a newer one is out, and what
  the whole app uses now: CPU, memory and disk, in three sizes. *AI spend* is a receipt: one line for each AI the
  buddy asked this month, with tokens and money; small, it is the total alone. Press either for the details. Both
  join an arranged page once, at the end; take one off and it stays off.
- **Three more tiles to add with Customize**: *Sky today*, *Time for a break* and *A helping hand*. They are off until
  you add them.
- **AI spend counts Dev Buddy's own questions only**, from the day this version is installed: chat, tasks, video
  summaries and AI translations. Money is what the provider reports, or tokens times a dated price table, marked
  ≈. A plan or a model on this Mac says so instead of $0, and an unknown price is named, not guessed. Only counts
  are kept, never what you asked. Claude Code and the plan's quota are not in it.
- **Pictures in Following.** Each thing you follow has a picture before its name: that of its latest story, the owner of a
  GitHub project, or the logo of a feed; without one it has a sign. Its page looks like the news, with a large picture first.
  Google News gives no pictures, so for words you follow Dev Buddy also reads the feeds of up to four papers and looks for
  the word in the titles on your Mac: the papers never learn it. Those stories open straight at the paper.
- **More headlines.** *Show more* at the end of the list adds more in place, up to 60, and you choose whether 5, 10 or 20 are
  there at first (10 until you choose), on the page where you pick papers and topics. A story that several papers tell is
  shown once. A longer list downloads nothing extra by itself: a picture is read when its row comes into view.
- **The weather, news and what you follow, above the chat.** Press the buddy and the chat opens with one small line for each
  part you switched on; press a line for the Brief. In a conversation they fold into a single line, and with nothing
  switched on there is none.

### Changed

- **`build.sh` skips a test suite that passed earlier the same day and whose files, commands and compiler are the same.** The
  suites that test the Mac itself always run, the first build of a day runs all of them, and so do `--package` and the new
  `--all-tests`. A wrong option now stops the script instead of being ignored.
- **The version grows with every build from source.** 1.29.55 is 55 changes after 1.29.0, so you see at a glance that a new
  build is in place. A release raises the middle number.
- **Every part of the menu bar item warns on its own**, as numbers, bars or short: amber when it needs attention, red when
  it is critical, with a small "!" and without getting wider. The bars use softer shades than the text, so they do not glare. CPU goes by heat and a long queue, RAM from 85%
  and 95% in use or when macOS says memory is short, the disk by 80% and 90% full, Claude by whether the week will last. The tooltip says it in words, and
  Personal › Menu bar has a short key.
- **Claude's week is judged by pace, not by how much is used**, on the Overview and the AI page as in the menu bar: 85% on
  the last day is on time and no longer amber; running out within a day, with much of the week left, is red. The reminder
  that you have been sitting for too long no longer paints the quota red; its red "!" is larger, sharp on every screen and no longer cut off without braces.
- **The three lines beside the buddy and *At a glance* in its menu are gone**; the lines above the chat take their place.
  Pressing the weather on the strip of numbers, or a notice of rain, opens the Brief.
- **Pictures weigh far less.** Dev Buddy asks for WebP and, from the papers that allow it, for the size it draws; what was
  drawn is kept on disk (20 MB at most, 14 days), so opening the Brief again downloads no pictures. One picture is never
  more than 1.5 MB, none are read in macOS's Low Data Mode, and switching both News and Following off deletes them.
- **A busy CPU or GPU is no longer shown as trouble.** 99% for a while is work, so it keeps its plain colour. Amber and red
  now mean a hot chip (95 °C, 105 °C), macOS slowing the Mac down because of heat, or more work than the CPU can take for
  15 minutes. The header, numbers and cards of System, the Overview, the right-click menu and the menu bar all follow it, and
  the GPU card has a verdict too.
- **Memory has one verdict everywhere.** Amber from 85% in use, red from 95%, and earlier when macOS itself says memory is
  short: the same on System, Health, the Overview, both menus and the buddy's numbers. Percentages say what they count.
- **The Overview counts every open port**, the same number as the Open ports page. Pressing CPU, Memory or GPU there opens
  its card.
- **The Overview fits on one page.** Today is a slimmer strip, then one row for AI, one for the Mac and one for the rest.
  The weekly quota is wide, AI spend is small, and *Tools*, which the sidebar has too, waits in *Customize*. A larger
  window draws everything larger. A page you arranged keeps every tile and is drawn tighter to fit; with more than one
  page of tiles it scrolls, and *Customize* says so.
- **Settings › Permissions is grouped by what Dev Buddy may do for you**: type and click, see your screen, hear you,
  tell you in time, take files from Finder. Each permission is shown once, with the name macOS gives it, the features
  that use it and, when it is missing, what does not work without it. Only a group that lacks something you need is
  tinted. The page now also shows the permission to ask Finder which files you selected, used by the send-file shortcut.
- **Open ports shows what can be reached from outside.** Three rings, internet, same network and this Mac,
  count what each one holds; press a ring to see only that. The list beside them starts with the public
  addresses, and ports fold into one line per owner: a project with its helper ports, Docker, Claude Code,
  AI, databases, apps, macOS. Filters for Dev, Docker and Claude, and one search box for a port, name,
  folder, container or hostname. ⌘F or / searches, ↑ ↓ move, Esc clears.
- Docker's own ports no longer have a Stop button: it stopped all of Docker, not the container on the row.
  Node's debugger ports no longer have a Share button.
- **NOW's AI port passes on token counts** when a client asks for them (`stream_options.include_usage`).
- **Health shows one warning, the rest as a stack.** With two or more warnings the most serious one is shown in
  full, and the edges of the others under it say how many there are, and how many are serious. Press the card or
  that edge to read them all in place, press again to fold. An open stack stays open when a new reading arrives.

### Fixed

- **Every headline has its paper's icon**, in News and in Following. Only 19 papers had one before, and
  Following had none. For a paper outside that list the icon comes from Google, which named the paper in the first place;
  with no icon at all it is the paper's first letter.
- **Closing the Brief too soon no longer loses a picture or a logo**: it stayed missing until *Try again* was pressed.
- **The SSD warning and the list under it agree.** Both add up what each app wrote over the same time, which is written on
  the list, and the app named in the warning is the first row.
- **⌘K finds every page by its English or Vietnamese name**, with or without accents, in either language, and no longer
  reads a small number as a day in 1970.
- **A YouTube summary by a model on this Mac goes straight to it**, past any proxy and never on to another address, as the
  chat already did.
- **NOW counts the money of Opus 5.6 and Sonnet 5.6**, days already recorded included; they were left out of every total.
  Cache reads of Fable 5.1 and of fast mode now use the published price.
- **A Claude model with no price of its own yet borrows the nearest one of its tier**, in NOW and in AI spend: a new
  Opus counts at the last Opus price until the table has it. Other companies' models are still named, not guessed.
- Settings › Permissions says that voice calls use the microphone, says when the microphone was refused, and no longer
  calls a granted permission that nothing uses "buddy voice".
- The command of a cloudflared or ngrok process is shown without its token.

## [1.29.0] — 2026-12-23

News, weather and topics you follow in the buddy, voice calls and pings between buddies, a redrawn
Habits page, a character library, and three new looks.

### Added

- **Weather, news and following in the buddy.** Ask "thời tiết hôm nay" or "có tin gì", or type
  `/weather`, `/news`, `/follow`. No key, no account, no location permission, no AI. The weather can
  sit on the strip, and the buddy says when rain is likely (once a day) or when something new appears in a
  topic, feed or GitHub project you follow. Each part is off until you switch it on; the row under its
  switch shows it, and switching Following on asks what to follow.
- **A place to look at them: the Brief tab, and three lines beside the buddy.** The chat window has a third
  tab: the weather is one slim row at the top that opens to the hours of rain and the next two days, and the
  rest is for the news or what you follow. Press the weather on the strip for a small panel of three lines; a
  line opens in place, with the chance of rain drawn as a hill. Stopping a topic can be undone.
- **News made of what you like.** The line over the headlines opens a page to pick from 19 papers and eight
  topics, with one search box for both. Type a topic of your own, or paste the link of a feed to add a paper.
  The first headline has a large picture, the others a small one, and each shows its paper's logo. Pictures
  and logos come straight from the papers; the papers see which topics you read, and Google News gets the
  topics you type.
- **Ping another buddy.** The wave button in Messages, beside each friend and in each conversation,
  makes the other buddy look up and sound once. You see that it arrived and how long the round trip
  took, or why it did not arrive.
- **Voice calls between buddies.** The phone button calls your own Macs on Tailscale and your trusted
  friends. The other Mac rings for 40 seconds and shows who calls, with **Answer** and **Decline**.
  During a call a card beside the buddy shows whether your microphone is on, with a bar that moves
  with your voice, and lets you turn it off or hang up.
- Pings, calls and missed calls stay in the conversation for 7 days, like messages.
- **Character library**, a page beside the Vault: a library of prompts, each with a name, a job, a personality and
  the prompt itself. **Copy prompt** gives the whole text for any AI. Four are there to start with: a project coordinator, a security
  reviewer (holes an attacker could really use, fixed at the least cost to users), a performance engineer (measures
  first, then proposes what shortens the response time) and a duplicate code reviewer (repeated code and useless comments).
- **Save as public key** in the clipboard History (or press P): the Vault's public form opens with the copied item filled in, so only
  a name is left to type. The item stays in the history.
- Public items in the Vault take long text: the box has many lines, and a long value opens in full.
- **Three new looks**: Smoked glass, Graphite and Watch dial, for the panel and, separately, for the buddy's chat.
  Every page inside follows the look, NOW and Habits too. The earlier looks stay.
- **An Overview you arrange yourself**: pick, move, resize and remove its tiles. The panel opens there.
- **System on one screen**: the Mac in the middle, large numbers with charts at both sides, now with the GPU, heat,
  clocks, fans and power.
- **Habits in the chat**: a click on the buddy shows today's habits, to tick right there. Say what you did, such as
  "đọc sách rồi", and it offers to log it, also offline. The buddy helps make a new habit, and Personal has
  **Today** and **This week**.
- **Tiny**, a fourth size for the buddy, half of Small.
- **Overview shows the day as a scene**: what needs you first, and today's habits along the sun's path.
  Every tile now has its own small picture beside the number, and the chip's temperature is easy to read.
- **Habits opens on today.** A picture of the day shows what is left, with each habit at its hour;
  press one to tick it. Under it the list starts with what is late, and every habit shows its last
  seven days. **Add with buddy** opens the chat with the first words typed. The full timeline is
  still there, in the **Whole day** tab.

### Changed

- **Dev tools are slimmer** and start with one paste box, which recognizes timestamps, JSON, JWT, cURL, cron, links,
  wallet addresses and shell commands. Time goes from six tabs to three.
- Answers the buddy gives without an AI are drawn as cards, tables line up their numbers, and the AI picker lists the
  models you ask most (kept on this Mac only).
- Much less CPU while the info strip or the chat is open.
- The clipboard History has fewer buttons under an item: Copy, Save as public key and Delete, none of them cut off any more. The keys are
  shown under the list; ↩, a double-click and 1–9 still paste.
- **Habits: times and names are easier to read.** The hour leads each row in large figures, the next habit stands out, and
  the time now is written at the end of the dial's hand. With more than eight habits each takes one line, and earlier,
  later, done and skipped ones fold behind a line that says how many. Three or more in one hour become a number on the
  dial; press it to see and tick them.
- The strip of numbers beside the buddy says what is wrong in words: Busy, Tight, Almost full or Low next to the number,
  and what to do about it in the small table, under the big number, or when you point at the row.
- Memory is a warning only when macOS says it is short, no longer at 90% in use: macOS fills memory on purpose.
- **Work mode: Remote and Custom stop the Mac from locking by itself.** They switch off the idle screen saver, which
  locks the Mac after 20 minutes unless you chose another time; Normal puts back exactly what was there. A time you set
  yourself while in Remote is kept. Until you lock it with Control-Command-Q, anyone at the Mac can use it, and the card
  and the menu say so. A display set to turn off still locks the Mac. The password requirement is not touched.
  After Normal, lock the Mac once with Control-Command-Q: macOS starts its own idle timer again only after an unlock. The
  card and the menu remind you until you do.
  If you are already in Remote when you update, nothing changes until you press **Stop automatic lock** in the card.
- **The Vault's add and edit form and the Claude API key form are redrawn** in the panel's theme: labelled
  fields, what to fix right under the field, kinds as chips, and a Paste button that keeps line breaks and
  now fills the field instead of saving at once.
- **Share** is on the row of each dev server, and the link is copied as soon as it is ready.
- **Overview: the SSD and the network share one tile**: free space with a thin bar, download and upload below. A page
  still laid out as it came is rearranged; on your own layout the new tile takes the place of the first of the two.

### Removed

- Three of the 15 buddy characters, to make choosing easier: Round, Mushroom and Coffee. A buddy that wore
  one becomes Screen.

### Fixed

- cURL to fetch always failed; it works again.
- A dialog, save panel or file picker is no longer covered by the panel, the chat or the buddy's menus, and the
  Smoked glass panel stays open after a Touch ID prompt.
- The model picked for the AI port or OpenRouter is remembered when you switch to another AI and come back.
- A read-aloud shortcut changed in the settings file works at once, without reopening the app.
- The settings an AI reads and changes over MCP now know the Smoke, Graphite and Dial themes and the read-aloud and send shortcuts.
- Copy buttons in Settings no longer say "Copied" when nothing was copied.
- The command checker protects the folder where Dev Buddy really keeps its data.
- The buddy's cards and its strip of numbers warn at the same CPU and battery levels, and write numbers the same way in Vietnamese.
- Two saves at the same moment can no longer lose the pet's or the usage history's file.
- The buddy lists the days of a habit from Monday, like the Habits page.
- **Sharing a port on the internet**: Copy link, Open and Stop sharing on the open card did nothing when pressed.
- **A shared port's link was given out before it worked.** Cloudflare can take many minutes to open a new
  `trycloudflare.com` link. The Ports page now says that the port is shared and the link is still opening, and
  shows and copies the link only once it opens. If you are elsewhere by then, a notification tells you and your
  clipboard is left alone. After 15 minutes it offers to keep waiting, try a new link or use your own domain.
- **A shared port stopped with “Cloudflare refused the token”** though a quick link has no token. A lost connection no
  longer ends the sharing: the page says so, takes the link back while it connects again, and shows the same link once it
  opens. If Cloudflare keeps refusing for 5 minutes, or the link ends, it says that the link is closed and offers a new
  one. What cloudflared said last is kept on this Mac, in `~/.now-dashboard/tunnel/last-end.log`, without tokens.
- A shared port stayed open after Dev Buddy was ended by an update or `kill`. It now closes with the app, and one left by
  a crash is closed at the next launch.
- Dev servers that turn away unknown addresses, such as Vite, are now asked for as `localhost`.
- Answers from an AI tool signed in on this Mac, such as Claude Code, showed raw commands like `[[suggest …]]`.
  They now become the habit card and the buttons, as with an API key; answers already kept are cleaned too.

### Safety

- Only your own Macs and trusted friends can ping or call you. A call is never answered by itself, and
  the microphone opens only after someone answers. macOS asks for the microphone on the first call.
- Voice goes straight to the other Mac, sealed like files and messages. Nothing is recorded.
- While the buddy is on Quiet, a focus timer runs or you are presenting, nothing sounds or shows. The
  caller hears that you are busy, and you find the ping or missed call in Messages.
- Each Mac can ping once every 30 seconds and call 4 times in 5 minutes.
- Both Macs need this version. An older one is recognised, and you are told to update it.
- **The AI port (4400) answers only this Mac's programs and its own pages.** Requests from web pages served elsewhere,
  or under another host name, are refused on every route: the AI port, the NOW dashboard, voice and MCP. Dev Buddy,
  command-line tools and MCP clients work as before.
- When a source on the AI port gets a new address, the key held in memory for it is forgotten. A key from the Vault is
  put back when you change the address in Dev Buddy; one typed by hand is asked for again.
- Scanning a project folder no longer lets the folder's own git settings start a program. A Git filter set up inside
  one repository is skipped too, so NOW may count a file it covers as changed; filters in your own git settings,
  such as Git LFS, work as before.
- A file offer with an impossible size, time or speed no longer closes Dev Buddy.

## [1.28.0] — 2026-12-22

Message your other Macs and friends on the LAN, send files in one keystroke, and see how much room
the buddy's data takes.

### Added

- **Messages between buddies.** The chat window now has two tabs: **Ask AI** and **Messages**.
  Each Mac gets one conversation, kept on this Mac for 7 days. You can send words, files and emoji,
  and react to a message with one of six emoji. Messages are sealed end to end, like files.
- **A count on the buddy's shoulder** while messages wait, orange while a Mac asks to message you.
  Click it, or the buddy, to read them. Nothing pops up when a message arrives.
- **Messages that can't go yet wait** and are sent by themselves once the other Mac can be reached.
- **Friends.** Mark a LAN Mac as a trusted friend. A friend can message you while your LAN is
  closed; its files still need your yes. Your own Macs on Tailscale are friends already.
- **Nicknames** for other Macs, seen on this Mac only. The Mac's own name still shows beside it.
- **Around and Find buddies.** **Messages › Friends** lists the buddies around you. **Find
  buddies** opens your LAN for 10 minutes and looks for 10 seconds.
- **Quick send.** Press ⌃⇧F to send the files selected in Finder, or pick files when Finder is
  not in front. Change the keys in Settings › Shortcuts. In Finder, right-click › Services ›
  **Send to Another Buddy** does the same.
- **Buddy data** in the buddy menu shows how much room the buddy's data takes and how much it grew
  in a week. You are told once a week if it passes 1 GB or grows by more than 200 MB in a week.

### Safety

- A LAN Mac you have not let in cannot show you anything. Its messages wait in the list until you
  say yes, and you see its address and code first. Each Mac can send at most 30 messages a minute.
  After you say no, it cannot ask again for 10 minutes.
- While the LAN is closed, only a friend's key gets past the greeting. Other Macs are cut off
  without learning who this Mac is.
- Message text is cleaned of hidden and right-to-left characters, and a message holds at most
  4000 bytes. Only the six reaction emoji are accepted.

### Fixed

- Closing the LAN window no longer leaves the share port shut for your Macs on Tailscale.

## [1.27.0] — 2026-12-21

Send files to your other Macs, check a command before you run it, your habits in the panel, and a
panel that says more with fewer words.

### Updating from 1.19.0 or earlier: install once by hand

This release is signed with a new certificate, so **Settings › About › Update** in 1.19.0 and
earlier refuses it ("The app is not signed by this project"). Run the install command once instead;
your settings, clips and Vault keys stay:

```bash
curl -fsSL https://raw.githubusercontent.com/archi-ai-labs/dev-toolkit-mac/main/get.sh | zsh
```

macOS then asks once more for Accessibility (System Settings › Privacy & Security › Accessibility),
which auto-paste and the copy warning need. Updates from 1.27.0 on work from inside the app again.

### Added

- **Send files between buddies.** Drop a file or folder on the buddy, pick another Mac, see how
  long it takes, then send. Your own Macs on the same Tailscale account are trusted; other Macs on
  the LAN can send only while you open a 10-minute window (buddy menu › Other buddies). Every file
  still needs your yes within a minute, and a Mac sending for the first time shows its address and
  a code you can check with the sender. Files are sealed end to end (Ed25519 identity, X25519 and
  ChaCha20-Poly1305), land in Downloads with a SHA-256 check and macOS quarantine, and never
  overwrite anything. Repeated failed connections from one address are blocked for 10 minutes.
- **Dev › Commands.** Paste a shell command to see how risky it is, part by part. The same rules
  warn when you select or copy a dangerous command anywhere, and make the buddy ask before typing
  one.
- **Dev › YouTube.** Subtitles of a video, timed, as cues or as plain text; copy them, save them as
  TXT or SRT, or summarize them with the buddy's AI.
- **Ports › Share on the internet.** A dev server on a public link through cloudflared, asked in a
  macOS alert at each start.
- **Personal › Habits.** Your habits (Nếp) in the panel, and in the chat: the buddy knows them and
  can offer small changes, applied only when you press the button.
- **About button** at the bottom of the rail, with a badge when an update is out. It replaces the
  CPU/RAM summary.

### Changed

- **Fewer words, more icons.** Menu rows keep an icon, a short name and the current value; what a
  row does shows when the pointer rests on it. In the panel, fixed explanations under fields and
  beside switches fold into an ⓘ next to their label. Privacy notes stay in view.
- **The buddy shows in screenshots, screen sharing and remote desktop.** Its own screenshots for
  tasks still leave Dev Buddy, password managers and terminals out.
- **Less memory and CPU while idle.** A kept panel stays in memory for 10 minutes after it closes,
  not for ever, and the page clock runs only on the Timestamp tab while the panel shows.

## [1.26.0] — 2026-12-21

Vietnamese voice, as an optional download. Nothing changes until you turn it on in
Settings › Voice.

### Added

- **Settings › Voice.** Download the voice (about 551 MB: a 31 MB engine kit and the model
  files), follow the progress, stop it, and remove it all again. Pick the default voice from
  25 presets, try it with your own sentence, and copy the API address for other apps.
- **Read aloud.** A speaker button under each buddy answer reads it out; press it again to
  stop. Markdown is cleaned up first, so code blocks, links and table bars are not read.
- **Read the selection: ⌃⇧S** (change it in Settings › Shortcuts). Select text in any app and
  press it to hear it; press again to stop.
- **Speech API for other apps** on the NOW server's port (4400): `/api/tts/speak` and the
  OpenAI-style `/v1/audio/speech` and `/v1/audio/voices`. OpenAI voice names such as `alloy`
  map to your default voice. Only pages served from that port, or apps that send no `Origin`,
  may call it.
- Without the voice download, or for text that is not Vietnamese, Dev Buddy reads with the
  macOS voice for the text's language. The translate panel's speaker goes the same way.

### How it works

- The engine is [archi-tts lite](https://github.com/archi-ai-labs/archi-tts/releases/tag/lite-v0.1.0):
  VieNeu-TTS v3 Turbo in Rust, no Python. The kit comes from that GitHub release and is checked
  against a pinned SHA-256; the model files come straight from Hugging Face, each pinned by
  revision and SHA-256.
- Everything goes to `~/.now-dashboard/voice`. The NOW server starts the engine on the first
  request (about 2 s) and stops it after 5 idle minutes, so it uses no memory while you are
  not listening.
