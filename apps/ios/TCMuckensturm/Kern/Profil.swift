/**
 * Das eigene Profil: Antwort von mein_profil() und die Eingabe fuer person_aendern
 *
 * Portierung aus packages/core/src/profil.ts (meinProfilLesen), schemas.ts
 * (memberProfileSchema, profilAenderung) und mitspielerFilter.ts (LK), wie
 * kern/Profil.kt der Android-App. Erst pruefen, dann schicken: eine falsche
 * Eingabe soll nicht als Datenbankfehler zurueckkommen, sondern als Satz am
 * Feld. Grenzen und Saetze wie in der Datenbank (personen_*_laenge,
 * private.person_eingabe). Golden Files gibt es dafuer keine; die Faelle aus
 * schemas.test.ts und profil.test.ts stehen in ProfilTests.
 */

import Foundation

/// Die laufende, sonst die juengste Mitgliedschaft der Person.
struct MeineMitgliedschaft: Equatable, Sendable {
    var nummer: String?
    var beginn = ""
    var ende: String?
    var gekuendigtAm: String?
    /// Wann der Vorstand die Kuendigung bestaetigt hat; sonst nil.
    var kuendigungBestaetigtAm: String?
    var spielrecht = ""
    var spielrechtSeit: String?
}

/// Antwort von mein_profil(); mit Kopf die vertretene Person.
struct MeinProfil: Equatable, Sendable {
    var id = ""
    var vorname = ""
    var nachname = ""
    var titel: String?
    var geschlecht: String?
    var anrede: String?
    var geburtsdatum: String?
    var email: String?
    var telefon: String?
    var mobil: String?
    var strasse: String?
    var plz: String?
    var ort: String?
    var land: String?
    var staatsangehoerigkeit: String?
    var notfallName: String?
    var notfallTelefon: String?
    var notfallBeziehung: String?
    var lk: String?
    var nuligaId: String?
    var hatZugang = false
    var minderjaehrig = false
    var mitglied = false
    var mitgliedschaft: MeineMitgliedschaft?
    /// Seit wann der Zugang pausiert ist (Kinderzugang, Teil 21, S2); sonst nil.
    var zugangPausiertAm: String?

    /// Die Werte je Feld von Profil.felder, wie das Formular sie vorbelegt.
    var felder: [String: String?] {
        [
            "vorname": vorname, "nachname": nachname, "titel": titel, "geschlecht": geschlecht,
            "anrede": anrede, "geburtsdatum": geburtsdatum, "telefon": telefon, "mobil": mobil,
            "strasse": strasse, "plz": plz, "ort": ort, "land": land,
            "staatsangehoerigkeit": staatsangehoerigkeit, "notfall_name": notfallName,
            "notfall_telefon": notfallTelefon, "notfall_beziehung": notfallBeziehung,
        ]
    }
}

enum Profil {
    /// Die Felder von person_aendern, in der Reihenfolge von private.person_eingabe (PROFIL_FELDER).
    static let felder = [
        "vorname", "nachname", "titel", "geschlecht", "anrede", "geburtsdatum",
        "telefon", "mobil", "strasse", "plz", "ort", "land", "staatsangehoerigkeit",
        "notfall_name", "notfall_telefon", "notfall_beziehung",
    ]

    /// Die Notfallkontakt-Felder.
    static let notfallFelder = ["notfall_name", "notfall_telefon", "notfall_beziehung"]

    /// Hoechstlaengen aus den Constraints personen_*_laenge (PROFIL_GRENZEN).
    static let grenzen: [String: Int] = [
        "vorname": 100, "nachname": 100, "titel": 100, "telefon": 50, "mobil": 50,
        "strasse": 200, "plz": 20, "ort": 200, "land": 100,
        "notfall_name": 100, "notfall_telefon": 50, "notfall_beziehung": 100,
    ]

    static let geschlechter = ["weiblich", "maennlich", "divers"]
    static let anreden = ["frau", "herr", "keine"]

    /// Satz der Datenbank, wenn nur eins der beiden Notfallfelder gesetzt ist.
    static let notfallPaarText = "Zum Notfallkontakt gehören Name und Telefonnummer, beides oder keins."

    struct Fehler: Equatable, Sendable {
        let feld: String
        let meldung: String
    }

    /// Wie String.prototype.trim (Leerraum und Zeilenumbrueche an beiden Enden).
    static func trim(_ s: String) -> String {
        s.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func mitgliedschaftLesen(_ o: [String: JSONWert]) -> MeineMitgliedschaft {
        MeineMitgliedschaft(
            nummer: Leser.textOderNil(o["nummer"]),
            beginn: Leser.text(o["beginn"]),
            ende: Leser.textOderNil(o["ende"]),
            gekuendigtAm: Leser.textOderNil(o["gekuendigt_am"]),
            kuendigungBestaetigtAm: Leser.textOderNil(o["kuendigung_bestaetigt_am"]),
            spielrecht: Leser.text(o["spielrecht"]),
            spielrechtSeit: Leser.textOderNil(o["spielrecht_seit"])
        )
    }

    /// Antwort von mein_profil() (meinProfilLesen). Wirft nie.
    static func meinProfilLesen(_ json: JSONWert?) -> MeinProfil {
        let o = Leser.objekt(json)
        func t(_ n: String) -> String? { Leser.textOderNil(o[n]) }
        return MeinProfil(
            id: Leser.text(o["id"]), vorname: Leser.text(o["vorname"]), nachname: Leser.text(o["nachname"]),
            titel: t("titel"), geschlecht: t("geschlecht"), anrede: t("anrede"), geburtsdatum: t("geburtsdatum"),
            email: t("email"), telefon: t("telefon"), mobil: t("mobil"), strasse: t("strasse"), plz: t("plz"),
            ort: t("ort"), land: t("land"), staatsangehoerigkeit: t("staatsangehoerigkeit"),
            notfallName: t("notfall_name"), notfallTelefon: t("notfall_telefon"),
            notfallBeziehung: t("notfall_beziehung"), lk: t("lk"), nuligaId: t("nuliga_id"),
            hatZugang: Leser.wahr(o["hat_zugang"]), minderjaehrig: Leser.wahr(o["minderjaehrig"]),
            mitglied: Leser.wahr(o["mitglied"]),
            mitgliedschaft: Leser.objektOderNil(o["mitgliedschaft"]).map(mitgliedschaftLesen),
            zugangPausiertAm: t("zugang_pausiert_am")
        )
    }

    /// JJJJ-MM-TT und ein Tag, den es gibt.
    static func istDatum(_ wert: String) -> Bool {
        guard wert.range(of: #"^\d{4}-\d{2}-\d{2}$"#, options: .regularExpression) != nil else { return false }
        let f = DateFormatter()
        f.calendar = Calendar(identifier: .gregorian)
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = TimeZone(identifier: "UTC")
        f.dateFormat = "yyyy-MM-dd"
        f.isLenient = false
        guard let d = f.date(from: wert) else { return false }
        return f.string(from: d) == wert
    }

    /**
     * Der erste Fehler wie issues[0] bei zod: Felder in Schema-Reihenfolge, die
     * Paarregel des Notfallkontakts danach. Felder, die fehlen, werden
     * uebergangen. nil, wenn alles passt.
     */
    static func pruefen(_ werte: [String: String?], heute: String = Zeit.berlinDay(Date())) -> Fehler? {
        for feld in felder {
            guard let roh = werte[feld] ?? nil else { continue }
            let wert = trim(roh)
            // Gezaehlt wie String.length in JavaScript.
            let laenge = wert.utf16.count
            switch feld {
            case "vorname":
                if wert.isEmpty || laenge > 100 { return Fehler(feld: feld, meldung: "Der Vorname fehlt oder ist zu lang.") }
            case "nachname":
                if wert.isEmpty || laenge > 100 { return Fehler(feld: feld, meldung: "Der Nachname fehlt oder ist zu lang.") }
            case "geschlecht":
                if !roh.isEmpty, !geschlechter.contains(roh) { return Fehler(feld: feld, meldung: "Bitte ein Geschlecht wählen.") }
            case "anrede":
                if !roh.isEmpty, !anreden.contains(roh) { return Fehler(feld: feld, meldung: "Bitte eine Anrede wählen.") }
            case "geburtsdatum":
                if !wert.isEmpty, !istDatum(wert) { return Fehler(feld: feld, meldung: "Bitte ein Datum angeben.") }
                if !wert.isEmpty, wert > heute { return Fehler(feld: feld, meldung: "Das Geburtsdatum liegt in der Zukunft.") }
            case "staatsangehoerigkeit":
                if !wert.isEmpty, wert.range(of: #"^[A-Za-z]{2}$"#, options: .regularExpression) == nil {
                    return Fehler(feld: feld, meldung: "Die Staatsangehörigkeit braucht zwei Buchstaben, etwa DE.")
                }
            default:
                if let max = grenzen[feld], laenge > max { return Fehler(feld: feld, meldung: "Höchstens \(max) Zeichen.") }
            }
        }
        let name = !trim((werte["notfall_name"] ?? nil) ?? "").isEmpty
        let telefon = !trim((werte["notfall_telefon"] ?? nil) ?? "").isEmpty
        if name != telefon { return Fehler(feld: name ? "notfall_telefon" : "notfall_name", meldung: notfallPaarText) }
        return nil
    }

    private static func wert(_ feld: String, _ roh: String?) -> String? {
        let t = trim(roh ?? "")
        if t.isEmpty { return nil }
        return feld == "staatsangehoerigkeit" ? t.uppercased() : t
    }

    /// Eine Aenderung: Feld -> neuer Wert; nil leert das Feld. Reihenfolge wie Profil.felder.
    typealias Aenderung = [(feld: String, wert: String?)]

    /**
     * Das Objekt fuer person_aendern(p_aenderung): nur die Felder, die sich
     * gegenueber bisher geaendert haben; leer wird null. Aendert sich eines der
     * beiden Notfallfelder, gehen beide mit. Fehlt ein Feld in der Eingabe,
     * bleibt es unberuehrt (profilAenderung).
     */
    static func profilAenderung(eingabe: [String: String?], bisher: [String: String?]) -> Aenderung {
        var aenderung: Aenderung = []
        for feld in felder {
            guard let e = eingabe[feld] else { continue }
            let neu = wert(feld, e)
            if neu != wert(feld, bisher[feld] ?? nil) { aenderung.append((feld, neu)) }
        }
        let felderDa = Set(aenderung.map(\.feld))
        if felderDa.contains("notfall_name") || felderDa.contains("notfall_telefon") {
            for feld in ["notfall_name", "notfall_telefon"] where !felderDa.contains(feld) {
                aenderung.append((feld, wert(feld, (eingabe[feld] ?? nil) ?? (bisher[feld] ?? nil))))
            }
        }
        return aenderung
    }

    enum Speichern: Equatable, Sendable {
        case nichtsGeaendert
        case fehler(Fehler)
        /// Feld -> neuer Wert; nil leert das Feld.
        case senden([String: String?])
    }

    /// Pruefen, dann nur die geaenderten Felder (wie die Formulare im Web).
    static func speichern(eingabe: [String: String?], bisher: [String: String?]) -> Speichern {
        let aenderung = profilAenderung(eingabe: eingabe, bisher: bisher)
        if aenderung.isEmpty { return .nichtsGeaendert }
        let alle = bisher.merging(eingabe) { _, neu in neu }
        if let f = pruefen(alle) { return .fehler(f) }
        return .senden(Dictionary(uniqueKeysWithValues: aenderung.map { ($0.feld, $0.wert) }))
    }

    // MARK: - Tennis (tennisAngaben.ts)

    static let nuligaIdMax = 40
    static let nuligaIdFehler = "Die nuLiga-ID darf höchstens 40 Zeichen haben."
    static let lkWichtigText = "Die LK bestimmt, welche Mitspielersuchen du siehst."

    enum Tennis: Equatable, Sendable {
        case ok(lk: String?, nuligaId: String?)
        case fehler(String)
    }

    /// LK und nuLiga-ID pruefen; es gehen immer beide an person_aendern, nil loescht.
    static func tennisEingabePruefen(lk: String?, nuligaId: String?) -> Tennis {
        let l = LkEingabe.normalisieren(lk)
        if case let .fehler(m) = l { return .fehler(m) }
        let nuliga = trim(nuligaId ?? "")
        if nuliga.utf16.count > nuligaIdMax { return .fehler(nuligaIdFehler) }
        guard case let .ok(wert) = l else { return .fehler(LkEingabe.textBereich) }
        return .ok(lk: wert, nuligaId: nuliga.isEmpty ? nil : nuliga)
    }

    /// "LK14,5 · nuLiga 12345678" oder "Noch keine Angaben".
    static func tennisKurzfassung(lk: String?, nuligaId: String?) -> String {
        let teile = [lk.map(trim).flatMap { $0.isEmpty ? nil : $0 }, nuligaId.map(trim).flatMap { $0.isEmpty ? nil : "nuLiga \($0)" }]
            .compactMap { $0 }
        return teile.isEmpty ? "Noch keine Angaben" : teile.joined(separator: " · ")
    }
}
