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

extension TagesBelegung: PlanSlot, Identifiable {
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

/// Was das Sperren und die Serien zurueckgeben: genau eine Zeile mit beiden Zahlen. Alles andere ist fremd.
struct SperrErgebnis: Decodable {
    let angelegt: Int
    let verdraengt: Int
}

extension Rpc {
    func gesperrt(_ name: String, _ parameter: RpcParameter) async throws -> SperrErgebnis {
        let zeilen: [SperrErgebnis] = try await liste(name, parameter)
        guard let zeile = zeilen.first, zeilen.count == 1 else { throw Self.fremdeAntwort }
        return zeile
    }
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
    /// Was dann vielleicht doch geschehen ist, soweit der Plan es verraet.
    var vielleicht: String?

    /// Der Satz der Datenbank geht unveraendert durch (endet auf einen Punkt); aus ihm liest `zahl`, wie viele im Weg liegen.
    static func abgelehnt(_ fehler: any Error, zahl: (String) -> Int? = { _ in nil }) -> PlatzErgebnis {
        let m = Meldung.aus(fehler)
        return PlatzErgebnis(ok: false, meldung: m.text, kollisionen: m.ohneAntwort ? nil : zahl(m.text), ohneAntwort: m.ohneAntwort)
    }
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

// MARK: - Realtime

/**
 * Was der Kanal ueber eine geaenderte Zeile in belegungen sagt. Wem sie gehoert,
 * steht nicht darin (TCM-120), und nach einem DELETE nur die Kennung.
 */
struct Planmeldung: Equatable, Sendable {
    /// weg: geloescht oder storniert.
    enum Art { case neu, geaendert, weg }

    let art: Art
    let id: String?
    var beginn: Date?
    var ende: Date?
    var sperrung = false

    /// nil: Die Meldung nennt keine lesbare Zeit.
    func liegtAn(_ tag: String) -> Bool? {
        guard let beginn, let ende else { return nil }
        return beginn < Zeit.berlinTime(day: PlaetzeLogik.verschiebe(tag, um: 1), minutes: 0) && ende > Zeit.berlinTime(day: tag, minutes: 0)
    }

    /// Ob `plan` fuer diesen Tag nicht mehr stimmt; im Zweifel ja. Bei einer Aenderung zaehlt auch die Kennung: Eine verlegte
    /// Buchung nennt nur ihren neuen Tag. Was schon drin steht oder schon fehlt, ist erledigt. nil: Der Plan laedt noch.
    func aendert(_ tag: String, _ plan: [TagesBelegung]?) -> Bool {
        guard let id else { return true }
        guard let plan else { return art != .neu || liegtAn(tag) != false }
        let drin = plan.contains { $0.belegungId == id }
        if art == .weg { return drin }
        return drin ? art == .geaendert : liegtAn(tag) != false
    }
}

extension Planmeldung {
    init(_ aktion: AnyAction) {
        switch aktion {
        case let .insert(a): self.init(.neu, a.record)
        case let .update(a): self.init(.geaendert, a.record)
        case let .delete(a): self.init(.weg, a.oldRecord)
        }
    }

    /// `zeit` ist der Text von tstzrange: ["2026-10-29 15:00:00+00","2026-10-29 16:00:00+00")
    init(_ art: Art, _ zeile: [String: AnyJSON]) {
        let grenzen = (zeile["zeit"]?.stringValue ?? "").split(separator: ",").map {
            Zeit.datum($0.trimmingCharacters(in: CharacterSet(charactersIn: "[]()\" ")))
        }
        let zeit = grenzen.count == 2 ? grenzen : [nil, nil]
        self.init(
            art: zeile["storniert_am"]?.stringValue == nil ? art : .weg, id: zeile["id"]?.stringValue, beginn: zeit[0], ende: zeit[1],
            sperrung: zeile["sorte"]?.stringValue == "sperrung"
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
    static let besetzt = "Mitspieler aktualisiert."
    static let gesperrt = "Gesperrt."

    /// Fuehrt eine schreibende RPC aus. Glaubt nur der Datenbank und trennt ihr Nein von einer fehlenden Antwort.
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
        return await versuche(Self.besetzt, "buchung_mitspieler_setzen", [
            "p_id": .string(bookingId), "p_mitspieler": .array(mitglieder.map { .string($0) }),
            "p_gaeste": .array(namen.map { .string($0) }),
        ])
    }

    func storniereBuchung(_ bookingId: String) async -> PlatzErgebnis {
        await versuche("Buchung storniert.", "buchung_stornieren", ["p_id": .string(bookingId)])
    }

    /// Ein Serientermin faellt aus, die Serie bleibt.
    func sageSerienterminAb(_ bookingId: String, grund: String?) async -> PlatzErgebnis {
        var p: RpcParameter = ["p_id": .string(bookingId)]
        p.wennDa("p_grund", Platzplan.nichtLeer(grund))
        return await versuche("Der Termin ist abgesagt.", "serientermin_absagen", p)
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
        return await versuche(text, "buchung_suche_setzen", p)
    }

    // MARK: Platzrechte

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
            _ = try await rpc.gesperrt(
                "sperrung_anlegen",
                sperrParameter(id: nil, platzIds: [platzId], von: von, bis: bis, typCode: typCode, grund: grund, verdraengen: verdraengen)
            )
            return PlatzErgebnis(ok: true, meldung: Self.gesperrt)
        } catch {
            return .abgelehnt(error, zahl: PlaetzeLogik.kollisionen)
        }
    }

    /// Eine Sperrung aendern (sperrung_aendern), zweistufig wie sperre.
    func aendereSperre(
        bookingId: String, platzIds: [String], von: Date, bis: Date, typCode: String, grund: String, verdraengen: Bool
    ) async -> PlatzErgebnis {
        do {
            let zeile = try await rpc.gesperrt(
                "sperrung_aendern",
                sperrParameter(id: bookingId, platzIds: platzIds, von: von, bis: bis, typCode: typCode, grund: grund, verdraengen: verdraengen)
            )
            return PlatzErgebnis(ok: true, meldung: PlaetzeLogik.sperreGeaendert(verdraengt: zeile.verdraengt))
        } catch {
            return .abgelehnt(error, zahl: PlaetzeLogik.kollisionen)
        }
    }
}
