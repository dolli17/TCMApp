/**
 * Die Tabs nach der Anmeldung: Start, Plaetze, Verein, Konto
 *
 * Frueher standen hier die Platzhalter; die Bildschirme stehen jetzt in
 * Bildschirme/. Der fuenfte Tab, die Verwaltung, erscheint nur mit
 * Platzrechten (VerwaltungZugang).
 */

import SwiftUI

struct HauptTabs: View {
    @State private var tab: HauptTab = .home
    @State private var verein = VereinZustand()
    @State private var plaetze = PlaetzeZustand()
    @State private var konto = KontoZustand()
    @State private var verwaltung = VerwaltungZugang()
    @Environment(Sitzung.self) private var sitzung

    var body: some View {
        TabView(selection: $tab) {
            HomeBildschirm()
                .tabItem { tabName("Start", symbol: "house") }
                .tag(HauptTab.home)
            PlaetzeBildschirm()
                .tabItem { tabName("Plätze", symbol: "tennis.racket") }
                .tag(HauptTab.plaetze)
            VereinBildschirm()
                .tabItem { tabName("Verein", symbol: "person.3") }
                .tag(HauptTab.verein)
            KontoBildschirm()
                .tabItem { tabName("Konto", symbol: "person.crop.circle") }
                .tag(HauptTab.konto)
            if verwaltung.sichtbar {
                VerwaltungBildschirm()
                    .tabItem { tabName("Verwaltung", symbol: "wrench.and.screwdriver") }
                    .tag(HauptTab.verwaltung)
            }
        }
        .environment(verwaltung)
        // Der letzte Stand kennt keine Rollen: Die Verwaltung kommt erst mit der frischen Antwort.
        .onChange(of: sitzung.ich, initial: true) { _, ich in
            guard let ich else { return }
            let vorher = verwaltung.sichtbar
            verwaltung.uebernehmen(ich)
            if vorher, !verwaltung.sichtbar, tab == .verwaltung { tab = .home }
        }
        // Oeffnet eine Mitteilung gleich "Plaetze", fragt Home nicht nach, wenn die Antwort vom Start ausfiel.
        .task { _ = await sitzung.ichVomStart() }
        .tint(Farbe.blue)
        // Home fuehrt auf Bildschirme, die es nativ noch nicht gibt: bis dahin der passende Tab.
        .environment(\.zuTab) { tab = $0 }
        // Getippte Push-Nachrichten oeffnen ihr Ziel (App/PushNavigation.swift). Innen, damit
        // zuVerein aus vereinTab, und zuPlaetze aus plaetzeTab schon gelten.
        .pushZiele($tab)
        .vereinTab(verein, tab: $tab)
        .plaetzeTab(plaetze, tab: $tab)
        .kontoTab(konto)
        #if DEBUG
        // Fuer Bildschirmfotos per simctl (README): `-TCMTab konto` oeffnet den Tab.
        .task {
            let argumente = ProcessInfo.processInfo.arguments
            if let i = argumente.firstIndex(of: "-TCMTab"), i + 1 < argumente.count {
                let ziel: [String: HauptTab] = ["plaetze": .plaetze, "verein": .verein, "konto": .konto, "verwaltung": .verwaltung]
                // Die Verwaltung erst, wenn ich() die Rechte bestaetigt hat.
                if ziel[argumente[i + 1]] == .verwaltung { _ = await sitzung.ichVomStart() }
                tab = ziel[argumente[i + 1]] ?? tab
            }
            // `-TCMPlaetze spiele|offen` oeffnet die Spiele, mit `offen` die offenen Spiele oben.
            if let i = argumente.firstIndex(of: "-TCMPlaetze"), i + 1 < argumente.count {
                plaetze.oeffne(argumente[i + 1] == "belegung" ? .belegung : .spiele(offeneZuerst: argumente[i + 1] == "offen"))
            }
        }
        #endif
    }

    /// Umriss-Symbole (ios-stil.md). Die Tab-Leiste fuellt sie sonst, deshalb steht die Variante direkt am Symbol.
    private func tabName(_ text: String, symbol: String) -> some View {
        Label {
            Text(text)
        } icon: {
            Image(systemName: symbol).environment(\.symbolVariants, .none)
        }
    }
}
