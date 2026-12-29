import AppKit
import Quartz

let colors: [NSColor] = [.systemBlue, .systemPurple, .systemPink, .systemOrange, .systemGreen]
func symbol(_ name: String) -> NSImage {
  NSImage(systemSymbolName: name, accessibilityDescription: nil)!
}

class Header: NSView {
  override func mouseDown(with event: NSEvent) {
    guard let panel = window as? Panel else { return }
    panel.trackingMove = true
    panel.performDrag(with: event)
  }
  override func hitTest(_ point: NSPoint) -> NSView? {
    let hit = super.hitTest(point)
    return hit is NSTextField ? self : hit
  }
}

class Panel: NSPanel, QLPreviewPanelDataSource {
  var trackingMove = false
  private var docked = false
  private let dockButton = NSButton()
  private var fullFrame = NSRect.zero
  func finishMove() {
    guard trackingMove, NSEvent.pressedMouseButtons & 1 == 0 else { return }
    trackingMove = false
    guard let area = screen?.visibleFrame else { return }
    if frame.minX <= area.minX + 6 {
      dock(left: true)
    } else if frame.maxX >= area.maxX - 6 {
      dock(left: false)
    } else {
      clamp()
    }
  }
  func dock(left: Bool) {
    finishEntrance()
    guard !docked, let area = screen?.visibleFrame else { return }
    clamp()
    fullFrame = frame
    fullFrame.origin.x = left ? area.minX : area.maxX - frame.width
    docked = true
    zone.isHidden = true
    dockButton.image = symbol(left ? "chevron.compact.right" : "chevron.compact.left")
    dockButton.contentTintColor = tint
    dockButton.isHidden = false
    let y = min(area.maxY - 76, max(area.minY, frame.midY - 38))
    setFrame(
      NSRect(x: left ? area.minX : area.maxX - 28, y: y, width: 28, height: 76), display: true)
    dockButton.frame = contentView!.bounds
    updateMask()
    invalidateShadow()
  }
  @objc func reveal() {
    if docked {
      docked = false
      dockButton.isHidden = true
      zone.isHidden = false

      setFrame(fullFrame, display: true)
      refresh()
    }
    orderFrontRegardless()
  }

  var state: Shelf
  var expanded = false
  var selected = Set<UUID>()
  var anchor = 0
  var marked = false
  var tint: NSColor { colors[state.color] }
  private let glass = NSVisualEffectView()
  private var maskSize = NSSize.zero
  private var controlsVisible = false
  private var closing = false
  private var radius: CGFloat { docked ? 12 : 24 }
  let zone = DropZone()
  let header = Header()
  let label = NSTextField(labelWithString: "")
  let scroll = NSScrollView()
  let canvas = Canvas()
  let pin = NSButton()
  let expand = NSButton()
  let preview = NSPopover()
  var previewFiles: [URL] = []
  override var canBecomeKey: Bool { true }
  var batch: [Item] {
    expanded && !selected.isEmpty ? state.items.filter { selected.contains($0.id) } : state.items
  }

  init(_ shelf: Shelf) {
    state = shelf
    super.init(
      contentRect: NSRect(x: 0, y: 0, width: 198, height: 208),
      styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
    isReleasedWhenClosed = false
    isOpaque = false
    backgroundColor = .clear
    hasShadow = true
    level = .floating
    hidesOnDeactivate = false
    collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
    animationBehavior = .none
    let root = NSView(frame: contentView!.bounds)
    root.wantsLayer = true
    contentView = root
    // The backdrop is composited by WindowServer independently of the content layer.
    glass.frame = root.bounds
    glass.autoresizingMask = [.width, .height]
    glass.blendingMode = .behindWindow
    glass.material = .popover
    glass.state = .active
    root.addSubview(glass)
    zone.wantsLayer = true
    zone.layer?.masksToBounds = true
    header.wantsLayer = true
    header.alphaValue = 0
    zone.enable()
    zone.receive = { [weak self] in self?.add($0) }
    zone.highlight = { [weak self] value in
      guard self?.marked != value else { return }
      self?.marked = value
      self?.style()
      self?.updateControls()
    }
    root.addSubview(zone)
    dockButton.isBordered = false
    dockButton.target = self
    dockButton.action = #selector(reveal)
    dockButton.isHidden = true
    dockButton.toolTip = tr("Show Shelf", "展开暂存架")
    root.addSubview(dockButton)
    zone.addSubview(header)
    label.font = .systemFont(ofSize: 12, weight: .semibold)
    label.lineBreakMode = .byTruncatingTail
    label.alignment = .center
    header.addSubview(label)
    func button(_ b: NSButton, _ image: String, _ hint: String, _ action: Selector) {
      b.isBordered = false
      b.image = symbol(image)
      b.contentTintColor = .secondaryLabelColor
      b.imagePosition = .imageOnly
      b.toolTip = hint
      b.setAccessibilityLabel(hint)
      b.target = self
      b.action = action
      header.addSubview(b)
    }
    let close = NSButton()
    let more = NSButton()
    button(close, "xmark.circle.fill", tr("Close or Hide", "关闭或隐藏"), #selector(dismiss))
    button(pin, "pin", tr("Pin Shelf", "固定并保存到本机"), #selector(togglePin))
    button(more, "ellipsis", tr("More Actions", "更多操作"), #selector(options(_:)))
    button(expand, "list.bullet", tr("Expand or Collapse", "展开或收起"), #selector(toggle))
    close.frame = NSRect(x: 7, y: 3, width: 24, height: 26)
    pin.frame = NSRect(x: 31, y: 3, width: 24, height: 26)
    more.frame = NSRect(x: 161, y: 3, width: 24, height: 26)
    expand.frame = NSRect(x: 185, y: 3, width: 24, height: 26)
    header.frame.size = NSSize(width: 216, height: 32)
    more.autoresizingMask = .minXMargin
    expand.autoresizingMask = .minXMargin
    scroll.wantsLayer = true
    scroll.drawsBackground = false
    scroll.autohidesScrollers = true
    scroll.scrollerStyle = .overlay
    scroll.documentView = canvas
    zone.addSubview(scroll)
    canvas.panel = self
    refresh()
  }

  func localize() {
    dockButton.toolTip = tr("Show Shelf", "展开暂存架")
    for case let button as NSButton in header.subviews {
      let hint: String
      switch button.action {
      case #selector(dismiss): hint = tr("Close or Hide", "关闭或隐藏")
      case #selector(togglePin): hint = tr("Pin Shelf", "固定并保存到本机")
      case #selector(toggle): hint = tr("Expand or Collapse", "展开或收起")
      default: hint = tr("More Actions", "更多操作")
      }
      button.toolTip = hint
      button.setAccessibilityLabel(hint)
    }
    refresh()
  }

  private func updateMask() {
    let size = contentView!.bounds.size
    guard size != maskSize else { return }
    maskSize = size
    let r = destination == nil ? radius : radius * size.width / 198
    glass.maskImage = NSImage(size: size, flipped: false) { rect in
      NSColor.black.setFill()
      NSBezierPath(roundedRect: rect, xRadius: r, yRadius: r).fill()
      return true
    }
    zone.layer?.cornerRadius = r
    invalidateShadow()
  }

  private var reduceMotion: Bool { NSWorkspace.shared.accessibilityDisplayShouldReduceMotion }

  var canReuse: Bool {
    isVisible && !docked && !closing && !expanded && !state.pinned && state.items.isEmpty
      && state.isUntitled && state.color == 0
  }

  private var expiration: Timer?
  func expireAfterDrag() {
    expiration?.invalidate()
    let timer = Timer(timeInterval: 0.05, repeats: true) { [weak self] timer in
      guard let self, self.canReuse else {
        timer.invalidate()
        return
      }
      guard NSEvent.pressedMouseButtons & 1 == 0 else { return }
      timer.invalidate()
      DispatchQueue.main.asyncAfter(deadline: .now() + 0.20) { [weak self] in
        guard let self, self.expiration === timer, self.canReuse,
          NSEvent.pressedMouseButtons & 1 == 0
        else { return }
        self.dismiss()
      }
    }
    expiration = timer
    RunLoop.main.add(timer, forMode: .common)
  }

  // Animate only the contents. The native drag target stays at its final position.
  private func animateContents() {
    guard !reduceMotion, let layer = scroll.layer else { return }
    let slide = CABasicAnimation(keyPath: "position.y")
    slide.isAdditive = true
    slide.fromValue = -5
    slide.toValue = 0
    slide.duration = 0.18
    slide.timingFunction = CAMediaTimingFunction(controlPoints: 0.16, 1, 0.3, 1)
    layer.add(slide, forKey: "settle")
    let fade = CABasicAnimation(keyPath: "opacity")
    fade.fromValue = 0.25
    fade.toValue = 1
    fade.duration = 0.12
    layer.add(fade, forKey: "appear")
  }

  private var entrance: Timer?
  private var destination: NSRect?

  private func entranceFrame(_ target: NSRect, scale: CGFloat) {
    let width = (target.width * scale).rounded()
    let height = (target.height * scale).rounded()
    let rect = NSRect(
      x: (target.midX - width / 2).rounded(),
      y: (target.midY - height / 2).rounded(), width: width, height: height)
    setFrame(rect, display: false)
    zone.frame = contentView!.bounds
    scroll.frame.origin = CGPoint(
      x: (width - scroll.frame.width) / 2, y: (height - scroll.frame.height) / 2 - 14.5)
    updateMask()
  }

  private func finishEntrance() {
    guard let target = destination else { return }
    entrance?.invalidate()
    entrance = nil
    destination = nil
    alphaValue = 1
    scroll.alphaValue = 1
    setFrame(target, display: false)
    zone.frame = contentView!.bounds
    scroll.frame.origin = CGPoint(x: 8, y: 8)
    updateMask()
  }

  private func springIn() {
    let target = frame
    destination = target
    scroll.alphaValue = 0
    alphaValue = 0.26
    entranceFrame(target, scale: ShelfEntrance.scale(at: 0))
    orderFrontRegardless()
    let start = ProcessInfo.processInfo.systemUptime
    let fps = min(120, max(60, screen?.maximumFramesPerSecond ?? 60))
    let timer = Timer(timeInterval: 1 / Double(fps), repeats: true) { [weak self] timer in
      guard let self else {
        timer.invalidate()
        return
      }
      let elapsed = ProcessInfo.processInfo.systemUptime - start
      if elapsed >= ShelfEntrance.duration {
        self.finishEntrance()
        return
      }
      self.entranceFrame(target, scale: ShelfEntrance.scale(at: elapsed))
      self.alphaValue = 0.26 + 0.74 * elapsed / ShelfEntrance.duration
      self.scroll.alphaValue = max(0, min(1, (elapsed - 0.11) / 0.15))
    }
    entrance = timer
    RunLoop.main.add(timer, forMode: .common)
  }

  func present(fromShake: Bool = false) {
    controlsVisible = false
    header.alphaValue = 0
    if fromShake && !reduceMotion {
      springIn()
      return
    }
    alphaValue = reduceMotion ? 1 : 0
    orderFrontRegardless()
    animateContents()
    guard !reduceMotion else { return }
    NSAnimationContext.runAnimationGroup { context in
      context.duration = 0.14
      context.timingFunction = CAMediaTimingFunction(name: .easeOut)
      animator().alphaValue = 1
    }
  }

  func updateControls() {
    guard destination == nil, !docked, isVisible, !closing else { return }
    let inside = frame.contains(NSEvent.mouseLocation)
    let show =
      expanded || (!marked && inside && (controlsVisible || NSEvent.pressedMouseButtons & 1 == 0))
    guard show != controlsVisible else { return }
    controlsVisible = show
    NSAnimationContext.runAnimationGroup { context in
      context.duration = reduceMotion ? 0 : (show ? 0.12 : 0.18)
      header.animator().alphaValue = show ? 1 : 0
    }
  }

  func style() {
    let outline =
      marked ? tint.withAlphaComponent(0.78) : NSColor.labelColor.withAlphaComponent(0.19)
    let wash =
      marked
      ? tint.withAlphaComponent(0.09)
      : (state.color == 0 ? NSColor.clear : tint.withAlphaComponent(0.045))
    effectiveAppearance.performAsCurrentDrawingAppearance {
      zone.layer?.borderWidth = marked ? 1.5 : 0.75
      zone.layer?.borderColor = outline.cgColor
      zone.layer?.backgroundColor = wash.cgColor
    }
    canvas.needsDisplay = true
  }
  func refresh() {
    finishEntrance()
    guard !docked else { return }
    let w: CGFloat = expanded ? 326 : 198
    let h: CGFloat = expanded ? min(392, max(174, CGFloat(state.items.count) * 48 + 46)) : 208
    #if !DRAG_TEST
      setFrame(NSRect(x: frame.minX, y: frame.maxY - h, width: w, height: h), display: true)
      zone.frame = contentView!.bounds
    #endif
    updateMask()
    header.frame = NSRect(x: 0, y: h - 36, width: w, height: 32)
    label.frame = NSRect(x: 55, y: 7, width: w - 110, height: 18)
    label.stringValue =
      expanded
      ? "\(state.displayName)  ·  \(state.items.count)" : (state.isUntitled ? "" : state.name)
    pin.image = symbol(state.pinned ? "pin.fill" : "pin")
    pin.contentTintColor = state.pinned ? tint : .secondaryLabelColor
    expand.image = symbol(expanded ? "square.stack" : "list.bullet")
    scroll.frame = NSRect(x: 8, y: 8, width: w - 16, height: h - 45)
    scroll.hasVerticalScroller = expanded
    canvas.frame = NSRect(
      x: 0, y: 0, width: w - 16, height: max(h - 45, expanded ? CGFloat(state.items.count) * 48 : 0)
    )
    style()
    updateControls()
    if isVisible { clamp() }
  }
  func clamp() {
    guard let f = screen?.visibleFrame ?? NSScreen.main?.visibleFrame else { return }
    setFrameOrigin(
      NSPoint(
        x: max(f.minX, min(frame.minX, f.maxX - frame.width)),
        y: max(f.minY, min(frame.minY, f.maxY - frame.height))))
  }
  func changed() {
    selected.removeAll()
    anchor = 0
    refresh()
    if state.pinned { app.save() }
  }
  func add(_ items: [Item]) {
    expiration?.invalidate()
    expiration = nil
    state.append(items)
    changed()
    animateContents()
    if expanded {
      canvas.scrollToVisible(NSRect(x: 0, y: canvas.bounds.maxY - 1, width: 1, height: 1))
    }
  }
  func remove(_ items: [Item]) {
    let ids = Set(items.map(\.id))
    state.items.removeAll { ids.contains($0.id) }
    for id in ids { canvas.icons[id] = nil }
    changed()
    if state.items.isEmpty && !state.pinned { dismiss() }
  }

  @objc func dismiss() {
    finishEntrance()
    guard !closing else { return }
    closing = true
    if reduceMotion || !isVisible || state.pinned {
      finishDismiss()
      return
    }
    NSAnimationContext.runAnimationGroup(
      { context in
        context.duration = 0.12
        animator().alphaValue = 0
      }, completionHandler: { [weak self] in self?.finishDismiss() })
  }

  private func finishDismiss() {
    orderOut(nil)
    alphaValue = 1
    closing = false
    if state.pinned { return }
    if !state.items.isEmpty {
      app.recent.insert(state, at: 0)
      app.recent = Array(app.recent.prefix(5))
    }
    app.windows.removeAll { $0 === self }
  }
  @objc func togglePin() {
    state.pinned.toggle()
    refresh()
    app.save()
  }
  @objc func toggle() {
    expanded.toggle()
    selected.removeAll()
    refresh()
    canvas.scroll(.zero)
    animateContents()
    makeKey()
    makeFirstResponder(canvas)
  }
  func copyBatch() {
    guard !batch.isEmpty else { return }
    NSPasteboard.general.clearContents()
    NSPasteboard.general.writeObjects(batch.map(\.writer))
  }
  func rename() {
    let alert = NSAlert()
    alert.messageText = tr("Shelf Name", "暂存架名称")
    let field = NSTextField(frame: NSRect(x: 0, y: 0, width: 230, height: 24))
    field.stringValue = state.displayName
    alert.accessoryView = field
    alert.addButton(withTitle: tr("Save", "保存"))
    alert.addButton(withTitle: tr("Cancel", "取消"))
    alert.window.initialFirstResponder = field
    alert.window.level = .modalPanel
    NSApp.activate(ignoringOtherApps: true)
    if alert.runModal() == .alertFirstButtonReturn, !field.stringValue.isEmpty,
      field.stringValue != state.displayName
    {
      state.name = String(field.stringValue.prefix(50))
      refresh()
      if state.pinned { app.save() }
    }
  }
  @objc func options(_ sender: NSView) {
    let m = NSMenu()
    if !batch.isEmpty {
      m.addItem(Action(tr("Quick Look   Space", "预览   空格")) { self.showPreview() })
      m.addItem(
        Action(tr("Copy \(itemCount(batch.count))   ⌘C", "复制 \(batch.count) 项   ⌘C")) {
          self.copyBatch()
        })
      m.addItem(
        Action(tr("Share…", "共享…")) {
          NSSharingServicePicker(items: self.batch.map(\.writer)).show(
            relativeTo: self.canvas.visibleRect, of: self.canvas, preferredEdge: .minY)
        })
      let files = batch.compactMap(\.file)
      if !files.isEmpty {
        m.addItem(
          Action(tr("Show in Finder", "在访达中显示")) {
            NSWorkspace.shared.activateFileViewerSelecting(files)
          })
      }
      m.addItem(
        Action(tr("Sort by Name", "按名称排序")) {
          self.state.items.sort { $0.title.localizedStandardCompare($1.title) == .orderedAscending }
          self.changed()
        })
      m.addItem(
        Action(tr("Remove \(itemCount(batch.count)) from Shelf", "从架上移除 \(batch.count) 项")) {
          self.remove(self.batch)
        })
      m.addItem(.separator())
    }
    m.addItem(Action(tr("Paste into Shelf   ⌘V", "粘贴到此架   ⌘V")) { self.add(Item.read(.general)) })
    m.addItem(Action(tr("Rename Shelf…", "重命名暂存架…")) { self.rename() })
    let palette = NSMenuItem(title: tr("Color", "配色"), action: nil, keyEquivalent: "")
    let sub = NSMenu()
    for (i, name) in [
      tr("Blue", "蓝色"), tr("Purple", "紫色"), tr("Pink", "粉色"), tr("Orange", "橙色"), tr("Green", "绿色"),
    ].enumerated() {
      let item = Action(name) {
        self.state.color = i
        self.refresh()
        if self.state.pinned { app.save() }
      }
      item.state = state.color == i ? .on : .off
      sub.addItem(item)
    }
    palette.submenu = sub
    m.addItem(fileDragMenu())
    m.addItem(languageMenu())
    m.addItem(palette)
    m.addItem(Action(tr("Dock Left", "停靠到左侧")) { self.dock(left: true) })
    m.addItem(Action(tr("Dock Right", "停靠到右侧")) { self.dock(left: false) })
    m.popUp(positioning: nil, at: NSPoint(x: 0, y: 0), in: sender)
  }
  func showPreview() {
    guard let item = batch.first else { return }
    if item.file != nil {
      previewFiles = batch.compactMap(\.file)
      NSApp.activate(ignoringOtherApps: true)
      makeKeyAndOrderFront(nil)
      let q = QLPreviewPanel.shared()!
      q.dataSource = self
      q.reloadData()
      q.currentPreviewItemIndex = 0
      q.makeKeyAndOrderFront(nil)
      return
    }
    let vc = NSViewController()
    let rect = NSRect(x: 0, y: 0, width: 340, height: 240)
    if let data = item.data, let img = NSImage(data: data) {
      let view = NSImageView(frame: rect)
      view.image = img
      view.imageScaling = .scaleProportionallyUpOrDown
      vc.view = view
    } else {
      let view = NSTextView.scrollableTextView()
      view.frame = rect
      let text = view.documentView as! NSTextView
      text.isEditable = false
      text.textContainerInset = NSSize(width: 10, height: 10)
      text.string = item.value
      vc.view = view
    }
    preview.contentViewController = vc
    preview.behavior = .transient
    preview.show(relativeTo: canvas.visibleRect, of: canvas, preferredEdge: .maxX)
  }
  func numberOfPreviewItems(in panel: QLPreviewPanel!) -> Int { previewFiles.count }
  func previewPanel(_ panel: QLPreviewPanel!, previewItemAt index: Int) -> QLPreviewItem! {
    previewFiles[index] as NSURL
  }
}
