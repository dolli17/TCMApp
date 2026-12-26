import UIKit
import XCTest

/// Bildpunkte zum Nachmessen, 2 je Punkt.
struct Pixel {
    let breite: Int, hoehe: Int
    private var werte: [UInt8]

    init(_ bild: UIImage) throws {
        let cg = try XCTUnwrap(bild.cgImage)
        (breite, hoehe) = (cg.width, cg.height)
        werte = [UInt8](repeating: 0, count: breite * hoehe * 4)
        let kontext = try XCTUnwrap(CGContext(
            data: &werte, width: breite, height: hoehe, bitsPerComponent: 8, bytesPerRow: breite * 4,
            space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ))
        kontext.draw(cg, in: CGRect(x: 0, y: 0, width: breite, height: hoehe))
    }

    func rot(_ x: Int, _ y: Int) -> Double { Double(werte[(y * breite + x) * 4]) / 255 }
    func gruen(_ x: Int, _ y: Int) -> Double { Double(werte[(y * breite + x) * 4 + 1]) / 255 }
    func blau(_ x: Int, _ y: Int) -> Double { Double(werte[(y * breite + x) * 4 + 2]) / 255 }
}
