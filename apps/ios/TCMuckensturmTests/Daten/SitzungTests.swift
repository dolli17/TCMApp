import Supabase
import XCTest
@testable import TCMuckensturm

/**
 * Die Weiche (App/Sitzung.swift) gegen die Attrappe: wohin der Start fuehrt,
 * was eine abgelaufene Sitzung tut, An- und Abmelden und der Passwortlink.
 */
@MainActor
final class SitzungTests: XCTestCase {
    private var a: Attrappe!

    override func setUp() async throws {
        a = Attrappe()
        markenVergessen()
    }

    override func tearDown() async throws { markenVergessen() }

    private func markenVergessen() {
        for schluessel in [PushZentrale.markeSchluessel, PushZentrale.moeglicheSchluessel] { UserDefaults.standard.removeObject(forKey: schluessel) }
    }

    private func gestartet(_ anmeldung: Attrappe.Anmeldung = .gueltig) async -> Sitzung {
        let s = a.sitzung(anmeldung)
        XCTAssertEqual(s.ziel, .laden)
        s.starten()
        await warte { s.ziel != .laden }
        return s
    }

    private func zugang(_ zugang: Bool, grund: String? = nil, onboarding: Bool = false) {
        let g = grund.map { "\"\($0)\"" } ?? "null"
        a.setze("ich", json: #"{"zugang":\#(zugang),"grund":\#(g),"onboarding_offen":\#(onboarding),"person":{"id":"e2e00000-0000-4000-8000-000000000002","vorname":"Noah","nachname":"Brandt"}}"#)
    }

    // MARK: - Start

    func testOhneSitzungZurAnmeldung() async {
        let s = await gestartet(.keine)
        XCTAssertEqual(s.ziel, .anmelden)
        XCTAssertTrue(a.anfragen.isEmpty, "Ohne Sitzung geht nichts ins Netz")
    }

    func testMitZugangInDieTabs() async {
        let s = await gestartet()
        XCTAssertEqual(s.ziel, .tabs)
        XCTAssertEqual(a.aufrufe("ich").count, 1)
        XCTAssertEqual(a.aufrufe("ich").first?.kopf["Authorization"], "Bearer \(Beispiel.sitzung().accessToken)")
    }

    func testOffenesOnboarding() async {
        zugang(true, onboarding: true)
        let s = await gestartet()
        XCTAssertEqual(s.ziel, .onboarding)
        s.onboardingVerlassen()
        XCTAssertEqual(s.ziel, .tabs)
        // Aus den Tabs heraus tut der Aufruf nichts.
        s.onboardingVerlassen()
        XCTAssertEqual(s.ziel, .tabs)
    }

    /// TCM-114: in ich() stand noch das offene Onboarding; beim Verlassen laedt die Sitzung es neu.
    func testOnboardingVerlassenLaedtIchNeu() async {
        zugang(true, onboarding: true)
        let s = await gestartet()
        a.setze("ich", json: Beispiel.text("ich")!)
        s.onboardingVerlassen()
        XCTAssertEqual(s.ziel, .tabs)
        let neu = await warte { s.ich?.onboardingOffen == false }
        XCTAssertTrue(neu)
        XCTAssertEqual(s.ich?.mitglied, true)
        XCTAssertEqual(s.ziel, .tabs)
    }

    /// Kein Zugang: der Hinweis bleibt stehen, die Sitzung ist trotzdem weg.
    func testKeinZugangMeldetAb() async {
        zugang(false, grund: "geloescht")
        let s = await gestartet()
        XCTAssertEqual(s.ziel, .keinZugang(ZugangsGrund(wert: "geloescht")))
        await warte { self.a.speicher.istLeer }
        XCTAssertTrue(a.speicher.istLeer, "Der naechste Start beginnt bei der Anmeldung")
        await warte(hoechstens: 0.3) { false }
        XCTAssertEqual(s.ziel, .keinZugang(ZugangsGrund(wert: "geloescht")), "Das Abmelden verdraengt den Hinweis nicht")
        s.zurAnmeldung()
        XCTAssertEqual(s.ziel, .anmelden)
    }

    /// Faellt ich() aus (Netz, Serverfehler), sperrt die App niemanden aus.
    func testZugangNichtLesbar() async {
        a.setze("ich", .netzfehler(.notConnectedToInternet))
        var s = await gestartet()
        XCTAssertEqual(s.ziel, .tabs)
        a = Attrappe()
        a.setze("ich", .fehler("P0001", "Kaputt.", status: 500))
        s = await gestartet()
        XCTAssertEqual(s.ziel, .tabs)
    }

    // MARK: - Abgelaufene Sitzung

    func testAbgelaufeneSitzungWirdErneuert() async throws {
        let s = await gestartet(.abgelaufen)
        XCTAssertEqual(s.ziel, .tabs)
        let erneuern = try XCTUnwrap(a.anfragen.first { $0.pfad == "/auth/v1/token" })
        XCTAssertEqual(erneuern.abfrage, "grant_type=refresh_token")
        let erste = try XCTUnwrap(a.anfragen.firstIndex { $0.pfad == "/auth/v1/token" })
        let frage = try XCTUnwrap(a.anfragen.firstIndex { $0.rpc == "ich" })
        XCTAssertLessThan(erste, frage, "Erst erneuern, dann fragen")
    }

    /// Das Refresh-Token gilt nicht mehr (widerrufen, schon benutzt): zurueck zur Anmeldung, Sitzung geloescht.
    func testAbgelaufeneSitzungOhneErneuerung() async {
        // Nachgebaut nach GoTrue; supabase-swift loescht die Sitzung nur bei diesen Codes.
        a.setze("/auth/v1/token", .authFehler("refresh_token_not_found", "Invalid Refresh Token: Refresh Token Not Found", status: 400))
        let s = await gestartet(.abgelaufen)
        let da = await warte { s.ziel == .anmelden }
        XCTAssertTrue(da, "Ziel: \(s.ziel)")
        XCTAssertTrue(a.speicher.istLeer)
        XCTAssertTrue(a.aufrufe("ich").isEmpty, "Ohne gueltige Sitzung wird nicht gefragt")
    }

    /**
     * Lehnt der Server das Erneuern aus einem anderen Grund ab (Stoerung, 500,
     * oder "validation_failed" bei einem verstuemmelten Token),
     * behaelt supabase-swift die Sitzung. Die Weiche oeffnet dann wie ohne Netz
     * die Tabs; dort scheitern die Abfragen mit ihrem Satz.
     */
    func testErneuerungGestoert() async {
        for antwort in [
            Attrappe.Antwort.authFehler("validation_failed", "Refresh token is not valid", status: 400),
            .authFehler("unexpected_failure", "Database error", status: 500),
        ] {
            a = Attrappe()
            a.setze("/auth/v1/token", antwort)
            let s = await gestartet(.abgelaufen)
            await warte(hoechstens: 0.3) { false }
            XCTAssertEqual(s.ziel, .tabs)
            XCTAssertFalse(a.speicher.istLeer)
            XCTAssertTrue(a.aufrufe("ich").isEmpty)
        }
    }

    /// Abgelaufen und kein Netz: die Sitzung bleibt, die App oeffnet die Tabs (dort steht dann der Verbindungsfehler).
    func testAbgelaufeneSitzungOhneNetz() async {
        a.netzAus()
        let s = await gestartet(.abgelaufen)
        await warte(hoechstens: 0.5) { false }
        XCTAssertEqual(s.ziel, .tabs)
        XCTAssertFalse(a.speicher.istLeer, "Ohne Netz wird niemand abgemeldet")
    }

    // MARK: - An- und Abmelden

    func testAnmelden() async throws {
        let s = await gestartet(.keine)
        let fehler = await s.anmelden(email: "  noah@example.org ", passwort: "geheim123")
        XCTAssertNil(fehler)
        let da = await warte { s.ziel == .tabs }
        XCTAssertTrue(da, "Ziel: \(s.ziel)")
        XCTAssertFalse(s.anmeldungLaeuft)
        let anfrage = try XCTUnwrap(a.anfragen.first { $0.pfad == "/auth/v1/token" })
        XCTAssertEqual(anfrage.abfrage, "grant_type=password")
        XCTAssertEqual(anfrage.text("email"), "noah@example.org")
        XCTAssertEqual(anfrage.text("password"), "geheim123")
        XCTAssertEqual(anfrage.kopf["X-Supabase-Api-Version"], "2024-01-01", "Danach richtet sich die Form der Auth-Fehler")
        XCTAssertFalse(a.speicher.istLeer)
    }

    func testAnmeldenScheitert() async {
        let s = await gestartet(.keine)
        // Aufgezeichnet: falsches Passwort.
        a.setze("/auth/v1/token", .authFehler("invalid_credentials", "Invalid login credentials", status: 400))
        var fehler = await s.anmelden(email: "noah@example.org", passwort: "falsch")
        XCTAssertEqual(fehler, Absage(text: Anmeldefehler.anmeldedatenFalsch, ohneAntwort: false))
        XCTAssertFalse(s.anmeldungLaeuft)
        a.setze("/auth/v1/token", .netzfehler(.notConnectedToInternet))
        fehler = await s.anmelden(email: "noah@example.org", passwort: "geheim123")
        XCTAssertEqual(fehler, Absage(text: Anmeldefehler.verbindung, ohneAntwort: true))
        a.setze("/auth/v1/token", .authFehler("over_request_rate_limit", "Too many requests", status: 429))
        fehler = await s.anmelden(email: "noah@example.org", passwort: "geheim123")
        XCTAssertEqual(fehler, Absage(text: Anmeldefehler.zuVieleVersuche, ohneAntwort: false))
        XCTAssertEqual(s.ziel, .anmelden)
        XCTAssertTrue(a.speicher.istLeer)
    }

    /// Abmelden entfernt erst die Push-Marke (solange die Sitzung gilt), dann die Sitzung.
    func testAbmelden() async throws {
        UserDefaults.standard.set("ab01", forKey: PushZentrale.markeSchluessel)
        a.setze("push_geraet_abmelden", json: "true")
        let s = await gestartet()
        await s.abmelden()
        let da = await warte { s.ziel == .anmelden }
        XCTAssertTrue(da, "Ziel: \(s.ziel)")
        XCTAssertTrue(a.speicher.istLeer)
        XCTAssertEqual(a.letzte("push_geraet_abmelden") as? [String: String], ["p_token": "ab01"])
        XCTAssertEqual(a.aufrufe("push_geraet_abmelden").first?.kopf["Authorization"], "Bearer \(Beispiel.sitzung().accessToken)")
        XCTAssertNil(UserDefaults.standard.string(forKey: PushZentrale.markeSchluessel))
        XCTAssertEqual(UserDefaults.standard.stringArray(forKey: PushZentrale.moeglicheSchluessel), [])
        let marke = try XCTUnwrap(a.anfragen.firstIndex { $0.rpc == "push_geraet_abmelden" })
        let logout = try XCTUnwrap(a.anfragen.firstIndex { $0.pfad == "/auth/v1/logout" })
        XCTAssertLessThan(marke, logout)
    }

    /// Ohne Netz ist man trotzdem abgemeldet.
    func testAbmeldenOhneNetz() async {
        let s = await gestartet()
        a.netzAus()
        await s.abmelden()
        let da = await warte { s.ziel == .anmelden }
        XCTAssertTrue(da, "Ziel: \(s.ziel)")
        XCTAssertTrue(a.speicher.istLeer)
    }

    /// Das Widget hat die Sitzung geloescht, die es nicht mehr erneuern konnte. Dann meldet supabase-swift keine Abmeldung.
    func testAbmeldenOhneGespeicherteSitzung() async throws {
        for uebergang in [true, false] {
            for offen in [true, false] {
                a = Attrappe()
                zugang(true, onboarding: offen)
                let s = await gestartet()
                XCTAssertEqual(s.ziel, offen ? .onboarding : .tabs)
                try a.speicher.remove(key: Attrappe.speicherSchluessel)
                await s.abmelden(uebergang: uebergang)
                XCTAssertEqual(s.ziel, .anmelden)
                XCTAssertFalse(s.abmeldenBlende)
                XCTAssertNil(s.ich)
            }
        }
    }

    /// Waehrend "Kein Zugang" noch das Geraet abmeldet, loescht das Widget die Sitzung. Faellt beim naechsten Mitglied das
    /// erste ich() aus, gilt dort nicht die alte Antwort: Es saehe sonst "Mitglied werden".
    func testKeinZugangOhneGespeicherteSitzung() async throws {
        UserDefaults.standard.set("ab01", forKey: PushZentrale.markeSchluessel)
        let geraet = DispatchGroup()
        geraet.enter()
        a.setze("push_geraet_abmelden", .sobald(geraet, "true"))
        zugang(false, grund: "geloescht")
        let s = await gestartet()
        let gefragt = await warte { !self.a.aufrufe("push_geraet_abmelden").isEmpty }
        XCTAssertTrue(gefragt)
        XCTAssertEqual(s.ich?.mitglied, false)
        try a.speicher.remove(key: Attrappe.speicherSchluessel)
        geraet.leave()
        s.zurAnmeldung()
        a.setze("/auth/v1/token", json: Beispiel.anmeldung("clara"))
        a.setze("ich", .netzfehler(.timedOut))
        let absage = await s.anmelden(email: "clara@example.com", passwort: "geheim123")
        XCTAssertNil(absage)
        let da = await warte { s.ziel == .tabs }
        XCTAssertTrue(da, "Ziel: \(s.ziel)")
        XCTAssertNil(s.ich)
    }

    // MARK: - Passwort

    func testPasswortLinkAnfordern() async throws {
        let s = a.sitzung(.keine)
        var fehler = await s.passwortLinkAnfordern(email: " noah@example.org ")
        XCTAssertNil(fehler)
        let anfrage = try XCTUnwrap(a.anfragen.first { $0.pfad == "/auth/v1/recover" })
        XCTAssertEqual(anfrage.text("email"), "noah@example.org")
        XCTAssertTrue(anfrage.abfrage.contains("redirect_to="), anfrage.abfrage)
        XCTAssertTrue(anfrage.abfrage.contains("passwort-setzen"), anfrage.abfrage)
        // Kein Netz: sonst wartet jemand auf eine Mail, die nie verschickt wurde.
        a.setze("/auth/v1/recover", .netzfehler(.notConnectedToInternet))
        fehler = await s.passwortLinkAnfordern(email: "noah@example.org")
        XCTAssertNotNil(fehler)
        // "Zu viele Versuche" verraet, dass es die Adresse gibt - also keine Meldung.
        a.setze("/auth/v1/recover", .authFehler("over_email_send_rate_limit", "Email rate limit exceeded", status: 429))
        fehler = await s.passwortLinkAnfordern(email: "noah@example.org")
        XCTAssertNil(fehler)
    }

    /// Ein Proxy sperrt oder stolpert und schickt HTML: Auth hat nicht geantwortet. Dieselben Codes als JSON sind sein Nein.
    func testHtmlStattAuth() async {
        let (ohne, s) = (a.sitzung(.keine), a.sitzung())
        func alle(_ antwort: Attrappe.Antwort) async -> [Absage?] {
            for pfad in ["token", "recover", "user"] { a.setze("/auth/v1/\(pfad)", antwort) }
            return await [
                ohne.anmelden(email: "noah@example.org", passwort: "geheim123"),
                ohne.passwortLinkAnfordern(email: "noah@example.org"),
                s.passwortSpeichern("neuesPasswort1"),
            ]
        }
        let html = "<html><body><h1>Forbidden</h1></body></html>"
        for (status, text) in [(403, Anmeldefehler.verbindung), (500, Anmeldefehler.server)] {
            let offen = await alle(.json(html, status: status))
            XCTAssertEqual(offen, Array(repeating: Absage(text: text, ohneAntwort: true), count: 3), "HTML \(status)")
        }
        var nein = await alle(.authFehler("unexpected_failure", "x", status: 403))
        XCTAssertEqual(nein, [
            Absage(text: Anmeldefehler.anmeldedatenFalsch, ohneAntwort: false),
            nil, // Verraet nicht, dass es die Adresse gibt.
            Absage(text: "Das Passwort ließ sich nicht speichern. Bitte versuche es erneut.", ohneAntwort: false),
        ])
        nein = await alle(.authFehler("unexpected_failure", "x", status: 500))
        XCTAssertEqual(nein, Array(repeating: Absage(text: Anmeldefehler.server, ohneAntwort: false), count: 3))
    }

    private let link = URL(string: "tcmlokal://passwort-setzen?token_hash=abc123&type=recovery")!

    func testFremderLink() {
        let s = a.sitzung(.keine)
        XCTAssertFalse(s.linkOeffnen(URL(string: "https://example.org/irgendwas")!))
        XCTAssertNil(s.passwort)
    }

    func testPasswortLinkEinloesen() async throws {
        let s = await gestartet(.keine)
        XCTAssertTrue(s.linkOeffnen(link))
        XCTAssertEqual(s.passwort, .laden)
        await warte { s.passwort != .laden }
        XCTAssertEqual(s.passwort, .bereit(konto: Beispiel.sitzung().user.email))
        let anfrage = try XCTUnwrap(a.anfragen.first { $0.pfad == "/auth/v1/verify" })
        XCTAssertEqual(anfrage.text("token_hash"), "abc123")
        XCTAssertEqual(anfrage.text("type"), "recovery")

        var fehler = await s.passwortSpeichern("neuesPasswort1")
        XCTAssertNil(fehler)
        let speichern = try XCTUnwrap(a.anfragen.last { $0.pfad == "/auth/v1/user" })
        XCTAssertEqual(speichern.methode, "PUT")
        XCTAssertEqual(speichern.text("password"), "neuesPasswort1")
        a.setze("/auth/v1/user", .authFehler("same_password", "New password should be different from the old password.", status: 422))
        fehler = await s.passwortSpeichern("neuesPasswort1")
        XCTAssertNotNil(fehler)
        XCTAssertFalse(fehler?.text.contains("should be") ?? true, "Kein englischer Rohtext: \(fehler?.text ?? "")")

        s.passwortSchliessen()
        XCTAssertNil(s.passwort)
    }

    func testEinladungslink() async throws {
        let s = await gestartet(.keine)
        XCTAssertTrue(s.linkOeffnen(URL(string: "tcmlokal://passwort-setzen?token_hash=xyz&type=invite")!))
        await warte { s.passwort != .laden }
        let anfrage = try XCTUnwrap(a.anfragen.first { $0.pfad == "/auth/v1/verify" })
        XCTAssertEqual(anfrage.text("type"), "invite")
    }

    /// Aufgezeichnet: ein verbrauchter oder abgelaufener Link.
    func testVerbrauchterLink() async {
        a.setze("/auth/v1/verify", .authFehler("otp_expired", "Email link is invalid or has expired", status: 403))
        let s = await gestartet(.keine)
        s.linkOeffnen(link)
        await warte { s.passwort != .laden }
        guard case let .fehler(text) = s.passwort else { return XCTFail("Zustand: \(String(describing: s.passwort))") }
        XCTAssertFalse(text.isEmpty)
        XCTAssertFalse(text.contains("invalid"), "Kein englischer Rohtext: \(text)")
    }

    func testLinkOhneToken() {
        let s = a.sitzung(.keine)
        XCTAssertTrue(s.linkOeffnen(URL(string: "tcmlokal://passwort-setzen")!))
        guard case .fehler = s.passwort else { return XCTFail("Zustand: \(String(describing: s.passwort))") }
        XCTAssertTrue(a.anfragen.isEmpty)
    }

    /// Angemeldet und ein Link kommt: erst fragen, dann abmelden und einloesen - nie zwei Konten zugleich.
    func testLinkWaehrendAngemeldet() async throws {
        let s = await gestartet()
        XCTAssertTrue(s.linkOeffnen(link))
        XCTAssertEqual(s.passwort, .rueckfrage(email: Beispiel.sitzung().user.email))
        XCTAssertTrue(a.anfragen.filter { $0.pfad == "/auth/v1/verify" }.isEmpty)
        // Abbrechen: alles bleibt.
        s.passwortSchliessen()
        XCTAssertNil(s.passwort)
        XCTAssertFalse(a.speicher.istLeer)

        s.linkOeffnen(link)
        s.linkBestaetigen()
        XCTAssertEqual(s.passwort, .laden)
        await warte { s.passwort != .laden }
        XCTAssertEqual(s.passwort, .bereit(konto: Beispiel.sitzung().user.email))
        let logout = try XCTUnwrap(a.anfragen.firstIndex { $0.pfad == "/auth/v1/logout" })
        let verify = try XCTUnwrap(a.anfragen.firstIndex { $0.pfad == "/auth/v1/verify" })
        XCTAssertLessThan(logout, verify)
    }

    // MARK: - Ohne neues Passwort nicht in die App (TCM-115)

    private func bereit(_ s: Sitzung) -> Bool { if case .bereit = s.passwort { true } else { false } }

    /// Der Link hat angemeldet, aber niemand setzt ein Passwort: Zurueck meldet ab.
    func testLinkOhneNeuesPasswortMeldetAb() async {
        let s = await gestartet(.keine)
        s.linkOeffnen(link)
        await warte { self.bereit(s) }
        XCTAssertFalse(a.speicher.istLeer)
        s.passwortSchliessen()
        let zu = await warte { s.passwort == nil }
        XCTAssertTrue(zu)
        XCTAssertEqual(s.ziel, .anmelden)
        XCTAssertTrue(a.speicher.istLeer, "Die Sitzung aus dem Link ist beendet")
        await warte(hoechstens: 0.3) { false }
        XCTAssertEqual(s.ziel, .anmelden)
    }

    /// Mit neuem Passwort geht es weiter in die App.
    func testLinkMitNeuemPasswortFuehrtInDieApp() async {
        let s = await gestartet(.keine)
        s.linkOeffnen(link)
        await warte { self.bereit(s) }
        let fehler = await s.passwortSpeichern("neuesPasswort1")
        XCTAssertNil(fehler)
        s.passwortSchliessen()
        XCTAssertNil(s.passwort)
        let da = await warte { s.ziel == .tabs }
        XCTAssertTrue(da, "Ziel: \(s.ziel)")
        XCTAssertFalse(a.speicher.istLeer)
    }

    /// App beendet, bevor das Passwort stand: der naechste Start fragt wieder danach, statt Home zu zeigen.
    func testNeustartOhneNeuesPasswort() async {
        let s = await gestartet(.keine)
        s.linkOeffnen(link)
        await warte { self.bereit(s) }
        let neu = await gestartet()
        await warte { neu.passwort != nil }
        XCTAssertEqual(neu.passwort, .bereit(konto: Beispiel.sitzung().user.email))
        let fehler = await neu.passwortSpeichern("neuesPasswort1")
        XCTAssertNil(fehler)
    }

    /// Nach einer Anmeldung mit Passwort ist der alte Link vergessen.
    func testAnmeldenNachAbgebrochenemLink() async {
        let s = await gestartet(.keine)
        s.linkOeffnen(link)
        await warte { self.bereit(s) }
        s.passwortSchliessen()
        await warte { s.passwort == nil }
        let fehler = await s.anmelden(email: "noah@example.org", passwort: "geheim123")
        XCTAssertNil(fehler)
        let da = await warte { s.ziel == .tabs }
        XCTAssertTrue(da)
        XCTAssertNil(s.passwort)
    }

    /// Die alte Abmeldung haengt am Server, derweil kommt ein neuer Link: sie darf dessen Sperre nicht loesen.
    func testSpaeteAbmeldungLoestNeuenLinkNicht() async {
        let s = await gestartet(.keine)
        s.linkOeffnen(link)
        await warte { self.bereit(s) }
        a.setze("/auth/v1/logout", .spaeter("", status: 204, nach: 0.6))
        s.passwortSchliessen()
        await warte { self.a.speicher.istLeer }
        s.linkOeffnen(link)
        await warte { self.bereit(s) }
        await warte(hoechstens: 1) { false }
        XCTAssertTrue(bereit(s), "Zustand: \(String(describing: s.passwort))")
        XCTAssertTrue(a.speicher.linkOffen)
        s.passwortSchliessen()
        await warte { s.passwort == nil }
        XCTAssertEqual(s.ziel, .anmelden)
        XCTAssertTrue(a.speicher.istLeer)
    }

    /// Ein alter Link scheitert, waehrend der neue noch laeuft: die Sperre gehoert dem neuen.
    func testAlterFehlschlagLoestNeuenLinkNicht() async {
        let s = await gestartet(.keine)
        let token = Beispiel.text("auth-token")!
        a.setze("/auth/v1/verify") { anfrage in
            anfrage.text("token_hash") == "alt"
                ? .spaeter(#"{"code":"otp_expired","message":"Email link is invalid or has expired"}"#, status: 403, nach: 0.3)
                : .spaeter(token, nach: 0.8)
        }
        s.linkOeffnen(URL(string: "tcmlokal://passwort-setzen?token_hash=alt&type=recovery")!)
        await warte { self.a.anfragen.contains { $0.pfad.hasSuffix("/verify") } }
        s.linkOeffnen(link)
        await warte { self.bereit(s) }
        XCTAssertTrue(bereit(s), "Zustand: \(String(describing: s.passwort))")
        XCTAssertTrue(a.speicher.linkOffen)
    }

    /// Wer normal angemeldet ist und einen kaputten Link schliesst, bleibt angemeldet.
    func testKaputterLinkMeldetNichtAb() async {
        let s = await gestartet()
        s.linkOeffnen(URL(string: "tcmlokal://passwort-setzen?error=access_denied")!)
        guard case .fehler = s.passwort else { return XCTFail("Zustand: \(String(describing: s.passwort))") }
        s.passwortSchliessen()
        XCTAssertNil(s.passwort)
        await warte(hoechstens: 0.3) { false }
        XCTAssertEqual(s.ziel, .tabs)
        XCTAssertFalse(a.speicher.istLeer)
    }

    private let neu = URL(string: "tcmlokal://passwort-setzen?token_hash=neu&type=recovery")!
    private let alt = URL(string: "tcmlokal://passwort-setzen?token_hash=alt&type=recovery")!

    /// verify antwortet je Link mit einem eigenen Konto: <token_hash>@example.org.
    private func kontoJeLink(altNach: Double = 0) {
        let token = Beispiel.text("auth-token")!
        let email = Beispiel.sitzung().user.email!
        a.setze("/auth/v1/verify") { anfrage in
            let hash = anfrage.text("token_hash") ?? ""
            let text = token.replacingOccurrences(of: email, with: "\(hash)@example.org")
            return hash == "alt" && altNach > 0 ? .spaeter(text, nach: altNach) : .json(text)
        }
    }

    /// App geloescht und neu installiert: UserDefaults ist leer, der Schluesselbund bleibt. Auch dann fragt der Start nach dem Passwort.
    func testNeuinstallationOhneNeuesPasswort() async {
        let s = await gestartet(.keine)
        s.linkOeffnen(link)
        await warte { self.bereit(s) }
        UserDefaults.standard.removePersistentDomain(forName: Bundle.main.bundleIdentifier!)
        let neu = await gestartet(.keine)
        await warte(hoechstens: 2) { self.bereit(neu) }
        XCTAssertEqual(neu.passwort, .bereit(konto: Beispiel.sitzung().user.email))
        neu.passwortSchliessen()
        await warte { neu.passwort == nil }
        XCTAssertEqual(neu.ziel, .anmelden)
        XCTAssertTrue(a.speicher.istLeer)
        XCTAssertFalse(a.speicher.linkOffen)
    }

    /// Laesst sich die Sperre nicht ablegen, wird der Link nicht eingeloest.
    func testOhneSperreKeinEinloesen() async {
        let s = Sitzung(umgebung: Attrappe.umgebung, client: a.client(.keine), ablage: KaputteAblage())
        s.starten()
        s.linkOeffnen(link)
        await warte { if case .fehler = s.passwort { true } else { false } }
        guard case .fehler = s.passwort else { return XCTFail("Zustand: \(String(describing: s.passwort))") }
        XCTAssertEqual(a.eingeloest, [])
        XCTAssertTrue(a.speicher.istLeer)
    }

    /// "Fortfahren" ist getippt, waehrend des Abmeldens kommt ein zweiter Link: nur der zweite wird eingeloest.
    func testZweiterLinkWaehrendDesAbmeldens() async {
        let s = await gestartet()
        kontoJeLink()
        a.setze("/auth/v1/logout", .spaeter("", status: 204, nach: 0.6))
        s.linkOeffnen(alt)
        s.linkBestaetigen()
        await warte { self.a.anfragen.contains { $0.pfad == "/auth/v1/logout" } }
        s.linkOeffnen(neu)
        await warte { self.bereit(s) }
        await warte(hoechstens: 1.5) { false }
        XCTAssertEqual(a.eingeloest, ["neu"])
        XCTAssertEqual(s.passwort, .bereit(konto: "neu@example.org"))
        XCTAssertEqual(s.client.auth.currentUser?.email, "neu@example.org")
        XCTAssertTrue(a.speicher.linkOffen)
    }

    /// Der alte Link ist schon unterwegs und antwortet nach dem neuen: seine Sitzung darf nicht gewinnen.
    func testAlteAntwortUeberschreibtNeuenLinkNicht() async {
        let s = await gestartet(.keine)
        kontoJeLink(altNach: 0.8)
        s.linkOeffnen(alt)
        await warte { self.a.eingeloest == ["alt"] }
        s.linkOeffnen(neu)
        await warte { self.bereit(s) }
        await warte(hoechstens: 1.5) { false }
        XCTAssertEqual(s.passwort, .bereit(konto: "neu@example.org"))
        XCTAssertEqual(s.client.auth.currentUser?.email, "neu@example.org", "Das Passwort gaelte sonst fuer das falsche Konto")
    }

    /// Waehrend des Speicherns kommt ein neuer Link und wird bestaetigt: Sitzung und Sperre gehoeren danach ihm.
    func testNeuerLinkWaehrendDesSpeicherns() async {
        let s = await gestartet(.keine)
        kontoJeLink()
        s.linkOeffnen(alt)
        await warte { self.bereit(s) }
        a.setze("/auth/v1/user", .spaeter(Beispiel.nutzer, nach: 1))
        let speichern = Task { await s.passwortSpeichern("neuesPasswort1") }
        await warte { self.a.anfragen.contains { $0.pfad == "/auth/v1/user" } }
        s.linkOeffnen(neu)
        guard case .rueckfrage = s.passwort else { return XCTFail("Zustand: \(String(describing: s.passwort))") }
        s.linkBestaetigen()
        let fehler = await speichern.value
        XCTAssertNil(fehler)
        await warte { self.bereit(s) }
        await warte(hoechstens: 1) { false }
        XCTAssertEqual(s.passwort, .bereit(konto: "neu@example.org"))
        XCTAssertEqual(s.client.auth.currentUser?.email, "neu@example.org")
        XCTAssertTrue(a.speicher.linkOffen, "Fuer den neuen Link fehlt das Passwort noch")
    }

    /// Wie oben, aber "Abbrechen": das Passwort steht, also bleibt man angemeldet.
    func testNeuenLinkWaehrendDesSpeichernsAbbrechen() async {
        let s = await gestartet(.keine)
        s.linkOeffnen(alt)
        await warte { self.bereit(s) }
        a.setze("/auth/v1/user", .spaeter(Beispiel.nutzer, nach: 0.5))
        let speichern = Task { await s.passwortSpeichern("neuesPasswort1") }
        await warte { self.a.anfragen.contains { $0.pfad == "/auth/v1/user" } }
        s.linkOeffnen(neu)
        s.passwortSchliessen()
        _ = await speichern.value
        await warte { s.passwort == nil }
        XCTAssertNil(s.passwort)
        XCTAssertEqual(s.ziel, .tabs)
        XCTAssertFalse(a.speicher.istLeer)
        XCTAssertFalse(a.speicher.linkOffen)
        XCTAssertEqual(a.eingeloest, ["alt"])
    }

    /// Ein Link ist unterwegs, ein kaputter kommt dazu und wird geschlossen: der erste fuehrt danach nicht ohne Passwort in die App.
    func testKaputterLinkWaehrendDesEinloesens() async {
        let s = await gestartet(.keine)
        kontoJeLink(altNach: 0.5)
        s.linkOeffnen(alt)
        await warte { self.a.eingeloest == ["alt"] }
        s.linkOeffnen(URL(string: "tcmlokal://passwort-setzen?error=access_denied")!)
        s.passwortSchliessen()
        await warte { s.passwort == nil }
        await warte(hoechstens: 1) { false }
        XCTAssertNil(s.passwort)
        XCTAssertEqual(s.ziel, .anmelden)
        XCTAssertTrue(a.speicher.istLeer)
    }

    /// Neustart mit offenem Link, aber ohne Zugang: "Kein Zugang" steht da, nicht abgemeldet "Passwort festlegen".
    func testKeinZugangNachNeustartMitOffenemLink() async {
        let s = await gestartet(.keine)
        s.linkOeffnen(link)
        await warte { self.bereit(s) }
        zugang(false, grund: "gesperrt")
        let neu = await gestartet(.keine)
        await warte { self.a.speicher.istLeer }
        await warte(hoechstens: 0.5) { false }
        XCTAssertNil(neu.passwort)
        guard case .keinZugang = neu.ziel else { return XCTFail("Ziel: \(neu.ziel)") }
        XCTAssertFalse(a.speicher.linkOffen)
    }

    /// "Kein Zugang" meldet Konto A ab, /logout haengt, derweil wird ein Link bestaetigt: dessen Sperre bleibt stehen.
    func testSpaeteAbmeldungOhneZugangLoestNeuenLinkNicht() async {
        zugang(false, grund: "gesperrt")
        kontoJeLink()
        a.setze("/auth/v1/logout", .spaeter("", status: 204, nach: 3.5))
        let s = a.sitzung()
        s.linkOeffnen(neu)
        s.starten()
        await warte { self.a.anfragen.contains { $0.pfad == "/auth/v1/logout" } }
        guard case .rueckfrage = s.passwort else { return XCTFail("Zustand: \(String(describing: s.passwort))") }
        zugang(true)
        s.linkBestaetigen()
        await warte(hoechstens: 8) { self.bereit(s) }
        await warte(hoechstens: 2) { false }
        XCTAssertEqual(s.passwort, .bereit(konto: "neu@example.org"))
        XCTAssertTrue(a.speicher.linkOffen)
        XCTAssertFalse(a.speicher.istLeer)
    }

    /// Das Abmelden haengt am Server: ein neuer Link wartet darauf nicht endlos.
    func testHaengendeAbmeldungHaeltNeuenLinkNichtAuf() async {
        let s = await gestartet(.keine)
        s.linkOeffnen(link)
        await warte { self.bereit(s) }
        a.setze("/auth/v1/logout", .haengt)
        s.passwortSchliessen()
        await warte { self.a.speicher.istLeer }
        s.linkOeffnen(neu)
        await warte(hoechstens: 8) { self.bereit(s) }
        XCTAssertTrue(bereit(s), "Zustand: \(String(describing: s.passwort))")
        XCTAssertTrue(a.speicher.linkOffen)
    }

    /// Die Sitzung ist beim Speichern schon abgelaufen: die Seite bleibt stehen und sagt es, statt wortlos zu verschwinden.
    func testAbgelaufeneSitzungBeimSpeichern() async {
        let s = await gestartet(.keine)
        s.linkOeffnen(link)
        await warte { self.bereit(s) }
        a.setze("/auth/v1/user", .authFehler("session_not_found", "Session from session_id claim in JWT does not exist", status: 403))
        let fehler = await s.passwortSpeichern("neuesPasswort1")
        XCTAssertEqual(fehler, Absage(text: "Der Link ist abgelaufen. Bitte fordere einen neuen an.", ohneAntwort: false))
        await warte(hoechstens: 0.5) { false }
        XCTAssertTrue(bereit(s), "Zustand: \(String(describing: s.passwort))")
        s.passwortSchliessen()
        XCTAssertNil(s.passwort)
        XCTAssertEqual(s.ziel, .anmelden)
    }

    /// Die Sitzung endet, waehrend "Passwort festlegen" offen ist: zur Anmeldung.
    func testAbmeldenSchliesstPasswortFestlegen() async {
        let s = await gestartet(.keine)
        s.linkOeffnen(link)
        await warte { self.bereit(s) }
        await s.abmelden(uebergang: false)
        await warte(hoechstens: 2) { s.passwort == nil }
        XCTAssertNil(s.passwort)
        XCTAssertEqual(s.ziel, .anmelden)
    }

    // MARK: - Das neue Passwort landet beim genannten Konto

    /// Eine Sitzung, wie Auth sie schickt: <name>@example.com mit eigener Kennung, der Name ist das Token. Auch /user kennt das Konto dann.
    private func konto(_ name: String) -> String {
        var nutzer: [String: Any] = [:]
        let sitzung = Beispiel.objekt("auth-token") {
            nutzer = $0["user"] as! [String: Any]
            (nutzer["id"], nutzer["email"]) = (UUID().uuidString, "\(name)@example.com")
            ($0["user"], $0["access_token"], $0["refresh_token"]) = (nutzer, name, name)
        }
        konten["Bearer \(name)"] = .json(String(decoding: try! JSONSerialization.data(withJSONObject: nutzer), as: UTF8.self))
        a.setze("/auth/v1/user") { [konten] in konten[$0.kopf["Authorization"] ?? ""] ?? .abgelaufen }
        return sitzung
    }
    private var konten: [String: Attrappe.Antwort] = [:]

    private var anmeldungUnterwegs: Bool { a.anfragen.contains { $0.pfad == "/auth/v1/token" } }

    /// Mit wessen Sitzung ein neues Passwort hinausging.
    private var gespeichertBei: [String?] {
        a.anfragen.filter { $0.pfad == "/auth/v1/user" && $0.methode == "PUT" }.map { $0.kopf["Authorization"] }
    }

    /// Clara meldet sich an, da kommt der Link fuer das Elternkonto. Claras Antwort trifft erst danach ein und zaehlt nicht mehr.
    func testLinkWaehrendDesAnmeldens() async {
        let s = await gestartet(.keine)
        let antwort = DispatchGroup()
        antwort.enter()
        a.setze("/auth/v1/token", .sobald(antwort, konto("clara")))
        a.setze("/auth/v1/verify", .json(konto("eltern")))
        let anmelden = Task { await s.anmelden(email: "clara@example.com", passwort: "geheim123") }
        await warte { self.anmeldungUnterwegs }
        s.linkOeffnen(link)
        await warte { self.bereit(s) }
        XCTAssertEqual(s.passwort, .bereit(konto: "eltern@example.com"), "Der Link wartet nicht auf die Anmeldung")
        let eltern = s.client.auth.currentUser?.id
        antwort.leave()
        let absage = await anmelden.value
        XCTAssertNil(absage, "Abgebrochen hat die Person selbst")
        XCTAssertFalse(s.anmeldungLaeuft)
        let fehler = await s.passwortSpeichern("neuesPasswort1")
        XCTAssertNil(fehler)
        XCTAssertEqual(gespeichertBei, ["Bearer eltern"])
        XCTAssertEqual(s.client.auth.currentUser?.id, eltern)
        XCTAssertEqual(s.passwort, .bereit(konto: "eltern@example.com"))
    }

    /// Claras Antwort war schon da, als der Link kam: Dann wird Clara abgemeldet, auch wenn der Link selbst nicht mehr gilt.
    func testLinkNachDerAntwortAufDieAnmeldung() async {
        let s = await gestartet(.keine)
        a.setze("/auth/v1/verify", .authFehler("otp_expired", "Email link is invalid or has expired", status: 403))
        let (angekommen, weiter) = (expectation(description: "Antwort da"), DispatchSemaphore(value: 0))
        a.speicher.vorDemAblegen = {
            angekommen.fulfill()
            _ = weiter.wait(timeout: .now() + 5)
        }
        let anmelden = Task { await s.anmelden(email: "clara@example.com", passwort: "geheim123") }
        await fulfillment(of: [angekommen], timeout: 5)
        s.linkOeffnen(link)
        weiter.signal()
        _ = await anmelden.value
        await warte { if case .fehler = s.passwort { true } else { false } }
        XCTAssertTrue(a.speicher.istLeer)
        XCTAssertFalse(a.speicher.linkOffen)
        s.passwortSchliessen()
        await warte { s.ziel == .anmelden && !s.anmeldungLaeuft }
        XCTAssertNil(s.passwort)
        XCTAssertEqual(s.ziel, .anmelden)
        XCTAssertFalse(s.anmeldungLaeuft)
    }

    /// Ein kaputter Link, waehrend die Anmeldung laeuft: "Zur Anmeldung" schliesst sofort, und die Anmeldung laeuft weiter.
    func testKaputterLinkWaehrendDesAnmeldens() async {
        let s = await gestartet(.keine)
        let antwort = DispatchGroup()
        antwort.enter()
        a.setze("/auth/v1/token", .sobald(antwort, konto("clara")))
        let anmelden = Task { await s.anmelden(email: "clara@example.com", passwort: "geheim123") }
        await warte { self.anmeldungUnterwegs }
        s.linkOeffnen(URL(string: "tcmlokal://passwort-setzen?error=access_denied")!)
        guard case .fehler = s.passwort else { return XCTFail("Zustand: \(String(describing: s.passwort))") }
        s.passwortSchliessen()
        XCTAssertNil(s.passwort, "Auf die Anmeldung wartet hier niemand")
        XCTAssertTrue(s.anmeldungLaeuft)
        antwort.leave()
        let absage = await anmelden.value
        XCTAssertNil(absage)
        await warte { s.ziel == .tabs }
        XCTAssertEqual(s.ziel, .tabs)
        XCTAssertEqual(s.client.auth.currentUser?.email, "clara@example.com")
    }

    /// Die erste Antwort auf ich() bleibt aus, bis der Test die Gruppe verlaesst. Clara bekommt ihre sofort: Ihr Onboarding ist offen.
    private func ersteAntwortHaengt() -> DispatchGroup {
        a.setze("/auth/v1/verify", .json(konto("clara")))
        let antwort = DispatchGroup()
        antwort.enter()
        a.setze("ich") {
            let offen = Beispiel.objekt("ich") { $0["onboarding_offen"] = true }
            return $0.kopf["Authorization"] == "Bearer clara" ? .json(offen) : .sobald(antwort, offen)
        }
        return antwort
    }

    private func claraPerLink(_ s: Sitzung) async {
        await warte { self.a.aufrufe("ich").count == 1 }
        s.linkOeffnen(link)
        s.linkBestaetigen()
        await warte { self.bereit(s) }
        XCTAssertEqual(s.passwort, .bereit(konto: "clara@example.com"))
        let fehler = await s.passwortSpeichern("neuesPasswort1")
        XCTAssertNil(fehler)
        s.passwortSchliessen()
        XCTAssertNil(s.passwort)
    }

    /// Kaltstart ueber Claras Link: Die App fragt noch, wohin das alte Konto kommt. Clara ist da schon angemeldet und sieht
    /// weiter das Ladelogo, kein Formular.
    func testLinkVorDerErstenAntwort() async {
        let antwort = ersteAntwortHaengt()
        let s = a.sitzung()
        s.starten()
        await claraPerLink(s)
        XCTAssertEqual(s.ziel, .laden)
        antwort.leave()
        await warte { s.ziel == .onboarding }
        XCTAssertEqual(s.ziel, .onboarding)
    }

    /// Dasselbe gleich nach dem Anmelden: Das Formular bleibt gesperrt.
    func testLinkVorDerErstenAntwortNachDemAnmelden() async {
        let s = await gestartet(.keine)
        a.setze("/auth/v1/token", .json(konto("eltern")))
        let antwort = ersteAntwortHaengt()
        let absage = await s.anmelden(email: "eltern@example.com", passwort: "geheim123")
        XCTAssertNil(absage)
        await claraPerLink(s)
        XCTAssertEqual(s.ziel, .anmelden)
        XCTAssertTrue(s.anmeldungLaeuft)
        antwort.leave()
        await warte { s.ziel == .onboarding }
        XCTAssertEqual(s.ziel, .onboarding)
        XCTAssertFalse(s.anmeldungLaeuft)
    }

    /// Gilt trotzdem eine andere Sitzung als die genannte, wird nichts gespeichert. Es zaehlt die Kennung: Die Adresse ist hier dieselbe.
    func testNeuesPasswortNurFuerDasGenannteKonto() async throws {
        let s = await gestartet(.keine)
        a.setze("/auth/v1/verify", .json(konto("eltern")))
        a.setze("/auth/v1/token", .json(konto("eltern")))
        s.linkOeffnen(link)
        await warte { self.bereit(s) }
        // An der Sitzung vorbei; auf ihren eigenen Wegen kommt es nicht dazu.
        try await s.client.auth.signIn(email: "eltern@example.com", password: "geheim123")
        let fehler = await s.passwortSpeichern("neuesPasswort1")
        XCTAssertEqual(fehler, Absage(text: "Der Link ist abgelaufen. Bitte fordere einen neuen an.", ohneAntwort: false))
        XCTAssertEqual(gespeichertBei, [])
    }

    /// Im Konto getippt, aber ein Kontowechsel ist noch dran: Es zaehlt, wer beim Senden angemeldet ist, nicht wer es beim Tippen war.
    func testPasswortImKontoNichtBeimNaechstenKonto() async {
        let s = await gestartet()
        a.setze("/auth/v1/verify", .json(konto("neu")))
        s.linkOeffnen(neu)
        s.linkBestaetigen()
        var fehler = await s.passwortSpeichern("neuesPasswort1", imKonto: true)
        XCTAssertEqual(fehler, Absage(text: Anmeldefehler.neuAnmelden, ohneAntwort: false))
        XCTAssertEqual(gespeichertBei, [])
        // Fuer das neue Konto geht es, erst ueber den Link, dann im Konto.
        XCTAssertEqual(s.passwort, .bereit(konto: "neu@example.com"))
        let kennung = s.client.auth.currentUser?.id
        fehler = await s.passwortSpeichern("neuesPasswort1")
        XCTAssertNil(fehler)
        s.passwortSchliessen()
        fehler = await s.passwortSpeichern("neuesPasswort2", imKonto: true)
        XCTAssertNil(fehler)
        XCTAssertEqual(gespeichertBei, ["Bearer neu", "Bearer neu"])
        XCTAssertEqual(s.client.auth.currentUser?.id, kennung)
    }

    /// Links mit fertiger Sitzung (S20) nennen das Konto und speichern dort.
    func testLinkImAltenFormat() async {
        let s = await gestartet(.keine)
        let token = Beispiel.sitzung().accessToken
        s.linkOeffnen(URL(string: "tcmlokal://passwort-setzen#access_token=\(token)&refresh_token=alt&type=recovery")!)
        await warte { self.bereit(s) }
        XCTAssertEqual(s.passwort, .bereit(konto: Beispiel.sitzung().user.email))
        let fehler = await s.passwortSpeichern("neuesPasswort1")
        XCTAssertNil(fehler)
        XCTAssertEqual(gespeichertBei, ["Bearer \(token)"])
    }

    /// Gleich nach dem Abmelden wieder angemeldet: Was der Server zum Abmelden noch sagt, beendet die neue Sitzung nicht.
    func testAnmeldenWaehrendDesAbmeldens() async throws {
        let s = await gestartet()
        let antwort = DispatchGroup()
        antwort.enter()
        a.setze("/auth/v1/logout", .sobald(antwort, #"{"code":"session_not_found","message":"Session not found"}"#, status: 403))
        let abmelden = Task { await s.abmelden(uebergang: false) }
        await warte { s.ziel == .anmelden }
        // Die Sperre loest das Anmelden als Erstes: Steht sie noch, hat es nicht begonnen.
        try LinkSperre(ablage: a.speicher).setzen()
        let anmelden = Task { await s.anmelden(email: "noah@example.com", passwort: "geheim123") }
        await warte { s.anmeldungLaeuft }
        // Einmal zum Server und zurueck, damit es beginnen koennte.
        _ = await s.passwortLinkAnfordern(email: "noah@example.com")
        XCTAssertTrue(a.speicher.linkOffen, "Erst muss die Antwort auf das Abmelden da sein")
        antwort.leave()
        await abmelden.value
        let absage = await anmelden.value
        XCTAssertNil(absage)
        XCTAssertFalse(a.speicher.istLeer)
        let da = await warte { s.ziel == .tabs }
        XCTAssertTrue(da, "Ziel: \(s.ziel)")
    }

    /// Antwortet der Server nicht, endet die Anmeldung mit einem Grund. Auf ein Abmelden davor wartet sie nicht zusaetzlich.
    func testAnmeldungHatEineFrist() async {
        let frist = Duration.milliseconds(300)
        let s = Sitzung(umgebung: Attrappe.umgebung, client: a.client(), ablage: a.speicher, frist: frist)
        s.starten()
        await warte { s.ziel == .tabs }
        let antwort = DispatchGroup()
        antwort.enter()
        a.setze("/auth/v1/logout", .sobald(antwort, "", status: 204))
        a.setze("/auth/v1/token", .haengt)
        let abmelden = Task { await s.abmelden(uebergang: false) }
        await warte { s.ziel == .anmelden }
        let wartend = Task { await s.anmelden(email: "noah@example.com", passwort: "geheim123") }
        await warte { s.anmeldungLaeuft }
        try? await Task.sleep(for: frist)
        antwort.leave()
        await abmelden.value
        var absage = await wartend.value
        XCTAssertEqual(absage, Absage(text: Anmeldefehler.verbindung, ohneAntwort: true))
        XCTAssertFalse(anmeldungUnterwegs, "Die Frist war schon vorbei")
        absage = await s.anmelden(email: "noah@example.com", passwort: "geheim123")
        XCTAssertEqual(absage, Absage(text: Anmeldefehler.verbindung, ohneAntwort: true))
        XCTAssertFalse(s.anmeldungLaeuft)
    }

    /// Eine alte Sitzung, die sich nicht loeschen liess, ist nach der Frist kein Erfolg: Den Ladekreis beendete dann niemand.
    func testAlteSitzungIstKeineAnmeldung() async {
        let s = Sitzung(umgebung: Attrappe.umgebung, client: a.client(), ablage: a.speicher, frist: .milliseconds(300))
        s.starten()
        await warte { s.ziel == .tabs }
        a.setze("/auth/v1/token", .haengt)
        let absage = await s.anmelden(email: "noah@example.com", passwort: "geheim123")
        XCTAssertEqual(absage, Absage(text: Anmeldefehler.verbindung, ohneAntwort: true))
        XCTAssertFalse(s.anmeldungLaeuft)
    }

    /// Die Antwort kam noch, erst beim Ablegen lief die Frist ab: Angemeldet ist angemeldet, ohne "Erneut versuchen".
    func testAnmeldungGenauAnDerFrist() async {
        let s = Sitzung(umgebung: Attrappe.umgebung, client: a.client(.keine), ablage: a.speicher, frist: .seconds(2))
        s.starten()
        await warte { s.ziel == .anmelden }
        let ich = DispatchGroup()
        ich.enter()
        a.setze("ich", .sobald(ich, Beispiel.text("ich")!))
        // Mit dem Ende der Frist bricht mitFrist die Anfrage ab: Erst dann geht es hier weiter.
        let abgelaufen = expectation(description: "Frist um")
        a.speicher.vorDemAblegen = {
            let ende = Date() + 5
            while !Task.isCancelled, Date() < ende { usleep(10_000) }
            if Task.isCancelled { abgelaufen.fulfill() }
        }
        let absage = await s.anmelden(email: "noah@example.com", passwort: "geheim123")
        await fulfillment(of: [abgelaufen], timeout: 1)
        XCTAssertNil(absage)
        XCTAssertFalse(a.speicher.istLeer)
        XCTAssertTrue(s.anmeldungLaeuft, "Der Ladekreis bleibt, bis die Weiche entschieden hat")
        ich.leave()
        await warte { s.ziel == .tabs }
        XCTAssertEqual(s.ziel, .tabs)
        XCTAssertFalse(s.anmeldungLaeuft)
    }
}

/// Nichts laesst sich ablegen, nichts ist da.
private struct KaputteAblage: AuthLocalStorage {
    struct Fehler: Error {}
    func store(key: String, value: Data) throws { throw Fehler() }
    func retrieve(key: String) throws -> Data? { nil }
    func remove(key: String) throws {}
}
