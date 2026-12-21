# Trying buddy-to-buddy sharing on one Mac

`fake-buddy.sh` is a second buddy that runs in the Terminal. It speaks the same wire as Dev Buddy (it is built from
`Buddy/ShareWire.swift`, `ShareTalk.swift` and `ShareNet.swift`), with its own signing key and port in
`$TMPDIR/devbuddy-fake` and never the keychain. Dev Buddy sees it as another Mac on the LAN.

`main.swift` here is the automatic test (`build.sh` runs it); `FakeBuddy.swift` is the fake buddy.

## Steps

Dev Buddy must be on (the buddy on screen).

1. Dev Buddy sends: run `fake-buddy.sh serve`, drop a file on the buddy › Send to another buddy…, pick Fake Buddy
   (marked "! On the LAN"). Check the time it gives before Send, then the progress. The file lands in
   `$TMPDIR/devbuddy-fake/inbox`.
2. Dev Buddy receives: first `fake-buddy.sh send ~/some/file` with the LAN closed: it is cut off at once.
   Then buddy menu › Other buddies, switch on “Let the LAN send to me” in the sheet, and send again. The buddy asks
   Receive/Decline, says it is a Mac on the LAN sending for the first time, and gives the time it takes.
   `mkfile 300m /tmp/big.bin` and `fake-buddy.sh send /tmp/big.bin --slow 5` shows the progress at 5 MB/s.
   Try Decline, Stop while it comes, and no answer for a minute. After one file is taken, the next one from the
   fake says "sent to you before".
3. Attacks (LAN open, except `closed`): `fake-buddy.sh attack forged|name|oversend|replay|quiet|closed`.
   Run `closed` last, with the LAN closed: five failures block 127.0.0.1 for ten minutes. Quit and reopen Dev Buddy to clear it.

## What one Mac can't show

Your own Macs over Tailscale (a Mac can't reach its own Tailscale address), the Local Network and firewall prompts
on another Mac, the real speed, and Wi-Fi that blocks Bonjour between devices.
