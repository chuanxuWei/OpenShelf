import AppKit

func gesture(_ xs: [Int], _ interval: Double = 0.07) -> Bool {
  var detector = Shake()
  return xs.enumerated().contains {
    detector.feed(CGPoint(x: $0.element, y: 0), at: Double($0.offset) * interval)
  }
}
precondition(gesture([0, 30, -20, 25, -10]))
precondition(!gesture([0, 30, 60, 100]))
precondition(!gesture([0, 5, -3, 5, -6]))
precondition(!gesture([0, 40, 0, 40], 0.3))
var shelf = Shelf()
let file = Item(kind: .file, value: "/tmp/测试 1.txt")
shelf.append([file, file, Item(kind: .text, value: "Hello")])
precondition(shelf.items.count == 2)
let saved = try PropertyListEncoder().encode(shelf)
let restored = try PropertyListDecoder().decode(Shelf.self, from: saved)
precondition(restored.items.map(\.id) == shelf.items.map(\.id))
print("Gesture, merge and persistence checks passed")
let board = NSPasteboard.withUniqueName()
defer { board.releaseGlobally() }
let entries = [
  file, Item(kind: .link, value: "https://example.org/path"), Item(kind: .text, value: "示例"),
]
precondition(board.writeObjects(entries.map(\.writer)))
let read = Item.read(board)
precondition(read.map(\.kind) == entries.map(\.kind))
precondition(read.map(\.value) == entries.map(\.value))
print("Native mixed pasteboard round trip passed")
precondition(shelf.removals(after: [], sent: [file], modifiers: []).isEmpty)
precondition(shelf.removals(after: .copy, sent: [file], modifiers: []).map(\.id) == [file.id])
precondition(shelf.removals(after: .copy, sent: [file], modifiers: .option).isEmpty)
shelf.pinned = true
precondition(shelf.removals(after: .copy, sent: [file], modifiers: []).isEmpty)
print("Drag completion policy checks passed")

let suite = "OpenShelfTests." + UUID().uuidString
let prefs = UserDefaults(suiteName: suite)!
defer { prefs.removePersistentDomain(forName: suite) }
precondition(FileDragMode.load(from: prefs) == .move)
let files = [file, Item(kind: .file, value: "/tmp/test-folder")]
let standard = FileDragMode.move
precondition(standard.operations(for: files, context: .outsideApplication) == [.move, .copy])
precondition(standard.operations(for: files, context: .withinApplication) == .copy)
precondition(standard.operations(for: entries, context: .outsideApplication) == .copy)
precondition(standard.operations(for: [entries[1]], context: .outsideApplication) == .copy)
FileDragMode.copy.save(to: prefs)
let persisted = FileDragMode.load(from: UserDefaults(suiteName: suite)!)
precondition(persisted == .copy)
precondition(persisted.operations(for: files, context: .outsideApplication) == .copy)
FileDragMode.move.save(to: prefs)
precondition(FileDragMode.load(from: prefs) == .move)
for pinned in [true, false] {
  shelf.pinned = pinned
  precondition(
    shelf.removals(after: .move, sent: files, modifiers: []).map(\.id) == files.map(\.id))
  precondition(shelf.removals(after: [], sent: files, modifiers: []).isEmpty)
}
print("File drag modes, preferences and move cleanup passed")

precondition(!gesture([0, 30, -20, 25]))
precondition(!gesture([0, 12, -1, 12, -1]))
var vertical = Shake()
for (step, y) in [0, -22, 6, -21, 4].enumerated() {
  let triggered = vertical.feed(CGPoint(x: 0, y: y), at: Double(step) * 0.055)
  precondition(triggered == (step == 4))
}
precondition(vertical.center == CGPoint(x: 0, y: 4))
let screen = CGRect(x: -1200, y: 50, width: 1200, height: 720)
let size = CGSize(width: 198, height: 208)
for point in [CGPoint(x: -2, y: 51), CGPoint(x: -1199, y: 766), CGPoint(x: -600, y: 400)] {
  let frame = CGRect(
    origin: shelfOrigin(at: point, size: size, bounds: screen, shakeCenter: point), size: size)
  precondition(screen.contains(frame) && !frame.contains(point))
  if point.x == -600 { precondition(frame.minY > point.y && frame.midX == point.x) }
  if point.y == 766 { precondition(frame.maxY < point.y) }
}
precondition(ShelfEntrance.scale(at: 0) < 0.3)
precondition(abs(ShelfEntrance.scale(at: 0.1) - 1.17) < 0.001)
precondition(ShelfEntrance.scale(at: 0.2) > 1)
precondition(ShelfEntrance.scale(at: 0.27) == 1)
precondition(!Language.system.usesChinese(preferred: ["en-CN", "zh-Hans-CN"]))
precondition(Language.system.usesChinese(preferred: ["zh-Hans-CN", "en"]))
precondition(!Language.english.usesChinese(preferred: ["zh"]))
precondition(Language.chinese.usesChinese(preferred: ["en"]))
print("Gesture timing, position, entrance and language checks passed")

// Two short and long sweeps, using relative points only.
var sideways = Shake()
for (i, x) in [0, 36, -26, 34, -22].enumerated() {
  let fired = sideways.feed(CGPoint(x: x, y: i), at: Double(i) * 0.07)
  precondition(fired == (i == 4))
}
var diagonal = Shake()
for (i, x) in [0, 32, -29, 36, -20, 36, -42].enumerated() {
  precondition(!diagonal.feed(CGPoint(x: x, y: i * 69), at: Double(i) * 0.065))
}
precondition(!gesture([0, 48, -34, 44, -24], 0.25))
print("Horizontal, drifting and slow drags passed")
