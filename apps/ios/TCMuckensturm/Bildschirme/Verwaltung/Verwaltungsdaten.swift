/**
 * Was die Verwaltung von Supabase liest und schreibt
 *
 * Vertrag: docs/native/app-api.md, Abschnitt "Sperren und Serien". Nur
 * RPCs (plaetze_uebersicht, serien_uebersicht, sperrung_anlegen,
 * serie_vorschau, serie_anlegen, serie_aendern, serie_beenden); jede davon
 * prueft die Platzrechte selbst. Die Sperrarten kommen aus
 * belegungsarten_aktiv, Oeffnung und Schluss aus buchungsregeln. Ohne Kopf:
 * die Verwaltung handelt immer als die angemeldete Person.
 *
 * Lesen wirft den uebersetzten Satz als `Meldung`, Schreiben gibt ein
 * `PlatzErgebnis` zurueck und wirft nie.
 */

import Foundation
import Supabase

// MARK: - Modelle

/// Eine Zeile aus plaetze_uebersicht, auch stillgelegte Plaetze.
struct VerwalteterPlatz: Decodable, Equatable, Identifiable, Sendable {
    let id: String
    var name: String?
    var kurzname: String?
    var zusatz: String?
    var position: Int?
    var aktivWert: Bool?
    var offeneBelegungen: Int?

    enum CodingKeys: String, CodingKey {
        case id, name, kurzname, zusatz, position
        case aktivWert = "aktiv"
        case offeneBelegungen = "offene_belegungen"
    }

    var aktiv: Bool { aktivWert ?? true }
}

/// Eine Zeile aus serien_uebersicht. Uhrzeiten als "HH:MM:SS".
struct Serie: Decodable, Equatable, Identifiable, Sendable {
    let id: String
    var platzName: String?
    var artName: String?
    var titel: String?
    var wochentag: Int?
    var beginn: String?
    var ende: String?
    var gueltigAb: String?
    var gueltigBis: String?
    var kuenftige: Int?

    enum CodingKeys: String, CodingKey {
        case id, titel, wochentag, beginn, ende, kuenftige
        case platzName = "platz_name"
        case artName = "art_name"
        case gueltigAb = "gueltig_ab"
        case gueltigBis = "gueltig_bis"
    }
}

/// Ein Termin aus serie_vorschau; belegung_id gesetzt heisst: da liegt etwas im Weg.
struct SerienTermin: Decodable, Equatable, Sendable {
    let beginn: String
    let ende: String
    var belegungId: String?
    var belegtVon: String?
    var sorte: String?

    enum CodingKeys: String, CodingKey {
        case beginn, ende, sorte
        case belegungId = "belegung_id"
        case belegtVon = "belegt_von"
    }
}

/// Alles, was die Seite auf einmal laedt.
struct VerwaltungsStand: Equatable, Sendable {
    var plaetze: [VerwalteterPlatz]
    /// Aktive Sperrarten fuer Sperren und Serien, nach position
    var blockungsarten: [Buchungsart]
    var serien: [Serie]
    var zustand: [String: PlatzJetzt]
    /// "HH:MM"
    var oeffnung: String
    var schluss: String

    var aktivePlaetze: [VerwalteterPlatz] { plaetze.filter(\.aktiv) }
}

/// Was sperrung_anlegen, serie_anlegen und serie_aendern zurueckgeben.
private struct Anzahlen: Decodable {
    let angelegt: Int?
    let verdraengt: Int?
    let abgesagt: Int?
}

// MARK: - Laden und Schreiben

struct Verwaltungsdaten: Sendable {
    let rpc: Rpc

    init(client: SupabaseClient) { self.rpc = Rpc(client: client) }

    private var start: Startdaten { Startdaten(rpc) }

    /// ich() fuer Sichtbarkeit und den Weg ins Web.
    func ich() async throws -> Ich? {
        try await start.ich()
    }

    /**
     * Plaetze, Arten, Serien, Regeln und der Tagesplan von heute.
     * Die Plaetze tragen die Seite; faellt nur der Tagesplan aus, fehlt bloss
     * der Zustand "gesperrt bis ...".
     */
    func laden(jetzt: Date = Date()) async throws -> VerwaltungsStand {
        async let plaetze = plaetze()
        async let arten = Platzdaten(rpc).sperrarten()
        async let serien: [Serie] = rpc.liste("serien_uebersicht")
        async let plan = try? start.tagesplan(Zeit.berlinDay(jetzt))
        async let regeln = start.buchungsregeln()

        let p = try await plaetze
        let e = try await regeln
        return VerwaltungsStand(
            plaetze: p,
            blockungsarten: try await arten,
            serien: try await serien,
            zustand: VerwaltungLogik.zustandJetzt(await plan ?? [], jetzt: jetzt),
            oeffnung: VerwaltungLogik.uhrzeit(e?.oeffnung, ersatz: "08:00"),
            schluss: VerwaltungLogik.uhrzeit(e?.schluss, ersatz: "21:00")
        )
    }

    private func plaetze() async throws -> [VerwalteterPlatz] {
        do {
            return try await rpc.liste("plaetze_uebersicht")
        } catch {
            throw Meldung(text: "Die Plätze konnten nicht geladen werden. (\(Meldung.aus(error).text))")
        }
    }

    // MARK: Sperren

    /**
     * Einen Zeitraum auf mehreren Plaetzen sperren. Zweistufig: ohne
     * `verdraengen` lehnt die Datenbank ab, sobald Buchungen im Weg liegen,
     * und nennt ihre Zahl (`kollisionen`). Erst der zweite Aufruf raeumt sie weg.
     */
    func sperre(
        platzIds: [String], tag: String, von: String, bis: String, artCode: String, grund: String, verdraengen: Bool
    ) async -> PlatzErgebnis {
        let zeiten: (von: Date, bis: Date)
        switch VerwaltungLogik.pruefeSperre(tag: tag, von: von, bis: bis) {
        case let .failure(m): return PlatzErgebnis(ok: false, meldung: m.text)
        case let .success(z): zeiten = z
        }
        var p: RpcParameter = [
            "p_plaetze": .array(platzIds.map { .string($0) }), "p_von": .string(Zeit.iso(zeiten.von)),
            "p_bis": .string(Zeit.iso(zeiten.bis)), "p_art": .string(artCode), "p_verdraengen": .bool(verdraengen),
        ]
        p.wennDa("p_titel", Platzplan.nichtLeer(grund))
        do {
            let zeilen: [Anzahlen] = try await rpc.liste("sperrung_anlegen", p)
            return PlatzErgebnis(ok: true, meldung: VerwaltungLogik.gesperrtMeldung(
                angelegt: zeilen.first?.angelegt ?? 0, verdraengt: zeilen.first?.verdraengt ?? 0
            ))
        } catch {
            let satz = Meldung.aus(error).text
            return PlatzErgebnis(ok: false, meldung: satz, kollisionen: PlaetzeLogik.kollisionen(aus: satz))
        }
    }

    // MARK: Serien

    /// Reine Leseoperation, aendert nichts - auch nicht bei Konflikten.
    func vorschau(_ f: SerienEingabe) async -> Result<[SerienTermin], Meldung> {
        let w: SerienWerte
        switch VerwaltungLogik.pruefeSerie(f) {
        case let .failure(m): return .failure(m)
        case let .success(werte): w = werte
        }
        do {
            let termine: [SerienTermin] = try await rpc.liste("serie_vorschau", [
                "p_platz": .string(w.courtId), "p_wochentag": .integer(w.weekday), "p_beginn": .string(w.startTime),
                "p_ende": .string(w.endTime), "p_gueltig_ab": .string(w.validFrom), "p_gueltig_bis": .string(w.validTo),
            ])
            return .success(termine)
        } catch {
            return .failure(Meldung.aus(error))
        }
    }

    /// Ohne `verdraengen` bricht die Datenbank bei einer Kollision ab.
    func legeSerieAn(_ f: SerienEingabe, verdraengen: Bool) async -> PlatzErgebnis {
        let w: SerienWerte
        switch VerwaltungLogik.pruefeSerie(f) {
        case let .failure(m): return PlatzErgebnis(ok: false, meldung: m.text)
        case let .success(werte): w = werte
        }
        do {
            let zeilen: [Anzahlen] = try await rpc.liste("serie_anlegen", [
                "p_platz": .string(w.courtId), "p_art": .string(w.bookingTypeCode), "p_wochentag": .integer(w.weekday),
                "p_beginn": .string(w.startTime), "p_ende": .string(w.endTime), "p_gueltig_ab": .string(w.validFrom),
                "p_gueltig_bis": .string(w.validTo), "p_titel": .string(w.title), "p_verdraengen": .bool(verdraengen),
            ])
            return PlatzErgebnis(ok: true, meldung: VerwaltungLogik.serieAngelegtMeldung(
                angelegt: zeilen.first?.angelegt ?? 0, verdraengt: zeilen.first?.verdraengt ?? 0
            ))
        } catch {
            return PlatzErgebnis(ok: false, meldung: Meldung.aus(error).text)
        }
    }

    /**
     * Uhrzeit, Titel oder Enddatum aendern. Zweistufig wie das Sperren: ohne
     * `verdraengen` nennt die Datenbank die Zahl der Kollisionen.
     */
    func aendereSerie(
        id: String, startTime: String, endTime: String, titel: String, validTo: String, verdraengen: Bool
    ) async -> PlatzErgebnis {
        guard let von = VerwaltungLogik.normZeit(startTime), let bis = VerwaltungLogik.normZeit(endTime) else {
            return PlatzErgebnis(ok: false, meldung: VerwaltungLogik.keineZeit)
        }
        var p: RpcParameter = [
            "p_id": .string(id), "p_beginn": .string(von), "p_ende": .string(bis), "p_titel": .string(titel),
            "p_verdraengen": .bool(verdraengen),
        ]
        if !validTo.trimmingCharacters(in: .whitespaces).isEmpty {
            guard let iso = VerwaltungLogik.deutschZuIso(validTo) else {
                return PlatzErgebnis(ok: false, meldung: VerwaltungLogik.keinDatum)
            }
            p["p_gueltig_bis"] = .string(iso)
        }
        do {
            let zeilen: [Anzahlen] = try await rpc.liste("serie_aendern", p)
            return PlatzErgebnis(ok: true, meldung: VerwaltungLogik.serieGeaendertMeldung(
                neu: zeilen.first?.angelegt ?? 0, verdraengt: zeilen.first?.verdraengt ?? 0
            ))
        } catch {
            let satz = Meldung.aus(error).text
            return PlatzErgebnis(ok: false, meldung: satz, kollisionen: VerwaltungLogik.terminKollisionen(aus: satz))
        }
    }

    /// Beenden statt Loeschen: vergangene Termine bleiben als Beleg stehen.
    func beendeSerie(_ id: String) async -> PlatzErgebnis {
        do {
            let weg: Int = try await rpc.wert("serie_beenden", ["p_id": .string(id)])
            return PlatzErgebnis(ok: true, meldung: VerwaltungLogik.serieBeendetMeldung(weg))
        } catch {
            return PlatzErgebnis(ok: false, meldung: Meldung.aus(error).text)
        }
    }
}
