import Compression
import Foundation

/// Excel and Word files are ZIP files. This writes them without compression and reads both kinds.
enum Zip {
    private static let crcTable: [UInt32] = (0..<256).map { n -> UInt32 in
        var c = UInt32(n)
        for _ in 0..<8 { c = c & 1 == 1 ? 0xEDB8_8320 ^ (c >> 1) : c >> 1 }
        return c
    }

    static func crc32(_ data: Data) -> UInt32 {
        var c: UInt32 = 0xFFFF_FFFF
        for b in data { c = crcTable[Int((c ^ UInt32(b)) & 0xFF)] ^ (c >> 8) }
        return c ^ 0xFFFF_FFFF
    }

    private static func append<T: FixedWidthInteger>(_ v: T, to d: inout Data) {
        withUnsafeBytes(of: v.littleEndian) { d.append(contentsOf: $0) }
    }

    static func pack(_ files: [(name: String, content: Data)]) -> Data {
        var out = Data()
        var directory = Data()
        for f in files {
            let name = Data(f.name.utf8)
            let start = UInt32(out.count)
            var facts = Data()
            append(UInt16(20), to: &facts)     // version
            append(UInt16(0x0800), to: &facts) // names are UTF-8
            append(UInt16(0), to: &facts)      // not compressed
            append(UInt16(0), to: &facts)      // time
            append(UInt16(0x21), to: &facts)   // 1 January 1980
            append(crc32(f.content), to: &facts)
            append(UInt32(f.content.count), to: &facts)
            append(UInt32(f.content.count), to: &facts)
            append(UInt16(name.count), to: &facts)
            append(UInt16(0), to: &facts)
            append(UInt32(0x0403_4B50), to: &out)
            out.append(facts)
            out.append(name)
            out.append(f.content)
            append(UInt32(0x0201_4B50), to: &directory)
            append(UInt16(20), to: &directory)
            directory.append(facts)
            append(UInt16(0), to: &directory) // comment
            append(UInt16(0), to: &directory) // disk
            append(UInt16(0), to: &directory)
            append(UInt32(0), to: &directory)
            append(start, to: &directory)
            directory.append(name)
        }
        let at = UInt32(out.count)
        out.append(directory)
        append(UInt32(0x0605_4B50), to: &out)
        append(UInt16(0), to: &out)
        append(UInt16(0), to: &out)
        append(UInt16(files.count), to: &out)
        append(UInt16(files.count), to: &out)
        append(UInt32(directory.count), to: &out)
        append(at, to: &out)
        append(UInt16(0), to: &out)
        return out
    }

    struct Damaged: Error {}

    private static func number(_ b: [UInt8], _ at: Int, _ bytes: Int) throws -> Int {
        guard at >= 0, at + bytes <= b.count else { throw Damaged() }
        return (0..<bytes).reduce(0) { $0 | Int(b[at + $1]) << (8 * $1) }
    }

    /// The parts whose names are wanted, together at most `limit` bytes.
    static func unpack(_ data: Data, limit: Int, wanted: (String) -> Bool) throws -> [String: Data] {
        let b = [UInt8](data)
        var end = b.count - 22
        while end >= 0 {
            if try number(b, end, 4) == 0x0605_4B50 { break }
            end -= 1
        }
        guard end >= 0 else { throw Damaged() }
        var at = try number(b, end + 16, 4)
        var room = limit
        var parts: [String: Data] = [:]
        for _ in 0..<(try number(b, end + 10, 2)) {
            guard try number(b, at, 4) == 0x0201_4B50 else { throw Damaged() }
            let method = try number(b, at + 10, 2)
            let packed = try number(b, at + 20, 4)
            let size = try number(b, at + 24, 4)
            let nameLength = try number(b, at + 28, 2)
            let extra = try number(b, at + 30, 2) + number(b, at + 32, 2)
            let local = try number(b, at + 42, 4)
            guard at + 46 + nameLength <= b.count else { throw Damaged() }
            let name = String(decoding: b[(at + 46)..<(at + 46 + nameLength)], as: UTF8.self)
            at += 46 + nameLength + extra
            if !wanted(name) { continue }
            room -= size
            guard room >= 0 else { throw Damaged() }
            let start = try local + 30 + number(b, local + 26, 2) + number(b, local + 28, 2)
            guard start + packed <= b.count else { throw Damaged() }
            let content = Array(b[start..<(start + packed)])
            if method == 0 {
                parts[name] = Data(content)
            } else if method == 8 {
                parts[name] = try inflate(content, size: size)
            } else {
                throw Damaged()
            }
        }
        return parts
    }

    private static func inflate(_ packed: [UInt8], size: Int) throws -> Data {
        if size == 0 { return Data() }
        var out = [UInt8](repeating: 0, count: size)
        let n = compression_decode_buffer(&out, size, packed, packed.count, nil, COMPRESSION_ZLIB)
        guard n == size else { throw Damaged() }
        return Data(out)
    }
}

/// A small tree of an XML file; names are without their prefix.
final class XMLNode {
    let name: String
    let attributes: [String: String]
    var children: [XMLNode] = []
    var text = ""

    init(name: String, attributes: [String: String]) {
        self.name = name
        self.attributes = attributes
    }

    func all(_ name: String) -> [XMLNode] { children.filter { $0.name == name } }

    static func parse(_ data: Data) throws -> XMLNode {
        let builder = Builder()
        let parser = XMLParser(data: data)
        parser.delegate = builder
        guard parser.parse(), let root = builder.root else { throw Zip.Damaged() }
        return root
    }

    private final class Builder: NSObject, XMLParserDelegate {
        var root: XMLNode?
        private var open: [XMLNode] = []

        func parser(_ parser: XMLParser, didStartElement elementName: String, namespaceURI: String?,
                    qualifiedName qName: String?, attributes attributeDict: [String: String] = [:]) {
            let name = elementName.split(separator: ":").last.map(String.init) ?? elementName
            let node = XMLNode(name: name, attributes: attributeDict)
            if let parent = open.last { parent.children.append(node) } else { root = node }
            open.append(node)
        }

        func parser(_ parser: XMLParser, foundCharacters string: String) { open.last?.text += string }

        func parser(_ parser: XMLParser, didEndElement elementName: String, namespaceURI: String?,
                    qualifiedName qName: String?) { open.removeLast() }
    }
}
