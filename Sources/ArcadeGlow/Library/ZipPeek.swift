import Foundation

/// Lists the file names inside a zip by reading only its central directory
/// (the last few KB), so scanning hundreds of zipped ROMs stays fast.
enum ZipPeek {
    struct Entry: Hashable { let name: String; let crc: UInt32 }

    static func names(in url: URL) -> [String] { entries(in: url).map(\.name) }

    static func entries(in url: URL) -> [Entry] {
        guard let handle = try? FileHandle(forReadingFrom: url) else { return [] }
        defer { try? handle.close() }
        guard let size = try? handle.seekToEnd(), size >= 22 else { return [] }

        // End-of-central-directory record: 22 bytes plus a comment of up to 64 KB.
        let tailLength = min(size, 22 + 65_535)
        try? handle.seek(toOffset: size - tailLength)
        guard let tail = try? handle.read(upToCount: Int(tailLength)), tail.count >= 22 else { return [] }
        let bytes = [UInt8](tail)
        guard let eocd = stride(from: bytes.count - 22, through: 0, by: -1).first(where: {
            bytes[$0] == 0x50 && bytes[$0 + 1] == 0x4B && bytes[$0 + 2] == 0x05 && bytes[$0 + 3] == 0x06
        }) else { return [] }

        let count = Int(u16(bytes, eocd + 10))
        let dirSize = Int(u32(bytes, eocd + 12))
        let dirOffset = UInt64(u32(bytes, eocd + 16))
        guard count > 0, dirSize > 0, dirOffset + UInt64(dirSize) <= size else { return [] }

        try? handle.seek(toOffset: dirOffset)
        guard let dirData = try? handle.read(upToCount: dirSize) else { return [] }
        let dir = [UInt8](dirData)
        var names: [Entry] = []
        var p = 0
        while names.count < count, p + 46 <= dir.count, u32(dir, p) == 0x0201_4B50 {
            let nameLen = Int(u16(dir, p + 28)), extraLen = Int(u16(dir, p + 30)), commentLen = Int(u16(dir, p + 32))
            guard p + 46 + nameLen <= dir.count else { break }
            let raw = Data(dir[(p + 46)..<(p + 46 + nameLen)])
            if let name = String(data: raw, encoding: .utf8) ?? String(data: raw, encoding: .isoLatin1),
               !name.hasSuffix("/") {
                names.append(Entry(name: name, crc: u32(dir, p + 16)))
            }
            p += 46 + nameLen + extraLen + commentLen
        }
        return names
    }

    /// File names inside a .7z, via macOS's bsdtar (libarchive reads 7z natively).
    static func sevenZipNames(in url: URL) -> [String] {
        let p = Process(), out = Pipe()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/tar")
        p.arguments = ["-tf", url.path]
        p.standardOutput = out
        p.standardError = FileHandle.nullDevice
        guard (try? p.run()) != nil else { return [] }
        let data = out.fileHandleForReading.readDataToEndOfFile()
        p.waitUntilExit()
        return String(decoding: data, as: UTF8.self).split(separator: "\n").map(String.init).filter { !$0.hasSuffix("/") }
    }

    private static func u16(_ b: [UInt8], _ i: Int) -> UInt16 { UInt16(b[i]) | UInt16(b[i + 1]) << 8 }
    private static func u32(_ b: [UInt8], _ i: Int) -> UInt32 {
        UInt32(b[i]) | UInt32(b[i + 1]) << 8 | UInt32(b[i + 2]) << 16 | UInt32(b[i + 3]) << 24
    }
}
