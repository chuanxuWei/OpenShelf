import AppKit

final class FixtureSource: NSObject, NSDraggingSource {
  func draggingSession(
    _ session: NSDraggingSession, sourceOperationMaskFor context: NSDraggingContext
  ) -> NSDragOperation { .copy }
}

final class Fixture: DropZone {
  let source = FixtureSource()
  let label = NSTextField(labelWithString: "Drag file →")
  override func mouseDown(with event: NSEvent) {}
  override func mouseDragged(with event: NSEvent) {
    let file = Bundle.main.executableURL! as NSURL
    let drag = NSDraggingItem(pasteboardWriter: file)
    drag.setDraggingFrame(
      NSRect(x: 30, y: 60, width: 40, height: 40),
      contents: NSWorkspace.shared.icon(forFile: file.path!))
    beginDraggingSession(with: [drag], event: event, source: source)
  }
  static func run() {
    let p = Panel(Shelf(items: [Item(kind: .file, value: Bundle.main.executableURL!.path)]))
    app.windows.append(p)
    p.setContentSize(NSSize(width: 412, height: 208))
    p.zone.frame = NSRect(x: 214, y: 0, width: 198, height: 208)
    let f = Fixture(frame: NSRect(x: 0, y: 0, width: 210, height: 208))
    f.label.frame = NSRect(x: 20, y: 65, width: 188, height: 34)
    f.label.isEnabled = false
    f.addSubview(f.label)
    p.contentView!.addSubview(f)
    f.enable()
    f.highlight = { NSLog("target %@", String($0)) }
    f.receive = { items in
      p.add([Item(kind: .text, value: "Keep")])
      f.label.stringValue = "Received: " + items[0].title
    }
    p.center()
    p.orderFrontRegardless()
    NSLog("frame %@", String(describing: p.frame))
  }
}
