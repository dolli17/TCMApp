/**
 * Ideen (TCM-102, Entwurf B): Unterseite des Kontos
 *
 * Kopf wie die Tabs (SeitenKopf mit Unterzeile, darunter „Beliebt | Neu“ als
 * ReiterWahl wie auf Plätze und Verein), je Idee eine Karte wie unter
 * „Offene Spiele“: Titel, die ganze Beschreibung, unten links das Datum oder
 * gelb „Deine Idee“, rechts die Herz-Kapsel. „Idee vorschlagen“ steht unten
 * fest als grosser Knopf und oeffnet das Blatt (RueckmeldungBlatt).
 *
 * Die Stimme ist optimistisch (IdeenLogik.stimmeGeben): Herz und Zahl
 * wechseln sofort; lehnt die Datenbank ab, gilt wieder der alte Stand und
 * ihr Satz erscheint als Fehlerleiste wie im Konto. Android und Web bauen
 * dasselbe nach derselben Vorgabe (TCM-99).
 */

import SwiftUI

struct IdeenBildschirm: View {
    @Environment(Sitzung.self) private var sitzung
    @State private var sortierung: IdeenSortierung = .beliebt
    @State private var ideen: [Idee]?
    @State private var fehler: String?
    @State private var laedt = true
    @State private var aktualisiert = false
    @State private var blatt: RueckmeldungsArt?
    @State private var meldung: String?
    @State private var fehlerMeldung: String?
    /// Ideen, deren Stimme gerade unterwegs ist: ein weiterer Tipp wartet nicht, er faellt weg.
    @State private var laufend: Set<String> = []

    /// Nummer des juengsten Ladens. Ein aelteres kommt sonst spaeter an und ersetzt die neuere Liste.
    @State private var ladung = 0

    private var daten: Ideendaten { Ideendaten(client: sitzung.client) }

    var body: some View {
        VStack(spacing: 0) {
            ZurueckKopf()
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    VStack(alignment: .leading, spacing: 18) {
                        SeitenKopf(titel: IdeenLogik.titel, unterzeile: IdeenLogik.unterzeile)
                        ReiterWahl(
                            optionen: IdeenSortierung.allCases.map { ($0, $0.text) },
                            auswahl: $sortierung
                        )
                    }
                    .padding(.bottom, 18)
                    if let fehler {
                        FehlerZeile(text: fehler, erneut: Erneut(laeuft: aktualisiert) { Task { await laden(.nachladen) } })
                            .padding(.bottom, 12)
                    }
                    if laedt && ideen == nil {
                        ProgressView().tint(Farbe.muted).frame(maxWidth: .infinity).padding(.vertical, 40)
                    } else if let liste = ideen {
                        if liste.isEmpty {
                            LeerKarte(symbol: "lightbulb", titel: IdeenLogik.leer, knopf: IdeenLogik.vorschlagen) { blatt = .idee }
                        } else {
                            VStack(spacing: 12) {
                                ForEach(liste) { i in
                                    IdeeKarte(idee: i, gesperrt: laufend.contains(i.id)) { stimme(i) }
                                }
                            }
                        }
                    }
                }
                .padding(.horizontal, Entwurf.rand)
                .padding(.top, 4)
                .padding(.bottom, 28)
            }
            .tennisAktualisieren { await laden(.nachladen) }
        }
        .fussLeiste {
            GrossKnopf(titel: IdeenLogik.vorschlagen) { blatt = .idee }
        }
        .navigationTitle(IdeenLogik.titel)
        .entwurfSeite()
        .navigationBarBackButtonHidden(true)
        // Beim Oeffnen und bei jedem Wechsel der Sortierung.
        .task(id: sortierung) { await laden(ideen == nil ? .erstes : .still) }
        .sheet(item: $blatt) { art in
            RueckmeldungBlatt(art: art) { gesendet in
                if gesendet == .idee { await laden(.still) }
            } fertig: { (meldung, fehlerMeldung) = ($0, nil) }
            .environment(sitzung)
        }
        .bestaetigung($meldung)
        .bestaetigung($fehlerMeldung, ok: false)
    }

    private enum Art { case erstes, nachladen, still }

    private func laden(_ art: Art) async {
        if art == .nachladen { aktualisiert = true }
        ladung += 1
        let nummer = ladung
        do {
            let liste = try await daten.ideen(sortierung)
            // Inzwischen neu geladen, etwa mit anderer Sortierung: Das gilt und raeumt auch auf.
            guard nummer == ladung else { return }
            ideen = liste
            fehler = nil
        } catch {
            guard nummer == ladung else { return }
            // Abgebrochen (Seite zu): kein Fehler zeigen.
            if !Task.isCancelled { fehler = Meldung.aus(error).text }
        }
        laedt = false
        aktualisiert = false
    }

    /// Herz setzen oder zuruecknehmen: sofort sichtbar, die Datenbank bestaetigt oder stellt zurueck.
    private func stimme(_ idee: Idee) {
        guard let liste = ideen, !laufend.contains(idee.id) else { return }
        let dafuer = !(idee.meineStimme ?? false)
        ideen = IdeenLogik.stimmeGeben(liste, id: idee.id, dafuer: dafuer)
        laufend.insert(idee.id)
        let d = daten
        Task {
            let r = await d.stimmeSetzen(idee.id, dafuer: dafuer)
            laufend.remove(idee.id)
            switch r {
            case let .zahl(n):
                ideen = ideen.map { IdeenLogik.zahlSetzen($0, id: idee.id, zahl: n, dafuer: dafuer) }
            case let .fehler(satz):
                ideen = ideen.map { IdeenLogik.zuruecksetzen($0, alt: idee) }
                (meldung, fehlerMeldung) = (nil, satz)
            }
        }
    }
}

// MARK: - Karte

/// Eine Idee als Karte wie unter „Offene Spiele“: Titel, Beschreibung, unten Datum oder „Deine Idee“ und das Herz.
/// Schrift in Textstilen (docs/design/ios-stil.md), damit sie mit der Schriftgroesse des Systems waechst.
private struct IdeeKarte: View {
    let idee: Idee
    let gesperrt: Bool
    let stimme: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(idee.titel ?? "")
                .font(.headline.weight(.bold))
                .foregroundStyle(Farbe.ink)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityAddTraits(.isHeader)
            if let b = idee.beschreibung, !b.isEmpty {
                Text(b)
                    .font(.subheadline)
                    .foregroundStyle(Farbe.ink2)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.top, 4)
            }
            HStack(spacing: 12) {
                if idee.istEigene == true {
                    DeinMarker(IdeenLogik.deineIdee)
                } else if let datum = IdeenLogik.datum(idee.angelegtAm) {
                    Text(datum).font(.footnote).monospacedDigit().foregroundStyle(Farbe.muted)
                }
                Spacer(minLength: 8)
                HerzKapsel(dafuer: idee.meineStimme ?? false, zahl: idee.stimmen ?? 0, gesperrt: gesperrt, aktion: stimme)
            }
            .padding(.top, 12)
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Farbe.surf, in: RoundedRectangle(cornerRadius: Entwurf.karte, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: Entwurf.karte, style: .continuous).strokeBorder(Farbe.line, lineWidth: 1))
    }
}

// MARK: - Herz-Kapsel

/**
 * Herz und Zahl in einer Kapsel, mindestens 44 hoch. Abgestimmt hellblau mit
 * gefuelltem blauem Herz, sonst grau mit Umriss. Beim Geben springt das Herz
 * nach oben (mit leichter Haptik), beim Zuruecknehmen federt es kurz nach unten;
 * unter „Bewegung reduzieren“ ohne Sprung.
 */
struct HerzKapsel: View {
    let dafuer: Bool
    let zahl: Int
    var gesperrt = false
    let aktion: () -> Void

    /// Zaehlen je Richtung; jeder Wechsel loest die Bewegung einmal aus.
    @State private var hoch = 0
    @State private var runter = 0

    var body: some View {
        Button {
            guard !gesperrt else { return }
            if dafuer { runter += 1 } else { hoch += 1 }
            aktion()
        } label: {
            HStack(spacing: 7) {
                Image(systemName: dafuer ? "heart.fill" : "heart")
                    .font(.body.weight(.semibold))
                    .foregroundStyle(dafuer ? Farbe.blue : Farbe.ink2)
                    .modifier(HerzSprung(hoch: hoch, runter: runter))
                Text("\(zahl)")
                    .font(.subheadline.weight(.semibold))
                    .monospacedDigit()
                    .foregroundStyle(dafuer ? Farbe.blueInk : Farbe.ink)
                    .rollendeZahl(zahl)
            }
            .padding(.leading, 12)
            .padding(.trailing, 15)
            .frame(minWidth: 44, minHeight: 44)
            .background(dafuer ? Farbe.blueSoft : Farbe.chip, in: Capsule())
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .sensoryFeedback(.impact(weight: .light), trigger: hoch)
        .accessibilityLabel(IdeenLogik.herzLabel(dafuer: dafuer, zahl: zahl))
        .accessibilityAddTraits(dafuer ? [.isSelected] : [])
    }
}

/**
 * Der Sprung des Herzens als Symbol-Effekt: beim Geben nach oben, beim
 * Zuruecknehmen kurz nach unten; ohne Bewegung (Bedienungshilfen) steht es still.
 *
 * Nicht mit keyframeAnimator: der loeste im Simulator zwar aus, in der
 * Bildschirmaufnahme blieb das Herz aber gleich gross, waehrend "heart" zu
 * "heart.fill" wechselte. Der Symbol-Effekt ist fuer genau diesen Wechsel da
 * (geprueft per Aufnahme im Simulator, TCM-102).
 */
private struct HerzSprung: ViewModifier {
    let hoch: Int
    let runter: Int
    @Environment(\.accessibilityReduceMotion) private var ruhig

    func body(content: Content) -> some View {
        if ruhig {
            content
        } else {
            content
                .symbolEffect(.bounce.up, options: .speed(1.2), value: hoch)
                .symbolEffect(.bounce.down, value: runter)
        }
    }
}
