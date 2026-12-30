/**
 * Getraenke (apps/mobile/app/(tabs)/verein/(reiter)/getraenke.tsx), ein Reiter von "Verein"
 *
 * Oben der laufende Monat, darunter die Karte als Liste mit Zaehler: man
 * sammelt, was man genommen hat, und traegt es ueber die Leiste unten auf
 * einmal ein. Gebucht wird dabei je Artikel (entnahme_buchen), es gibt
 * keinen Sammelauftrag. Was dabei gilt, entscheidet GetraenkeZustand.
 *
 * "Zuletzt" zeigt die eigenen Entnahmen des Monats; zuruecknehmen geht nur
 * bis stornierbar_bis (vom Server je Entnahme). Ein Takt alle 30 Sekunden
 * blendet den Knopf rechtzeitig aus - sonst tippt jemand nach zwanzig
 * Minuten auf etwas, das die Datenbank abweist.
 */

import SwiftUI

struct GetraenkeAnsicht: View {
    @Environment(Sitzung.self) private var sitzung
    @Environment(VereinZustand.self) private var zustand
    @Environment(\.dynamicTypeSize) private var textgroesse
    @ScaledMetric(relativeTo: .body) private var namensgroesse: CGFloat = 18
    @State private var getippt = 0
    @State private var zuletzt = false
    @Environment(\.accessibilityReduceMotion) private var ruhig

    private var z: GetraenkeZustand { zustand.getraenke }

    var body: some View {
        let summe = zustand.korbSumme
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                VereinKopf().padding(.bottom, 22)
                if sitzung.ich?.mitglied == false {
                    // Getraenke ueber die App nur fuer Mitglieder (wie Android und Web).
                    NurFuerMitglieder(text: NurMitglieder.getraenke)
                } else {
                if let fehler = z.fehler {
                    FehlerZeile(text: fehler, erneut: Erneut(laeuft: z.aktualisiert) { z.ladeNeu(sitzung, vonHand: true) })
                        .padding(.bottom, 16)
                }
                if z.laedt {
                    ProgressView().tint(Farbe.muted).frame(maxWidth: .infinity).padding(.vertical, 24)
                } else {
                    if let entnahmen = z.entnahmen, let summe = z.summe {
                        Button { zuletzt = true } label: { Monatszeile(buchungen: entnahmen, betrag: summe, jetzt: z.jetzt) }
                            .disabled(z.laeuft)
                            .buttonStyle(.plain)
                            .padding(.bottom, 20)
                    }
                    let gruppen = Self.abschnitte(z.karte)
                    ForEach(Array(gruppen.enumerated()), id: \.element.titel) { i, g in
                        // Wie im Entwurf: graue Leiste mit dem Titel, rechts der Hinweis.
                        let stapeln = textgroesse >= .xLarge
                        let kopf = stapeln ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4))
                            : AnyLayout(HStackLayout(alignment: .firstTextBaseline))
                        kopf {
                            Text(g.titel).font(.body.bold()).foregroundStyle(Farbe.ink)
                                .accessibilityAddTraits(.isHeader)
                            if !stapeln { Spacer(minLength: 8) }
                            if i == 0 {
                                Text("Mit + auswählen, unten eintragen")
                                    .font(.subheadline)
                                    .foregroundStyle(Farbe.ink2)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                        }
                        .padding(.horizontal, 14)
                        .padding(.vertical, 8)
                        .frame(maxWidth: .infinity, minHeight: 40, alignment: .leading)
                        .background(Farbe.chip, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                        .padding(.bottom, 4)
                        ZeilenStapel(daten: g.artikel, einzug: 66) { zeile($0) }
                            .padding(.bottom, 16)
                    }
                }
                }
            }
            .padding(.horizontal, Entwurf.rand)
            // Platz fuer die Leiste unten, damit die letzte Zeile frei bleibt.
            .padding(.bottom, summe.stueck > 0 ? 84 : 28)
        }
        .tennisAktualisieren { await z.laden(sitzung, vonHand: true) }
        .navigationDestination(isPresented: $zuletzt) { ZuletztSeite(z: z) }
        .safeAreaInset(edge: .bottom) {
            // Noch groesser deckte sie die Karte ganz zu. Der Grund am Knopf hat dieselbe Grenze.
            let leiste = unten(summe).dynamicTypeSize(...DynamicTypeSize.accessibility1)
                .padding(.horizontal, Tokens.Abstand.m).padding(.bottom, 8)
            // Mehrere lange Gruende in grosser Schrift: Dann rollt sie, und die Knoepfe ganz unten sind zuerst zu sehen.
            ZweiDrittel {
                ViewThatFits(in: .vertical) {
                    leiste
                    ScrollView { leiste.padding(.top, 8) }.defaultScrollAnchor(.bottom).scrollBounceBehavior(.basedOnSize)
                }
            }
            .vorgangSchwebt(z.eintragen)
            .vorgangSchwebt(z.zurueck)
            .animation(ruhig ? nil : .easeOut(duration: 0.22), value: z.meldung)
            .animation(ruhig ? nil : .easeOut(duration: 0.22), value: z.angebot?.id)
            .animation(ruhig ? nil : .easeOut(duration: 0.22), value: summe.stueck > 0)
        }
        .sensoryFeedback(.impact(weight: .light), trigger: getippt)
        // Auch zurueck auf den Reiter oder Tab: still nachladen, ohne Ladekreis.
        .onAppear { z.ladeNeu(sitzung) }
        .task { await z.takte(sitzung) }
        .task(id: z.markiert) {
            guard z.markiert != nil else { return }
            try? await Task.sleep(for: .seconds(5))
            if !Task.isCancelled { z.markiert = nil }
        }
        // Erfolg verschwindet nach ein paar Sekunden, ein Fehler bleibt, bis man ihn schliesst.
        .task(id: z.rueckgaengig?.id) {
            guard z.rueckgaengig != nil else { return }
            try? await Task.sleep(for: .seconds(8))
            if !Task.isCancelled, !z.zurueck.laeuft { z.rueckgaengig = nil }
        }
        .task(id: z.meldung) {
            guard let m = z.meldung, m.ok else { return }
            try? await Task.sleep(for: .seconds(8))
            if !Task.isCancelled { z.meldung = nil }
        }
    }

    /// Was unten ueber der Karte schwebt. Ein Grund steht dort, wo der Knopf war.
    private func unten(_ summe: (stueck: Int, sorten: Int, betrag: Int)) -> some View {
        let offen = z.eintragen.fehler?.ohneAntwort == true
        return VStack(spacing: 8) {
            if let meldung = z.meldung { Toast(meldung: meldung) { z.meldung = nil } }
            if let r = z.angebot {
                RueckgaengigLeiste(text: r.text, laeuft: z.zurueck.laeuft) { z.macheRueckgaengig(sitzung) }
                    .disabled(z.laeuft)
                    .id(r.id)
            }
            if z.zurueck.fehler != nil {
                MitGrund(vorgang: z.zurueck) { if !offen { ansehen } }
                    .shadow(color: .black.opacity(0.15), radius: 12, y: 6)
                    .transition(.opacity)
            }
            if summe.stueck > 0 || z.eintragen.fehler != nil {
                MitGrund(vorgang: z.eintragen) {
                    VStack(spacing: 8) {
                        if offen { ansehen }
                        if summe.stueck > 0 {
                            let auswahl = z.auswahl
                            Korbleiste(stueck: summe.stueck, sorten: summe.sorten, betrag: summe.betrag, vorgang: z.eintragen) {
                                z.trageEin(auswahl, sitzung)
                            }
                            .disabled(z.laeuft)
                        }
                    }
                }
                // Nur um den ganzen Knopf, nicht um den roten Kreis.
                .shadow(
                    color: z.eintragen.phase == .gescheitert ? .clear : z.eintragen.fehler == nil ? Farbe.blue.opacity(0.3) : .black.opacity(0.15),
                    radius: 12, y: 6
                )
                .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
    }

    /// Der Weg dorthin, wo steht, was wirklich gebucht ist.
    private var ansehen: some View {
        GrossKnopf(titel: "Entnahmen ansehen", stil: .zweit) { zuletzt = true }.disabled(z.laeuft)
    }

    // MARK: - Die Karte

    private struct Gruppe { let titel: String; let artikel: [Getraenk] }

    /// Nach Kategorie in der Reihenfolge der Karte; ohne Kategorien ein Abschnitt "Getränkekarte".
    /// Die Kategorien der Karte (Enum getraenkekategorie) auf Deutsch.
    private static let kategorie = ["getraenk": "Getränke", "speise": "Essen & Snacks", "sonstiges": "Weiteres"]

    private static func abschnitte(_ karte: [Getraenk]) -> [Gruppe] {
        var gruppen: [Gruppe] = []
        for a in karte {
            let titel = Self.kategorie[a.kategorie ?? ""] ?? Platzplan.nichtLeer(a.kategorie) ?? "Weiteres"
            if let i = gruppen.firstIndex(where: { $0.titel == titel }) {
                gruppen[i] = Gruppe(titel: titel, artikel: gruppen[i].artikel + [a])
            } else {
                gruppen.append(Gruppe(titel: titel, artikel: [a]))
            }
        }
        if gruppen.count <= 1 { return karte.isEmpty ? [] : [Gruppe(titel: "Getränkekarte", artikel: karte)] }
        return gruppen
    }

    private func zeile(_ a: Getraenk) -> some View {
        let menge = z.korb[a.id] ?? 0
        let name = a.name ?? ""
        let layout = textgroesse >= .xxLarge ? AnyLayout(VStackLayout(alignment: .trailing, spacing: 10))
            : AnyLayout(HStackLayout(spacing: 16))
        return layout {
            HStack(spacing: 16) {
                Image(systemName: VereinLogik.artikelSymbol(a))
                    .font(.system(size: 20))
                    .foregroundStyle(Farbe.blueInk)
                    .frame(width: 50, height: 50)
                    .background(Farbe.blueSoft, in: Circle())
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text(name).font(.system(size: namensgroesse, weight: .semibold)).foregroundStyle(Farbe.ink)
                    Text(VereinLogik.artikelZeile(a)).font(.subheadline).foregroundStyle(Farbe.ink2)
                    if z.fehlgeschlagen.contains(a.id) {
                        Text("Nicht eingetragen").font(.footnote.weight(.semibold)).foregroundStyle(Farbe.redInk)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            // Wie im Entwurf: Minus, Zahl, Plus in einer umrandeten Kapsel; gewaehlt mit blauem Rand.
            HStack(spacing: 0) {
                mengenKnopf("minus", "\(name): eins weniger", aus: z.laeuft || menge == 0, farbe: menge > 0 ? Farbe.blueInk : Farbe.line2) {
                    z.aendern(a.id, -1)
                }
                Text("\(menge)")
                    .font(.body.bold())
                    .monospacedDigit()
                    .contentTransition(ruhig ? .identity : .numericText())
                    .animation(ruhig ? nil : .easeOut(duration: 0.14), value: menge)
                    .foregroundStyle(menge > 0 ? Farbe.blueInk : Farbe.muted)
                    .frame(minWidth: 20)
                    .accessibilityLabel(menge > 0 ? "\(menge) gewählt, noch nicht eingetragen" : "keins gewählt")
                mengenKnopf("plus", "\(name): eins mehr", aus: z.laeuft || menge >= Getraenke.maxMenge, farbe: Farbe.blueInk) {
                    getippt += 1
                    z.aendern(a.id, 1)
                }
            }
            .frame(minHeight: 40)
            .fixedSize()
            .overlay(Capsule().strokeBorder(menge > 0 ? Farbe.blue : Farbe.line2, lineWidth: menge > 0 ? 2 : 1))
        }
        .padding(.vertical, 12)
        .animation(ruhig ? nil : .easeOut(duration: 0.14), value: menge > 0)
    }

    private func mengenKnopf(_ symbol: String, _ label: String, aus: Bool, farbe: Color, aktion: @escaping () -> Void) -> some View {
        Button(action: aktion) {
            Image(systemName: symbol)
                .font(.system(size: 15, weight: .bold))
                .foregroundStyle(farbe)
                .frame(width: 38, height: 40)
        }
        // Das Plus gibt schon selbst einen Impuls (getippt).
        .buttonStyle(.eintauchend(auf: nil, klein: true, haptik: false, gesperrtBlass: false))
        .disabled(aus)
        .accessibilityLabel(label)
    }
}

// MARK: - Der laufende Monat

/// Der laufende Monat ist eine Zusammenfassung. Die Hauptaktion bleibt unten am Korb.
private struct Monatszeile: View {
    let buchungen: [EigenesGetraenk]
    let betrag: Int
    let jetzt: Date

    var body: some View {
        let summe = Geld.formatCents(betrag)
        let aktive = buchungen.filter { $0.storniertAm == nil }.count
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                Text("Dein Monat")
                    .font(.system(size: 13, weight: .bold))
                    .tracking(0.6)
                    .textCase(.uppercase)
                    .opacity(0.85)
                Text(VereinLogik.monatKicker(jetzt)).font(.system(size: 17, weight: .semibold))
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            Text(summe)
                .font(.title2.bold())
                .foregroundStyle(Farbe.blueInk)
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.7)
            Image(systemName: "chevron.right").font(.subheadline.bold()).foregroundStyle(Farbe.blueInk)
        }
        .foregroundStyle(Farbe.ink)
        .padding(.horizontal, 18)
        .padding(.vertical, 12)
        .background(Farbe.blueSoft, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        .contentShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Summe diesen Monat: \(summe), \(VereinLogik.entnahmenText(aktive))")
        .accessibilityAddTraits(.isButton)
    }
}

/// Die Monatsseite wie im Entwurf: gross der Monat, die Summe auf Hellblau, die Entnahmen je Tag.
private struct ZuletztSeite: View {
    @Environment(Sitzung.self) private var sitzung
    let z: GetraenkeZustand
    @State private var vorn = false
    /// Fuer alle Zeilen, in denen nichts laeuft.
    @State private var ruht = Vorgang()

    var body: some View {
        let jetzt = z.jetzt
        VStack(spacing: 0) {
            ZurueckKopf()
            VorgangSeite(vorgang: z.zeile, fuss: EmptyView?.none) {
                VStack(alignment: .leading, spacing: 0) {
                    Text(Zeit.monatLang(jetzt))
                        .font(.system(size: 34, weight: .heavy))
                        .tracking(-0.8)
                        .foregroundStyle(Farbe.ink)
                        .accessibilityAddTraits(.isHeader)
                    Text("läuft noch · wird mit der Monatsabrechnung eingezogen")
                        .font(.system(size: 16))
                        .foregroundStyle(Farbe.ink2)
                        .padding(.top, 6)
                    if let fehler = z.fehler {
                        FehlerZeile(text: fehler, erneut: Erneut(laeuft: z.aktualisiert) { z.ladeNeu(sitzung, vonHand: true) })
                            .padding(.top, 22)
                    } else if z.entnahmen == nil {
                        ProgressView().tint(Farbe.muted).frame(maxWidth: .infinity).padding(.vertical, 40)
                    }
                    if let summe = z.summe {
                        HStack(alignment: .lastTextBaseline) {
                            Text("Bisher").font(.body.weight(.semibold)).foregroundStyle(Farbe.blueInk)
                            Spacer()
                            Text(Geld.formatCents(summe))
                                .font(.system(size: 36, weight: .heavy))
                                .tracking(-0.8)
                                .monospacedDigit()
                                .foregroundStyle(Farbe.blueInk)
                        }
                        .padding(.horizontal, 18)
                        .padding(.vertical, 20)
                        .background(Farbe.blueSoft, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
                        .accessibilityElement(children: .combine)
                        .padding(.top, 22)
                    }
                    if let entnahmen = z.entnahmen {
                        Color.clear.frame(height: 26)
                        if entnahmen.isEmpty {
                            GrauFlaeche {
                                Text("Noch nichts entnommen.").foregroundStyle(Farbe.ink2).frame(maxWidth: .infinity, alignment: .leading)
                            }
                        }
                        ForEach(VereinLogik.nachTag(entnahmen, jetzt: jetzt), id: \.titel) { tag in
                            KleinKopf(titel: tag.titel).padding(.bottom, 2)
                            ZeilenStapel(daten: tag.buchungen, einzug: 0) { zeile($0) }
                                .padding(.bottom, 18)
                        }
                    }
                    Text(VereinLogik.stornoHinweis(z.karte)).font(.footnote).foregroundStyle(Farbe.ink2)
                }
                .padding(.horizontal, 20)
                .padding(.top, 6)
                .padding(.bottom, 28)
            }
            .tennisAktualisieren { await z.laden(sitzung, vonHand: true) }
        }
        .onAppear { z.ladeNeu(sitzung) }
        .task { await z.takte(sitzung) }
        // Beim Gehen steht die Seite noch da, aber niemand liest sie mehr.
        .beimSeitenwechsel { geht, _ in vorn = !geht }
        .onChange(of: vorn && z.frisch && !z.laeuft) { if $1 { z.gesehen() } }
        .navigationTitle(Zeit.monatLang(jetzt))
        .entwurfSeite()
        .navigationBarBackButtonHidden(true)
    }

    private func zeile(_ b: EigenesGetraenk) -> some View {
        let zurueck = b.storniertAm != nil
        let stornierbar = Getraenke.canVoidSelf(storniertAm: b.storniertAm, stornierbarBis: b.stornierbarBis, now: z.jetzt)
        let vorgang = b.id == z.zeileZu ? z.zeile : ruht
        return MitGrund(vorgang: vorgang, mitKarte: false) { HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(VereinLogik.entnahmeTitel(b))
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundStyle(zurueck ? Farbe.muted : Farbe.ink)
                    .strikethrough(zurueck)
                Text(VereinLogik.entnahmeUhrzeit(b)).font(.subheadline).foregroundStyle(Farbe.muted).strikethrough(zurueck)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            if stornierbar {
                VorgangKnopf(
                    titel: "Zurücknehmen", vorne: Farbe.blueInk, hinten: Farbe.blueSoft, getoent: true, klein: true,
                    wieNebenan: (.system(size: 15, weight: .semibold), 32), innen: EdgeInsets(top: 0, leading: 12, bottom: 0, trailing: 12),
                    vorgang: vorgang
                ) { z.nimmZurueck(b.id, sitzung) }
                .disabled(z.laeuft)
                .accessibilityLabel("\(b.getraenkName ?? "") zurücknehmen")
            }
            Text(Geld.formatCents(b.summeCent ?? 0))
                .font(.system(size: 18, weight: .bold))
                .monospacedDigit()
                .foregroundStyle(zurueck ? Farbe.muted : Farbe.ink)
                .strikethrough(zurueck)
        } }
        .padding(.vertical, 12)
        .background(z.markiert?.trifft(b.id) == true ? Farbe.blueSoft : .clear)
    }
}

// MARK: - Eintragen-Leiste

/// So hoch, wie der Inhalt sein will, hoechstens aber zwei Drittel der Seite.
private struct ZweiDrittel: Layout {
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        subviews[0].sizeThatFits(ProposedViewSize(width: proposal.width, height: proposal.height.map { $0 * 2 / 3 }))
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        subviews[0].place(at: bounds.origin, proposal: ProposedViewSize(bounds.size))
    }
}

/// Unten ueber dem Inhalt: was im Korb liegt und "Eintragen". Mit grosser Schrift zweizeilig.
private struct Korbleiste: View {
    let stueck: Int
    let sorten: Int
    let betrag: Int
    let vorgang: Vorgang
    let aktion: () -> Void

    var body: some View {
        VorgangKnopf(
            titel: titel, vorne: Farbe.onBrand, hinten: Farbe.blue, wieNebenan: (.headline, 60),
            innen: EdgeInsets(top: 8, leading: 20, bottom: 8, trailing: 8), inhalt: AnyView(inhalt), vorgang: vorgang, aktion: aktion
        )
        .accessibilityLabel("\(VereinLogik.korbZeile(stueck: stueck, sorten: sorten, betrag: betrag)), noch nicht eingetragen. \(vorgang.wiederholen ? titel : "Eintragen")")
        .transition(.move(edge: .bottom).combined(with: .opacity))
    }

    private var titel: String { vorgang.wiederholen ? "Erneut versuchen" : "Jetzt eintragen" }

    private var inhalt: some View {
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                Text(titel)
                Text(VereinLogik.korbMenge(stueck: stueck, sorten: sorten))
                    .font(.footnote.weight(.medium)).monospacedDigit()
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            Text(Geld.formatCents(betrag)).monospacedDigit().fixedSize()
            Image(systemName: "arrow.right")
                .foregroundStyle(Farbe.blue)
                .frame(width: 40, height: 40)
                .background(Farbe.onBrand, in: Circle())
                .accessibilityHidden(true)
        }
    }
}
