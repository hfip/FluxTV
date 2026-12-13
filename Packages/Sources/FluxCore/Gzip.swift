import Compression
import Foundation

/// فك ضغط gzip (لملفات XMLTV بصيغة .xml.gz) باستخدام إطار Compression من Apple.
/// نتجاوز ترويسة gzip يدوياً ثم نفك تدفق DEFLATE الخام.
public enum Gzip {
    public static func decompress(_ data: Data) -> Data? {
        let bytes = [UInt8](data)
        guard bytes.count > 18, bytes[0] == 0x1f, bytes[1] == 0x8b, bytes[2] == 0x08 else {
            return nil
        }
        let flags = bytes[3]
        var offset = 10
        if flags & 0x04 != 0 { // FEXTRA
            guard offset + 2 <= bytes.count else { return nil }
            let extraLength = Int(bytes[offset]) | (Int(bytes[offset + 1]) << 8)
            offset += 2 + extraLength
        }
        if flags & 0x08 != 0 { // FNAME
            while offset < bytes.count, bytes[offset] != 0 { offset += 1 }
            offset += 1
        }
        if flags & 0x10 != 0 { // FCOMMENT
            while offset < bytes.count, bytes[offset] != 0 { offset += 1 }
            offset += 1
        }
        if flags & 0x02 != 0 { offset += 2 } // FHCRC
        // آخر 8 بايتات: CRC32 وحجم البيانات الأصلية
        guard offset < bytes.count - 8 else { return nil }
        let payload = Array(bytes[offset..<(bytes.count - 8)])

        var capacity = max(payload.count * 4, 1 << 20)
        for _ in 0..<8 {
            var destination = [UInt8](repeating: 0, count: capacity)
            let written = compression_decode_buffer(
                &destination, capacity,
                payload, payload.count,
                nil, COMPRESSION_ZLIB
            )
            if written > 0, written < capacity {
                return Data(destination[..<written])
            }
            if written == 0 { return nil }
            capacity *= 2 // امتلأت الذاكرة، جرّب حجماً أكبر
        }
        return nil
    }

    public static func isGzip(_ data: Data) -> Bool {
        data.count >= 2 && data[data.startIndex] == 0x1f && data[data.index(after: data.startIndex)] == 0x8b
    }
}
