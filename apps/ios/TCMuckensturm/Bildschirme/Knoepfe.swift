/**
 * Knoepfe, Marker und Auswahl nach dem Design "Stitch" (docs/design/stitch)
 *
 * Alle Bildschirme nehmen dieselben Pillen in drei Stufen, wie .knopf im Web
 * (apps/web/src/app/globals.css):
 *
 *   haupt        kraeftiges Blau, weisse Schrift - die eine Hauptaktion
 *   zweit        hellblau mit blauer Schrift - alles Zweite ("Mitspielen")
 *   leise        weiss mit Linie - neutral ("Doch nicht", "Abbrechen")
 *   gefahr       rot gefuellt - nur als Bestaetigung neben einem "Doch nicht"
 *   gefahrLeise  roter Text mit roter Linie - der Weg zur Bestaetigung
 *
 * Gelb ist kein Knopf. Gelb heisst "deins" und steht nur im DeinMarker.
 * Ausgewaehltes (Chips, Optionen) ist hellblau mit blauer Linie.
 */

import SwiftUI

enum KnopfStufe: Sendable {
    case haupt, zweit, leise, gefahr, gefahrLeise

    var grund: Color? {
        switch self {
        case .haupt: Farbe.blue
        case .zweit: Farbe.blueSoft
        case .leise: Farbe.surf
        case .gefahr: Farbe.red
        case .gefahrLeise: nil
        }
    }
}

enum KnopfGroesse: Sendable {
    case klein, normal, gross

    var hoehe: CGFloat {
        switch self {
        case .klein: 40
        case .normal: 52
        case .gross: 56
        }
    }

    var schrift: CGFloat { self == .klein ? 14 : 16 }
    var rand: CGFloat { self == .klein ? 14 : 20 }
}

/// Die Pille selbst - auch fuer Stellen, die kein Button sind (Link).
struct KnopfFlaeche<Inhalt: View>: View {
    @Environment(\.isEnabled) private var aktiv
    var stufe: KnopfStufe = .zweit
    var groesse: KnopfGroesse = .normal
    /// Volle Breite (im Fuss eines Blatts)
    var breit = false
    /// Schmalerer Innenrand, wenn zwei Knoepfe nebeneinander stehen
    var eng = false
    @ViewBuilder let inhalt: Inhalt

    var body: some View {
        // Gesperrt ist die Hauptaktion neutral statt blassblau (U26): der Grund steht daneben.
        let neutral = !aktiv && (stufe == .haupt || stufe == .gefahr)
        let (tinte, linie) = farben(neutral: neutral)
        HStack(spacing: eng ? 6 : 8) { inhalt }
            .font(Schrift.display(.halbfett, eng ? groesse.schrift - 1 : groesse.schrift))
            .foregroundStyle(tinte)
            .lineLimit(1)
            .minimumScaleFactor(0.75)
            .padding(.horizontal, eng ? 10 : groesse.rand)
            .frame(maxWidth: breit ? .infinity : nil, minHeight: groesse.hoehe)
            .background(neutral ? Farbe.surf3 : stufe.grund ?? .clear, in: Capsule())
            .overlay(Capsule().strokeBorder(linie, lineWidth: 1))
            .opacity(!aktiv && !neutral ? 0.5 : 1)
    }

    private func farben(neutral: Bool) -> (Color, Color) {
        if neutral { return (Farbe.muted, .clear) }
        switch stufe {
        case .haupt, .gefahr: return (Farbe.onBrand, .clear)
        case .zweit: return (Farbe.blueInk, Farbe.blue.opacity(0.22))
        case .leise: return (Farbe.ink, Farbe.line2)
        case .gefahrLeise: return (Farbe.redInk, Farbe.red.opacity(0.4))
        }
    }
}

/// Ein Knopf mit Text und optionalem Symbol davor.
struct Knopf: View {
    let text: String
    var symbol: String?
    var stufe: KnopfStufe = .zweit
    var groesse: KnopfGroesse = .normal
    var breit = false
    var eng = false
    var gesperrt = false
    let aktion: () -> Void

    init(
        _ text: String, symbol: String? = nil, stufe: KnopfStufe = .zweit, groesse: KnopfGroesse = .normal,
        breit: Bool = false, eng: Bool = false, gesperrt: Bool = false, aktion: @escaping () -> Void
    ) {
        self.eng = eng
        self.text = text
        self.symbol = symbol
        self.stufe = stufe
        self.groesse = groesse
        self.breit = breit
        self.gesperrt = gesperrt
        self.aktion = aktion
    }

    var body: some View {
        Button(action: aktion) {
            KnopfFlaeche(stufe: stufe, groesse: groesse, breit: breit, eng: eng) {
                if let symbol {
                    Image(systemName: symbol).font(.system(size: groesse.schrift + (eng ? 0 : 2), weight: .medium)).accessibilityHidden(true)
                }
                Text(text)
            }
        }
        .buttonStyle(.eintauchend(
            auf: stufe.grund, klein: groesse == .klein, haptik: stufe != .leise && stufe != .gefahrLeise, gesperrtBlass: false
        ))
        .disabled(gesperrt)
    }
}

/// Gelb heisst "deins": eigener Termin, eigenes Spiel, "Du bist dabei" (.dein-marker im Web).
struct DeinMarker: View {
    let text: String

    init(_ text: String) { self.text = text }

    var body: some View {
        Text(text)
            .font(Schrift.display(.halbfett, 12.5, relativeTo: .caption))
            .foregroundStyle(Farbe.onGold)
            .lineLimit(1)
            .minimumScaleFactor(0.6)
            .padding(.horizontal, 10)
            .frame(minHeight: 24)
            .background(Farbe.gold, in: Capsule())
    }
}

/// Hellblaue Marke fuer Zaehler und Status ohne Besitz ("Doppel", "Mitspieler gesucht").
struct BlaueMarke: View {
    let text: String

    init(_ text: String) { self.text = text }

    var body: some View {
        Text(text)
            .font(Schrift.display(.halbfett, 12.5, relativeTo: .caption))
            .foregroundStyle(Farbe.blueInk)
            .lineLimit(1)
            .padding(.horizontal, 10)
            .frame(minHeight: 24)
            .background(Farbe.blueSoft, in: Capsule())
    }
}

extension View {
    /// Eine waehlbare Pille (Chip, Option): gewaehlt hellblau mit blauer Linie, sonst weiss mit Linie.
    func auswahlPille(_ gewaehlt: Bool, hoehe: CGFloat = 44, rand: CGFloat = 16) -> some View {
        font(.subheadline.weight(.semibold))
            .foregroundStyle(gewaehlt ? Farbe.blueInk : Farbe.ink)
            .padding(.horizontal, rand)
            .frame(minHeight: hoehe)
            .background(gewaehlt ? Farbe.blueSoft : Farbe.surf, in: Capsule())
            .overlay(Capsule().strokeBorder(gewaehlt ? Farbe.blue : Farbe.line2, lineWidth: gewaehlt ? 1.5 : 1))
            .contentShape(Capsule())
    }
}

/// Rundes Schliessen-Kreuz oben rechts in einem Blatt.
struct SchliessenKnopf: View {
    let aktion: () -> Void

    var body: some View {
        Button(action: aktion) {
            Image(systemName: "xmark")
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(Farbe.ink2)
                .frame(width: 44, height: 44)
                .background(Farbe.chip, in: Circle())
        }
        .buttonStyle(.eintauchend(auf: Farbe.chip, klein: true, haptik: false))
        .accessibilityLabel("Schließen")
    }
}

