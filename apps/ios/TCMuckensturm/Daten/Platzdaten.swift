/**
 * Was der Tab Plaetze von Supabase liest und schreibt
 *
 * Vertrag: docs/native/app-api.md, Abschnitt Plaetze, und app-api.json. Nur
 * RPCs, alle ueber Rpc.
 *
 * Lesende Aufrufe werfen den uebersetzten Satz als `Meldung`; schreibende
 * geben ein `PlatzErgebnis` zurueck, dessen Meldung im Blatt oder als
 * Hinweis erscheint. Tagesplan, Plaetze, Regeln und Buchungsarten liest
 * Startdaten.
 */

import Foundation
import Supabase

extension TagesBelegung: PlanSlot, BuchungsSlot, Identifiable {
    var id: String { belegungId }
}

// MARK: - Modelle

/// Die eine Zeile aus mein_kontingent. erlaubt 0 heisst: unbegrenzt.
struct Kontingent: Decodable, Equatable, Sendable {
    var belegt: Int
    var erlaubt: Int

    static let leer = Kontingent(belegt: 0, erlaubt: 0)

    init(belegt: Int, erlaubt: Int) {
        self.belegt = belegt
        self.erlaubt = erlaubt
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        belegt = (try? c.decodeIfPresent(Int.self, forKey: .belegt)) ?? 0
        erlaubt = (try? c.decodeIfPresent(Int.self, forKey: .erlaubt)) ?? 0
    }

    enum CodingKeys: String, CodingKey { case belegt, erlaubt }
}

/// Eine Zeile aus verzeichnis.
struct Mitglied: Decodable, Equatable, Identifiable, Sendable {
    let id: String
    var vorname: String?
    var nachname: String?

    var name: String { "\(vorname ?? "") \(nachname ?? "")".trimmingCharacters(in: .whitespaces) }
}

/// Was sperrung_anlegen und sperrung_aendern zurueckgeben.
private struct SperrErgebnis: Decodable {
    let angelegt: Int?
    let verdraengt: Int?
}

/**
 * Ausgang einer schreibenden Aktion. Bei einer Sperrung, der Buchungen im
 * Weg liegen, steht deren Zahl in `kollisionen` - dann fragt das Blatt nach.
 */
struct PlatzErgebnis: Equatable, Sendable {
    let ok: Bool
    let meldung: String
    var kollisionen: Int?
    /// Nichts von der Datenbank gehoert: Es kann trotzdem geklappt haben.
    var ohneAntwort = false
}

extension Buchungsart {
    /// Die Spielform fuer die Besetzungsregeln (bookingTypeInfo).
    var info: BookingTypeInfo {
        BookingTypeInfo(
            code: schluessel, name: name ?? schluessel, durationMinutes: dauerMinuten ?? 60, minPlayers: minSpieler ?? 2,
            maxPlayers: maxSpieler ?? 2, requiresPartner: mitspielerPflicht ?? true
        )
    }
}

// MARK: - Laden und Schreiben

struct Platzdaten: Sendable {
    let rpc: Rpc

    init(_ rpc: Rpc) { self.rpc = rpc }

    init(client: SupabaseClient) { self.rpc = Rpc(client: client) }

    var start: Startdaten { Startdaten(rpc) }

    static let gebucht = "Platz gebucht."
    static let eingetragen = "Du bist eingetragen. Viel Spaß!"

    /// Fuehrt eine schreibende RPC aus; jeder Fehler wird zur Meldung im PlatzErgebnis.
    private func schreibe(_ erfolg: String, _ name: String, _ p: RpcParameter) async -> PlatzErgebnis {
        if let fehler = await rpc.schreiben(name, p) { return PlatzErgebnis(ok: false, meldung: fehler) }
        return PlatzErgebnis(ok: true, meldung: erfolg)
    }

    /// Wie `schreibe`, glaubt aber nur der Datenbank und trennt ihr Nein von einer fehlenden Antwort.
    private func versuche(_ erfolg: String, _ name: String, _ p: RpcParameter, gibtKennung: Bool = false) async -> PlatzErgebnis {
        let fehler = await rpc.versuche(name, p, gibtKennung: gibtKennung)
        return PlatzErgebnis(ok: fehler == nil, meldung: fehler?.text ?? erfolg, ohneAntwort: fehler?.ohneAntwort == true)
    }

    /// Ohne Zeile gilt {0, 0}, also unbegrenzt.
    func kontingent() async throws -> Kontingent {
        try await rpc.ersteZeile("mein_kontingent") ?? .leer
    }

    /// Die Kategorien einer Sperrung, die erste ist die Vorgabe.
    func sperrarten() async throws -> [Buchungsart] {
        try await rpc.liste("belegungsarten_aktiv", ["p_sorte": .string("sperrung")])
    }

    /// Alle Mitglieder fuer die Mitspielersuche - gesucht wird in der App.
    func verzeichnis() async throws -> [Mitglied] {
        try await rpc.liste("verzeichnis")
    }

    /// Rollen und Platzrechte aus ich().
    func ich() async throws -> Ich {
        try await start.ich()
    }

    // MARK: Buchen

    /**
     * Beginn als Zeitpunkt aus berlinTime - nie in der Zeitzone des Geraets.
     * Der Filter zaehlt nur, wenn Mitspieler gesucht werden. Ohne Grenze
     * fehlen p_lk_von, p_lk_bis und p_fuer.
     */
    func bucheplatz(
        courtId: String, beginn: Date, typ: String, mitspieler: [String], gaeste: [String], sucheMitspieler: Bool,
        filter: Suchfilter = .offen
    ) async -> PlatzErgebnis {
        let f = sucheMitspieler ? filter : .offen
        var p: RpcParameter = [
            "p_platz": .string(courtId), "p_beginn": .string(Zeit.iso(beginn)), "p_art": .string(typ),
            "p_mitspieler": .array(mitspieler.map { .string($0) }), "p_gaeste": .array(gaeste.map { .string($0) }),
            "p_sucht": .bool(sucheMitspieler),
        ]
        p.wennDa("p_lk_von", f.paramVon)
        p.wennDa("p_lk_bis", f.paramBis)
        p.wennDa("p_fuer", f.paramFuer)
        return await versuche(Self.gebucht, "buchung_anlegen", p, gibtKennung: true)
    }

    /// Tauscht die Mitspieler komplett aus; leere Gastnamen fallen weg.
    func aendereMitspieler(bookingId: String, mitglieder: [String], gaeste: [String]) async -> PlatzErgebnis {
        let namen = gaeste.map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        return await schreibe("Mitspieler aktualisiert.", "buchung_mitspieler_setzen", [
            "p_id": .string(bookingId), "p_mitspieler": .array(mitglieder.map { .string($0) }),
            "p_gaeste": .array(namen.map { .string($0) }),
        ])
    }

    private func mitGrund(_ id: String, _ grund: String?) -> RpcParameter {
        var p: RpcParameter = ["p_id": .string(id)]
        p.wennDa("p_grund", Platzplan.nichtLeer(grund))
        return p
    }

    func storniereBuchung(_ bookingId: String, grund: String?) async -> PlatzErgebnis {
        await versuche("Buchung storniert.", "buchung_stornieren", mitGrund(bookingId, grund))
    }

    /// Ein Serientermin faellt aus, die Serie bleibt.
    func sageSerienterminAb(_ bookingId: String, grund: String?) async -> PlatzErgebnis {
        await versuche("Der Termin ist abgesagt.", "serientermin_absagen", mitGrund(bookingId, grund))
    }

    /// Eine Sperrung aufheben (sperrung_aufheben, nur mit Platzrechten).
    func hebeSperreAuf(_ bookingId: String) async -> PlatzErgebnis {
        await versuche("Die Sperrung ist aufgehoben.", "sperrung_aufheben", ["p_id": .string(bookingId)])
    }

    func spieleMit(_ bookingId: String) async -> PlatzErgebnis {
        await versuche(Self.eingetragen, "buchung_mitspielen", ["p_id": .string(bookingId)])
    }

    /// Als Mitspieler austragen - das storniert die ganze Buchung, die Datenbank benachrichtigt alle.
    func verlasseBuchung(_ bookingId: String) async -> PlatzErgebnis {
        await versuche("Du bist ausgetragen, die Buchung ist storniert.", "buchung_austragen", ["p_id": .string(bookingId)])
    }

    /**
     * Ausschreiben, abschalten oder den Filter einer laufenden Suche aendern
     * (buchung_suche_setzen). Ohne Grenze fehlen die Filterwerte.
     */
    func sucheMitspieler(
        _ bookingId: String, gesucht: Bool, filter: Suchfilter = .offen, erfolg: String? = nil
    ) async -> PlatzErgebnis {
        let f = gesucht ? filter : .offen
        let text = erfolg
            ?? (gesucht ? "Die Buchung steht jetzt bei den offenen Spielen." : "Die Buchung ist nicht mehr ausgeschrieben.")
        var p: RpcParameter = ["p_id": .string(bookingId), "p_sucht": .bool(gesucht)]
        p.wennDa("p_lk_von", f.paramVon)
        p.wennDa("p_lk_bis", f.paramBis)
        p.wennDa("p_fuer", f.paramFuer)
        return await schreibe(text, "buchung_suche_setzen", p)
    }

    // MARK: Platzrechte

    /// Auf einen anderen Platz, Tag oder Beginn (buchung_umsetzen), nur mit Platzrechten.
    func setzeUm(bookingId: String, platzId: String, tag: String, minute: Int, grund: String?) async -> PlatzErgebnis {
        var p: RpcParameter = [
            "p_id": .string(bookingId), "p_platz": .string(platzId),
            "p_beginn": .string(Zeit.iso(Zeit.berlinTime(day: tag, minutes: minute))),
        ]
        p.wennDa("p_grund", Platzplan.nichtLeer(grund))
        return await schreibe("Die Buchung ist umgesetzt.", "buchung_umsetzen", p)
    }

    private func sperrParameter(id: String?, platzIds: [String], von: Date, bis: Date, typCode: String, grund: String, verdraengen: Bool) -> RpcParameter {
        var p: RpcParameter = [
            "p_plaetze": .array(platzIds.map { .string($0) }), "p_von": .string(Zeit.iso(von)), "p_bis": .string(Zeit.iso(bis)),
            "p_art": .string(typCode),
        ]
        p.wennDa("p_id", id)
        p.wennDa("p_titel", Platzplan.nichtLeer(grund))
        if verdraengen { p["p_verdraengen"] = .bool(true) }
        return p
    }

    /**
     * Sperren (sperrung_anlegen). Zweistufig: liegen Buchungen im Weg, weist
     * die Datenbank ab und nennt ihre Zahl - die steht dann in `kollisionen`,
     * und erst mit verdraengen=true werden sie abgesagt.
     */
    func sperre(platzId: String, von: Date, bis: Date, typCode: String, grund: String, verdraengen: Bool) async -> PlatzErgebnis {
        do {
            let _: [SperrErgebnis] = try await rpc.liste(
                "sperrung_anlegen",
                sperrParameter(id: nil, platzIds: [platzId], von: von, bis: bis, typCode: typCode, grund: grund, verdraengen: verdraengen)
            )
            return PlatzErgebnis(ok: true, meldung: "Gesperrt.")
        } catch {
            return Self.sperrFehler(error)
        }
    }

    /// Eine Sperrung aendern (sperrung_aendern), zweistufig wie sperre.
    func aendereSperre(
        bookingId: String, platzIds: [String], von: Date, bis: Date, typCode: String, grund: String, verdraengen: Bool
    ) async -> PlatzErgebnis {
        do {
            let zeilen: [SperrErgebnis] = try await rpc.liste(
                "sperrung_aendern",
                sperrParameter(id: bookingId, platzIds: platzIds, von: von, bis: bis, typCode: typCode, grund: grund, verdraengen: verdraengen)
            )
            return PlatzErgebnis(ok: true, meldung: PlaetzeLogik.sperreGeaendert(verdraengt: zeilen.first?.verdraengt ?? 0))
        } catch {
            return Self.sperrFehler(error)
        }
    }

    /// Der Satz der Datenbank geht unveraendert durch (endet auf einen Punkt); aus ihm liest die App die Zahl.
    private static func sperrFehler(_ fehler: any Error) -> PlatzErgebnis {
        let satz = Meldung.aus(fehler).text
        return PlatzErgebnis(ok: false, meldung: satz, kollisionen: PlaetzeLogik.kollisionen(aus: satz))
    }
}
