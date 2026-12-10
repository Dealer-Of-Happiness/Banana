//
//  TestDocuments.swift
//  AIGoodbye
//
//  Documents for UI tests, made on the device. Debug builds only; the
//  person, places and dates are made up.
//

#if DEBUG
import UIKit

enum TestDocuments {

    /// A CV laid out like a table: each period in its own column on the
    /// right, as a word processor exports it. PDFKit's reading order puts
    /// those periods after all the entries of a section.
    static func tableCV() -> URL? {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("Lebenslauf Jonas von Halden.pdf")
        let page = CGRect(x: 0, y: 0, width: 595, height: 842)
        let renderer = UIGraphicsPDFRenderer(bounds: page)
        do {
            try renderer.writePDF(to: url) { context in
                context.beginPage()
                var y: CGFloat = 50
                func draw(_ text: String, _ x: CGFloat, size: CGFloat = 10, bold: Bool = false) {
                    let font = bold ? UIFont.boldSystemFont(ofSize: size) : UIFont.systemFont(ofSize: size)
                    (text as NSString).draw(at: CGPoint(x: x, y: y), withAttributes: [.font: font])
                }
                func row(_ entry: String, _ period: String?) {
                    draw(entry, 50)
                    if let period { draw(period, 460) }
                    y += 15
                }
                draw("Lebenslauf", 50, size: 18, bold: true); y += 30
                draw("Persönliche Daten", 50, size: 12, bold: true); y += 20
                for (label, value) in [("Name:", "Jonas von Halden"), ("Geburtsdatum:", "14.03.1981"), ("Geburtsort:", "Lindau")] {
                    draw(label, 50); draw(value, 200); y += 15
                }
                y += 10
                draw("Berufserfahrung", 50, size: 12, bold: true); y += 20
                row("Bäckerei Sonnenhof GmbH, Weil am Rhein", "02/01 - 05/04")
                row("Café am Markt, Ravensburg", "10/10 - 03/15")
                y += 10
                draw("Praktika", 50, size: 12, bold: true); y += 20
                row("Praktikum als Röstmeister, Harbour Beans, Halifax, Kanada", "01/99 - 07/99")
                y += 10
                draw("Schul- / Hochschulbildung", 50, size: 12, bold: true); y += 20
                row("Harbor Point Middle School, Portland, U.S.A.", "1993 - 1994")
                row("Paralleler Besuch der German Saturday School of Oregon,", nil)
                row("Beaverton. U.S.A", nil)
                y += 7
                row("Pine Ridge Middle School, Eugene, U.S.A", "1992 - 1993")
                row("Grundschule am Hafen, Lindau", "1988 - 1992")
            }
            return url
        } catch {
            return nil
        }
    }
}
#endif
