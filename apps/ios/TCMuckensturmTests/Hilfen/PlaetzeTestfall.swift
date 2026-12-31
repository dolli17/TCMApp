import SwiftUI
import XCTest
@testable import TCMuckensturm

/// Der Tab Plaetze ueber die echte Oberflaeche, mit gestellter Uhr. Der Plan steht auf morgen, damit nichts vorbei ist.
class PlaetzeTestfall: BildschirmTestfall {
    override var tempo: Float { 100 }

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
        await buehne.ruhe(0.3)
        await buehne.ohneBewegung {
            XCTAssertTrue(buehne.tippe(eintrag, genau: false), line: line)
            await erreicht("Karte", line: line) { self.buehne.knoten().contains { $0.label == "Schließen" } }
        }
        await rolleZu(knopf, line: line)
    }

    /// Wo `text` gerade steht, falls ganz auf dem Bildschirm.
    func lage(_ text: String) -> CGRect? {
        let lage = buehne.knoten().last { $0.label == text }?.objekt.accessibilityFrame
        return lage.flatMap { CGRect(origin: .zero, size: Buehne.groesse).contains($0) ? $0 : nil }
    }

    /// Tippt und wartet, bis die Anfrage draussen ist.
    func sende(_ knopf: String, _ rpc: String, dialog: String? = nil, line: UInt = #line) async {
        await erreicht("\(knopf) frei", line: line) { self.frei(knopf) }
        let bisher = a.aufrufe(rpc).count
        XCTAssertTrue(buehne.tippe(knopf), knopf, line: line)
        if let dialog {
            await erreicht("Rückfrage \(dialog)", line: line) { self.buehne.tippeImDialog(dialog) }
            // Ihr Knopf heisst meist wie der im Blatt.
            await erreicht("Rückfrage weg", line: line) { !self.fragt }
        }
        await erreicht(rpc, line: line) { self.a.aufrufe(rpc).count > bisher }
    }

    var fragt: Bool {
        var c = buehne.fenster.rootViewController
        while let hier = c {
            if hier is UIAlertController { return true }
            c = hier.presentedViewController
        }
        return false
    }

    /// Wartet danach, bis die Rueckfrage ganz weg ist: Die naechste zeigte sonst noch deren Text.
    func imDialog(_ knopf: String, line: UInt = #line) async {
        await erreicht("Rückfrage \(knopf)", line: line) { self.buehne.tippeImDialog(knopf) }
        await erreicht("Rückfrage weg", line: line) { !self.fragt }
        await buehne.ruhe(0.5)
    }

    nonisolated static func offen(_ vielleicht: String) -> String {
        "Keine Antwort erhalten. \(vielleicht) Schließe das Blatt, lade neu und sieh zuerst nach."
    }

    /// Der Grund steht da und ist gelesen, der ✓ nimmt wieder etwas an.
    func gelesen(_ knopf: String, line: UInt = #line) async {
        var da = frei(knopf)
        for _ in 0..<60 {
            if da { break }
            await uhr.vor(100)
            await buehne.atme(0.05)
            da = frei(knopf)
        }
        XCTAssertTrue(da, "\(knopf): \(buehne.texte())", line: line)
    }

    var blattOffen: Bool { buehne.fenster.rootViewController?.presentedViewController != nil }

    func blattZu(line: UInt = #line) async {
        await erreicht("Blatt zu", line: line) { !self.blattOffen }
    }

    /// Die Antwort kommt erst, wenn der Test die Gruppe verlaesst.
    func warteschlange(_ rpc: String, _ antwort: Attrappe.Antwort = .leer) -> DispatchGroup {
        let gruppe = DispatchGroup()
        gruppe.enter()
        a.setze(rpc, .unterwegs(gruppe) { antwort })
        return gruppe
    }

    /// Zurueck auf die Karte, wie der Knopf „Zurueck“.
    func zurueck(animiert: Bool = false, line: UInt = #line, dabei: (() -> Void)? = nil) async {
        var offen = [buehne.fenster.rootViewController?.presentedViewController].compactMap { $0 }
        var leiste: UINavigationController?
        while leiste == nil, let c = offen.popLast() {
            leiste = c as? UINavigationController
            offen += c.children
        }
        buehne.fenster.layer.speed = 1
        defer { buehne.fenster.layer.speed = tempo }
        XCTAssertNotNil(leiste?.popViewController(animated: animiert), line: line)
        if let dabei {
            // Erst mit der Seite davor im Fenster weiss auch die Unterseite, dass sie geht.
            await erreicht("Seite davor", line: line) { leiste?.topViewController?.viewIfLoaded?.window != nil }
            XCTAssertNotNil(leiste?.transitionCoordinator, "Die Unterseite ist schon weg.", line: line)
            dabei()
        }
        await buehne.atme(0.8)
    }

    /// Der Grund steht fest unten und ganz im Bild. Danach ist die Buehne leer.
    func imBild(_ grund: String, _ name: String, line: UInt = #line) async {
        await steht(grund, name, line: line)
        buehne.raeumeAb()
    }

    /// Wie `imBild`, die Seite bleibt offen.
    func steht(_ grund: String, _ name: String, line: UInt = #line) async {
        await sieht(grund, line: line)
        await buehne.atme(0.5)
        haengeAn(buehne.bild(), name: "plaetze-\(name)")
        XCTAssertNotNil(lage(grund), "\(name): \(String(describing: buehne.knoten().last { $0.label == grund }?.objekt.accessibilityFrame))", line: line)
    }
}
