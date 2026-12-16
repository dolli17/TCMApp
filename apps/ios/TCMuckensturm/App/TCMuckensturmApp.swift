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
            _sitzung = State(initialValue: Sitzung(umgebung: try Umgebung.ausBundle()))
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
                    .task { sitzung.starten() }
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

/// Zeigt den Bildschirm, den die Weiche gewaehlt hat.
struct StartAnsicht: View {
    @Environment(Sitzung.self) private var sitzung
    /// System, Hell oder Dunkel aus dem Konto (Erscheinungsbild)
    @AppStorage(Erscheinungsbild.schluessel) private var erscheinungsbild: Erscheinungsbild = .system

    var body: some View {
        Group {
            if let passwort = sitzung.passwort {
                // Der Link aus der E-Mail geht vor, bis das Passwort steht.
                // Ein neuer Link beginnt frisch: sonst bliebe "Schau in dein Postfach" vom alten darueber stehen (TCM-115).
                PasswortSetzenBildschirm(zustand: passwort).id(sitzung.linkRunde)
            } else {
                weiche
            }
        }
        // Ruhiger Wechsel, etwa nach dem Abmelden: das Konto blendet aus, die Anmeldung gleitet ein.
        .animation(.smooth(duration: 0.55), value: sitzung.ziel)
        // Beim Abmelden: Weiss ueber allem, bis die Anmeldung kommt.
        .overlay {
            if sitzung.abmeldenBlende {
                Farbe.bg.ignoresSafeArea().transition(.opacity)
            }
        }
        .animation(.smooth(duration: 0.45), value: sitzung.begruessung)
        .animation(.default, value: sitzung.passwort == nil)
        .preferredColorScheme(erscheinungsbild.farbschema)
    }

    /// Die Anmeldung bleibt stehen, bis nach dem Aufschlag "Zum Fortfahren tippen" kommt.
    private var anmeldungZeigen: Bool {
        switch sitzung.ziel {
        case .anmelden: true
        case .tabs, .onboarding: sitzung.begruessung
        case .laden, .keinZugang: false
        }
    }

    @ViewBuilder private var weiche: some View {
        Group {
            if anmeldungZeigen {
                AnmeldenBildschirm()
                    .transition(.asymmetric(insertion: .opacity.combined(with: .offset(y: 16)), removal: .opacity))
            } else {
                andere
            }
        }
    }

    @ViewBuilder private var andere: some View {
        Group {
            switch sitzung.ziel {
            case .laden:
                // Derselbe Grund wie der Startbildschirm; der Ball aus dem Logo hüpft, bis die Daten da sind.
                LadeLogo()
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(Color("Startgrund"))
                    .ignoresSafeArea()
            case .anmelden:
                AnmeldenBildschirm()
            case let .keinZugang(grund):
                KeinZugangBildschirm(grund: grund)
            case .onboarding:
                OnboardingBildschirm()
            case .tabs:
                HauptTabs()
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
