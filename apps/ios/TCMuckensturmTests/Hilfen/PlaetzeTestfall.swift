import SwiftUI
import XCTest
@testable import TCMuckensturm

/// Der Tab Plaetze ueber die echte Oberflaeche, mit gestellter Uhr. Der Plan steht auf morgen, damit nichts vorbei ist.
class PlaetzeTestfall: BildschirmTestfall {
    lazy var uhr = stelleUhr()
    let a = Attrappe()
    let zustand = PlaetzeZustand()
    nonisolated static let morgen = Beispiel.tag(1)
    nonisolated static let platz5 = "490cb577-0a76-47a6-b9b9-e18d320b8fbe"
    nonisolated static let html = Attrappe.Antwort.json("<html><body>Bitte anmelden</body></html>")

    override func setUp() async throws {
        try await super.setUp()
        hoereMit()
        _ = uhr
    }

    /// Der rote Kreis, danach steht der Grund da und ist gelesen.
    func bisZumGrund() async {
        await uhr.ablauf(220)
        await uhr.vor(320)
        await uhr.vor(400)
        await buehne.atme(0.6)
    }

    func frei(_ knopf: String) -> Bool {
        buehne.knoten().last { $0.label == knopf }.map { !$0.merkmale.contains(.notEnabled) } ?? false
    }

    @nonobjc func erreicht(_ was: String, hoechstens: Double = 10, line: UInt = #line, _ bedingung: () -> Bool) async {
        let da = await buehne.warte(hoechstens: hoechstens, bis: bedingung)
        XCTAssertTrue(da, "\(was) fehlt in \(buehne.texte())", line: line)
    }

    func sieht(_ text: String, line: UInt = #line) async {
        await erreicht(text, line: line) { self.buehne.enthaelt(text) }
    }

    /// Der Plan von morgen, dazu `mehr` und ohne die Eintraege, deren Kennung auf `ohne` endet.
    nonisolated static func plan(ohne: String? = nil, _ mehr: [String: Any]...) -> Attrappe.Antwort {
        .json(Beispiel.veraendert("tagesplan") { zeilen in
            zeilen.filter { zeile in ohne.map { !(zeile["belegung_id"] as! String).hasSuffix($0) } ?? true } + mehr
        }.replacingOccurrences(of: Beispiel.tag(0), with: morgen))
    }

    /// Eine Buchung auf Platz 5 morgen um 10 Uhr, wie die Tests sie anlegen: Einzel mit einem Gast.
    nonisolated static func buchung(_ kennung: String = "ff", _ anders: [String: Any] = [:]) -> [String: Any] {
        let beginn = Zeit.berlinTime(day: morgen, minutes: 600)
        return [
            "belegung_id": "b0000000-0000-4000-8000-0000000000\(kennung)", "platz_id": platz5, "beginn": Zeit.iso(beginn),
            "ende": Zeit.iso(beginn + 3600), "sorte": "buchung", "art_schluessel": "einzel", "art_name": "Einzel",
            "bucher_id": "e2e00000-0000-4000-8000-000000000002", "bucher_name": "Noah Brandt", "ist_eigene": true, "bin_dabei": false,
            "spieler": [String](), "spieler_ids": [String](), "gaeste": ["Gast"], "sucht_mitspieler": false, "frei": 0,
        ].merging(anders) { $1 }
    }

    /// Das eigene Doppel auf Platz 5 mit einem Gast und zwei freien Plaetzen.
    nonisolated static func doppel(gaeste: Int = 1, dazu: [String] = [], _ anders: [String: Any] = [:]) -> Attrappe.Antwort {
        plan(buchung("ff", [
            "art_schluessel": "doppel", "art_name": "Doppel", "gaeste": Array(repeating: "Gast", count: gaeste),
            "spieler": dazu.map { _ in "Erika Sommer" }, "spieler_ids": dazu, "frei": 3 - gaeste - dazu.count,
        ].merging(anders) { $1 }))
    }

    func zeige(gross: Bool = false) {
        // Am Fenster: Ein Blatt uebernimmt die Schriftgroesse der Ansicht darunter nicht.
        buehne.fenster.traitOverrides.preferredContentSizeCategory = gross ? .accessibilityExtraExtraExtraLarge : .large
        buehne.zeige(PlaetzeBildschirm().environment(zustand).environment(a.sitzung()), schrift: gross ? .accessibility5 : nil)
    }

    /// Das Blatt eines Eintrags im Plan von morgen, gesucht nach dem, was VoiceOver vorliest.
    func karte(
        _ eintrag: String, platzrechte: Bool = false, knopf: String, gross: Bool = false, line: UInt = #line
    ) async {
        if platzrechte { a.setze("ich", json: Beispiel.text("ich-admin")!) }
        zustand.oeffne(.plan(Platzwunsch(tag: Self.morgen)))
        zeige(gross: gross)
        await sieht(eintrag, line: line)
        await buehne.atme(0.3)
        XCTAssertTrue(buehne.tippe(eintrag, genau: false), line: line)
        await erreicht("Karte", line: line) { self.buehne.knoten().contains { $0.label == "Schließen" } }
        await buehne.atme(0.6)
        await rolleZu(knopf, line: line)
    }

    /// Der laengste Scrollbereich in `v`.
    func rolle(_ v: UIView?) -> UIScrollView? {
        func alle(_ v: UIView) -> [UIScrollView] { ((v as? UIScrollView).map { [$0] } ?? []) + v.subviews.flatMap(alle) }
        return v.map(alle)?.max { $0.contentSize.height < $1.contentSize.height }
    }

    /// Wo `text` gerade steht, falls ganz auf dem Bildschirm.
    func lage(_ text: String) -> CGRect? {
        let lage = buehne.knoten().last { $0.label == text }?.objekt.accessibilityFrame
        return lage.flatMap { CGRect(origin: .zero, size: Buehne.groesse).contains($0) ? $0 : nil }
    }

    /// Rollt die Liste im Blatt von oben bis zu `text`: Sie legt nur an, was sichtbar ist.
    func rolleZu(_ text: String, line: UInt = #line) async {
        guard let liste = rolle(buehne.fenster.rootViewController?.presentedViewController?.view) else {
            return XCTFail("Kein Blatt offen", line: line)
        }
        var y = -liste.adjustedContentInset.top
        for _ in 0..<40 {
            liste.setContentOffset(CGPoint(x: 0, y: y), animated: false)
            await buehne.atme()
            let lage = buehne.knoten().last { $0.label.contains(text) }?.objekt.accessibilityFrame
            if let lage, lage.midY < liste.convert(liste.bounds, to: nil).maxY - 40 { return }
            y = min(y + 160, max(y, liste.contentSize.height - liste.bounds.height + liste.adjustedContentInset.bottom))
        }
        XCTFail("\(text) fehlt in \(buehne.texte())", line: line)
    }

    /// Tippt und wartet, bis die Anfrage draussen ist.
    func sende(_ knopf: String, _ rpc: String, dialog: String? = nil, line: UInt = #line) async {
        await erreicht("\(knopf) frei", line: line) { self.frei(knopf) }
        let bisher = a.aufrufe(rpc).count
        XCTAssertTrue(buehne.tippe(knopf), knopf, line: line)
        if let dialog {
            await erreicht("Rückfrage \(dialog)", line: line) { self.buehne.tippeImDialog(dialog) }
            // Ihr Knopf heisst meist wie der im Blatt.
            await erreicht("Rückfrage weg", line: line) {
                !(self.buehne.fenster.rootViewController?.presentedViewController?.presentedViewController is UIAlertController)
            }
        }
        await erreicht(rpc, line: line) { self.a.aufrufe(rpc).count > bisher }
    }
}
