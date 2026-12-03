import CryptoKit
import Foundation

nonisolated extension UUID {
    /// The same id for the same `seed` on every device and every launch: the
    /// first 16 bytes of a SHA-256 of the seed's UTF-8, marked as an RFC 9562
    /// version 8 (custom) UUID. Callers start the seed with their own kind
    /// ("TimetableBlockSplit|…") so two kinds never share an id.
    init(stableFrom seed: String) {
        var bytes = Array(SHA256.hash(data: Data(seed.utf8)).prefix(16))
        bytes[6] = (bytes[6] & 0x0F) | 0x80
        bytes[8] = (bytes[8] & 0x3F) | 0x80
        self.init(uuid: (
            bytes[0], bytes[1], bytes[2], bytes[3], bytes[4], bytes[5], bytes[6], bytes[7],
            bytes[8], bytes[9], bytes[10], bytes[11], bytes[12], bytes[13], bytes[14], bytes[15]
        ))
    }
}
