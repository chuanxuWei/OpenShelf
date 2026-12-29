import AppKit

// Exercises actual AppKit layout in a separate process without touching the user's shelves.
enum EntranceTest {
  static func run() {
    let window = Panel(Shelf())
    app.windows.append(window)
    window.center()
    let target = window.frame
    let start = ProcessInfo.processInfo.systemUptime
    window.present(fromShake: true)
    var peak: CGFloat = 0
    var samples = 0
    let timer = Timer(timeInterval: 1.0 / 120, repeats: true) { timer in
      let elapsed = ProcessInfo.processInfo.systemUptime - start
      peak = max(peak, window.frame.width)
      samples += 1
      guard elapsed > 0.4 else { return }
      timer.invalidate()
      precondition(window.frame == target && window.alphaValue == 1)
      precondition(window.scroll.alphaValue == 1 && window.zone.frame.size == target.size)
      print(
        "AppKit entrance finished, peak width", peak, "settled", target.size, "samples", samples)
      print(
        "System locale", Locale.preferredLanguages.first ?? "-", "label", window.state.displayName)
      let initial = Language.current
      let menu = languageMenu().submenu!
      (menu.items[2] as! Action).run()
      precondition(window.state.displayName == "暂存架" && window.pin.toolTip == "固定并保存到本机")
      (menu.items[1] as! Action).run()
      precondition(window.state.displayName == "Shelf" && window.pin.toolTip == "Pin Shelf")
      (menu.items[0] as! Action).run()
      Language.current = initial
      print("Live language switching passed")
      NSApp.terminate(nil)
    }
    RunLoop.main.add(timer, forMode: .common)
  }
}
