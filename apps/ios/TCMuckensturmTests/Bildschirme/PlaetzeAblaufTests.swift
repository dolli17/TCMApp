import SwiftUI
import XCTest
@testable import TCMuckensturm

/**
 * Buchen, Absagen und Mitspielen im Tab Plaetze: Der Knopf zeigt, was los ist, und ohne Antwort behauptet die App nichts
 * (docs/design/bewegung.md, Abschnitt 3 bis 5). Bedient ueber die echte Oberflaeche.
 */
final class PlaetzeAblaufTests: BildschirmTestfall {
    private lazy var uhr = stelleUhr()
    private let a = Attrappe()
    private let zustand = PlaetzeZustand()
    private nonisolated static let morgen = Beispiel.tag(1)
    private nonisolated static let platz5 = "490cb577-0a76-47a6-b9b9-e18d320b8fbe"
    private nonisolated static let kennung = "\"b0000000-0000-4000-8000-0000000000ff\""
    private nonisolated static let html = Attrappe.Antwort.json("<html><body>Bitte anmelden</body></html>")
    private static let belegt = "Dieser Platz ist zu der Zeit bereits belegt."

    override func setUp() async throws {
        try await super.setUp()
        hoereMit()
        _ = uhr
    }

    // MARK: - Hilfen

    /// Kreis und Haken ganz ablaufen lassen, dann schliesst das Blatt.
    private func bisZumWechsel() async {
        await uhr.ablauf(340)
        await uhr.ablauf(240)
        await buehne.atme(0.8)
    }

    /// Der rote Kreis, danach steht der Grund da und ist gelesen.
    private func bisZumGrund() async {
        await uhr.ablauf(220)
        await uhr.vor(320)
        await uhr.vor(400)
        await buehne.atme(0.6)
    }

    private func frei(_ knopf: String) -> Bool {
        buehne.knoten().last { $0.label == knopf }.map { !$0.merkmale.contains(.notEnabled) } ?? false
    }

    private func erreicht(_ was: String, hoechstens: Double = 10, line: UInt = #line, _ bedingung: () -> Bool) async {
        let da = await buehne.warte(hoechstens: hoechstens, bis: bedingung)
        XCTAssertTrue(da, "\(was) fehlt in \(buehne.texte())", line: line)
    }

    private func sieht(_ text: String, line: UInt = #line) async {
        await erreicht(text, line: line) { self.buehne.enthaelt(text) }
    }

    /// Der Plan von morgen, dazu `mehr` und ohne die Eintraege, deren Kennung auf `ohne` endet.
    private nonisolated static func plan(ohne: String? = nil, _ mehr: [String: Any]...) -> Attrappe.Antwort {
        .json(Beispiel.veraendert("tagesplan") { zeilen in
            zeilen.filter { zeile in ohne.map { !(zeile["belegung_id"] as! String).hasSuffix($0) } ?? true } + mehr
        }.replacingOccurrences(of: Beispiel.tag(0), with: morgen))
    }

    /// Eine Buchung auf Platz 5 morgen um 10 Uhr, wie die Tests sie anlegen: Einzel mit einem Gast.
    private nonisolated static func buchung(_ kennung: String = "ff", _ anders: [String: Any] = [:]) -> [String: Any] {
        let beginn = Zeit.berlinTime(day: morgen, minutes: 600)
        return [
            "belegung_id": "b0000000-0000-4000-8000-0000000000\(kennung)", "platz_id": platz5, "beginn": Zeit.iso(beginn),
            "ende": Zeit.iso(beginn + 3600), "sorte": "buchung", "art_schluessel": "einzel", "art_name": "Einzel",
            "bucher_id": "e2e00000-0000-4000-8000-000000000002", "bucher_name": "Noah Brandt", "ist_eigene": true, "bin_dabei": false,
            "spieler": [String](), "spieler_ids": [String](), "gaeste": ["Gast"], "sucht_mitspieler": false, "frei": 0,
        ].merging(anders) { $1 }
    }

    private func zeige(gross: Bool = false) {
        // Am Fenster: Ein Blatt uebernimmt die Schriftgroesse der Ansicht darunter nicht.
        buehne.fenster.traitOverrides.preferredContentSizeCategory = gross ? .accessibilityExtraExtraExtraLarge : .large
        buehne.zeige(PlaetzeBildschirm().environment(zustand).environment(a.sitzung()), schrift: gross ? .accessibility5 : nil)
    }

    /// Das Blatt "Platz 5, morgen 10 Uhr" mit einem Gast.
    private func buchungsblatt(gast: Bool = true, gross: Bool = false, line: UInt = #line) async {
        zustand.oeffne(.plan(Platzwunsch(tag: Self.morgen, platzId: Self.platz5, minute: 600)))
        zeige(gross: gross)
        await sieht("10:00 – 11:00", line: line)
        if gast { await mitGast(gross: gross, line: line) } else { await buehne.atme(0.6) }
    }

    private func mitGast(gross: Bool = false, line: UInt = #line) async {
        await buehne.atme(0.6)
        if gross { await rolleZu("Gast hinzufügen", line: line) }
        XCTAssertTrue(buehne.tippe("Gast hinzufügen", genau: false), line: line)
        // In grosser Schrift steht der Knopf nicht unten fest, sondern am Ende des Inhalts.
        if gross { await rolleZu("Platz 5 buchen", line: line) }
        await erreicht("Knopf frei", line: line) { self.frei("Platz 5 buchen") }
    }

    /// Das Blatt eines Eintrags im Plan von morgen, gesucht nach dem, was VoiceOver vorliest.
    private func karte(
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
    private func rolle(_ v: UIView?) -> UIScrollView? {
        func alle(_ v: UIView) -> [UIScrollView] { ((v as? UIScrollView).map { [$0] } ?? []) + v.subviews.flatMap(alle) }
        return v.map(alle)?.max { $0.contentSize.height < $1.contentSize.height }
    }

    /// Wo `text` gerade steht, falls ganz auf dem Bildschirm.
    private func lage(_ text: String) -> CGRect? {
        let lage = buehne.knoten().last { $0.label == text }?.objekt.accessibilityFrame
        return lage.flatMap { CGRect(origin: .zero, size: Buehne.groesse).contains($0) ? $0 : nil }
    }

    /// Rollt die Liste im Blatt von oben bis zu `text`: Sie legt nur an, was sichtbar ist.
    private func rolleZu(_ text: String, line: UInt = #line) async {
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
    private func sende(_ knopf: String, _ rpc: String, dialog: String? = nil, line: UInt = #line) async {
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

    // MARK: - Buchen

    private static let buchenOffen = "Keine Antwort erhalten. Der Platz ist vielleicht schon gebucht. Schließe das Blatt, lade neu und sieh zuerst nach."

    func testBuchenZeigtSofortDieBestaetigung() async {
        a.setze("buchung_anlegen", json: Self.kennung)
        await buchungsblatt()
        await sende("Platz 5 buchen", "buchung_anlegen")
        await sieht("Platz 5 ist gebucht")
        XCTAssertEqual(haptik, [.success])
        XCTAssertEqual(angesagt.count { $0.hasPrefix("Platz 5 ist gebucht") }, 1, "\(angesagt)")
        XCTAssertFalse(buehne.enthaelt("Platz gebucht."), "Die Bestätigung sagt es schon.")
    }

    /// Zwei Tipps im selben Augenblick, bevor das Blatt neu gezeichnet ist.
    func testDoppeltippBuchtEinmal() async {
        a.setze("buchung_anlegen", .spaeter(Self.kennung, nach: 0.3))
        await buchungsblatt()
        buehne.tippe("Platz 5 buchen")
        buehne.tippe("Platz 5 buchen")
        await sieht("Platz 5 ist gebucht")
        XCTAssertEqual(a.aufrufe("buchung_anlegen").count, 1)
    }

    /// Die Buchung kam an, nur die Antwort nicht.
    func testBuchenOhneAntwortSiehtImPlanNach() async {
        for (fall, antwort) in [("gekappt", Attrappe.Antwort.netzfehler(.networkConnectionLost)), ("HTML", Self.html)] {
            a.setze("tagesplan", Self.plan())
            a.setze("buchung_anlegen") { [a] _ in
                a.setze("tagesplan", Self.plan(Self.buchung()))
                return antwort
            }
            await buchungsblatt()
            await sende("Platz 5 buchen", "buchung_anlegen")
            await sieht("Platz 5 ist gebucht")
            XCTAssertFalse(buehne.enthaelt("Verbindung"), fall)
            buehne.raeumeAb()
        }
        XCTAssertEqual(a.aufrufe("buchung_anlegen").count, 2)
    }

    /// Steht sie nicht im Plan, bleibt es offen: weder „keine Verbindung“ noch gebucht. Als eigene zaehlt nur eine
    /// Buchung, die in allem stimmt.
    func testBuchenOhneAntwortBleibtOffen() async {
        let halb = Zeit.iso(Zeit.berlinTime(day: Self.morgen, minutes: 630))
        let faelle: [(String, Attrappe.Antwort)] = [("nichts", Self.plan())] + [
            ("fremd", ["ist_eigene": false]), ("anderer Platz", ["platz_id": "2bb410d8-ebdf-4fca-98b6-8f2c51f22250"]), ("Beginn", ["beginn": halb]),
            ("Ende", ["ende": halb]), ("Spielform", ["art_schluessel": "doppel"]), ("ohne Gast", ["gaeste": [String]()]),
            ("Mitspieler", ["spieler_ids": ["25c31169-2299-a28e-c06a-d4d6555fdcd6"]]), ("Suche", ["sucht_mitspieler": true]),
        ].map { ($0, Self.plan(Self.buchung("ff", $1))) }
        a.setze("tagesplan", Self.plan())
        a.setze("buchung_anlegen", .netzfehler(.timedOut))
        await buchungsblatt()
        for (fall, danach) in faelle {
            let geladen = a.aufrufe("tagesplan").count
            // Nur beim Nachsehen: Bliebe der Platz belegt, ginge der Knopf fuer den naechsten Fall nicht mehr.
            a.setze("tagesplan") { [a] _ in
                a.setze("tagesplan", Self.plan())
                return danach
            }
            await sende("Platz 5 buchen", "buchung_anlegen")
            await bisZumGrund()
            await sieht(Self.buchenOffen)
            XCTAssertFalse(buehne.enthaelt("ist gebucht"), fall)
            await erreicht("\(fall): Plan dahinter") { self.a.aufrufe("tagesplan").count >= geladen + 2 }
        }
        // Steht dort danach etwas, sagt der Grund am Knopf mehr: Vielleicht ist es die eigene Buchung.
        a.setze("tagesplan", faelle[1].1)
        await sende("Platz 5 buchen", "buchung_anlegen")
        await bisZumGrund()
        await erreicht("Knopf zu") { !self.frei("Platz 5 buchen") }
        await sieht(Self.buchenOffen)
        XCTAssertFalse(buehne.enthaelt(PlaetzeModell.nichtFrei))
        XCTAssertEqual(Set(haptik), [.error])
    }

    /// Der zweite Tipp trifft auf die eigene Buchung vom ersten. „Belegt“ hiesse: belegt von einem selbst.
    func testZweiterTippFindetDieErsteBuchung() async {
        a.setze("tagesplan", Self.plan())
        a.setze("buchung_anlegen") { [a] _ in
            a.setze("tagesplan", .netzfehler(.notConnectedToInternet))
            return .netzfehler(.networkConnectionLost)
        }
        await buchungsblatt()
        await sende("Platz 5 buchen", "buchung_anlegen")
        await bisZumGrund()
        await sieht(Self.buchenOffen)
        a.setze("tagesplan", Self.plan(Self.buchung()))
        a.setze("buchung_anlegen", .fehler("23P01", "conflicting key value", status: 409))
        await sende("Platz 5 buchen", "buchung_anlegen")
        await sieht("Platz 5 ist gebucht")
        XCTAssertFalse(buehne.enthaelt(Self.belegt))
    }

    /// Ohne verlorene Antwort davor bleibt ein Nein ein Nein, auch wenn inzwischen eine eigene Buchung dort steht.
    func testNeinBleibtEinNein() async {
        a.setze("tagesplan", Self.plan())
        a.setze("buchung_anlegen") { [a] _ in
            a.setze("tagesplan", Self.plan(Self.buchung()))
            return .fehler("23P01", "conflicting key value", status: 409)
        }
        await buchungsblatt()
        await sende("Platz 5 buchen", "buchung_anlegen")
        await bisZumGrund()
        await sieht(Self.belegt)
        XCTAssertFalse(buehne.enthaelt("ist gebucht"))
        XCTAssertEqual(haptik, [.error])
        XCTAssertEqual(angesagt, [Self.belegt])
    }

    /// Erst Mitspieler gesucht, dann alle Plaetze besetzt: Der Schalter ist weg, und die Suche geht nicht mit.
    func testSucheGehtNichtMitWennAllesBesetztIst() async {
        a.setze("buchung_anlegen", json: Self.kennung)
        await buchungsblatt(gast: false)
        await rolleZu("Mitspieler gesucht")
        XCTAssertTrue(buehne.tippe("Mitspieler gesucht", genau: false), "\(buehne.texte())")
        await sieht("Platz 5 buchen · 1 gesucht")
        await rolleZu("Gast hinzufügen")
        XCTAssertTrue(buehne.tippe("Gast hinzufügen", genau: false))
        await erreicht("Knopf ohne Suche") { self.frei("Platz 5 buchen") }
        await sende("Platz 5 buchen", "buchung_anlegen")
        XCTAssertEqual(a.letzte("buchung_anlegen")?["p_sucht"] as? Bool, false)
    }

    /// Weggewischt, solange die Antwort aussteht: gebucht ist trotzdem, das sagt die Leiste.
    func testGeschlossenVorDerAntwort() async {
        for klappt in [true, false] {
            let antwort = DispatchGroup()
            antwort.enter()
            a.setze("buchung_anlegen", klappt ? .sobald(antwort, Self.kennung) : .sobald(antwort, "<html>", status: 502))
            await buchungsblatt()
            await sende("Platz 5 buchen", "buchung_anlegen")
            buehne.tippe("Abbrechen")
            await erreicht("Blatt zu") { !self.buehne.enthaelt("Platz 5 buchen") }
            await buehne.atme(0.5)
            antwort.leave()
            await sieht(klappt ? "Platz gebucht." : "Keine Antwort erhalten. Der Platz ist vielleicht schon gebucht. Lade neu und sieh zuerst nach.")
            XCTAssertFalse(buehne.enthaelt("Platz 5 ist gebucht"))
            buehne.raeumeAb()
        }
        XCTAssertEqual(haptik, [.success, .error])
    }

    /// Wer nach dem Schliessen schon etwas anderes ausgewaehlt hat, behaelt es.
    func testNeueAuswahlBleibt() async {
        let x = Self.absagen[0]
        for (bucht, klappt) in [(true, true), (true, false), (false, true), (false, false)] {
            let fall = "bucht: \(bucht), klappt: \(klappt)"
            let antwort = DispatchGroup()
            antwort.enter()
            a.setze(bucht ? "buchung_anlegen" : x.rpc, klappt ? .sobald(antwort, bucht ? Self.kennung : "") : .sobald(antwort, "<html>", status: 502))
            if bucht {
                await buchungsblatt()
                await sende("Platz 5 buchen", "buchung_anlegen")
            } else {
                await karte(x.eintrag, knopf: x.knopf)
                await sende(x.knopf, x.rpc, dialog: x.dialog)
            }
            buehne.tippe(bucht ? "Abbrechen" : "Schließen")
            await erreicht("Blatt zu") { !self.buehne.enthaelt(bucht ? "Platz 5 buchen" : x.knopf) }
            await buehne.atme(0.5)
            XCTAssertTrue(buehne.tippe("Platz 6, frei von", genau: false), fall)
            await sieht("Platz 6 um ")
            antwort.leave()
            await sieht(!klappt ? "Keine Antwort erhalten." : bucht ? Platzdaten.gebucht : x.erfolg)
            await buehne.atme(0.5)
            XCTAssertTrue(buehne.enthaelt("Platz 6 um "), fall)
            buehne.raeumeAb()
        }
    }

    /// Die abgeschickte Zeit ist danach nicht mehr ausgewaehlt. Sonst hiesse es "nicht mehr frei", belegt von einem selbst.
    func testAbgeschickteAuswahlGehtWeg() async throws {
        for klappt in [true, false] {
            a.setze("tagesplan", Self.plan())
            zustand.oeffne(.plan(Platzwunsch(tag: Self.morgen)))
            zeige()
            await sieht("Platz 5, frei von ")
            await buehne.atme(0.3)
            let luecke = try XCTUnwrap(buehne.knoten().first { $0.label.hasPrefix("Platz 5, frei von ") }).label
            let start = String(luecke.dropFirst("Platz 5, frei von ".count).prefix(5))
            XCTAssertTrue(buehne.tippe(luecke))
            await sieht("Platz 5 um \(start) Uhr buchen")
            XCTAssertTrue(buehne.tippe("Platz 5 um \(start) Uhr buchen"))
            await sieht("Gast hinzufügen")
            await mitGast()
            let antwort = DispatchGroup()
            antwort.enter()
            a.setze("buchung_anlegen", klappt ? .sobald(antwort, Self.kennung) : .sobald(antwort, "<html>", status: 502))
            await sende("Platz 5 buchen", "buchung_anlegen")
            buehne.tippe("Abbrechen")
            await sieht("Platz 5 um \(start) Uhr buchen")
            let beginn = Zeit.berlinTime(day: Self.morgen, minutes: Zeit.timeToMinutes(start))
            // Ohne den Gast: Als die eigene Buchung zaehlt sie nicht.
            a.setze("tagesplan", Self.plan(Self.buchung("ff", ["beginn": Zeit.iso(beginn), "ende": Zeit.iso(beginn + 3600), "gaeste": [String]()])))
            antwort.leave()
            await sieht(klappt ? Platzdaten.gebucht : "Keine Antwort erhalten.")
            await erreicht("Auswahl weg") { !self.buehne.enthaelt("Platz 5 um ") }
            await buehne.atme(0.6)
            XCTAssertFalse(buehne.enthaelt(PlaetzeModell.nichtFrei))
            buehne.raeumeAb()
        }
    }

    /// Halb elf statt zehn auf demselben Platz: Ohne Antwort kann das noch frei sein, nach einem Erfolg nicht.
    func testUeberlappendeAuswahl() async {
        for klappt in [false, true] {
            let antwort = DispatchGroup()
            antwort.enter()
            a.setze("buchung_anlegen", klappt ? .sobald(antwort, Self.kennung) : .sobald(antwort, "<html>", status: 502))
            a.setze("tagesplan", Self.plan())
            await buchungsblatt()
            await sende("Platz 5 buchen", "buchung_anlegen")
            buehne.tippe("Abbrechen")
            await erreicht("Blatt zu") { !self.buehne.enthaelt("Platz 5 buchen") }
            await buehne.atme(0.5)
            XCTAssertTrue(buehne.tippe("Nur freie Zeiten"))
            await sieht("Platz 5 um 10:30 wählen")
            XCTAssertTrue(buehne.tippe("Platz 5 um 10:30 wählen"))
            await sieht("Platz 5 um 10:30 Uhr buchen")
            if klappt { a.setze("tagesplan", Self.plan(Self.buchung())) }
            antwort.leave()
            await sieht(klappt ? Platzdaten.gebucht : "Keine Antwort erhalten.")
            await buehne.atme(0.6)
            XCTAssertEqual(buehne.enthaelt("Platz 5 um 10:30 Uhr buchen"), !klappt, "klappt: \(klappt)")
            XCTAssertFalse(buehne.enthaelt(PlaetzeModell.nichtFrei))
            buehne.raeumeAb()
        }
    }

    // MARK: - Absagen

    private struct Absage {
        let eintrag: String, knopf: String, dialog: String, rpc: String, erfolg: String, offen: String
        var platzrechte = false
        /// Endung der Kennung im Plan.
        let kennung: String
    }

    private static let absagen = [
        Absage(
            eintrag: "Platz 1, 10:00", knopf: "Buchung stornieren", dialog: "Buchung stornieren", rpc: "buchung_stornieren",
            erfolg: "Buchung storniert.", offen: "Die Buchung ist vielleicht schon storniert.", kennung: "0001"
        ),
        Absage(
            eintrag: "Platz 4, 19:00", knopf: "Mich austragen", dialog: "Austragen und stornieren", rpc: "buchung_austragen",
            erfolg: "Du bist ausgetragen, die Buchung ist storniert.", offen: "Die Buchung ist vielleicht schon storniert.", kennung: "0004"
        ),
        Absage(
            eintrag: "Jugendtraining", knopf: "Fällt diese Woche aus", dialog: "Fällt diese Woche aus", rpc: "serientermin_absagen",
            erfolg: "Der Termin ist abgesagt.", offen: "Der Termin ist vielleicht schon abgesagt.", platzrechte: true, kennung: "0d40"
        ),
        Absage(
            eintrag: "Linien erneuern", knopf: "Sperrung aufheben", dialog: "Sperrung aufheben", rpc: "sperrung_aufheben",
            erfolg: "Die Sperrung ist aufgehoben.", offen: "Die Sperrung ist vielleicht schon aufgehoben.", platzrechte: true, kennung: "0003"
        ),
    ]

    func testAbsagenZeigtDenHakenDannSchliesstDasBlatt() async {
        for (i, x) in Self.absagen.enumerated() {
            a.setze(x.rpc, .leer)
            await karte(x.eintrag, platzrechte: x.platzrechte, knopf: x.knopf)
            let geladen = a.aufrufe("tagesplan").count
            await sende(x.knopf, x.rpc, dialog: x.dialog)
            await uhr.bis(340)
            await erreicht("\(x.rpc): lädt schon unter dem Haken") { self.a.aufrufe("tagesplan").count > geladen }
            XCTAssertTrue(buehne.enthaelt(x.knopf), "Das Blatt steht noch.")
            XCTAssertFalse(frei(x.knopf))
            await bisZumWechsel()
            await erreicht("\(x.rpc): Blatt zu") { !self.buehne.enthaelt(x.knopf) }
            XCTAssertFalse(buehne.enthaelt(x.erfolg), "Das hat schon der Haken gesagt.")
            XCTAssertEqual(angesagt.filter { $0 == x.erfolg }.count, 1, "\(angesagt)")
            XCTAssertEqual(haptik.count, i + 1)
            XCTAssertEqual(a.aufrufe(x.rpc).count, 1)
            buehne.raeumeAb()
        }
        XCTAssertEqual(haptik, [.success, .success, .success, .success])
    }

    /// Fehlt der Eintrag im neuen Plan, beweist das nichts. Der Knopf behaelt seinen Namen.
    func testAbsagenOhneAntwortBleibtOffen() async {
        for (i, x) in Self.absagen.enumerated() {
            a.setze("tagesplan", Self.plan())
            a.setze(x.rpc) { [a] _ in
                a.setze("tagesplan", Self.plan(ohne: x.kennung))
                return i.isMultiple(of: 2) ? Self.html : .netzfehler(.timedOut)
            }
            await karte(x.eintrag, platzrechte: x.platzrechte, knopf: x.knopf)
            let geladen = a.aufrufe("tagesplan").count
            await sende(x.knopf, x.rpc, dialog: x.dialog)
            await bisZumGrund()
            await sieht("Keine Antwort erhalten. \(x.offen) Schließe das Blatt, lade neu und sieh zuerst nach.")
            XCTAssertTrue(frei(x.knopf), "\(x.rpc): \(buehne.texte())")
            XCTAssertFalse(buehne.enthaelt("Erneut versuchen"))
            XCTAssertFalse(buehne.enthaelt(x.erfolg))
            await erreicht("Plan dahinter") { self.a.aufrufe("tagesplan").count > geladen }
            buehne.raeumeAb()
        }
        XCTAssertEqual(Set(haptik), [.error])
    }

    func testAbsagenMitNein() async {
        for x in Self.absagen {
            a.setze(x.rpc, .fehler("P0001", "Das geht nicht mehr."))
            await karte(x.eintrag, platzrechte: x.platzrechte, knopf: x.knopf)
            await sende(x.knopf, x.rpc, dialog: x.dialog)
            await bisZumGrund()
            await sieht("Das geht nicht mehr.")
            XCTAssertTrue(frei(x.knopf))
            buehne.raeumeAb()
        }
        XCTAssertEqual(angesagt, Array(repeating: "Das geht nicht mehr.", count: 4))
    }

    /// Waehrend des Hakens darf man sofort gehen. Dann sagt es die Leiste, wenn der Haken nicht mehr kam.
    func testSchliessenWaehrendDesHakens() async {
        let x = Self.absagen[0]
        await karte(x.eintrag, knopf: x.knopf)
        await sende(x.knopf, x.rpc, dialog: x.dialog)
        await uhr.bis(340)
        XCTAssertTrue(buehne.tippe("Schließen"))
        await erreicht("Blatt zu") { !self.buehne.enthaelt(x.knopf) }
        await sieht(x.erfolg)
        XCTAssertEqual(haptik, [.success])
    }

    /// Knopf und Grund liegen nach einer fehlenden Antwort im Bild, auch in der groessten Schrift.
    func testGrundUndKnopfImBild() async throws {
        let x = Self.absagen[0]
        a.setze("buchung_anlegen", .netzfehler(.timedOut))
        a.setze(x.rpc, .netzfehler(.timedOut))
        a.setze("buchung_mitspielen", .netzfehler(.timedOut))
        for gross in [false, true] {
            let knopf = await liste(gross: gross)
            await sende(knopf, "buchung_mitspielen")
            try await imBild(knopf, "\(Self.mitspielenOffen) Lade neu und sieh zuerst nach.", gross ? "liste-gross" : "liste", ganz: !gross)
            await buchungsblatt(gross: gross)
            await sende("Platz 5 buchen", "buchung_anlegen")
            try await imBild("Platz 5 buchen", Self.buchenOffen, gross ? "buchen-gross" : "buchen", ganz: !gross)
            await karte(x.eintrag, knopf: x.knopf, gross: gross)
            await sende(x.knopf, x.rpc, dialog: x.dialog)
            try await imBild(x.knopf, "Keine Antwort erhalten. \(x.offen) Schließe das Blatt, lade neu und sieh zuerst nach.", gross ? "absagen-gross" : "absagen", ganz: !gross)
        }
    }

    /// Der erste Grund ist schon aus dem Bild gerollt. Der am naechsten Spiel kommt trotzdem ins Bild.
    func testGrundAmNaechstenSpielImBild() async throws {
        a.setze("buchung_mitspielen", .netzfehler(.timedOut))
        let erster = await liste(Self.achtSpiele)
        await sende(erster, "buchung_mitspielen")
        await bisZumGrund()
        let zweiter = buehne.knoten().filter { $0.label.hasPrefix("Mitspielen: ") }[4]
        let seite = try XCTUnwrap(rolle(buehne.fenster))
        seite.contentOffset.y += zweiter.objekt.accessibilityFrame.maxY - Buehne.groesse.height * 0.93
        await buehne.atme(0.3)
        await sende(zweiter.label, "buchung_mitspielen")
        try await imBild(zweiter.label, "\(Self.mitspielenOffen) Lade neu und sieh zuerst nach.", "liste-naechstes", ganz: true)
    }

    /// Wer waehrend der Anfrage wegrollt, liest den Grund in der Leiste.
    func testGrundInDerLeisteWennWeggerollt() async throws {
        let antwort = DispatchGroup()
        antwort.enter()
        a.setze("buchung_mitspielen", .unterwegs(antwort) { .fehler("P0001", "Es ist kein Platz mehr frei.") })
        let knopf = await liste(Self.achtSpiele)
        await sende(knopf, "buchung_mitspielen")
        let seite = try XCTUnwrap(rolle(buehne.fenster))
        seite.contentOffset.y = seite.contentSize.height - seite.bounds.height
        await buehne.atme(0.3)
        antwort.leave()
        await erreicht("Leiste im Bild") { self.lage("Es ist kein Platz mehr frei.") != nil }
        await erreicht("Knopf wieder frei") { self.frei(knopf) }
    }

    /// Wer nach dem Bestaetigen wieder nach oben rollt, liest den Grund fest unten. Die Seite bleibt, wo sie ist.
    func testGrundStehtUntenWennWeggerollt() async throws {
        let x = Self.absagen[0]
        for (gross, bucht) in [(false, false), (true, false), (true, true)] {
            let fall = "gross: \(gross), bucht: \(bucht)"
            let (knopf, rpc) = bucht ? ("Platz 5 buchen", "buchung_anlegen") : (x.knopf, x.rpc)
            let grund = bucht ? Self.buchenOffen : "Keine Antwort erhalten. \(x.offen) Schließe das Blatt, lade neu und sieh zuerst nach."
            let antwort = DispatchGroup()
            antwort.enter()
            a.setze(rpc, .sobald(antwort, "<html>", status: 502))
            if bucht { await buchungsblatt(gross: gross) } else { await karte(x.eintrag, platzrechte: !gross, knopf: x.knopf, gross: gross) }
            await sende(knopf, rpc, dialog: bucht ? nil : x.dialog)
            let seite = try XCTUnwrap(rolle(buehne.fenster.rootViewController?.presentedViewController?.view))
            let oben = -seite.adjustedContentInset.top
            seite.setContentOffset(CGPoint(x: 0, y: oben), animated: false)
            await buehne.atme(0.3)
            XCTAssertNil(lage(knopf), "\(fall): Der Knopf muss aus dem Bild sein.")
            let (gespuert, gehoert) = (haptik.count, angesagt.count)
            antwort.leave()
            await erreicht("rot") { self.haptik.count > gespuert }
            await bisZumGrund()
            haengeAn(buehne.bild(), name: "plaetze-weggerollt-\(bucht ? "buchen" : "absagen")\(gross ? "-gross" : "")")
            await erreicht("\(fall): Grund im Bild") { self.lage(grund) != nil }
            XCTAssertEqual(seite.contentOffset.y, oben, accuracy: 1, fall)
            XCTAssertEqual(haptik.count, gespuert + 1, fall)
            XCTAssertEqual(angesagt.dropFirst(gehoert).filter { $0 == grund }.count, 1, fall)
            // Zurueck am Knopf steht er nicht noch einmal. Erst der naechste Versuch bringt ihn dorthin.
            await rolleZu(knopf)
            XCTAssertEqual(buehne.knoten().filter { $0.label == grund }.count, 1, fall)
            a.setze(rpc, .fehler("P0001", "Das geht nicht mehr."))
            await sende(knopf, rpc, dialog: bucht ? nil : x.dialog)
            await bisZumGrund()
            await sieht("Das geht nicht mehr.")
            XCTAssertFalse(buehne.enthaelt(grund), fall)
            buehne.raeumeAb()
        }
    }

    /// Weggerollt sieht auch den Haken niemand. Dann sagt es die Leiste, wenn das Blatt zu ist.
    func testHakenAusserSichtSagtDieLeiste() async throws {
        let (x, antwort) = (Self.absagen[0], DispatchGroup())
        antwort.enter()
        a.setze(x.rpc, .sobald(antwort, "", status: 204))
        await karte(x.eintrag, platzrechte: true, knopf: x.knopf)
        await sende(x.knopf, x.rpc, dialog: x.dialog)
        let seite = try XCTUnwrap(rolle(buehne.fenster.rootViewController?.presentedViewController?.view))
        seite.setContentOffset(CGPoint(x: 0, y: -seite.adjustedContentInset.top), animated: false)
        await buehne.atme(0.3)
        XCTAssertNil(lage(x.knopf))
        antwort.leave()
        await bisZumWechsel()
        await sieht(x.erfolg)
        XCTAssertEqual(haptik, [.success])
    }

    /// In der groessten Schrift passt der Grund nicht ganz ins Bild, dann stehen Knopf und Anfang des Grundes oben.
    private func imBild(_ knopf: String, _ grund: String, _ name: String, ganz: Bool, line: UInt = #line) async throws {
        await bisZumGrund()
        await sieht(grund, line: line)
        await buehne.atme(0.5)
        haengeAn(buehne.bild(), name: "plaetze-\(name)")
        for text in [knopf, grund] {
            let lage = try XCTUnwrap(buehne.knoten().last { $0.label == text }, text, line: line).objekt.accessibilityFrame
            XCTAssertGreaterThanOrEqual(lage.minY, buehne.fenster.safeAreaInsets.top, "\(name): \(text)", line: line)
            XCTAssertLessThan(ganz ? lage.maxY : lage.minY, Buehne.groesse.height * 0.95, "\(name): \(text)", line: line)
        }
        buehne.raeumeAb()
    }

    /// „Mitspieler speichern“ laeuft wie bisher: Der Grund steht fest unten, auch in der groessten Schrift.
    func testFehlerBeimSpeichernStehtUnten() async throws {
        a.setze("buchung_mitspieler_setzen", .fehler("P0001", "Das geht nicht mehr."))
        await karte("Platz 1, 10:00", knopf: "Einzel", gross: true)
        XCTAssertTrue(buehne.tippe("Bearbeiten"))
        await rolleZu("Christian Bauer entfernen")
        XCTAssertTrue(buehne.tippe("Christian Bauer entfernen"))
        XCTAssertTrue(buehne.tippe("Fertig"))
        await sieht("Das geht nicht mehr.")
        await buehne.atme(0.5)
        let lage = try XCTUnwrap(buehne.knoten().last { $0.label == "Das geht nicht mehr." }).objekt.accessibilityFrame
        XCTAssertLessThanOrEqual(lage.maxY, Buehne.groesse.height)
        haengeAn(buehne.bild(), name: "plaetze-speichern-gross")
    }

    // MARK: - Mitspielen im Blatt

    private static let julia = "Doppel sucht noch 2 Mitspieler"
    private static let mitspielenOffen = "Keine Antwort erhalten. Du bist vielleicht schon eingetragen."

    private nonisolated static func dabei() -> Attrappe.Antwort {
        .json(Beispiel.veraendert("tagesplan") { zeilen in
            zeilen.map { ($0["belegung_id"] as! String).hasSuffix("0002") ? $0.merging(["bin_dabei": true]) { $1 } : $0 }
        }.replacingOccurrences(of: Beispiel.tag(0), with: morgen))
    }

    func testMitspielenImBlatt() async {
        await karte(Self.julia, knopf: "Mitspielen")
        await sende("Mitspielen", "buchung_mitspielen")
        await bisZumWechsel()
        await erreicht("Blatt zu") { !self.buehne.enthaelt("Mitspielen") }
        XCTAssertEqual(angesagt.filter { $0 == "Du bist eingetragen. Viel Spaß!" }.count, 1)
        XCTAssertEqual(haptik, [.success])
    }

    /// Steht man im Plan, gilt es. Steht man nicht darin, bleibt es offen.
    func testMitspielenImBlattOhneAntwort() async {
        a.setze("buchung_mitspielen", .netzfehler(.networkConnectionLost))
        await karte(Self.julia, knopf: "Mitspielen")
        await sende("Mitspielen", "buchung_mitspielen")
        await bisZumGrund()
        await sieht("\(Self.mitspielenOffen) Schließe das Blatt, lade neu und sieh zuerst nach.")
        a.setze("tagesplan", Self.dabei())
        a.setze("buchung_mitspielen", .fehler("P0001", "Du spielst schon mit."))
        await sende("Mitspielen", "buchung_mitspielen")
        await bisZumWechsel()
        await erreicht("Blatt zu") { !self.buehne.enthaelt("Mitspielen") }
        XCTAssertFalse(buehne.enthaelt("Du spielst schon mit."))
    }

    // MARK: - Mitspielen in der Liste

    private nonisolated static func offene(dabei: Bool) -> Attrappe.Antwort {
        .json(Beispiel.veraendert("offene_spiele") { zeilen in
            zeilen.map { ($0["belegung_id"] as! String).hasSuffix("0021") ? $0.merging(["bin_dabei": dabei]) { $1 } : $0 }
        })
    }

    /// Von morgen elf Uhr an, laenger als der Bildschirm.
    private nonisolated static let achtSpiele = Attrappe.Antwort.json(Beispiel.veraendert("offene_spiele") { zeilen in
        (1...8).map { i in
            let beginn = Zeit.berlinTime(day: morgen, minutes: 600 + 60 * i)
            return zeilen[0].merging([
                "belegung_id": "b0000000-0000-4000-8000-00000000003\(i)", "beginn": Zeit.iso(beginn), "ende": Zeit.iso(beginn + 3600),
            ]) { $1 }
        }
    })

    /// „Du bist dabei“ steht am Spiel von Julia Stein, nicht irgendwo.
    private func marke() -> Bool {
        guard let kopf = buehne.knoten().last(where: { $0.label == "Julia Stein sucht 2 Mitspieler" })?.objekt.accessibilityFrame else { return false }
        return buehne.knoten().contains { $0.label == "Du bist dabei" && abs($0.objekt.accessibilityFrame.midY - kopf.midY) < 20 }
    }

    private nonisolated static let meineMitJulia = Beispiel.veraendert("meine_buchungen") { zeilen in
        zeilen + [zeilen[1].merging(["belegung_id": "b0000000-0000-4000-8000-000000000021"]) { $1 }]
    }

    private func liste(_ spiele: Attrappe.Antwort = offene(dabei: false), gross: Bool = false, line: UInt = #line) async -> String {
        a.setze("offene_spiele", spiele)
        zustand.oeffne(.spiele(offeneZuerst: false))
        zeige(gross: gross)
        await erreicht("Mitspielen", line: line) { self.buehne.knoten().contains { $0.label.hasPrefix("Mitspielen: ") } }
        await buehne.atme(0.3)
        return buehne.knoten().first { $0.label.hasPrefix("Mitspielen: ") }?.label ?? ""
    }

    /// Das Spiel steht danach auch in „Deine Termine“. Ohne Antwort kommt diese Zeile dazu, waehrend der Balken noch laeuft.
    func testMitspielenInDerListe() async {
        for (i, kommtAn) in [true, false].enumerated() {
            let antwort = DispatchGroup()
            antwort.enter()
            a.setze("meine_buchungen", json: Beispiel.text("meine_buchungen")!)
            a.setze("buchung_mitspielen", kommtAn ? .sobald(antwort, "", status: 204) : .sobald(antwort, "<html>", status: 502))
            let knopf = await liste()
            await sende(knopf, "buchung_mitspielen")
            await uhr.ablauf(300)
            await buehne.atme(0.3)
            a.setze("offene_spiele", Self.offene(dabei: true))
            a.setze("meine_buchungen", json: Self.meineMitJulia)
            antwort.leave()
            // Ohne erzwungenes Layout: Nur dann zeichnet SwiftUI die neue Zeile neben dem Hauptfaden, wie auf dem Geraet.
            try? await Task.sleep(for: .seconds(1))
            await sieht("Du bist eingetragen. Viel Spaß!")
            await erreicht("Marke statt Knopf") { self.marke() && !self.buehne.enthaelt("Mitspielen: ") }
            XCTAssertEqual(a.aufrufe("buchung_mitspielen").count, i + 1)
            buehne.raeumeAb()
        }
    }

    /// Ohne Antwort entscheiden die neu geladenen Listen, und jede zaehlt fuer sich. Laden sie nicht, bleiben die alten stehen.
    func testMitspielenInDerListeOhneAntwort() async {
        let nichts = Attrappe.Antwort.netzfehler(.timedOut)
        for (antwort, offene, eigene, dabei) in [
            (.netzfehler(.networkConnectionLost), Self.offene(dabei: true), nichts, true), (Self.html, nichts, .json(Self.meineMitJulia), true),
            (.netzfehler(.networkConnectionLost), Self.offene(dabei: false), nichts, false), (Self.html, nichts, nichts, false),
        ] as [(Attrappe.Antwort, Attrappe.Antwort, Attrappe.Antwort, Bool)] {
            a.setze("meine_buchungen", json: Beispiel.text("meine_buchungen")!)
            a.setze("buchung_mitspielen") { [a] _ in
                a.setze("offene_spiele", offene)
                a.setze("meine_buchungen", eigene)
                return antwort
            }
            let knopf = await liste()
            await sende(knopf, "buchung_mitspielen")
            if dabei {
                await sieht("Du bist eingetragen. Viel Spaß!")
                await erreicht("Marke") { self.marke() }
            } else {
                await bisZumGrund()
                await sieht("\(Self.mitspielenOffen) Lade neu und sieh zuerst nach.")
                await erreicht("Knopf wieder frei") { self.frei(knopf) }
            }
            buehne.raeumeAb()
        }
    }

    /// Waehrend der Anfrage stand man schon in der Liste, danach nicht mehr. Der alte Stand ist kein Beleg.
    func testAlterStandBelegtKeinenBeitritt() async {
        let nichts = Attrappe.Antwort.netzfehler(.timedOut)
        for (fall, offene, eigene) in [
            ("nur offene", Self.offene(dabei: false), nichts), ("nur eigene", nichts, .json(Beispiel.text("meine_buchungen")!)), ("nichts", nichts, nichts),
        ] as [(String, Attrappe.Antwort, Attrappe.Antwort)] {
            let antwort = DispatchGroup()
            antwort.enter()
            a.setze("buchung_mitspielen", .sobald(antwort, "<html>", status: 502))
            // Damit „Noch einmal“ dasteht.
            a.setze("meine_buchungen", nichts)
            let knopf = await liste()
            await sende(knopf, "buchung_mitspielen")
            a.setze("offene_spiele", Self.offene(dabei: true))
            a.setze("meine_buchungen", json: Self.meineMitJulia)
            XCTAssertTrue(buehne.tippe("Noch einmal"), fall)
            await erreicht("\(fall): erst dabei") { self.marke() }
            a.setze("offene_spiele", offene)
            a.setze("meine_buchungen", eigene)
            let gespuert = haptik.count
            antwort.leave()
            await erreicht("\(fall): rot") { self.haptik.count > gespuert }
            await bisZumGrund()
            await sieht("\(Self.mitspielenOffen) Lade neu und sieh zuerst nach.")
            await erreicht("\(fall): Knopf wieder frei") { self.frei(knopf) }
            XCTAssertFalse(marke(), fall)
            XCTAssertFalse(buehne.enthaelt("Du bist eingetragen."), fall)
            buehne.raeumeAb()
        }
        XCTAssertEqual(haptik, [.error, .error, .error])
    }

    /// Beitritt zu Spiel 1 geht hinaus, dann die Glocke und zurueck: Der Knopf ist wieder frei. Die Antwort fehlt, und
    /// waehrend das Nachsehen an „Deine Termine“ haengt, ist Spiel 2 dran, auch ohne Antwort.
    private func zweiBeitritte(erst alt: DispatchGroup, dann eigene: Attrappe.Antwort, line: UInt = #line) async -> String {
        let nichts = Attrappe.Antwort.netzfehler(.timedOut)
        let antwort = DispatchGroup()
        antwort.enter()
        a.setze("buchung_mitspielen", .sobald(antwort, "<html>", status: 502))
        // Damit „Noch einmal“ dasteht.
        a.setze("meine_buchungen", nichts)
        _ = await liste(Self.achtSpiele)
        await sende("Mitspielen: Doppel Morgen 11:00", "buchung_mitspielen", line: line)
        XCTAssertTrue(buehne.tippe("Benachrichtigungen, 2 ungelesen"), line: line)
        await erreicht("Glocke", line: line) { self.buehne.enthaelt("Zurück") && !self.buehne.enthaelt("Mitspielen: ") }
        await buehne.atme(0.6)
        XCTAssertTrue(buehne.tippe("Zurück"), line: line)
        await sieht("Noch einmal", line: line)
        await buehne.atme(0.6)
        // Inzwischen steht Spiel 1 in den eigenen Terminen.
        a.setze("meine_buchungen", json: Beispiel.veraendert("meine_buchungen") { zeilen in
            zeilen + [zeilen[1].merging(["belegung_id": "b0000000-0000-4000-8000-000000000031"]) { $1 }]
        })
        XCTAssertTrue(buehne.tippe("Noch einmal"), line: line)
        await erreicht("neu geladen", line: line) { !self.buehne.enthaelt("Mitspielen: Doppel Morgen 11:00") }
        let geladen = a.aufrufe("meine_buchungen").count
        a.setze("meine_buchungen", .unterwegs(alt) { nichts })
        antwort.leave()
        await erreicht("sieht nach", line: line) { self.a.aufrufe("meine_buchungen").count > geladen }
        a.setze("buchung_mitspielen", nichts)
        a.setze("meine_buchungen", eigene)
        await sende("Mitspielen: Doppel Morgen 12:00", "buchung_mitspielen", line: line)
        await erreicht("sieht wieder nach", line: line) { self.a.aufrufe("meine_buchungen").count > geladen + 1 }
        await buehne.atme(0.3)
        return "Mitspielen: Doppel Morgen 12:00"
    }

    func testAlterBeitrittGibtDenNaechstenNichtFrei() async {
        let (alt, neu) = (DispatchGroup(), DispatchGroup())
        alt.enter()
        neu.enter()
        let knopf = await zweiBeitritte(erst: alt, dann: .unterwegs(neu) { .netzfehler(.timedOut) })
        XCTAssertFalse(frei(knopf))
        alt.leave()
        await sieht("Keine Antwort erhalten.")
        XCTAssertFalse(frei(knopf))
        buehne.tippe(knopf)
        await buehne.atme(0.3)
        XCTAssertEqual(a.aufrufe("buchung_mitspielen").count, 2)
        neu.leave()
    }

    func testAlterBeitrittGiltNichtDurchAlteTermine() async {
        let alt = DispatchGroup()
        alt.enter()
        let knopf = await zweiBeitritte(erst: alt, dann: .netzfehler(.timedOut))
        await bisZumGrund()
        await erreicht("Spiel 2 wieder frei") { self.frei(knopf) }
        alt.leave()
        // Einmal am Knopf von Spiel 2, einmal in der Leiste fuer Spiel 1.
        let offen = "\(Self.mitspielenOffen) Lade neu und sieh zuerst nach."
        await erreicht("Meldung zu Spiel 1") {
            self.buehne.knoten().filter { $0.label == offen }.count == 2 || self.buehne.enthaelt("Du bist eingetragen.")
        }
        XCTAssertFalse(buehne.enthaelt("Du bist eingetragen."))
    }

    /// Waehrend des Nachsehens laedt jemand neu, und das ist zuerst da. Dann zaehlt, was in der Liste steht.
    func testUeberholtesNachsehenBelegtNichts() async {
        let nichts = Attrappe.Antwort.netzfehler(.timedOut)
        for dabei in [false, true] {
            let alt = DispatchGroup()
            alt.enter()
            // Damit „Noch einmal“ dasteht.
            a.setze("meine_buchungen", nichts)
            let knopf = await liste()
            let gefragt = a.aufrufe("meine_buchungen").count
            a.setze("buchung_mitspielen") { [a] _ in
                a.setze("offene_spiele", dabei ? nichts : Self.offene(dabei: true))
                a.setze("meine_buchungen", .unterwegs(alt) { nichts })
                return nichts
            }
            await sende(knopf, "buchung_mitspielen")
            await erreicht("sieht nach") { self.a.aufrufe("meine_buchungen").count > gefragt }
            await buehne.atme(0.3)
            a.setze("offene_spiele", Self.offene(dabei: dabei))
            a.setze("meine_buchungen", json: Beispiel.text("meine_buchungen")!)
            XCTAssertTrue(buehne.tippe("Noch einmal"))
            await erreicht("neu geladen") { !self.buehne.enthaelt("Noch einmal") }
            let gespuert = haptik.count
            alt.leave()
            if !dabei {
                await erreicht("rot") { self.haptik.count > gespuert }
                await bisZumGrund()
            }
            await sieht(dabei ? "Du bist eingetragen. Viel Spaß!" : Self.mitspielenOffen)
            XCTAssertEqual(buehne.enthaelt("Du bist eingetragen."), dabei)
            XCTAssertEqual(marke(), dabei)
            XCTAssertEqual(haptik.count, dabei ? gespuert : gespuert + 1)
            buehne.raeumeAb()
        }
    }

    /// Der zweite Versuch klappt. Der Grund vom ersten geht sofort, auch wenn die Listen noch laden.
    func testZweiterVersuchInDerListeRaeumtDenGrundWeg() async {
        a.setze("buchung_mitspielen", .netzfehler(.timedOut))
        let knopf = await liste()
        await sende(knopf, "buchung_mitspielen")
        await bisZumGrund()
        await sieht(Self.mitspielenOffen)
        let neu = DispatchGroup()
        neu.enter()
        a.setze("buchung_mitspielen", .leer)
        a.setze("offene_spiele", .unterwegs(neu) { Self.offene(dabei: true) })
        a.setze("meine_buchungen", .sobald(neu, Self.meineMitJulia))
        let gehoert = angesagt.count
        await sende(knopf, "buchung_mitspielen")
        await sieht("Du bist eingetragen. Viel Spaß!")
        await erreicht("Grund weg") { !self.buehne.enthaelt(Self.mitspielenOffen) }
        await uhr.vor(300)
        await buehne.atme(0.3)
        XCTAssertFalse(angesagt.dropFirst(gehoert).contains("Wird geladen"), "\(angesagt)")
        // Die Liste kennt den Beitritt noch nicht: Bis dahin geht nichts mehr hinaus.
        XCTAssertFalse(frei(knopf))
        buehne.tippe(knopf)
        neu.leave()
        await erreicht("Marke") { self.marke() }
        XCTAssertEqual(a.aufrufe("buchung_mitspielen").count, 2)
    }

    /// Ein bestaetigter Erfolg beendet die offene Frage. Danach ist ein Nein wieder ein Nein.
    func testNeinNachEinemErfolgBleibtEinNein() async {
        for (fall, zweite) in [("Antwort", Attrappe.Antwort.leer), ("nachgesehen", .netzfehler(.timedOut))] {
            a.setze("buchung_mitspielen", .netzfehler(.timedOut))
            await sende(await liste(), "buchung_mitspielen")
            await bisZumGrund()
            await sieht(Self.mitspielenOffen)
            a.setze("buchung_mitspielen") { [a] _ in
                a.setze("offene_spiele", Self.offene(dabei: true))
                return zweite
            }
            await sende(buehne.knoten().first { $0.label.hasPrefix("Mitspielen: ") }?.label ?? "", "buchung_mitspielen")
            await erreicht("\(fall): Marke") { self.marke() }
            // Wieder herausgenommen, dann an einem anderen Geraet noch einmal dabei.
            a.setze("buchung_mitspielen") { [a] _ in
                a.setze("offene_spiele", Self.offene(dabei: true))
                return .fehler("P0001", "Du spielst schon mit.")
            }
            await sende(await liste(), "buchung_mitspielen")
            await sieht("Du spielst schon mit.")
            XCTAssertFalse(buehne.enthaelt("Du bist eingetragen."), fall)
            buehne.raeumeAb()
        }
    }

    /// Der Reiterwechsel baut die Liste neu auf. Hinaus geht trotzdem nur eine Anfrage.
    func testReiterwechselSendetNichtNochEinmal() async {
        let antwort = DispatchGroup()
        antwort.enter()
        a.setze("buchung_mitspielen", .sobald(antwort, "", status: 204))
        let knopf = await liste()
        await sende(knopf, "buchung_mitspielen")
        zustand.wechsle(zu: .belegung)
        await sieht("Belegung nach Plätzen und Uhrzeit")
        zustand.wechsle(zu: .spiele)
        await sieht(knopf)
        await buehne.atme(0.3)
        XCTAssertFalse(frei(knopf))
        // Auch nach der Antwort bleibt er zu, bis die Liste neu geladen ist.
        let geladen = a.aufrufe("meine_buchungen").count
        let neu = DispatchGroup()
        neu.enter()
        a.setze("meine_buchungen", .sobald(neu, Beispiel.text("meine_buchungen")!))
        a.setze("offene_spiele", Self.offene(dabei: true))
        antwort.leave()
        await erreicht("lädt neu") { self.a.aufrufe("meine_buchungen").count > geladen }
        await buehne.atme(0.3)
        XCTAssertFalse(frei(knopf))
        neu.leave()
        await erreicht("Marke statt Knopf") { self.marke() && !self.buehne.enthaelt("Mitspielen: ") }
        XCTAssertEqual(a.aufrufe("buchung_mitspielen").count, 1)
    }

    /// Vor dem Beitritt gefragt, danach angekommen: Der alte Stand ersetzt den neuen nicht.
    func testAeltereListeErsetztKeineNeuere() async {
        let (antwort, alt) = (DispatchGroup(), DispatchGroup())
        antwort.enter()
        alt.enter()
        a.setze("buchung_mitspielen", .sobald(antwort, "", status: 204))
        let knopf = await liste()
        await sende(knopf, "buchung_mitspielen")
        zustand.wechsle(zu: .belegung)
        await sieht("Belegung nach Plätzen und Uhrzeit")
        let geladen = a.aufrufe("offene_spiele").count
        a.setze("offene_spiele", .unterwegs(alt) { Self.offene(dabei: false) })
        zustand.wechsle(zu: .spiele)
        await erreicht("lädt") { self.a.aufrufe("offene_spiele").count > geladen }
        a.setze("offene_spiele", Self.offene(dabei: true))
        antwort.leave()
        await sieht("Julia Stein sucht 2 Mitspieler")
        XCTAssertFalse(buehne.enthaelt("Mitspielen: "))
        alt.leave()
        await buehne.atme(0.6)
        XCTAssertFalse(buehne.enthaelt("Mitspielen: "))
    }

    func testMitspielenInDerListeNein() async {
        a.setze("buchung_mitspielen", .fehler("P0001", "Es ist kein Platz mehr frei."))
        let knopf = await liste()
        let geladen = a.aufrufe("offene_spiele").count
        await sende(knopf, "buchung_mitspielen")
        await bisZumGrund()
        await sieht("Es ist kein Platz mehr frei.")
        await erreicht("neu geladen") { self.a.aufrufe("offene_spiele").count > geladen }
        XCTAssertFalse(buehne.enthaelt("Du bist eingetragen."))
    }
}
