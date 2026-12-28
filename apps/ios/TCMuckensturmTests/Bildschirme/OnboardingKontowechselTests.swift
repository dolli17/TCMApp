import SwiftUI
import XCTest
@testable import TCMuckensturm

/**
 * Zwei Personen nehmen nacheinander auf demselben iPhone ihre Einladung an, erst Noah, dann Clara (KontowechselTest in
 * apps/android): Was Noah im Onboarding noch laufen hatte, trifft Claras Konto nicht.
 *
 * Beiden fehlen nur die Stammdaten. "Weiter" ruft dann der Reihe nach alles auf, was ein Schritt aufrufen kann, und
 * endet in den Tabs.
 */
final class OnboardingKontowechselTests: BildschirmTestfall {
    private var a: Attrappe!
    private var s: Sitzung!

    private nonisolated static let noah = "Bearer \(Beispiel.sitzung().accessToken)"
    private nonisolated static let clara = "Bearer clara"

    /// Noah steht bei seinen Stammdaten.
    private func noahImOnboarding() async {
        a = Attrappe()
        for rpc in ["ich", "mein_onboarding", "mein_profil", "onboarding_abschliessen"] { a.setze(rpc) { Self.antwort(rpc, $0) } }
        var nutzer: [String: Any] = [:]
        let sitzung = Beispiel.objekt("auth-token") {
            nutzer = $0["user"] as! [String: Any]
            (nutzer["id"], nutzer["email"]) = (UUID().uuidString, "clara@example.com")
            ($0["user"], $0["access_token"], $0["refresh_token"]) = (nutzer, "clara", "clara")
        }
        for pfad in ["token", "verify"] { a.setze("/auth/v1/\(pfad)", json: sitzung) }
        a.setze("/auth/v1/user", json: String(decoding: try! JSONSerialization.data(withJSONObject: nutzer), as: UTF8.self))
        s = a.sitzung()
        s.starten()
        buehne.zeige(StartAnsicht().environment(s))
        let fehlt = await buehne.warteAuf(["Noah", "Weiter"])
        XCTAssertEqual(fehlt, [])
    }

    private nonisolated static func antwort(_ rpc: String, _ anfrage: Attrappe.Anfrage) -> Attrappe.Antwort {
        switch rpc {
        case "ich": .json(Beispiel.objekt(rpc) { $0["onboarding_offen"] = true })
        case "mein_onboarding": .json(Beispiel.objekt("mein_onboarding-offen") {
            $0["schritte"] = [["schluessel": "stammdaten", "pflicht": true, "erledigt": false]]
        })
        case "mein_profil": .json(Beispiel.objekt(rpc) { if anfrage.kopf["Authorization"] == clara { $0["vorname"] = "Clara" } })
        case "onboarding_abschliessen": .json(#""2026-12-28T10:00:00+00:00""#)
        default: .leer
        }
    }

    /// Noah tippt "Weiter", und die Antwort auf `rpc` bleibt aus, bis der Test die Gruppe verlaesst. Clara bekommt ihre sofort.
    private func weiterBis(_ rpc: String) async -> DispatchGroup {
        let antwort = DispatchGroup()
        antwort.enter()
        a.setze(rpc) {
            guard $0.kopf["Authorization"] == Self.noah, case let .json(text, status) = Self.antwort(rpc, $0) else { return Self.antwort(rpc, $0) }
            return .sobald(antwort, text, status: status)
        }
        let vorher = aufrufe(Self.noah).count { $0 == rpc }
        XCTAssertTrue(buehne.tippe("Weiter"))
        await erreicht("\(rpc) unterwegs") { self.aufrufe(Self.noah).count { $0 == rpc } > vorher }
        return antwort
    }

    /// Wie `buehne.warte`, und der Test scheitert, wenn es nicht so weit kommt.
    private func erreicht(_ was: String, line: UInt = #line, _ bedingung: () -> Bool) async {
        let da = await buehne.warte(bis: bedingung)
        XCTAssertTrue(da, was, line: line)
    }

    private func aufrufe(_ zugang: String) -> [String] {
        a.anfragen.filter { $0.kopf["Authorization"] == zugang }.compactMap(\.rpc)
    }

    /// Clara ist da, erst jetzt kommt Noahs `antwort`. Sie steht trotzdem bei ihrem eigenen Schritt, und mit ihrem Zugang ging
    /// nur hinaus, was ihr eigener Start liest.
    private func pruefeClara(_ fall: String, nach antwort: DispatchGroup, line: UInt = #line) async {
        await erreicht("\(fall): Clara ist da", line: line) { self.s.ziel == .onboarding && self.s.passwort == nil }
        antwort.leave()
        // Noahs Seite blendet erst noch aus. Auch darauf erscheint nichts mehr.
        var meldung = false
        await erreicht("\(fall): Noahs Seite ist weg", line: line) {
            meldung = meldung || self.buehne.enthaelt("Keine Verbindung")
            return !self.buehne.enthaelt("Noah")
        }
        XCTAssertFalse(meldung, fall, line: line)
        await buehne.atme(0.5)
        XCTAssertEqual(
            aufrufe(Self.clara).sorted(), ["ich", "mein_onboarding", "mein_profil", "meine_merkmale", "meine_zustimmungen"], fall, line: line
        )
        XCTAssertEqual(s.ziel, .onboarding, fall, line: line)
        XCTAssertTrue(buehne.enthaelt("Clara"), "\(fall): \(buehne.texte())", line: line)
        XCTAssertFalse(buehne.enthaelt("Noah"), "\(fall): \(buehne.texte())", line: line)
        // Dass Noahs Knopf laedt, war vor Clara schon zu hoeren.
        XCTAssertEqual(angesagt.filter { $0 != "Wird geladen" }, [], fall, line: line)
        XCTAssertEqual(haptik, [], fall, line: line)
    }

    func testAbgemeldetWaehrendEinSchrittLaeuft() async {
        hoereMit()
        for rpc in ["onboarding_stammdaten_speichern", "mein_onboarding", "onboarding_abschliessen", "ich"] {
            await noahImOnboarding()
            let antwort = await weiterBis(rpc)
            XCTAssertTrue(buehne.tippe("Abmelden"))
            await erreicht("\(rpc): abgemeldet") { self.s.ziel == .anmelden }
            let absage = await s.anmelden(email: "clara@example.com", passwort: "geheim123")
            XCTAssertNil(absage)
            await pruefeClara(rpc, nach: antwort)
        }
    }

    private let link = URL(string: "tcmlokal://passwort-setzen?token_hash=abc123&type=invite")!

    /// Von Konto zu Konto ohne "Anmelden" dazwischen.
    private func claraPerLink() async {
        s.linkOeffnen(link)
        s.linkBestaetigen()
        await erreicht("Link eingeloest") { self.s.passwort == .bereit(konto: "clara@example.com") }
        let absage = await s.passwortSpeichern("neuesPasswort1")
        XCTAssertNil(absage)
        s.passwortSchliessen()
    }

    /// Auch dann beginnt Claras Onboarding von vorn, mit ihren Daten.
    func testLinkWaehrendEinSchrittLaeuft() async {
        hoereMit()
        await noahImOnboarding()
        let antwort = await weiterBis("mein_onboarding")
        await claraPerLink()
        await pruefeClara("Link", nach: antwort)
    }

    /// Das Widget loescht eine Sitzung, die es nicht mehr erneuern kann. Die App erfaehrt davon nichts, auch nicht als Abmeldung.
    func testLinkNachdemDieSitzungVerschwand() async throws {
        hoereMit()
        await noahImOnboarding()
        let antwort = await weiterBis("onboarding_stammdaten_speichern")
        try a.speicher.remove(key: Attrappe.speicherSchluessel)
        await claraPerLink()
        await pruefeClara("Ohne Sitzung", nach: antwort)
    }

    /// Solange Noah angemeldet ist, laeuft sein Schritt weiter, auch hinter der Rueckfrage zu einem Link.
    func testHinterDerRueckfrageLaeuftDerSchrittWeiter() async {
        await noahImOnboarding()
        let antwort = await weiterBis("onboarding_stammdaten_speichern")
        s.linkOeffnen(link)
        guard case .rueckfrage = s.passwort else { return XCTFail("Zustand: \(String(describing: s.passwort))") }
        await erreicht("Rueckfrage liegt darueber") { !self.buehne.enthaelt("Noah") }
        antwort.leave()
        await erreicht("Noahs Schritt laeuft zu Ende") { self.aufrufe(Self.noah).contains("onboarding_abschliessen") }
    }

    /// Mit dem Tipp auf "Abmelden" endet der Schritt, auch wenn die Abmeldung noch auf den Server wartet.
    func testAbmeldenBeendetDenSchrittBeimTipp() async {
        UserDefaults.standard.set("ab01", forKey: PushZentrale.markeSchluessel)
        addTeardownBlock {
            for schluessel in [PushZentrale.markeSchluessel, PushZentrale.moeglicheSchluessel] { UserDefaults.standard.removeObject(forKey: schluessel) }
        }
        await noahImOnboarding()
        let geraet = DispatchGroup()
        geraet.enter()
        a.setze("push_geraet_abmelden", .sobald(geraet, "true"))
        let antwort = await weiterBis("onboarding_stammdaten_speichern")
        XCTAssertTrue(buehne.tippe("Abmelden"))
        await erreicht("Abmelden wartet auf den Server") { self.aufrufe(Self.noah).contains("push_geraet_abmelden") }
        let bisher = aufrufe(Self.noah)
        antwort.leave()
        await buehne.atme(0.5)
        XCTAssertEqual(aufrufe(Self.noah), bisher, "Es geht nichts mehr hinaus.")
        geraet.leave()
        await erreicht("abgemeldet") { self.s.ziel == .anmelden }
    }
}
