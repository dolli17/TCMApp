/**
 * Onboarding nach dem ersten Login
 *
 * Portierung aus packages/core/src/onboarding.ts und iban.ts, wie
 * kern/Onboarding.kt der Android-App. Die Datenbank liefert die Schritte,
 * ihre Pflicht und ihren Stand (mein_onboarding, private.onboarding_schritte),
 * dazu was an Stammdaten und Rechtstexten fehlt. Der Kern rechnet nichts
 * davon nach; hier stehen nur die Titel je Schritt, die Bezeichnungen fuer
 * das Formular und der Leser. Gepruefte Faelle:
 * packages/core/golden/onboardingSchritte.json (KontoTests).
 */

import Foundation

/// Die Schluessel, die private.onboarding_schritte liefert, in ihrer Reihenfolge.
enum OnboardingSchrittKey: String, CaseIterable, Sendable, Decodable {
    case passwort, stammdaten, rechtliches, notfallkontakt, mandat
    case einwilligungen, tennis, einstellungen
}

/// Ein Schritt, wie die Datenbank ihn liefert, mit Titel. Unbekannte Schluessel bleiben als Text.
struct OnboardingSchritt: Equatable, Sendable {
    let schluessel: String
    let pflicht: Bool
    let erledigt: Bool
    let titel: String

    var key: OnboardingSchrittKey? { OnboardingSchrittKey(rawValue: schluessel) }
}

/// Eine Person, fuer die die angemeldete Person handeln darf.
struct OnboardingPerson: Equatable, Sendable {
    let id: String
    let vorname: String
    let nachname: String
    let onboardingOffen: Bool
}

/// Was der Schritt Mandat zeigt (mandat_vorschau, abrechnung.ts).
struct MandatVorschau: Equatable, Sendable {
    var moeglich = false
    var glaeubigerName: String?
    var glaeubigerId: String?
    var inhaber = ""
    var volljaehrig = false
    var mandatstext: String?
}

/// Antwort von mein_onboarding().
struct MeinOnboarding: Equatable, Sendable {
    var personId = ""
    var abgeschlossenAm: String?
    var minderjaehrig = false
    var schritte: [OnboardingSchritt] = []
    /// Woerter aus private.fehlende_stammdaten: "Geburtsdatum", "Telefon" ...
    var fehlendeStammdaten: [String] = []
    /// Codes der Rechtstexte, denen noch zugestimmt werden muss.
    var offeneRechtstexte: [String] = []
    var mandatVorschau: MandatVorschau?
    /// Gewaehlte Mail-Vorliebe; nil heisst noch nicht gewaehlt, es gilt "wichtige".
    var mailbenachrichtigung: String?
    var pushGeraet = false
    var personen: [OnboardingPerson] = []

    var naechsterPflichtschritt: OnboardingSchritt? { Onboarding.naechsterPflichtschritt(self) }
}

/// Ein fehlendes Stammdatum fuers Formular: Bezeichnung und die Felder, die es fuellen.
struct FehlendesStammdatum: Equatable, Sendable {
    let wort: String
    let bezeichnung: String
    let felder: [String]
}

enum Onboarding {
    static let titel: [OnboardingSchrittKey: String] = [
        .passwort: "Passwort",
        .stammdaten: "Deine Daten",
        .rechtliches: "Vereinsregeln und Datenschutz",
        .notfallkontakt: "Notfallkontakt",
        .mandat: "SEPA-Lastschriftmandat",
        .einwilligungen: "Einwilligungen",
        .tennis: "Tennis",
        .einstellungen: "Benachrichtigungen",
    ]

    /// Titel eines Schluessels; unbekannt bleibt der Schluessel selbst.
    static func titel(_ schluessel: String) -> String {
        OnboardingSchrittKey(rawValue: schluessel).flatMap { titel[$0] } ?? schluessel
    }

    /// Die Schritte der Datenbank in ihrer Reihenfolge, mit Titel (onboardingSchritte).
    static func onboardingSchritte(_ stand: [(schluessel: String, pflicht: Bool, erledigt: Bool)]) -> [OnboardingSchritt] {
        stand.map { OnboardingSchritt(schluessel: $0.schluessel, pflicht: $0.pflicht, erledigt: $0.erledigt, titel: titel($0.schluessel)) }
    }

    /// Der erste Schritt mit Pflicht, der nicht erledigt ist, oder nil.
    static func naechsterPflichtschritt(_ o: MeinOnboarding) -> OnboardingSchritt? {
        o.schritte.first { $0.pflicht && !$0.erledigt }
    }

    /**
     * Wartet ein Kind darauf, dass das Elternteil sein Konto einrichtet?
     * (wartetAufElternteil, TCM-111). Minderjaehrig, das eigene Onboarding
     * offen, und private.darf_selbst liesse es nicht selbst zu Ende bringen:
     * Daten speichern und abschliessen brauchen "daten_aendern", offene
     * Rechtstexte "einwilligungen".
     * - Parameter erlaubt: Werte der Einstellung minderjaehrige.erlaubt. Die
     *   kann ein Kind mit offenem Onboarding nicht lesen; wie im Web und in
     *   Android uebergibt die App bis TCM-116 die leere Liste.
     */
    static func wartetAufElternteil(_ o: MeinOnboarding, eigeneId: String?, erlaubt: [String]) -> Bool {
        guard o.minderjaehrig, o.abgeschlossenAm == nil, !o.personId.isEmpty, o.personId == eigeneId else { return false }
        if !erlaubt.contains("daten_aendern") { return true }
        return !o.offeneRechtstexte.isEmpty && !erlaubt.contains("einwilligungen")
    }

    /// Je Wort aus private.fehlende_stammdaten (FEHLENDE_STAMMDATEN).
    static let fehlendeStammdatenTexte: [String: (bezeichnung: String, felder: [String])] = [
        "Geburtsdatum": ("Geburtsdatum", ["geburtsdatum"]),
        "Geschlecht": ("Geschlecht", ["geschlecht"]),
        "Straße": ("Straße und Hausnummer", ["strasse"]),
        "PLZ": ("Postleitzahl", ["plz"]),
        "Ort": ("Ort", ["ort"]),
        "Telefon": ("Telefon oder Mobilnummer", ["telefon", "mobil"]),
    ]

    /// Was an Stammdaten fehlt, mit Bezeichnung. Ein unbekanntes Wort bleibt, ohne Feld.
    static func fehlendeStammdaten(_ o: MeinOnboarding) -> [FehlendesStammdatum] {
        o.fehlendeStammdaten.map { wort in
            let bekannt = fehlendeStammdatenTexte[wort]
            return FehlendesStammdatum(wort: wort, bezeichnung: bekannt?.bezeichnung ?? wort, felder: bekannt?.felder ?? [])
        }
    }

    private static func schrittLesen(_ o: [String: JSONWert]) -> OnboardingSchritt {
        let schluessel = Leser.text(o["schluessel"])
        return OnboardingSchritt(schluessel: schluessel, pflicht: Leser.wahr(o["pflicht"]), erledigt: Leser.wahr(o["erledigt"]), titel: titel(schluessel))
    }

    /// Antwort von mandat_vorschau() (mandatVorschauLesen). Wirft nie.
    static func mandatVorschauLesen(_ json: JSONWert?) -> MandatVorschau {
        let o = Leser.objekt(json)
        return MandatVorschau(
            moeglich: Leser.wahr(o["moeglich"]),
            glaeubigerName: Leser.textOderNil(o["glaeubiger_name"]),
            glaeubigerId: Leser.textOderNil(o["glaeubiger_id"]),
            inhaber: Leser.text(o["inhaber"]),
            volljaehrig: Leser.wahr(o["volljaehrig"]),
            mandatstext: Leser.textOderNil(o["mandatstext"])
        )
    }

    /// Antwort von mein_onboarding() (meinOnboardingLesen). Wirft nie.
    static func meinOnboardingLesen(_ json: JSONWert?) -> MeinOnboarding {
        let o = Leser.objekt(json)
        return MeinOnboarding(
            personId: Leser.text(o["person_id"]),
            abgeschlossenAm: Leser.textOderNil(o["abgeschlossen_am"]),
            minderjaehrig: Leser.wahr(o["minderjaehrig"]),
            schritte: Leser.objektListe(o["schritte"], schrittLesen),
            fehlendeStammdaten: Leser.textListe(o["fehlende_stammdaten"]),
            offeneRechtstexte: Leser.textListe(o["offene_rechtstexte"]),
            mandatVorschau: Leser.objektOderNil(o["mandat_vorschau"]).map { mandatVorschauLesen(.objekt($0)) },
            mailbenachrichtigung: Leser.textOderNil(o["mailbenachrichtigung"]),
            pushGeraet: Leser.wahr(o["push_geraet"]),
            personen: Leser.objektListe(o["personen"]) {
                OnboardingPerson(id: Leser.text($0["id"]), vorname: Leser.text($0["vorname"]), nachname: Leser.text($0["nachname"]), onboardingOffen: Leser.wahr($0["onboarding_offen"]))
            }
        )
    }
}

/**
 * IBAN nach ISO 13616 (iban.ts). Dieselbe Pruefung gibt es als
 * Datenbankfunktion; hier nur, damit die Maske sofort reagiert.
 */
enum Iban {
    /// Laenge je Land. Unvollstaendig, deckt aber ab, was im Verein vorkommt.
    static let laengen: [String: Int] = [
        "DE": 22, "AT": 20, "CH": 21, "FR": 27, "IT": 27, "NL": 18, "BE": 16,
        "ES": 24, "LU": 20, "DK": 18, "PL": 28, "CZ": 24, "GB": 22, "SE": 24,
    ]

    static func normalisiert(_ eingabe: String) -> String {
        eingabe.filter { !$0.isWhitespace && $0 != "-" }.uppercased()
    }

    static func istGueltig(_ eingabe: String?) -> Bool {
        guard let eingabe, !eingabe.isEmpty else { return false }
        let iban = normalisiert(eingabe)
        guard iban.range(of: "^[A-Z]{2}[0-9]{2}[A-Z0-9]{10,30}$", options: .regularExpression) != nil else { return false }
        if let laenge = laengen[String(iban.prefix(2))], iban.count != laenge { return false }

        // Modulo 97 stueckweise, Buchstaben zu Zahlen (A = 10 … Z = 35).
        var rest = 0
        for zeichen in iban.dropFirst(4) + iban.prefix(4) {
            guard let wert = zeichen.wholeNumberValue ?? buchstabe(zeichen) else { return false }
            for ziffer in String(wert) {
                rest = (rest * 10 + (ziffer.wholeNumberValue ?? 0)) % 97
            }
        }
        return rest == 1
    }

    private static func buchstabe(_ z: Character) -> Int? {
        guard let a = z.asciiValue, a >= 65, a <= 90 else { return nil }
        return Int(a) - 55
    }
}
