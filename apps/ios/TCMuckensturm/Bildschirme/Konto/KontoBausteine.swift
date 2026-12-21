/**
 * Bausteine des Konto-Tabs
 *
 * Nachbauten der Bausteine unten in konto.tsx (Gruppe, Zeile, Eintrag,
 * Verweis, Marke, Statusmarke) und der Formularteile (stil.feld,
 * stil.hinweisFehler, Segmente). Masse wie dort.
 */

import SwiftUI

/// Kleines Symbol auf surf2 links in einer Einstellungszeile.
struct Symbolkachel: View {
    let symbol: String

    var body: some View {
        Image(systemName: symbol)
            .font(.system(size: 15, weight: .medium))
            .foregroundStyle(Farbe.ink2)
            .frame(width: 32, height: 32)
            .background(Farbe.surf2, in: RoundedRectangle(cornerRadius: 10))
            .accessibilityHidden(true)
    }
}

/// Pfeil rechts: oeffnet ein Blatt.
struct Pfeil: View {
    var body: some View {
        Image(systemName: "chevron.right")
            .font(.system(size: 13, weight: .bold))
            .foregroundStyle(Farbe.muted)
            .accessibilityHidden(true)
    }
}

/// Betrag rechts in einer Zeile: Semi Condensed, Ziffern gleich breit.
struct Betrag: View {
    let text: String
    var groesse: CGFloat = 19

    var body: some View {
        Text(text)
            .font(Schrift.display(.fett, groesse))
            .monospacedDigit()
            .foregroundStyle(Farbe.ink)
    }
}

