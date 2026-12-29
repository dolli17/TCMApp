/**
 * Die Abrechnung im Konto: Forderungen und Mandat
 *
 * Portierung der Leser aus packages/core/src/abrechnung.ts, wie
 * kern/Abrechnung.kt der Android-App. Eine gescheiterte Abfrage ist nicht
 * "nichts offen" (B14): schlaegt eine Quelle fehl, zeigt das Konto weder
 * Anzahl noch Summe (TCM-42).
 */

import Foundation

/// Eine Forderung, wie private.forderung_zeile sie liefert (meine_forderungen).
struct ForderungZeile: Equatable, Sendable, Identifiable {
    let id: String
    /// Enum forderungsart
    let art: String
    let zeitraum: String?
    let bezeichnung: String
    let betragCent: Int
    let faelligAb: String
    /// Enum forderungsstand
    let stand: String
    /// Einzugstag der laufenden Lastschrift, sonst nil
    let einzugstag: String?
}

struct Mandat: Equatable, Sendable {
    let id: String
    let referenz: String
    let erteiltAm: String
    /// Enum mandatsstand
    let stand: String
    let beendetAm: String?
    let inhaber: String?
    let bank: String?
    let ibanEnde: String?
}

/// Was schon in einer Bankdatei steckt oder bei der Bank liegt: Ein Wechsel des Mandats aendert es nicht mehr (TCM-123).
struct LaufendeLastschrift: Equatable, Sendable {
    let einzugstag: String
    let betragCent: Int
    let mandatId: String
    let ibanEnde: String?
}

struct MeinMandat: Equatable, Sendable {
    /// Das laufende Mandat, sonst das juengste; nil ohne Mandat.
    var mandat: Mandat?
    var laufendeLastschriften: [LaufendeLastschrift] = []
}

/// Stand fuer die Zeile im Konto (AbrechnungKurz).
enum AbrechnungKurz: Equatable, Sendable {
    case fehler
    case stand(posten: Int, summeCents: Int, zurueck: Int)
}

enum Abrechnung {
    private static func forderungZeileLesen(_ o: [String: JSONWert]) -> ForderungZeile {
        ForderungZeile(
            id: Leser.text(o["id"]),
            art: Leser.text(o["art"]),
            zeitraum: Leser.textOderNil(o["zeitraum"]),
            bezeichnung: Leser.text(o["bezeichnung"]),
            betragCent: Leser.ganz(o["betrag_cent"]),
            faelligAb: Leser.text(o["faellig_ab"]),
            stand: Leser.text(o["stand"]),
            einzugstag: Leser.textOderNil(o["einzugstag"])
        )
    }

    /// Antwort von meine_forderungen(). Wirft nie.
    static func meineForderungenLesen(_ json: JSONWert?) -> [ForderungZeile] {
        Leser.objektListe(json, forderungZeileLesen)
    }

    /// Antwort von mein_mandat(). Wirft nie.
    static func meinMandatLesen(_ json: JSONWert?) -> MeinMandat {
        let o = Leser.objekt(json)
        return MeinMandat(
            mandat: Leser.objektOderNil(o["mandat"]).map { m in
                Mandat(
                    id: Leser.text(m["id"]),
                    referenz: Leser.text(m["referenz"]),
                    erteiltAm: Leser.text(m["erteilt_am"]),
                    stand: Leser.text(m["stand"]),
                    beendetAm: Leser.textOderNil(m["beendet_am"]),
                    inhaber: Leser.textOderNil(m["inhaber"]),
                    bank: Leser.textOderNil(m["bank"]),
                    ibanEnde: Leser.textOderNil(m["iban_ende"])
                )
            },
            laufendeLastschriften: Leser.objektListe(o["laufende_lastschriften"]) {
                LaufendeLastschrift(
                    einzugstag: Leser.text($0["einzugstag"]), betragCent: Leser.ganz($0["betrag_cent"]),
                    mandatId: Leser.text($0["mandat_id"]), ibanEnde: Leser.textOderNil($0["iban_ende"])
                )
            }
        )
    }

    /// Offen ist, was noch zu zahlen ist (wie private.konto_loeschen_hindernisse).
    private static let offeneStaende: Set<String> = ["offen", "ruecklaeufer", "zur_klaerung", "angekuendigt", "im_einzug"]

    /// Eine Lastschrift kam zurueck, und noch ist nichts erledigt.
    private static let zurueckStaende: Set<String> = ["ruecklaeufer", "zur_klaerung"]

    static func istOffeneForderung(_ stand: String) -> Bool { offeneStaende.contains(stand) }

    static func istZurueck(_ stand: String) -> Bool { zurueckStaende.contains(stand) }

    /**
     * Der Stand fuer die Zeile im Konto. Die Getraenke des laufenden Monats sind
     * noch keine Forderung, zaehlen aber als ein Posten mit.
     */
    static func abrechnungKurz(fehler: Bool, forderungen: [ForderungZeile], getraenkeLaufendCents: Int) -> AbrechnungKurz {
        if fehler { return .fehler }
        let offen = forderungen.filter { istOffeneForderung($0.stand) }
        return .stand(
            posten: offen.count + (getraenkeLaufendCents > 0 ? 1 : 0),
            summeCents: offen.reduce(0) { $0 + $1.betragCent } + getraenkeLaufendCents,
            zurueck: offen.filter { istZurueck($0.stand) }.count
        )
    }

    struct Anteil: Equatable, Sendable {
        let titel: String
        let cent: Int
    }

    /// Nur angekündigte oder laufende Einzüge nach Termin gruppieren. Ein Datum bei Rückläufern bleibt unberücksichtigt.
    static func abrechnungsAnteile(_ forderungen: [ForderungZeile], laufend: Int) -> [Anteil] {
        var termine: [String: Int] = [:]
        var zurueck = 0
        var undatiert = 0
        for f in forderungen where istOffeneForderung(f.stand) {
            if istZurueck(f.stand) {
                zurueck += f.betragCent
            } else if let tag = f.einzugstag, !tag.isEmpty, ["angekuendigt", "im_einzug"].contains(f.stand) {
                termine[tag, default: 0] += f.betragCent
            } else {
                undatiert += f.betragCent
            }
        }
        var zeilen = termine.keys.sorted().map { Anteil(titel: "Einzug am \(datumDe($0))", cent: termine[$0] ?? 0) }
        if zurueck != 0 { zeilen.append(Anteil(titel: "Zurückgebucht", cent: zurueck)) }
        if undatiert != 0 { zeilen.append(Anteil(titel: "Ohne Einzugstermin", cent: undatiert)) }
        if laufend != 0 { zeilen.append(Anteil(titel: "Getränke · läuft noch", cent: laufend)) }
        return zeilen
    }

    /// "2026-12-31" → "31.12.2026"
    static func datumDe(_ tag: String) -> String {
        let teile = tag.split(separator: "-")
        guard teile.count == 3 else { return tag }
        return "\(teile[2]).\(teile[1]).\(teile[0])"
    }

    /// Hinweis bei zurueckgegebenen Lastschriften.
    static func ruecklastschriftText(_ anzahl: Int) -> String? {
        guard anzahl > 0 else { return nil }
        let wer = anzahl == 1 ? "Eine Lastschrift kam zurück" : "\(anzahl) Lastschriften kamen zurück"
        return "\(wer) – die Beträge sind wieder offen. Bitte melde dich beim Verein, damit wir das klären können."
    }
}
