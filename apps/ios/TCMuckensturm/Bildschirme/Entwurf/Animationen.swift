import SwiftUI

/**
 * Kleine Bewegungen nach Aktionen, wie im Entwurf (Seite "Animationen").
 * Jede laeuft einmal je Aktion; unter "Bewegung reduzieren" entfaellt sie
 * und der Endzustand steht sofort da.
 */
enum Bewegung {
    /// Knopf gibt nach und springt in den neuen Zustand.
    static let feder = Animation.spring(response: 0.38, dampingFraction: 0.62)
    /// Zahlen und Aufklappen.
    static let weich = Animation.smooth(duration: 0.35)

    /// Kubische Bezierkurve wie `cubic-bezier(x1, y1, x2, y2)` in CSS: Fortschritt 0...1 auf 0...1.
    static func kurve(_ x1: Double, _ y1: Double, _ x2: Double, _ y2: Double, _ x: Double) -> Double {
        guard x > 0 else { return 0 }
        guard x < 1 else { return 1 }
        func b(_ t: Double, _ p1: Double, _ p2: Double) -> Double {
            let u = 1 - t
            return 3 * u * u * t * p1 + 3 * u * t * t * p2 + t * t * t
        }
        var lo = 0.0, hi = 1.0, t = x
        for _ in 0..<24 {
            t = (lo + hi) / 2
            if b(t, x1, x2) < x { lo = t } else { hi = t }
        }
        return b(t, y1, y2)
    }
}

// MARK: - Knopf wird zur Bestaetigung

/// Endzustand eines Knopfs nach der Aktion: Haken und kurzer Text.
struct Erledigt: Equatable {
    enum Stil { case gruen, gelb, grau }
    let text: String
    var stil: Stil = .gruen

    var vorne: Color {
        switch stil {
        case .gruen: Farbe.onBrand
        case .gelb: Farbe.onGold
        case .grau: Farbe.ink2
        }
    }

    var hinten: Color {
        switch stil {
        case .gruen: Farbe.green
        case .gelb: Farbe.gold
        case .grau: Farbe.chip
        }
    }
}

/// Haken, der sich einzeichnet.
struct HakenForm: Shape {
    func path(in r: CGRect) -> Path {
        var p = Path()
        p.move(to: CGPoint(x: r.minX + r.width * 0.2, y: r.minY + r.height * 0.52))
        p.addLine(to: CGPoint(x: r.minX + r.width * 0.4, y: r.minY + r.height * 0.72))
        p.addLine(to: CGPoint(x: r.minX + r.width * 0.8, y: r.minY + r.height * 0.3))
        return p
    }
}

struct ZeichnenderHaken: View {
    var farbe: Color
    var groesse: CGFloat = 20
    var strich: CGFloat = 2.6
    @State private var anteil: CGFloat = 0
    @Environment(\.accessibilityReduceMotion) private var ruhig

    var body: some View {
        HakenForm()
            .trim(from: 0, to: ruhig ? 1 : anteil)
            .stroke(farbe, style: StrokeStyle(lineWidth: strich, lineCap: .round, lineJoin: .round))
            .frame(width: groesse, height: groesse)
            .onAppear { withAnimation(.easeOut(duration: 0.3).delay(0.08)) { anteil = 1 } }
            .accessibilityHidden(true)
    }
}

/// Inhalt eines Knopfs im erledigten Zustand: Haken und Text.
struct ErledigtInhalt: View {
    let erledigt: Erledigt
    var schrift: Font = .system(size: 17, weight: .bold)

    var body: some View {
        HStack(spacing: 8) {
            ZeichnenderHaken(farbe: erledigt.vorne)
            Text(erledigt.text).font(schrift)
        }
        .foregroundStyle(erledigt.vorne)
        .transition(.opacity.combined(with: .scale(scale: 0.85)))
    }
}

extension View {
    /// Gibt beim Wechsel kurz nach und federt zurueck (Knopf nach der Aktion).
    func nachgeben<W: Equatable>(bei wert: W) -> some View {
        modifier(Nachgeben(wert: wert))
    }
}

private struct Nachgeben<W: Equatable>: ViewModifier {
    let wert: W
    @Environment(\.accessibilityReduceMotion) private var ruhig

    func body(content: Content) -> some View {
        if ruhig {
            content
        } else {
            content.keyframeAnimator(initialValue: 1.0, trigger: wert) { c, s in
                c.scaleEffect(s)
            } keyframes: { _ in
                CubicKeyframe(0.94, duration: 0.1)
                SpringKeyframe(1.0, duration: 0.4, spring: .bouncy)
            }
        }
    }
}

// MARK: - Zahlen

extension View {
    /// Zahl rollt beim Aendern (Anzahl, Betrag, freie Plaetze).
    func rollendeZahl<W: Equatable>(_ wert: W) -> some View {
        modifier(RollendeZahl(wert: wert))
    }
}

private struct RollendeZahl<W: Equatable>: ViewModifier {
    let wert: W
    @Environment(\.accessibilityReduceMotion) private var ruhig

    func body(content: Content) -> some View {
        content
            .contentTransition(ruhig ? .identity : .numericText())
            .animation(ruhig ? nil : Bewegung.weich, value: wert)
    }
}

// MARK: - Spiel laeuft

/// Gruener Punkt, der dezent einen Ring aussendet, solange das Spiel laeuft.
struct LaeuftPunkt: View {
    var groesse: CGFloat = 8
    @State private var puls = false
    @Environment(\.accessibilityReduceMotion) private var ruhig

    var body: some View {
        Circle()
            .fill(Farbe.green)
            .frame(width: groesse, height: groesse)
            .background {
                if !ruhig {
                    Circle()
                        .fill(Farbe.green)
                        .scaleEffect(puls ? 2.8 : 1)
                        .opacity(puls ? 0 : 0.45)
                        .animation(.easeOut(duration: 1.8).repeatForever(autoreverses: false).delay(0.6), value: puls)
                }
            }
            .onAppear { puls = true }
            .accessibilityHidden(true)
    }
}

// MARK: - Logo-Ebenen

/**
 * Das Vereinslogo in Ebenen (Ressourcen: LogoOhneBall, LogoRumpf),
 * alle 630 x 270 wie "Logo". Im Dunkeln weiss wie das dunkle "Logo".
 */
struct LogoEbene: View {
    let name: String
    @Environment(\.colorScheme) private var schema

    var body: some View {
        if schema == .dark {
            Image(name).resizable().renderingMode(.template).foregroundStyle(.white)
        } else {
            Image(name).resizable()
        }
    }
}

/// Der gelbe Ball aus dem Logo, mit Naht.
struct LogoBall: View {
    var body: some View {
        ZStack {
            Circle().fill(Color(red: 0.973, green: 0.722, blue: 0))
            Path { p in
                p.move(to: CGPoint(x: 3, y: 19))
                p.addQuadCurve(to: CGPoint(x: 33, y: 33), control: CGPoint(x: 23, y: 15))
                p.addQuadCurve(to: CGPoint(x: 51, y: 53), control: CGPoint(x: 43, y: 51))
            }
            .stroke(.white, style: StrokeStyle(lineWidth: 4, lineCap: .round))
            .frame(width: 54, height: 54)
            .scaleEffect(1)
        }
        .frame(width: 54, height: 54)
    }
}

// MARK: - App startet

/// Waehrend die App ihre Daten holt: der Ball aus dem Logo hüpft.
struct LadeLogo: View {
    var breite: CGFloat = 200
    @Environment(\.accessibilityReduceMotion) private var ruhig

    var body: some View {
        let s = breite / 630
        ZStack(alignment: .topLeading) {
            LogoEbene(name: "LogoOhneBall")
            LogoBall()
                .scaleEffect(s)
                .frame(width: 54 * s, height: 54 * s)
                .keyframeAnimator(initialValue: 0.0, repeating: !ruhig) { c, y in
                    c.offset(y: y)
                } keyframes: { _ in
                    CubicKeyframe(0, duration: 0.15)
                    CubicKeyframe(-46 * s, duration: 0.32)
                    CubicKeyframe(0, duration: 0.32)
                    CubicKeyframe(0, duration: 0.25)
                }
                .offset(x: (592 - 27) * s, y: (207 - 27) * s)
        }
        .frame(width: breite, height: breite * 270 / 630)
        .accessibilityElement()
        .accessibilityLabel("TC Muckensturm wird geladen")
    }
}

// MARK: - Kurze Pille

/// Kurze dunkle Pille, die sich nach zwei Sekunden selbst ausblendet ("Im Kalender eingetragen").
struct KurzPille: View {
    let text: String

    var body: some View {
        Text(text)
            .font(.system(size: 14, weight: .semibold))
            .foregroundStyle(Farbe.bg)
            .padding(.horizontal, 12)
            .padding(.vertical, 7)
            .background(Farbe.ink, in: Capsule())
            .shadow(color: .black.opacity(0.25), radius: 10, y: 6)
            .fixedSize()
            .transition(.opacity.combined(with: .offset(y: -6)))
            .onAppear { UIAccessibility.post(notification: .announcement, argument: text) }
    }
}

// MARK: - Rueckgaengig

/**
 * Dunkle Leiste nach dem Eintragen (wie bei Starbucks): was eingetragen ist,
 * "Rückgängig", darunter eine Linie, die in acht Sekunden ablaeuft. Ob die
 * Ruecknahme noch geht, entscheidet die Datenbank (void_drink_purchase).
 */
struct RueckgaengigLeiste: View {
    let text: String
    var dauer: Double = 8
    let laeuft: Bool
    let rueckgaengig: () -> Void
    @State private var rest: CGFloat = 1
    @Environment(\.accessibilityReduceMotion) private var ruhig

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                Image(systemName: "checkmark.circle.fill").foregroundStyle(Farbe.green)
                Text(text)
                    .font(Schrift.text(.halbfett, 15))
                    .foregroundStyle(Farbe.bg)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .fixedSize(horizontal: false, vertical: true)
                Button(action: rueckgaengig) {
                    if laeuft {
                        ProgressView().tint(Farbe.gold)
                    } else {
                        Text("Rückgängig").font(.system(size: 15, weight: .bold)).foregroundStyle(Farbe.gold)
                    }
                }
                .buttonStyle(.plain)
                .frame(minWidth: 44, minHeight: 44)
                .disabled(laeuft)
            }
            .padding(.leading, 16)
            .padding(.trailing, 10)
            .padding(.vertical, 4)
            GeometryReader { g in
                Capsule().fill(Farbe.gold.opacity(0.9))
                    .frame(width: g.size.width * rest, height: 3)
            }
            .frame(height: 3)
            .padding(.horizontal, 16)
            .padding(.bottom, 8)
            .accessibilityHidden(true)
        }
        .background(Farbe.ink, in: RoundedRectangle(cornerRadius: 22))
        .shadow(color: .black.opacity(0.25), radius: 8, y: 6)
        .transition(.move(edge: .bottom).combined(with: .opacity))
        .onAppear {
            UIAccessibility.post(notification: .announcement, argument: text)
            if !ruhig { withAnimation(.linear(duration: dauer)) { rest = 0 } }
        }
    }
}

// MARK: - Ziehen zum Aktualisieren

/// Der gelbe Ball dreht sich, solange nachgeladen wird.
struct TennisballKreisel: View {
    @State private var dreht = false
    @Environment(\.accessibilityReduceMotion) private var ruhig

    var body: some View {
        LogoBall()
            .scaleEffect(26.0 / 54)
            .frame(width: 26, height: 26)
            .rotationEffect(.degrees(dreht ? 360 : 0))
            .animation(ruhig ? nil : .linear(duration: 0.8).repeatForever(autoreverses: false), value: dreht)
            .onAppear { dreht = true }
            .accessibilityLabel("Wird aktualisiert")
    }
}

extension View {
    /**
     * Wie `refreshable`, aber statt des grauen Kreisels dreht sich oben ein
     * Tennisball. Der Kreisel des Systems ist app-weit unsichtbar (TCMuckensturmApp).
     */
    func tennisAktualisieren(_ aktion: @escaping @Sendable () async -> Void) -> some View {
        modifier(TennisAktualisieren(aktion: aktion))
    }
}

private struct TennisAktualisieren: ViewModifier {
    let aktion: @Sendable () async -> Void
    @State private var laeuft = false

    func body(content: Content) -> some View {
        content
            .refreshable {
                await MainActor.run { laeuft = true }
                // Eigene Task: Der Ball ueber der Liste baut die Ansicht neu auf, und
                // SwiftUI bricht dabei die Task von refreshable ab. Ein abgebrochener
                // Aufruf kaeme sonst als "Keine Verbindung zum Server" an.
                await Task { await aktion() }.value
                await MainActor.run { laeuft = false }
            }
            .overlay(alignment: .top) {
                if laeuft {
                    TennisballKreisel()
                        .padding(.top, 18)
                        .transition(.scale.combined(with: .opacity))
                        .allowsHitTesting(false)
                }
            }
            .animation(.snappy, value: laeuft)
    }
}
