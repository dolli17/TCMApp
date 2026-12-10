/**
 * Push-Marken in der Datenbank an- und abmelden
 *
 * Mit der APNs-Marke: push_geraet_anmelden mit p_anbieter 'apns',
 * push_geraet_abmelden und push_geraet_aktiv (docs/native/app-api.md, Push).
 * Alle drei laufen ohne Kopf: das Geraet gehoert der angemeldeten Person.
 * Versandt wird von der Edge Function notification-pushes direkt an APNs.
 */

import Foundation
import Supabase

enum Pushmarke {
    /// Die Marke, wie APNs sie erwartet: die Bytes als Hex, klein geschrieben.
    static func hex(_ daten: Data) -> String {
        daten.map { String(format: "%02x", $0) }.joined()
    }
}

/// Ohne Kopf: das Geraet gehoert der angemeldeten Person (push_geraet_*).
struct Pushdaten: Sendable {
    let client: SupabaseClient

    private var rpc: Rpc { Rpc(client: client) }

    func anmelden(marke: String, geraet: String?) async -> Ergebnis {
        var p: RpcParameter = ["p_token": .string(marke), "p_plattform": .string("ios"), "p_anbieter": .string("apns")]
        p.wennDa("p_geraetename", geraet)
        if let fehler = await rpc.schreiben("push_geraet_anmelden", p) { return .fehler(fehler) }
        return .erfolg("Benachrichtigungen sind eingeschaltet.")
    }

    func abmelden(marke: String) async -> Ergebnis {
        if let fehler = await rpc.schreiben("push_geraet_abmelden", ["p_token": .string(marke)]) { return .fehler(fehler) }
        return .erfolg("Benachrichtigungen sind ausgeschaltet.")
    }

    /// true nur fuer die eigene, nicht stillgelegte Marke.
    func aktiv(marke: String) async -> Bool {
        let aktiv: Bool? = try? await rpc.wert("push_geraet_aktiv", ["p_token": .string(marke)])
        return aktiv ?? false
    }
}
