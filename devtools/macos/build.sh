#!/bin/zsh
# Builds "Dev Buddy.app" (menu bar app with CPU/RAM, Claude quota from NOW + desktop widget) into ~/Applications,
# and installs the NOW server (../../now) as a LaunchAgent when it is missing or points elsewhere.
#   build.sh                 build, install, open. A test suite that passed today and whose inputs are the same is skipped.
#   build.sh --all-tests     the same, with every suite run and compiled as for a release
#   build.sh --package DIR   build into DIR with the NOW server inside the app, for a download (used by package.sh).
#                            The installed app, its services and the running copy are left alone. Runs every suite.
#   build.sh --into DIR      the everyday build, put into DIR and signed ad hoc, to check it: the installed app, its
#                            services and the running copy are left alone, and nothing is opened.
# Re-run after editing any source here, index.html or now/public/styles.css.
set -euo pipefail
here=${0:A:h}
version=1.46.0
build=81
# Shown in Settings › About next to the version; "+" means files were changed after that commit.
commit=$(git -C "$here" rev-parse --short=7 HEAD 2>/dev/null || true)
if [[ -n "$commit" && -n "$(git -C "$here" status --porcelain --untracked-files=no 2>/dev/null)" ]]; then commit+=+; fi
package=
into=
out="$HOME/Applications"
all_tests=
case "${1:-}" in
  --package) package=1; all_tests=1; out=${2:?which folder?}; out=${out:A} ;;
  --all-tests) all_tests=1 ;;
  --into) into=1; out=${2:?which folder?}; out=${out:A}
    [[ "$out" != "${HOME:A}/Applications" && "$out" != /Applications ]] || { echo "--into is for a folder of its own, not $out" >&2; exit 2; } ;;
  "") ;;
  *) echo "Unknown option: $1 (--all-tests, --package DIR or --into DIR)" >&2; exit 2 ;;
esac
# Built between releases, the last number grows by itself: 1.29.55 is 55 commits after 1.29.0. So a release raises the
# middle number (1.30.0), never the last one, or it would look older than these builds. A download keeps the plain number.
if [[ -z "$package" ]]; then
  since=$(git -C "$here" rev-list --count "devtools--v$version..HEAD" 2>/dev/null || true)
  if (( ${since:-0} > 0 )); then version=${version%.*}.$(( ${version##*.} + since )); build+=.$since; fi
fi
app="$out/Dev Buddy.app"
appex="$app/Contents/PlugIns/DevToolsWidget.appex"
tmp=$(mktemp -d)
sdk=$(xcrun --show-sdk-path)
target=arm64-apple-macos14.0     # widget
app_target=arm64-apple-macos26.0 # menu bar app: the clipboard translator uses the Translation framework

# 0. Tests, before anything touches the installed app. swiftc without -j compiles one file at a time on one core.
#    suite COMMAND... -- SWIFTC-ARGS...   compiles the test program COMMAND names, then runs COMMAND. Three suites go at a
#    time and each prints when it ends. After a failure no new suite starts, and suites_done stops the build.
#    A suite that passed is remembered as an empty file in $passed, named by everything its result depends on (suite_key), and
#    skipped while that stays the same. The day is part of it: the first build of a day runs them all, for whatever a suite
#    may read from macOS itself. `suite live ...` always runs: it tests this Mac as it is now. To forget all: rm -r "$passed".
passed="$HOME/Library/Caches/dev-buddy-build/passed"
mkdir -p "$passed"
find "$passed" -type f -mtime +2 -delete
around="$(swiftc --version 2>&1) $sdk $(sw_vers -buildVersion) $(date +%F) $(readlink /etc/localtime) $HOME ${LANG:-} ${LC_ALL:-} ${TZ:-}"
quick=-Onone; if [[ -n "$all_tests" ]]; then quick=-O; fi   # for the Buddy suite, which takes the longest to compile
# suite_key COMMAND... -- SWIFTC... : the surroundings, the two commands without this run's folders, and every file they name.
suite_key() {
  local word
  {
    print -r -- "$around"
    for word; do
      print -r -- "${${word//$tmp/TMP}//$here/HERE}"
      if [[ -f "$word" && "$word" != "$tmp"/run-* ]]; then shasum -a 256 < "$word"; fi
    done
  } | shasum -a 256 | cut -c1-40
}
suite() {
  local live=; if [[ "$1" == live ]]; then live=1; shift; fi
  typeset -a cmd=("${(@)argv[1,${argv[(i)--]}-1]}") args=("${(@)argv[${argv[(i)--]}+1,-1]}")
  local bin=${cmd[(r)$tmp/run-*]} key mark
  typeset -a compile=(swiftc ${opt:--O} -j3 -o "$bin" "${args[@]}")
  key=$(suite_key "${cmd[@]}" -- "${compile[@]}")
  mark="$passed/${bin:t}-$key"
  if [[ -z "$live$all_tests" && -e "$mark" ]]; then echo "${${bin:t}#run-}: unchanged, passed earlier today"; return 0; fi
  while (( ${#jobstates} >= 3 )); do sleep 0.1; done
  if [[ -e "$tmp/failed" ]]; then return 0; fi
  touch "$bin.unproven"   # gone only when the suite passed, so one that was killed counts as failed too
  {
    if { "${compile[@]}" && "${cmd[@]}" } > "$bin.log" 2>&1; then
      rm "$bin.unproven"
      # Not remembered when a file was saved while the suite was at work: it is not known which text was tested.
      if [[ -z "$live" && "$(suite_key "${cmd[@]}" -- "${compile[@]}")" == "$key" ]]; then touch "$mark"; fi
    else touch "$tmp/failed"; rm -f "$mark"; fi
    cat "$bin.log"
  } &
}
suites_done() {
  wait
  local bad=("$tmp"/run-*.unproven(N:t:r))
  if (( $#bad )); then echo "Tests failed (${(j:, :)bad}): nothing was built or installed." >&2; exit 1; fi
}

# Floating buddy (Buddy/): eyes, providers and every safety rule of agent mode, with a fake screen, mouse and model.
opt=$quick suite "$tmp/run-buddy-tests" -- -target $app_target "$here/Lang.swift" "$here"/Tools/SupportFolder.swift "$here"/Buddy/BuddyFace.swift "$here"/Buddy/BuddyAntics.swift "$here"/Buddy/BuddyEmote.swift "$here"/Buddy/BuddyPen.swift "$here"/Buddy/BuddyCast.swift "$here"/Buddy/Buddy3D.swift "$here"/Buddy/BuddyCat3D.swift "$here"/Buddy/BuddyArchi.swift "$here"/Buddy/BuddyArt.swift "$here"/Stats/EaseOff.swift "$here"/Tools/StepBack.swift "$here"/Clip/KeyLoop.swift "$here"/Buddy/BuddyWindow.swift "$here"/Buddy/BuddyBolt.swift "$here"/Buddy/BuddyHoliday.swift "$here"/Buddy/BuddyHolidayArt.swift "$here"/Buddy/BuddyHolidayStage.swift \
  "$here"/Buddy/BuddyModel.swift "$here"/Buddy/BuddyShape.swift "$here"/Buddy/BuddyConnect.swift "$here"/Buddy/BuddyRouter.swift "$here"/Buddy/BuddyLocal.swift "$here"/Buddy/BuddyGuard.swift "$here"/Buddy/BuddyTouch.swift "$here"/Buddy/BuddyAgent.swift "$here"/Buddy/BuddyInfo.swift "$here"/Buddy/BuddyNews.swift "$here"/Buddy/BuddyText.swift "$here"/Buddy/BuddyMind.swift "$here"/Buddy/BuddyTheme.swift "$here"/Buddy/BuddyVoice.swift "$here"/Tools/PermissionRules.swift "$here"/Buddy/BuddyTools.swift "$here"/Buddy/BuddyEnergy.swift "$here"/Buddy/BuddyKnacks.swift "$here"/Buddy/BuddyCards.swift "$here"/Buddy/BuddyOutside.swift "$here"/Buddy/ReadWeb.swift "$here"/Buddy/BuddyPapers.swift "$here"/Buddy/BuddyPictureShelf.swift "$here"/Buddy/BuddyToday.swift "$here"/Buddy/BuddyDayLight.swift "$here"/Habits/HabitOffline.swift "$here"/Tools/CommandTokenize.swift "$here"/Tools/CommandPaths.swift "$here"/Tools/CommandRisk.swift "$here"/Stats/Stats.swift "$here"/Stats/Trend.swift "$here"/Stats/Rates.swift "$here/Tests/Buddy/main.swift"

# The reader (Buddy/Read*.swift): a page to a tree, a tree to an article or a plain no, and which addresses are never asked.
suite "$tmp/run-reader-tests" -- -target $app_target "$here/Lang.swift" "$here"/Buddy/ReadWeb.swift "$here"/Buddy/ReadPage.swift "$here"/Buddy/ReadArticle.swift "$here"/Buddy/ReadFetch.swift "$here"/Buddy/ReadRules.swift "$here/Tests/Reader/main.swift"

# What keeps on-screen tests away from somebody who is using the Mac (Tests/onscreen.sh); shows nothing.
"$here/Tests/onscreen-test.sh"

# Talking back and forth (Buddy/BuddyTalk.swift): turns, the end of a sentence, what is read aloud; no microphone, no network.
suite "$tmp/run-talk-tests" -- -target $app_target "$here/Lang.swift" "$here"/Buddy/BuddyVoice.swift "$here"/Buddy/BuddyTalk.swift "$here"/Tools/PermissionRules.swift "$here/Tests/Talk/main.swift"

# CPU/RAM (Stats/, merged from MiniStats). Reads this Mac's own numbers too.
suite live "$tmp/run-tests" -- -target $target "$here"/Stats/Stats.swift "$here"/Stats/Trend.swift "$here"/Stats/EaseOff.swift "$here"/Stats/Rates.swift "$here"/Stats/Sensors.swift "$here"/Stats/AppLoad.swift "$here/Tests/main.swift"
# The item in the menu bar (Stats/MenuBarLook.swift, StatusImage.swift): what is kept, and every look drawn off screen.
# NOW's status colours are read from its stylesheet (Now/make-tones.py stops the build if it can't); the app has the same file.
now_root=${here:h:h}/now
python3 "$here/Now/make-tones.py" "$now_root/public/styles.css" > "$tmp/Tones.swift"
suite "$tmp/run-menubar-tests" -- -target $app_target "$here/Lang.swift" "$tmp/Tones.swift" "$here"/Now/NowBadge.swift "$here"/Stats/Stats.swift "$here"/Stats/Trend.swift "$here"/Stats/MenuBarLook.swift "$here"/Stats/StatusImage.swift "$here"/Stats/DrawnOnce.swift "$here"/Tests/MenuBar/*.swift
# Clipboard stack tests (Clip/, merged from ClipStack): private pasteboards, sample JSON, no network.
suite "$tmp/run-clip-tests" -- -target $app_target "$here/Lang.swift" "$here"/Tools/SupportFolder.swift "$here"/Clip/ClipStore.swift "$here"/Clip/ClipFilter.swift \
  "$here"/Clip/ClipFormat.swift "$here"/Clip/ClipKind.swift "$here"/Clip/PasteboardWatcher.swift "$here"/Clip/HaikuAPI.swift "$here"/Clip/OpenRouterAPI.swift "$here"/Clip/AiProxyAPI.swift "$here"/Clip/WordLookup.swift "$here"/Clip/VaultName.swift "$here"/Clip/PublicVault.swift "$here"/Clip/SavedCharacter.swift "$here"/Clip/SelectionDecode.swift "$here"/Clip/TronDecode.swift "$here"/Clip/DevDecode.swift \
  "$here/Tests/Clip/main.swift"
# Open-ports advice (Tools/PortAdvice.swift): pure rules, no live system.
suite "$tmp/run-port-tests" -- -target $app_target "$here/Lang.swift" "$here"/Tools/PortAdvice.swift "$here"/Tools/PortGroup.swift "$here"/Tools/Exposure.swift "$here/Tests/Ports/main.swift"
# Sharing a port (Tools/Tunnel.swift): start, link, stop, and nothing left open, with a pretend cloudflared in a temp home; no network.
# Starts and stops real programs, so it always runs.
mkdir -p "$tmp/tunnel-home"
suite live env CFFIXED_USER_HOME="$tmp/tunnel-home" "$tmp/run-tunnel-tests" -- -target $app_target "$here/Lang.swift" "$here"/Tools/Tunnel.swift "$here/Tests/Tunnel/main.swift"

# Notifications (Tools/Notice.swift, NoticeLog.swift): what a click opens, the switches, how often sessions ring, the history file.
suite "$tmp/run-notice-tests" -- -target $app_target "$here"/Tools/SupportFolder.swift "$here"/Tools/Notice.swift "$here"/Tools/NoticeLog.swift "$here/Tests/Notices/main.swift"

# New versions: which release is offered, and the line its notes carry for the notification.
suite "$tmp/run-release-tests" -- -target $app_target "$here"/Tools/ReleaseFeed.swift "$here/Tests/Release/main.swift"
# Updating itself: get.sh with made-up releases and apps, then the button of Settings › About up to the new version that opens.
# Nothing is shown and the installed app is left alone. They take half a minute, so they are remembered like the suites.
script_suite() {   # NAME SCRIPT FILE...
  local mark="$passed/run-$1-$({ print -r -- "$around"; cat "${@:2}" } | shasum -a 256 | cut -c1-40)"
  if [[ -z "$all_tests" && -e "$mark" ]]; then echo "$1: unchanged, passed earlier today"; return 0; fi
  touch "$tmp/run-$1.unproven"
  { if "$2" > "$tmp/run-$1.log" 2>&1; then rm "$tmp/run-$1.unproven"; touch "$mark"; else touch "$tmp/failed"; fi; cat "$tmp/run-$1.log" } &
}
get_sh="$here/../../get.sh"
script_suite update-tests "$here/Tests/update-test.sh" "$get_sh"
script_suite update-trial-tests "$here/Tests/UpdateTrial/test.sh" "$here"/Tests/UpdateTrial/{make.sh,main.swift,releases.py} "$get_sh" "$here"/Tools/Release{,Feed}.swift "$here/../index.html"
# What Dev Buddy uses itself (Buddy/AISpend.swift, Tools/UseMeter.swift): tokens, prices, adding up, processor time; no network.
suite "$tmp/run-spend-tests" -- -target $app_target "$here"/Tools/SupportFolder.swift "$here"/Tools/UseMeter.swift "$here"/Buddy/AISpend.swift "$here/Tests/Spend/main.swift"
# Usage log (Clip/UsageLog.swift), the Translate offer on the selection badge, and when a panel that opened by itself closes: temp folder, no network.
suite "$tmp/run-usage-tests" -- -target $app_target "$here"/Tools/SupportFolder.swift "$here"/Clip/UsageLog.swift "$here"/Clip/TranslateOffer.swift "$here"/Tools/PanelAlone.swift "$here/Tests/Usage/main.swift"

# Typing (Typing/): secrets in a text and where they are masked, the keyboard language per app, the counts; made-up secrets, no live system.
suite "$tmp/run-typing-tests" -- -target $app_target "$here"/Lang.swift "$here"/Typing/SecretScan.swift "$here"/Typing/PasteMask.swift "$here"/Typing/AppLanguage.swift "$here"/Typing/TypingNumbers.swift "$here"/Typing/VietEngine.swift "$here"/Tests/Typing/*.swift
# The button after a plain ⌘C (Clip/CopyOffer.swift): when it shows, how it gets rarer, where it stands, which shortcuts are on; made-up text.
suite "$tmp/run-copy-tests" -- -target $app_target "$here"/Lang.swift "$here"/Tools/SupportFolder.swift "$here"/Clip/ClipFilter.swift "$here"/Clip/TranslateOffer.swift "$here"/Clip/SelectionDecode.swift "$here"/Clip/TronDecode.swift "$here"/Clip/DevDecode.swift "$here"/Typing/SecretScan.swift "$here"/Clip/HotkeyPrefs.swift "$here"/Clip/UsageLog.swift "$here"/Clip/CopyOffer.swift "$here"/Clip/CopyWhat.swift "$here"/Clip/CopyKeys.swift "$here"/Clip/KeyLoop.swift "$here"/Clip/PasteboardWatcher.swift "$here"/Clip/SelectionGrabber.swift "$here"/Clip/NetInfo.swift "$here"/Clip/NetLookup.swift "$here"/Clip/NetLists.swift "$here"/Clip/NetTrust.swift "$here"/Clip/NetPage.swift "$here"/Buddy/ReadFetch.swift "$here"/Tests/Copy/net.swift "$here"/Tests/Copy/trust.swift "$here"/Tests/Copy/page.swift "$here"/Tests/Copy/grab.swift "$here/Tests/Copy/main.swift"

# ⌥⌘ touched alone and a flick of the pointer (Clip/FlickCode.swift, FlickSign.swift): what counts and where the names stand; shows nothing.
suite "$tmp/run-flick-tests" -- -target $app_target "$here"/Lang.swift "$here"/Clip/HotKey.swift "$here"/Clip/FlickCode.swift "$here"/Clip/FlickSign.swift "$here"/Clip/KeyLoop.swift "$here"/Clip/CopyKeys.swift "$here/Tests/Flick/main.swift"

# Mac Health rules (Health/HealthModel.swift, HealthRules.swift) and the SMART parser: made-up samples, no live system.
suite "$tmp/run-health-tests" -- -target $app_target "$here/Lang.swift" "$here"/Tools/SupportFolder.swift "$here"/Stats/Stats.swift "$here"/Stats/Trend.swift "$here"/Health/HealthModel.swift "$here"/Health/HealthRules.swift "$here"/Health/HealthLimits.swift "$here"/Health/HealthSuggest.swift "$here"/Health/HealthStore.swift "$here"/Health/HealthNative.swift "$here/Tests/Health/main.swift"

# ⌘Q never ends the app, and every ending leaves a line (Tools/Quit.swift).
suite "$tmp/run-quit-tests" -- -target $app_target "$here"/Tools/SupportFolder.swift "$here"/Tools/Quit.swift "$here/Tests/Quit/main.swift"

# Work mode (Tools/WorkMode.swift): display mode picking, saved values, root commands; made-up modes, no root, no display change.
suite "$tmp/run-work-tests" -- -target $app_target "$here"/Tools/WorkMode.swift "$here/Tests/WorkMode/main.swift"

# Permissions (Tools/PermissionRules.swift): which switched-on feature needs which permission, the count, what a click does.
suite "$tmp/run-perm-tests" -- -target $app_target "$here"/Lang.swift "$here"/Tools/PermissionRules.swift "$here"/Tools/PermissionAsk.swift "$here/Tests/Permissions/main.swift"

# Who is new to Dev Buddy, and the language they start in (Tools/FirstRun.swift). To see it: Tests/FirstRun/run.sh.
suite "$tmp/run-firstrun-tests" -- -target $app_target "$here"/Lang.swift "$here"/Tools/SupportFolder.swift "$here"/Tools/FirstRun.swift "$here/Tests/FirstRun/main.swift"

# Two Macs in step (Sync/SyncCore.swift): whose edit wins, what is never sent or removed, back to before.
suite "$tmp/run-sync-tests" -- -target $app_target "$here"/Sync/SyncCore.swift "$here"/Sync/SyncSecret.swift "$here/Tests/Sync/main.swift"
# Buddy to buddy (Buddy/ShareWire.swift, ShareTalk.swift): pairing, keys, sealed frames, file names and attacks, over a pipe.
suite "$tmp/run-share-tests" -- -target $app_target "$here/Lang.swift" "$here"/Tools/SupportFolder.swift "$here"/Buddy/ShareWire.swift "$here"/Buddy/ShareTalk.swift "$here"/Buddy/ShareCall.swift "$here"/Buddy/CallAudio.swift "$here"/Buddy/ShareChat.swift "$here"/Buddy/BuddyStorage.swift "$here"/Sync/SyncCore.swift "$here"/Sync/SyncWire.swift "$here"/Sync/SyncPair.swift "$here/Tests/Share/main.swift"

# The fill-in form (Clip/FormSheet.swift) and what steps aside for a popup (Tools/PopupRoom.swift): built, never shown.
# `run-form-tests --shots DIR` draws the form in every theme.
suite "$tmp/run-form-tests" -- -target $app_target "$here/Lang.swift" "$here"/Clip/VaultName.swift "$here"/Clip/FormRules.swift "$here"/Clip/FormSheet.swift "$here"/Tools/PopupRoom.swift "$here"/Tools/GlassPanel.swift "$here"/Buddy/BuddyTheme.swift "$here/Tests/Forms/main.swift"

# Command risk (Tools/CommandRisk.swift, agentic-ai's rules): every classifyBash case from its TS suite, plus Dev Buddy's roots.
suite "$tmp/run-command-tests" -- -target $app_target "$here/Lang.swift" "$here"/Tools/SupportFolder.swift "$here"/Tools/CommandTokenize.swift "$here"/Tools/CommandPaths.swift "$here"/Tools/CommandRisk.swift "$here/Tests/Command/main.swift"

# Dev › YouTube (Tools/YouTubeCaptions.swift): video ids, both subtitle formats, SRT and per-minute text; no network.
suite "$tmp/run-youtube-tests" -- -target $app_target "$here"/Tools/YouTubeCaptions.swift "$here/Tests/YouTube/main.swift"

# The habits (Habits/): the real rules from nep/src/domain in JavaScriptCore, a temp folder, a pinned clock.
# Habits/habit-core.js and Habits/ui are committed; they are built again here only when nep/ has its packages (npm ci in nep/).
habits_src=${here:h:h}/nep
if [[ -d "$habits_src/node_modules" ]]; then (cd "$habits_src" && npm run --silent build:core >/dev/null && npm run --silent build:devbuddy >/dev/null); fi
suite "$tmp/run-habit-tests" "$here/Habits/habit-core.js" -- -target $app_target "$here/Lang.swift" "$here"/Tools/SupportFolder.swift "$here"/Habits/*.swift "$here"/Agent/*.swift "$here"/Stats/Stats.swift "$here"/Stats/Trend.swift "$here"/Health/HealthModel.swift "$here"/Health/HealthLimits.swift "$here"/Health/HealthRules.swift "$here"/Clip/SavedCharacter.swift "$here/Tests/Habits/main.swift" -framework JavaScriptCore -framework WebKit -framework AppKit

# What agents may do (Agent/): the list, habits, follows, characters, undo and the socket; temp folders, no network.
suite "$tmp/run-agent-tests" "$here/Habits/habit-core.js" -- -target $app_target "$here/Lang.swift" "$here"/Tools/SupportFolder.swift "$here"/Habits/HabitCore.swift "$here"/Habits/HabitStore.swift "$here"/Clip/SavedCharacter.swift "$here"/Agent/AgentSocket.swift "$here"/Agent/AgentCore.swift "$here"/Agent/AgentLog.swift "$here"/Agent/AgentHabits.swift "$here"/Agent/AgentMac.swift "$here"/Agent/AgentFollows.swift "$here"/Agent/AgentCharacters.swift "$here"/Stats/Stats.swift "$here"/Stats/Trend.swift "$here"/Health/HealthModel.swift "$here"/Health/HealthLimits.swift "$here"/Health/HealthRules.swift "$here/Tests/Agent/main.swift" -framework JavaScriptCore

# The cat, robot or Archi beside the pointer (Pointer/): what is kept, changed and given back, with a pretend system, and how it moves.
pointer_core=("$here/Buddy/BuddyPen.swift" "$here"/Pointer/{PointerImage,PointerServer,PointerKeeper,PointerArt,Creature,CreatureRobot,CreatureArchi,CreatureGolem,CreatureArt,PointerRest}.swift)
suite "$tmp/run-pointer-tests" -- -target $app_target "${pointer_core[@]}" "$here"/Pointer/Archi{Sheet,Actor,Zap}.swift "$here/Tests/Pointer/main.swift"
# The pictures of Archi themselves, made from the solid Archi: feet on the ground, no jump from one act to the next, their fire.
suite "$tmp/run-pointerpictures-tests" "$here/Pointer/Creature.metal" -- -target $app_target "${pointer_core[@]}" "$here"/Pointer/Archi*.swift "$here/Pointer/CreaturePainter.swift" "$here/Lang.swift" "$here"/Tools/SupportFolder.swift "$here"/Stats/{EaseOff,Trend,Stats}.swift \
  "$here"/Buddy/Buddy{Face,Antics,Emote,Cast,Art,Knacks,3D,Cat3D,Archi,Bolt}.swift "$here"/Tests/PointerPictures/*.swift

# The terminal (Term/): the parser, the packed scrollback, find, the server list, what is saved, the log commands, whole and cut
#    at random places; the keys and what is folded.
term_core=("$here/Lang.swift" "$here"/Term/TermCell.swift "$here"/Term/TermHistory.swift "$here"/Term/TermCore.swift "$here"/Term/TermPty.swift "$here"/Term/TermTrace.swift "$here"/Term/TermPulse.swift "$here"/Term/TermPass.swift "$here"/Term/TermKeyIn.swift "$here"/Term/TermSafe.swift "$here"/Tools/KeychainQuiet.swift "$here"/Term/TermSession.swift "$here"/Term/TermServers.swift "$here"/Term/TermStore.swift "$here"/Term/TermMeter.swift "$here"/Term/TermSpace.swift "$here"/Term/TermLibrary.swift "$here"/Term/TermWatch.swift "$here"/Term/TermRecall.swift "$here"/Term/TermFolder.swift "$here"/Term/TermNaming.swift "$here"/Term/TermGroup.swift)
sftp_core=("${term_core[@]}" "$here"/Term/TermSftp.swift "$here"/Term/TermFiles.swift)
suite "$tmp/run-term-tests" -- -target $app_target "${term_core[@]}" "$here"/Term/TermKeys.swift "$here"/Term/TermAside.swift "$here/Tests/Term/main.swift"
# The same with real programs on a pseudo-terminal (a shell, vim, less, top, a pretend ssh); no network. Always runs.
suite live env SECRET_X=1 "$tmp/run-termpty-tests" "$here/Tests/TermPty/fake-ssh.sh" -- -target $app_target "${term_core[@]}" "$here/Tests/TermPty/main.swift"
# Passwords of servers: a keychain file of its own, made-up passwords, the same pretend ssh.
suite live "$tmp/run-termpass-tests" "$here/Tests/TermPty/fake-ssh.sh" -- -target $app_target "${term_core[@]}" "$here/Tests/TermPass/main.swift"
# A lost connection (Term/TermPulse.swift): macOS's own ssh and sshd on this Mac alone, and relays that stop passing bytes.
suite live "$tmp/run-termlost-tests" -- -target $app_target "${term_core[@]}" "$here"/Tests/TermLost/*.swift
# Its window, never shown: who gets what is typed in several screens, and the words and keys on the buttons.
suite live "$tmp/run-termwindow-tests" "$here/Tests/TermPty/fake-ssh.sh" -- -target $app_target "$here/Lang.swift" "$here"/Term/*.swift "$here"/Clip/{VaultName,FormRules,FormSheet}.swift "$here"/Tools/{PopupRoom,GlassPanel,SupportFolder,KeychainQuiet}.swift "$here/Buddy/BuddyTheme.swift" "$here/Tests/TermWindow/main.swift"
suite live "$tmp/run-termsftp-tests" "$here/Tests/TermPty/fake-ssh.sh" -- -target $app_target "${sftp_core[@]}" "$here/Tests/TermSftp/main.swift"
suites_done

# 1. Menu bar app (+ CPU/RAM and Claude quota in the status item, right-click dashboard)
config_root=$now_root
if [[ -n "$package" ]]; then config_root=; fi   # empty in a download: the server is inside the app
cat > "$tmp/NowConfig.swift" <<SWIFT
// Generated by build.sh.
enum NowConfig {
    static let root = "$config_root"
    static let port = "${NOW_PORT:-4400}"
}
SWIFT
# The everyday build keeps the compiled pieces and compiles only what changed (swiftc-incremental.sh: 58 s down to a few for
# a changed line). A download and --all-tests compile everything from scratch. The module name is what swiftc took from the
# output's name before.
typeset -a app_flags=(-O -j8 -module-name DevTools -target $app_target \
  -framework AppKit -framework WebKit -framework JavaScriptCore -framework Carbon -framework NaturalLanguage \
  -framework CoreWLAN -framework IOKit -framework SystemConfiguration)
typeset -a app_sources=("$here/main.swift" "$here/DevTools.swift" "$here/Lang.swift" "$here"/{Stats,Now,Tools,Clip,Typing,Health,Buddy,Habits,Agent,AgentHost,Term,Pointer,Sync}/*.swift)
if [[ -n "$all_tests" ]]; then
  swiftc $app_flags "${app_sources[@]}" "$tmp/Tones.swift" "$tmp/NowConfig.swift" -o "$tmp/DevTools"
else
  "$here/swiftc-incremental.sh" --generated "$tmp/Tones.swift" --generated "$tmp/NowConfig.swift" $app_flags "${app_sources[@]}" -o "$tmp/DevTools"
fi

# Gives the original pointers back when the app is gone, however it went (Pointer/Guard/main.swift).
swiftc -O -target $app_target -o "$tmp/PointerGuard" "${pointer_core[@]}" "$here/Pointer/Guard/main.swift"

# 2. Widget extension. Compiled in two steps so the compiler emits the constant values that
#    appintentsmetadataprocessor needs; without Metadata.appintents the widget buttons do nothing.
print -r -- '["AppIntent","EntityQuery","AppEntity","TransientEntity","AppEnum","AppShortcutsProvider","AnyResolverProviding","AppIntentsPackage","DynamicOptionsProvider","WidgetConfigurationIntent"]' > "$tmp/protocols.json"
xcrun swiftc -frontend -c -primary-file "$here/DevToolsWidget.swift" -target $target -sdk "$sdk" \
  -parse-as-library -application-extension -O -module-name DevToolsWidget -o "$tmp/widget.o" \
  -emit-const-values-path "$tmp/DevToolsWidget.swiftconstvalues" -const-gather-protocols-file "$tmp/protocols.json"
swiftc -target $target -application-extension "$tmp/widget.o" -o "$tmp/DevToolsWidget" \
  -Xlinker -e -Xlinker _NSExtensionMain -framework WidgetKit -framework SwiftUI -framework AppIntents
print -r -- "$here/DevToolsWidget.swift" > "$tmp/sources.txt"
print -r -- "$tmp/DevToolsWidget.swiftconstvalues" > "$tmp/consts.txt"
xcrun appintentsmetadataprocessor --output "$tmp/meta" --force --quiet-warnings \
  --toolchain-dir "$(xcode-select -p)/Toolchains/XcodeDefault.xctoolchain" --module-name DevToolsWidget \
  --sdk-root "$sdk" --xcode-version "$(xcodebuild -version | awk '/Build/{print $3}')" \
  --platform-family macOS --deployment-target 14.0 --target-triple $target \
  --binary-file "$tmp/DevToolsWidget" --source-file-list "$tmp/sources.txt" --swift-const-vals-list "$tmp/consts.txt" 2>/dev/null
[[ -f "$tmp/meta/Metadata.appintents/extract.actionsdata" ]] || { echo "App Intents metadata missing" >&2; exit 1; }

# 3. Assemble bundle
if [[ -z "$package$into" ]]; then pkill -x DevTools 2>/dev/null || true; fi
rm -rf "$app"
# The app was called Dev Tools until 1.18: the old copy goes, so Spotlight and Login Items show one app.
# Same bundle id and signature, so permissions and keys carry over; the app re-points Mac Health at itself on launch.
if [[ -z "$package$into" ]]; then rm -rf "$out/Dev Tools.app"; fi
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources" "$appex/Contents/MacOS" "$appex/Contents/Resources"
# The names of the functions are half of the program and are read only when a crash report is: they go in packed, 1 MB
# instead of 13 (crash-names.sh puts them back into a report). Looked at before packing, for package.sh cannot see inside.
dsymutil "$tmp/DevTools" -o "$tmp/DevTools.dSYM" 2>/dev/null
if [[ -n "$package" ]] && grep -rqF "$HOME" "$tmp/DevTools.dSYM"; then echo "The function names contain a path from this Mac" >&2; exit 1; fi
aa archive -a lzma -d "$tmp/DevTools.dSYM" -o "$app/Contents/Resources/DevTools.dSYM.aar"
strip -x "$tmp/DevTools"
mv "$tmp/DevTools" "$app/Contents/MacOS/DevTools"
mv "$tmp/PointerGuard" "$app/Contents/MacOS/PointerGuard"
cp "$here/Pointer/Creature.metal" "$app/Contents/Resources/Creature.metal"   # compiled when it runs (Pointer/CreaturePainter.swift)
cp "$here/../index.html" "$app/Contents/Resources/index.html"
cp "$here/Habits/habit-core.js" "$app/Contents/Resources/habit-core.js"   # the habit rules, run by Habits/HabitCore.swift
cp "$here/Buddy/DayView.metal" "$app/Contents/Resources/DayView.metal"   # the view on the card of today, compiled when it runs (Buddy/BuddyDayPainter.swift)
cp "$here/Clip/popular-sites.xz" "$app/Contents/Resources/popular-sites.xz"   # the best-known sites, for the card of a copied link (Clip/NetTrust.swift)
cp -R "$here/Habits/ui" "$app/Contents/Resources/habit-ui"               # the habit screens, the Habits tab (Habits/HabitTab.swift)
[[ -f "$here/AppIcon.icns" ]] && cp "$here/AppIcon.icns" "$app/Contents/Resources/AppIcon.icns"
mv "$tmp/DevToolsWidget" "$appex/Contents/MacOS/DevToolsWidget"
cp -R "$tmp/meta/Metadata.appintents" "$appex/Contents/Resources/"

cat > "$app/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>CFBundleName</key><string>Dev Buddy</string>
  <key>CFBundleDisplayName</key><string>Dev Buddy</string>
  <key>CFBundleIdentifier</key><string>local.devtools.menubar</string>
  <key>CFBundleExecutable</key><string>DevTools</string>
  <key>CFBundleIconFile</key><string>AppIcon</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>$version</string>
  <key>CFBundleVersion</key><string>$build</string>
  <key>DevToolsCommit</key><string>$commit</string>
  <key>DevToolsBuilt</key><string>$(date -u +%Y-%m-%dT%H:%M:%SZ)</string>
  <key>LSMinimumSystemVersion</key><string>26.0</string>
  <key>LSUIElement</key><true/>
  <key>NSMicrophoneUsageDescription</key><string>The buddy listens only while you hold its key, after you click its microphone, or while its talking screen is open, to turn what you say into text, and during a voice call you made or answered, to send your voice to the other Mac.</string>
  <key>NSSpeechRecognitionUsageDescription</key><string>Turns what you say to the buddy into text. Unless macOS can do it on this Mac, the sound goes to Apple to be recognized. With the microphone button the text waits in the chat box until you press Return; on the talking screen each sentence is sent to the model by itself when you stop speaking.</string>
  <key>NSAppTransportSecurity</key><dict><key>NSAllowsLocalNetworking</key><true/></dict>
  <key>NSLocalNetworkUsageDescription</key><string>Sends files, messages, pings and calls to other Dev Buddies: your own Macs on Tailscale, and Macs on this network only while you let them in. Each file waits for a yes on the other Mac.</string>
  <key>NSAppleEventsUsageDescription</key><string>When you press the send shortcut, Dev Buddy asks Finder which files are selected, to send them to another Dev Buddy. Nothing else is read.</string>
  <key>NSServices</key><array><dict>
    <key>NSMenuItem</key><dict><key>default</key><string>Send to Another Buddy</string></dict>
    <key>NSMessage</key><string>sendToBuddy</string>
    <key>NSPortName</key><string>Dev Buddy</string>
    <key>NSSendFileTypes</key><array><string>public.item</string></array>
    <key>NSRequiredContext</key><dict/>
  </dict></array>
  <key>NSBonjourServices</key><array><string>_devbuddy._tcp</string></array>
  <key>LSEnvironment</key><dict><key>MallocSpaceEfficient</key><string>1</string></dict>
  <key>CFBundleURLTypes</key><array><dict>
    <key>CFBundleURLName</key><string>local.devtools</string>
    <key>CFBundleURLSchemes</key><array><string>devtools</string></array>
  </dict></array>
</dict></plist>
PLIST

cat > "$appex/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>CFBundleIdentifier</key><string>local.devtools.menubar.widget</string>
  <key>CFBundleExecutable</key><string>DevToolsWidget</string>
  <key>CFBundleName</key><string>Dev Buddy Widget</string>
  <key>CFBundleDisplayName</key><string>Dev Buddy</string>
  <key>CFBundlePackageType</key><string>XPC!</string>
  <key>CFBundleShortVersionString</key><string>$version</string>
  <key>CFBundleVersion</key><string>$build</string>
  <key>LSMinimumSystemVersion</key><string>14.0</string>
  <key>NSExtension</key><dict>
    <key>NSExtensionPointIdentifier</key><string>com.apple.widgetkit-extension</string>
  </dict>
</dict></plist>
PLIST

# NOW server, Rust part (now/server, standard library only: cargo needs no network). It goes to now/bin/now-server,
# which bin/now-dash-service runs in front of Node. Without cargo a source build keeps the Node-only server.
cargo=$(whence -p cargo || true); [[ -n "$cargo" || ! -x "$HOME/.cargo/bin/cargo" ]] || cargo="$HOME/.cargo/bin/cargo"
if [[ -n "$cargo" ]]; then
  # The home folder is written as ~ in the binary: package.sh refuses a build that carries a path of this Mac.
  RUSTFLAGS="--remap-path-prefix=$HOME=~" "$cargo" test --release --locked -q --manifest-path "$now_root/server/Cargo.toml" 2>&1 | grep -E "^test result|FAILED|panicked"
  RUSTFLAGS="--remap-path-prefix=$HOME=~" "$cargo" build --release --locked -q --manifest-path "$now_root/server/Cargo.toml"
  # Stripped here: cargo's own strip (rust-objcopy) can abort, which leaves symbols holding paths of this Mac.
  strip -S -x -o "$now_root/server/target/release/now-server.stripped" "$now_root/server/target/release/now-server"
  # Copied only when it changed: a newer file in now/bin restarts the running server (step 5).
  cmp -s "$now_root/server/target/release/now-server.stripped" "$now_root/bin/now-server" || cp "$now_root/server/target/release/now-server.stripped" "$now_root/bin/now-server"
elif [[ -n "$package" ]]; then
  echo "cargo is missing: a download needs the Rust NOW server. Install Rust from https://rustup.rs" >&2; exit 1
fi

# A download carries the NOW server and its packages. Only Node has to be on the Mac, and only to switch the server on.
if [[ -n "$package" ]]; then
  now_in="$app/Contents/Resources/now"
  mkdir -p "$now_in/mcp"
  for f in server.js package.json ai.example.json LICENSE bin launchd src public; do cp -R "$now_root/$f" "$now_in/"; done
  for f in server.js package.json package-lock.json; do cp "$now_root/mcp/$f" "$now_in/mcp/"; done
  (cd "$now_in/mcp" && npm ci --omit=dev --ignore-scripts --no-audit --no-fund --silent)
  cp "$here/../../get.sh" "$app/Contents/Resources/get.sh"   # Settings › About › Update runs it
fi

# 4. Sign inside-out. Widget extensions must be sandboxed.
#    With the fixed local certificate (make-cert.sh, run once) macOS sees every build as the same app,
#    so the Accessibility grant the clipboard needs for auto-paste survives rebuilds. Ad hoc otherwise.
sign_hash=
for name in "dev-toolkit-mac local signing" "Dev Tools local signing"; do   # the first is the older name
  sign_hash=$(security find-certificate -c "$name" -Z "$HOME/Library/Keychains/login.keychain-db" 2>/dev/null \
    | awk '/SHA-1 hash:/ {print $3; exit}' || true)
  if [[ -n "$sign_hash" ]]; then break; fi
done
if [[ -n "$package" && -z "$sign_hash" ]]; then echo "No signing certificate. Run make-cert.sh first." >&2; exit 1; fi
sign=${sign_hash:--}
if [[ -n "$into" ]]; then sign=-; fi
codesign --force -s "$sign" --entitlements "$here/DevToolsWidget.entitlements" "$appex"
[[ -x "$app/Contents/Resources/now/bin/now-server" ]] && codesign --force -s "$sign" "$app/Contents/Resources/now/bin/now-server"
codesign --force -s "$sign" "$app/Contents/MacOS/PointerGuard"
codesign --force -s "$sign" "$app"
rm -rf "$tmp"

if [[ -n "$package" ]]; then echo "Packaged: $app"; exit 0; fi
if [[ -n "$into" ]]; then echo "Built, not installed: $app"; exit 0; fi

# 5. NOW server under launchd. Reinstalled only when missing or pointing at another folder (a reinstall restarts it).
#    A new install leaves it off (Settings › General turns it on); a moved repo keeps whatever the switch says.
agent="$HOME/Library/LaunchAgents/io.github.archi-ai-labs.now-dash.plist"
if [[ "$(plutil -extract WorkingDirectory raw "$agent" 2>/dev/null)" != "$now_root" \
   || "$(plutil -extract ProgramArguments.0 raw "$agent" 2>/dev/null)" != *"/Dev Tools NOW Server" ]]; then
  typeset -a off=()
  disabled=$(launchctl print-disabled "gui/$UID" 2>/dev/null || true)
  if [[ ! -f "$agent" || "$disabled" == *'"io.github.archi-ai-labs.now-dash" => disabled'* ]]; then off=(--off); fi
  NOW_PORT="${NOW_PORT:-4400}" "$now_root/bin/install-service" $off
else
  # Node keeps the code it started with: restart a running server when its source is newer.
  server_pid=$(launchctl list io.github.archi-ai-labs.now-dash 2>/dev/null | awk -F'[ ;]+' '/"PID"/ {print $(NF-1)}' || true)
  if [[ -n "$server_pid" ]]; then
    started=$(mktemp)
    TZ= touch -d "$(date -u -r $(( $(date +%s) - $(ps -o etime= -p "$server_pid" | awk -F'[-:]' '{s=0; n=NF; s=$n+60*$(n-1); if(n>2)s+=3600*$(n-2); if(n>3)s+=86400*$(n-3); print s}') )) +%Y-%m-%dT%H:%M:%SZ)" "$started"
    if [[ -n "$(find "$now_root/server.js" "$now_root/src" "$now_root/bin" -type f -newer "$started" | head -1)" ]]; then
      launchctl kickstart -k "gui/$UID/io.github.archi-ai-labs.now-dash" || true
    fi
    rm -f "$started"
  fi
fi

# 6. Mac Health readings: launchd runs a fixed script that calls this app, so a rebuild needs nothing. Installs from before
#    that pointed launchd at the app's binary, which macOS refuses after every rebuild: moved over once.
health_agent="$HOME/Library/LaunchAgents/local.devtools.mac-health.plist"
if [[ "$(plutil -extract ProgramArguments.0 raw "$health_agent" 2>/dev/null)" == *.app/* ]]; then
  "$app/Contents/MacOS/DevTools" --health install >/dev/null || echo "Mac Health readings did not restart: run mac-health install" >&2
fi

/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister -f "$app"
/System/Library/CoreServices/pbs -update 2>/dev/null || true   # Finder's Services menu learns "Send to Another Buddy"
open "$app"
echo "Built and launched: $app"
