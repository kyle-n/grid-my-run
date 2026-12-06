import Foundation
import zlib

enum WordDocument {
    static func write(mapGrid: Data, directionsGrid: Data, to url: URL) throws {
        var archive = ZIPArchive()
        try archive.add("[Content_Types].xml", xml: """
        <Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types">
          <Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/>
          <Default Extension="png" ContentType="image/png"/>
          <Override PartName="/word/document.xml" ContentType="application/vnd.openxmlformats-officedocument.wordprocessingml.document.main+xml"/>
        </Types>
        """)
        try archive.add("_rels/.rels", xml: """
        <Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">
          <Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument" Target="word/document.xml"/>
        </Relationships>
        """)
        try archive.add("word/_rels/document.xml.rels", xml: """
        <Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">
          <Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/image" Target="media/map.png"/>
          <Relationship Id="rId2" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/image" Target="media/directions.png"/>
        </Relationships>
        """)
        try archive.add("word/document.xml", xml: """
        <w:document xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main"
          xmlns:wp="http://schemas.openxmlformats.org/drawingml/2006/wordprocessingDrawing"
          xmlns:a="http://schemas.openxmlformats.org/drawingml/2006/main"
          xmlns:pic="http://schemas.openxmlformats.org/drawingml/2006/picture"
          xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships">
          <w:body>
            \(page(index: 1, name: "Route map", pageBreak: false))
            \(page(index: 2, name: "Route directions", pageBreak: true))
            <w:sectPr>
              <w:pgSz w:w="12240" w:h="15840"/>
              <w:pgMar w:top="0" w:right="0" w:bottom="0" w:left="0" w:header="0" w:footer="0" w:gutter="0"/>
            </w:sectPr>
          </w:body>
        </w:document>
        """)
        try archive.add("word/media/map.png", data: mapGrid)
        try archive.add("word/media/directions.png", data: directionsGrid)
        try archive.finish().write(to: url, options: .atomic)
    }

    private static func page(index: Int, name: String, pageBreak: Bool) -> String {
        // A page-relative anchor lets the full-height image fit without consuming any line height.
        // DrawingML uses 914,400 EMUs per inch.
        let width = 7_772_400
        let height = 10_058_400
        return """
        <w:p>
          <w:pPr>\(pageBreak ? "<w:pageBreakBefore/>" : "")<w:spacing w:before="0" w:after="0" w:line="20" w:lineRule="exact"/></w:pPr>
          <w:r><w:drawing>
            <wp:anchor distT="0" distB="0" distL="0" distR="0" simplePos="0" relativeHeight="0" behindDoc="1" locked="0" layoutInCell="1" allowOverlap="1">
              <wp:simplePos x="0" y="0"/>
              <wp:positionH relativeFrom="page"><wp:posOffset>0</wp:posOffset></wp:positionH>
              <wp:positionV relativeFrom="page"><wp:posOffset>0</wp:posOffset></wp:positionV>
              <wp:extent cx="\(width)" cy="\(height)"/>
              <wp:wrapNone/>
              <wp:docPr id="\(index)" name="\(name)" descr="3 by 3 grid of the \(name.lowercased())"/>
              <a:graphic><a:graphicData uri="http://schemas.openxmlformats.org/drawingml/2006/picture">
                <pic:pic>
                  <pic:nvPicPr><pic:cNvPr id="\(index)" name="\(name)"/><pic:cNvPicPr/></pic:nvPicPr>
                  <pic:blipFill><a:blip r:embed="rId\(index)"/><a:stretch><a:fillRect/></a:stretch></pic:blipFill>
                  <pic:spPr>
                    <a:xfrm><a:off x="0" y="0"/><a:ext cx="\(width)" cy="\(height)"/></a:xfrm>
                    <a:prstGeom prst="rect"><a:avLst/></a:prstGeom>
                  </pic:spPr>
                </pic:pic>
              </a:graphicData></a:graphic>
            </wp:anchor>
          </w:drawing></w:r>
        </w:p>
        """
    }
}

private struct ZIPArchive {
    private var contents = Data()
    private var directory = Data()
    private var entryCount: UInt16 = 0

    mutating func add(_ path: String, xml: String) throws {
        try add(path, data: Data(("<?xml version=\"1.0\" encoding=\"UTF-8\" standalone=\"yes\"?>\n" + xml).utf8))
    }

    mutating func add(_ path: String, data: Data) throws {
        let name = Data(path.utf8)
        guard let nameLength = UInt16(exactly: name.count),
              let size = UInt32(exactly: data.count),
              let offset = UInt32(exactly: contents.count),
              entryCount < UInt16.max
        else { throw ExportError.documentTooLarge }

        let checksum = data.withUnsafeBytes { bytes in
            UInt32(truncatingIfNeeded: crc32(0, bytes.bindMemory(to: Bytef.self).baseAddress, size))
        }

        // PNGs already use compression. Store each entry directly and record its CRC.
        var entry = Data()
        entry.appendLE(UInt16(20)) // Required ZIP version.
        entry.appendLE(UInt16(0x0800)) // UTF-8 paths.
        entry.appendLE(UInt16(0)) // Stored compression method.
        entry.appendLE(UInt16(0)) // DOS time.
        entry.appendLE(UInt16(33)) // DOS date: Jan 1, 1980.
        entry.appendLE(checksum)
        entry.appendLE(size)
        entry.appendLE(size)
        entry.appendLE(nameLength)
        entry.appendLE(UInt16(0)) // Extra field length.

        contents.appendLE(UInt32(0x04034b50))
        contents.append(entry)
        contents.append(name)
        contents.append(data)

        directory.appendLE(UInt32(0x02014b50))
        directory.appendLE(UInt16(20)) // Writer version.
        directory.append(entry)
        directory.appendLE(UInt16(0)) // Comment length.
        directory.appendLE(UInt16(0)) // Disk number.
        directory.appendLE(UInt16(0)) // Internal attributes.
        directory.appendLE(UInt32(0)) // External attributes.
        directory.appendLE(offset)
        directory.append(name)
        entryCount += 1
    }

    mutating func finish() throws -> Data {
        guard let offset = UInt32(exactly: contents.count),
              let size = UInt32(exactly: directory.count)
        else { throw ExportError.documentTooLarge }

        contents.append(directory)
        contents.appendLE(UInt32(0x06054b50))
        contents.appendLE(UInt16(0)) // Current disk.
        contents.appendLE(UInt16(0)) // Directory's first disk.
        contents.appendLE(entryCount)
        contents.appendLE(entryCount)
        contents.appendLE(size)
        contents.appendLE(offset)
        contents.appendLE(UInt16(0)) // Archive comment length.
        return contents
    }
}

private extension Data {
    mutating func appendLE<T: FixedWidthInteger>(_ value: T) {
        Swift.withUnsafeBytes(of: value.littleEndian) { append(contentsOf: $0) }
    }
}
