/**
 * Was das Konto zeigt, als reine Funktionen
 *
 * Texte und Auswahl wie apps/mobile/app/(tabs)/konto.tsx und die Blaetter
 * dort (Stammdatenformular, MerkmaleKarte, KontoloeschungFormular), ohne
 * SwiftUI - geprueft in KontoLogikTests.
 */

import Foundation

/// Alles, was der Konto-Tab laedt; jede Quelle fuer sich.
struct KontoInhalt: Equatable, Sendable {
    let profil: Abschnitt<MeinProfil?>
    /// meine_forderungen: nur die eigenen; jede Person zahlt selbst (TCM-129).
    let forderungen: Abschnitt<[ForderungZeile]>
    let getraenke: Abschnitt<[EigenesGetraenk]>
    let dienst: Abschnitt<Arbeitsdienst?>
    let mandat: Abschnitt<MeinMandat?>
    let merkmale: Abschnitt<[MerkmalZeile]>
    /// mandat_vorschau: ob und mit welchem Text sich ein Mandat erteilen laesst (TCM-123).
    var vorschau: Abschnitt<MandatVorschau?> = .wert(nil)
}

/// Ein Merkmal mit allen seinen Werten (buendeln in MerkmaleKarte.tsx).
struct Merkmal: Equatable, Identifiable, Sendable {
    struct Wert: Equatable, Sendable {
        let option: String?
        let label: String?
        let text: String?
        let seit: String?
    }

    enum Darstellung: Equatable, Sendable {
        /// Nur der Verein darf es aendern.
        case nurLesen
        case jaNein
        /// Eine Liste mit genau einem Wert und 2-4 Optionen: eine Wahl untereinander (U71).
        case einzelwahl
        /// Mehrere Werte als Marken mit "+ Option".
        case liste
        /// Text, Datum oder Zahl mit Speichern.
        case eingabe
    }

    let code: String
    let name: String
    let beschreibung: String
    let art: String
    let multiple: Bool
    let darfIch: Bool
    let optionen: [MerkmalZeile.Option]
    var werte: [Wert]

    var id: String { code }
    var gesetzt: Bool { !werte.isEmpty }

    var darstellung: Darstellung {
        if !darfIch { return .nurLesen }
        if art == "ja_nein" { return .jaNein }
        if art == "liste" && !multiple && optionen.count > 1 && optionen.count <= 4 { return .einzelwahl }
        if art == "liste" { return .liste }
        return .eingabe
    }
}

/// Die Marke unter einer Forderung (Statusmarke in konto.tsx).
struct Statusmarke: Equatable, Sendable {
    enum Ton: Equatable, Sendable { case gold, rot, grau }
    let text: String
    let ton: Ton
    var faelligAb: String?

    /// "Offen · fällig ab 26.12.": der Stand mit dem Tag aus der Kachel, fuer grosse Schrift und VoiceOver.
    var mitTag: String {
        guard let faelligAb, let tag = Zeit.datum(faelligAb.count == 10 ? "\(faelligAb)T12:00:00Z" : faelligAb) else { return text }
        return "\(text) · fällig ab \(Zeit.tagMonat(tag))"
    }
}

enum KontoLogik {
    // MARK: - Profilkopf

    static func initialen(vorname: String, nachname: String) -> String {
        (String(vorname.prefix(1)) + String(nachname.prefix(1))).uppercased()
    }

    // Ohne Antwort kann es trotzdem geklappt haben: was dann zuerst zu pruefen ist. Der Knopf laedt nicht zum Wiederholen ein.
    static let mandatOhneAntwort =
        "Keine Antwort erhalten. Dein Mandat ist vielleicht schon erteilt. Sieh zuerst unter „Bankverbindung & Mandat“ nach."
    /// Vor dem zweiten Versuch nachgesehen, und das Mandat ist da: Es ging nichts mehr hinaus.
    static let mandatInzwischen =
        "Inzwischen läuft ein neues Mandat. Sieh unter „Bankverbindung & Mandat“ nach, bevor du es wechselst."
    /// Dabei steht ein anderer Mandatstext da als der, dem jemand zugestimmt hat.
    static let mandatstextNeu =
        "Der Mandatstext hat sich geändert. Bitte lies ihn und bestätige ihn noch einmal."
    static let einwilligungOhneAntwort =
        "Keine Antwort erhalten. Sieh unter „Einwilligungen“ nach, ob die Änderung schon gilt."
    static let freitextOhneAntwort =
        "Keine Antwort erhalten. Lässt sich „Sichern“ noch antippen, ist dein Text nicht gespeichert."
    static let kuendigenOhneAntwort =
        "Keine Antwort erhalten. Schließe das Blatt und sieh nach: Steht unten „\(Kuendigung.zuruecknehmen)“, ist sie schon eingereicht."
    static let zuruecknehmenOhneAntwort =
        "Keine Antwort erhalten. Schließe das Blatt und sieh nach: Steht unten „\(Kuendigung.titel)“, ist sie schon zurückgenommen."
    static let loeschenOhneAntwort =
        "Keine Antwort erhalten. Dein Konto ist vielleicht schon gelöscht. Melde dich ab und prüfe, ob du dich noch anmelden kannst."

    /// Die Datenbank laesst am Rand eines Freitexts nur Leerzeichen weg (btrim), keine geschuetzten und keine Umbrueche.
    static func textGeaendert(_ text: String, gespeichert: String) -> Bool {
        text.trimmingCharacters(in: [" "]) != gespeichert
    }

    static func endeTitel(_ profil: MeinProfil?) -> String {
        if profil?.mitglied == false { return KontoLoeschen.titel }
        let stand = Kuendigung.stand(profil?.mitgliedschaft)
        if stand?.zuruecknehmbar == true { return Kuendigung.zuruecknehmen }
        return stand?.kuendbar == false ? "Kündigungsstatus" : Kuendigung.titel
    }

    /// "Mitglied seit 2019" und der Stand einer Kuendigung, wie im Web.
    static func marken(_ p: MeinProfil?, heute: String = Zeit.berlinDay(Date())) -> [String] {
        guard let p else { return [] }
        var liste: [String] = []
        let beginn = p.mitgliedschaft?.beginn ?? ""
        if p.mitglied && beginn.count >= 4 { liste.append("Mitglied seit \(beginn.prefix(4))") }
        if let k = Kuendigung.stand(p.mitgliedschaft, heute: heute), k.stand != .laeuft { liste.append(k.text) }
        return liste
    }

    /// Name als Titel der Seite "Persönlich und Einstellungen" (docs/begriffe.md: kein "Profil").
    static func profilTitel(_ p: MeinProfil?) -> String {
        let name = [p?.vorname, p?.nachname].compactMap { $0 }.filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty }.joined(separator: " ")
        return name.isEmpty ? "Persönlich und Einstellungen" : name
    }

    // MARK: - Abrechnung

    /// Offen ist, was noch eingezogen oder bezahlt werden muss (Abrechnung.istOffeneForderung).
    static func offen(_ liste: [ForderungZeile]) -> [ForderungZeile] {
        liste.filter { Abrechnung.istOffeneForderung($0.stand) }
    }

    /// Wie viele Posten die Abrechnung zeigt: offene Forderungen und der laufende Getraenkemonat.
    static func posten(offen: [ForderungZeile], getraenkeLaufend: Int) -> Int {
        offen.count + (getraenkeLaufend > 0 ? 1 : 0)
    }

    static func zurueckText(_ anzahl: Int) -> String? { Abrechnung.ruecklastschriftText(anzahl) }

    /// Zurueckgegebene Lastschriften unter den offenen Forderungen.
    static func zurueck(_ offen: [ForderungZeile]) -> Int { offen.filter { Abrechnung.istZurueck($0.stand) }.count }

    /// "Beitrag 2026": die Bezeichnung der Datenbank, sonst Art und Zeitraum.
    static func forderungTitel(_ f: ForderungZeile) -> String {
        let art = Forderungen.chargeKindLabel(f.art) ?? f.art
        let titel = f.bezeichnung.isEmpty ? art : f.bezeichnung
        if let z = f.zeitraum, !z.isEmpty, !titel.contains(z) { return "\(titel) \(z)" }
        return titel
    }

    /// Forderungen plus die Getraenke des laufenden Monats - die ehrliche Zahl.
    static func summe(offen: [ForderungZeile], getraenkeLaufend: Int) -> Int {
        offen.reduce(0) { $0 + $1.betragCent } + getraenkeLaufend
    }

    /// Die Marke einer Forderung: angekuendigt oder im Einzug mit Tag "Einzug am …", sonst der Forderungsstand.
    static func statusmarke(stand: String, einzugstag: String?, faelligAb: String? = nil) -> Statusmarke {
        if stand == "laufend" { return Statusmarke(text: "läuft noch", ton: .grau) }
        let ton: Statusmarke.Ton
        switch stand {
        case "ruecklaeufer", "zur_klaerung": ton = .rot
        case "offen", "angekuendigt", "im_einzug": ton = .gold
        default: ton = .grau
        }
        if let e = einzugstag, !e.isEmpty, stand == "angekuendigt" || stand == "im_einzug" {
            return Statusmarke(text: "Einzug am \(tagDatum(e))", ton: ton, faelligAb: faelligAb)
        }
        return Statusmarke(text: Veranstaltungen.forderungsstand[stand] ?? stand, ton: ton, faelligAb: faelligAb)
    }

    /// "Getränke Oktober"
    static func getraenkeTitel(_ jetzt: Date) -> String {
        "Getränke \(Zeit.monatLang(jetzt))"
    }

    // MARK: - Arbeitsdienst

    /// "6 / 10 h", ohne Soll "6 h"; Bruchteile mit Komma wie im Kern.
    static func dienstWert(_ d: Arbeitsdienst) -> String {
        let s = d.stand
        return s.soll > 0 ? "\(HomeLogik.jsZahl(s.ist)) / \(HomeLogik.jsZahl(s.soll)) h" : "\(HomeLogik.jsZahl(s.ist)) h"
    }

    static func dienstAnteil(_ d: Arbeitsdienst) -> Double {
        let s = d.stand
        return s.soll > 0 ? min(1, s.ist / s.soll) : 0
    }

    // MARK: - Mandat

    /// Wenn es nie ein Mandat gab (docs/begriffe.md), wie MANDAT_FEHLT im Web.
    static let mandatFehlt = "Noch kein Mandat"

    /**
     * Der Hinweis auf der Karte "Offen", wenn das Mandat fehlt (TCM-123); mit
     * ihm ist die ganze Karte rot. nil auch nach einem Ladefehler. Jede Person
     * zahlt selbst, auch ein Kind (TCM-129), und das Konto kennt kein Alter
     * (TCM-128); ob das Formular geht, sagt mandat_vorschau.
     */
    static func ohneMandat(_ d: KontoInhalt) -> MandatHinweis? {
        guard d.forderungen.fehler == nil, d.getraenke.fehler == nil else { return nil }
        let hinweis = Mandatregeln.mandatHinweis(
            mandat: d.mandat.wert ?? nil,
            staende: (d.forderungen.wert ?? []).map(\.stand),
            getraenkeLaufendCents: Startseite.sumOpenDrinks(d.getraenke.wert ?? [])
        )
        // Den Knopf nur, wenn das Formular auch geht (mandat_vorschau: moeglich, mit Mandatstext);
        // sonst auch keine Aufforderung im Satz.
        guard let hinweis, mandatAktion(d).knopf == nil else { return hinweis }
        let text = hinweis.text == Mandatregeln.keinMandat ? Mandatregeln.keinMandatOhneFormular : hinweis.text
        return MandatHinweis(text: text, knopf: false)
    }

    /// Der Knopf unter "Bankverbindung & Mandat" oder der Satz, warum nicht.
    static func mandatAktion(_ d: KontoInhalt) -> MandatAktion {
        Mandatregeln.mandatAktion(stand: (d.mandat.wert ?? nil)?.mandat?.stand, vorschau: d.vorschau.wert ?? nil)
    }

    /// Die Kennung des letzten eigenen Mandats; nil, wenn es nie eines gab.
    static func mandatKennung(_ d: KontoInhalt) -> String? { (d.mandat.wert ?? nil)?.mandat?.id }

    static let mandatErsetzt = "Mit dem neuen Mandat wird dein bisheriges automatisch widerrufen."

    /// Was vor dem neuen Mandat zu sagen ist, wie im Blatt im Web.
    static func mandatHinweise(_ d: KontoInhalt) -> [String] {
        let m = d.mandat.wert ?? nil
        return [
            mandatAktiv(m) ? mandatErsetzt : nil,
            m.flatMap { Mandatregeln.laufendeEinzuegeText($0, vorWechsel: true) },
        ].compactMap { $0 }
    }

    /// Das eigene Mandat laeuft; ein beendetes oder widerrufenes zaehlt nicht.
    static func mandatAktiv(_ m: MeinMandat?) -> Bool { m?.mandat?.stand == "aktiv" }

    /// Bezeichnung des Mandatsstands, wie MANDATSSTAND in packages/core/src/forderungen.ts.
    static let mandatsstand: [String: String] = [
        "aktiv": "Aktiv", "gesperrt": "Gesperrt", "widerrufen": "Widerrufen", "erloschen": "Erloschen",
    ]

    /// Die Marke des Mandats wie auf /konto/bank im Web: "Mandat aktiv", "Mandat widerrufen".
    static func mandatMarke(_ m: Mandat) -> String {
        "Mandat \((mandatsstand[m.stand] ?? m.stand).lowercased())"
    }

    /**
     * Die Zeile "SEPA-Lastschrift" auf der Abrechnungsseite: das letzte eigene
     * Mandat mit seiner Marke ("Mandat aktiv · IBAN •••• 0007", "Mandat
     * widerrufen · IBAN •••• 0007"; Teil 23, Z-m), mandatFehlt nur, wenn es nie
     * eines gab. Nach einem Ladefehler keine Zeile.
     */
    static func abrechnungSepa(mandat: Abschnitt<MeinMandat?>) -> String? {
        guard mandat.fehler == nil else { return nil }
        guard let m = (mandat.wert ?? nil)?.mandat else { return mandatFehlt }
        let ende = m.ibanEnde ?? ""
        return ende.isEmpty ? mandatMarke(m) : "\(mandatMarke(m)) · IBAN •••• \(ende)"
    }

    /// Der Satz unter den Posten: der Einzug ueber "dein" Mandat nur, wenn es ein aktives gibt.
    static func abrechnungFuss(mandat: Abschnitt<MeinMandat?>) -> String {
        let getraenke = "Die Getränke des laufenden Monats kommen mit dem nächsten Einzug."
        guard mandatAktiv(mandat.wert ?? nil) else { return getraenke }
        return "Der Einzug läuft über dein SEPA-Mandat. \(getraenke)"
    }

    /// Was das Blatt "Bankverbindung & Mandat" zeigt.
    enum BankAnzeige: Equatable {
        case fehler(String)
        /// Das letzte eigene Mandat mit Bankdaten und Marke, auch widerrufen oder erloschen.
        case mandat(MeinMandat)
        /// Ein Satz statt der Bankdaten: kein Mandat.
        case satz(String)
    }

    /**
     * Das letzte eigene Mandat (mein_mandat) mit seiner Marke, auch wenn es
     * widerrufen oder erloschen ist (Teil 23, Z-m, wie /konto/bank im Web);
     * mandatFehlt nur, wenn es nie eines gab.
     */
    static func bankAnzeige(mandat: Abschnitt<MeinMandat?>?) -> BankAnzeige {
        if let f = mandat?.fehler { return .fehler(f) }
        if let m = mandat?.wert ?? nil, m.mandat != nil { return .mandat(m) }
        return .satz(mandatFehlt)
    }

    /// "•••• •••• •••• 0284" gross auf der Bankkarte.
    static func ibanMaskiert(_ m: MeinMandat) -> String {
        guard let l = m.mandat?.ibanEnde, !l.isEmpty else { return "–" }
        return "•••• •••• •••• \(l)"
    }

    /// Die Zeilen der Mandatsansicht; ohne Mandat leer.
    static func mandatZeilen(_ m: MeinMandat) -> [(String, String)] {
        guard let x = m.mandat else { return [] }
        let iban = x.ibanEnde.flatMap { $0.isEmpty ? nil : "•••• \($0)" } ?? "–"
        return [
            ("Kontoinhaber", leerStrich(x.inhaber)),
            ("IBAN", iban),
            ("Bank", leerStrich(x.bank)),
            ("Mandatsreferenz", x.referenz),
            ("Erteilt am", tagDatum(x.erteiltAm)),
        ] + (x.beendetAm.map { [("Beendet am", tagDatum($0))] } ?? [])
    }

    private static func leerStrich(_ s: String?) -> String {
        guard let s, !s.isEmpty else { return "–" }
        return s
    }

    // MARK: - Datum

    /**
     * "2026-11-01" -> "01.11.2026"; ein Zeitstempel wird erst in Berliner
     * Zeit zum Tag. Was sich nicht lesen laesst, bleibt, wie es ist.
     */
    static func tagDatum(_ wert: String) -> String {
        let tag: String
        if wert.count == 10 {
            tag = wert
        } else if let d = Zeit.datum(wert) {
            tag = Zeit.berlinDay(d)
        } else {
            return wert
        }
        return Abrechnung.datumDe(tag)
    }

    // MARK: - Merkmale

    /// Aus den Zeilen der RPC wird je Merkmal ein Eintrag; nur, was das Mitglied selbst pflegen darf.
    static func merkmale(_ zeilen: [MerkmalZeile]) -> [Merkmal] {
        var liste: [Merkmal] = []
        for z in zeilen {
            let i: Int
            if let vorhanden = liste.firstIndex(where: { $0.code == z.code }) {
                i = vorhanden
            } else {
                liste.append(Merkmal(
                    code: z.code,
                    name: z.name ?? z.code,
                    beschreibung: Merkmaltexte.merkmalBeschreibung(code: z.code, beschreibung: z.beschreibung ?? "", sicht: .mitglied),
                    art: z.wertart ?? "text",
                    multiple: z.mehrfach ?? false,
                    darfIch: z.darfIch ?? false,
                    optionen: z.optionen ?? [],
                    werte: []
                ))
                i = liste.count - 1
            }
            // Die RPC liefert auch Merkmale ohne Wert - dann bleibt die Liste leer.
            if z.gesetztAm != nil {
                liste[i].werte.append(.init(option: z.optionWert, label: z.optionBezeichnung, text: z.textwert, seit: z.gesetztAm))
            }
        }
        return liste.filter { m in zeilen.contains { $0.code == m.code && $0.selbstAenderbar == true } }
    }

    /// Zeigt "Einwilligungen" in den Einstellungen nur, wenn es etwas zu pflegen gibt.
    static func zeigeEinwilligungen(_ zeilen: [MerkmalZeile]?) -> Bool {
        (zeilen ?? []).contains { $0.selbstAenderbar == true }
    }

    /// "gesetzt · nur der Verein kann das ändern"
    static func nurLesenText(_ m: Merkmal) -> String {
        let wert = m.gesetzt ? (m.werte[0].label ?? m.werte[0].text ?? "gesetzt") : "nicht gesetzt"
        return "\(wert) · nur der Verein kann das ändern"
    }
}
