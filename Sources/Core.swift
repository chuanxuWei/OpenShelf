import AppKit

struct Shake {
  private var points: [(Double, CGPoint)] = []
  private(set) var center = CGPoint.zero

  mutating func feed(_ point: CGPoint, at time: Double, threshold: CGFloat = 19) -> Bool {
    points.removeAll { time - $0.0 > 0.65 }
    points.append((time, point))
    // Count alternating strokes in one axis. Ignore the initial approach to the shelf.
    for axis in [\CGPoint.x, \CGPoint.y] {
      var peak = points[0].1[keyPath: axis]
      var sign: CGFloat = 0
      var turns: [(Double, CGPoint)] = []
      var extreme = points[0]
      for sample in points {
        let offset = sample.1[keyPath: axis] - peak
        if offset * sign > 0 {
          peak += offset
          extreme = sample
        } else if abs(offset) >= threshold {
          if sign != 0 { turns.append(extreme) }
          peak += offset
          sign = offset.sign == .minus ? -1 : 1
          extreme = sample
        }
      }
      guard turns.count >= 3, let first = turns.suffix(3).first,
        time - first.0 >= 0.14
      else { continue }
      let recent = points.filter { $0.0 >= first.0 }
      let xs = recent.map { $0.1.x }
      let ys = recent.map { $0.1.y }
      let width = xs.max()! - xs.min()!
      let height = ys.max()! - ys.min()!
      let horizontal = axis == \CGPoint.x
      let travel = horizontal ? width : height
      let drift = horizontal ? height : width
      guard travel >= drift, travel <= 250 else { continue }
      // For wide diagonal sweeps require a sustained series of deliberate strokes,
      // so ordinary arcs between folders do not trigger a shelf.
      if travel > 180 || drift > 90 {
        guard turns.count >= 5 else { continue }
        let extrema = turns.suffix(4).map { $0.1[keyPath: axis] } + [point[keyPath: axis]]
        guard zip(extrema, extrema.dropFirst()).allSatisfy({ abs($0 - $1) >= 100 }) else {
          continue
        }
      }
      if travel > 90, let previous = recent.dropLast().last {
        let speed =
          hypot(point.x - previous.1.x, point.y - previous.1.y) / max(0.001, time - previous.0)
        if speed > 600 { continue }
      }
      let anchorX = horizontal ? xs.min()! + width / 2 : point.x - min(40, drift / 2)
      center = CGPoint(x: anchorX, y: point.y)
      points.removeAll()
      return true
    }
    return false
  }
}

func shelfOrigin(at p: CGPoint, size: CGSize, bounds: CGRect, shakeCenter: CGPoint? = nil)
  -> CGPoint
{
  let x: CGFloat
  let y: CGFloat
  if let center = shakeCenter {
    // Keep the landing zone out of the horizontal stroke, independent of the last direction.
    x = center.x - size.width / 2
    let above = center.y + 66
    if bounds.maxY - p.y >= size.height + 12 {
      y = above
    } else {
      y = min(p.y - 24, center.y - 46) - size.height
    }
  } else {
    x = p.x + size.width + 12 <= bounds.maxX ? p.x + 12 : p.x - size.width - 12
    y = p.y - size.height / 2
  }
  return CGPoint(
    x: max(bounds.minX, min(x, bounds.maxX - size.width)),
    y: max(bounds.minY, min(y, bounds.maxY - size.height)))
}

enum ShelfEntrance {
  static let duration: Double = 0.27
  static func scale(at elapsed: Double) -> CGFloat {
    if elapsed < 0.10 {
      let t = max(0, elapsed / 0.10)
      return 0.26 + 0.91 * t
    }
    let t = min(1, (elapsed - 0.10) / (duration - 0.10))
    return 1 + 0.17 * (1 - t) * (1 - t)
  }
}

struct Item: Codable, Identifiable {
  enum Kind: String, Codable { case file, link, text, image }
  var id = UUID()
  let kind: Kind
  let value: String
  var data: Data? = nil
  var file: URL? { kind == .file ? URL(fileURLWithPath: value) : nil }
  var title: String {
    if let file { return file.lastPathComponent }
    if kind == .image { return tr("Image", "图片") + " · \((data?.count ?? 0) / 1024) KB" }
    return String(value.prefix(150)).replacingOccurrences(of: "\n", with: " ")
  }
  var writer: NSPasteboardWriting {
    switch kind {
    case .file: return file! as NSURL
    case .link: if let url = URL(string: value) { return url as NSURL }
    case .image: if let data, let image = NSImage(data: data) { return image }
    case .text: break
    }
    return value as NSString
  }

  static let types: [NSPasteboard.PasteboardType] = [.fileURL, .URL, .png, .tiff, .string]
  static func read(_ board: NSPasteboard) -> [Item] {
    (board.pasteboardItems ?? []).compactMap { p in
      if let s = p.string(forType: .fileURL), let url = URL(string: s), url.isFileURL {
        return Item(kind: .file, value: url.path)
      }
      if let s = p.string(forType: .URL), let u = URL(string: s), u.scheme != nil {
        return Item(kind: .link, value: s)
      }
      if let d = p.data(forType: .png) ?? p.data(forType: .tiff), NSImage(data: d) != nil {
        return Item(kind: .image, value: "", data: d)
      }
      if let s = p.string(forType: .string), !s.isEmpty {
        return Item(kind: .text, value: s)
      }
      return nil
    }
  }
}

enum FileDragMode: String, CaseIterable {
  case move, copy
  private static let key = "fileDragMode"

  static func load(from defaults: UserDefaults = .standard) -> Self {
    Self(rawValue: defaults.string(forKey: key) ?? "") ?? .move
  }

  func save(to defaults: UserDefaults = .standard) {
    defaults.set(rawValue, forKey: Self.key)
  }

  func operations(for items: [Item], context: NSDraggingContext) -> NSDragOperation {
    guard context == .outsideApplication, self == .move, !items.isEmpty,
      items.allSatisfy({ $0.kind == .file })
    else { return .copy }
    // Finder selects the operation by volume and modifier keys. Never delete the source here.
    return [.move, .copy]
  }
}

struct Shelf: Codable {
  var id = UUID()
  var name = ""
  var isUntitled: Bool { name.isEmpty || name == "暂存架" }
  var displayName: String { isUntitled ? tr("Shelf", "暂存架") : name }
  var color = 0
  var pinned = false
  var items: [Item] = []
  func removals(after operation: NSDragOperation, sent: [Item], modifiers: NSEvent.ModifierFlags)
    -> [Item]
  {
    // A moved file no longer lives at its original path, even for a pinned shelf.
    if operation.contains(.move) { return sent.filter { $0.kind == .file } }
    guard operation.contains(.copy), !pinned, !modifiers.contains(.option) else { return [] }
    return sent
  }

  mutating func append(_ batch: [Item]) {
    var paths = Set(items.compactMap(\.file))
    for item in batch {
      if let url = item.file, !paths.insert(url).inserted { continue }
      items.append(item)
    }
  }
}
