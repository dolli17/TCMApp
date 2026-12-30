/**
 * Getraenke (apps/mobile/app/(tabs)/verein/(reiter)/getraenke.tsx), ein Reiter von "Verein"
 *
 * Oben der laufende Monat, darunter die Karte als Liste mit Zaehler: man
 * sammelt, was man genommen hat, und traegt es ueber die Leiste unten auf
 * einmal ein. Gebucht wird dabei je Artikel (entnahme_buchen), es gibt
 * keinen Sammelauftrag. Schlaegt einer fehl, sagt die Meldung welcher, und
 * er bleibt zum erneuten Versuch gewaehlt. Waehrend des Sendens ist die
 * Karte gesperrt.
 *
 * "Zuletzt" zeigt die eigenen Entnahmen des Monats; zuruecknehmen geht nur
 * bis stornierbar_bis (vom Server je Entnahme). Ein Takt alle 30 Sekunden
 * blendet den Knopf rechtzeitig aus - sonst tippt jemand nach zwanzig
 * Minuten auf etwas, das die Datenbank abweist.
 */

import SwiftUI

private struct GetraenkeInhalt: Sendable {
    let karte: [Getraenk]
    /// nil bis zur erneuten Abfrage einer unbestätigten Entnahme.
    var buchungen: [EigenesGetraenk]?
}

/// Was unter "Zuletzt" kurz hervorgehoben ist (U16).
private enum Hervorhebung: Equatable {
    /// alles, was es vor dem Eintragen nicht gab
    case neu(vorher: Set<String>)
    /// die eine zurueckgenommene Zeile
    case eine(String)

    func trifft(_ id: String) -> Bool {
        switch self {
        case let .neu(vorher): !vorher.contains(id)
        case let .eine(eine): eine == id
        }
    }
}

struct GetraenkeAnsicht: View {
    @Environment(Sitzung.self) private var sitzung
    @Environment(VereinZustand.self) private var zustand
    @Environment(\.dynamicTypeSize) private var textgroesse
    @ScaledMetric(relativeTo: .body) private var namensgroesse: CGFloat = 18
    @State private var inhalt: GetraenkeInhalt?
    @State private var fehler: String?
    @State private var laedt = true
    @State private var aktualisiert = false
    @State private var anfrage = 0
    @State private var laeuft = false
    @State private var meldung: ToastMeldung?
    /// Nach dem Eintragen: acht Sekunden "Rückgängig" fuer genau diese Buchungen.
    @State private var rueckgaengig: Rueckgaengig?
    @State private var markiert: Hervorhebung?
    @State private var jetzt = Date()
    @State private var getippt = 0
    @State private var fehlgeschlagen: Set<String> = []
    @Environment(\.accessibilityReduceMotion) private var ruhig

    private var daten: Vereinsdaten { Vereinsdaten(sitzung.rpc) }

    var body: some View {
        let summe = zustand.korbSumme
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                VereinKopf().padding(.bottom, 22)
                if sitzung.ich?.mitglied == false {
                    // Getraenke ueber die App nur fuer Mitglieder (wie Android und Web).
                    NurFuerMitglieder(text: NurMitglieder.getraenke)
                } else {
                if let fehler {
                    FehlerZeile(text: fehler, erneut: Erneut(laeuft: aktualisiert) { Task { await laden(.nachladen) } })
                        .padding(.bottom, 16)
                }
                if laedt && inhalt == nil {
                    ProgressView().tint(Farbe.muted).frame(maxWidth: .infinity).padding(.vertical, 24)
                } else if let inhalt {
                    if let buchungen = inhalt.buchungen {
                        NavigationLink {
                            ZuletztSeite(
                                buchungen: buchungen, stornoHinweis: VereinLogik.stornoHinweis(inhalt.karte), jetzt: jetzt,
                                laeuft: laeuft, markiert: markiert
                            ) { id in sitzung.imKonto { await zuruecknehmen(id) } }
                        } label: {
                            Monatszeile(buchungen: buchungen, jetzt: jetzt)
                        }
                        .disabled(laeuft)
                        .buttonStyle(.plain)
                        .padding(.bottom, 20)
                    }
                    let gruppen = Self.abschnitte(inhalt.karte)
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
        .tennisAktualisieren { await laden(.nachladen) }
        .safeAreaInset(edge: .bottom) {
            VStack(spacing: 8) {
                if let meldung { Toast(meldung: meldung) { self.meldung = nil } }
                if let r = rueckgaengig {
                    RueckgaengigLeiste(text: r.text, laeuft: laeuft) { sitzung.imKonto { await zuruecknehmen(r) } }
                        .id(r.id)
                }
                if summe.stueck > 0 {
                    Korbleiste(stueck: summe.stueck, sorten: summe.sorten, betrag: summe.betrag, laeuft: laeuft) { sitzung.imKonto { await eintragen() } }
                }
            }
            .padding(.horizontal, Tokens.Abstand.m)
            .padding(.bottom, 8)
            .animation(ruhig ? nil : .easeOut(duration: 0.22), value: meldung)
            .animation(ruhig ? nil : .easeOut(duration: 0.22), value: rueckgaengig)
            .animation(ruhig ? nil : .easeOut(duration: 0.22), value: summe.stueck > 0)
        }
        .sensoryFeedback(.impact(weight: .light), trigger: getippt)
        .sensoryFeedback(.success, trigger: rueckgaengig) { _, neu in neu != nil }
        .sensoryFeedback(trigger: meldung) { _, neu in
            guard let neu else { return nil }
            return neu.ok ? .success : .error
        }
        .task { await laden(.erstes) }
        // Zurueck auf den Reiter oder Tab: still nachladen, ohne Ladekreis.
        .onAppear { if inhalt != nil { Task { await laden(.still) } } }
        // Taktgeber fuer das Stornofenster
        .task {
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(30))
                jetzt = Date()
            }
        }
        .task(id: markiert) {
            guard markiert != nil else { return }
            try? await Task.sleep(for: .seconds(5))
            if !Task.isCancelled { markiert = nil }
        }
        // Erfolg verschwindet nach ein paar Sekunden, ein Fehler bleibt, bis man ihn schliesst.
        .task(id: rueckgaengig) {
            guard rueckgaengig != nil else { return }
            try? await Task.sleep(for: .seconds(8))
            if !Task.isCancelled { rueckgaengig = nil }
        }
        .task(id: meldung) {
            guard let m = meldung, m.ok else { return }
            try? await Task.sleep(for: .seconds(8))
            if !Task.isCancelled { meldung = nil }
        }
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
        let menge = zustand.korb[a.id] ?? 0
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
                    if fehlgeschlagen.contains(a.id) {
                        Text("Nicht eingetragen").font(.footnote.weight(.semibold)).foregroundStyle(Farbe.redInk)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            // Wie im Entwurf: Minus, Zahl, Plus in einer umrandeten Kapsel; gewaehlt mit blauem Rand.
            HStack(spacing: 0) {
                mengenKnopf("minus", "\(name): eins weniger", aus: laeuft || menge == 0, farbe: menge > 0 ? Farbe.blueInk : Farbe.line2) {
                    aendern(a.id, -1)
                }
                Text("\(menge)")
                    .font(.body.bold())
                    .monospacedDigit()
                    .contentTransition(ruhig ? .identity : .numericText())
                    .animation(ruhig ? nil : .easeOut(duration: 0.14), value: menge)
                    .foregroundStyle(menge > 0 ? Farbe.blueInk : Farbe.muted)
                    .frame(minWidth: 20)
                    .accessibilityLabel(menge > 0 ? "\(menge) gewählt, noch nicht eingetragen" : "keins gewählt")
                mengenKnopf("plus", "\(name): eins mehr", aus: laeuft || menge >= Getraenke.maxMenge, farbe: Farbe.blueInk) {
                    aendern(a.id, 1)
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

    // MARK: - Handlungen

    private func aendern(_ id: String, _ um: Int) {
        // Waehrend des Sendens gesperrt: das Ergebnis setzt den Korb neu.
        guard !laeuft else { return }
        meldung = nil
        if um > 0 { getippt += 1 }
        fehlgeschlagen.remove(id)
        zustand.korb = Getraenke.changeBasket(zustand.korb, itemId: id, delta: um)
    }

    private func eintragen() async {
        let vorher = Set((inhalt?.buchungen ?? []).map(\.id))
        let gewaehlt = Getraenke.basketSummary(zustand.karte, zustand.korb).lines
        guard !laeuft, !gewaehlt.isEmpty else { return }
        laeuft = true
        var ergebnisse: [EintragErgebnis] = []
        var neue: [String] = []
        var unklar = ""
        // Nacheinander, nicht parallel: die Meldung folgt der Reihenfolge der
        // Karte, und die Datenbank sieht keine gleichzeitigen Buchungen.
        for a in gewaehlt {
            let menge = zustand.korb[a.id] ?? 0
            let name = a.name ?? "Getränk"
            if !unklar.isEmpty {
                ergebnisse.append(EintragErgebnis(id: a.id, name: name, quantity: menge, ok: false, message: "Nicht gesendet"))
                continue
            }
            guard let (r, id) = await daten.bucheGetraenk(a.id, menge: menge) else {
                unklar = "Eintrag für \(menge)× \(name) nicht bestätigt. Prüfe deine Entnahmen im laufenden Monat."
                continue
            }
            if let id { neue.append(id) }
            ergebnisse.append(EintragErgebnis(id: a.id, name: name, quantity: menge, ok: r.ok, message: r.ok ? nil : r.meldung))
        }
        // Abgemeldet: Die Seite blendet nur noch aus und meldet nichts mehr.
        guard !Task.isCancelled else { return }
        laeuft = false
        let bericht = Getraenke.drinkBatchReport(ergebnisse)
        if !neue.isEmpty || !unklar.isEmpty { markiert = .neu(vorher: vorher) }
        // Nur abgelehnte und noch nicht gesendete Positionen bleiben im Korb.
        zustand.korb = Getraenke.basketAfterBatch(ergebnisse)
        fehlgeschlagen = Set(zustand.korb.keys)
        if !unklar.isEmpty { inhalt?.buchungen = nil }
        // „Rückgängig“ gilt nur für die bestätigten IDs dieser Bestellung.
        if unklar.isEmpty, bericht.ok, neue.count == ergebnisse.count, !neue.isEmpty {
            meldung = nil
            rueckgaengig = Rueckgaengig(text: bericht.text, ids: neue)
        } else {
            rueckgaengig = nil
            let text = ergebnisse.isEmpty ? unklar : "\(unklar) \(bericht.text)".trimmingCharacters(in: .whitespaces)
            meldung = ToastMeldung(ok: unklar.isEmpty && bericht.ok, text: text)
        }
        // Nach dem Nachladen kann bereits eine neue Rückmeldung sichtbar sein.
        await laden(.still)
    }

    /// "Rückgängig": nimmt die eben eingetragenen Buchungen zurueck, eine nach der anderen.
    private func zuruecknehmen(_ r: Rueckgaengig) async {
        laeuft = true
        var fehler: String?
        for id in r.ids {
            let e = await daten.storniereGetraenk(id)
            if !e.ok { fehler = e.meldung; break }
        }
        guard !Task.isCancelled else { return }
        laeuft = false
        rueckgaengig = nil
        meldung = ToastMeldung(ok: fehler == nil, text: fehler ?? "Zurückgenommen.")
        await laden(.still)
    }

    private func zuruecknehmen(_ id: String) async {
        laeuft = true
        let r = await daten.storniereGetraenk(id)
        guard !Task.isCancelled else { return }
        laeuft = false
        meldung = ToastMeldung(ok: r.ok, text: r.meldung)
        if r.ok {
            markiert = .eine(id)
            await laden(.still)
        }
    }

    // MARK: - Laden

    private enum Art { case erstes, nachladen, still }

    private func laden(_ art: Art) async {
        anfrage += 1
        let nummer = anfrage
        if art == .nachladen { aktualisiert = true }
        let d = daten
        // Ohne `async let` (Daten/Gleichzeitig.swift, TCM-107).
        let (karte, buchungen) = await gleichzeitig(
            { await Result.von { try await d.getraenkekarte() } },
            { await Result.von { try await d.eigeneGetraenke() } }
        )
        do {
            let neu = GetraenkeInhalt(karte: try karte.get(), buchungen: try buchungen.get())
            guard nummer == anfrage else { return }
            inhalt = neu
            zustand.karte = neu.karte
            fehler = nil
        } catch {
            guard nummer == anfrage else { return }
            fehler = Meldung.aus(error).text
        }
        #if DEBUG
        // Fuer Bildschirmfotos per simctl (README): `-TCMVereinKorb` legt zwei Artikel in den Korb.
        if art == .erstes, zustand.korb.isEmpty, ProcessInfo.processInfo.arguments.contains("-TCMVereinKorb") {
            zustand.korb = Dictionary(uniqueKeysWithValues: zustand.karte.prefix(2).enumerated().map { ($1.id, 2 - $0) })
        }
        #endif
        jetzt = Date()
        laedt = false
        aktualisiert = false
    }
}

// MARK: - Der laufende Monat

/// Der laufende Monat ist eine Zusammenfassung. Die Hauptaktion bleibt unten am Korb.
private struct Monatszeile: View {
    let buchungen: [EigenesGetraenk]
    let jetzt: Date

    var body: some View {
        let summe = Geld.formatCents(Startseite.sumOpenDrinks(buchungen))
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
    let buchungen: [EigenesGetraenk]
    let stornoHinweis: String
    let jetzt: Date
    let laeuft: Bool
    let markiert: Hervorhebung?
    let zuruecknehmen: (String) -> Void

    var body: some View {
        let tage = VereinLogik.nachTag(buchungen, jetzt: jetzt)
        VStack(spacing: 0) {
            ZurueckKopf()
            ScrollView {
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
                    HStack(alignment: .lastTextBaseline) {
                        Text("Bisher").font(.body.weight(.semibold)).foregroundStyle(Farbe.blueInk)
                        Spacer()
                        Text(Geld.formatCents(Startseite.sumOpenDrinks(buchungen)))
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
                    .padding(.bottom, 26)
                    if buchungen.isEmpty {
                        GrauFlaeche {
                            Text("Noch nichts entnommen.").foregroundStyle(Farbe.ink2).frame(maxWidth: .infinity, alignment: .leading)
                        }
                    }
                    ForEach(tage, id: \.titel) { tag in
                        KleinKopf(titel: tag.titel).padding(.bottom, 2)
                        ZeilenStapel(daten: tag.buchungen, einzug: 0) { zeile($0) }
                            .padding(.bottom, 18)
                    }
                    Text(stornoHinweis).font(.footnote).foregroundStyle(Farbe.ink2)
                }
                .padding(.horizontal, 20)
                .padding(.top, 6)
                .padding(.bottom, 28)
            }
        }
        .navigationTitle(Zeit.monatLang(jetzt))
        .entwurfSeite()
        .navigationBarBackButtonHidden(true)
    }

    private func zeile(_ b: EigenesGetraenk) -> some View {
        let zurueck = b.storniertAm != nil
        let stornierbar = Getraenke.canVoidSelf(storniertAm: b.storniertAm, stornierbarBis: b.stornierbarBis, now: jetzt)
        return HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(VereinLogik.entnahmeTitel(b))
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundStyle(zurueck ? Farbe.muted : Farbe.ink)
                    .strikethrough(zurueck)
                Text(VereinLogik.entnahmeUhrzeit(b)).font(.subheadline).foregroundStyle(Farbe.muted).strikethrough(zurueck)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            if stornierbar {
                Button { zuruecknehmen(b.id) } label: {
                    Text("Zurücknehmen")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(Farbe.blueInk)
                        .opacity(laeuft ? 0.5 : 1)
                        .padding(.horizontal, 12)
                        .frame(minHeight: 32)
                        .background(Farbe.blueSoft, in: Capsule())
                }
                .buttonStyle(.eintauchend(auf: Farbe.blueSoft, klein: true, gesperrtBlass: false))
                .disabled(laeuft)
                .accessibilityLabel("\(b.getraenkName ?? "") zurücknehmen")
            }
            Text(Geld.formatCents(b.summeCent ?? 0))
                .font(.system(size: 18, weight: .bold))
                .monospacedDigit()
                .foregroundStyle(zurueck ? Farbe.muted : Farbe.ink)
                .strikethrough(zurueck)
        }
        .padding(.vertical, 12)
        .background(markiert?.trifft(b.id) == true ? Farbe.blueSoft : .clear)
    }
}

// MARK: - Eintragen-Leiste

/// Unten ueber dem Inhalt: was im Korb liegt und "Eintragen". Mit grosser Schrift zweizeilig.
private struct Korbleiste: View {
    let stueck: Int
    let sorten: Int
    let betrag: Int
    let laeuft: Bool
    let aktion: () -> Void

    var body: some View {
        Button(action: aktion) {
            HStack(spacing: 10) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(laeuft ? "Wird eingetragen …" : "Jetzt eintragen").font(.headline)
                    Text(VereinLogik.korbMenge(stueck: stueck, sorten: sorten))
                        .font(.footnote.weight(.medium)).monospacedDigit()
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                Text(Geld.formatCents(betrag)).font(.headline).monospacedDigit().fixedSize()
                if laeuft {
                    ProgressView().tint(Farbe.onBrand).frame(width: 40, height: 40)
                } else {
                    Image(systemName: "arrow.right")
                        .font(.headline)
                        .foregroundStyle(Farbe.blue)
                        .frame(width: 40, height: 40)
                        .background(Farbe.onBrand, in: Circle())
                        .accessibilityHidden(true)
                }
            }
            .foregroundStyle(Farbe.onBrand)
            .padding(.leading, 20)
            .padding(.trailing, 8)
            .padding(.vertical, 8)
            .frame(minHeight: 60)
            .background(Farbe.blue, in: Capsule())
            .shadow(color: Farbe.blue.opacity(0.3), radius: 12, y: 6)
        }
        .buttonStyle(.eintauchend(auf: Farbe.blue))
        .disabled(laeuft)
        .accessibilityLabel("\(VereinLogik.korbZeile(stueck: stueck, sorten: sorten, betrag: betrag)), noch nicht eingetragen. Eintragen")
        .transition(.move(edge: .bottom).combined(with: .opacity))
    }
}

/// Was "Rückgängig" zuruecknimmt.
private struct Rueckgaengig: Equatable {
    let id = UUID()
    let text: String
    let ids: [String]
}
