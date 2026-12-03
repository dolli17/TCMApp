/**
 * Kein Zugang mehr (B22)
 *
 * Wie apps/mobile/app/kein-zugang.tsx. Die Weiche hat schon abgemeldet
 * (Sitzung.entscheiden); hier steht, warum, und wie man den Vorstand erreicht.
 */

import SwiftUI

struct KeinZugangBildschirm: View {
    @Environment(Sitzung.self) private var sitzung
    let grund: ZugangsGrund

    var body: some View {
        AnmeldeSeite(titel: KeinZugang.titel, unterzeile: KeinZugang.text(grund), symbol: "person.crop.circle.badge.xmark") {
            Section {
                Label {
                    Text("\(KeinZugang.kontakt) Du bist abgemeldet.").foregroundStyle(Farbe.ink)
                        .fixedSize(horizontal: false, vertical: true)
                } icon: {
                    Image(systemName: "info.circle").foregroundStyle(Farbe.blueInk)
                }
                .font(.system(size: 15))
                .padding(16)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Farbe.blueSoft, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            }
            // Blau der Kontakt, leise der Weg zu einem anderen Konto.
            KnopfZeile {
                // Der Kontakt steht im Impressum; ohne Adresse (lokal) fuehrt der Knopf zur Anmeldung.
                if let kontakt = sitzung.umgebung.webLink("/impressum#kontakt") {
                    Link(destination: kontakt) {
                        Text("Vorstand kontaktieren")
                            .font(.system(size: 17, weight: .bold))
                            .foregroundStyle(Farbe.onBrand)
                            .frame(maxWidth: .infinity, minHeight: 54)
                            .background(Farbe.blue, in: Capsule())
                    }
                    LeiserVerweis(text: "Mit einem anderen Konto anmelden") { sitzung.zurAnmeldung() }
                } else {
                    BreiterKnopf(text: "Zur Anmeldung") { sitzung.zurAnmeldung() }
                }
            }
        }
    }
}
