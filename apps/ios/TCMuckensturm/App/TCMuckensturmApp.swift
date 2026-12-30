/**
 * Einstieg der nativen iOS-App
 *
 * Liest die Umgebung aus der Info.plist und zeigt dann, was die Weiche
 * (Sitzung, StartLogik) entscheidet. Fehlt die Konfiguration, erscheint ein
 * Hinweis statt eines Absturzes - wie in apps/mobile/src/lib/supabase.ts.
 */

import SwiftUI

@main
struct TCMuckensturmApp: App {
    /// Marke von APNs und das Tippen auf Nachrichten (PushAnmeldung)
    @UIApplicationDelegateAdaptor(PushAppDelegate.self) private var pushDelegate
    @State private var sitzung: Sitzung?
    private let konfigurationsFehler: Umgebung.Fehler?

    init() {
        // Beim Ziehen zum Aktualisieren dreht sich ein Tennisball (tennisAktualisieren) statt des Kreisels.
        UIRefreshControl.appearance().tintColor = .clear
        do {
            _sitzung = State(initialValue: Sitzung(umgebung: try Umgebung.ausBundle(), standAblage: StandAblage()))
            konfigurationsFehler = nil
        } catch {
            _sitzung = State(initialValue: nil)
            konfigurationsFehler = error as? Umgebung.Fehler ?? .fehlt("Info.plist")
        }
    }

    /// Passwort-Links zuerst; sonst fuehrt ein Tippen auf ein Widget wie eine Push-Nachricht dorthin (PushNavigation).
    @MainActor private static func oeffnen(_ url: URL, sitzung: Sitzung) {
        if sitzung.linkOeffnen(url) { return }
        guard let pfad = WidgetLink.pfad(aus: url, schema: sitzung.umgebung.urlSchema),
              let ziel = PushZiel.ausPfad(pfad)
        else { return }
        PushZentrale.shared.offenesZiel = ziel
    }

    private static let unterTests = ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil

    var body: some Scene {
        WindowGroup {
            if Self.unterTests {
                // Die Unit-Tests laufen in der App; die soll dabei nicht mit Supabase sprechen.
                Color.clear
            } else if let sitzung {
                StartAnsicht()
                    .environment(sitzung)
                    // Nicht erst in `task`: So steht der letzte Stand schon im ersten Bild.
                    .onAppear { sitzung.starten() }
                    // Universal Links und das eigene Schema (Passwortlink), sonst ein Widget (WidgetLink)
                    .onOpenURL { Self.oeffnen($0, sitzung: sitzung) }
                    #if DEBUG
                    // Fuer Bildschirmfotos per simctl (README): `-TCMLink <url>` oeffnet den Link
                    // wie onOpenURL - ohne die Systemfrage "In … oeffnen?" beim eigenen Schema.
                    .task {
                        let argumente = ProcessInfo.processInfo.arguments
                        if let i = argumente.firstIndex(of: "-TCMLink"), i + 1 < argumente.count,
                           let url = URL(string: argumente[i + 1]) {
                            Self.oeffnen(url, sitzung: sitzung)
                        }
                        // `-TCMPush /nachrichten` tut, als haette man eine Nachricht mit diesem Ziel angetippt
                        // (das Tippen selbst geht im Simulator nur von Hand).
                        if let i = argumente.firstIndex(of: "-TCMPush"), i + 1 < argumente.count {
                            PushZentrale.shared.geoeffnet(["ziel": argumente[i + 1]])
                        }
                    }
                    #endif
            } else {
                KonfigurationFehlt(fehler: konfigurationsFehler)
            }
        }
    }
}

extension EnvironmentValues {
    /// Das Konto, fuer das eine Seite steht. Beim Abbau startet SwiftUI ihr Laden kurz noch einmal, und `sitzung.kontoRunde`
    /// gehoert dann schon dem naechsten.
    @Entry var kontoRunde = 0
}

/// Zeigt den Bildschirm, den die Weiche gewaehlt hat.
struct StartAnsicht: View {
    @Environment(Sitzung.self) private var sitzung
    @Environment(\.accessibilityReduceMotion) private var ruhig
    /// System, Hell oder Dunkel aus dem Konto (Erscheinungsbild)
    @AppStorage(Erscheinungsbild.schluessel) private var erscheinungsbild: Erscheinungsbild = .system

    var body: some View {
        Group {
            if let passwort = sitzung.passwort {
                // Der Link aus der E-Mail geht vor, bis das Passwort steht.
                PasswortSetzenBildschirm(zustand: passwort)
            } else {
                weiche
            }
        }
        // Die Anmeldung gleitet im Takt der Abmeldeblende ein.
        // Der letzte Stand steht ohne Uebergang da.
        .animation(
            ruhig || (sitzung.vorlaeufig && sitzung.ziel == .tabs) ? nil : .smooth(duration: sitzung.ziel == .anmelden ? 0.55 : 0.2),
            value: sitzung.ziel
        )
        // Beim Abmelden: Weiss ueber allem, bis die Anmeldung kommt.
        .overlay {
            if sitzung.abmeldenBlende {
                Farbe.bg.ignoresSafeArea().transition(.opacity)
            }
        }
        .animation(.default, value: sitzung.passwort == nil)
        .preferredColorScheme(erscheinungsbild.farbschema)
    }

    @ViewBuilder private var weiche: some View {
        Group {
            switch sitzung.ziel {
            case .laden:
                // Derselbe Grund wie der Startbildschirm; der Ball aus dem Logo hüpft, bis die Daten da sind.
                VereinsLogo(laden: true)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(Color("Startgrund"))
                    .ignoresSafeArea()
            case .anmelden:
                AnmeldenBildschirm()
                    .transition(.asymmetric(insertion: .opacity.combined(with: .offset(y: 16)), removal: .opacity))
            case let .keinZugang(grund):
                KeinZugangBildschirm(grund: grund)
            // Solange eine Seite noch ausblendet, uebernaehme SwiftUI sonst ihren Stand fuer das naechste Konto.
            case .onboarding:
                OnboardingBildschirm().id(sitzung.kontoRunde)
            case .tabs:
                HauptTabs().environment(\.kontoRunde, sitzung.kontoRunde).id(sitzung.kontoRunde)
            }
        }
    }
}

private struct KonfigurationFehlt: View {
    let fehler: Umgebung.Fehler?

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Konfiguration fehlt")
                .font(Schrift.display(.fett, 28, relativeTo: .title))
            Text(beschreibung)
                .font(Schrift.text(.normal, 16))
            Text("Für „Lokal“: apps/ios/scripts/lokal-konfigurieren.sh ausführen und neu bauen (siehe apps/ios/README.md).")
                .font(Schrift.text(.normal, 14))
                .foregroundStyle(Farbe.ink2)
        }
        .padding(Tokens.Abstand.rand)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .foregroundStyle(Farbe.ink)
        .background(Farbe.bg)
    }

    private var beschreibung: String {
        switch fehler {
        case let .fehlt(schluessel): "In der Info.plist fehlt \(schluessel)."
        case let .ungueltig(schluessel): "\(schluessel) in der Info.plist ist keine gültige Adresse."
        case nil: "Die Umgebung ließ sich nicht lesen."
        }
    }
}
