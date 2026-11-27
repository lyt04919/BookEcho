import Foundation
import zlib

/// 基于系统 `zlib` 实现的纯内存态 ZIP 读取器，专用于安全读取 `.epub` 压缩包内条目（不向磁盘解压）。
public final class MiniZipReader {
    public struct Entry {
        public let name: String
        public let compressionMethod: UInt16
        public let compressedSize: UInt32
        public let uncompressedSize: UInt32
        public let localHeaderOffset: UInt32
    }

    private let data: Data
    private let entries: [Entry]

    /// 从内存中的 ZIP 字节数据初始化并解析 Central Directory。
    /// - Parameter data: ZIP 文件完整字节数据
    /// - Returns: 若文件不是合法 ZIP 归档则返回 `nil`
    public init?(data: Data) {
        self.data = data
        guard let parsed = MiniZipReader.parseCentralDirectory(from: data) else {
            return nil
        }
        self.entries = parsed
    }

    /// 从指定本地文件路径读取并解析 ZIP 归档。
    public convenience init?(filePath: String) {
        guard let data = try? Data(contentsOf: URL(fileURLWithPath: filePath), options: .mappedIfSafe) else {
            return nil
        }
        self.init(data: data)
    }

    /// 返回归档内所有条目名称列表。
    public func entryNames() -> [String] {
        entries.map(\.name)
    }

    /// 读取指定名称的条目字节数据（支持精确、URL 解码及大小写不敏感匹配）。
    /// - Parameter name: 归档内相对路径
    /// - Returns: 解压后的字节数据；条目不存在或解压失败时返回 `nil`
    public func readEntryData(named name: String) -> Data? {
        let normalized = name.replacingOccurrences(of: "\\", with: "/")
            .trimmingCharacters(in: CharacterSet(charactersIn: "/"))

        let target: Entry? = entries.first(where: { entry in
            let eName = entry.name.replacingOccurrences(of: "\\", with: "/")
                .trimmingCharacters(in: CharacterSet(charactersIn: "/"))
            if eName == normalized { return true }
            if let decoded = eName.removingPercentEncoding, decoded == normalized { return true }
            return eName.lowercased() == normalized.lowercased()
        })

        guard let entry = target else { return nil }
        return extractEntry(entry)
    }

    /// 读取指定条目并解码为 UTF-8 文本。
    public func readEntryText(named name: String) -> String? {
        guard let raw = readEntryData(named: name) else { return nil }
        return String(data: raw, encoding: .utf8)
    }

    // MARK: - ZIP 二进制结构解析

    private static func readUInt16LE(_ data: Data, at offset: Int) -> UInt16? {
        guard offset >= 0, offset + 2 <= data.count else { return nil }
        return UInt16(data[offset]) | (UInt16(data[offset + 1]) << 8)
    }

    private static func readUInt32LE(_ data: Data, at offset: Int) -> UInt32? {
        guard offset >= 0, offset + 4 <= data.count else { return nil }
        return UInt32(data[offset])
            | (UInt32(data[offset + 1]) << 8)
            | (UInt32(data[offset + 2]) << 16)
            | (UInt32(data[offset + 3]) << 24)
    }

    private static func parseCentralDirectory(from data: Data) -> [Entry]? {
        guard data.count >= 22 else { return nil }
        let searchStart = max(0, data.count - 65557)
        var eocdOffset: Int?
        var idx = data.count - 22
        while idx >= searchStart {
            if readUInt32LE(data, at: idx) == 0x06054b50 {
                eocdOffset = idx
                break
            }
            idx -= 1
        }
        guard let eocd = eocdOffset,
              let totalEntries = readUInt16LE(data, at: eocd + 10),
              let cdOffset = readUInt32LE(data, at: eocd + 16) else {
            return nil
        }

        var cursor = Int(cdOffset)
        var result: [Entry] = []
        result.reserveCapacity(Int(totalEntries))

        for _ in 0..<Int(totalEntries) {
            guard readUInt32LE(data, at: cursor) == 0x02014b50,
                  let method = readUInt16LE(data, at: cursor + 10),
                  let compSize = readUInt32LE(data, at: cursor + 20),
                  let uncompSize = readUInt32LE(data, at: cursor + 24),
                  let nameLen = readUInt16LE(data, at: cursor + 28),
                  let extraLen = readUInt16LE(data, at: cursor + 30),
                  let commentLen = readUInt16LE(data, at: cursor + 32),
                  let localOffset = readUInt32LE(data, at: cursor + 42) else {
                break
            }

            let nameStart = cursor + 46
            let nameEnd = nameStart + Int(nameLen)
            guard nameEnd <= data.count else { break }
            let nameData = data.subdata(in: nameStart..<nameEnd)
            let name = String(data: nameData, encoding: .utf8) ?? ""

            result.append(Entry(
                name: name,
                compressionMethod: method,
                compressedSize: compSize,
                uncompressedSize: uncompSize,
                localHeaderOffset: localOffset
            ))
            cursor = nameEnd + Int(extraLen) + Int(commentLen)
        }
        return result
    }

    private func extractEntry(_ entry: Entry) -> Data? {
        let lh = Int(entry.localHeaderOffset)
        guard MiniZipReader.readUInt32LE(data, at: lh) == 0x04034b50,
              let nameLen = MiniZipReader.readUInt16LE(data, at: lh + 26),
              let extraLen = MiniZipReader.readUInt16LE(data, at: lh + 28) else {
            return nil
        }

        let payloadStart = lh + 30 + Int(nameLen) + Int(extraLen)
        let payloadEnd = payloadStart + Int(entry.compressedSize)
        guard payloadStart >= 0, payloadEnd <= data.count else { return nil }
        let compressed = data.subdata(in: payloadStart..<payloadEnd)

        if entry.compressionMethod == 0 {
            return compressed
        } else if entry.compressionMethod == 8 {
            return inflateDeflate(compressed, expectedSize: Int(entry.uncompressedSize))
        }
        return nil
    }

    private func inflateDeflate(_ compressed: Data, expectedSize: Int) -> Data? {
        if compressed.isEmpty { return Data() }
        // 防止畸形压缩包导致无限内存分配，单条目上限 64 MB
        let maxAllowedBytes = 64 * 1024 * 1024
        if expectedSize > maxAllowedBytes { return nil }

        var stream = z_stream()
        let initStatus = inflateInit2_(&stream, -MAX_WBITS, ZLIB_VERSION, Int32(MemoryLayout<z_stream>.size))
        guard initStatus == Z_OK else { return nil }
        defer { inflateEnd(&stream) }

        var output = Data(capacity: max(expectedSize, 4096))
        let chunkSize = 65536
        var buffer = [UInt8](repeating: 0, count: chunkSize)

        let success: Bool = compressed.withUnsafeBytes { rawBuf in
            guard let basePtr = rawBuf.bindMemory(to: Bytef.self).baseAddress else { return false }
            stream.next_in = UnsafeMutablePointer<Bytef>(mutating: basePtr)
            stream.avail_in = uInt(compressed.count)

            while true {
                let status: Int32 = buffer.withUnsafeMutableBytes { outRaw in
                    guard let outPtr = outRaw.bindMemory(to: Bytef.self).baseAddress else { return Z_DATA_ERROR }
                    stream.next_out = outPtr
                    stream.avail_out = uInt(chunkSize)
                    return inflate(&stream, Z_NO_FLUSH)
                }

                let produced = chunkSize - Int(stream.avail_out)
                if produced > 0 {
                    if output.count + produced > maxAllowedBytes { return false }
                    output.append(contentsOf: buffer[0..<produced])
                }

                if status == Z_STREAM_END {
                    return true
                }
                if status != Z_OK {
                    return false
                }
                if stream.avail_in == 0 && produced == 0 {
                    return false
                }
            }
        }
        return success ? output : nil
    }
}
