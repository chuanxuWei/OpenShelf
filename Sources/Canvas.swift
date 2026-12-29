import AppKit
import QuickLookThumbnailing

class Canvas: NSView, NSDraggingSource {
  weak var panel: Panel!
  var icons: [UUID: NSImage] = [:]
  var start: NSPoint?
  var outgoing: [Item] = []
  override var isFlipped: Bool { true }
  override var acceptsFirstResponder: Bool { true }
  override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

  func icon(_ item: Item) -> NSImage {
    if let cached = icons[item.id] { return cached }
    let img: NSImage
    if let file = item.file {
      img = NSWorkspace.shared.icon(forFile: file.path)
      if ["jpg", "jpeg", "png", "gif", "heic", "tiff", "webp", "pdf"].contains(
        file.pathExtension.lowercased())
      {
        let request = QLThumbnailGenerator.Request(
          fileAt: file, size: NSSize(width: 80, height: 80), scale: 2,
          representationTypes: .thumbnail)
        let id = item.id
        QLThumbnailGenerator.shared.generateBestRepresentation(for: request) {
          [weak self] result, _ in
          DispatchQueue.main.async {
            guard let self, let result, self.icons[id] != nil else { return }
            self.icons[id] = result.nsImage
            self.needsDisplay = true
          }
        }
      }
    } else if let data = item.data, let image = NSImage(data: data) {
      img = image
    } else {
      let glyph = symbol(item.kind == .link ? "link.circle.fill" : "doc.text.fill")
      let palette = NSImage.SymbolConfiguration(paletteColors: [
        .white, item.kind == .link ? .systemBlue : .systemGray,
      ])
      img = glyph.withSymbolConfiguration(palette) ?? glyph
    }
    icons[item.id] = img
    return img
  }
  func paint(_ img: NSImage, _ box: NSRect) {
    let scale = min(box.width / max(1, img.size.width), box.height / max(1, img.size.height))
    let rect = box.insetBy(
      dx: (box.width - img.size.width * scale) / 2, dy: (box.height - img.size.height * scale) / 2)
    img.draw(
      in: rect, from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
  }
  func text(_ s: String, _ rect: NSRect, _ size: CGFloat, _ color: NSColor, _ center: Bool = true) {
    let style = NSMutableParagraphStyle()
    style.alignment = center ? .center : .left
    style.lineBreakMode = .byTruncatingMiddle
    (s as NSString).draw(
      in: rect,
      withAttributes: [
        .font: NSFont.systemFont(ofSize: size, weight: .medium), .foregroundColor: color,
        .paragraphStyle: style,
      ])
  }
  override func draw(_ dirtyRect: NSRect) {
    let items = panel.state.items
    let w = bounds.width
    let h = bounds.height
    if items.isEmpty {
      let center = panel.expanded ? h / 2 : h / 2 - 14.5
      text(
        panel.marked ? tr("Release to Add", "松开以添加") : tr("Drop files here", "拖放文件到这里"),
        NSRect(x: 0, y: center - 10, width: w, height: 22), 15,
        panel.marked ? panel.tint : .secondaryLabelColor)
    } else if panel.expanded {
      for i in items.indices {
        let row = NSRect(x: 0, y: CGFloat(i) * 48, width: w, height: 46)
        if !dirtyRect.intersects(row) { continue }
        let item = items[i]
        if panel.selected.contains(item.id) {
          panel.tint.withAlphaComponent(0.24).setFill()
          NSBezierPath(roundedRect: row, xRadius: 9, yRadius: 9).fill()
        }
        paint(icon(item), NSRect(x: 9, y: row.minY + 6, width: 34, height: 34))
        text(
          item.title, NSRect(x: 51, y: row.minY + 6, width: w - 66, height: 18), 13, .labelColor,
          false)
        let sub =
          item.file?.deletingLastPathComponent().path
          ?? (item.kind == .link
            ? tr("Link", "链接") : item.kind == .image ? tr("Image", "图片") : tr("Text", "文字"))
        text(
          sub, NSRect(x: 51, y: row.minY + 25, width: w - 66, height: 16), 11, .secondaryLabelColor,
          false)
      }
    } else {
      let stack = items.suffix(3)
      for (i, item) in stack.enumerated() {
        let offset = CGFloat(i) - CGFloat(stack.count - 1) / 2
        NSGraphicsContext.saveGraphicsState()
        let t = NSAffineTransform()
        t.translateX(by: w / 2 + offset * 19, yBy: 57 + abs(offset) * 4)
        t.rotate(byDegrees: offset * 13)
        t.concat()
        paint(icon(item), NSRect(x: -42, y: -42, width: 84, height: 84))
        NSGraphicsContext.restoreGraphicsState()
      }
      if items.count > 1 {
        panel.tint.setFill()
        NSBezierPath(
          roundedRect: NSRect(x: w / 2 + 23, y: 12, width: 36, height: 21), xRadius: 10.5,
          yRadius: 10.5
        ).fill()
        text("\(items.count)", NSRect(x: w / 2 + 23, y: 14, width: 36, height: 17), 12, .white)
      }
      text(
        items.count == 1 ? items[0].title : itemCount(items.count),
        NSRect(x: 9, y: 113, width: w - 18, height: 22), 12, .secondaryLabelColor)
    }
  }
  override func mouseDown(with event: NSEvent) {
    panel.makeKey()
    window?.makeFirstResponder(self)
    let p = convert(event.locationInWindow, from: nil)
    start = p
    if !panel.expanded { return }
    let i = Int(p.y / 48)
    let items = panel.state.items
    defer { needsDisplay = true }
    guard items.indices.contains(i) else {
      panel.selected.removeAll()
      start = nil
      return
    }
    let id = items[i].id
    if event.modifierFlags.contains(.shift) {
      panel.selected = Set(items[min(i, panel.anchor)...max(i, panel.anchor)].map(\.id))
    } else if event.modifierFlags.contains(.command) {
      panel.selected.formSymmetricDifference([id])
      panel.anchor = i
      start = nil
    } else if !panel.selected.contains(id) {
      panel.selected = [id]
      panel.anchor = i
    }
  }
  override func mouseUp(with event: NSEvent) {
    guard let point = start else { return }
    start = nil
    if !panel.expanded {
      if !panel.state.items.isEmpty { panel.toggle() }
    } else if event.clickCount == 2 {
      panel.showPreview()
    } else if !event.modifierFlags.contains(.shift) {
      let index = Int(point.y / 48)
      if panel.state.items.indices.contains(index) {
        panel.selected = [panel.state.items[index].id]
        panel.anchor = index
        needsDisplay = true
      }
    }
  }
  override func rightMouseDown(with event: NSEvent) {
    mouseDown(with: event)
    start = nil
    panel.options(self)
  }
  override func mouseDragged(with event: NSEvent) {
    let p = convert(event.locationInWindow, from: nil)
    guard let a = start, hypot(a.x - p.x, a.y - p.y) > 4 else { return }
    start = nil
    outgoing = panel.batch
    if outgoing.isEmpty {
      window?.performDrag(with: event)
      return
    }
    let drags = outgoing.map { item -> NSDraggingItem in
      let obj = NSDraggingItem(pasteboardWriter: item.writer)
      obj.setDraggingFrame(
        NSRect(x: p.x - 24, y: p.y - 24, width: 48, height: 48), contents: icon(item))
      return obj
    }
    #if DRAG_TEST
      NSLog("begin %@", String(describing: p))
    #endif
    let session = beginDraggingSession(with: drags, event: event, source: self)
    if drags.count > 1 { session.draggingFormation = .pile }
  }
  func draggingSession(
    _ session: NSDraggingSession, sourceOperationMaskFor context: NSDraggingContext
  ) -> NSDragOperation {
    FileDragMode.load().operations(for: outgoing, context: context)
  }
  func draggingSession(
    _ session: NSDraggingSession, endedAt screenPoint: NSPoint, operation: NSDragOperation
  ) {
    #if DRAG_TEST
      NSLog("ended %@ %@", String(describing: screenPoint), String(describing: operation.rawValue))
    #endif
    if let panel {
      let removed = panel.state.removals(
        after: operation, sent: outgoing, modifiers: NSEvent.modifierFlags)
      if !removed.isEmpty { panel.remove(removed) }
    }
    outgoing = []
  }
  override func keyDown(with e: NSEvent) {
    if e.modifierFlags.contains(.command) {
      switch e.charactersIgnoringModifiers {
      case "a":
        panel.selected = Set(panel.state.items.map(\.id))
        needsDisplay = true
      case "c": panel.copyBatch()
      case "v": panel.add(Item.read(.general))
      case "w": panel.dismiss()
      default: super.keyDown(with: e)
      }
    } else {
      switch e.keyCode {
      case 49: panel.showPreview()
      case 51, 117: if !panel.selected.isEmpty { panel.remove(panel.batch) }
      case 53: if panel.expanded { panel.toggle() } else { panel.dismiss() }
      default: super.keyDown(with: e)
      }
    }
  }
}
