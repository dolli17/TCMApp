import Supabase
import XCTest
@testable import TCMuckensturm

/**
 * Der Kopf x-tcm-person (docs/umbau/20-apps.md, Abschnitt 3 und 4), wie
 * KopfTest und HandelnServerTest in apps/android:
 *
 * - Welche RPC den Kopf bekommt, steht im Vertrag (docs/native/app-api.json,
 *   Abschnitt kopf). Fehlt eine, handelt die App dort ungewollt fuer sich
 *   selbst; ist eine zu viel, schickt sie einen Kopf, den niemand liest.
 * - Auf dem Draht: jede RPC des Vertrags einmal ueber die Attrappe, mit
 *   einem gewaehlten Kind, und nachsehen, ob der Kopf mitgeht.
 * - Lehnt die Datenbank den Kopf ab, geht die App zurueck zu sich.
 */
@MainActor
final class KopfTests: XCTestCase {
    private var vertrag: [String: JSONWert] {
        let url = Bundle(for: Self.self).url(forResource: "app-api", withExtension: "json")!
        return Leser.objekt(Leser.parse(try! Data(contentsOf: url)))
    }

    private var kopfVertrag: [String: JSONWert] { Leser.objekt(vertrag["kopf"]) }
    private var wirkt: Set<String> { Set(Leser.textListe(kopfVertrag["wirkt"])) }
    private var alleRpcs: Set<String> { Set(Leser.objekt(vertrag["rpcs"]).keys) }

    // MARK: - Gegen den Vertrag

    func testKopfNameWieImVertrag() {
        XCTAssertEqual(Leser.text(kopfVertrag["name"]), IchLogik.handelnKopfName)
    }

    func testJedeRpcMitKopfAusDemVertrag() {
        let app = Handeln.kopfRpcs.union(Handeln.abrechnungRpcs).subtracting(Handeln.nichtImVertrag)
        XCTAssertEqual(wirkt.subtracting(app).sorted(), [], "Im Vertrag mit Kopf, in der App ohne")
        XCTAssertEqual(app.subtracting(wirkt).sorted(), [], "In der App mit Kopf, im Vertrag ohne")
    }

    /// mein_beitrag und meine_forderungen nehmen abrechnungKopf (auch fuer Personen, fuer die man zahlt).
    func testAbrechnungNimmtAbrechnungKopf() {
        XCTAssertEqual(Handeln.abrechnungRpcs, ["mein_beitrag", "meine_forderungen"])
        let satz = Leser.text(kopfVertrag["abrechnung"])
        for rpc in Handeln.abrechnungRpcs { XCTAssertTrue(satz.contains(rpc), rpc) }
        XCTAssertTrue(Handeln.kopfRpcs.isDisjoint(with: Handeln.abrechnungRpcs))
    }

    /// Was die App ohne Vertrag ruft, fehlt wirklich im Vertrag (PR: "Fehlt"). Seit Teil 23 (Z-e) ist die Liste leer.
    func testNichtImVertragFehltWirklich() {
        XCTAssertEqual(Handeln.nichtImVertrag, [])
        for rpc in Handeln.nichtImVertrag { XCTAssertFalse(alleRpcs.contains(rpc), "\(rpc) steht inzwischen im Vertrag") }
    }

    /// N-a: kinderzugang_pausieren laeuft ohne Kopf, die Person steht im Parameter (Teil 21, S2). Seit Teil 23 (Z-e) im Vertrag.
    func testKinderzugangPausierenOhneKopf() async {
        XCTAssertTrue(alleRpcs.contains("kinderzugang_pausieren"), "steht im Vertrag")
        XCTAssertFalse(wirkt.contains("kinderzugang_pausieren"), "im Vertrag ohne Kopf")
        XCTAssertFalse(Handeln.kopfRpcs.union(Handeln.abrechnungRpcs).contains("kinderzugang_pausieren"))
        let a = Attrappe()
        let ben = IchPerson(id: "ben", vorname: "Ben", nachname: "Meier", minderjaehrig: true, art: "vertretung")
        // Auch wenn Ben gewaehlt ist: kein Kopf, wie app-api-Regel fuer RPCs ohne "Kopf: ja"; die Person steht im Parameter.
        let d = Kontodaten(Rpc(client: a.client(), wahl: handeln("ben").stand))
        let an = await d.kinderzugangPausieren(ben, pausiert: true)
        XCTAssertEqual(an, .erfolg("Der Zugang von Ben ist pausiert."))
        XCTAssertNil(kopf(a, "kinderzugang_pausieren"))
        XCTAssertEqual(a.letzte("kinderzugang_pausieren")?["p_person_id"] as? String, "ben")
        XCTAssertEqual(a.letzte("kinderzugang_pausieren")?["p_pausiert"] as? Bool, true)
        XCTAssertEqual(Set(a.letzte("kinderzugang_pausieren")?.keys.map { $0 } ?? []), ["p_person_id", "p_pausiert"])
        let aus = await d.kinderzugangPausieren(ben, pausiert: false)
        XCTAssertEqual(aus, .erfolg("Ben kann sich wieder anmelden."))
        XCTAssertEqual(a.letzte("kinderzugang_pausieren")?["p_pausiert"] as? Bool, false)
    }

    /// Die Datenbank lehnt ab (etwa die eigene Person): der Satz der Datenbank, kein Erfolg.
    func testKinderzugangPausierenAbgelehnt() async {
        let a = Attrappe()
        a.setze("kinderzugang_pausieren", .fehler("42501", "Den eigenen Zugang pausiert der Elternteil."))
        let ben = IchPerson(id: "ben", vorname: "Ben", nachname: "Meier", minderjaehrig: true, art: "vertretung")
        let r = await Kontodaten(Rpc(client: a.client(), wahl: handeln("ben").stand)).kinderzugangPausieren(ben, pausiert: true)
        XCTAssertEqual(r, .fehler("Den eigenen Zugang pausiert der Elternteil."))
    }

    /// mandat_erteilen lehnt den Kopf ab: fuer Kinder zahlt der Elternteil ueber sein eigenes Mandat.
    func testMandatOhneKopf() {
        let mit = Handeln.kopfRpcs.union(Handeln.abrechnungRpcs)
        XCTAssertFalse(mit.contains("mandat_erteilen"))
        XCTAssertFalse(mit.contains("mein_mandat"))
    }

    // MARK: - Auf dem Draht

    /// Anna handelt fuer Ben (vertreten) und zahlt fuer Lena (nur Abrechnung).
    private let ich = testIch(id: "anna", vorname: "Anna", nachname: "Meier", weitere: [
        IchPerson(id: "ben", vorname: "Ben", nachname: "Meier", minderjaehrig: true, art: "vertretung"),
        IchPerson(id: "lena", vorname: "Lena", nachname: "Meier", art: "zahler"),
    ])

    private func handeln(_ fuer: String?) -> Handeln {
        let h = Handeln()
        h.ichSetzen(ich)
        if let fuer { h.waehlen(fuer) }
        return h
    }

    private func kopf(_ a: Attrappe, _ rpc: String) -> String? {
        a.aufrufe(rpc).last?.kopf.first { $0.key.lowercased() == IchLogik.handelnKopfName }?.value
    }

    /// Jede RPC des Vertrags (und die, die dort fehlen): Kopf genau dann, wenn der Vertrag oder die App (Handeln.kopfRpcs) ihn fuehrt.
    func testJedeRpcAufDemDraht() async {
        let a = Attrappe()
        let rpc = Rpc(client: a.client(), wahl: handeln("ben").stand)
        let rpcs = alleRpcs.union(Handeln.nichtImVertrag)
        XCTAssertGreaterThan(rpcs.count, 50)
        for name in rpcs.sorted() {
            try? await rpc.ausfuehren(name)
            // Was (noch) nicht im Vertrag steht, nimmt den Kopf nur, wenn die App es so fuehrt.
            let erwartet = wirkt.contains(name) || Handeln.kopfRpcs.union(Handeln.abrechnungRpcs).contains(name)
            XCTAssertEqual(kopf(a, name), erwartet ? "ben" : nil, name)
        }
    }

    func testEigenePersonOhneKopf() async throws {
        let a = Attrappe()
        let rpc = Rpc(client: a.client(), wahl: handeln(nil).stand)
        try await rpc.ausfuehren("meine_buchungen")
        try await rpc.ausfuehren("meine_forderungen")
        XCTAssertNil(kopf(a, "meine_buchungen"))
        XCTAssertNil(kopf(a, "meine_forderungen"))
    }

    func testFuerBenGehtDerKopfMit() async throws {
        let a = Attrappe()
        let rpc = Rpc(client: a.client(), wahl: handeln("ben").stand)
        for name in ["meine_buchungen", "mein_beitrag", "mandat_erteilen", "plaetze_aktiv", "meine_benachrichtigungen"] {
            try? await rpc.ausfuehren(name)
        }
        XCTAssertEqual(kopf(a, "meine_buchungen"), "ben")
        XCTAssertEqual(kopf(a, "mein_beitrag"), "ben")
        // TCM-97: plaetze_aktiv prueft die Mitgliedschaft der betroffenen Person und nimmt den Kopf.
        XCTAssertEqual(kopf(a, "plaetze_aktiv"), "ben")
        // Ohne Kopf: das Mandat gilt immer fuers angemeldete Konto, die Glocke liest nur die angemeldete Person.
        XCTAssertNil(kopf(a, "mandat_erteilen"))
        XCTAssertNil(kopf(a, "meine_benachrichtigungen"))
    }

    /// Fuer Lena zahlt Anna nur: der Kopf geht an die Abrechnung, nicht ans Handeln.
    func testFuerLenaNurDieAbrechnung() async throws {
        let a = Attrappe()
        let rpc = Rpc(client: a.client(), wahl: handeln("lena").stand)
        for name in ["meine_forderungen", "mein_beitrag", "meine_buchungen"] { try? await rpc.ausfuehren(name) }
        XCTAssertEqual(kopf(a, "meine_forderungen"), "lena")
        XCTAssertEqual(kopf(a, "mein_beitrag"), "lena")
        XCTAssertNil(kopf(a, "meine_buchungen"))
    }

    /// Ohne Wahl (Widgets, Push): nie ein Kopf.
    func testOhneWahlNieEinKopf() async throws {
        let a = Attrappe()
        try await Rpc(client: a.client()).ausfuehren("meine_buchungen")
        XCTAssertNil(kopf(a, "meine_buchungen"))
    }

    // MARK: - Abgelehnter Kopf

    func testAbgelehnterKopfFuehrtZurueck() async throws {
        let a = Attrappe()
        let h = handeln("ben")
        var neuGeladen = 0
        h.ichNeuLaden = { neuGeladen += 1 }
        a.setze("meine_buchungen", .fehler("42501", DbFehler.handelnAbgelehntText, status: 403))
        do {
            try await Rpc(client: a.client(), wahl: h.stand).ausfuehren("meine_buchungen")
            XCTFail("Der Aufruf muss scheitern")
        } catch let m as Meldung {
            XCTAssertEqual(m.text, DbFehler.handelnAbgelehntText)
        }
        XCTAssertEqual(h.handelndePerson?.id, "anna")
        XCTAssertNil(h.fuerAndere)
        XCTAssertEqual(h.abgelehntSatz, DbFehler.handelnAbgelehntText)
        XCTAssertEqual(neuGeladen, 1)
        // Der naechste Aufruf geht ohne Kopf.
        a.setze("meine_buchungen", json: "[]")
        try await Rpc(client: a.client(), wahl: h.stand).ausfuehren("meine_buchungen")
        XCTAssertNil(kopf(a, "meine_buchungen"))
    }

    /// Ein anderer 42501 ist kein abgelehnter Kopf: die Wahl bleibt.
    func testAndereBerechtigungBleibt() async {
        let a = Attrappe()
        let h = handeln("ben")
        a.setze("meine_buchungen", .fehler("42501", "permission denied", status: 403))
        try? await Rpc(client: a.client(), wahl: h.stand).ausfuehren("meine_buchungen")
        XCTAssertEqual(h.handelndePerson?.id, "ben")
        XCTAssertNil(h.abgelehntSatz)
    }

    /// Die Wahl wird je Geraet gemerkt und beim Abmelden vergessen; eine fremde Kennung wirkt nie.
    func testWahlGemerktUndVergessen() {
        final class Speicher: HandelnSpeicher, @unchecked Sendable {
            var wert: String?
            func lesen() -> String? { wert }
            func schreiben(_ id: String?) { wert = id }
        }
        let s = Speicher()
        let h = Handeln(speicher: s)
        h.ichSetzen(ich)
        h.waehlen("ben")
        XCTAssertEqual(s.wert, "ben")
        XCTAssertEqual(h.fuerAndere?.id, "ben")
        h.waehlen("fremd")
        XCTAssertEqual(h.handelndePerson?.id, "ben")
        h.zurueckZuMir()
        XCTAssertNil(s.wert)
        XCTAssertNil(h.fuerAndere)
        h.waehlen("ben")
        let neu = Handeln(speicher: s)
        neu.ichSetzen(ich)
        XCTAssertEqual(neu.fuerAndere?.id, "ben", "Nach dem Neustart gilt die gemerkte Wahl")
        neu.abmelden()
        XCTAssertNil(s.wert)
        // Eine gemerkte Kennung, die nicht mehr erlaubt ist, wirkt nicht.
        s.wert = "weg"
        let alt = Handeln(speicher: s)
        alt.ichSetzen(ich)
        XCTAssertEqual(alt.handelndePerson?.id, "anna")
        XCTAssertEqual(alt.kopf("meine_buchungen"), [:])
    }
}
