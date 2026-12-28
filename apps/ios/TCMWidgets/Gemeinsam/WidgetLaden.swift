/**
 * Daten fuer die Widgets laden und ablegen
 *
 * - WidgetBruecke (App): nach jedem Laden von Home den Schnappschuss
 *   ablegen und die Widgets neu zeichnen lassen; beim Abmelden alles vergessen.
 * - WidgetLaden (Erweiterung): im Zeitplan selbst laden, mit der Sitzung aus
 *   dem geteilten Schluesselbund (Access Group = App Group). Ein Widget
 *   abonniert nichts (docs/native/app-api.md, Realtime).
 *
 * Beide bauen den Schnappschuss mit WidgetSchnappschuss.aus - aus denselben
 * RPCs wie Home: ich, meine_buchungen, plaetze_aktiv, tagesplan, buchungsregeln,
 * belegungsarten_aktiv, veranstaltungen_fuer_mich.
 */

import Foundation
import Supabase
import WidgetKit

@MainActor
enum WidgetBruecke {
    /// Legt ab, was Home geladen hat. Neu gezeichnet wird nur, wenn sich etwas geaendert hat.
    static func ablegen(_ inhalt: HomeInhalt, umgebung: Umgebung, jetzt: Date = Date()) {
        guard let ablage = WidgetAblage(appGroup: umgebung.appGroup) else { return }
        // Home kann noch laden, waehrend schon ein Passwort-Link offen ist (TCM-115).
        guard !LinkSperre(ablage: SupabaseVerbindung.ablage(fuer: umgebung)).offen else { return }
        let neu = WidgetSchnappschuss.aus(
            termine: inhalt.termine.wert, ich: inhalt.name, frei: inhalt.frei.wert, events: inhalt.events.wert, jetzt: jetzt
        )
        let alt = ablage.lesen()
        guard let gesamt = try? ablage.speichern(neu) else { return }
        if alt.map({ !gleicherInhalt($0, gesamt) }) ?? true {
            WidgetCenter.shared.reloadAllTimelines()
        }
    }

    /// Beim Abmelden: kein Termin bleibt auf dem Home-Bildschirm stehen.
    static func vergessen(umgebung: Umgebung) {
        WidgetAblage(appGroup: umgebung.appGroup)?.loeschen()
        WidgetCenter.shared.reloadAllTimelines()
    }

    /// Das neue Passwort steht: die Widgets duerfen wieder laden.
    static func neuLaden() {
        WidgetCenter.shared.reloadAllTimelines()
    }

    /**
     * Gleich bis auf den Zeitpunkt des Ladens. Bleibt ein Plan zum ersten Mal stehen, zeigt das laufende Widget
     * seinen Zeitpunkt schon: Neu zeichnen verschoebe nur den naechsten Abruf.
     */
    nonisolated static func gleicherInhalt(_ alt: WidgetSchnappschuss, _ neu: WidgetSchnappschuss) -> Bool {
        var neu = neu
        neu.stand = alt.stand
        if alt.planStand == nil, neu.planStand == alt.stand { neu.planStand = nil }
        return alt == neu
    }
}

enum WidgetLaden {
    enum Ergebnis: Sendable, Equatable {
        case geladen(WidgetSchnappschuss)
        /// Keine Sitzung im Schluesselbund
        case abgemeldet
        /// Die Sitzung stammt aus einem Passwort-Link, das neue Passwort fehlt noch (TCM-115)
        case linkOffen
        /// Kein Netz, Server gestoert, nichts ging
        case fehler
    }

    /// - Parameter client, ablage: nur fuer Tests - ein Client, der nicht ins Netz geht, und seine Ablage.
    static func laden(
        umgebung: Umgebung, jetzt: Date = Date(), client: SupabaseClient? = nil, ablage: (any AuthLocalStorage)? = nil
    ) async -> Ergebnis {
        let sperre = LinkSperre(ablage: ablage ?? SupabaseVerbindung.ablage(fuer: umgebung))
        if sperre.offen { return .linkOffen }
        // Ohne Auffrischen im Hintergrund: die Erweiterung lebt nur Sekunden. Ist das
        // Zugriffstoken abgelaufen, erneuert `session` es einmal und legt es in den
        // geteilten Schluesselbund - die App liest es von dort (supabase-swift liest
        // die Sitzung bei jedem Zugriff aus der Ablage).
        let client = client ?? SupabaseVerbindung.client(fuer: umgebung, autoRefreshToken: false)
        do {
            _ = try await client.auth.session
        } catch AuthError.sessionMissing {
            return .abgemeldet
        } catch {
            return .fehler
        }

        let d = Startdaten(client: client)
        let heute = Zeit.berlinDay(jetzt)
        // Ohne `async let`: mehrere davon brechen im optimierten Build ab (Daten/Gleichzeitig.swift, TCM-107).
        let (ich, m, p, t, e, a, v) = await gleichzeitig(
            { try? await d.ich() },
            { try? await d.meineBuchungen() },
            { try? await d.plaetze() },
            { try? await d.tagesplan(heute) },
            { try? await d.buchungsregeln() },
            { try? await d.buchungsarten() },
            { try? await d.veranstaltungen() }
        )
        // Wie "Jetzt frei" auf Home: vier Quellen, fehlt eine, fehlt der Plan.
        var frei: FreiDaten?
        if let p, let t, let e, let a {
            frei = FreiDaten(heute: heute, plaetze: p, belegung: t, einstellungen: e, dauer: a.first?.dauerMinuten ?? 60)
        }
        // Derweil einen Passwort-Link geoeffnet: was jetzt geladen ist, darf niemand sehen.
        if sperre.offen { return .linkOffen }
        guard m != nil || frei != nil || v != nil else { return .fehler }
        return .geladen(WidgetSchnappschuss.aus(termine: m, ich: ich?.name, frei: frei, events: v, jetzt: jetzt))
    }
}
