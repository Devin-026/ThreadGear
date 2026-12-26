#if DEMO
  import SwiftUI
  import ImageIO
  import UniformTypeIdentifiers
  /// Capture a synthetic window only. This build never starts the account watcher or scanner.
  @main @MainActor struct Showcase {
    static func main() throws {
      let app = NSApplication.shared
      app.setActivationPolicy(.accessory)
      UserDefaults.standard.set("en", forKey: "language")
      app.applicationIconImage = NSImage(contentsOfFile: "Logo.png")
      let s = Store()
      s.profiles = [
        Profile(name: "Economy", effort: "low", speed: "Normal"),
        Profile(name: "Balanced", effort: "medium"),
        Profile(name: "Deep reasoning", effort: "high"),
      ]
      s.rules = Rules(locked: ["a2"])
      s.sync = SyncState()
      s.identity = Identity(key: "sample", plan: "Demo")
      let list = [
        ("a1", "Atlas", "Review the onboarding flow", "high", "Fast"),
        ("b1", "Website", "Polish navigation on mobile", "medium", "Normal"),
        ("a2", "Atlas", "Plan an offline migration", "high", "Fast"),
        ("a3", "Atlas", "Add tests for the sync worker", "low", "Normal"),
        ("d1", "Studio", "Draft release notes", "medium", "Fast"),
        ("b2", "Website", "Design the pricing page", "high", "Fast"),
        ("c1", "Library", "Clean up error handling", "low", "Normal"),
        ("d2", "Studio", "Explore color palettes", "medium", "Normal"),
        ("c2", "Library", "Benchmark thumbnail generation", "high", "Fast"),
        ("c3", "Library", "Check API examples", "low", "Normal"),
        ("b3", "Website", "Review keyboard focus", "low", "Normal"),
        ("d3", "Studio", "Write a style guide", "medium", "Normal"),
        ("d4", "Studio", "Archive old mockups", "low", "Normal"),
      ]
      let rows = list.enumerated().map { i, a in
        Row(
          id: a.0, title: a.2, parent: "", model: i % 3 == 0 ? "Model A" : "Model B", effort: a.3,
          speed: a.4, note: "", project: a.1, pid: a.1.lowercased(), interactive: true,
          archived: i == 12, pinned: i < 2, updated: Date().timeIntervalSince1970)
      }
      s.scan = Scan(
        items: rows,
        models: ["Model A", "Model B"].map {
          Model(id: $0, levels: ["low", "medium", "high"], fast: true)
        })
      let w = NSWindow(
        contentRect: NSRect(x: 0, y: 0, width: 1180, height: 756),
        styleMask: [.titled, .closable, .resizable], backing: .buffered, defer: false)
      w.title = "ThreadGear · Demo"
      w.appearance = NSAppearance(named: .aqua)
      let tour = CommandLine.arguments.contains("--tour")
      let sample = CommandLine.arguments.contains("--apply-zh")
      if sample { s.english = false }
      if tour {
        if CommandLine.arguments.contains("--zh") { s.english = false }
        s.guide = 0
        w.setContentSize(NSSize(width: 1080, height: 680))
      }
      let view = NSHostingView(rootView: Main(s: s))
      w.contentView = view
      w.center()
      w.orderFront(nil)
      func capture(_ view: NSView) -> CGImage {
        view.layoutSubtreeIfNeeded()
        let rect = view.bounds
        let bitmap = view.bitmapImageRepForCachingDisplay(in: rect)!
        view.cacheDisplay(in: rect, to: bitmap)
        let raw = bitmap.cgImage!
        let ctx = CGContext(
          data: nil, width: raw.width / 2, height: raw.height / 2, bitsPerComponent: 8,
          bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
          bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        let area = CGRect(x: 0, y: 0, width: ctx.width, height: ctx.height)
        ctx.setFillColor(gray: 0.975, alpha: 1)
        ctx.fill(area)
        ctx.interpolationQuality = .high
        ctx.draw(raw, in: area)
        return ctx.makeImage()!
      }
      let url = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
      DispatchQueue.main.asyncAfter(deadline: .now() + 1.8) {
        if tour {
          @MainActor func page(_ step: Int) {
            guard s.guide == step, s.editing, !s.writing else { exit(3) }
            let path = ".build/tour-" + (s.english ? "en" : "zh") + String(step) + ".png"
            let dest = CGImageDestinationCreateWithURL(
              url.appendingPathComponent(path) as CFURL, UTType.png.identifier as CFString, 1, nil)!
            CGImageDestinationAddImage(dest, capture(view), nil)
            precondition(CGImageDestinationFinalize(dest))
            if step + 1 == TourStep.guide.count { exit(0) }
            s.guide = step + 1
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { page(step + 1) }
          }
          page(0)
          return
        }
        let first = capture(view)
        let dest = CGImageDestinationCreateWithURL(
          url.appendingPathComponent(sample ? ".build/overview-zh.png" : "preview.png") as CFURL, UTType.png.identifier as CFString, 1,
          nil)!
        CGImageDestinationAddImage(dest, first, nil)
        _ = CGImageDestinationFinalize(dest)
        s.shortcut = Shortcut(action: "normal", preset: nil)
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) {
          guard let sheet = w.attachedSheet?.contentView else { exit(2) }
          let second = capture(sheet)
          let check = CGImageDestinationCreateWithURL(
            url.appendingPathComponent(sample ? ".build/apply-zh.png" : ".build/check.png") as CFURL,
            UTType.png.identifier as CFString, 1, nil)!
          CGImageDestinationAddImage(check, second, nil)
          _ = CGImageDestinationFinalize(check)
          if sample { exit(0) }
          let out = CGImageDestinationCreateWithURL(
            url.appendingPathComponent("walkthrough.gif") as CFURL,
            UTType.gif.identifier as CFString, 3, nil)!
          CGImageDestinationSetProperties(
            out, [kCGImagePropertyGIFDictionary: [kCGImagePropertyGIFLoopCount: 0]] as CFDictionary)
          for i in 0...2 {
            let canvas = CGContext(
              data: nil, width: first.width, height: first.height, bitsPerComponent: 8,
              bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
              bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
            let rect = CGRect(x: 0, y: 0, width: first.width, height: first.height)
            canvas.draw(first, in: rect)
            if i == 2 {
              canvas.setFillColor(gray: 0, alpha: 0.26)
              canvas.fill(rect)
              let frame = CGRect(
                x: (first.width - second.width) / 2, y: (first.height - second.height) / 2,
                width: second.width, height: second.height)
              canvas.setFillColor(gray: 1, alpha: 1)
              canvas.fill(frame)
              canvas.draw(second, in: frame)
            }
            let props = [
              kCGImagePropertyGIFDictionary: [kCGImagePropertyGIFDelayTime: i == 2 ? 3.8 : 1.5]
            ]
            CGImageDestinationAddImage(out, canvas.makeImage()!, props as CFDictionary)
          }
          exit(CGImageDestinationFinalize(out) ? 0 : 1)
        }
      }
      app.run()
    }
  }
#endif
