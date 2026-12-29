import AppKit
import Carbon

class Action: NSMenuItem {
  let block: () -> Void
  init(_ title: String, _ block: @escaping () -> Void) {
    self.block = block
    super.init(title: title, action: #selector(run), keyEquivalent: "")
    target = self
  }
  required init(coder: NSCoder) { fatalError() }
  @objc func run() { block() }
}

func languageMenu() -> NSMenuItem {
  let parent = NSMenuItem(title: tr("Language", "语言"), action: nil, keyEquivalent: "")
  let choices = NSMenu()
  for language in Language.allCases {
    let option = Action(language.title) {
      Language.current = language
      for window in app.windows { window.localize() }
    }
    option.state = Language.current == language ? .on : .off
    choices.addItem(option)
  }
  parent.submenu = choices
  return parent
}

func fileDragMenu() -> NSMenuItem {
  let current = FileDragMode.load()
  let parent = NSMenuItem(title: tr("Drag Files Out", "文件拖出方式"), action: nil, keyEquivalent: "")
  let choices = NSMenu()
  for mode in FileDragMode.allCases {
    let item = Action(
      mode == .move ? tr("Move (hold ⌥ to copy)", "移动（按住 ⌥ 复制）") : tr("Always Copy", "始终复制")
    ) { mode.save() }
    item.state = mode == current ? .on : .off
    choices.addItem(item)
  }
  parent.submenu = choices
  return parent
}

class DropZone: NSView {
  var receive: (([Item]) -> Void)?
  var highlight: ((Bool) -> Void)?
  func enable() { registerForDraggedTypes(Item.types) }
  override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
    if let source = sender.draggingSource as? NSView, source.isDescendant(of: self) { return [] }
    highlight?(true)
    return sender.draggingSourceOperationMask.contains(.copy) ? .copy : .generic
  }
  override func draggingExited(_ sender: NSDraggingInfo?) { highlight?(false) }
  override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
    highlight?(false)
    let items = Item.read(sender.draggingPasteboard)
    if items.isEmpty { return false }
    receive?(items)
    return true
  }
  override func draggingEnded(_ sender: NSDraggingInfo) { highlight?(false) }
}

class MenuDrop: DropZone {
  override func mouseDown(with event: NSEvent) { app.menu(self) }
  override func rightMouseDown(with event: NSEvent) { app.menu(self) }
}

class App: NSObject, NSApplicationDelegate {
  let status = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
  var windows: [Panel] = []
  var recent: [Shelf] = []
  var shake = Shake()
  var triggered = false
  var dragCount = -1
  var hotKeys: [EventHotKeyRef?] = []
  var shaking = !UserDefaults.standard.bool(forKey: "disableShake")
  let storage = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
    .appendingPathComponent("OpenShelf/pinned.plist")

  func applicationDidFinishLaunching(_ notification: Notification) {
    #if ENTRANCE_TEST
      EntranceTest.run()
    #elseif DRAG_TEST
      Fixture.run()
    #else
      NSApp.applicationIconImage = symbol("square.stack.3d.up.fill")
      let button = status.button!
      button.image = NSImage(
        systemSymbolName: "square.stack.3d.up", accessibilityDescription: "OpenShelf")
      let zone = MenuDrop(frame: button.bounds)
      zone.autoresizingMask = [.width, .height]
      button.target = self
      button.action = #selector(showMenu(_:))
      zone.enable()
      zone.receive = { app.create(items: $0) }
      zone.highlight = { button.highlight($0) }
      button.addSubview(zone)
      if FileManager.default.fileExists(atPath: storage.path) {
        do {
          let saved = try PropertyListDecoder().decode(
            [Shelf].self, from: Data(contentsOf: storage))
          for shelf in saved { create(shelf: shelf) }
        } catch {
          let alert = NSAlert(error: error)
          alert.informativeText =
            tr(
              "Could not load pinned shelves. OpenShelf will quit to protect your data.\n",
              "无法读取固定架，已停止启动以保护原数据。\n") + error.localizedDescription
          alert.runModal()
          NSApp.terminate(nil)
          return
        }
      }
      registerKeys()
      let timer = Timer(timeInterval: 1.0 / 60, repeats: true) { _ in app.poll() }
      RunLoop.main.add(timer, forMode: .common)
      if windows.isEmpty { create() }
    #endif
  }

  func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool
  {
    if !flag { create() }
    return true
  }

  func registerKeys() {
    var type = EventTypeSpec(
      eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
    InstallEventHandler(
      GetApplicationEventTarget(),
      { _, event, _ in
        var key = EventHotKeyID()
        GetEventParameter(
          event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID), nil,
          MemoryLayout<EventHotKeyID>.size, nil, &key)
        if key.id == 1 { app.create() } else { app.clipboard() }
        return noErr
      }, 1, &type, nil, nil)
    for (i, code) in [kVK_ANSI_D, kVK_ANSI_V].enumerated() {
      var ref: EventHotKeyRef?
      RegisterEventHotKey(
        UInt32(code), UInt32(cmdKey | optionKey | controlKey),
        EventHotKeyID(signature: 0x4f53_4846, id: UInt32(i + 1)), GetApplicationEventTarget(), 0,
        &ref)
      hotKeys.append(ref)
    }
  }

  func poll() {
    for panel in windows {
      panel.finishMove()
      panel.updateControls()
    }
    guard shaking, NSEvent.pressedMouseButtons & 1 != 0 else {
      if triggered || dragCount != -1 {
        shake = Shake()
        triggered = false
        dragCount = -1
      }
      return
    }
    guard !triggered else { return }
    if windows.contains(where: { $0.trackingMove || !$0.canvas.outgoing.isEmpty }) { return }
    let pb = NSPasteboard(name: .drag)
    guard pb.availableType(from: Item.types) != nil else { return }
    if dragCount != pb.changeCount {
      shake = Shake()
      dragCount = pb.changeCount
    }
    let point = NSEvent.mouseLocation
    if shake.feed(point, at: ProcessInfo.processInfo.systemUptime) {
      triggered = true
      if !windows.contains(where: { $0.isVisible && $0.frame.contains(point) }) {
        create(transient: true)
      }
    }
  }

  func create(shelf: Shelf = Shelf(), items: [Item] = [], transient: Bool = false) {
    var state = shelf
    state.append(items)
    let reusable = transient ? windows.first(where: { $0.canReuse }) : nil
    let panel = reusable ?? Panel(state)
    let p = NSEvent.mouseLocation
    let screen = NSScreen.screens.first { $0.frame.contains(p) } ?? NSScreen.main!
    let bounds = screen.visibleFrame
    var origin = shelfOrigin(
      at: p, size: panel.frame.size, bounds: bounds, shakeCenter: transient ? shake.center : nil)
    if !transient {
      for _ in 0..<windows.count
      where windows.contains(where: {
        abs($0.frame.minX - origin.x) < 28 && abs($0.frame.minY - origin.y) < 28
      }) {
        origin.y -= 44
        origin.x += 32
      }
    }
    if reusable != nil { panel.orderOut(nil) }
    panel.setFrameOrigin(origin)
    panel.clamp()
    if reusable == nil { windows.append(panel) }
    panel.present(fromShake: transient)
    if transient { panel.expireAfterDrag() }
  }

  func save() {
    do {
      try FileManager.default.createDirectory(
        at: storage.deletingLastPathComponent(), withIntermediateDirectories: true)
      let data = try PropertyListEncoder().encode(windows.map(\.state).filter(\.pinned))
      try data.write(to: storage, options: .atomic)
    } catch { NSAlert(error: error).runModal() }
  }

  func clipboard() {
    let batch = Item.read(.general)
    if batch.isEmpty { NSSound.beep() } else { create(items: batch) }
  }

  @objc func showMenu(_ sender: NSButton) { menu(sender) }

  func menu(_ sender: NSView) {
    let menu = NSMenu()
    menu.addItem(
      Action(tr("New Shelf   ", "新建暂存架   ") + (hotKeys[0] == nil ? "" : "⌃⌥⌘D")) { app.create() })
    menu.addItem(
      Action(tr("New Shelf from Clipboard   ", "从剪贴板新建   ") + (hotKeys[1] == nil ? "" : "⌃⌥⌘V")) {
        app.clipboard()
      })
    for panel in windows {
      menu.addItem(
        Action(
          "\(panel.state.pinned ? "📌" : "◇") \(panel.state.displayName)   ·   \(panel.state.items.count)"
        ) {
          panel.reveal()
        })
    }
    if !recent.isEmpty {
      menu.addItem(.separator())
      for s in recent {
        menu.addItem(
          Action(
            tr("Restore  ", "恢复  ")
              + "\(s.items.first?.title.prefix(20) ?? "")  ·  \(s.items.count)"
          ) {
            app.recent.removeAll { $0.id == s.id }
            app.create(shelf: s)
          })
      }
      menu.addItem(Action(tr("Clear Recent Shelves", "清除最近记录")) { app.recent.removeAll() })
    }
    menu.addItem(.separator())
    menu.addItem(fileDragMenu())
    menu.addItem(languageMenu())
    let toggle = Action(tr("Shake to Show Shelf", "拖动时轻摇唤出")) {
      app.shaking.toggle()
      UserDefaults.standard.set(!app.shaking, forKey: "disableShake")
    }
    toggle.state = shaking ? .on : .off
    menu.addItem(toggle)
    menu.addItem(Action(tr("Quit OpenShelf", "退出 OpenShelf")) { NSApp.terminate(nil) })
    menu.popUp(positioning: nil, at: NSPoint(x: 0, y: -4), in: sender)
  }
}

let application = NSApplication.shared
let app = App()
application.setActivationPolicy(.accessory)
application.delegate = app
application.run()
