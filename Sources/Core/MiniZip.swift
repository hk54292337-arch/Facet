// SPDX-License-Identifier: GPL-3.0-only
//
//  MiniZip.swift
//  Minimal ZIP reader for .tendies wallpaper packages and .passthm keypad
//  themes: stored and deflated entries, no encryption, no ZIP64.
//

import Foundation
import Compression

enum MiniZipError: LocalizedError {
    case invalid
    case unsupported(Int)
    case traversal(String)

    var errorDescription: String? {
        switch self {
        case .invalid: return "压缩包格式无法识别或已损坏"
        case .unsupported(let method): return "压缩包使用了不支持的压缩方式（\(method)）"
        case .traversal(let path): return "压缩包包含非法路径：\(path)"
        }
    }
}

enum MiniZip {
    /// Extracts `fileURL` (a regular or security-scoped URL) below `destination`.
    static func extract(fileURL: URL, to destination: URL) throws {
        let accessed = fileURL.startAccessingSecurityScopedResource()
        defer { if accessed { fileURL.stopAccessingSecurityScopedResource() } }

        let data = try Data(contentsOf: fileURL)
        let end = findEndOfCentralDirectory(data)
        guard end >= 0, end + 22 <= data.count else { throw MiniZipError.invalid }
        let entryCount = u16(data, end + 10)
        var cursor = u32(data, end + 16)
        guard entryCount > 0 else { throw MiniZipError.invalid }

        let fm = FileManager.default
        try fm.createDirectory(at: destination, withIntermediateDirectories: true)

        for _ in 0..<entryCount {
            guard cursor + 46 <= data.count, u32(data, cursor) == 0x02014b50 else { throw MiniZipError.invalid }
            let flags = u16(data, cursor + 8)
            let method = u16(data, cursor + 10)
            let compressedSize = u32(data, cursor + 20)
            let size = u32(data, cursor + 24)
            let nameLength = u16(data, cursor + 28)
            let extraLength = u16(data, cursor + 30)
            let commentLength = u16(data, cursor + 32)
            let localHeader = u32(data, cursor + 42)
            let next = cursor + 46 + nameLength + extraLength + commentLength

            let nameStart = cursor + 46
            guard nameStart + nameLength <= data.count else { throw MiniZipError.invalid }
            var name = String(decoding: data.subdata(in: nameStart..<nameStart + nameLength), as: UTF8.self)
            if flags & 0x800 == 0, let repaired = repairLegacyName(data, nameStart, nameLength) {
                name = repaired
            }
            cursor = next

            // Reject anything that would write outside the destination.
            let parts = name.split(separator: "/")
            let escaped = name.contains("\\") && name.split(separator: "\\").contains("..")
            if name.hasPrefix("/") || escaped || parts.contains("..") {
                throw MiniZipError.traversal(name)
            }
            // Hidden files matter: a descriptor stores part of its state in
            // ".com.apple.posterkit.provider.contents.configurableOptions.plist".
            // Only macOS junk is dropped.
            let junk = parts.contains("__MACOSX") || name.hasSuffix(".DS_Store")
                || parts.contains(where: { $0.hasPrefix("._") })
            if parts.isEmpty || junk {
                continue
            }

            let relative = parts.joined(separator: "/")
            if name.hasSuffix("/") {
                try fm.createDirectory(at: destination.appendingPathComponent(relative), withIntermediateDirectories: true)
                continue
            }

            guard localHeader + 30 <= data.count, u32(data, localHeader) == 0x04034b50 else { throw MiniZipError.invalid }
            let start = localHeader + 30 + u16(data, localHeader + 26) + u16(data, localHeader + 28)
            guard start + compressedSize <= data.count else { throw MiniZipError.invalid }
            let compressed = data.subdata(in: start..<start + compressedSize)
            let payload: Data
            switch method {
            case 0: payload = compressed
            case 8: payload = try inflate(compressed, size: size)
            default: throw MiniZipError.unsupported(method)
            }

            let target = destination.appendingPathComponent(relative)
            try fm.createDirectory(at: target.deletingLastPathComponent(), withIntermediateDirectories: true)
            try payload.write(to: target, options: .atomic)
        }
    }

    private static func u16(_ data: Data, _ offset: Int) -> Int {
        Int(data[offset]) | Int(data[offset + 1]) << 8
    }

    private static func u32(_ data: Data, _ offset: Int) -> Int {
        Int(data[offset]) | Int(data[offset + 1]) << 8 | Int(data[offset + 2]) << 16 | Int(data[offset + 3]) << 24
    }

    private static func findEndOfCentralDirectory(_ data: Data) -> Int {
        var index = data.count - 22
        let floor = max(0, data.count - 65557)
        while index >= floor {
            if u32(data, index) == 0x06054b50 { return index }
            index -= 1
        }
        return -1
    }

    /// Entry names written without the UTF-8 flag are usually UTF-8 anyway;
    /// if they are not, fall back to GB18030, the encoding Chinese archivers use.
    private static func repairLegacyName(_ data: Data, _ start: Int, _ length: Int) -> String? {
        guard length > 0 else { return nil }
        let bytes = data.subdata(in: start..<start + length)
        guard String(data: bytes, encoding: .utf8) == nil else { return nil }
        let encoding = String.Encoding(rawValue: CFStringConvertEncodingToNSStringEncoding(
            CFStringEncoding(CFStringEncodings.GB_18030_2000.rawValue)))
        return String(data: bytes, encoding: encoding)
    }

    private static func inflate(_ input: Data, size: Int) throws -> Data {
        guard size > 0 else { return Data() }
        guard !input.isEmpty else { throw MiniZipError.invalid }
        var output = Data(count: size)
        let written = output.withUnsafeMutableBytes { destination -> Int in
            input.withUnsafeBytes { source -> Int in
                Int(compression_decode_buffer(
                    destination.bindMemory(to: UInt8.self).baseAddress!, size,
                    source.bindMemory(to: UInt8.self).baseAddress!, input.count,
                    nil, COMPRESSION_ZLIB))
            }
        }
        guard written == size else { throw MiniZipError.invalid }
        return output
    }
}
