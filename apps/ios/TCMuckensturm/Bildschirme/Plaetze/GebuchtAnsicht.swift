import SwiftUI

/// Die Buchung ist sofort lesbar. Nur der Ball und der Haken bewegen sich.
struct GebuchtAnsicht: View {
    let gebucht: Gebucht
    let fertig: () -> Void
    let mitspieler: () -> Void

    @State private var da = false
    @Environment(\.accessibilityReduceMotion) private var ruhig

    var body: some View {
        VStack(spacing: 0) {
            Spacer(minLength: 12)
            Image(vereinsbild: "tcm_platz")
                .resizable()
                .scaledToFit()
                .frame(maxWidth: 268)
                .overlay {
                    GeometryReader { bild in
                        let massstab = bild.size.width / 320
                        if ruhig {
                            Flug(zeit: 620, massstab: massstab)
                        } else {
                            Color.clear
                                .keyframeAnimator(initialValue: CGFloat.zero, trigger: da) { _, zeit in
                                    Flug(zeit: zeit, massstab: massstab)
                                } keyframes: { _ in
                                    LinearKeyframe(620, duration: 0.62)
                                }
                        }
                    }
                }
                .accessibilityHidden(true)
                .padding(.bottom, 20)

            VStack(spacing: 8) {
                HStack(spacing: 8) {
                    HakenForm()
                        .trim(from: 0, to: ruhig || da ? 1 : 0)
                        .stroke(.white, style: StrokeStyle(lineWidth: 3, lineCap: .round, lineJoin: .round))
                        .frame(width: 20, height: 20)
                        .animation(ruhig ? nil : .easeOut(duration: 0.235).delay(0.385), value: da)
                        .frame(width: 26, height: 26)
                        .background(Farbe.green, in: Circle())
                        .opacity(ruhig || da ? 1 : 0)
                        .animation(ruhig ? nil : .easeOut(duration: 0.13).delay(0.35), value: da)
                        .accessibilityHidden(true)
                    Text(gebucht.titel)
                        .font(.system(size: 28, weight: .heavy))
                        .foregroundStyle(Farbe.ink)
                        .accessibilityAddTraits(.isHeader)
                }
                Text(gebucht.zeile)
                    .font(.system(size: 17))
                    .foregroundStyle(Farbe.ink2)
                if let art = gebucht.art, !art.isEmpty {
                    Text(art)
                        .font(.system(size: 15))
                        .foregroundStyle(Farbe.muted)
                }
            }
            .multilineTextAlignment(.center)
            .padding(.horizontal, Entwurf.rand)
            Spacer(minLength: 24)
            VStack(spacing: 8) {
                GrossKnopf(titel: "Fertig", aktion: fertig)
                if gebucht.frei {
                    GrossKnopf(titel: "Mitspieler eintragen", stil: .text, laeuft: gebucht.mitspielerVorgemerkt, aktion: mitspieler)
                }
            }
            .padding(.horizontal, Entwurf.rand)
            .padding(.bottom, 12)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Farbe.surf)
        .onAppear {
            guard !da else { return }
            da = true
            UIAccessibility.post(notification: .announcement, argument: "\(gebucht.titel), \(gebucht.zeile)")
        }
    }
}

/// Zwei Wurfparabeln in den Koordinaten von tcm_platz.svg (320 × 214).
private struct Flug: View {
    let zeit: CGFloat
    let massstab: CGFloat

    nonisolated init(zeit: CGFloat, massstab: CGFloat) {
        self.zeit = zeit
        self.massstab = massstab
    }

    var body: some View {
        let u = min(zeit / 350, 1)
        let v = max(0, (zeit - 350) / 270)
        let x = 42 + 156 * u + 13 * v * (2 - v)
        let y = 138 - 20 * u - 4 * v
        let hoehe = (67 + 124 * u) * (1 - u) + 48 * v * (1 - v)
        let radius = (8 + 2.6 * u) * massstab
        ZStack {
            Ellipse()
                .fill(.black.opacity(0.44 - Double(hoehe) / 215))
                .frame(width: 22 * massstab, height: 7.6 * massstab)
                .position(x: (x + 0.12 * hoehe) * massstab, y: y * massstab)
            LogoBall()
                .frame(width: 2 * radius, height: 2 * radius)
                .rotationEffect(.degrees(Double(-256 + 187 * u + 69 * v)))
                .position(x: x * massstab, y: (y - hoehe) * massstab - radius)
                .opacity(min(Double(zeit) / 58, 1))
        }
    }
}
