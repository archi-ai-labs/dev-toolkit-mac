import AppKit

/// Feeds EaseOff with what the app has just read, and tells the page. No timer and no reading of its own.
extension AppDelegate {
    func readEase() {
        let t = ProcessInfo.processInfo.systemUptime, r = EaseOff.Reading(
            cpu: cpu?.total, queue: Sampler.queue(), celsius: t - sensorsAt < 15 ? sensorsNow?.chipC : nil, thermal: Sampler.thermal(),
            memory: memory?.usedPercent, pressure: Sampler.pressure(), lowPower: ProcessInfo.processInfo.isLowPowerModeEnabled)
        let was = easing
        easing.read(r, now: t)
        if easing != was { applyEase() } else { calmNow() }   // what NOW drew since the last time, or was not there to be told
    }
    /// From the page: a choice in Settings, or nil for "Turn back on" under the line that says it was lowered.
    func setEase(_ c: EaseChoice?) {
        if let c { easeChoice = c; c.save() } else { easing.waive() }
        applyEase()
    }
    private func applyEase() {
        Ease.now = easing.shown(easeChoice)
        calmNow()
        PointerPet.shared.eased()
        if popover.isShown { pushStatsToPage() }
    }
    /// NOW's own page: what repeats for ever stops where it is, and goes on from there afterwards. Nothing else is touched.
    private func calmNow() {
        let calm = Ease.now > .full
        guard calm || nowHeld, popover.isShown, let v = nowWeb, !v.isHidden else { return }
        nowHeld = calm
        v.evaluateJavaScript("""
        (calm => { const held = window.__held ??= new Set();
          if (calm) document.getAnimations().forEach(a => { if (a.playState === 'running' && a.effect?.getTiming().iterations === Infinity) { a.pause(); held.add(a) } });
          else { held.forEach(a => { if (a.playState === 'paused') a.play() }); held.clear() }
          held.forEach(a => { if (!a.effect?.target?.isConnected) held.delete(a) }) })(\(calm))
        """)
    }
    /// What the page needs: how much it may move, and what the line says, if anything.
    var easePage: [String: Any] {
        var out: [String: Any] = ["level": Ease.now.name]
        if easing.says(easeChoice), let c = easing.cause { out["cause"] = c.rawValue; out["calming"] = easing.calming }
        return out
    }
}
