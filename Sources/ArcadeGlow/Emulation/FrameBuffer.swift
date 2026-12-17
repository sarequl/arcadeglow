import Foundation
import os

/// Latest video frame from the core, always stored as BGRA8 so Metal can upload
/// it without caring which of libretro's three pixel formats the core picked.
final class FrameBuffer: @unchecked Sendable {
    enum Format: UInt32 { case rgb1555 = 0, xrgb8888 = 1, rgb565 = 2 }

    private var lock = os_unfair_lock()
    private(set) var pixels: [UInt32] = []
    private(set) var width = 0
    private(set) var height = 0
    private(set) var generation: UInt64 = 0

    var format: Format = .rgb1555

    /// Called on the emulation thread from retro_video_refresh.
    func write(_ src: UnsafeRawPointer, width w: Int, height h: Int, pitch: Int, as override: Format? = nil) {
        let format = override ?? self.format
        os_unfair_lock_lock(&lock)
        defer { os_unfair_lock_unlock(&lock) }
        if pixels.count < w * h { pixels = [UInt32](repeating: 0, count: w * h) }
        width = w
        height = h
        pixels.withUnsafeMutableBufferPointer { dst in
            let out = dst.baseAddress!
            switch format {
            case .xrgb8888:
                // 0x00RRGGBB little-endian is already B,G,R,X in memory.
                for y in 0..<h {
                    let row = src.advanced(by: y * pitch).assumingMemoryBound(to: UInt32.self)
                    let o = out.advanced(by: y * w)
                    for x in 0..<w { o[x] = row[x] | 0xFF00_0000 }
                }
            case .rgb565:
                for y in 0..<h {
                    let row = src.advanced(by: y * pitch).assumingMemoryBound(to: UInt16.self)
                    let o = out.advanced(by: y * w)
                    for x in 0..<w {
                        let p = UInt32(row[x])
                        let r = (p >> 11) & 0x1F, g = (p >> 5) & 0x3F, b = p & 0x1F
                        let r8 = (r << 3) | (r >> 2), g8 = (g << 2) | (g >> 4), b8 = (b << 3) | (b >> 2)
                        o[x] = 0xFF00_0000 | (r8 << 16) | (g8 << 8) | b8
                    }
                }
            case .rgb1555:
                for y in 0..<h {
                    let row = src.advanced(by: y * pitch).assumingMemoryBound(to: UInt16.self)
                    let o = out.advanced(by: y * w)
                    for x in 0..<w {
                        let p = UInt32(row[x])
                        let r = (p >> 10) & 0x1F, g = (p >> 5) & 0x1F, b = p & 0x1F
                        let r8 = (r << 3) | (r >> 2), g8 = (g << 3) | (g >> 2), b8 = (b << 3) | (b >> 2)
                        o[x] = 0xFF00_0000 | (r8 << 16) | (g8 << 8) | b8
                    }
                }
            }
        }
        generation &+= 1
    }

    /// Run `body` with the current frame while holding the lock.
    func withFrame<R>(_ body: (UnsafeRawPointer, Int, Int, UInt64) -> R) -> R? {
        os_unfair_lock_lock(&lock)
        defer { os_unfair_lock_unlock(&lock) }
        guard width > 0, height > 0 else { return nil }
        return pixels.withUnsafeBytes { body($0.baseAddress!, width, height, generation) }
    }

    /// PNG-ready copy of the current frame for save-state thumbnails.
    func snapshot() -> (pixels: [UInt32], width: Int, height: Int)? {
        os_unfair_lock_lock(&lock)
        defer { os_unfair_lock_unlock(&lock) }
        guard width > 0 else { return nil }
        return (Array(pixels.prefix(width * height)), width, height)
    }
}
