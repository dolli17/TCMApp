/**
 * Die Benachrichtigungsglocke (Glocke.tsx)
 *
 * Rund, 44 Punkt, im grossen Kopf neben dem Avatar. Der Zaehler wird bei
 * jedem Erscheinen neu geholt, sonst bliebe die rote Marke stehen, nachdem
 * die Nachrichten gelesen wurden. Der Zaehler ist blau wie im Entwurf. Ein Fehler beim Zaehlen zaehlt als 0.
 *
 * Ein Tippen oeffnet die Neuigkeiten als eigene Seite im Stapel des Tabs
 * (Entwurf "hell und luftig"); die Seite markiert sie gelesen, die
 * Hervorhebung laesst sich danach unabhaengig vom Lesestatus umschalten.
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
            // Wie im Entwurf: grauer Kreis, oben rechts die Zahl blau mit weissem Ring.
            Image(systemName: "bell")
                .font(.system(size: 19, weight: .medium))
                .foregroundStyle(Farbe.ink)
                .frame(width: 44, height: 44)
                .background(schlicht ? Color.clear : Farbe.chip, in: Circle())
                .overlay(alignment: .topTrailing) {
                    if ungelesen > 0 {
                        Text(HomeLogik.glockenZahl(ungelesen))
                            .font(.system(size: 11, weight: .bold))
                            .monospacedDigit()
                            .foregroundStyle(Farbe.onBrand)
                            .padding(.horizontal, 5)
                            .frame(minWidth: 18, minHeight: 18)
                            .background(Farbe.blue, in: Capsule())
                            .overlay(Capsule().strokeBorder(Farbe.bg, lineWidth: 2).padding(-2))
                            .offset(x: 2, y: 1)
                    }
                }
        }
        .buttonStyle(.eintauchend(auf: schlicht ? nil : Farbe.chip, klein: true, haptik: false))
        .accessibilityLabel(HomeLogik.glockenLabel(ungelesen))
        .onAppear { Task { await zaehlen() } }
    }

    private func zaehlen() async {
        ungelesen = await Startdaten(sitzung.rpc).ungelesen()
    }
}
