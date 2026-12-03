/**
 * Die Benachrichtigungsglocke (Glocke.tsx)
 *
 * Rund, 44 Punkt, im grossen Kopf neben dem Avatar. Der Zaehler wird bei
 * jedem Erscheinen neu geholt, sonst bliebe die rote Marke stehen, nachdem
 * die Nachrichten gelesen wurden. Der Zaehler ist gelb ("deins"). Ein Fehler beim Zaehlen zaehlt als 0.
 *
 * Ein Tippen oeffnet die Neuigkeiten als eigene Seite im Stapel des Tabs
 * (Entwurf "hell und luftig"); die Seite markiert sie gelesen, die
 * Hervorhebung bleibt, bis "Alle als gelesen" sie wegnimmt.
 */

import SwiftUI

struct Glocke: View {
    @Environment(Sitzung.self) private var sitzung
    @State private var ungelesen = 0
    /// In der Navigationsleiste: ohne eigenen Kreis, die Leiste gibt den Grund.
    var schlicht = false

    var body: some View {
        NavigationLink {
            NachrichtenBildschirm()
                // Zurueck aus den Neuigkeiten: die Zahl ist dann 0.
                .onDisappear { Task { await zaehlen() } }
        } label: {
            Image(systemName: "bell")
                .font(.system(size: 19, weight: .medium))
                .foregroundStyle(Farbe.ink)
                .frame(width: 44, height: 44)
                .background(schlicht ? Color.clear : Farbe.surf2, in: Circle())
                .overlay(Circle().strokeBorder(schlicht ? Color.clear : Farbe.line, lineWidth: 1))
                .overlay(alignment: .topTrailing) {
                    if ungelesen > 0 {
                        Text(HomeLogik.glockenZahl(ungelesen))
                            .font(.caption2.weight(.bold))
                            .monospacedDigit()
                            .dynamicTypeSize(...DynamicTypeSize.xLarge)
                            // Gelb heisst "deins": deine ungelesenen Nachrichten.
                            .foregroundStyle(Farbe.onGold)
                            .padding(.horizontal, 4)
                            .frame(minWidth: 18, minHeight: 18)
                            .background(Farbe.gold, in: Capsule())
                            .offset(x: 3, y: -3)
                    }
                }
        }
        .buttonStyle(.plain)
        .accessibilityLabel(HomeLogik.glockenLabel(ungelesen))
        .onAppear { Task { await zaehlen() } }
    }

    private func zaehlen() async {
        ungelesen = await Startdaten(client: sitzung.client).ungelesen()
    }
}
