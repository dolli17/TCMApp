/**
 * Bausteine der Bildschirme nach der Anmeldung
 *
 * Fehlerzeile mit "Erneut versuchen", Karte und Kicker nach dem Design "Stitch" (docs/design/stitch).
 * Farben und Groessen aus den Tokens; die Knoepfe stehen in Knoepfe.swift.
 */

import SwiftUI

// MARK: - Karte und Schrift

extension View {
    /// Karte: surf mit feiner Linie, Radius 24 bis 32, ohne Schatten (docs/design/stitch)
    func karte(radius: CGFloat = Tokens.Radius.karte, padding: CGFloat? = 12, gross: Bool = false) -> some View {
        modifier(KartenStil(radius: radius, padding: padding, gross: gross))
    }

    /// Kicker: Space Grotesk 700, gross geschrieben, gesperrt
    func kicker(farbe: Color = Farbe.muted) -> some View {
        font(Schrift.display(.fett, Tokens.Schrift.kicker, relativeTo: .caption))
            .textCase(.uppercase)
            .tracking(Tokens.Schrift.kicker * Tokens.Schrift.laufweiteKicker)
            .foregroundStyle(farbe)
    }

    /// stil.leise
    func leise() -> some View {
        font(Schrift.text(.normal, Tokens.Schrift.klein, relativeTo: .footnote)).foregroundStyle(Farbe.muted)
    }
}

private struct KartenStil: ViewModifier {
    let radius: CGFloat
    let padding: CGFloat?
    let gross: Bool

    func body(content: Content) -> some View {
        content
            .padding(padding ?? 0)
            .background(Farbe.surf, in: RoundedRectangle(cornerRadius: radius))
            .overlay(RoundedRectangle(cornerRadius: radius).strokeBorder(Farbe.line, lineWidth: 1))
            .clipShape(RoundedRectangle(cornerRadius: radius))
    }
}

// MARK: - Fehler

/// Ein Ladefehler mit dem Weg zurueck (Fehlerzeile.tsx, U3)
struct Fehlerzeile: View {
    @Environment(\.colorScheme) private var schema
    let text: String
    var laeuft = false
    var onErneut: (() -> Void)?

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(text).font(Schrift.text(.normal, Tokens.Schrift.normal)).foregroundStyle(Farbe.redInk)
                .fixedSize(horizontal: false, vertical: true)
            if let onErneut {
                Knopf(laeuft ? "Lädt …" : "Noch einmal", stufe: .gefahrLeise, groesse: .klein, gesperrt: laeuft, aktion: onErneut)
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Farbe.red.opacity(schema == .dark ? 0.16 : 0.08), in: RoundedRectangle(cornerRadius: Tokens.Radius.karte))
    }
}
