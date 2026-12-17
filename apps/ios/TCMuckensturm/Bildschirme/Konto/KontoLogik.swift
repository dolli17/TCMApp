/**
 * Was das Konto zeigt, als reine Funktionen
 *
 * Texte und Auswahl wie apps/mobile/app/(tabs)/konto.tsx und die Blaetter
 * dort (Stammdatenformular, MerkmaleKarte, KontoloeschungFormular), ohne
 * SwiftUI - geprueft in KontoLogikTests.
 */

import Foundation

/// Alles, was der Konto-Tab laedt; jede Quelle fuer sich.
struct KontoInhalt: Sendable {
    let profil: Abschnitt<MeinProfil?>
    /// meine_forderungen mit abrechnungKopf: auch die der Personen, fuer die man zahlt.
    let forderungen: Abschnitt<[ForderungZeile]>
    let getraenke: Abschnitt<[EigenesGetraenk]>
    let dienst: Abschnitt<Arbeitsdienst?>
    let mandat: Abschnitt<MeinMandat?>
    let merkmale: Abschnitt<[MerkmalZeile]>
    var beitrag: Abschnitt<MeinBeitrag?> = .wert(nil)
    /// Gezeigt ist die Abrechnung einer anderen Person (Konto „Familie“).
    var abrechnungAndere = false
    /// Die angemeldete Person, nicht die gezeigte: Das Mandat ist immer ihres.
    var ichId = ""
    var ichMinderjaehrig = false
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
}

/// Eine Zeile unter „Familie“ (Konto „Familie“, Entscheidung 13.12.2026).
struct FamilienEintrag: Equatable, Hashable, Identifiable, Sendable {
    let id: String
    let vorname: String
    let name: String
    let nurAbrechnung: Bool
}

/// Konto „Familie“: wer dort steht und wie (wie FamilienLogik in Android und app/konto/page.tsx im Web).
enum FamilienLogik {
    /// Jede vertretene Person und jede, fuer die man zahlt; ohne einen selbst.
    static func eintraege(_ ich: Ich?) -> [FamilienEintrag] {
        guard let ich else { return [] }
        return IchLogik.abrechnungsPersonen(ich)
            .filter { $0.id != ich.person?.id }
            .map {
                FamilienEintrag(
                    id: $0.id, vorname: $0.vorname,
                    name: "\($0.vorname) \($0.nachname)".trimmingCharacters(in: .whitespaces),
                    nurAbrechnung: $0.art == "zahler"
                )
            }
    }

    static let titel = "Familie"
    static let nurAbrechnung = "Nur Abrechnung"
    static let zurueck = "Mein Konto"
    /// Oben auf der Seite: „Konto von Kai“, fuer eine Person, fuer die man nur zahlt, „Abrechnung von Pia“.
    static func seitenTitel(_ e: FamilienEintrag) -> String {
        e.nurAbrechnung ? "Abrechnung von \(e.vorname)" : "Konto von \(e.vorname)"
    }
}

enum KontoLogik {
    // MARK: - Profilkopf

    static func initialen(vorname: String, nachname: String) -> String {
        (String(vorname.prefix(1)) + String(nachname.prefix(1))).uppercased()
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

    /// Der frueheste Einzugstag offener Forderungen als "18.12."; nichts angekuendigt: nil.
    static func naechsterEinzug(_ forderungen: [ForderungZeile]) -> String? {
        guard let tag = forderungen.filter({ Abrechnung.istOffeneForderung($0.stand) })
            .compactMap(\.einzugstag).filter({ !$0.isEmpty }).min() else { return nil }
        let d = tagDatum(tag)
        return d.count == 10 ? String(d.prefix(6)) : d
    }

    /// Die Marke einer Forderung: angekuendigt oder im Einzug mit Tag "Einzug am …", sonst der Forderungsstand.
    static func statusmarke(stand: String, einzugstag: String?) -> Statusmarke {
        if stand == "laufend" { return Statusmarke(text: "läuft noch", ton: .grau) }
        let ton: Statusmarke.Ton
        switch stand {
        case "ruecklaeufer", "zur_klaerung": ton = .rot
        case "offen", "angekuendigt", "im_einzug": ton = .gold
        default: ton = .grau
        }
        if let e = einzugstag, !e.isEmpty, stand == "angekuendigt" || stand == "im_einzug" {
            return Statusmarke(text: "Einzug am \(tagDatum(e))", ton: ton)
        }
        return Statusmarke(text: Veranstaltungen.forderungsstand[stand] ?? stand, ton: ton)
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

    /// Der Satz aus arbeitsdienstText (Kern/Arbeitsdienst.swift).
    static func dienstText(_ d: Arbeitsdienst) -> String {
        Arbeitsstunden.arbeitsdienstText(d.stand).satz
    }

    static func dienstAnteil(_ d: Arbeitsdienst) -> Double {
        let s = d.stand
        return s.soll > 0 ? min(1, s.ist / s.soll) : 0
    }

    // MARK: - Kinderzugang pausieren (Teil 21, S2/W2)

    static let pausierenTitel = "Zugang pausieren"

    /**
     * Fuer wen der Schalter gilt: nur ein gewaehltes, vertretenes,
     * minderjaehriges Kind, nie die eigene Person (wie ZugangPausieren im Web).
     */
    static func pausierenFuer(_ ich: Ich?, gewaehlt: IchPerson?) -> IchPerson? {
        guard let ich, let p = gewaehlt, p.id != ich.person?.id, p.art == "vertretung", p.minderjaehrig else { return nil }
        return p
    }

    /**
     * Der Schalter steht nur, wenn das geladene Profil zum Kind gehoert und das
     * Kind einen Zugang hat (wie konto/profil im Web: profil.hat_zugang).
     * Ohne Zugang gibt es nichts zu pausieren.
     */
    static func zeigePausieren(kind: IchPerson, profil: MeinProfil) -> Bool {
        profil.id == kind.id && profil.hatZugang
    }

    /// Unter dem Titel, je nach Stand (ZugangPausieren.tsx).
    static func pausierenBeschreibung(vorname: String, pausiert: Bool) -> String {
        pausiert
            ? "\(vorname) kann sich gerade nicht anmelden. Buchungen und Daten bleiben."
            : "Solange der Zugang pausiert ist, kann sich \(vorname) nicht anmelden."
    }

    /// Die Meldung nach dem Schalten (zugangPausieren in konto/aktionen.ts).
    static func pausierenMeldung(vorname: String, pausiert: Bool) -> String {
        pausiert ? "Der Zugang von \(vorname) ist pausiert." : "\(vorname) kann sich wieder anmelden."
    }

    // MARK: - Mandat

    /// Wenn es nie ein Mandat gab (docs/begriffe.md), wie MANDAT_FEHLT im Web.
    static let mandatFehlt = "Noch kein Mandat"

    /**
     * Der Hinweis auf der Karte "Offen", wenn das Mandat fehlt (TCM-123); mit
     * ihm ist die ganze Karte rot. nil auch nach einem Ladefehler.
     */
    static func ohneMandat(_ d: KontoInhalt) -> MandatHinweis? {
        guard d.forderungen.fehler == nil, d.getraenke.fehler == nil else { return nil }
        return Mandatregeln.mandatHinweis(
            ichId: d.ichId, minderjaehrig: d.ichMinderjaehrig, andere: d.abrechnungAndere,
            mandat: d.mandat.wert ?? nil, zahler: (d.beitrag.wert ?? nil)?.zahler,
            staende: (d.forderungen.wert ?? []).map(\.stand),
            getraenkeLaufendCents: Startseite.sumOpenDrinks(d.getraenke.wert ?? [])
        )
    }

    /// Der Knopf unter "Bankverbindung & Mandat" oder der Satz, warum nicht.
    static func mandatAktion(_ d: KontoInhalt) -> MandatAktion {
        Mandatregeln.mandatAktion(stand: (d.mandat.wert ?? nil)?.mandat?.stand, vorschau: d.vorschau.wert ?? nil)
    }

    static let mandatErsetzt = "Mit dem neuen Mandat wird dein bisheriges automatisch widerrufen."

    /// Im Konto einer anderen Person: Das Mandat gehoert zum eigenen Konto.
    static let mandatEigenes = "Dein eigenes Mandat änderst du in deinem Konto."

    /// Was vor dem neuen Mandat zu sagen ist, wie im Blatt im Web.
    static func mandatHinweise(_ d: KontoInhalt) -> [String] {
        let m = d.mandat.wert ?? nil
        return [
            mandatAktiv(m) ? mandatErsetzt : nil,
            m.flatMap { Mandatregeln.laufendeEinzuegeText($0, vorWechsel: true) },
            Mandatregeln.zahlerWechselText((d.beitrag.wert ?? nil)?.zahler),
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
     * Fuer eine gewaehlte andere Person: wer zahlt und ob dafuer ein Mandat da
     * ist (mein_beitrag.zahler, Teil 21, S7/W10), wie konto/abrechnung im Web.
     * Ohne Zahler nil.
     */
    static func zahlerText(_ z: BeitragsZahler?) -> String? {
        guard let z else { return nil }
        guard z.hatMandat else { return mandatFehlt }
        if z.selbst { return "Mandat aktiv" }
        return "Zahlt \("\(z.vorname) \(z.nachname)".trimmingCharacters(in: .whitespaces)) · Mandat aktiv"
    }

    /**
     * Die Zeile "SEPA-Lastschrift" auf der Abrechnungsseite: fuer die eigene
     * Person das letzte eigene Mandat mit seiner Marke ("Mandat aktiv · IBAN
     * •••• 0007", "Mandat widerrufen · IBAN •••• 0007"; Teil 23, Z-m),
     * mandatFehlt nur, wenn es nie eines gab; fuer eine andere der Zahler.
     * Nach einem Ladefehler oder ohne Zahler keine Zeile.
     */
    static func abrechnungSepa(eigene: Bool, mandat: Abschnitt<MeinMandat?>, beitrag: Abschnitt<MeinBeitrag?>) -> String? {
        if eigene {
            guard mandat.fehler == nil else { return nil }
            guard let m = (mandat.wert ?? nil)?.mandat else { return mandatFehlt }
            let ende = m.ibanEnde ?? ""
            return ende.isEmpty ? mandatMarke(m) : "\(mandatMarke(m)) · IBAN •••• \(ende)"
        }
        return zahlerText((beitrag.wert ?? nil)?.zahler)
    }

    /// Der Satz unter den Posten: der Einzug ueber "dein" Mandat nur, wenn es das eigene, aktive gibt.
    static func abrechnungFuss(eigene: Bool, mandat: Abschnitt<MeinMandat?>?) -> String {
        let getraenke = "Die Getränke des laufenden Monats kommen mit dem nächsten Einzug."
        guard eigene, mandatAktiv(mandat?.wert ?? nil) else { return getraenke }
        return "Der Einzug läuft über dein SEPA-Mandat. \(getraenke)"
    }

    /// Was das Blatt "Bankverbindung & Mandat" zeigt.
    enum BankAnzeige: Equatable {
        case fehler(String)
        /// Das letzte eigene Mandat mit Bankdaten und Marke, auch widerrufen oder erloschen.
        case mandat(MeinMandat)
        /// Ein Satz statt der Bankdaten: kein Mandat oder der Zahler einer anderen Person.
        case satz(String)
    }

    /**
     * Fuer die eigene Person das letzte eigene Mandat (mein_mandat, ohne Kopf)
     * mit seiner Marke, auch wenn es widerrufen oder erloschen ist (Teil 23,
     * Z-m, wie /konto/bank im Web); mandatFehlt nur, wenn es nie eines gab. Ist eine andere Person gewaehlt,
     * gehoert mein_mandat nicht zu ihr: dann nur, wer fuer sie zahlt und ob
     * dafuer ein Mandat da ist (mein_beitrag.zahler), ohne Bankdaten.
     */
    static func bankAnzeige(eigene: Bool, mandat: Abschnitt<MeinMandat?>?, beitrag: Abschnitt<MeinBeitrag?>?) -> BankAnzeige {
        if eigene {
            if let f = mandat?.fehler { return .fehler(f) }
            if let m = mandat?.wert ?? nil, m.mandat != nil { return .mandat(m) }
            return .satz(mandatFehlt)
        }
        if let f = beitrag?.fehler { return .fehler(f) }
        return .satz(zahlerText((beitrag?.wert ?? nil)?.zahler) ?? mandatFehlt)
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

    /// "Gilt auch für Lena und Tom", wenn das Mandat fuer weitere Personen gilt.
    static func zahltFuerText(_ m: MeinMandat) -> String? {
        let namen = m.zahltFuer.map(\.vorname).filter { !$0.isEmpty }
        guard let letzter = namen.last else { return nil }
        return "Gilt auch für " + (namen.count == 1 ? letzter : namen.dropLast().joined(separator: ", ") + " und " + letzter)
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
        let teile = tag.split(separator: "-")
        guard teile.count == 3 else { return wert }
        return "\(teile[2]).\(teile[1]).\(teile[0])"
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

    // MARK: - Tennis

    static let tennisErklaerung = Profil.lkWichtigText
    static let tennisLeer = "Noch keine Angaben"

    /// "LK14,5 · nuLiga 12345678", ohne Angaben "Noch keine Angaben".
    static func tennisUebersicht(_ p: MeinProfil?) -> String {
        Profil.tennisKurzfassung(lk: p?.lk, nuligaId: p?.nuligaId)
    }
}
