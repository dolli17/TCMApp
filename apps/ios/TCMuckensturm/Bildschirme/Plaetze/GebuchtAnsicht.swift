import SwiftUI

/**
 * Bestaetigung nach dem Buchen, im selben Blatt (Entwurf: PlaetzeGebucht):
 * der Kreis waechst, der Platz steigt auf, der Haken springt auf, ein Ball
 * fliegt ein und tippt auf. Darunter was gebucht ist, unten "Fertig".
 */
struct GebuchtAnsicht: View {
    let gebucht: Gebucht
    let fertig: () -> Void
    let mitspieler: () -> Void

    @State private var da = false
    @Environment(\.accessibilityReduceMotion) private var ruhig

    var body: some View {
        let an = da || ruhig
        VStack(spacing: 0) {
            Spacer(minLength: 24)
            ZStack {
                Circle()
                    .fill(Farbe.blueSoft)
                    .frame(width: 150, height: 150)
                    .scaleEffect(an ? 1 : 0.6)
                    .opacity(an ? 1 : 0)
                    .animation(.spring(response: 0.45, dampingFraction: 0.6), value: an)
                Image(systemName: "sportscourt.fill")
                    .font(.system(size: 54, weight: .regular))
                    .foregroundStyle(Farbe.blue)
                    .offset(y: an ? 0 : 10)
                    .opacity(an ? 1 : 0)
                    .animation(.easeOut(duration: 0.4).delay(0.15), value: an)
                ZStack {
                    Circle().fill(Farbe.green)
                    if an { ZeichnenderHaken(farbe: .white, groesse: 26, strich: 3.2) }
                }
                .frame(width: 46, height: 46)
                .overlay(Circle().strokeBorder(Farbe.bg, lineWidth: 4))
                .scaleEffect(an ? 1 : 0)
                .animation(.spring(response: 0.4, dampingFraction: 0.5).delay(0.45), value: an)
                .offset(x: 52, y: 50)
                LogoBall()
                    .scaleEffect(0.42)
                    .frame(width: 23, height: 23)
                    .keyframeAnimator(initialValue: CGSize(width: -70, height: -60), trigger: da) { c, v in
                        c.offset(v).opacity(v.width < -50 ? 0 : 1)
                    } keyframes: { _ in
                        KeyframeTrack(\.width) {
                            CubicKeyframe(-70, duration: 0.5)
                            CubicKeyframe(0, duration: 0.45)
                        }
                        KeyframeTrack(\.height) {
                            CubicKeyframe(-60, duration: 0.5)
                            CubicKeyframe(0, duration: 0.45)
                            CubicKeyframe(-12, duration: 0.15)
                            CubicKeyframe(0, duration: 0.2)
                        }
                    }
                    .offset(x: 54, y: -56)
                    .opacity(ruhig ? 0 : 1)
            }
            .frame(height: 190)
            .accessibilityHidden(true)
            .padding(.bottom, 20)

            VStack(spacing: 8) {
                Text(gebucht.titel)
                    .font(.system(size: 28, weight: .heavy))
                    .foregroundStyle(Farbe.ink)
                    .multilineTextAlignment(.center)
                    .accessibilityAddTraits(.isHeader)
                Text(gebucht.zeile)
                    .font(.system(size: 17))
                    .foregroundStyle(Farbe.ink2)
                    .multilineTextAlignment(.center)
                if let art = gebucht.art, !art.isEmpty {
                    Text(art)
                        .font(.system(size: 15))
                        .foregroundStyle(Farbe.muted)
                        .multilineTextAlignment(.center)
                }
            }
            .padding(.horizontal, Entwurf.rand)
            .offset(y: an ? 0 : 12)
            .opacity(an ? 1 : 0)
            .animation(.easeOut(duration: 0.4).delay(0.35), value: an)
            Spacer(minLength: 24)
            VStack(spacing: 8) {
                GrossKnopf(titel: "Fertig", aktion: fertig)
                if gebucht.frei {
                    GrossKnopf(titel: "Mitspieler eintragen", stil: .text, aktion: mitspieler)
                }
            }
            .padding(.horizontal, Entwurf.rand)
            .padding(.bottom, 12)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Farbe.surf)
        .onAppear {
            da = true
            UIAccessibility.post(notification: .announcement, argument: gebucht.titel)
        }
    }
}
