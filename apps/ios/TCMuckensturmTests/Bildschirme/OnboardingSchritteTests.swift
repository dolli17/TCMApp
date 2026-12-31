import SwiftUI
import XCTest
@testable import TCMuckensturm

/**
 * Die Schritte neben dem Mandat (OnboardingServerAblaufTest in apps/android): Was geschieht bei einem Nein, einer
 * fehlenden und einer fremden Antwort, was schickt der naechste Tipp, und was bestaetigt "Fertig"?
 */
final class OnboardingSchritteTests: OnboardingTestfall {
    private nonisolated static let reihenfolge = OnboardingSchrittKey.allCases.map(\.rawValue)
    private nonisolated static let passwortOffen =
        "Keine Antwort erhalten. Dein Passwort gilt vielleicht schon. Beim nächsten Versuch sieht die App zuerst nach."
    private nonisolated static let passwortInzwischen =
        "Es ist schon ein Passwort gesetzt, vielleicht das davor eingegebene. Ändern kannst du es später im Konto."
    private nonisolated static let auswahlInzwischen = "Die Auswahl hat sich inzwischen geändert. Bitte sieh sie dir noch einmal an."
    private nonisolated static let eingerichtet = "Dein Konto ist eingerichtet."
    private nonisolated static let passwortPfad = "/auth/v1/user"

    // MARK: Hilfen

    /// Alles vor `schritt` ist erledigt. `freiwillig` sind dazu die Schritte, die sonst Pflicht waeren, `ohne` fehlt ganz.
    private nonisolated static func onboarding(
        bis schritt: OnboardingSchrittKey, freiwillig: [OnboardingSchrittKey] = [], ohne: [OnboardingSchrittKey] = [], mail: String? = nil
    ) -> String {
        Beispiel.objekt("mein_onboarding-offen") { o in
            let grenze = reihenfolge.firstIndex(of: schritt.rawValue)!
            o["schritte"] = (o["schritte"] as! [[String: Any]]).compactMap { alt -> [String: Any]? in
                var s = alt
                let name = s["schluessel"] as! String
                if ohne.contains(where: { $0.rawValue == name }) { return nil }
                s["erledigt"] = reihenfolge.firstIndex(of: name)! < grenze
                if freiwillig.contains(where: { $0.rawValue == name }) { s["pflicht"] = false }
                return s
            }
            if let mail { o["mailbenachrichtigung"] = mail }
        }
    }

    private func stand(bis schritt: OnboardingSchrittKey) { a.setze("mein_onboarding", json: Self.onboarding(bis: schritt)) }

    private func titel(_ key: OnboardingSchrittKey) -> String { Onboarding.titel[key]! }

    private func steht(_ key: OnboardingSchrittKey) -> Bool {
        buehne.knoten().contains { $0.label == titel(key) && $0.merkmale.contains(.header) }
    }

    private func zeige(bis schritt: OnboardingSchrittKey) async {
        stand(bis: schritt)
        buehne.zeige(OnboardingBildschirm().environment(s))
        await erreicht("\(schritt)") { self.steht(schritt) && self.frei("Weiter") }
    }

    /// Freigeschaltet und dann bei einem der freiwilligen Schritte.
    private func freiwillig(_ key: OnboardingSchrittKey) async {
        stand(bis: .einwilligungen)
        inDerApp()
        await erreicht("Mandat liegt vor") { self.steht(.mandat) && self.frei("Weiter") }
        XCTAssertTrue(buehne.tippe("Weiter"))
        await erreicht("Freigeschaltet") { self.buehne.enthaelt(OnboardingLogik.freigeschaltetTitel) }
        let karte = [.tennis: "LK und nuLiga-ID", .einstellungen: "E-Mails und Mitteilungen"][key] ?? "Fotos und Veröffentlichung"
        XCTAssertTrue(buehne.tippe(karte, genau: false))
        await erreicht("\(key)") { self.steht(key) && self.frei("Überspringen") }
    }

    /// Was danach zaehlt: ab hier.
    private var vorher = (haptik: 0, angesagt: 0)
    private func merke() { vorher = (haptik.count, angesagt.count) }
    private var neueHaptik: [UINotificationFeedbackGenerator.FeedbackType] { Array(haptik.dropFirst(vorher.haptik)) }
    private var neuGesagt: [String] { angesagt.dropFirst(vorher.angesagt).filter { $0 != "Wird geladen" } }

    // MARK: Passwort

    private var passwoerter: [String] {
        a.anfragen.filter { $0.pfad == Self.passwortPfad && $0.methode == "PUT" }.compactMap { $0.text("password") }
    }

    private func passwort(_ antwort: Attrappe.Antwort) { a.setze(Self.passwortPfad, antwort) }

    /// Von davor statt von Auth. Einen Netzfehler schickte supabase-swift ohne `EinmalSenden` selbst noch einmal.
    private nonisolated static let keineAntwort = Attrappe.Antwort.json(html)

    private func beimPasswort(_ text: String = "tennis1234") async {
        await zeige(bis: .passwort)
        for feld in ["Passwort", "Passwort wiederholen"] { await trageEin(text, feld) }
    }

    /// Es kam an, nur die Antwort fehlt. Noch einmal geschickt lehnte Auth dasselbe Passwort ab.
    func testPasswortOhneAntwortSiehtErstNach() async {
        passwort(Self.keineAntwort)
        await beimPasswort()
        XCTAssertTrue(buehne.tippe("Weiter"))
        await erreicht("Grund") { self.buehne.enthaelt(Self.passwortOffen) && self.frei("Weiter") }
        XCTAssertFalse(buehne.enthaelt("Erneut versuchen"))
        XCTAssertEqual(neuGesagt, [Self.passwortOffen])

        passwort(.authFehler("same_password", "New password should be different from the old password.", status: 422))
        stand(bis: .stammdaten)
        XCTAssertTrue(buehne.tippe("Weiter"))
        await erreicht("Stammdaten") { self.steht(.stammdaten) }
        XCTAssertEqual(passwoerter, ["tennis1234"])
    }

    /// Kam es nicht an, geht es beim naechsten Tipp hinaus. Solange niemand nachsehen kann, nicht.
    func testPasswortKamNichtAn() async {
        passwort(Self.keineAntwort)
        await beimPasswort()
        XCTAssertTrue(buehne.tippe("Weiter"))
        await erreicht("Grund") { self.buehne.enthaelt(Self.passwortOffen) && self.frei("Weiter") }

        for (fall, antwort) in [("kein Netz", Attrappe.Antwort.netzfehler(.notConnectedToInternet)), ("HTML", .json(Self.html)), ("keine Person", .json("{}"))] {
            a.setze("mein_onboarding", antwort)
            let bisher = haptik.count
            XCTAssertTrue(buehne.tippe("Weiter"), fall)
            await erreicht(fall) { self.haptik.count > bisher && self.frei("Weiter") }
            XCTAssertTrue(buehne.enthaelt(Self.passwortOffen), "\(fall): \(buehne.texte())")
            XCTAssertEqual(passwoerter.count, 1, fall)
        }

        stand(bis: .passwort)
        passwort(.json(Beispiel.nutzer))
        XCTAssertTrue(buehne.tippe("Weiter"))
        await erreicht("Noch einmal") { self.passwoerter.count == 2 }
    }

    /// Welches von beiden gilt, weiss die App nicht. Sie sagt es, und der naechste Tipp geht weiter.
    func testAnderesPasswortInzwischen() async {
        passwort(Self.keineAntwort)
        await beimPasswort()
        XCTAssertTrue(buehne.tippe("Weiter"))
        await erreicht("Grund") { self.buehne.enthaelt(Self.passwortOffen) && self.frei("Weiter") }
        for feld in ["Passwort", "Passwort wiederholen"] { await trageEin("anderes1234", feld) }
        await erreicht("Der Grund gilt der alten Eingabe") { !self.buehne.enthaelt(Self.passwortOffen) }
        stand(bis: .stammdaten)
        XCTAssertTrue(buehne.tippe("Weiter"))
        await erreicht("Inzwischen") { self.buehne.enthaelt(Self.passwortInzwischen) && self.frei("Weiter") }
        XCTAssertTrue(buehne.enthaelt("Dein Passwort ist gesetzt."))
        XCTAssertTrue(steht(.passwort))
        XCTAssertEqual(passwoerter.count, 1)
        XCTAssertTrue(buehne.tippe("Weiter"))
        await erreicht("Stammdaten") { self.steht(.stammdaten) }
    }

    /// Bestaetigt gespeichert, nur das Neuladen scheitert: Dasselbe noch einmal lehnte Auth ab.
    func testPasswortGiltUndDerRestScheitert() async {
        await beimPasswort()
        a.setze("mein_onboarding", .netzfehler(.notConnectedToInternet))
        XCTAssertTrue(buehne.tippe("Weiter"))
        await erreicht("Erneut versuchen") { self.frei("Erneut versuchen") }
        XCTAssertTrue(buehne.enthaelt("Dein Passwort ist gesetzt."), "\(buehne.texte())")
        XCTAssertFalse(buehne.enthaelt("Lege ein Passwort für dein Konto fest."))
        passwort(.authFehler("same_password", "New password should be different from the old password.", status: 422))
        stand(bis: .stammdaten)
        XCTAssertTrue(buehne.tippe("Erneut versuchen"))
        await erreicht("Stammdaten") { self.steht(.stammdaten) }
        XCTAssertEqual(passwoerter.count, 1)
    }

    /// Ein Nein steht am Feld. Nach einem offenen Versuch sieht die App trotzdem weiter erst nach: Es heisst oft, dass genau
    /// dieses Passwort schon gilt.
    func testNeinZumPasswort() async {
        passwort(Self.keineAntwort)
        await beimPasswort()
        XCTAssertTrue(buehne.tippe("Weiter"))
        await erreicht("Grund") { self.buehne.enthaelt(Self.passwortOffen) && self.frei("Weiter") }
        passwort(.authFehler("same_password", "New password should be different from the old password.", status: 422))
        XCTAssertTrue(buehne.tippe("Weiter"))
        let satz = "Das neue Passwort muss sich vom bisherigen unterscheiden."
        await erreicht("Nein statt des alten Grundes") { self.buehne.enthaelt(satz) && !self.buehne.enthaelt(Self.passwortOffen) }
        XCTAssertEqual(buehne.knoten().filter { $0.label == satz }.count, 1)
        stand(bis: .stammdaten)
        XCTAssertTrue(buehne.tippe("Weiter"))
        await erreicht("Stammdaten") { self.steht(.stammdaten) }
        XCTAssertEqual(passwoerter.count, 2)
    }

    // MARK: Einwilligungen

    /// Wie merkmal_setzen: Denselben Wert lehnt die Datenbank ein zweites Mal ab (TCM-185).
    private final class Merkmale: @unchecked Sendable {
        private let schloss = NSLock()
        private var gesetzt: Set<String> = ["foto"]
        /// Fuer diese Merkmale kommt keine Antwort. Gespeichert wird es mit `trotzdem` doch.
        private var stumm: Set<String> = []
        private var trotzdem = false
        /// Was der Vorstand inzwischen geaendert hat; nil nimmt das Merkmal weg.
        private var geaendert: (code: String, neu: [String: Any]?)?

        init(_ a: Attrappe) {
            a.setze("meine_merkmale") { [self] _ in .json(Beispiel.veraendert("meine_merkmale") { $0.compactMap(zeile) }) }
            a.setze("merkmal_setzen") { [self] in antwort($0, setzt: true) }
            a.setze("merkmal_entfernen") { [self] in antwort($0, setzt: false) }
        }

        private func zeile(_ alt: [String: Any]) -> [String: Any]? {
            let (da, anders) = schloss.withLock { (gesetzt, geaendert) }
            let code = alt["code"] as! String
            var m = alt
            if m["wertart"] as? String == "ja_nein" { m["gesetzt_am"] = da.contains(code) ? "2026-12-28T10:00:00+00:00" : NSNull() }
            guard let anders, anders.code == code else { return m }
            return anders.neu.map { m.merging($0) { _, neu in neu } }
        }

        func stelle(_ code: String, _ an: Bool) { schloss.withLock { if an { gesetzt.insert(code) } else { gesetzt.remove(code) } } }
        func verstumme(_ codes: Set<String>, trotzdem: Bool = false) { schloss.withLock { (stumm, self.trotzdem) = (codes, trotzdem) } }
        func aendere(_ code: String, _ neu: [String: Any]?) { schloss.withLock { geaendert = (code, neu) } }
        var stand: Set<String> { schloss.withLock { gesetzt } }

        private func antwort(_ anfrage: Attrappe.Anfrage, setzt: Bool) -> Attrappe.Antwort {
            let code = anfrage.text("p_code")!
            return schloss.withLock {
                let still = stumm.contains(code)
                if still, !trotzdem { return .netzfehler(.timedOut) }
                if setzt, !gesetzt.insert(code).inserted { return .fehler("23514", "Dieses Merkmal ist schon gesetzt.") }
                if !setzt { gesetzt.remove(code) }
                return still ? .netzfehler(.timedOut) : .leer
            }
        }
    }

    private func schalte(_ name: String) async {
        let schalter = { self.buehne.knoten().last { $0.label.hasPrefix(name) } }
        let alt = schalter()?.wert
        XCTAssertEqual(schalter()?.objekt.accessibilityActivate(), true, name)
        await erreicht("\(name) umgelegt") { schalter()?.wert != alt }
    }

    private func gesendet(_ rpc: String) -> [String] { a.aufrufe(rpc).compactMap { $0.text("p_code") } }

    /// Nach der ersten bricht es ab. Der naechste Tipp schickt nur noch, was fehlt, auch wenn das Gespeicherte inzwischen
    /// im Web widerrufen ist.
    func testEinwilligungenHolenNurDenRestNach() async {
        let db = Merkmale(a)
        await freiwillig(.einwilligungen)
        for name in ["Fotos", "Vereinsnachrichten", "Messenger"] { await schalte(name) }
        db.verstumme(["whatsapp"])
        XCTAssertTrue(buehne.tippe("Weiter"))
        await erreicht("Erneut versuchen") { self.frei("Erneut versuchen") }
        XCTAssertEqual(db.stand, ["newsletter"])
        db.verstumme([])
        db.stelle("newsletter", false)
        XCTAssertTrue(buehne.tippe("Erneut versuchen"))
        await erreicht("Tennis") { self.steht(.tennis) }
        XCTAssertEqual(db.stand, ["whatsapp"])
        XCTAssertEqual(gesendet("merkmal_setzen"), ["newsletter", "whatsapp", "whatsapp"])
        XCTAssertEqual(gesendet("merkmal_entfernen"), ["foto"])
    }

    /// Gespeichert, nur die Antwort fehlt.
    func testEinwilligungKamDochAn() async {
        let db = Merkmale(a)
        await freiwillig(.einwilligungen)
        await schalte("Messenger")
        db.verstumme(["whatsapp"], trotzdem: true)
        XCTAssertTrue(buehne.tippe("Weiter"))
        await erreicht("Erneut versuchen") { self.frei("Erneut versuchen") }
        XCTAssertTrue(buehne.tippe("Erneut versuchen"))
        await erreicht("Tennis") { self.steht(.tennis) }
        XCTAssertEqual(gesendet("merkmal_setzen"), ["whatsapp"])
    }

    /// Hin und zurueck gelegt ist keine eigene Wahl: Was im Web widerrufen ist, bleibt es. Kam das Hin aber ohne Antwort an,
    /// geht das Zurueck hinaus.
    func testEinwilligungHinUndZurueck() async {
        let db = Merkmale(a)
        await freiwillig(.einwilligungen)
        await schalte("Fotos")
        await schalte("Fotos")
        await schalte("Messenger")
        db.stelle("foto", false)
        db.verstumme(["whatsapp"], trotzdem: true)
        XCTAssertTrue(buehne.tippe("Weiter"))
        await erreicht("Erneut versuchen") { self.frei("Erneut versuchen") }
        XCTAssertEqual(db.stand, ["whatsapp"])
        await schalte("Messenger")
        db.verstumme([])
        XCTAssertTrue(buehne.tippe("Weiter"))
        await erreicht("Tennis") { self.steht(.tennis) }
        XCTAssertEqual(db.stand, [])
    }

    /// Nach dem Nachsehen ist es doch schon gesetzt, und die Datenbank lehnt ab. Wer danach zurueckstellt, will es nicht: Auch
    /// das geht hinaus.
    func testEinwilligungNachEinemNeinZurueck() async {
        let db = Merkmale(a)
        db.stelle("foto", false)
        await freiwillig(.einwilligungen)
        await schalte("Messenger")
        a.setze("merkmal_setzen") { _ in
            db.stelle("whatsapp", true)
            return .fehler("23514", "Dieses Merkmal ist schon gesetzt.")
        }
        XCTAssertTrue(buehne.tippe("Weiter"))
        await erreicht("Nein") { self.buehne.enthaelt("Dieses Merkmal ist schon gesetzt.") }
        await schalte("Messenger")
        XCTAssertTrue(buehne.tippe("Weiter"))
        await erreicht("Tennis") { self.steht(.tennis) }
        XCTAssertEqual(db.stand, [])
    }

    /// Auch wenn dazwischen schon ein anderes scheitert.
    func testZweiEinwilligungenOhneAntwort() async {
        let db = Merkmale(a)
        db.stelle("foto", false)
        await freiwillig(.einwilligungen)
        await schalte("Messenger")
        db.verstumme(["newsletter", "whatsapp"])
        XCTAssertTrue(buehne.tippe("Weiter"))
        await erreicht("Messenger ohne Antwort") { self.frei("Erneut versuchen") }
        await schalte("Vereinsnachrichten")
        XCTAssertTrue(buehne.tippe("Weiter"))
        await erreicht("Vereinsnachrichten ohne Antwort") { self.frei("Erneut versuchen") }
        XCTAssertEqual(gesendet("merkmal_setzen"), ["whatsapp", "newsletter"])
        await schalte("Messenger")
        db.verstumme([])
        db.stelle("whatsapp", true)
        XCTAssertTrue(buehne.tippe("Weiter"))
        await erreicht("Tennis") { self.steht(.tennis) }
        XCTAssertEqual(db.stand, ["newsletter"])
    }

    /// Im Web hat sich inzwischen anderes geaendert: Das bleibt, und was dort schon so gewaehlt ist, geht nicht noch einmal hinaus.
    func testEinwilligungenAusDemWebBleiben() async {
        let db = Merkmale(a)
        await freiwillig(.einwilligungen)
        await schalte("Messenger")
        db.stelle("whatsapp", true)
        db.stelle("foto", false)
        XCTAssertTrue(buehne.tippe("Weiter"))
        await erreicht("Tennis") { self.steht(.tennis) }
        XCTAssertEqual(db.stand, ["whatsapp"])
    }

    /// Gespeichert wird nur, was beim Tippen dastand. Ist das Feld inzwischen weg oder keine Einwilligung mehr, sagt es der Knopf,
    /// statt den Widerruf zu verschlucken. Was sonst umgelegt ist, bleibt und geht mit dem naechsten Tipp hinaus.
    func testEinwilligungInzwischenStillgelegt() async {
        await inzwischenAnders("foto", nil, umgelegt: ["Fotos", "Messenger"], danach: ["foto", "whatsapp"])
    }
    func testInzwischenKeineEinwilligungMehr() async {
        await inzwischenAnders("foto", ["einwilligung": false], umgelegt: ["Fotos", "Messenger"], danach: ["foto", "whatsapp"])
    }

    /// Ein Ja gilt nur fuer den Text, der dabei zu lesen war. Danach steht der Schalter wieder auf Aus.
    func testEinwilligungInzwischenAndererName() async {
        await inzwischenAnders("whatsapp", ["name": "Gruppen und Werbung"], umgelegt: ["Messenger"], danach: ["foto"])
    }
    func testEinwilligungInzwischenAndereBeschreibung() async {
        await inzwischenAnders("whatsapp", ["beschreibung": "Auch für Werbung."], umgelegt: ["Messenger"], danach: ["foto"])
    }

    /// Auch wenn ein anderer Text den Weg aufhaelt: Was dabei nachweislich gespeichert war, geht nicht noch einmal hinaus und
    /// ueberschreibt keinen Widerruf aus dem Web.
    func testBestaetigtesBleibtWiderrufen() async {
        let db = Merkmale(a)
        await freiwillig(.einwilligungen)
        await schalte("Messenger")
        db.verstumme(["whatsapp"], trotzdem: true)
        XCTAssertTrue(buehne.tippe("Weiter"))
        await erreicht("Erneut versuchen") { self.frei("Erneut versuchen") }
        XCTAssertEqual(db.stand, ["foto", "whatsapp"])
        db.verstumme([])
        await schalte("Vereinsnachrichten")
        db.aendere("newsletter", ["beschreibung": "Auch für Werbung."])
        XCTAssertTrue(buehne.tippe("Weiter"))
        await erreicht("Hinweis") { self.buehne.enthaelt(Self.auswahlInzwischen) && self.frei("Weiter") }
        db.stelle("whatsapp", false)
        for _ in 0..<2 { await schalte("Messenger") }
        XCTAssertTrue(buehne.tippe("Weiter"))
        await erreicht("Tennis") { self.steht(.tennis) }
        XCTAssertEqual(db.stand, ["foto"])
        XCTAssertEqual(gesendet("merkmal_setzen") + gesendet("merkmal_entfernen"), ["whatsapp"])
    }

    private func inzwischenAnders(_ code: String, _ neu: [String: Any]?, umgelegt: [String], danach: Set<String>) async {
        let db = Merkmale(a)
        await freiwillig(.einwilligungen)
        for name in umgelegt { await schalte(name) }
        db.aendere(code, neu)
        merke()
        XCTAssertTrue(buehne.tippe("Weiter"))
        await erreicht("Hinweis") { self.buehne.enthaelt(Self.auswahlInzwischen) && self.frei("Weiter") }
        await buehne.atme(0.5)
        XCTAssertTrue(steht(.einwilligungen))
        XCTAssertEqual(gesendet("merkmal_setzen") + gesendet("merkmal_entfernen"), [])
        XCTAssertEqual(neueHaptik, [.error])
        XCTAssertEqual(neuGesagt, [Self.auswahlInzwischen])
        if let text = neu?.values.first as? String { XCTAssertTrue(buehne.enthaelt(text), "\(buehne.texte())") }
        XCTAssertEqual(buehne.enthaelt("Fotos und Veröffentlichung"), code != "foto", "\(buehne.texte())")
        XCTAssertTrue(buehne.tippe("Weiter"))
        await erreicht("Tennis") { self.steht(.tennis) }
        XCTAssertEqual(db.stand, danach)
    }

    // MARK: Nein, keine und fremde Antwort

    /// Je Schritt: Eine Seite von davor mit Status 200 speichert nichts und laedt zum Wiederholen ein. Ein Nein bleibt ein Nein.
    func testAntwortenDerSchritte() async {
        let pflicht: [(OnboardingSchrittKey, rpc: String, danach: OnboardingSchrittKey)] = [
            (.stammdaten, "onboarding_stammdaten_speichern", .rechtliches), (.rechtliches, "rechtstexte_zustimmen", .notfallkontakt),
            (.notfallkontakt, "person_aendern", .mandat),
        ]
        a.setze("mein_profil", json: Beispiel.objekt("mein_profil") { $0["telefon"] = "0711 1"; $0["notfall_telefon"] = "0711 2" })
        a.setze("meine_zustimmungen", json: #"[{"code": "satzung", "titel": "Satzung", "fassung": 3, "offen": true}]"#)
        for (schritt, rpc, danach) in pflicht {
            // Der Notfallkontakt ist freiwillig: Dort steht der Assistent, solange noch das Mandat fehlt, erst nach "Zurück".
            if schritt == .notfallkontakt {
                stand(bis: .mandat)
                buehne.zeige(OnboardingBildschirm().environment(s))
                await erreicht("Mandat") { self.steht(.mandat) }
                XCTAssertTrue(buehne.tippe("Zurück"))
                await erreicht("Notfallkontakt") { self.steht(schritt) && self.frei("Weiter") }
            } else {
                await zeige(bis: schritt)
            }
            if schritt == .rechtliches {
                XCTAssertTrue(buehne.tippe("Ich akzeptiere die Satzung."))
                await buehne.ruhe()
            }
            await pruefeAntworten(schritt, rpc: rpc, danach: danach)
        }
    }

    func testAntwortenBeimTennis() async {
        await freiwillig(.tennis)
        await pruefeAntworten(.tennis, rpc: "person_aendern", danach: .einstellungen)
    }

    private func pruefeAntworten(_ schritt: OnboardingSchrittKey, rpc: String, danach: OnboardingSchrittKey) async {
        let bisher = a.aufrufe(rpc).count
        merke()
        a.setze(rpc, .fehler("P0001", "Das nimmt die Datenbank nicht."))
        XCTAssertTrue(buehne.tippe("Weiter"), "\(schritt)")
        await erreicht("\(schritt): Nein") { self.buehne.enthaelt("Das nimmt die Datenbank nicht.") }
        XCTAssertFalse(buehne.enthaelt("Erneut versuchen"), "\(schritt)")

        for (fall, antwort) in [("HTML", Attrappe.Antwort.json(Self.html)), ("keine", .netzfehler(.timedOut)), ("gekappt", .json("", status: 502))] {
            a.setze(rpc, antwort)
            let davor = haptik.count
            XCTAssertTrue(buehne.tippe(frei("Weiter") ? "Weiter" : "Erneut versuchen"), "\(schritt) \(fall)")
            await erreicht("\(schritt) \(fall)") { self.haptik.count > davor && self.frei("Erneut versuchen") }
            XCTAssertTrue(steht(schritt), "\(schritt) \(fall)")
        }
        XCTAssertEqual(neueHaptik, [.error, .error, .error, .error], "\(schritt)")

        a.setze(rpc, .leer)
        XCTAssertTrue(buehne.tippe("Erneut versuchen"), "\(schritt)")
        await erreicht("\(danach)") { self.steht(danach) }
        XCTAssertEqual(a.aufrufe(rpc).count, bisher + 5, "\(schritt)")
        XCTAssertEqual(neueHaptik.count, 4, "Weiter geht es ohne Haken: \(schritt)")
    }

    /// Die Zustimmung kam an, die Antwort nicht. Der Schritt bleibt stehen, bis jemand den Grund lesen konnte.
    func testRechtlichesSpringtNicht() async {
        a.setze("meine_zustimmungen", json: #"[{"code": "satzung", "titel": "Satzung", "fassung": 3, "offen": true}]"#)
        await zeige(bis: .rechtliches)
        XCTAssertTrue(buehne.tippe("Ich akzeptiere die Satzung."))
        await buehne.ruhe()
        a.setze("rechtstexte_zustimmen") { [unowned a] _ in
            a.setze("mein_onboarding", json: Self.onboarding(bis: .notfallkontakt))
            a.setze("meine_zustimmungen", json: #"[{"code": "satzung", "titel": "Satzung", "fassung": 3, "offen": false}]"#)
            return .netzfehler(.timedOut)
        }
        XCTAssertTrue(buehne.tippe("Weiter"))
        await erreicht("Erneut versuchen") { self.frei("Erneut versuchen") }
        XCTAssertTrue(steht(.rechtliches), "\(buehne.texte())")
        XCTAssertTrue(buehne.tippe("Erneut versuchen"))
        await erreicht("Notfallkontakt") { self.steht(.notfallkontakt) }
        XCTAssertEqual(a.aufrufe("rechtstexte_zustimmen").count, 1)
    }

    /// Aus einer Seite von davor wuerden sonst leere Felder, und "Weiter" loeschte damit die Nummer.
    func testFremdesProfilGiltNicht() async {
        stand(bis: .stammdaten)
        a.setze("mein_profil", json: Self.html)
        buehne.zeige(OnboardingBildschirm().environment(s))
        await erreicht("Ladefehler") { self.buehne.enthaelt("Das hat nicht geklappt") }
    }

    /// Wer korrigiert, braucht den alten Grund nicht mehr, und "Erneut versuchen" stimmte nicht mehr.
    func testEingabeNimmtDenGrundWeg() async {
        await freiwillig(.tennis)
        a.setze("person_aendern", .netzfehler(.timedOut))
        XCTAssertTrue(buehne.tippe("Weiter"))
        await erreicht("Erneut versuchen") { self.frei("Erneut versuchen") }
        await trageEin("1", TennisLogik.nuligaLabel)
        await erreicht("Weiter") { self.frei("Weiter") }
    }

    // MARK: Fertig

    /// Erst der Haken, dann die Tabs. Zu spueren und zu hoeren ist es zusammen einmal.
    func testFertig() async {
        let uhr = stelleUhr()
        await freiwillig(.einstellungen)
        merke()
        XCTAssertTrue(buehne.tippe("Fertig"))
        await uhr.ablauf(340)
        XCTAssertEqual(s.ziel, .onboarding)
        XCTAssertEqual(neueHaptik, [.success])
        haengeAn(buehne.bild(), name: "fertig-haken")
        await uhr.ablauf(240)
        await erreicht("Tabs") { self.s.ziel == .tabs }
        await buehne.atme(0.5)
        XCTAssertEqual(neueHaptik, [.success])
        XCTAssertEqual(neuGesagt, [Self.eingerichtet])
        XCTAssertEqual(a.letzte("merkmal_setzen")?["p_option"] as? String, "wichtige", "Noch nichts gewaehlt: die Vorgabe")
    }

    /// In den 580 ms zurueck: sofort in den Schritt davor, und die Tabs kommen nicht mehr. Ein Fehler dort raeumt "Gespeichert." weg.
    func testZurueckBeimHakenVonFertig() async {
        let uhr = stelleUhr()
        await freiwillig(.einstellungen)
        merke()
        XCTAssertTrue(buehne.tippe("Fertig"))
        await uhr.bis(340)
        XCTAssertTrue(buehne.tippe("Zurück"))
        await erreicht("Tennis") { self.steht(.tennis) && self.buehne.enthaelt("Gespeichert.") }
        await uhr.vor(340)
        await uhr.vor(240)
        await buehne.atme(0.5)
        XCTAssertEqual(s.ziel, .onboarding)
        XCTAssertEqual(neueHaptik, [.success])
        XCTAssertEqual(neuGesagt, ["Gespeichert."])

        a.setze("person_aendern", .fehler("P0001", "Das nimmt die Datenbank nicht."))
        XCTAssertTrue(buehne.tippe("Weiter"))
        await bisZumGrund(uhr)
        await buehne.atme(0.5)
        XCTAssertTrue(buehne.enthaelt("Das nimmt die Datenbank nicht."), "\(buehne.texte())")
        XCTAssertFalse(buehne.enthaelt("Gespeichert."), "\(buehne.texte())")
    }

    /// Wer hier nichts antippt, ueberschreibt die Wahl aus dem Web nicht. Die eigene geht hinaus.
    func testFertigLaesstDieWahlAusDemWeb() async { await fertig(eigene: nil, gesendet: []) }
    func testFertigSchicktDieEigeneWahl() async { await fertig(eigene: "Alle Benachrichtigungen", gesendet: ["alle"]) }

    private func fertig(eigene: String?, gesendet: [String]) async {
        await freiwillig(.einstellungen)
        if let eigene {
            XCTAssertTrue(buehne.tippe(eigene))
            await buehne.ruhe()
        }
        a.setze("mein_onboarding", json: Self.onboarding(bis: .einwilligungen, mail: "keine"))
        XCTAssertTrue(buehne.tippe("Fertig"))
        await erreicht("Tabs") { self.s.ziel == .tabs }
        XCTAssertEqual(a.aufrufe("merkmal_setzen").compactMap { $0.text("p_option") }, gesendet)
    }

    /// Bricht es danach ab, steht neben "Erneut versuchen" auch die Wahl aus dem Web da.
    func testFertigZeigtDieWahlAusDemWeb() async {
        await freiwillig(.einstellungen)
        a.setze("mein_onboarding") { [unowned a] _ in
            a.setze("mein_onboarding", .netzfehler(.timedOut))
            return .json(Self.onboarding(bis: .einwilligungen, mail: "keine"))
        }
        XCTAssertTrue(buehne.tippe("Fertig"))
        await erreicht("Erneut versuchen") { self.frei("Erneut versuchen") }
        XCTAssertEqual(buehne.knoten().filter { $0.merkmale.contains(.selected) }.map(\.label), ["Keine E-Mails"])
    }

    /// Die eigene Wahl ist gespeichert, nur der Rest scheitert. Danach gilt, was im Web neuer ist.
    func testFertigSchicktDieWahlNurEinmal() async {
        await freiwillig(.einstellungen)
        XCTAssertTrue(buehne.tippe("Alle Benachrichtigungen"))
        await buehne.ruhe()
        a.setze("merkmal_setzen") { [unowned a] _ in
            a.setze("mein_onboarding", .netzfehler(.timedOut))
            return .leer
        }
        XCTAssertTrue(buehne.tippe("Fertig"))
        await erreicht("Erneut versuchen") { self.frei("Erneut versuchen") }
        XCTAssertEqual(buehne.knoten().filter { $0.merkmale.contains(.selected) }.map(\.label), ["Alle Benachrichtigungen"])
        a.setze("mein_onboarding", json: Self.onboarding(bis: .einwilligungen, mail: "keine"))
        XCTAssertTrue(buehne.tippe("Erneut versuchen"))
        await erreicht("Tabs") { self.s.ziel == .tabs }
        XCTAssertEqual(a.aufrufe("merkmal_setzen").count, 1)
    }

    /// Ebenso, wenn erst das Nachsehen sagt, dass sie gespeichert ist.
    func testFertigFindetDieWahlBeimNachsehen() async {
        await freiwillig(.einstellungen)
        merke()
        XCTAssertTrue(buehne.tippe("Alle Benachrichtigungen"))
        await buehne.ruhe()
        a.setze("merkmal_setzen") { [unowned a] _ in
            a.setze("mein_onboarding") { [unowned a] _ in
                a.setze("mein_onboarding", .netzfehler(.timedOut))
                return .json(Self.onboarding(bis: .einwilligungen, mail: "alle"))
            }
            return .netzfehler(.timedOut)
        }
        XCTAssertTrue(buehne.tippe("Fertig"))
        await erreicht("Ohne Antwort") { self.frei("Erneut versuchen") }
        XCTAssertTrue(buehne.tippe("Erneut versuchen"))
        await erreicht("Rest scheitert") { self.neueHaptik.count == 2 && self.frei("Erneut versuchen") }
        a.setze("mein_onboarding", json: Self.onboarding(bis: .einwilligungen, mail: "keine"))
        XCTAssertTrue(buehne.tippe("Erneut versuchen"))
        await erreicht("Tabs") { self.s.ziel == .tabs }
        XCTAssertEqual(a.aufrufe("merkmal_setzen").count, 1)
    }

    /// Die E-Mail-Wahl, aber `ohne` diese Option; nil: Das ganze Feld fehlt.
    private func angebot(ohne wert: String?) {
        a.setze("meine_merkmale", json: Beispiel.veraendert("meine_merkmale") { $0.compactMap { alt -> [String: Any]? in
            guard alt["code"] as? String == "mailbenachrichtigung" else { return alt }
            guard let wert else { return nil }
            var m = alt
            m["optionen"] = (m["optionen"] as! [[String: Any]]).filter { $0["wert"] as? String != wert }
            return m
        } })
    }

    /// Die gespeicherte Wahl gilt weiter, auch wenn es sie nicht mehr zu waehlen gibt. Ohne Tipp ersetzt sie niemand, und
    /// angehakt ist dann keine Zeile.
    func testFertigLaesstDieStillgelegteWahl() async {
        await freiwillig(.einstellungen)
        angebot(ohne: "keine")
        a.setze("mein_onboarding") { [unowned a] _ in
            a.setze("mein_onboarding", .netzfehler(.timedOut))
            return .json(Self.onboarding(bis: .einwilligungen, mail: "keine"))
        }
        XCTAssertTrue(buehne.tippe("Fertig"))
        await erreicht("Erneut versuchen") { self.frei("Erneut versuchen") }
        XCTAssertEqual(buehne.knoten().filter { $0.merkmale.contains(.selected) }.map(\.label), [])
        a.setze("mein_onboarding", json: Self.onboarding(bis: .einwilligungen, mail: "keine"))
        XCTAssertTrue(buehne.tippe("Erneut versuchen"))
        await erreicht("Tabs") { self.s.ziel == .tabs }
        XCTAssertTrue(a.aufrufe("merkmal_setzen").isEmpty)
    }

    /// Die angetippte Option gibt es nicht mehr, oder gleich das ganze Feld: erst zeigen, was jetzt gilt.
    func testFertigOhneDieGewaehlteOption() async { await fertigInzwischen(ohne: "alle", danach: ["wichtige"]) }
    func testFertigOhneDasGanzeFeld() async { await fertigInzwischen(ohne: nil, danach: []) }

    private func fertigInzwischen(ohne wert: String?, danach: [String]) async {
        await freiwillig(.einstellungen)
        XCTAssertTrue(buehne.tippe("Alle Benachrichtigungen"))
        await buehne.ruhe()
        angebot(ohne: wert)
        merke()
        XCTAssertTrue(buehne.tippe("Fertig"))
        await erreicht("Hinweis") { self.buehne.enthaelt(Self.auswahlInzwischen) && self.frei("Fertig") }
        await buehne.atme(0.5)
        XCTAssertTrue(steht(.einstellungen))
        XCTAssertEqual(gesendet("merkmal_setzen"), [])
        XCTAssertEqual(neueHaptik, [.error])
        XCTAssertTrue(buehne.tippe("Fertig"))
        await erreicht("Tabs") { self.s.ziel == .tabs }
        XCTAssertEqual(a.aufrufe("merkmal_setzen").compactMap { $0.text("p_option") }, danach)
    }

    /// HTML und fehlende Antwort sind kein Haken. Kam die Wahl doch an, geht sie nicht noch einmal hinaus.
    func testFertigOhneAntwort() async {
        await freiwillig(.einstellungen)
        merke()
        a.setze("merkmal_setzen", json: Self.html)
        XCTAssertTrue(buehne.tippe("Fertig"))
        await erreicht("Erneut versuchen") { self.frei("Erneut versuchen") }
        a.setze("merkmal_setzen") { [unowned a] _ in
            a.setze("mein_onboarding", json: Self.onboarding(bis: .einwilligungen, mail: "wichtige"))
            return .netzfehler(.timedOut)
        }
        XCTAssertTrue(buehne.tippe("Erneut versuchen"))
        await erreicht("Wieder ohne Antwort") { self.neueHaptik.count == 2 && self.frei("Erneut versuchen") }
        XCTAssertEqual(s.ziel, .onboarding)
        a.setze("merkmal_setzen", .fehler("23514", "Dieses Merkmal ist schon gesetzt."))
        XCTAssertTrue(buehne.tippe("Erneut versuchen"))
        await erreicht("Tabs") { self.s.ziel == .tabs }
        XCTAssertEqual(neueHaptik, [.error, .error, .success])
        XCTAssertEqual(a.aufrufe("merkmal_setzen").count, 2)
    }

    /// "Überspringen" beim letzten Schritt geht wie bisher ohne Haken in die Tabs.
    func testLetztenSchrittUeberspringen() async {
        await freiwillig(.einstellungen)
        merke()
        XCTAssertTrue(buehne.tippe("Überspringen"))
        await erreicht("Tabs") { self.s.ziel == .tabs }
        XCTAssertEqual(neueHaptik, [])
        XCTAssertTrue(a.aufrufe("merkmal_setzen").isEmpty)
    }

    // MARK: Freigeschaltet

    /// Ohne Haken beim Mandat meldet es sich trotzdem, genau einmal: das Mandat uebersprungen, oder ein anderer Schritt ist der letzte.
    func testFreigeschaltetOhneMandat() async {
        let ohneMandat = Self.onboarding(bis: .notfallkontakt, freiwillig: [.mandat], ohne: [.mandat])
        for (fall, json, schritt, knopf) in [
            ("übersprungen", Self.onboarding(bis: .notfallkontakt, freiwillig: [.mandat]), OnboardingSchrittKey.mandat, "Überspringen"),
            ("Notfallkontakt zuletzt, Weiter", ohneMandat, .notfallkontakt, "Weiter"),
            ("Notfallkontakt zuletzt, Überspringen", ohneMandat, .notfallkontakt, "Überspringen"),
        ] {
            a.setze("mein_onboarding", json: json)
            a.setze("mein_profil", json: Beispiel.objekt("mein_profil") { $0["notfall_telefon"] = "0711 2" })
            buehne.zeige(OnboardingBildschirm().environment(s))
            await erreicht(fall) { self.steht(schritt) && self.frei(knopf) }
            merke()
            XCTAssertTrue(buehne.tippe(knopf))
            await erreicht(fall) { self.buehne.enthaelt(OnboardingLogik.freigeschaltetTitel) }
            await buehne.atme(0.5)
            XCTAssertEqual(neueHaptik, [.success], fall)
            XCTAssertEqual(neuGesagt, [OnboardingLogik.freigeschaltetTitel], fall)
            buehne.raeumeAb()
        }
    }

    // MARK: Ohne Schritte

    /// Eine Person ohne Schritte schickt die Datenbank nie. Das Thekengeraet hat keine Person und geht weiter in die Tabs.
    func testPersonOhneSchritte() async {
        for schritte in ["null", "[]", #"[{"schluessel": "neu", "pflicht": true, "erledigt": false}]"#] {
            a.setze("mein_onboarding", json: #"{"person_id": "00000000-0000-4000-a000-000000000012", "schritte": \#(schritte)}"#)
            inDerApp()
            await erreicht(schritte) { self.buehne.enthaelt("Das hat nicht geklappt") }
            XCTAssertEqual(s.ziel, .onboarding, schritte)
        }
        a.setze("mein_onboarding", json: #"{"person_id": null, "schritte": null}"#)
        XCTAssertTrue(buehne.tippe("Noch einmal"))
        await erreicht("Tabs") { self.s.ziel == .tabs }
    }

    // MARK: Waehrend gesendet wird

    /// Was jetzt getippt wuerde, ginge mit der Seite verloren. Und "Zurück" zeigte einen Schritt, aus dem die Antwort gleich wieder hinausfuehrt.
    func testWaehrendDesSendensStehtDerSchritt() async {
        for (knopf, rpc) in [("Weiter", "person_aendern"), ("Überspringen", "mein_onboarding")] {
            a.setze("mein_profil", json: Beispiel.objekt("mein_profil") { $0["notfall_telefon"] = "0711 2" })
            a.setze("person_aendern", .leer)
            stand(bis: .mandat)
            buehne.zeige(OnboardingBildschirm().environment(s))
            await erreicht("Mandat") { self.steht(.mandat) }
            XCTAssertTrue(buehne.tippe("Zurück"))
            await erreicht("Notfallkontakt") { self.steht(.notfallkontakt) && self.frei("Weiter") }
            await trageEin("5", "Telefon")
            let antwort = DispatchGroup()
            antwort.enter()
            a.setze(rpc, .sobald(antwort, Self.html, status: 502))
            XCTAssertTrue(buehne.tippe(knopf))
            await erreicht("\(knopf) laeuft") { !self.frei("Weiter") }
            XCTAssertNotNil(buehne.aktivesFeld, knopf)
            buehne.aktivesFeld?.insertText("9")
            await buehne.atme()
            XCTAssertTrue(buehne.enthaelt("0711 25"), "\(knopf): \(buehne.texte())")
            XCTAssertFalse(buehne.enthaelt("0711 259"), knopf)
            XCTAssertFalse(frei("Zurück"), knopf)
            antwort.leave()
            await erreicht("\(knopf) gescheitert") { self.frei("Zurück") && self.frei("Überspringen") }
            await trageEin("7", "Telefon")
            await erreicht("\(knopf): wieder frei") { self.buehne.enthaelt("0711 257") }
            buehne.raeumeAb()
        }
    }
}
