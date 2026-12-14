/**
 * Wechsel zwischen den Tabs
 *
 * Home fuehrt auf Bildschirme, die es nativ noch nicht gibt (Buchen).
 * Bis dahin landet ein Tippen auf dem passenden Tab - Plaetze oder Konto.
 * HauptTabs setzt `zuTab`. In den Verein geht es mit `zuVerein` gezielt:
 * auf einen Reiter oder gleich in eine Veranstaltung (Bildschirme/Verein);
 * in die Plaetze mit `zuPlaetze` auf Belegung oder Spiele.
 */

import SwiftUI

enum HauptTab: Hashable, Sendable {
    case home, plaetze, verein, konto
    /// Nur mit Platzrechten sichtbar (Bildschirme/Verwaltung).
    case verwaltung
}

private struct ZuTabSchluessel: EnvironmentKey {
    static let defaultValue: @MainActor @Sendable (HauptTab) -> Void = { _ in }
}

extension EnvironmentValues {
    /// Wechselt den Tab (siehe HauptTabs).
    var zuTab: @MainActor @Sendable (HauptTab) -> Void {
        get { self[ZuTabSchluessel.self] }
        set { self[ZuTabSchluessel.self] = newValue }
    }
}

/// Wohin im Tab Verein.
enum VereinZiel: Hashable, Sendable {
    case getraenke, veranstaltungen, arbeitsdienst
    case veranstaltung(String)
    /// Eine Veranstaltung, gleich „Für“ die Person geoeffnet (ein Termin eines Kindes auf Home).
    case veranstaltungFuer(String, person: String)
}

private struct ZuVereinSchluessel: EnvironmentKey {
    static let defaultValue: @MainActor @Sendable (VereinZiel) -> Void = { _ in }
}

extension EnvironmentValues {
    /// Wechselt in den Tab Verein, auf einen Reiter oder in eine Veranstaltung (siehe vereinTab).
    var zuVerein: @MainActor @Sendable (VereinZiel) -> Void {
        get { self[ZuVereinSchluessel.self] }
        set { self[ZuVereinSchluessel.self] = newValue }
    }

    /// Vorname der Person unter „Für“ im Verein, wenn es nicht man selbst ist (VereinZustand.fuerName).
    @Entry var fuerName: String?
}

/// Wohin im Tab Plaetze.
enum PlaetzeZiel: Hashable, Sendable {
    /// Der Belegungsplan
    case belegung
    /// Meine & offene Spiele; offeneZuerst wie ?zeige=offen in der Expo-App
    case spiele(offeneZuerst: Bool)
}

private struct ZuPlaetzeSchluessel: EnvironmentKey {
    static let defaultValue: @MainActor @Sendable (PlaetzeZiel) -> Void = { _ in }
}

extension EnvironmentValues {
    /// Wechselt in den Tab Plaetze, auf die Belegung oder die Spiele (siehe plaetzeTab).
    var zuPlaetze: @MainActor @Sendable (PlaetzeZiel) -> Void {
        get { self[ZuPlaetzeSchluessel.self] }
        set { self[ZuPlaetzeSchluessel.self] = newValue }
    }
}

/// Wohin im Tab Konto.
enum KontoZiel: Hashable, Sendable {
    /// Persoenliches und Einstellungen, hinter der Profilkarte
    case profil
    /// Die offenen Posten im Einzelnen, hinter der Abrechnungszeile
    case abrechnung
    /// Erscheinungsbild, Mitteilungen, Einwilligungen, Passwort
    case einstellungen
    /// Eine Formularseite (Meine Daten, Notfallkontakt, Tennis, ...)
    case blatt(KontoBlatt)
    /// Ideen aller Mitglieder (Gruppe „App“, nur im eigenen Konto)
    case ideen
}


