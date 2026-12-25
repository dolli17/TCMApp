import SwiftUI
import UIKit
import XCTest
@testable import TCMuckensturm

/// Das gemeinsame Eingabefeld (`RahmenFeld`): Der Name gleitet beim Antippen nach oben, sonst bewegt sich nichts.
final class EingabefeldTests: BildschirmTestfall {
    @MainActor @Observable
    final class Stand {
        var text = ""
        @ObservationIgnored var hoehe: CGFloat = 0
    }

    private struct Probe: View {
        @Bindable var stand: Stand
        var geheim = false
        var gesperrt = false
        var zeilen: ClosedRange<Int>?
        var hinweis: String?
        var fehler: String?

        var body: some View {
            RahmenFeld(label: "Telefon", text: $stand.text, geheim: geheim, gesperrt: gesperrt, fehler: fehler, zeilen: zeilen, hinweis: hinweis)
                .background(GeometryReader { g in
                    Color.clear.onChange(of: g.size.height, initial: true) { _, neu in stand.hoehe = neu }
                })
                .padding()
        }
    }

    /// Leer, aktiv, ausgefuellt und wieder verlassen: der Kasten bleibt gleich hoch, auch bei grosser Schrift.
    func testKastenBleibtGleichHoch() async {
        let faelle: [(DynamicTypeSize, ClosedRange<Int>?)] = [(.large, nil), (.large, 1...4), (.accessibility3, nil), (.accessibility3, 1...4), (.accessibility5, nil)]
        for (schrift, zeilen) in faelle {
            let stand = Stand()
            buehne.zeige(Probe(stand: stand, zeilen: zeilen), schrift: schrift)
            await buehne.atme()
            let leer = stand.hoehe
            XCTAssertGreaterThanOrEqual(leer, 58, "\(schrift)")

            let aktiv = await buehne.tippeText("", feld: "Telefon")
            XCTAssertTrue(aktiv, "Feld laesst sich nicht antippen")
            await buehne.atme(0.3)
            XCTAssertEqual(stand.hoehe, leer, accuracy: 0.5, "aktiv, \(schrift), Zeilen \(String(describing: zeilen))")

            buehne.aktivesFeld?.insertText("0711 123")
            await buehne.warte { stand.text == "0711 123" }
            XCTAssertEqual(stand.text, "0711 123")
            await buehne.atme(0.3)
            XCTAssertEqual(stand.hoehe, leer, accuracy: 0.5, "ausgefuellt, \(schrift), Zeilen \(String(describing: zeilen))")

            buehne.fenster.endEditing(true)
            await buehne.atme(0.3)
            XCTAssertEqual(stand.hoehe, leer, accuracy: 0.5, "verlassen, \(schrift), Zeilen \(String(describing: zeilen))")
            buehne.raeumeAb()
        }
    }

    /// Das Auge tauscht das Feld aus. Der Cursor bleibt drin, und der naechste Buchstabe haengt sich an.
    func testAugeBehaeltDenCursor() async {
        let stand = Stand()
        buehne.zeige(Probe(stand: stand, geheim: true))
        await buehne.atme()
        let aktiv = await buehne.tippeText("geheim", feld: "Telefon")
        XCTAssertTrue(aktiv)
        await buehne.warte { stand.text == "geheim" }

        XCTAssertTrue(buehne.tippe("Passwort anzeigen"), "Auge: \(buehne.texte())")
        let sichtbar = await buehne.warte { (self.buehne.aktivesFeld as? UITextField)?.isSecureTextEntry == false }
        XCTAssertTrue(sichtbar, "Nach dem Auge ist kein sichtbares Feld aktiv")
        buehne.aktivesFeld?.insertText("1")
        let weiter = await buehne.warte { stand.text == "geheim1" }
        XCTAssertTrue(weiter, stand.text)

        // Zweimal kurz hintereinander: das Feld bleibt trotzdem aktiv.
        XCTAssertTrue(buehne.tippe("Passwort anzeigen"))
        await buehne.atme(0.05)
        XCTAssertTrue(buehne.tippe("Passwort anzeigen"))
        await buehne.atme(0.5)
        XCTAssertEqual((buehne.aktivesFeld as? UITextField)?.isSecureTextEntry, false, "Nach dem Doppeltipp ist kein sichtbares Feld aktiv")
    }

    /// Ein gesperrter Wert ist auch in der laengsten erlaubten Form (E-Mail, 254 Zeichen) bei groesster Schrift ganz zu sehen.
    func testGesperrterWertBrichtUm() async {
        let stand = Stand()
        stand.text = String(repeating: "lange.adresse.", count: 17) + "@example.com.org"
        XCTAssertEqual(stand.text.count, 254)
        buehne.zeige(ScrollView { Probe(stand: stand, gesperrt: true) }, schrift: .accessibility5)
        await buehne.atme(0.3)
        func suche(_ v: UIView) -> UITextView? { v as? UITextView ?? v.subviews.lazy.compactMap(suche).first }
        guard let feld = suche(buehne.fenster) else { return XCTFail("Kein mehrzeiliges Feld") }
        XCTAssertGreaterThan(feld.bounds.height, 20 * 50)
        XCTAssertLessThanOrEqual(feld.contentSize.height, feld.bounds.height + 1)
    }

    /// VoiceOver liest den Namen genau einmal, dazu Hinweis und Fehler - leer, ausgefuellt, gesperrt und mehrzeilig.
    func testNameNurEinmalImBaum() async {
        let faelle: [(text: String, gesperrt: Bool, zeilen: ClosedRange<Int>?)] = [
            ("", false, nil), ("0711 123", false, nil), ("0711 123", true, nil), ("", false, 1...3), ("0711 123", false, 1...3),
        ]
        for fall in faelle {
            let stand = Stand()
            stand.text = fall.text
            buehne.zeige(Probe(stand: stand, gesperrt: fall.gesperrt, zeilen: fall.zeilen, hinweis: "Festnetz", fehler: "Bitte prüfen."))
            let fehlt = await buehne.warteAuf(["Telefon", fall.text, "Festnetz", "Bitte prüfen."].filter { !$0.isEmpty })
            XCTAssertEqual(fehlt, [], "\(fall)")
            for text in ["Telefon", "Festnetz", "Bitte prüfen."] {
                XCTAssertEqual(buehne.knoten().filter { $0.label == text }.count, 1, "\(text), \(fall): \(buehne.texte())")
            }
            buehne.raeumeAb()
        }
    }
}
