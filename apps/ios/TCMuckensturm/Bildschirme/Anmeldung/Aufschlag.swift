import SwiftUI

/**
 * Nach der Anmeldung: der Spieler im Vereinslogo schlaegt auf, der Ball
 * fliegt gross auf einen zu, dann "Hallo, Vorname" mit dem heutigen Datum
 * (Entwurf: AnmeldenAufschlag). Alle Masse im Raster des Logos (630 x 270).
 */
enum AufschlagZeit {
    /// Ab hier statt des Logos die Ebenen: Rumpf, Wurfarm, Schlagarm, Ball.
    static let tausch = 0.55
    /// Das Logo zeigt schon die Trophy-Haltung, der Ball ist geworfen. Von dort
    /// nach Zeitlupen eines Profi-Aufschlags: Ellbogen hoch, Schlaeger faellt
    /// hinter den Ruecken, Hochschwung mit nachziehendem Schlaeger, Treffer mit
    /// gestrecktem Arm, Pronation nach vorn, Ausschwung.
    static let ellbogen = 0.70
    static let drop = 0.80
    static let hoch = 0.96
    static let treffer = 1.03
    static let pronation = 1.13
    static let ausschwung = 1.42
    /// Der Ball ist beim Nutzer, das Blatt "Hallo" blendet ein.
    static let hallo = 1.62
}

/**
 * Arme als Gelenkketten mit festen Laengen. Bewegt werden nur die Winkel
 * (Grad, 0 = rechts, 90 = unten), damit nichts staucht oder dehnt.
 */
private enum Arm {
    static let oberarm = 65.0, unterarm = 68.0, griff = 66.0, kopfLaenge = 41.0, kopfBreite = 22.0
    /// Wurfarm: Schulter und Laengen so, dass er gestreckt wie im Logo steht.
    static let wurfSchulter = CGPoint(x: 132, y: 122)
    static let wurfOber = 62.0, wurfUnter = 62.0
}

private func weiter(_ p: CGPoint, _ w: Double, _ l: Double) -> CGPoint {
    CGPoint(x: p.x + cos(w * .pi / 180) * l, y: p.y + sin(w * .pi / 180) * l)
}

private struct Pose {
    var schulter: CGPoint, ellbogen: CGPoint, hand: CGPoint, hals: CGPoint, kopf: CGPoint, winkel: Double

    init(schulter s: CGPoint, a1: Double, a2: Double, a3: Double) {
        schulter = s
        ellbogen = weiter(s, a1, Arm.oberarm)
        hand = weiter(ellbogen, a2, Arm.unterarm)
        hals = weiter(hand, a3, Arm.griff)
        kopf = weiter(hals, a3, Arm.kopfLaenge)
        winkel = a3
    }
}

/// Wert zur Zeit t auf einer Zeitleiste, je Abschnitt mit eigener Kurve.
private func spur(_ t: Double, _ zeiten: [Double], _ werte: [Double], _ kurven: [(Double, Double, Double, Double)]) -> Double {
    for i in 0..<(zeiten.count - 1) where t < zeiten[i + 1] {
        let roh = max(0, (t - zeiten[i]) / (zeiten[i + 1] - zeiten[i]))
        let k = kurven[i]
        return werte[i] + (werte[i + 1] - werte[i]) * Bewegung.kurve(k.0, k.1, k.2, k.3, roh)
    }
    return werte[werte.count - 1]
}

private let linear = (0.0, 0.0, 1.0, 1.0)
private let weich = (0.42, 0.0, 0.58, 1.0)

private func pose(_ t: Double) -> Pose {
    typealias Z = AufschlagZeit
    let zeiten = [0, Z.tausch, Z.ellbogen, Z.drop, Z.hoch, Z.treffer, Z.pronation, Z.ausschwung]
    // Ausholen weich, zum Treffer beschleunigen, nach dem Treffer auslaufen.
    let kurven = [linear, weich, weich, (0.4, 0, 0.9, 0.7), (0.6, 0, 1, 1), (0, 0.6, 0.4, 1), (0.15, 0.7, 0.3, 1)]
    let a1 = spur(t, zeiten, [135, 135, 238, 240, 262, 280, 320, 420], kurven)
    // Unterarm relativ zum Oberarm: der Ellbogen bleibt beim Ausholen gebeugt
    // und streckt sich nie zur Seite, die Hand wandert hinter den Kopf.
    let a2 = a1 + spur(t, zeiten, [135, 135, 160, 235, 348, 360, 380, 400], kurven)
    // Der Schlaeger haengt beim Hochschwung nach und peitscht erst zum Treffer durch.
    let a3 = spur(t, zeiten, [-67, -67, -215, -268, -218, -82, 0, 112], kurven)
    // Der Koerper streckt sich zum Treffer: die Schulter geht etwas hoch.
    let sx = spur(t, zeiten, [60, 60, 59, 58, 62, 66, 72, 74], kurven)
    let sy = spur(t, zeiten, [182, 182, 178, 176, 168, 164, 168, 176], kurven)
    return Pose(schulter: CGPoint(x: sx, y: sy), a1: a1, a2: a2, a3: a3)
}

/// Der Wurfarm faellt, sobald es losgeht, und legt sich an die Brust.
private func wurfarm(_ t: Double) -> (ellbogen: CGPoint, hand: CGPoint) {
    let zeiten = [0, AufschlagZeit.tausch, AufschlagZeit.tausch + 0.2, AufschlagZeit.treffer + 0.04, 9]
    let kurven = [linear, weich, (0.3, 0, 0.5, 1), linear]
    let ober = spur(t, zeiten, [-62, -62, 10, 75, 75], kurven)
    let unter = spur(t, zeiten, [-62, -62, -95, -165, -165], kurven)
    let e = weiter(Arm.wurfSchulter, ober, Arm.wurfOber)
    return (e, weiter(e, unter, Arm.wurfUnter))
}

/// Ball: aus dem Logo im Bogen hoch ueber den Kopf, faellt in den Treffpunkt, dann gross auf den Nutzer zu.
private func ball(_ t: Double) -> (ort: CGPoint, groesse: Double, drehung: Double) {
    typealias Z = AufschlagZeit
    let k = Pose.treffpunkt
    let start = CGPoint(x: 592, y: 207)
    let scheitel = CGPoint(x: k.x + 12, y: k.y - 40)
    let drehung = -620 * min(1, max(0, (t - Z.tausch) / (Z.treffer + 0.5 - Z.tausch)))
    let oben = Z.treffer - 0.1
    if t < oben {
        let roh = max(0, (t - Z.tausch) / (oben - Z.tausch))
        let f = Bewegung.kurve(0.2, 0.55, 0.45, 1, roh)
        let x = start.x + (scheitel.x - start.x) * Bewegung.kurve(0.3, 0, 0.6, 1, roh)
        return (CGPoint(x: x, y: start.y + (scheitel.y - start.y) * f), 1 - 0.45 * f, drehung)
    }
    if t < Z.treffer {
        let f = Bewegung.kurve(0.5, 0, 1, 1, (t - oben) / (Z.treffer - oben))
        return (CGPoint(x: scheitel.x + (k.x - scheitel.x) * f, y: scheitel.y + (k.y - scheitel.y) * f), 0.55, drehung)
    }
    let f = Bewegung.kurve(0.55, 0, 0.9, 0.6, min(1, (t - Z.treffer) / 0.5))
    return (CGPoint(x: k.x + (315 - k.x) * f, y: k.y + (560 - k.y) * f), 0.55 + (90 - 0.55) * f, drehung)
}

private extension Pose {
    /// Mitte des Schlaegerkopfs im Treffpunkt, etwas versetzt.
    static var treffpunkt: CGPoint {
        let k = pose(AufschlagZeit.treffer).kopf
        return CGPoint(x: k.x + 2, y: k.y - 4)
    }
}

/// Das Logo der Anmeldung; mit `start` laeuft ab diesem Zeitpunkt der Aufschlag.
struct AufschlagLogo: View {
    let breite: CGFloat
    let start: Date?
    @Environment(\.colorScheme) private var schema

    var body: some View {
        let hoehe = breite * 270 / 630
        Group {
            if let start {
                TimelineView(.animation) { k in
                    ebenen(k.date.timeIntervalSince(start))
                }
            } else {
                Image("Logo").resizable().scaledToFit()
            }
        }
        .frame(width: breite, height: hoehe)
    }

    private func glied(_ a: CGPoint, _ b: CGPoint, _ breite: Double, _ s: CGFloat, _ farbe: Color) -> some View {
        Path { w in w.move(to: a); w.addLine(to: b) }
            .applying(CGAffineTransform(scaleX: s, y: s))
            .stroke(farbe, style: StrokeStyle(lineWidth: breite * s, lineCap: .round))
    }

    @ViewBuilder private func schlagarm(_ p: Pose, _ s: CGFloat, _ farbe: Color) -> some View {
        glied(p.schulter, p.ellbogen, 24, s, farbe)
        glied(p.ellbogen, p.hand, 19, s, farbe)
        glied(p.hand, p.hals, 9, s, farbe)
        Path(ellipseIn: CGRect(x: -Arm.kopfLaenge, y: -Arm.kopfBreite, width: 2 * Arm.kopfLaenge, height: 2 * Arm.kopfBreite))
            .applying(CGAffineTransform(rotationAngle: p.winkel * .pi / 180)
                .concatenating(CGAffineTransform(translationX: p.kopf.x, y: p.kopf.y))
                .concatenating(CGAffineTransform(scaleX: s, y: s)))
            .stroke(farbe, lineWidth: 7 * s)
    }

    @ViewBuilder private func ebenen(_ t: Double) -> some View {
        let s = breite / 630
        if t < AufschlagZeit.tausch {
            Image("Logo").resizable().scaledToFit()
        } else {
            let p = pose(t)
            let b = ball(t)
            let blau = schema == .dark ? Color.white : Color(red: 0.165, green: 0.502, blue: 0.718)
            let w = wurfarm(t)
            // Bis zum Treffer ist der Schlagarm hinter dem Koerper, danach schwingt er davor durch.
            let vorn = t > AufschlagZeit.treffer
            ZStack(alignment: .topLeading) {
                if !vorn { schlagarm(p, s, blau) }
                LogoEbene(name: "LogoRumpf")
                glied(Arm.wurfSchulter, w.ellbogen, 19, s, blau)
                glied(w.ellbogen, w.hand, 14, s, blau)
                if vorn { schlagarm(p, s, blau) }
                LogoBall()
                    .rotationEffect(.degrees(b.drehung))
                    .scaleEffect(b.groesse * s)
                    .position(x: b.ort.x * s, y: b.ort.y * s)
            }
            .frame(width: breite, height: breite * 270 / 630, alignment: .topLeading)
        }
    }
}

/// Nach dem Aufschlag: Datum, "Hallo, Vorname", unten "Zum Fortfahren tippen".
struct HalloBlatt: View {
    let vorname: String?
    let weiter: () -> Void
    @State private var da = false
    @Environment(\.accessibilityReduceMotion) private var ruhig

    var body: some View {
        ZStack {
            Farbe.bg.ignoresSafeArea()
            VStack(spacing: 10) {
                Text(Self.datum(.now))
                    .font(.system(size: 15, weight: .bold))
                    .tracking(0.8)
                    .foregroundStyle(Farbe.blueInk)
                    .modifier(Hoch(da: da, verzug: 0.3, ruhig: ruhig))
                Text(HomeLogik.titel(vorname: vorname))
                    .font(.system(size: 40, weight: .heavy))
                    .tracking(-1.2)
                    .foregroundStyle(Farbe.ink)
                    .multilineTextAlignment(.center)
                    .modifier(Hoch(da: da, verzug: 0.45, ruhig: ruhig))
                    .accessibilityAddTraits(.isHeader)
            }
            .padding(.horizontal, 24)
            VStack {
                Spacer()
                Button("Zum Fortfahren tippen", action: weiter)
                    .buttonStyle(.plain)
                    .font(.system(size: 15, weight: .medium))
                    .foregroundStyle(Farbe.muted)
                    .frame(minHeight: 44)
                    .padding(.bottom, 24)
                    .modifier(Hoch(da: da, verzug: 1.0, ruhig: ruhig))
            }
        }
        .ignoresSafeArea(.keyboard)
        .contentShape(Rectangle())
        .onTapGesture(perform: weiter)
        .onAppear { da = true }
    }

    /// "DONNERSTAG, 19. NOVEMBER" in Berliner Zeit.
    static func datum(_ jetzt: Date) -> String {
        var stil = Date.FormatStyle(date: .omitted, time: .omitted, locale: Locale(identifier: "de_DE"), timeZone: TimeZone(identifier: "Europe/Berlin")!)
        stil = stil.weekday(.wide).day(.defaultDigits).month(.wide)
        return jetzt.formatted(stil).uppercased()
    }
}

/// Text blendet von unten ein.
private struct Hoch: ViewModifier {
    let da: Bool
    let verzug: Double
    let ruhig: Bool

    func body(content: Content) -> some View {
        content
            .opacity(da || ruhig ? 1 : 0)
            .offset(y: da || ruhig ? 0 : 14)
            .animation(.easeOut(duration: 0.5).delay(verzug), value: da)
    }
}
