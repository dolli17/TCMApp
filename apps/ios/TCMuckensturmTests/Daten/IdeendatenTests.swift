import Supabase
import XCTest
@testable import TCMuckensturm

/**
 * Ideendaten gegen die Attrappe: RPC-Namen, Parameter, Dekodierung und
 * Fehler. Die drei RPCs laufen nie mit dem Kopf x-tcm-person, auch wenn im
 * Konto ein Kind gewaehlt ist (app-api.md: "wirkt nicht").
 */
@MainActor
final class IdeendatenTests: XCTestCase {
    /// Je Test eine neue Attrappe (XCTest legt je Test eine eigene Instanz an).
    private let a = Attrappe()

    private func kopf(_ rpc: String) -> String? {
        a.aufrufe(rpc).last?.kopf.first { $0.key.lowercased() == IchLogik.handelnKopfName }?.value
    }

    func testIdeenLesen() async throws {
        let d = Ideendaten(client: a.client())
        let ideen = try await d.ideen(.beliebt)
        XCTAssertEqual(ideen.count, 3)
        XCTAssertEqual(a.letzte("ideen") as? [String: String], ["p_sortierung": "beliebt"])
        _ = try await d.ideen(.neu)
        XCTAssertEqual(a.letzte("ideen") as? [String: String], ["p_sortierung": "neu"])
    }

    func testIdeenFehlerWirdZumSatz() async {
        a.setze("ideen", .fehler("42501", "Bitte melde dich an."))
        do {
            _ = try await Ideendaten(client: a.client()).ideen(.beliebt)
            XCTFail("Der Aufruf muss scheitern")
        } catch {
            XCTAssertEqual((error as? Meldung)?.text, "Bitte melde dich an.")
        }
    }

    func testStimmeSetzen() async {
        let d = Ideendaten(client: a.client())
        a.setze("idee_stimme_setzen", json: "25")
        let r = await d.stimmeSetzen("c1", dafuer: true)
        XCTAssertEqual(r, .zahl(25))
        XCTAssertEqual(a.letzte("idee_stimme_setzen")?["p_id"] as? String, "c1")
        XCTAssertEqual(a.letzte("idee_stimme_setzen")?["p_dafuer"] as? Bool, true)
        _ = await d.stimmeSetzen("c1", dafuer: false)
        XCTAssertEqual(a.letzte("idee_stimme_setzen")?["p_dafuer"] as? Bool, false)
        a.setze("idee_stimme_setzen", .fehler("P0002", "Diese Idee gibt es nicht.", status: 500))
        let fehler = await d.stimmeSetzen("weg", dafuer: true)
        XCTAssertEqual(fehler, .fehler("Diese Idee gibt es nicht."))
    }

    func testAnlegenIdee() async {
        a.setze("rueckmeldung_anlegen", json: #""c0000000-0000-4000-8000-000000000009""#)
        let r = await Ideendaten(client: a.client()).anlegen(art: .idee, titel: "  Flutlicht  ", beschreibung: " Abends Licht. ", version: "0.6.0")
        XCTAssertEqual(r, .erfolg("Danke, deine Idee steht jetzt in der Liste."))
        XCTAssertEqual(a.letzte("rueckmeldung_anlegen") as? [String: String], [
            "p_art": "idee", "p_titel": "Flutlicht", "p_beschreibung": "Abends Licht.", "p_plattform": "ios", "p_version": "0.6.0",
        ])
    }

    /// Ohne Beschreibung und ohne Version fehlen die Parameter, statt null zu sein.
    func testAnlegenFehlerOhneOptionale() async {
        let r = await Ideendaten(client: a.client()).anlegen(art: .fehler, titel: "Absturz", beschreibung: "  ", version: nil)
        XCTAssertEqual(r, .erfolg("Danke, dein Fehler ist beim Vorstand angekommen."))
        XCTAssertEqual(a.letzte("rueckmeldung_anlegen") as? [String: String], ["p_art": "fehler", "p_titel": "Absturz", "p_plattform": "ios"])
    }

    /// Die Version kommt aus der App (CFBundleShortVersionString).
    func testVersionDerApp() {
        XCTAssertEqual(Ideendaten.appVersion, Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String)
        XCTAssertNotNil(Ideendaten.appVersion)
    }

    /// Der Satz der Datenbank kommt unveraendert an (translateDbError).
    func testAnlegenAbgelehnt() async {
        let satz = "Du hast in den letzten 24 Stunden schon 5 Ideen oder Fehler gemeldet. Bitte versuche es später noch einmal."
        a.setze("rueckmeldung_anlegen", .fehler("23514", satz))
        let r = await Ideendaten(client: a.client()).anlegen(art: .idee, titel: "Noch eine", beschreibung: "")
        XCTAssertEqual(r, .fehler(satz))
    }

    /// Auch aus einem Rpc mit gewaehltem Kind: kein Kopf.
    func testNieMitKopf() async throws {
        let ich = testIch(id: "anna", vorname: "Anna", nachname: "Meier", weitere: [
            IchPerson(id: "ben", vorname: "Ben", nachname: "Meier", minderjaehrig: true, art: "vertretung"),
        ])
        let fest = Handeln.fest(ich, "ben")
        let d = Ideendaten(Rpc(client: a.client(), wahl: fest.stand))
        a.setze("idee_stimme_setzen", json: "1")
        _ = try await d.ideen(.beliebt)
        _ = await d.stimmeSetzen("c1", dafuer: true)
        _ = await d.anlegen(art: .idee, titel: "Titel", beschreibung: "")
        for rpc in ["ideen", "idee_stimme_setzen", "rueckmeldung_anlegen"] {
            XCTAssertEqual(a.aufrufe(rpc).count, 1, rpc)
            XCTAssertNil(kopf(rpc), rpc)
        }
    }
}
