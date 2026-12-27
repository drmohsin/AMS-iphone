import UIKit

/// What stands at the top of every report; each may be empty.
struct ReportHeading {
    var logo: UIImage?
    var university = ""
    var course = ""
    var teacher = ""
    var section = ""
}

/// What all PDF reports share: the heading with the logo, figures, bar charts and short lists. Sizes are in points.
class PdfPainter {
    static let margin: CGFloat = 28
    static let brand = UIColor(red: 31 / 255, green: 78 / 255, blue: 121 / 255, alpha: 1)
    static let red = UIColor(red: 183 / 255, green: 28 / 255, blue: 28 / 255, alpha: 1)
    static let muted = UIColor(white: 97 / 255, alpha: 1)
    static let tint = UIColor(red: 243 / 255, green: 246 / 255, blue: 249 / 255, alpha: 1)
    static let grid = UIColor(red: 217 / 255, green: 221 / 255, blue: 226 / 255, alpha: 1)

    let heading: ReportHeading
    let width: CGFloat
    let height: CGFloat
    private var font = UIFont.systemFont(ofSize: 9)
    private var color = UIColor.black

    var margin: CGFloat { PdfPainter.margin }
    var right: CGFloat { width - PdfPainter.margin }

    init(_ heading: ReportHeading, width: CGFloat, height: CGFloat) {
        self.heading = heading
        self.width = width
        self.height = height
    }

    var pages: Int { 0 }

    func draw(page: Int) {}

    func data() -> Data {
        let area = CGRect(x: 0, y: 0, width: width, height: height)
        return UIGraphicsPDFRenderer(bounds: area).pdfData { pdf in
            for p in 0..<pages {
                pdf.beginPage()
                draw(page: p)
            }
        }
    }

    // MARK: Shared parts

    /// Takes the space down to 94 points.
    func drawHeading(_ title: String) {
        var x = margin
        if let logo = heading.logo, logo.size.width > 0, logo.size.height > 0 {
            let scale = min(54 / logo.size.width, 54 / logo.size.height)
            let w = logo.size.width * scale
            let h = logo.size.height * scale
            logo.draw(in: CGRect(x: x, y: margin + (54 - h) / 2, width: w, height: h))
            x += w + 12
        }
        var y = margin + 12
        if !heading.university.isEmpty {
            style(14, bold: true)
            left(heading.university, x, right, y)
            y += 16
        }
        style(12, bold: true, PdfPainter.brand)
        left(title, x, right, y)
        style(9)
        left("Course: " + heading.course, x, right, y + 14)
        if !heading.teacher.isEmpty { left("Course teacher: " + heading.teacher, x, right, y + 26) }
        fill(CGRect(x: margin, y: 88, width: right - margin, height: 2), PdfPainter.brand)
    }

    func drawFoot(page: Int, note: String, signature: Bool) {
        let y = height - margin
        if signature {
            style(9)
            left("Teacher's signature: ______________________________        Date: ____________________", margin, right, y - 20)
        }
        style(7.5, bold: false, PdfPainter.muted)
        left(note, margin, right - 70, y)
        rightAligned("Page \(page + 1) of \(pages)", right, y)
    }

    /// Boxes side by side, each with a figure and what it means.
    func drawTiles(top: CGFloat, _ tiles: [(figure: String, meaning: String)]) {
        let gap: CGFloat = 8
        let count = CGFloat(tiles.count)
        let w = (right - margin - gap * (count - 1)) / count
        for (i, tile) in tiles.enumerated() {
            let x = margin + CGFloat(i) * (w + gap)
            fill(CGPath(roundedRect: CGRect(x: x, y: top, width: w, height: 42), cornerWidth: 4, cornerHeight: 4,
                        transform: nil), PdfPainter.tint)
            style(17, bold: true)
            left(tile.figure, x + 6, x + w, top + 21)
            style(8, bold: false, PdfPainter.muted)
            left(tile.meaning, x + 6, x + w, top + 34)
        }
    }

    struct Bars {
        var title: String
        var labels: [String]
        /// nil leaves a gap: nothing was recorded there.
        var values: [Double?]
        /// The values of the horizontal lines, from 0 to the highest.
        var ticks: [Double]
        var unit = ""
        /// A dashed line.
        var limit: Double?
        /// Stands beside the title, where no bar can cover it.
        var note = ""
        /// A short dark line on each bar for the whole class.
        var compare: [Double?] = []
    }

    /// Upright bars from zero.
    func drawBars(_ box: CGRect, _ b: Bars) {
        style(9.5, bold: true)
        left(b.title, box.minX - 3, box.maxX, box.minY + 9)
        let start = box.minX + 24
        let top = box.minY + 28
        let bottom = box.maxY - 13
        let highest = b.ticks.last ?? 1
        func level(_ v: Double) -> CGFloat { bottom - (bottom - top) * CGFloat(v / highest) }

        style(7, bold: false, PdfPainter.muted)
        for t in b.ticks {
            let y = level(t)
            line(start, y, box.maxX, y)
            rightAligned(Analytics.number(t) + b.unit, start - 3, y + 2.5)
        }
        let slot = (box.maxX - start) / CGFloat(max(1, b.labels.count))
        let bar = min(22, slot - min(2, slot * 0.25))
        let widest = b.labels.map { measure($0) }.max() ?? 0
        let step = max(1, Int(((widest + 3) / slot).rounded(.up)))
        for i in b.labels.indices {
            let middle = start + slot * (CGFloat(i) + 0.5)
            style(7, bold: false, PdfPainter.muted)
            if i % step == 0 { centered(b.labels[i], middle, box.maxY - 4) }
            guard let value = b.values[i] else { continue }
            let y = level(value)
            if bottom - y > 0.5 {
                let round = min(3, min(bar / 2, bottom - y))
                let x1 = middle - bar / 2
                let x2 = middle + bar / 2
                let shape = CGMutablePath() // round at the top only
                shape.move(to: CGPoint(x: x1, y: bottom))
                shape.addLine(to: CGPoint(x: x1, y: y + round))
                shape.addQuadCurve(to: CGPoint(x: x1 + round, y: y), control: CGPoint(x: x1, y: y))
                shape.addLine(to: CGPoint(x: x2 - round, y: y))
                shape.addQuadCurve(to: CGPoint(x: x2, y: y + round), control: CGPoint(x: x2, y: y))
                shape.addLine(to: CGPoint(x: x2, y: bottom))
                shape.closeSubpath()
                fill(shape, PdfPainter.brand)
            }
            var over = y
            if b.compare.indices.contains(i), let other = b.compare[i] {
                let at = level(other)
                fill(CGRect(x: middle - slot * 0.45, y: at - 1.6, width: slot * 0.9, height: 3.2), .white)
                fill(CGRect(x: middle - slot * 0.45, y: at - 0.7, width: slot * 0.9, height: 1.4), .black)
                if at < y + 1 && at > y - 12 { over = at } // the figure is not across the dark line
            }
            if slot >= 19 {
                style(7, bold: true)
                centered(Analytics.number(value), middle, over - 3)
            }
        }
        if let limit = b.limit, limit > 0 {
            line(start, level(limit), box.maxX, level(limit), PdfPainter.red, thick: 0.9, dashes: [4, 3])
        }
        if !b.note.isEmpty {
            style(7.5, bold: false, PdfPainter.muted)
            rightAligned(b.note, box.maxX, box.minY + 9)
        }
    }

    /// Names with a figure behind each; what does not fit is counted in the last line.
    func drawList(_ box: CGRect, title: String, rows: [(name: String, figure: String)], empty: String, color: UIColor) {
        style(9.5, bold: true)
        left(title, box.minX - 3, box.maxX, box.minY + 9)
        let room = Int((box.height - 16) / 13)
        let shown = rows.count <= room ? rows.count : room - 1
        var y = box.minY + 26
        if rows.isEmpty {
            style(8.5, bold: false, PdfPainter.muted)
            left(empty, box.minX - 3, box.maxX, y)
        }
        for row in rows.prefix(shown) {
            style(8.5)
            left(row.name, box.minX - 3, box.maxX - 52, y)
            style(8.5, bold: true, color)
            rightAligned(row.figure, box.maxX, y)
            line(box.minX, y + 3.5, box.maxX, y + 3.5)
            y += 13
        }
        if shown < rows.count {
            style(8.5, bold: false, PdfPainter.muted)
            left("and \(rows.count - shown) more, see the next pages", box.minX - 3, box.maxX, y)
        }
    }

    // MARK: Text and lines; y is the line the letters stand on

    func style(_ size: CGFloat, bold: Bool = false, _ color: UIColor = .black) {
        font = bold ? .boldSystemFont(ofSize: size) : .systemFont(ofSize: size)
        self.color = color
    }

    private func measure(_ s: String) -> CGFloat { (s as NSString).size(withAttributes: [.font: font]).width }

    private func put(_ s: String, _ x: CGFloat, _ y: CGFloat) {
        (s as NSString).draw(at: CGPoint(x: x, y: y - font.ascender), withAttributes: [.font: font, .foregroundColor: color])
    }

    /// Text that is too long for its place ends with dots.
    func left(_ s: String, _ from: CGFloat, _ to: CGFloat, _ y: CGFloat) {
        let room = to - from - 4
        var shown = s
        if measure(shown) > room {
            var kept = s
            while !kept.isEmpty && measure(kept + "…") > room { kept.removeLast() }
            shown = kept.trimmed + "…"
        }
        put(shown, from + 3, y)
    }

    func centered(_ s: String, _ x: CGFloat, _ y: CGFloat) { put(s, x - measure(s) / 2, y) }

    func rightAligned(_ s: String, _ x: CGFloat, _ y: CGFloat) { put(s, x - measure(s), y) }

    /// Reads from bottom to top, in the middle of a column.
    func upright(_ s: String, _ x: CGFloat, _ y: CGFloat) {
        guard let c = UIGraphicsGetCurrentContext() else { return }
        c.saveGState()
        c.translateBy(x: x, y: y)
        c.rotate(by: -.pi / 2)
        put(s, 0, 3)
        c.restoreGState()
    }

    func fill(_ area: CGRect, _ color: UIColor) {
        color.setFill()
        UIRectFill(area)
    }

    private func fill(_ shape: CGPath, _ color: UIColor) {
        guard let c = UIGraphicsGetCurrentContext() else { return }
        c.setFillColor(color.cgColor)
        c.addPath(shape)
        c.fillPath()
    }

    func line(_ x1: CGFloat, _ y1: CGFloat, _ x2: CGFloat, _ y2: CGFloat, _ color: UIColor = PdfPainter.grid,
              thick: CGFloat = 0.5, dashes: [CGFloat] = []) {
        guard let c = UIGraphicsGetCurrentContext() else { return }
        c.saveGState()
        c.setStrokeColor(color.cgColor)
        c.setLineWidth(thick)
        c.setLineDash(phase: 0, lengths: dashes)
        c.move(to: CGPoint(x: x1, y: y1))
        c.addLine(to: CGPoint(x: x2, y: y2))
        c.strokePath()
        c.restoreGState()
    }
}
