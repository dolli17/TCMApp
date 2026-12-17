/**
 * Die Abrechnung im Konto: Forderungen, Lastschriften, Mandat und Beitrag
 *
 * Portierung der Leser aus packages/core/src/abrechnung.ts, wie
 * kern/Abrechnung.kt der Android-App. mein_beitrag und meine_forderungen
 * nehmen den Kopf aus IchLogik.abrechnungKopf, alle anderen handelnKopf bzw.
 * keinen. Eine gescheiterte Abfrage ist nicht "nichts offen" (B14): schlaegt
 * eine Quelle fehl, zeigt das Konto weder Anzahl noch Summe (TCM-42).
 */

import Foundation

/// Eine Forderung, wie private.forderung_zeile sie liefert (meine_forderungen).
struct ForderungZeile: Equatable, Sendable, Identifiable {
    let id: String
    let personId: String
    /// Vorname der Person
    let person: String
    /// Enum forderungsart
    let art: String
    let zeitraum: String?
    let bezeichnung: String
    let betragCent: Int
    let faelligAb: String
    /// Enum forderungsstand
    let stand: String
    let stornoGrund: String?
    /// Einzugstag der laufenden Lastschrift, sonst nil
    let einzugstag: String?
    /// Name des Zahlers, wenn nicht die Person selbst zahlt
    let zahlt: String?
}

struct LastschriftPosten: Equatable, Sendable {
    let bezeichnung: String
    let betragCent: Int
    let vorname: String
}

struct MeineLastschrift: Equatable, Sendable, Identifiable {
    let id: String
    let einzugstag: String
    let betragCent: Int
    /// Enum lastschriftstand
    let stand: String
    let mandatsreferenz: String
    let rueckgabeDatum: String?
    let posten: [LastschriftPosten]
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

struct ZahltFuer: Equatable, Sendable {
    let id: String
    let vorname: String
    let nachname: String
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
    var brauchtMandat = false
    var zahltFuer: [ZahltFuer] = []
    var laufendeLastschriften: [LaufendeLastschrift] = []
}

struct Beitragsart: Equatable, Sendable {
    let id: String
    let name: String
    let gueltigAb: String
    let gueltigBis: String?
    let jahr: Int
    let betragCent: Int?
    let anteilProzent: Double?
}

struct NaechsteBeitragsart: Equatable, Sendable {
    let id: String
    let name: String
    let ab: String
    let betragCent: Int?
}

/// Wer fuer die Person zahlt und ob er heute ein gueltiges Mandat hat (mein_beitrag.zahler, Teil 21, S7). Ohne Bankdaten.
struct BeitragsZahler: Equatable, Sendable {
    let personId: String
    let vorname: String
    let nachname: String
    /// Die Person zahlt selbst.
    let selbst: Bool
    let hatMandat: Bool
}

struct MeinBeitrag: Equatable, Sendable {
    var personId = ""
    var mitgliedschaftId: String?
    var beitragsart: Beitragsart?
    var naechste: NaechsteBeitragsart?
    var partner: String?
    var zahler: BeitragsZahler?
}

/// Stand fuer die Zeile im Konto (AbrechnungKurz).
enum AbrechnungKurz: Equatable, Sendable {
    case fehler
    case stand(posten: Int, summeCents: Int, zurueck: Int)
}

/// Die Forderungen einer Person, fuer die Abrechnung des Zahlers.
struct ForderungenEinerPerson: Equatable, Sendable {
    let personId: String
    let person: String
    var forderungen: [ForderungZeile]
}

enum Abrechnung {
    static func forderungZeileLesen(_ o: [String: JSONWert]) -> ForderungZeile {
        ForderungZeile(
            id: Leser.text(o["id"]),
            personId: Leser.text(o["person_id"]),
            person: Leser.text(o["person"]),
            art: Leser.text(o["art"]),
            zeitraum: Leser.textOderNil(o["zeitraum"]),
            bezeichnung: Leser.text(o["bezeichnung"]),
            betragCent: Leser.ganz(o["betrag_cent"]),
            faelligAb: Leser.text(o["faellig_ab"]),
            stand: Leser.text(o["stand"]),
            stornoGrund: Leser.textOderNil(o["storno_grund"]),
            einzugstag: Leser.textOderNil(o["einzugstag"]),
            zahlt: Leser.textOderNil(o["zahlt"])
        )
    }

    /// Antwort von meine_forderungen(). Wirft nie.
    static func meineForderungenLesen(_ json: JSONWert?) -> [ForderungZeile] {
        Leser.objektListe(json, forderungZeileLesen)
    }

    /// Antwort von meine_lastschriften(). Wirft nie.
    static func meineLastschriftenLesen(_ json: JSONWert?) -> [MeineLastschrift] {
        Leser.objektListe(json) { o in
            MeineLastschrift(
                id: Leser.text(o["id"]),
                einzugstag: Leser.text(o["einzugstag"]),
                betragCent: Leser.ganz(o["betrag_cent"]),
                stand: Leser.text(o["stand"]),
                mandatsreferenz: Leser.text(o["mandatsreferenz"]),
                rueckgabeDatum: Leser.textOderNil(o["rueckgabe_datum"]),
                posten: Leser.objektListe(o["posten"]) { p in
                    LastschriftPosten(bezeichnung: Leser.text(p["bezeichnung"]), betragCent: Leser.ganz(p["betrag_cent"]), vorname: Leser.text(p["vorname"]))
                }
            )
        }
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
            brauchtMandat: Leser.wahr(o["braucht_mandat"]),
            zahltFuer: Leser.objektListe(o["zahlt_fuer"]) {
                ZahltFuer(id: Leser.text($0["id"]), vorname: Leser.text($0["vorname"]), nachname: Leser.text($0["nachname"]))
            },
            laufendeLastschriften: Leser.objektListe(o["laufende_lastschriften"]) {
                LaufendeLastschrift(
                    einzugstag: Leser.text($0["einzugstag"]), betragCent: Leser.ganz($0["betrag_cent"]),
                    mandatId: Leser.text($0["mandat_id"]), ibanEnde: Leser.textOderNil($0["iban_ende"])
                )
            }
        )
    }

    /// Antwort von mein_beitrag(). Wirft nie.
    static func meinBeitragLesen(_ json: JSONWert?) -> MeinBeitrag {
        let o = Leser.objekt(json)
        return MeinBeitrag(
            personId: Leser.text(o["person_id"]),
            mitgliedschaftId: Leser.textOderNil(o["mitgliedschaft_id"]),
            beitragsart: Leser.objektOderNil(o["beitragsart"]).map { b in
                Beitragsart(
                    id: Leser.text(b["id"]),
                    name: Leser.text(b["name"]),
                    gueltigAb: Leser.text(b["gueltig_ab"]),
                    gueltigBis: Leser.textOderNil(b["gueltig_bis"]),
                    jahr: Leser.ganz(b["jahr"]),
                    betragCent: Leser.ganzOderNil(b["betrag_cent"]),
                    anteilProzent: Leser.zahlOderNil(b["anteil_prozent"])
                )
            },
            naechste: Leser.objektOderNil(o["naechste"]).map { n in
                NaechsteBeitragsart(id: Leser.text(n["id"]), name: Leser.text(n["name"]), ab: Leser.text(n["ab"]), betragCent: Leser.ganzOderNil(n["betrag_cent"]))
            },
            partner: Leser.objektOderNil(o["partner"]).map { Leser.text($0["name"]) },
            zahler: Leser.objektOderNil(o["zahler"]).map { z in
                BeitragsZahler(
                    personId: Leser.text(z["person_id"]),
                    vorname: Leser.text(z["vorname"]),
                    nachname: Leser.text(z["nachname"]),
                    selbst: Leser.wahr(z["selbst"]),
                    hatMandat: Leser.wahr(z["hat_mandat"])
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

    /// Hinweis bei zurueckgegebenen Lastschriften.
    static func ruecklastschriftText(_ anzahl: Int) -> String? {
        guard anzahl > 0 else { return nil }
        let wer = anzahl == 1 ? "Eine Lastschrift kam zurück" : "\(anzahl) Lastschriften kamen zurück"
        return "\(wer) – die Beträge sind wieder offen. Bitte melde dich beim Verein, damit wir das klären können."
    }

    /// Nach Person gruppiert, die eigene zuerst (forderungenNachPerson).
    static func forderungenNachPerson(_ liste: [ForderungZeile], eigenePersonId: String? = nil) -> [ForderungenEinerPerson] {
        var gruppen: [ForderungenEinerPerson] = []
        for f in liste {
            if let i = gruppen.firstIndex(where: { $0.personId == f.personId }) {
                gruppen[i].forderungen.append(f)
            } else {
                gruppen.append(ForderungenEinerPerson(personId: f.personId, person: f.person, forderungen: [f]))
            }
        }
        func istEigene(_ g: ForderungenEinerPerson) -> Bool {
            if let eigenePersonId, !eigenePersonId.isEmpty { return g.personId == eigenePersonId }
            return g.forderungen.allSatisfy { $0.zahlt == nil }
        }
        return gruppen.filter(istEigene) + gruppen.filter { !istEigene($0) }
    }
}
