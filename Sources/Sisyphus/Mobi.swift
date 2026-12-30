import Foundation

// Pure-Swift reader for DRM-free PalmDOC, MOBI, AZW, and AZW3 (KF8) ebooks.
enum Mobi {
    private struct Header {
        let baseIndex: Int
        let compression: UInt16
        let textLength: Int
        let textRecordCount: Int
        let encryption: UInt16
        let textEncoding: UInt32
        let fileVersion: UInt32
        let fullName: String
        let firstImageIndex: Int
        let huffOffset: Int
        let huffCount: Int
        let fdstOffset: Int
        let fdstCount: Int
        let extraFlags: UInt16
        let title: String?
        let authors: [String]
        let coverOffset: Int?
        let kf8Boundary: Int?
        let isMobi: Bool
    }

    static func parse(source: URL, into dir: URL, id: UUID, fallback: String, preferredFormat: String) throws -> Book {
        let data = try Data(contentsOf: source)
        let records = try readPDBRecords(from: data)
        guard !records.isEmpty else { throw ReaderError("This ebook contains no records.") }

        let primary = try parseHeader(recordIndex: 0, records: records)
        if primary.encryption != 0 {
            throw ReaderError("This ebook is DRM-protected and cannot be opened.")
        }

        // Dual/combo MOBI+KF8 files store a second header record pointed to by EXTH 121.
        var active = primary
        if let boundary = primary.kf8Boundary,
           boundary > 0, boundary < records.count,
           let kf8 = try? parseHeader(recordIndex: boundary, records: records),
           kf8.isMobi, kf8.fileVersion >= 8, kf8.encryption == 0 {
            active = kf8
        }

        let title = active.title ?? primary.title
            ?? nonEmpty(active.fullName) ?? nonEmpty(primary.fullName)
            ?? pdbName(from: data) ?? fallback
        let authorList = !active.authors.isEmpty ? active.authors : primary.authors
        let author = authorList.joined(separator: ", ")
        let isKF8 = active.isMobi && active.fileVersion >= 8
        let format = isKF8 ? "AZW3" : preferredFormat

        // Decompress text records.
        let textStart = active.baseIndex + 1
        let textEnd = textStart + active.textRecordCount
        guard active.textRecordCount > 0, textEnd <= records.count else {
            throw ReaderError("This ebook has no readable text records.")
        }
        let huff: HuffDecoder? = active.compression == 17480
            ? try HuffDecoder(records: records, offset: active.baseIndex + active.huffOffset, count: active.huffCount)
            : nil

        var rawText = Data()
        rawText.reserveCapacity(min(active.textLength, 32 * 1024 * 1024))
        for i in textStart..<textEnd {
            let trimmed = stripTrailing(records[i], flags: active.extraFlags)
            let chunk: Data
            switch active.compression {
            case 1:
                chunk = trimmed
            case 2:
                chunk = decompressPalmDOC(trimmed)
            case 17480:
                guard let huff else { throw ReaderError("Missing HUFF/CDIC tables.") }
                chunk = try huff.decode(trimmed)
            default:
                throw ReaderError("Unsupported ebook compression (\(active.compression)).")
            }
            rawText.append(chunk)
        }
        if active.textLength > 0 && rawText.count > active.textLength {
            rawText = rawText.prefix(active.textLength)
        }

        // Split KF8 FDST flows (flow 0 = HTML markup, subsequent flows = CSS/assets).
        var markupData = rawText
        var cssPaths: [Int: String] = [:]
        if isKF8 && active.fdstOffset > 0 && active.fdstOffset != Int(UInt32.max) {
            let fdstIndex = active.baseIndex + active.fdstOffset
            if fdstIndex < records.count, let flows = parseFDST(records[fdstIndex], total: rawText.count), !flows.isEmpty {
                markupData = rawText.subdata(in: flows[0])
                if flows.count > 1 {
                    let stylesDir = dir.appendingPathComponent("styles", isDirectory: true)
                    for idx in 1..<flows.count {
                        let flowData = rawText.subdata(in: flows[idx])
                        guard !flowData.isEmpty else { continue }
                        let flowText = decodeString(flowData, encoding: active.textEncoding)
                        let lowered = flowText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
                        if lowered.contains("{") && !lowered.hasPrefix("<html") && !lowered.hasPrefix("<?xml") {
                            try? FileManager.default.createDirectory(at: stylesDir, withIntermediateDirectories: true)
                            let rel = String(format: "styles/flow-%04d.css", idx)
                            try? flowText.write(to: dir.appendingPathComponent(rel), atomically: true, encoding: .utf8)
                            cssPaths[idx] = rel
                        }
                    }
                }
            }
        }

        // Extract images from the active section (or fallback to primary section for combo files).
        let imageStart: Int = {
            if active.firstImageIndex >= 0 && active.firstImageIndex < records.count {
                let abs = active.firstImageIndex
                if imageExtension(records[abs]) != nil { return abs }
                let rel = active.baseIndex + active.firstImageIndex
                if active.baseIndex > 0 && rel < records.count && imageExtension(records[rel]) != nil { return rel }
            }
            if primary.firstImageIndex >= 0 && primary.firstImageIndex < records.count {
                return primary.firstImageIndex
            }
            return records.count
        }()

        var imagePaths: [Int: String] = [:] // 0-based offset from imageStart -> relative path
        if imageStart < records.count {
            let imagesDir = dir.appendingPathComponent("images", isDirectory: true)
            var slot = 0
            for idx in imageStart..<records.count {
                let rec = records[idx]
                if rec.count >= 4 {
                    let magic = String(bytes: rec.prefix(4), encoding: .ascii)
                    if magic == "FLIS" || magic == "FCIS" || magic == "SRCS" || magic == "BOUN" {
                        if magic == "BOUN" { break }
                        slot += 1
                        continue
                    }
                    if rec.count == 4 && rec[0] == 0xE9 && rec[1] == 0x8E && rec[2] == 0x0D && rec[3] == 0x0A {
                        break
                    }
                }
                if let ext = imageExtension(rec) {
                    try? FileManager.default.createDirectory(at: imagesDir, withIntermediateDirectories: true)
                    let rel = String(format: "images/img-%04d.%@", slot + 1, ext)
                    try rec.write(to: dir.appendingPathComponent(rel))
                    imagePaths[slot] = rel
                }
                slot += 1
            }
        }

        let coverOffset = active.coverOffset ?? primary.coverOffset
        let coverPath: String? = coverOffset.flatMap { imagePaths[$0] } ?? imagePaths[0]

        var html = decodeString(markupData, encoding: active.textEncoding)
        html = rewriteReferences(in: html, imagePaths: imagePaths, cssPaths: cssPaths)
        let chapters = try writeChapters(html: html, into: dir, fallbackTitle: title, cssPaths: cssPaths.sorted { $0.key < $1.key }.map(\.value))
        guard !chapters.isEmpty else { throw ReaderError("This ebook has no readable content.") }

        return Book(id: id, title: title, author: author, format: format, chapters: chapters, count: chapters.count, cover: coverPath)
    }

    // MARK: - PalmDB & MOBI Header Parsing

    private static func readPDBRecords(from data: Data) throws -> [Data] {
        guard data.count >= 78 else { throw ReaderError("Invalid or truncated ebook file.") }
        let count = Int(readU16(data, at: 76))
        guard count > 0, 78 + count * 8 <= data.count else {
            throw ReaderError("Invalid ebook record table.")
        }
        var offsets: [Int] = []
        offsets.reserveCapacity(count)
        for i in 0..<count {
            let offset = Int(readU32(data, at: 78 + i * 8))
            guard offset <= data.count else { throw ReaderError("Corrupt ebook record offset.") }
            if let last = offsets.last, offset < last { throw ReaderError("Unsorted ebook record table.") }
            offsets.append(offset)
        }
        var records: [Data] = []
        records.reserveCapacity(count)
        for i in 0..<count {
            let start = offsets[i]
            let end = i + 1 < count ? offsets[i + 1] : data.count
            records.append(data.subdata(in: start..<end))
        }
        return records
    }

    private static func parseHeader(recordIndex: Int, records: [Data]) throws -> Header {
        let rec = records[recordIndex]
        guard rec.count >= 16 else { throw ReaderError("Invalid PalmDOC header.") }
        let compression = readU16(rec, at: 0)
        let textLength = Int(readU32(rec, at: 4))
        let textRecordCount = Int(readU16(rec, at: 8))
        let encryption = readU16(rec, at: 12)

        guard rec.count >= 24, String(bytes: rec[rec.startIndex + 16 ..< rec.startIndex + 20], encoding: .ascii) == "MOBI" else {
            // Plain PalmDOC without MOBI header.
            return Header(baseIndex: recordIndex, compression: compression, textLength: textLength,
                          textRecordCount: textRecordCount, encryption: encryption, textEncoding: 1252,
                          fileVersion: 0, fullName: "", firstImageIndex: -1, huffOffset: -1, huffCount: 0,
                          fdstOffset: -1, fdstCount: 0, extraFlags: 0, title: nil, authors: [],
                          coverOffset: nil, kf8Boundary: nil, isMobi: false)
        }

        let mobiHeaderLength = Int(readU32(rec, at: 20))
        let encoding = rec.count >= 32 ? readU32(rec, at: 28) : 1252
        let version = rec.count >= 40 ? readU32(rec, at: 36) : 0
        var fullName = ""
        if rec.count >= 92 {
            let nameOffset = Int(readU32(rec, at: 84))
            let nameLength = Int(readU32(rec, at: 88))
            if nameLength > 0 && nameLength <= rec.count && nameOffset >= 0 && nameOffset <= rec.count - nameLength {
                fullName = decodeString(rec.subdata(in: nameOffset..<(nameOffset + nameLength)), encoding: encoding)
            }
        }
        let firstImageRaw = rec.count >= 112 ? readU32(rec, at: 108) : UInt32.max
        let firstImageIndex = firstImageRaw == UInt32.max ? -1 : Int(firstImageRaw)
        let huffOffsetRaw = rec.count >= 116 ? readU32(rec, at: 112) : UInt32.max
        let huffOffset = huffOffsetRaw == UInt32.max ? -1 : Int(huffOffsetRaw)
        let huffCount = rec.count >= 120 ? Int(readU32(rec, at: 116)) : 0
        let exthFlags = rec.count >= 132 ? readU32(rec, at: 128) : 0
        let fdstOffsetRaw = (version >= 8 && rec.count >= 196) ? readU32(rec, at: 192) : UInt32.max
        let fdstOffset = fdstOffsetRaw == UInt32.max ? -1 : Int(fdstOffsetRaw)
        let fdstCount = (version >= 8 && rec.count >= 200) ? Int(readU32(rec, at: 196)) : 0
        let extraFlags: UInt16 = (mobiHeaderLength >= 228 && rec.count >= 244) ? readU16(rec, at: 242) : 0

        var title: String?
        var authors: [String] = []
        var coverOffset: Int?
        var kf8Boundary: Int?

        let exthStart = 16 + mobiHeaderLength
        if (exthFlags & 0x40) != 0, exthStart + 12 <= rec.count,
           String(bytes: rec[rec.startIndex + exthStart ..< rec.startIndex + exthStart + 4], encoding: .ascii) == "EXTH" {
            let exthCount = Int(readU32(rec, at: exthStart + 8))
            var cursor = exthStart + 12
            for _ in 0..<exthCount {
                guard cursor + 8 <= rec.count else { break }
                let type = readU32(rec, at: cursor)
                let length = Int(readU32(rec, at: cursor + 4))
                guard length >= 8, cursor + length <= rec.count else { break }
                let value = rec.subdata(in: (cursor + 8)..<(cursor + length))
                switch type {
                case 100:
                    let str = decodeString(value, encoding: encoding).trimmingCharacters(in: .whitespacesAndNewlines)
                    if !str.isEmpty { authors.append(str) }
                case 121:
                    if value.count == 4 {
                        let boundary = readU32(value, at: 0)
                        if boundary != UInt32.max { kf8Boundary = Int(boundary) }
                    }
                case 201:
                    if value.count == 4 {
                        let offset = readU32(value, at: 0)
                        if offset != UInt32.max { coverOffset = Int(offset) }
                    }
                case 503:
                    let str = decodeString(value, encoding: encoding).trimmingCharacters(in: .whitespacesAndNewlines)
                    if !str.isEmpty { title = str }
                default:
                    break
                }
                cursor += length
            }
        }

        return Header(baseIndex: recordIndex, compression: compression, textLength: textLength,
                      textRecordCount: textRecordCount, encryption: encryption, textEncoding: encoding,
                      fileVersion: version, fullName: fullName, firstImageIndex: firstImageIndex,
                      huffOffset: huffOffset, huffCount: huffCount, fdstOffset: fdstOffset,
                      fdstCount: fdstCount, extraFlags: extraFlags, title: title, authors: authors,
                      coverOffset: coverOffset, kf8Boundary: kf8Boundary, isMobi: true)
    }

    private static func parseFDST(_ rec: Data, total: Int) -> [Range<Int>]? {
        guard rec.count >= 12,
              String(bytes: rec.prefix(4), encoding: .ascii) == "FDST" else { return nil }
        let startOffset = Int(readU32(rec, at: 4))
        let count = Int(readU32(rec, at: 8))
        guard startOffset >= 12, count > 0, startOffset + count * 8 <= rec.count else { return nil }
        var ranges: [Range<Int>] = []
        ranges.reserveCapacity(count)
        for i in 0..<count {
            let s = Int(readU32(rec, at: startOffset + i * 8))
            let e = Int(readU32(rec, at: startOffset + i * 8 + 4))
            if s <= e && e <= total {
                ranges.append(s..<e)
            }
        }
        return ranges
    }

    // MARK: - Trailing Data Stripping & Decompression

    private static func stripTrailing(_ record: Data, flags: UInt16) -> Data {
        guard flags != 0, !record.isEmpty else { return record }
        let bytes = [UInt8](record)
        var end = bytes.count
        var mask = flags >> 1
        while mask != 0 {
            if (mask & 1) != 0 {
                let size = readBackwardVarInt(bytes, end: end)
                if size >= 0 && size <= end { end -= size }
            }
            mask >>= 1
        }
        if (flags & 1) != 0 && end > 0 {
            let overlap = Int(bytes[end - 1] & 3) + 1
            if overlap <= end { end -= overlap }
        }
        return Data(bytes[0..<end])
    }

    private static func readBackwardVarInt(_ bytes: [UInt8], end: Int) -> Int {
        var value = 0
        var shift = 0
        var idx = end - 1
        let lower = max(0, end - 4)
        while idx >= lower {
            let b = bytes[idx]
            value |= Int(b & 0x7F) << shift
            if (b & 0x80) != 0 { break }
            shift += 7
            idx -= 1
        }
        return value
    }

    static func decompressPalmDOC(_ data: Data) -> Data {
        let input = [UInt8](data)
        var output: [UInt8] = []
        output.reserveCapacity(input.count * 2)
        var i = 0
        while i < input.count {
            let c = input[i]
            i += 1
            switch c {
            case 0x00:
                output.append(0x00)
            case 0x01...0x08:
                let count = Int(c)
                let end = min(input.count, i + count)
                output.append(contentsOf: input[i..<end])
                i = end
            case 0x09...0x7F:
                output.append(c)
            case 0x80...0xBF:
                guard i < input.count else { break }
                let pair = (Int(c) << 8) | Int(input[i])
                i += 1
                let distance = (pair >> 3) & 0x07FF
                let length = (pair & 0x07) + 3
                if distance > 0 && distance <= output.count {
                    for _ in 0..<length {
                        output.append(output[output.count - distance])
                    }
                }
            default:
                output.append(0x20)
                output.append(c ^ 0x80)
            }
        }
        return Data(output)
    }

    private final class HuffDecoder {
        private let dict1: [(len: Int, term: Bool, maxcode: UInt32)]
        private let mincodes: [UInt64] // 1-indexed (0..32)
        private let maxcodes: [UInt64] // 1-indexed (0..32)
        private var dictionaries: [(phrases: [Data], decoded: [Bool])]
        private let entryBits: Int

        init(records: [Data], offset: Int, count: Int) throws {
            guard count >= 2, offset >= 0, offset + count <= records.count else {
                throw ReaderError("Invalid HUFF/CDIC record range.")
            }
            let huff = records[offset]
            guard huff.count >= 24,
                  String(bytes: huff.prefix(4), encoding: .ascii) == "HUFF" else {
                throw ReaderError("Missing HUFF compression header.")
            }
            // HUFF header: "HUFF", header length (24), then table offsets at 8 and 12.
            // (Matches calibre/KindleUnpack huffcdic implementations.)
            let off1 = Int(readU32(huff, at: 8))
            let off2 = Int(readU32(huff, at: 12))
            guard off1 >= 0, off2 >= 0,
                  off1 <= huff.count, huff.count - off1 >= 256 * 4,
                  off2 <= huff.count, huff.count - off2 >= 64 * 4 else {
                throw ReaderError("Truncated HUFF lookup table.")
            }
            var d1: [(Int, Bool, UInt32)] = []
            d1.reserveCapacity(256)
            for i in 0..<256 {
                let v = readU32(huff, at: off1 + i * 4)
                d1.append((Int(v & 0x1F), (v & 0x80) != 0, v >> 8))
            }
            dict1 = d1

            var mins = [UInt64](repeating: 0, count: 33)
            var maxs = [UInt64](repeating: 0, count: 33)
            for len in 1...32 {
                let rawMin = UInt64(readU32(huff, at: off2 + (len - 1) * 8))
                let rawMax = UInt64(readU32(huff, at: off2 + (len - 1) * 8 + 4))
                mins[len] = rawMin << (32 - len)
                maxs[len] = ((rawMax + 1) << (32 - len)) &- 1
            }
            mincodes = mins
            maxcodes = maxs

            var dicts: [(phrases: [Data], decoded: [Bool])] = []
            var bits = 0
            for idx in (offset + 1)..<(offset + count) {
                let cdic = records[idx]
                guard cdic.count >= 16,
                      String(bytes: cdic.prefix(4), encoding: .ascii) == "CDIC" else {
                    throw ReaderError("Invalid CDIC dictionary record.")
                }
                let headerLen = Int(readU32(cdic, at: 4))
                let phraseCount = Int(readU32(cdic, at: 8))
                bits = Int(readU32(cdic, at: 12))
                guard bits >= 0 && bits <= 24 else { throw ReaderError("Invalid CDIC index width.") }
                // The phrase count in each CDIC header is the cumulative total across all
                // CDIC records; subtract the phrases actually loaded so far (calibre/KindleUnpack).
                let loaded = dicts.reduce(0) { $0 + $1.phrases.count }
                let remaining = phraseCount - loaded
                let localCount = max(0, min(1 << bits, remaining))
                guard remaining >= 0, headerLen + localCount * 2 <= cdic.count else {
                    throw ReaderError("Truncated CDIC offset table.")
                }
                var phrases: [Data] = []
                var flags: [Bool] = []
                phrases.reserveCapacity(localCount)
                flags.reserveCapacity(localCount)
                for j in 0..<localCount {
                    let entryOffset = headerLen + Int(readU16(cdic, at: headerLen + j * 2))
                    guard entryOffset + 2 <= cdic.count else { throw ReaderError("Invalid CDIC phrase offset.") }
                    let meta = readU16(cdic, at: entryOffset)
                    let length = Int(meta & 0x7FFF)
                    let isDecoded = (meta & 0x8000) != 0
                    guard entryOffset + 2 + length <= cdic.count else { throw ReaderError("Truncated CDIC phrase.") }
                    phrases.append(cdic.subdata(in: (entryOffset + 2)..<(entryOffset + 2 + length)))
                    flags.append(isDecoded)
                }
                dicts.append((phrases, flags))
            }
            dictionaries = dicts
            entryBits = bits
        }

        func decode(_ data: Data, depth: Int = 0) throws -> Data {
            guard depth < 16 else { throw ReaderError("HUFF/CDIC dictionary recursion limit exceeded.") }
            let padded = [UInt8](data) + [UInt8](repeating: 0, count: 8)
            var bitPos = 0
            let totalBits = data.count * 8
            var output = Data()
            while bitPos < totalBits {
                let bytePos = bitPos >> 3
                let bitOffset = bitPos & 7
                var word: UInt64 = 0
                for k in 0..<8 {
                    let idx = bytePos + k
                    if idx < padded.count { word = (word << 8) | UInt64(padded[idx]) }
                }
                let code = ((word << bitOffset) >> 32) & 0xFFFF_FFFF
                let entry = dict1[Int(code >> 24)]
                var len = entry.len
                let maxcode: UInt64
                if entry.term {
                    guard len >= 1 && len <= 8 else { throw ReaderError("Corrupt HUFF code length.") }
                    maxcode = ((UInt64(entry.maxcode) + 1) << (32 - len)) &- 1
                } else {
                    if len < 1 { len = 1 }
                    while len < 32 && code < mincodes[len] { len += 1 }
                    maxcode = maxcodes[len]
                }
                bitPos += len
                if bitPos > totalBits { break }
                let dictIndex = Int((maxcode &- code) >> (32 - len))
                let dIdx = dictIndex >> entryBits
                let pIdx = dictIndex & ((1 << entryBits) - 1)
                guard dIdx >= 0 && dIdx < dictionaries.count,
                      pIdx >= 0 && pIdx < dictionaries[dIdx].phrases.count else {
                    throw ReaderError("HUFF/CDIC index out of bounds.")
                }
                if !dictionaries[dIdx].decoded[pIdx] {
                    let expanded = try decode(dictionaries[dIdx].phrases[pIdx], depth: depth + 1)
                    dictionaries[dIdx].phrases[pIdx] = expanded
                    dictionaries[dIdx].decoded[pIdx] = true
                }
                output.append(dictionaries[dIdx].phrases[pIdx])
            }
            return output
        }
    }

    // MARK: - Reference Rewriting & Chapter Splitting

    private static func rewriteReferences(in html: String, imagePaths: [Int: String], cssPaths: [Int: String]) -> String {
        var result = html
        // Rewrite MOBI6 recindex="00001" -> src="images/img-0001.jpg"
        if let regex = try? NSRegularExpression(pattern: #"\brecindex\s*=\s*["']?(\d+)["']?"#, options: [.caseInsensitive]) {
            let ns = result as NSString
            var edits: [(NSRange, String)] = []
            for match in regex.matches(in: result, range: NSRange(location: 0, length: ns.length)) {
                let raw = ns.substring(with: match.range(at: 1))
                if let oneBased = Int(raw), oneBased > 0, let path = imagePaths[oneBased - 1] {
                    edits.append((match.range, "src=\"\(path)\""))
                }
            }
            for (range, replacement) in edits.reversed() {
                result = (result as NSString).replacingCharacters(in: range, with: replacement)
            }
        }
        // Rewrite KF8 kindle:embed:XXXX (base32 0-9A-V) -> images/img-XXXX.ext
        if let regex = try? NSRegularExpression(pattern: #"kindle:embed:([0-9A-Za-z]+)(?:\?[^"'>\s]*)?"#, options: [.caseInsensitive]) {
            let ns = result as NSString
            var edits: [(NSRange, String)] = []
            for match in regex.matches(in: result, range: NSRange(location: 0, length: ns.length)) {
                let token = ns.substring(with: match.range(at: 1)).uppercased()
                if let value = decodeBase32(token), value > 0, let path = imagePaths[value - 1] {
                    edits.append((match.range, path))
                }
            }
            for (range, replacement) in edits.reversed() {
                result = (result as NSString).replacingCharacters(in: range, with: replacement)
            }
        }
        // Rewrite KF8 kindle:flow:XXXX -> styles/flow-XXXX.css
        if let regex = try? NSRegularExpression(pattern: #"kindle:flow:([0-9A-Za-z]+)(?:\?[^"'>\s]*)?"#, options: [.caseInsensitive]) {
            let ns = result as NSString
            var edits: [(NSRange, String)] = []
            for match in regex.matches(in: result, range: NSRange(location: 0, length: ns.length)) {
                let token = ns.substring(with: match.range(at: 1)).uppercased()
                if let value = decodeBase32(token), let path = cssPaths[value] {
                    edits.append((match.range, path))
                }
            }
            for (range, replacement) in edits.reversed() {
                result = (result as NSString).replacingCharacters(in: range, with: replacement)
            }
        }
        return result
    }

    private static func writeChapters(html: String, into dir: URL, fallbackTitle: String, cssPaths: [String]) throws -> [Chapter] {
        // Strip outer html/head/body wrapper if present so sections can be wrapped cleanly.
        let innerBody = extractBody(html)
        let styleLinks = cssPaths.map { "<link rel=\"stylesheet\" href=\"\($0)\">" }.joined()

        let pattern = #"<mbp:pagebreak\b[^>]*/?\s*>"#
        let rawSections: [String]
        if let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) {
            let ns = innerBody as NSString
            let matches = regex.matches(in: innerBody, range: NSRange(location: 0, length: ns.length))
            var parts: [String] = []
            var last = 0
            for match in matches {
                if match.range.location > last {
                    parts.append(ns.substring(with: NSRange(location: last, length: match.range.location - last)))
                }
                last = match.range.location + match.range.length
            }
            if last < ns.length {
                parts.append(ns.substring(from: last))
            }
            rawSections = parts.filter { !stripTags($0).trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || $0.lowercased().contains("<img") }
        } else {
            rawSections = [innerBody]
        }

        let sections = rawSections.isEmpty ? [innerBody] : rawSections
        var chapters: [Chapter] = []
        let maxSections = 300
        let finalSections: [String]
        if sections.count > maxSections {
            var merged: [String] = Array(sections.prefix(maxSections - 1))
            merged.append(sections.dropFirst(maxSections - 1).joined(separator: "<hr/>"))
            finalSections = merged
        } else {
            finalSections = sections
        }

        for (index, body) in finalSections.enumerated() {
            let fileName = String(format: "ch-%04d.html", index + 1)
            let doc = "<!doctype html><html><head><meta charset=\"utf-8\"><title>\(escapeHTML(fallbackTitle))</title>\(styleLinks)</head><body>\(body)</body></html>"
            try doc.write(to: dir.appendingPathComponent(fileName), atomically: true, encoding: .utf8)
            let heading = firstHeading(in: body) ?? (finalSections.count == 1 ? fallbackTitle : "Section \(index + 1)")
            chapters.append(Chapter(title: heading, path: fileName))
        }
        return chapters
    }

    // MARK: - Helpers

    private static func extractBody(_ html: String) -> String {
        guard let startRegex = try? NSRegularExpression(pattern: "<body\\b[^>]*>", options: [.caseInsensitive]),
              let endRegex = try? NSRegularExpression(pattern: "</body>", options: [.caseInsensitive]) else {
            return html
        }
        let ns = html as NSString
        let range = NSRange(location: 0, length: ns.length)
        guard let start = startRegex.firstMatch(in: html, range: range) else { return html }
        let bodyStart = start.range.location + start.range.length
        let endSearch = NSRange(location: bodyStart, length: ns.length - bodyStart)
        let bodyEnd = endRegex.firstMatch(in: html, range: endSearch)?.range.location ?? ns.length
        return ns.substring(with: NSRange(location: bodyStart, length: bodyEnd - bodyStart))
    }

    private static func firstHeading(in html: String) -> String? {
        guard let regex = try? NSRegularExpression(pattern: "<h[1-3]\\b[^>]*>(.*?)</h[1-3]>", options: [.caseInsensitive, .dotMatchesLineSeparators]),
              let match = regex.firstMatch(in: html, range: NSRange(location: 0, length: (html as NSString).length)) else {
            return nil
        }
        let text = stripTags((html as NSString).substring(with: match.range(at: 1)))
            .components(separatedBy: .whitespacesAndNewlines)
            .filter { !$0.isEmpty }
            .joined(separator: " ")
        let clean = unescapeHTML(text)
        guard !clean.isEmpty else { return nil }
        return clean.count > 80 ? String(clean.prefix(80)) + "…" : clean
    }

    private static func stripTags(_ html: String) -> String {
        guard let regex = try? NSRegularExpression(pattern: "<[^>]+>") else { return html }
        return regex.stringByReplacingMatches(in: html, range: NSRange(location: 0, length: (html as NSString).length), withTemplate: " ")
    }

    private static func escapeHTML(_ text: String) -> String {
        text.replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;")
    }

    static func unescapeHTML(_ text: String) -> String {
        var result = text
        let named: [(String, String)] = [
            ("&nbsp;", " "), ("&lt;", "<"), ("&gt;", ">"),
            ("&quot;", "\""), ("&#39;", "'"), ("&apos;", "'"),
            ("&amp;", "&")
        ]
        for (entity, value) in named {
            result = result.replacingOccurrences(of: entity, with: value)
        }
        if let regex = try? NSRegularExpression(pattern: "&#(x?[0-9A-Fa-f]+);") {
            let ns = result as NSString
            var edits: [(NSRange, String)] = []
            for match in regex.matches(in: result, range: NSRange(location: 0, length: ns.length)) {
                let raw = ns.substring(with: match.range(at: 1))
                let code: UInt32? = raw.lowercased().hasPrefix("x")
                    ? UInt32(raw.dropFirst(), radix: 16)
                    : UInt32(raw, radix: 10)
                if let code, let scalar = Unicode.Scalar(code) {
                    edits.append((match.range, String(scalar)))
                }
            }
            for (range, replacement) in edits.reversed() {
                result = (result as NSString).replacingCharacters(in: range, with: replacement)
            }
        }
        return result
    }

    private static func decodeBase32(_ text: String) -> Int? {
        var value = 0
        for scalar in text.unicodeScalars {
            let digit: Int
            if scalar.value >= 48 && scalar.value <= 57 {
                digit = Int(scalar.value - 48)
            } else if scalar.value >= 65 && scalar.value <= 86 {
                digit = Int(scalar.value - 65) + 10
            } else {
                return nil
            }
            value = value * 32 + digit
        }
        return value
    }

    private static func imageExtension(_ data: Data) -> String? {
        guard data.count >= 12 else { return nil }
        let b = [UInt8](data.prefix(12))
        if b[0] == 0xFF && b[1] == 0xD8 && b[2] == 0xFF { return "jpg" }
        if b[0] == 0x89 && b[1] == 0x50 && b[2] == 0x4E && b[3] == 0x47 { return "png" }
        if b[0] == 0x47 && b[1] == 0x49 && b[2] == 0x46 && b[3] == 0x38 { return "gif" }
        if b[0] == 0x42 && b[1] == 0x4D { return "bmp" }
        if b[0] == 0x52 && b[1] == 0x49 && b[2] == 0x46 && b[3] == 0x46 &&
           b[8] == 0x57 && b[9] == 0x45 && b[10] == 0x42 && b[11] == 0x50 { return "webp" }
        return nil
    }

    private static func decodeString(_ data: Data, encoding: UInt32) -> String {
        if encoding == 65001, let utf8 = String(data: data, encoding: .utf8) {
            return utf8
        }
        return String(data: data, encoding: .utf8)
            ?? String(data: data, encoding: .windowsCP1252)
            ?? String(data: data, encoding: .isoLatin1)
            ?? ""
    }

    private static func pdbName(from data: Data) -> String? {
        guard data.count >= 32 else { return nil }
        let slice = data.prefix(32).prefix { $0 != 0 }
        let name = String(bytes: slice, encoding: .ascii)?
            .replacingOccurrences(of: "_", with: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return nonEmpty(name ?? "")
    }

    private static func nonEmpty(_ s: String) -> String? {
        let trimmed = s.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }

    private static func readU16(_ data: Data, at offset: Int) -> UInt16 {
        let i = data.startIndex + offset
        return (UInt16(data[i]) << 8) | UInt16(data[i + 1])
    }

    private static func readU32(_ data: Data, at offset: Int) -> UInt32 {
        let i = data.startIndex + offset
        return (UInt32(data[i]) << 24) | (UInt32(data[i + 1]) << 16) | (UInt32(data[i + 2]) << 8) | UInt32(data[i + 3])
    }
}
