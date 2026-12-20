# Changelog

Notable changes to **Dev Buddy**, the macOS menu bar app in `devtools/`. Releases are tagged
`devtools--v<version>`; the notes of 1.25.0 and earlier are in the commit messages and on the
[GitHub releases](https://github.com/archi-ai-labs/dev-toolkit-mac/releases) page.

The format follows [Keep a Changelog](https://keepachangelog.com/en/1.1.0/), and this project
adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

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
