import Foundation

// Gives the original pointers back when the app that changed them is gone: quit, crashed or killed.
//   PointerGuard FOLDER
// It sleeps on the app's claim, which the kernel frees when the app dies, so it costs no processor time.
// It runs in a session of its own and ignores the polite signals, or what ends the app would end it too.

for s in [SIGTERM, SIGINT, SIGHUP, SIGPIPE] { signal(s, SIG_IGN) }
guard CommandLine.arguments.count == 2, let server = SystemPointers(),
      let keeper = try? PointerKeeper(server: server, folder: URL(fileURLWithPath: CommandLine.arguments[1])) else { exit(2) }
print("ready"); fflush(stdout)
guard keeper.claim(wait: true) else { exit(3) }
for _ in 0..<5 {
    if (try? keeper.restore()) != nil { exit(0) }
    usleep(400_000)
}
exit(1)
