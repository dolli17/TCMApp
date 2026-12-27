import Supabase
import XCTest
@testable import TCMuckensturm

/**
 * Wie oft eine Anfrage wirklich beim Server ankommt: der Client der App mit
 * dem echten URLSession gegen einen kleinen Server auf diesem Rechner, der
 * den Auftrag annimmt und ohne Antwort auflegt.
 */
@MainActor
final class NetzTests: XCTestCase {
    private var server: Testserver!
    private var speicher: Sitzungsspeicher!
    private let link = URL(string: "tcmlokal://passwort-setzen?token_hash=abc123&type=recovery")!

    override func setUp() async throws {
        server = try Testserver()
        speicher = Sitzungsspeicher()
        UserDefaults.standard.removeObject(forKey: PushZentrale.markeSchluessel)
    }

    private func sitzung(angemeldet: Bool = true) throws -> Sitzung {
        let umgebung = try Umgebung(info: [Umgebung.schluesselURL: server.adresse, Umgebung.schluesselKey: "test"])
        if angemeldet { speicher.lege(Beispiel.sitzung(), unter: "sb-127-auth-token") }
        let client = SupabaseVerbindung.client(fuer: umgebung, autoRefreshToken: false, ablage: speicher)
        return Sitzung(umgebung: umgebung, client: client, ablage: speicher)
    }

    /// Der erste Auftrag kommt an, seine Antwort nicht. Jeder weitere sieht, dass er schon ausgefuehrt ist.
    private func antwortFehltEinmal(_ ende: String, danach: String) {
        server.antworte { [weak server] anfrage in
            guard anfrage.pfad.contains(ende) else { return Testserver.antwort("{}") }
            return server?.angekommen(ende).count == 1 ? nil : danach
        }
    }

    // MARK: - Was etwas tut, geht hoechstens einmal hinaus

    /// Der zweite Versuch hiess: "muss sich vom bisherigen unterscheiden". Dabei galt das neue Passwort schon.
    func testPasswortSpeichernOhneAntwort() async throws {
        antwortFehltEinmal("/user", danach: Testserver.antwort(#"{"code":"same_password","message":"x"}"#, status: 422))
        let absage = try await sitzung().passwortSpeichern("neuesPasswort1")
        XCTAssertEqual(absage, Absage(text: Anmeldefehler.verbindung, ohneAntwort: true))
        XCTAssertEqual(server.angekommen("/user").count, 1)
    }

    /// Der zweite Versuch verbrauchte den Link nicht noch einmal, er meldete ihn als abgelaufen.
    func testPasswortlinkOhneAntwort() async throws {
        antwortFehltEinmal("/verify", danach: Testserver.antwort(#"{"code":"otp_expired","message":"x"}"#, status: 403))
        let s = try sitzung(angemeldet: false)
        s.linkOeffnen(link)
        await warte { s.passwort != .laden }
        XCTAssertEqual(s.passwort, .fehler(PasswortTexte.keinNetz))
        XCTAssertEqual(server.angekommen("/verify").count, 1)
        XCTAssertFalse(speicher.linkOffen)
    }

    func testAnmeldenAbmeldenVergessenOhneAntwort() async throws {
        server.antworte { _ in nil }
        let s = try sitzung()
        let vergessen = await s.passwortLinkAnfordern(email: "noah@example.com")
        XCTAssertEqual(vergessen, Absage(text: Anmeldefehler.verbindung, ohneAntwort: true))
        XCTAssertNotNil(s.client.auth.currentSession)
        await s.abmelden(uebergang: false)
        XCTAssertNil(s.client.auth.currentSession)
        let anmelden = await s.anmelden(email: "noah@example.com", passwort: "geheim123")
        XCTAssertEqual(anmelden, Absage(text: Anmeldefehler.verbindung, ohneAntwort: true))
        for ende in ["/recover", "/logout", "/token"] { XCTAssertEqual(server.angekommen(ende).count, 1, ende) }
    }

    /// Auch eine Stoerung ist kein Auftrag, es noch einmal zu versuchen. Was die App dazu sagt, bleibt.
    func testStoerungWiederholtNicht() async throws {
        let nein = #"{"code":"unexpected_failure","message":"x"}"#
        for status in [408, 500, 502, 503, 504, 520, 521, 522, 523, 524, 530] {
            for inhalt in [nein, "<html></html>"] {
                server = try Testserver()
                server.antworte { _ in Testserver.antwort(inhalt, status: status) }
                let absage = try await sitzung().passwortSpeichern("neuesPasswort1")
                XCTAssertEqual(absage, Absage(text: Anmeldefehler.server, ohneAntwort: status != 500 || inhalt != nein), "\(status) \(inhalt)")
                XCTAssertEqual(server.angekommen("/user").count, 1, "\(status)")
            }
        }
    }

    /// RPCs sind immer POST; weder supabase-swift noch URLSession schicken sie noch einmal.
    func testRpcOhneAntwort() async throws {
        server.antworte { _ in nil }
        let fehler = await Rpc(client: try sitzung().client).versuche("getraenk_entnehmen")
        XCTAssertEqual(fehler?.ohneAntwort, true)
        XCTAssertEqual(server.angekommen("/getraenk_entnehmen").count, 1)
    }

    /// Die Regel gilt nur fuer Auth, nicht fuer einen Pfad, der zufaellig so weitergeht.
    func testNurAuth() {
        for (pfad, gilt) in [("/auth/v1/user", true), ("/storage/v1/object/x/auth/v1/y", false)] {
            var anfrage = URLRequest(url: URL(string: "https://verein.example.com" + pfad)!)
            anfrage.httpMethod = "PUT"
            XCTAssertEqual(EinmalSenden.canInit(with: anfrage), gilt, pfad)
        }
    }

    // MARK: - Was weiter gehen muss

    /// Auth gibt fuer ein schon benutztes Token kurz darauf dieselbe Folge heraus. Ohne Wiederholung scheiterte die Seite.
    func testSitzungErneuernWirdWiederholt() async throws {
        antwortFehltEinmal("/token", danach: Testserver.antwort(Beispiel.text("auth-token")!))
        _ = try await sitzung().client.auth.refreshSession(refreshToken: "alt")
        XCTAssertEqual(server.angekommen("/token").map(\.pfad), Array(repeating: "/auth/v1/token?grant_type=refresh_token", count: 2))
    }

    func testPasswortlinkUndNeuesPasswort() async throws {
        server.antworte { Testserver.antwort($0.pfad.contains("/verify") ? Beispiel.text("auth-token")! : Beispiel.nutzer) }
        let s = try sitzung(angemeldet: false)
        s.linkOeffnen(link)
        await warte { s.passwort != .laden }
        XCTAssertEqual(s.passwort, .bereit(konto: Beispiel.sitzung().user.email))
        let absage = await s.passwortSpeichern("Größe 12 🎾")
        XCTAssertNil(absage)
        let (verify, user) = try (XCTUnwrap(server.angekommen("/verify").first), XCTUnwrap(server.angekommen("/user").first))
        XCTAssertTrue(verify.koerper.contains(#""token_hash":"abc123""#), verify.koerper)
        XCTAssertEqual(user.methode, "PUT")
        XCTAssertTrue(user.koerper.contains("Größe 12 🎾"), user.koerper)
        XCTAssertTrue(user.kopf.contains("Bearer \(Beispiel.sitzung().accessToken)"), user.kopf)
    }

    // MARK: - Eine Antwort, die nicht von Auth kommt

    /// Ein WLAN-Portal oder ein Proxy hat geantwortet, der Link ist noch gut.
    func testHtmlBeimPasswortlink() async throws {
        for status in [200, 403] {
            server.antworte { _ in Testserver.antwort("<html><body>Willkommen im WLAN</body></html>", status: status) }
            let s = try sitzung(angemeldet: false)
            s.linkOeffnen(link)
            await warte { s.passwort != .laden }
            XCTAssertEqual(s.passwort, .fehler(PasswortTexte.keinNetz), "\(status)")
            XCTAssertFalse(speicher.linkOffen)
        }
    }
}
