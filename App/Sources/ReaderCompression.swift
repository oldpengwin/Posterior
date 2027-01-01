import Foundation

enum ReaderCompressionError: Error, Sendable {
    case encodeFailed
    case decodeFailed
}

enum ReaderCompression {
    /// LZMA is used for article text and public feed metadata. The archive
    /// stores only the compressed bytes; uncompressed render pages and text
    /// are temporary and removed when the reader closes.
    static func compress(_ data: Data) throws -> Data {
        do {
            return try (data as NSData).compressed(using: .lzma) as Data
        } catch {
            throw ReaderCompressionError.encodeFailed
        }
    }

    static func decompress(_ data: Data) throws -> Data {
        do {
            return try (data as NSData).decompressed(using: .lzma) as Data
        } catch {
            throw ReaderCompressionError.decodeFailed
        }
    }

    static func compressString(_ string: String) throws -> Data {
        try compress(Data(string.utf8))
    }

    static func decompressString(_ data: Data) throws -> String {
        let raw = try decompress(data)
        guard let string = String(data: raw, encoding: .utf8) else {
            throw ReaderCompressionError.decodeFailed
        }
        return string
    }
}
