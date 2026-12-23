/**
 * Verwaltung: Rechtstexte, Schluessel und Beitragsstaffel (TCM-134)
 *
 * Portierung aus packages/core/src/verwaltung.ts, geprueft gegen die Golden
 * Files schluesselStand, rechtstextGruppen, zustimmungenText, staffelText und
 * staffelFehler (VerwaltungGoldenTests). Was moeglich ist, entscheidet die
 * Datenbank; hier steht nur, wie Web, iOS und Android es zeigen.
 *
 * Dazu die Leser der Antworten, die die Verwaltung der Mitglieder braucht:
 * personAkteLesen (antrag.ts), personFinanzenLesen und forderungAkteLesen
 * (admin.ts), geprueft gegen packages/core/src/beispiele.
 */

import Foundation

// MARK: - Rechtstexte

/// Was rechtstextGruppen von einer Zeile aus rechtstexte_uebersicht() braucht.
protocol RechtstextFassungArt {
    var id: String { get }
    var code: String { get }
    var fassung: Int { get }
    var titel: String { get }
    /// Enum rechtstext_kreis: mitglieder oder alle
    var giltFuer: String { get }
    var aktiv: Bool { get }
}

struct RechtstextGruppe<T: RechtstextFassungArt> {
    let code: String
    let name: String
    /// Vorgabe fuer die naechste Fassung: wie bisher, sonst nach der Art.
    let giltFuer: String
    let aktiv: T?
    /// Alle anderen Fassungen, die neueste zuerst.
    let fruehere: [T]
}

extension RechtstextGruppe: Equatable where T: Equatable {}
extension RechtstextGruppe: Sendable where T: Sendable {}

enum Verwaltung {
    /// RECHTSTEXT_ARTEN: die Texte, die es im Verein gibt, in der Reihenfolge der Seite.
    static let rechtstextArten: [(code: String, name: String, giltFuer: String)] = [
        ("satzung", "Satzung", "mitglieder"),
        ("beitragsordnung", "Beitragsordnung", "mitglieder"),
        ("datenschutz", "Datenschutz", "alle"),
    ]

    /// RECHTSTEXT_KREIS_TEXT
    static let kreisText = ["mitglieder": "Mitglieder", "alle": "Alle mit Zugang"]

    /**
     * Je Text eine Gruppe: Satzung, Beitragsordnung und Datenschutz immer, auch
     * ohne Text. Weitere Codes aus der Datenbank folgen nach Code, mit dem Titel
     * ihrer neuesten Fassung als Namen.
     */
    static func rechtstextGruppen<T: RechtstextFassungArt>(_ zeilen: [T]) -> [RechtstextGruppe<T>] {
        let bekannt = rechtstextArten.map(\.code)
        var weitere: [String] = []
        for z in zeilen where !bekannt.contains(z.code) && !weitere.contains(z.code) { weitere.append(z.code) }
        weitere.sort()
        return (bekannt + weitere).map { code in
            let eigene = zeilen.filter { $0.code == code }.sorted { $0.fassung > $1.fassung }
            let art = rechtstextArten.first { $0.code == code }
            let aktiv = eigene.first { $0.aktiv }
            return RechtstextGruppe(
                code: code,
                name: art?.name ?? eigene.first?.titel ?? code,
                giltFuer: eigene.first?.giltFuer ?? art?.giltFuer ?? "mitglieder",
                aktiv: aktiv,
                fruehere: eigene.filter { $0.id != aktiv?.id }
            )
        }
    }

    /// "Niemand hat zugestimmt", "1 Person hat zugestimmt", "12 Personen haben zugestimmt"
    static func zustimmungenText(_ anzahl: Int) -> String {
        if anzahl <= 0 { return "Niemand hat zugestimmt" }
        return anzahl == 1 ? "1 Person hat zugestimmt" : "\(anzahl) Personen haben zugestimmt"
    }

    // MARK: - Schluessel und Pfand

    enum SchluesselAktion: String, Equatable, Sendable {
        case ausgeben, zuruecknehmen, abhaken
    }

    struct SchluesselStand: Equatable, Sendable {
        /// Ein Satzteil ohne Punkt, z. B. "Schlüssel ausgegeben, Pfand noch offen"
        let text: String
        /// Der offene Hinweis: was noch zu tun ist, bevor man ihn abhakt.
        let hinweis: String?
        /// Dazu, was pfand_erledigen als p_art bekommt ("zurueckzahlen"/"zurueckfordern"):
        /// Hat sich der Hinweis inzwischen geaendert, lehnt sie ab.
        let hinweisArt: String?
        /// Warum beim Ausgeben kein neues Pfand entsteht, fuer das Blatt. nil: Der Verein fordert Pfand wie immer.
        let keinNeuesPfand: String?
        /// Was beim Zuruecknehmen mit dem Pfand geschieht, fuer die Rueckfrage. Ohne Schluessel nil.
        let folge: String?
        /// Was die Datenbank jetzt annimmt, in der Reihenfolge der Knoepfe.
        let aktionen: [SchluesselAktion]
    }

    /**
     * Was ein offener Hinweis zum Pfand verlangt, fuer die Liste (pfand_hinweise)
     * und die Karte am Mitglied. Ist der Schluessel noch draussen, steht das
     * zuerst: Abhaken setzt ihn auf "zurueck".
     */
    static func pfandHinweisText(art: String, schluessel: Bool) -> String {
        if art != "zurueckzahlen" { return "Schlüssel zurückfordern" }
        return schluessel ? "Schlüssel zurückfordern und Pfand zurückzahlen" : "Pfand zurückzahlen"
    }

    /**
     * Stand des Schluessels einer Mitgliedschaft aus person_akte. heute ist
     * der Berliner Tag (JJJJ-MM-TT). Die Bedingungen sind die von
     * schluessel_setzen, pfand_erledigen und pfand_hinweise.
     */
    static func schluesselStand(_ m: AkteMitgliedschaft, heute: String) -> SchluesselStand {
        // Nur was bezahlt wurde, gibt es zurueck; erlassenes Pfand nicht.
        let zurueckzuzahlen = m.pfandVorApp || m.pfandStand == "bezahlt"
        let rueckgabeOffen = m.pfandRueckgabeAm != nil && m.pfandErledigtAm == nil
        // Schluessel zurueck und nichts auszuzahlen (Zahlung zurueckgenommen, Einzug laeuft noch): nichts zu tun.
        let hinweisArt: String? = !rueckgabeOffen ? nil
            : zurueckzuzahlen ? "zurueckzahlen"
            : m.schluessel ? "zurueckfordern"
            : nil
        let forderungOffen = m.pfandStand != nil && m.pfandStand != "bezahlt" && m.pfandStand != "erlassen"
        let beendet = m.ende.map { $0 < heute } ?? false

        let pfand = m.pfandVorApp ? "Pfand schon vor der App bezahlt"
            : m.pfandStand == nil ? "ohne Pfand"
            : m.pfandStand == "bezahlt" ? "Pfand bezahlt"
            : m.pfandStand == "erlassen" ? "Pfand erlassen"
            : "Pfand noch offen"

        var aktionen: [SchluesselAktion] = []
        if hinweisArt != nil { aktionen.append(.abhaken) }
        if !beendet { aktionen.append(m.schluessel ? .zuruecknehmen : .ausgeben) }

        let keinNeuesPfand: String? = m.schluessel ? nil
            : m.pfandStand == "bezahlt" || (m.pfandVorApp && rueckgabeOffen)
            ? "Das Pfand liegt noch beim Verein und gilt weiter. Es entsteht keine neue Forderung."
            : forderungOffen ? "Die Pfandforderung von zuvor gilt weiter. Es entsteht keine neue."
            : nil

        let folge: String? = !m.schluessel ? nil
            : zurueckzuzahlen ? "Danach steht hier der Hinweis, das Pfand zurückzuzahlen."
            : m.pfandStand == nil || m.pfandStand == "erlassen" ? "Es gibt kein Pfand zurückzuzahlen."
            // Was schon bei der Bank liegt, storniert forderung_stornieren nicht.
            : m.pfandStand == "im_einzug"
            ? "Das Pfand wird gerade eingezogen. Sobald es bezahlt ist, steht hier der Hinweis, es zurückzuzahlen."
            : m.pfandStand == "angekuendigt"
            ? "Das offene Pfand wird storniert. Steht es schon in einer Bankdatei, wird es noch eingezogen, und danach steht hier der Hinweis, es zurückzuzahlen."
            : "Das offene Pfand wird storniert."

        return SchluesselStand(
            text: m.schluessel ? "Schlüssel ausgegeben, \(pfand)"
                : forderungOffen ? "Kein Schlüssel ausgegeben, Pfandforderung noch offen"
                : "Kein Schlüssel ausgegeben",
            hinweis: hinweisArt.map { pfandHinweisText(art: $0, schluessel: m.schluessel) },
            hinweisArt: hinweisArt,
            keinNeuesPfand: keinNeuesPfand,
            folge: folge,
            aktionen: aktionen
        )
    }

    // MARK: - Anteil im Eintrittsjahr

    /// Eine Zeile der Staffel, wie beitragsstaffel_setzen sie nimmt. Der Anteil als Zahl, damit staffelFehler Kommazahlen erkennt.
    struct StaffelZeile: Equatable, Sendable {
        var monatVon: Int
        var monatBis: Int
        var anteilProzent: Double
    }

    static let monatsnamen = [
        "Januar", "Februar", "März", "April", "Mai", "Juni", "Juli", "August", "September", "Oktober", "November", "Dezember",
    ]

    /// beitragsarten_uebersicht().staffel, nach Monat sortiert. Wirft nie.
    static func staffelLesen(_ json: JSONWert?) -> [StaffelZeile] {
        Leser.objektListe(json) { o in
            StaffelZeile(
                monatVon: Leser.ganzOderNil(o["monat_von"]) ?? 0,
                monatBis: Leser.ganzOderNil(o["monat_bis"]) ?? 0,
                anteilProzent: Leser.zahlOderNil(o["anteil_prozent"]) ?? 0
            )
        }
        .filter { $0.monatVon >= 1 && $0.monatBis <= 12 && $0.monatVon <= $0.monatBis }
        .sorted { $0.monatVon < $1.monatVon }
    }

    /// Ganze Zahlen ohne Komma, sonst wie JavaScript mit Punkt ("12.5").
    static func zahlText(_ x: Double) -> String {
        if x.isFinite, x == x.rounded(), abs(x) < 1e15 { return String(Int(x)) }
        return String(x)
    }

    /**
     * "Eintritt Juli bis September: 50 %, Oktober bis Dezember: 25 %". Ohne
     * Staffel "Voller Beitrag, egal in welchem Monat".
     */
    static func staffelText(_ staffel: [StaffelZeile]) -> String {
        if staffel.isEmpty { return "Voller Beitrag, egal in welchem Monat" }
        let teile = staffel.sorted { $0.monatVon < $1.monatVon }.map { z -> String in
            let von = monatsname(z.monatVon)
            let bis = monatsname(z.monatBis)
            return "\(z.monatVon == z.monatBis ? von : "\(von) bis \(bis)"): \(zahlText(z.anteilProzent)) %"
        }
        return "Eintritt \(teile.joined(separator: ", "))"
    }

    private static func monatsname(_ monat: Int) -> String {
        (1...12).contains(monat) ? monatsnamen[monat - 1] : ""
    }

    /**
     * Was an einer eingegebenen Staffel nicht stimmt, sonst nil. Dieselben
     * Regeln wie beitragsstaffel_setzen, damit der Satz schon im Formular steht.
     */
    static func staffelFehler(_ staffel: [StaffelZeile]) -> String? {
        for z in staffel {
            if z.monatVon > z.monatBis { return "Der erste Monat darf nicht nach dem letzten liegen." }
            let a = z.anteilProzent
            if !a.isFinite || a != a.rounded() || a < 0 || a > 100 {
                return "Der Anteil ist eine ganze Zahl zwischen 0 und 100."
            }
        }
        let sortiert = staffel.sorted { $0.monatVon < $1.monatVon }
        for i in sortiert.indices.dropFirst() where sortiert[i].monatVon <= sortiert[i - 1].monatBis {
            return "Jeder Monat darf nur einmal vorkommen."
        }
        return nil
    }
}

// MARK: - person_akte

struct AktePartner: Equatable, Sendable {
    let personId: String
    let mitgliedschaftId: String
    let name: String
}

/// Eine Mitgliedschaft aus person_akte, soweit die Apps sie zeigen.
struct AkteMitgliedschaft: Equatable, Sendable {
    var id = ""
    var nummer: String?
    var beginn = ""
    var ende: String?
    var schluessel = false
    /// Das Pfand ist schon vor der App bezahlt, es gibt keine Forderung dazu.
    var pfandVorApp = false
    /// Seit wann der Hinweis zum Pfand besteht; offen, solange pfandErledigtAm leer ist.
    var pfandRueckgabeAm: String?
    var pfandErledigtAm: String?
    /// Stand der letzten nicht stornierten Pfandforderung, sonst nil.
    var pfandStand: String?
    var beitragsgemeinschaftId: String?
    /// Die andere Person der Beitragsgemeinschaft.
    var partner: AktePartner?
}

struct PersonAkte: Equatable, Sendable {
    var personId = ""
    var vorname = ""
    var nachname = ""
    var mitglied = false
    /// So viel Pfand fordert die Verwaltung beim Ausgeben eines Schluessels.
    var pfandCent = 0
    /// Die juengste zuerst.
    var mitgliedschaften: [AkteMitgliedschaft] = []

    var name: String { "\(vorname) \(nachname)".trimmingCharacters(in: .whitespaces) }
}

// MARK: - person_finanzen

struct VerwaltungMandat: Equatable, Sendable, Identifiable {
    let id: String
    let referenz: String
    /// Enum mandatsstand
    let stand: String
    let erteiltAm: String
    let online: Bool
    let beendetAm: String?
    let sperrgrund: String?
    let zuletztGenutztAm: String?
    let bankverbindungId: String
}

struct VerwaltungBankverbindung: Equatable, Sendable, Identifiable {
    let id: String
    let ibanEnde: String?
    let inhaber: String?
    let bankName: String?
    let aktiv: Bool
    let angelegtAm: String
}

struct VerwaltungLastschrift: Equatable, Sendable, Identifiable {
    let id: String
    let einzugId: String
    let einzugstag: String
    let betragCent: Int
    let stand: String
    let mandatsreferenz: String
}

struct PersonFinanzen: Equatable, Sendable {
    var bankverbindungen: [VerwaltungBankverbindung] = []
    var mandate: [VerwaltungMandat] = []
    var brauchtMandat = false
    var lastschriften: [VerwaltungLastschrift] = []
}

// MARK: - forderung_akte

/// Ein Eintrag im Verlauf einer Forderung; `art` sagt, welche Felder gesetzt sind.
struct ForderungVerlaufEintrag: Equatable, Sendable {
    var art = ""
    var zeit = ""
    var id: String?
    var betragCent: Int?
    var datum: String?
    var weg: String?
    var quelle: String?
    var notiz: String?
    var gebuchtVon: String?
    var einzugstag: String?
    var stand: String?
    var gilt: Bool?
    var folge: String?
    var aufloesung: String?
    var bankgebuehrCent: Int?
    var grund: String?
}

struct ForderungAkte: Equatable, Sendable {
    let zeile: ForderungZeile
    /// In der Verwaltung der ganze Name.
    let person: String
    let personId: String
    let stornoGrund: String?
    let mitgliedschaftId: String?
    /// zahlung_zuruecknehmen geht: bezahlt oder erlassen, und das von Hand.
    let zahlungZuruecknehmbar: Bool
    /// Diese Zahlung nimmt es zurueck; mitschicken, damit keine inzwischen neuere erwischt wird.
    var ruecknehmbareZahlungId: String? = nil
    let storniertAm: String?
    let verlauf: [ForderungVerlaufEintrag]
}

extension Verwaltung {
    /// Antwort von person_akte(p_person_id). Wirft nie.
    static func personAkteLesen(_ json: JSONWert?) -> PersonAkte {
        let o = Leser.objekt(json)
        let p = Leser.objekt(o["person"])
        return PersonAkte(
            personId: Leser.text(p["id"]),
            vorname: Leser.text(p["vorname"]),
            nachname: Leser.text(p["nachname"]),
            mitglied: Leser.wahr(o["mitglied"]),
            pfandCent: Leser.ganz(o["pfand_cent"]),
            mitgliedschaften: Leser.objektListe(o["mitgliedschaften"]) { m in
                AkteMitgliedschaft(
                    id: Leser.text(m["id"]),
                    nummer: Leser.textOderNil(m["nummer"]),
                    beginn: Leser.text(m["beginn"]),
                    ende: Leser.textOderNil(m["ende"]),
                    schluessel: Leser.wahr(m["schluessel"]),
                    pfandVorApp: Leser.wahr(m["pfand_vor_app"]),
                    pfandRueckgabeAm: Leser.textOderNil(m["pfand_rueckgabe_am"]),
                    pfandErledigtAm: Leser.textOderNil(m["pfand_erledigt_am"]),
                    pfandStand: Leser.textOderNil(m["pfand_stand"]),
                    beitragsgemeinschaftId: Leser.textOderNil(m["beitragsgemeinschaft_id"]),
                    partner: Leser.objektOderNil(m["partner"]).map {
                        AktePartner(
                            personId: Leser.text($0["person_id"]),
                            mitgliedschaftId: Leser.text($0["mitgliedschaft_id"]),
                            name: Leser.text($0["name"])
                        )
                    }
                )
            }
        )
    }

    /// Antwort von person_finanzen(p_person). Wirft nie.
    static func personFinanzenLesen(_ json: JSONWert?) -> PersonFinanzen {
        let o = Leser.objekt(json)
        return PersonFinanzen(
            bankverbindungen: Leser.objektListe(o["bankverbindungen"]) { b in
                VerwaltungBankverbindung(
                    id: Leser.text(b["id"]), ibanEnde: Leser.textOderNil(b["iban_ende"]), inhaber: Leser.textOderNil(b["inhaber"]),
                    bankName: Leser.textOderNil(b["bank_name"]), aktiv: Leser.wahr(b["aktiv"]), angelegtAm: Leser.text(b["angelegt_am"])
                )
            },
            mandate: Leser.objektListe(o["mandate"]) { m in
                VerwaltungMandat(
                    id: Leser.text(m["id"]), referenz: Leser.text(m["referenz"]), stand: Leser.text(m["stand"]),
                    erteiltAm: Leser.text(m["erteilt_am"]), online: Leser.wahr(m["online"]), beendetAm: Leser.textOderNil(m["beendet_am"]),
                    sperrgrund: Leser.textOderNil(m["sperrgrund"]), zuletztGenutztAm: Leser.textOderNil(m["zuletzt_genutzt_am"]),
                    bankverbindungId: Leser.text(m["bankverbindung_id"])
                )
            },
            brauchtMandat: Leser.wahr(o["braucht_mandat"]),
            lastschriften: Leser.objektListe(o["lastschriften"]) { l in
                VerwaltungLastschrift(
                    id: Leser.text(l["id"]), einzugId: Leser.text(l["einzug_id"]), einzugstag: Leser.text(l["einzugstag"]),
                    betragCent: Leser.ganz(l["betrag_cent"]), stand: Leser.text(l["stand"]), mandatsreferenz: Leser.text(l["mandatsreferenz"])
                )
            }
        )
    }

    /// Antwort von forderung_akte(p_forderung). Wirft nie.
    static func forderungAkteLesen(_ json: JSONWert?) -> ForderungAkte {
        let o = Leser.objekt(json)
        return ForderungAkte(
            zeile: Abrechnung.forderungZeileLesen(o),
            person: Leser.text(o["person"]),
            personId: Leser.text(o["person_id"]),
            stornoGrund: Leser.textOderNil(o["storno_grund"]),
            mitgliedschaftId: Leser.textOderNil(o["mitgliedschaft_id"]),
            zahlungZuruecknehmbar: Leser.wahr(o["zahlung_zuruecknehmbar"]),
            ruecknehmbareZahlungId: Leser.textOderNil(o["ruecknehmbare_zahlung_id"]),
            storniertAm: Leser.textOderNil(o["storniert_am"]),
            verlauf: Leser.objektListe(o["verlauf"]) { v in
                ForderungVerlaufEintrag(
                    art: Leser.text(v["art"]), zeit: Leser.text(v["zeit"]), id: Leser.textOderNil(v["id"]),
                    betragCent: Leser.ganzOderNil(v["betrag_cent"]), datum: Leser.textOderNil(v["datum"]),
                    weg: Leser.textOderNil(v["weg"]), quelle: Leser.textOderNil(v["quelle"]), notiz: Leser.textOderNil(v["notiz"]),
                    gebuchtVon: Leser.textOderNil(v["gebucht_von"]), einzugstag: Leser.textOderNil(v["einzugstag"]),
                    stand: Leser.textOderNil(v["stand"]), gilt: Leser.wahrOderNil(v["gilt"]), folge: Leser.textOderNil(v["folge"]),
                    aufloesung: Leser.textOderNil(v["aufloesung"]), bankgebuehrCent: Leser.ganzOderNil(v["bankgebuehr_cent"]),
                    grund: Leser.textOderNil(v["grund"])
                )
            }
        )
    }

    /// Antwort von forderungen_uebersicht(p_filter): Zeilen wie im Konto. Wirft nie.
    static func forderungenUebersichtLesen(_ json: JSONWert?) -> [ForderungZeile] {
        Leser.objektListe(json, Abrechnung.forderungZeileLesen)
    }
}
