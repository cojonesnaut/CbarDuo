// Adapted from Lithe (https://github.com/aliakpoyraz/lithe).
// Copyright (c) 2026 Ali Akpoyraz. MIT License — see THIRD_PARTY_NOTICES.md.

import Foundation

/// Just enough TLS to cut the first message of a connection into pieces.
/// Nothing is ever decrypted; only the record's outline is read.
struct ClientHello {
    let version: (UInt8, UInt8)
    /// The handshake message after the five-byte record header.
    let payload: Range<Int>

    /// How many bytes the first TLS record takes up, header included. Nil for
    /// anything that isn't a TLS handshake, which is then passed on untouched.
    static func recordLength(_ bytes: [UInt8]) -> Int? {
        guard bytes.count >= 5, bytes[0] == 0x16, bytes[1] == 0x03 else { return nil }
        return 5 + Int(bytes[3]) << 8 + Int(bytes[4])
    }

    /// Nil unless the whole record is there: cutting up half a record would
    /// leave the other half without a header.
    init?(_ bytes: [UInt8]) {
        guard let length = Self.recordLength(bytes), length > 5, bytes.count >= length else { return nil }
        version = (bytes[1], bytes[2])
        payload = 5..<length
    }
}

/// How the first message to a blocked site is cut up, so that a filter never
/// sees the whole site name in one piece. The server still gets the same message.
enum BypassMethod: String, Codable, CaseIterable, Sendable {
    /// Several smaller TLS records, each in a packet of its own. The only one
    /// that works against filters that put packets back together.
    case records
    /// Two bytes, then the rest.
    case firstBytes
    /// A few cuts in unpredictable places.
    case random

    var title: String {
        switch self {
        case .records: localized("Standard")
        case .firstBytes: localized("Alternative 1")
        case .random: localized("Alternative 2")
        }
    }

    func pieces(of data: Data) -> [Data] {
        guard data.count > 1 else { return [data] }
        switch self {
        case .firstBytes:
            return Self.cut(data, at: [min(2, data.count - 1)])
        case .random:
            return Self.cut(data, at: (1..<data.count).shuffled().prefix(2).sorted())
        case .records:
            return Self.records(data)
        }
    }

    private static func cut(_ data: Data, at points: [Int]) -> [Data] {
        let bounds = [0] + points + [data.count]
        return zip(bounds, bounds.dropFirst()).map { Data(data.dropFirst($0).prefix($1 - $0)) }
    }

    /// TLS allows a handshake message to span several records, so every server
    /// understands this.
    private static func records(_ data: Data) -> [Data] {
        let bytes = [UInt8](data)
        let size = 40
        guard let hello = ClientHello(bytes), hello.payload.count > size else { return cut(data, at: [min(2, data.count - 1)]) }
        var result = stride(from: hello.payload.lowerBound, to: hello.payload.upperBound, by: size).map { start -> Data in
            let piece = bytes[start..<min(start + size, hello.payload.upperBound)]
            return Data([0x16, hello.version.0, hello.version.1, UInt8(piece.count >> 8), UInt8(piece.count & 0xFF)] + piece)
        }
        if bytes.count > hello.payload.upperBound { result.append(Data(bytes[hello.payload.upperBound...])) }
        return result
    }
}
