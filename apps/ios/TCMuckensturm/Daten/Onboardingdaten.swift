/**
 * Was der Onboarding-Assistent von Supabase liest und schreibt
 *
 * Wie daten/Onboardingdaten.kt der Android-App: Die Schritte, ihre Pflicht
 * und ihren Stand liefert mein_onboarding(). Die Werte der Formulare kommen
 * aus mein_profil, meine_zustimmungen und meine_merkmale. Gespeichert wird
 * je Schritt: onboarding_stammdaten_speichern, rechtstexte_zustimmen,
 * person_aendern (Notfallkontakt, Tennis), mandat_erteilen, merkmal_setzen
 * und zuletzt onboarding_abschliessen (docs/native/app-api.md, "Onboarding").
 *
 * Optionale Parameter fehlen, statt null zu sein (Grundsaetze in app-api.md).
 */

import Foundation
import Supabase

// MARK: - Modell

/// Eine Zeile aus meine_zustimmungen.
struct Zustimmung: Decodable, Equatable, Sendable {
    let code: String
    var titel: String?
    var fassung: Int?
    var offen: Bool = true

    enum CodingKeys: String, CodingKey {
        case code, titel, fassung, offen
    }

    init(code: String, titel: String?, fassung: Int? = nil, offen: Bool = true) {
        self.code = code
        self.titel = titel
        self.fassung = fassung
        self.offen = offen
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        code = try c.decode(String.self, forKey: .code)
        titel = try? c.decodeIfPresent(String.self, forKey: .titel)
        fassung = try? c.decodeIfPresent(Int.self, forKey: .fassung)
        offen = ((try? c.decodeIfPresent(Bool.self, forKey: .offen)) ?? nil) ?? true
    }
}

/// Eine Einwilligung (Merkmal ja/nein) fuer den Schritt Einwilligungen.
struct Einwilligung: Equatable, Sendable {
    let code: String
    let name: String
    let beschreibung: String?
    var gesetzt: Bool
    let darfIch: Bool
}

/// Alles, was der Assistent zeigt, in einem Zug gelesen.
struct OnboardingZustand: Equatable, Sendable {
    var onboarding: MeinOnboarding
    var profil: MeinProfil
    var dokumente: [Zustimmung] = []
    var merkmale: [Einwilligung] = []
    /// Die Werte des Merkmals mailbenachrichtigung; leer, wenn es das Merkmal nicht gibt.
    var mailOptionen: [MerkmalZeile.Option] = []

    var abgeschlossenAm: String? { onboarding.abgeschlossenAm }

    /// Die Schritte der Datenbank, die die App kennt, in ihrer Reihenfolge.
    var schritte: [OnboardingSchritt] { onboarding.schritte.filter { $0.key != nil } }

    func schritt(_ key: OnboardingSchrittKey) -> OnboardingSchritt? { schritte.first { $0.key == key } }

    func erledigt(_ key: OnboardingSchrittKey) -> Bool { schritt(key)?.erledigt == true }

    /// Bestaetigt gespeichert, auch wenn danach kein neuer Stand kam.
    mutating func erledige(_ key: OnboardingSchrittKey) {
        for i in onboarding.schritte.indices where onboarding.schritte[i].key == key { onboarding.schritte[i].erledigt = true }
    }

    var naechsterPflichtschritt: OnboardingSchrittKey? {
        schritte.first { $0.pflicht && !$0.erledigt && !Self.nachAbschluss.contains($0.key!) }?.key
    }

    var mandat: MandatVorschau? { onboarding.mandatVorschau }

    /// Gewaehlte Mail-Vorliebe; ohne Wahl gilt in der Datenbank "wichtige".
    var mail: String? { onboarding.mailbenachrichtigung }

    /// Erst nach dem Abschluss, freiwillig (NACH_ABSCHLUSS im Web).
    static let nachAbschluss: Set<OnboardingSchrittKey> = [.einwilligungen, .tennis, .einstellungen]

    /// Code des Merkmals fuer die E-Mail-Benachrichtigungen.
    static let mailMerkmal = "mailbenachrichtigung"
}

/// Ergebnis von onboarding_abschliessen; fehlt noch etwas, nennt die Meldung es.
struct Abschluss: Equatable, Sendable {
    let ergebnis: Ergebnis
}

// MARK: - Laden und Speichern

private extension Result where Failure == any Error {
    static func von(_ laden: () async throws -> Success) async -> Self {
        do { return .success(try await laden()) } catch { return .failure(error) }
    }
}

struct Onboardingdaten: Sendable {
    let rpc: Rpc

    init(_ rpc: Rpc) {
        self.rpc = rpc
    }

    init(client: SupabaseClient) { self.rpc = Rpc(client: client) }

    private var konto: Kontodaten { Kontodaten(rpc) }

    private func schreiben(_ erfolg: String, _ name: String, _ p: RpcParameter = [:]) async -> Ergebnis {
        if let fehler = await rpc.versuche(name, p) { return .fehler(fehler) }
        return .erfolg(erfolg)
    }

    /// Alles fuer den Assistenten in einem Zug; nil ohne Person (Thekengeraet). Wirft eine Meldung.
    func laden() async throws -> OnboardingZustand? {
        let antwort = try await rpc.json("mein_onboarding", felder: ["person_id", "schritte"])
        // Ohne `erledigt` laese der Kern "offen", und das Mandat ginge noch einmal hinaus.
        guard !Leser.objektListe(antwort["schritte"], { Leser.wahrOderNil($0["erledigt"]) }).contains(nil) else { throw Rpc.fremdeAntwort }
        let onboarding = Onboarding.meinOnboardingLesen(antwort)
        if onboarding.personId.isEmpty { return nil }
        // Eine Person ohne Schritte gibt es in der Datenbank nicht.
        guard onboarding.schritte.contains(where: { $0.key != nil }) else { throw Rpc.fremdeAntwort }
        let d = self
        // Ohne `async let` (Daten/Gleichzeitig.swift, TCM-107). `Abschnitt` behielte vom Fehler nur den Text, ohne `ohneAntwort`.
        let (merkmale, profil, zustimmungen) = await gleichzeitig(
            { await Result.von { try await d.konto.merkmale() } },
            // Aus einer Seite von davor wuerden leere Felder, und "Weiter" loeschte, was sie zeigen sollten.
            { await Result.von { Profil.meinProfilLesen(try await d.rpc.json("mein_profil", felder: ["id", "vorname"])) } },
            { await Result.von { () async throws -> [Zustimmung] in try await d.rpc.liste("meine_zustimmungen") } }
        )
        let zeilen = try merkmale.get()
        var gesehen = Set<String>()
        let einwilligungen = zeilen
            .filter { $0.einwilligung == true && $0.wertart == "ja_nein" }
            .filter { gesehen.insert($0.code).inserted }
            .map { Einwilligung(code: $0.code, name: $0.name ?? $0.code, beschreibung: $0.beschreibung, gesetzt: $0.gesetztAm != nil, darfIch: $0.darfIch == true) }
        return OnboardingZustand(
            onboarding: onboarding,
            profil: try profil.get(),
            dokumente: try zustimmungen.get(),
            merkmale: einwilligungen,
            mailOptionen: zeilen.first { $0.code == OnboardingZustand.mailMerkmal }?.optionen ?? []
        )
    }

    /// Wie `laden`, fuer die Frage, was in einem Schritt schon gespeichert ist: Ohne Person und ohne ihn ist nicht nachgesehen.
    func nachsehen(_ key: OnboardingSchrittKey) async throws -> OnboardingZustand {
        guard let stand = try await laden(), stand.schritt(key) != nil else { throw Rpc.fremdeAntwort }
        return stand
    }

    private static func objekt(_ werte: [String: String]) -> AnyJSON {
        .object(werte.mapValues { v in
            let t = v.trimmingCharacters(in: .whitespacesAndNewlines)
            return t.isEmpty ? .null : .string(t)
        })
    }

    /**
     * Stammdaten speichern und bestaetigen (onboarding_stammdaten_speichern).
     * Auch unveraendert geht der Aufruf raus: er setzt den Schritt erledigt.
     * `werte` mit den Feldnamen der Datenbank, das Geburtsdatum als JJJJ-MM-TT.
     */
    func speichereStammdaten(_ werte: [String: String]) async -> Ergebnis {
        if let f = Profil.pruefen(werte.mapValues { Optional($0) }) { return .fehler(f.meldung, feld: f.feld) }
        return await schreiben("Deine Daten sind gespeichert.", "onboarding_stammdaten_speichern", ["p_daten": Self.objekt(werte)])
    }

    /**
     * Stimmt den Texten zu, und zwar je Code der Fassung, die auf dem
     * Bildschirm stand (`p_fassungen`, gleiche Reihenfolge wie `p_codes`). Gilt
     * inzwischen eine neue, lehnt die Datenbank ab (23514); dann neu laden.
     * Fehlt einer Zeile die Fassung, geht `p_fassungen` nicht mit (dann zaehlt
     * die gerade aktive Fassung).
     */
    func akzeptiereDokumente(_ dokumente: [Zustimmung]) async -> Ergebnis {
        if dokumente.isEmpty { return .erfolg("") }
        var p: RpcParameter = ["p_codes": .array(dokumente.map { .string($0.code) })]
        let fassungen = dokumente.compactMap(\.fassung)
        if fassungen.count == dokumente.count { p["p_fassungen"] = .array(fassungen.map { .integer($0) }) }
        return await schreiben("Zustimmung gespeichert.", "rechtstexte_zustimmen", p)
    }

    /// Notfallkontakt (person_aendern). Name und Telefon beide oder keins, wie in der Datenbank.
    func speichereNotfallkontakt(name: String, telefon: String, beziehung: String) async -> Ergebnis {
        let werte = ["notfall_name": name, "notfall_telefon": telefon, "notfall_beziehung": beziehung]
        if let f = Profil.pruefen(werte.mapValues { Optional($0) }) { return .fehler(f.meldung, feld: f.feld) }
        return await schreiben("Notfallkontakt gespeichert.", "person_aendern", ["p_aenderung": Self.objekt(werte)])
    }

    /// Das SEPA-Mandat, wie im Konto (Kontodaten.erteileMandat).
    func erteileMandat(iban: String, kontoinhaber: String, bestaetigt: Bool) async -> Ergebnis {
        await konto.erteileMandat(iban: iban, kontoinhaber: kontoinhaber, bestaetigt: bestaetigt)
    }

    /// LK und nuLiga-ID, wie im Konto.
    func speichereTennis(lk: String, nuligaId: String) async -> Ergebnis {
        await konto.speichereTennis(lk: lk, nuligaId: nuligaId)
    }

    /// Ein Merkmal setzen (Einwilligungen, Mail-Vorliebe), wie im Konto.
    func setzeMerkmal(code: String, option: String? = nil, text: String? = nil) async -> Ergebnis {
        await konto.setzeMerkmal(code: code, option: option, text: text)
    }

    func entferneMerkmal(code: String, option: String? = nil) async -> Ergebnis {
        await konto.entferneMerkmal(code: code, option: option)
    }

    /// Schaltet das Konto frei. Fehlt noch etwas, nennt die Meldung der Datenbank es.
    func schliesseAb() async -> Abschluss {
        do {
            // Sie antwortet mit dem Zeitpunkt als Text. Eine Seite von davor ist keiner, auch mit Status 200.
            let _: String = try await rpc.wert("onboarding_abschliessen")
            return Abschluss(ergebnis: .erfolg("Dein Konto ist freigeschaltet."))
        } catch {
            return Abschluss(ergebnis: .fehler(Meldung.aus(error)))
        }
    }
}
