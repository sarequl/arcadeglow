import AppKit

extension Notification.Name {
    /// Posted on the main thread with a game id when that game's cover changed.
    static let artworkChanged = Notification.Name("ArcadeGlowArtworkChanged")
}

/// The icon a J2ME game declares in its manifest, blown up onto a card-sized canvas.
enum JarIcon {
    static func cover(for game: Game) -> NSImage? {
        let cached = Paths.artworkCache.appendingPathComponent(
            "icon-\(game.baseName).png".replacingOccurrences(of: "/", with: "_"))
        if let img = NSImage(contentsOf: cached) { return img }
        guard let manifest = read(game.url, "META-INF/MANIFEST.MF").flatMap({ String(data: $0, encoding: .isoLatin1) }),
              let path = iconPath(in: manifest),
              let data = read(game.url, path), let icon = NSBitmapImageRep(data: data)?.cgImage,
              let png = render(icon) else { return nil }
        try? png.write(to: cached, options: .atomic)
        return NSImage(data: png)
    }

    /// MIDlet-Icon, else the icon field of MIDlet-1 ("Name, /icon.png, Class").
    static func iconPath(in manifest: String) -> String? {
        var fields: [String: String] = [:]
        for line in manifest.split(whereSeparator: \.isNewline) {
            guard let colon = line.firstIndex(of: ":") else { continue }
            fields[line[..<colon].trimmingCharacters(in: .whitespaces).lowercased()] =
                line[line.index(after: colon)...].trimmingCharacters(in: .whitespaces)
        }
        let candidates = [fields["midlet-icon"],
                          fields["midlet-1"]?.split(separator: ",").dropFirst().first.map(String.init)]
        guard let raw = candidates.compactMap({ $0?.trimmingCharacters(in: .whitespaces) }).first(where: { !$0.isEmpty })
        else { return nil }
        return raw.hasPrefix("/") ? String(raw.dropFirst()) : raw
    }

    private static func read(_ jar: URL, _ entry: String) -> Data? {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/unzip")
        p.arguments = ["-p", jar.path, entry]
        let out = Pipe()
        p.standardOutput = out
        p.standardError = FileHandle.nullDevice
        guard (try? p.run()) != nil else { return nil }
        let data = out.fileHandleForReading.readDataToEndOfFile()
        p.waitUntilExit()
        return p.terminationStatus == 0 && !data.isEmpty ? data : nil
    }

    /// Icons are 16-48 px: scale by a whole number, crisp, centred on a dark phone-screen panel.
    private static func render(_ icon: CGImage) -> Data? {
        let w = 240, h = 320
        guard let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0,
                                  space: CGColorSpaceCreateDeviceRGB(),
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        let colors = [CGColor(red: 0.16, green: 0.13, blue: 0.06, alpha: 1), CGColor(red: 0.05, green: 0.04, blue: 0.07, alpha: 1)]
        if let g = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: colors as CFArray, locations: [0, 1]) {
            ctx.drawLinearGradient(g, start: CGPoint(x: 0, y: CGFloat(h)), end: CGPoint(x: CGFloat(w), y: 0), options: [])
        }
        let scale = max(1, min(140 / icon.width, 140 / icon.height))
        let iw = icon.width * scale, ih = icon.height * scale
        ctx.interpolationQuality = .none
        ctx.draw(icon, in: CGRect(x: (w - iw) / 2, y: (h - ih) / 2 + 30, width: iw, height: ih))
        guard let img = ctx.makeImage() else { return nil }
        return NSBitmapImageRep(cgImage: img).representation(using: .png, properties: [:])
    }
}
