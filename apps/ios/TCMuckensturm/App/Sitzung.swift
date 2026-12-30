/**
 * Sitzung und Weiche der App
 *
 * Haelt den Supabase-Client, hoert auf An- und Abmeldung und legt danach
 * fest, welcher Bildschirm zu sehen ist (StartLogik). An- und Abmelden laufen
 * nur hier durch - so gibt es fuer beides genau eine Stelle.
 *
 * Dazu ich(): die Sitzung laedt die Antwort und haelt sie fuer die
 * Bildschirme. Ein Konto ist genau eine Person; jeder Aufruf gilt ihr.
 *
 * Dazu der Link aus der E-Mail (Einladung, Passwort vergessen): Solange einer
 * offen ist, liegt "Passwort festlegen" ueber der Weiche (PasswortAblauf).
 * Der Link meldet schon an; ohne neues Passwort fuehrt er trotzdem nicht in
 * die App (LinkSperre, TCM-115).
 *
 * Beim Start steht zuerst der letzte Stand des Kontos da (Daten/LetzterStand.swift). Die frische Antwort von ich()
 * entscheidet danach genauso wie ohne ihn.
 */

import Foundation
import SwiftUI
import Observation
import os
import Supabase

@MainActor
@Observable
final class Sitzung {
    let umgebung: Umgebung
    let client: SupabaseClient
    /**
     * Steht, solange die Sitzung aus einem Passwort-Link stammt und das neue
     * Passwort fehlt. Liegt neben der Sitzung im Schluesselbund: sonst genuegte
     * es, die App zu beenden oder neu zu installieren, um hineinzukommen.
     */
    @ObservationIgnored private let sperre: LinkSperre
    /// Die letzte Antwort von ich(), beim Start zuerst die gemerkte ohne Rollen; nil vor dem ersten Laden.
    private(set) var ich: Ich?
    private(set) var ziel: StartZiel = .laden
    /// Der offene Link aus der E-Mail; nil, solange keiner offen ist.
    private(set) var passwort: PasswortZustand?
    /// Die Kennung zu `.bereit`: Nur bei diesem Konto darf das neue Passwort landen.
    @ObservationIgnored private var genannt: UUID?
    /// Beim Abmelden: die Seite blendet nach Weiss aus, bevor die Anmeldung einglitt.
    private(set) var abmeldenBlende = false
    /// Deckt auch die Zeit zwischen dem Anmelden und der Antwort von ich() ab.
    private(set) var anmeldungLaeuft = false

    @ObservationIgnored private var beobachter: Task<Void, Never>?
    /// Zaehlt Entscheidungen mit; eine aeltere, die spaeter fertig wird, verfaellt.
    @ObservationIgnored private var runde = 0
    /// Der Link, ueber den noch die Rueckfrage entscheidet.
    @ObservationIgnored private var offenerLink: LinkInhalt?
    /// Wie `runde`, fuer Links: oeffnet jemand einen neuen, verfaellt das Ergebnis des alten.
    /// "Passwort festlegen" beginnt damit bei jedem neuen Link von vorn.
    private(set) var linkRunde = 0

    /// Das laufende verifyOTP/setSession; ein neuer Link bricht es ab.
    @ObservationIgnored private var einloesung: Task<User, any Error>?
    /// Die Anmeldung, die laeuft oder wartet; ein Link, der eingeloest wird, bricht auch sie ab.
    @ObservationIgnored private var anmeldung: Task<Absage?, Never>?
    /// Der letzte Schritt der Reihe und wie viele noch laufen (siehe `nacheinander`).
    /// Die Anmeldung zaehlt nicht mit: Auf sie wartet niemand, der einen Link schliesst.
    @ObservationIgnored private var letzterSchritt: Task<Void, Never>?
    @ObservationIgnored private var schritte = 0
    /// Das neue Passwort ist unterwegs: scheitert es, sagt "Passwort festlegen" es selbst.
    @ObservationIgnored private var speichert = false

    /// Zaehlt die Abmeldungen; Onboarding und Tabs beginnen damit bei jedem Konto von vorn.
    private(set) var kontoRunde = 0
    /// Was gerade in `imKonto` laeuft.
    @ObservationIgnored private var vorgaenge: [UUID: Task<Void, Never>] = [:]

    /// Wo der letzte Stand liegt; nil: Diese Sitzung merkt sich nichts.
    @ObservationIgnored private let standAblage: StandAblage?
    /// Womit eine neue Startseite beginnt, bis die frische Antwort da ist.
    @ObservationIgnored private(set) var letzterStand: LetzterStand?
    /// Zaehlt mit, wie oft der letzte Stand geloescht wurde: Was davor geladen wurde, legt ihn nicht wieder an.
    @ObservationIgnored private var vergessen = 0
    /// Die Tabs stehen schon da, ohne dass ich() geantwortet hat: Die erste Antwort entscheidet noch ueber den Bildschirm.
    @ObservationIgnored private(set) var vorlaeufig = false
    /// Die Frage an ich(), mit deren Antwort die Weiche entscheidet; nil, sobald sie entschieden hat.
    @ObservationIgnored private var startFrage: Task<Ich?, Never>?
    /// Was die Startseite beim ersten Laden braucht: schon gefragt, waehrend das erste Bild noch entsteht.
    @ObservationIgnored private var startHome: Task<HomeInhalt, Never>?
    /// Zaehlt die Fragen an ich(), und welche zuletzt galt: Eine aeltere Antwort ueberholt keine neuere.
    @ObservationIgnored private var ichFragen = 0
    @ObservationIgnored private var ichGilt = 0
    /// Wann die Fragen vom Start hinausgingen und ich() zuletzt antwortete: Wer erst spaeter auf die Startseite kommt, fragt neu.
    @ObservationIgnored private var startUm = ContinuousClock.now
    @ObservationIgnored private var ichUm = ContinuousClock.now

    /// Laenger wartet niemand vor einem Ladekreis (wie FRIST_MS in passwort-setzen.tsx).
    static let frist = Duration.seconds(15)
    @ObservationIgnored private let frist: Duration
    /// Und so lange vor dem Logo, wenn das Netz haengt: Die Tabs laden dann selbst weiter.
    static let startFrist = Duration.seconds(5)
    @ObservationIgnored private let startFrist: Duration
    /// Abmelden beim Server: kuerzer, weil ein neuer Link darauf wartet. Lokal ist man da schon abgemeldet.
    static let abmeldeFrist = Duration.seconds(5)

    /// - Parameter client: nur fuer Tests - ein Client, der nicht ins Netz geht (TCMuckensturmTests/Hilfen).
    /// - Parameter ablage: wo dieser Client seine Sitzung ablegt; daneben steht die Sperre des Passwort-Links.
    /// - Parameter standAblage: fuer den letzten Stand; ohne merkt sich die Sitzung nichts (Tests).
    /// - Parameter frist, startFrist: nur fuer Tests.
    init(
        umgebung: Umgebung, client: SupabaseClient? = nil, ablage: (any AuthLocalStorage)? = nil, standAblage: StandAblage? = nil,
        frist: Duration = Sitzung.frist, startFrist: Duration = Sitzung.startFrist
    ) {
        self.umgebung = umgebung
        self.standAblage = standAblage
        self.frist = frist
        self.startFrist = startFrist
        self.sperre = LinkSperre(ablage: ablage ?? SupabaseVerbindung.ablage(fuer: umgebung))
        self.client = client ?? SupabaseVerbindung.client(fuer: umgebung)
    }

    /// Aufrufe der Sitzung, immer fuer die angemeldete Person.
    var rpc: Rpc { Rpc(client: client) }

    /// Startet die Beobachtung. Das erste Ereignis meldet die gespeicherte Sitzung.
    func starten() {
        guard beobachter == nil else { return }
        letztenStandZeigen()
        Task { [weak self, startFrist] in
            try? await Task.sleep(for: startFrist)
            self?.nichtLaengerWarten()
        }
        let auth = client.auth
        beobachter = Task { [weak self] in
            for await (ereignis, sitzung) in auth.authStateChanges {
                guard let self else { return }
                switch ereignis {
                case .initialSession, .signedIn:
                    // Die Fragen vom Start und der Stand gelten nur der gespeicherten Sitzung.
                    if ereignis == .signedIn {
                        self.startFragenAbbrechen()
                        if let stand = self.letzterStand, stand.nutzer != sitzung?.user.id { self.abgemeldet() }
                    }
                    await self.entscheiden(angemeldet: sitzung != nil)
                case .signedOut:
                    self.abgemeldet()
                default:
                    // Token erneuert, Nutzer geaendert usw.: kein Wechsel des Bildschirms.
                    break
                }
            }
        }
    }

    /// Es ist kein Konto mehr angemeldet: beenden, was noch laeuft, und zur Anmeldung.
    private func abgemeldet() {
        // Keine Termine mehr auf dem Home-Bildschirm des Geraets.
        WidgetBruecke.vergessen(umgebung: umgebung)
        standVergessen()
        beendeVorgaenge()
        startFragenAbbrechen()
        vorlaeufig = false
        ich = nil
        // Was noch unterwegs ist, gilt auch dann nicht mehr, wenn dasselbe Konto wiederkommt.
        ichGilt = ichFragen
        runde += 1
        // Ruhig: die weisse Blende geht weg, die Anmeldung gleitet ein.
        withAnimation(.smooth(duration: 0.55)) {
            anmeldungLaeuft = false
            abmeldenBlende = false
            kontoRunde += 1
            ziel = StartLogik.nachAbmelden(aktuell: ziel)
            // Ohne Sitzung kein neues Passwort. Gibt es schon eine neue, war das die Abmeldung davor.
            if client.auth.currentSession == nil, !speichert { festlegenSchliessen() }
        }
    }

    /// Steht hier noch die Seite des alten Kontos, kam kein signedOut: Das Widget loescht eine Sitzung, die es nicht mehr
    /// erneuern kann. In den anderen Faellen entscheidet die Weiche noch, und ein Formular kaeme zu frueh.
    private func alteSeiteBeenden() {
        if ziel == .onboarding || ziel == .tabs { abgemeldet() }
    }

    private func startFragenAbbrechen() {
        startFrage?.cancel()
        startHome?.cancel()
        (startFrage, startHome) = (nil, nil)
    }

    private func entscheiden(angemeldet: Bool) async {
        runde += 1
        let meine = runde
        guard angemeldet else {
            anmeldungLaeuft = false
            startFragenAbbrechen()
            vorlaeufig = false
            ich = nil
            // Ist der Schluesselbund nur gerade nicht lesbar (vor dem ersten Entsperren), bleibt der Stand liegen.
            if (try? sperre.steht()) != nil { standVergessen() }
            ziel = .anmelden
            return
        }
        // Neustart, bevor das Passwort stand: wieder danach fragen (TCM-115).
        if sperre.offen && passwort == nil { festlegen(fuer: client.auth.currentUser) }
        let frage = startFrage ?? Task { await uebernimm(frageIch()) }
        startFrage = frage
        let ich = await frage.value
        guard meine == runde, !frage.isCancelled else { return }
        startFrage = nil
        anmeldungLaeuft = false
        // Die Tabs stehen schon; was fehlt, sagt die Startseite. Die naechste Antwort entscheidet (`ladeIch`).
        if ich == nil, vorlaeufig { return }
        await weiche(ich)?.value
    }

    /// Waehlt den Bildschirm. Gibt das Abmelden zurueck, wenn es keinen Zugang gibt.
    @discardableResult
    private func weiche(_ ich: Ich?) -> Task<Void, Never>? {
        // Fiel sie aus, entscheidet die naechste Antwort (`ladeIch`).
        vorlaeufig = ich == nil
        let neu = StartLogik.ziel(angemeldet: true, ich: ich)
        ziel = neu
        guard case .keinZugang = neu else { return nil }
        // Sonst laege "Passwort festlegen" ueber dem Hinweis.
        festlegenSchliessen()
        // Wie kein-zugang.tsx: abmelden, damit der naechste Start bei der Anmeldung beginnt.
        let konto = client.auth.currentSession?.user.id
        return nacheinander { [self] in
            // Meldete inzwischen ein Link ein anderes Konto an, gilt "Kein Zugang" nicht ihm.
            guard client.auth.currentSession?.user.id == konto else { return }
            await abmeldenJetzt(uebergang: false)
        }
    }

    // MARK: - Der letzte Stand

    /// Nur, wenn die gespeicherte Anmeldung zu ihm gehoert und kein Passwort-Link offen ist (TCM-115).
    private func letztenStandZeigen() {
        guard ziel == .laden, let standAblage, !sperre.offen, let stand = standAblage.lesen() else { return }
        // Der Schluesselbund war eben lesbar: Hier fehlt die Anmeldung wirklich, oder es ist eine andere.
        guard client.auth.currentSession?.user.id == stand.nutzer else { return standVergessen() }
        letzterStand = stand
        ich = stand.ich
        vorlaeufig = true
        ziel = .tabs
        // Neben dem Hauptthread: Der baut gleich das erste Bild und kaeme erst danach dazu.
        startUm = .now
        let antwort = frageIch()
        startFrage = Task { await uebernimm(antwort) }
        guard stand.mitglied else { return }
        startHome = Task.detached(priority: .userInitiated) { [rpc] in await HomeBildschirm.teile(Startdaten(rpc)) }
    }

    /// Fuer das erste Laden der Startseite, nur einmal.
    func homeVomStart() -> Task<HomeInhalt, Never>? {
        defer { startHome = nil }
        return startUm.duration(to: .now) < frist ? startHome : nil
    }

    /// Haengt das Netz, geht es angemeldet auch ohne Antwort in die Tabs, wie wenn ich() ausfaellt. Kommt sie noch, entscheidet sie.
    private func nichtLaengerWarten() {
        guard ziel == .laden, !sperre.offen, client.auth.currentSession != nil else { return }
        vorlaeufig = true
        ziel = .tabs
    }

    private func standVergessen() {
        vergessen += 1
        letzterStand = nil
        standAblage?.loeschen()
    }

    /// Fuer wen eine Seite gerade laedt.
    struct Beleg {
        fileprivate let nutzer: UUID?
        fileprivate let vergessen: Int
    }

    /// Vor dem Laden holen.
    func beleg() -> Beleg { Beleg(nutzer: client.auth.currentSession?.user.id, vergessen: vergessen) }

    /// Merkt sich, was fuer `beleg` geladen ist - ausser inzwischen wurde abgemeldet, gesperrt oder das Konto gewechselt.
    /// Wie das Loeschen auf dem Hauptthread: Ein laufendes Schreiben kann nichts Geloeschtes wieder anlegen.
    func standMerken(_ neu: HomeInhalt, _ beleg: Beleg) {
        guard let standAblage, beleg.vergessen == vergessen else { return }
        let angemeldet = client.auth.currentSession?.user.id
        // Was die Datenbank jetzt verweigert, zeigt auch der naechste Start nicht mehr. Ebenso, wenn die Anmeldung fehlt: Das
        // Widget loescht eine Sitzung, die es nicht mehr erneuern kann, und es kommt kein signedOut.
        if neu.verweigert, angemeldet == beleg.nutzer || angemeldet == nil, (try? sperre.steht()) != nil { return standVergessen() }
        guard let nutzer = beleg.nutzer, angemeldet == nutzer, !sperre.offen else { return }
        guard neu.vollstaendig, let ich = neu.ich,
              let stand = LetzterStand(
                  nutzer: nutzer, ich: ich, termine: neu.termine.wert ?? [], offen: neu.offen.wert ?? [], events: neu.events.wert ?? [],
                  geladen: neu.geladen
              )
        else { return }
        letzterStand = stand
        standAblage.schreiben(stand)
    }

    /// Fuer das erste Laden der Startseite: die Antwort, mit der die Weiche entscheidet, statt ein zweites Mal zu fragen.
    func ichVomStart() async -> Ich? {
        if let startFrage { return await startFrage.value }
        if let ich, !vorlaeufig, ichUm.duration(to: .now) < frist { return ich }
        return await ladeIch()
    }

    private func festlegen(fuer nutzer: User?) {
        genannt = nutzer?.id
        passwort = .bereit(konto: nutzer?.email)
    }

    /// Nimmt "Passwort festlegen" weg. Rueckfrage, Ladekreis und Fehler gehoeren einem Link und bleiben.
    private func festlegenSchliessen() {
        if case .bereit = passwort { passwort = nil }
    }

    /// ich(); nil, wenn das Lesen ausfaellt (siehe StartLogik). Merkt sich die Antwort.
    @discardableResult
    func ladeIch() async -> Ich? {
        let ich = await uebernimm(frageIch())
        // Die Antwort vom Start fiel aus oder haengt noch: Diese hier entscheidet.
        if vorlaeufig, let ich {
            startFrage?.cancel()
            startFrage = nil
            weiche(ich)
        }
        return ich
    }

    private func frageIch() -> Task<(Int, UUID, Ich), any Error> {
        ichFragen += 1
        return Task.detached(priority: .userInitiated) { [client, rpc, frist, nummer = ichFragen] in
            try await laengstens(frist) {
                guard let nutzer = client.auth.currentSession?.user.id else { throw AuthError.sessionMissing }
                return (nummer, nutzer, try await Startdaten(rpc).ich())
            }
        }
    }

    private func uebernimm(_ antwort: Task<(Int, UUID, Ich), any Error>) async -> Ich? {
        do {
            let (nummer, nutzer, ich) = try await withTaskCancellationHandler { try await antwort.value } onCancel: { antwort.cancel() }
            // Inzwischen abgemeldet oder ein anderes Konto: diese Antwort gilt nicht mehr.
            guard !Task.isCancelled, client.auth.currentSession?.user.id == nutzer else { return nil }
            guard nummer > ichGilt else { return self.ich }
            (ichGilt, ichUm) = (nummer, .now)
            // Wer beim naechsten Start nicht ohne Weiteres in die Tabs kaeme (gesperrt, Onboarding offen), dessen Stand geht weg.
            if !LetzterStand.merkbar(ich) { standVergessen() }
            self.ich = ich
            return ich
        } catch {
            return nil
        }
    }

    /**
     * Startet `arbeit` fuer das angemeldete Konto (`ImKonto` in der Android-App). Sie laeuft auch ohne ihre Seite weiter und
     * bricht erst ab, wenn sich das Konto abmeldet: Jeder Aufruf nimmt den Zugang, der gerade gilt, und traefe sonst das
     * naechste Konto.
     */
    func imKonto(_ arbeit: @escaping () async -> Void) {
        let id = UUID()
        vorgaenge[id] = Task {
            await arbeit()
            vorgaenge[id] = nil
        }
    }

    /// Beendet alles aus `imKonto`. Das Onboarding ruft es schon beim Tipp auf "Abmelden": Bis zur Abmeldung selbst vergehen
    /// vielleicht Sekunden.
    func beendeVorgaenge() { vorgaenge.values.forEach { $0.cancel() } }

    // MARK: - An- und Abmelden

    /// Meldet an. Gibt bei Erfolg nil zurueck, sonst den Grund fuer die Anzeige - auch nil, wenn ein Link sie abbrach.
    /// Den Bildschirm wechselt danach die Weiche (Ereignis signedIn).
    func anmelden(email: String, passwort: String) async -> Absage? {
        // Ist schon ein Link offen, war er der juengere Wille.
        guard !anmeldungLaeuft, self.passwort == nil else { return nil }
        anmeldungLaeuft = true
        // Ab dem Tippen: Laeuft noch ein Abmelden, dreht der Ladekreis schon.
        let ende = ContinuousClock.now + frist
        let aufgabe = nacheinander(zaehlt: false) { [self] () -> Absage? in
            let auth = client.auth
            // Ist signIn durch, meldet signedIn das der Weiche - auch wenn im selben Augenblick die Frist ablief.
            let durch = OSAllocatedUnfairLock(initialState: false)
            do {
                try Task.checkCancellation()
                let rest = ContinuousClock.now.duration(to: ende)
                guard rest > .zero else { throw Zeitueberschreitung() }
                // Mit Passwort angemeldet: ein frueherer Link zaehlt nicht mehr.
                sperre.loesen()
                try await mitFrist(rest) {
                    try await auth.signIn(email: email.trimmingCharacters(in: .whitespacesAndNewlines), password: passwort)
                    durch.withLock { $0 = true }
                }
                try Task.checkCancellation()
                return nil
            } catch {
                if error is Zeitueberschreitung, !Task.isCancelled, durch.withLock({ $0 }) { return nil }
                anmeldungLaeuft = false
                if Task.isCancelled {
                    // Ein Link kam dazwischen. War die Antwort schon da, zaehlt sie trotzdem nicht mehr.
                    if auth.currentSession != nil { await abmeldenJetzt(uebergang: false) }
                    return nil
                }
                if error is Zeitueberschreitung { return Absage(text: Anmeldefehler.verbindung, ohneAntwort: true) }
                return Absage(error) { Anmeldefehler.anmeldeFehlerText($0) }
            }
        }
        anmeldung = aufgabe
        return await aufgabe.value
    }

    /// Die eine Stelle zum Abmelden.
    func abmelden(uebergang: Bool = true) async {
        await nacheinander { [self] in await abmeldenJetzt(uebergang: uebergang) }.value
    }

    /// Nur innerhalb eines Schritts von `nacheinander`; von dort `abmelden` zu rufen, wartete auf sich selbst.
    private func abmeldenJetzt(uebergang: Bool = true) async {
        let client = client
        // Erst blendet die Seite nach Weiss aus, dann wird abgemeldet.
        if uebergang && !UIAccessibility.isReduceMotionEnabled {
            withAnimation(.easeIn(duration: 0.35)) { abmeldenBlende = true }
            try? await Task.sleep(for: .milliseconds(380))
        }
        // Der Beobachter wartet noch auf sie und kaeme erst danach zum signedOut. Ohne Tabs wartet die Weiche darauf.
        if ziel == .tabs {
            startFragenAbbrechen()
            vorlaeufig = false
        }
        // Erst das Geraet abmelden, solange die Sitzung noch gilt - sonst bekommt es
        // weiter die Nachrichten des Vorbesitzers (wie meldeGeraetAb in push.ts).
        // Die laengere Frist: bricht sie ab, versucht es niemand noch einmal.
        _ = try? await mitFrist(frist) { await PushZentrale.shared.abmelden(Pushdaten(client: client)) }
        // signOut entfernt die Sitzung zuerst lokal und meldet dann den Server;
        // faellt der aus (kein Netz), ist man trotzdem abgemeldet.
        try? await mitFrist(Self.abmeldeFrist) { try await client.auth.signOut() }
        // Die Sperre gehoerte dieser Sitzung; ein neuer Link setzt seine erst im naechsten Schritt.
        if client.auth.currentSession == nil {
            sperre.loesen()
            // Auch ohne signedOut und bei "Kein Zugang": Die Antwort gilt nicht dem naechsten Konto.
            ich = nil
            alteSeiteBeenden()
        }
        // Sicherheitsnetz: kommt kein signedOut, bleibt die Seite nicht weiss.
        if abmeldenBlende {
            try? await Task.sleep(for: .seconds(2))
            if abmeldenBlende { withAnimation { abmeldenBlende = false } }
        }
    }

    // MARK: - Passwort vergessen und setzen

    /**
     * Fordert den Link zum Neusetzen an. Gibt bei Erfolg nil zurueck, sonst den
     * Grund fuer die Anzeige. Erfolg heisst nur "abgeschickt": ob es die Adresse
     * gibt, verraet die Antwort nicht (PasswortTexte.unterwegs).
     */
    func passwortLinkAnfordern(email: String) async -> Absage? {
        do {
            try await client.auth.resetPasswordForEmail(
                email.trimmingCharacters(in: .whitespacesAndNewlines),
                redirectTo: umgebung.passwortRueckleitung
            )
            return nil
        } catch {
            // Kein Netz oder Server gestoert: sonst wartet jemand auf eine Mail, die
            // nie verschickt wurde (U19). "Zu viele Versuche" und jedes andere Nein
            // dagegen nicht - das meldet Auth nur fuer Adressen, die es gibt.
            let absage = Absage(error) { Anmeldefehler.stoerungText($0) ?? "" }
            if absage.ohneAntwort { return absage }
            return absage.text.isEmpty || absage.text == Anmeldefehler.zuVieleVersuche ? nil : absage
        }
    }

    /**
     * onOpenURL: nimmt Links nach passwort-setzen an. Gibt false zurueck,
     * wenn der Link nicht hierher gehoert.
     */
    @discardableResult
    func linkOeffnen(_ url: URL) -> Bool {
        guard let link = Passwortlink.auswerten(url) else { return false }
        linkRunde += 1
        einloesung?.cancel()
        offenerLink = link
        ausfuehren(PasswortAblauf.beimOeffnen(link, angemeldet: angemeldetesKonto))
        return true
    }

    /// "Fortfahren" in der Rueckfrage: abmelden, dann den Link einloesen.
    func linkBestaetigen() {
        guard case .rueckfrage = passwort else { return }
        ausfuehren(PasswortAblauf.nachBestaetigung)
    }

    /**
     * "Abbrechen" in der Rueckfrage, "Zurueck" oder fertig: den Link verwerfen,
     * zurueck in die Weiche. Hat der Link schon angemeldet, aber das neue
     * Passwort fehlt noch, geht es abgemeldet zur Anmeldung (TCM-115).
     */
    func passwortSchliessen() {
        linkRunde += 1
        einloesung?.cancel()
        offenerLink = nil
        // Laeuft noch ein Schritt (Speichern, alter Link), entscheidet erst sein Ausgang.
        if schritte == 0, !sperre.offen || client.auth.currentSession == nil {
            sperre.loesen()
            passwort = nil
            return
        }
        passwort = .laden
        let meine = linkRunde
        nacheinander { [self] in
            guard meine == linkRunde else { return }
            if sperre.offen {
                await abmeldenJetzt(uebergang: false)
                guard meine == linkRunde else { return }
                // Nicht auf signedOut warten: sonst blitzt die App unter der Seite auf.
                runde += 1
                ziel = .anmelden
            }
            passwort = nil
        }
    }

    /**
     * Speichert das neue Passwort. Gibt bei Erfolg nil zurueck, sonst den Grund
     * fuer die Anzeige. `imKonto`: aus dem Konto statt aus einem Mail-Link
     * (andere Meldung ohne Sitzung).
     *
     * Die Sperre faellt auch, wenn inzwischen ein neuer Link wartet: Sie
     * gehoert der Sitzung, deren Passwort jetzt steht. Der neue Link setzt
     * seine eigene erst danach (`nacheinander`).
     */
    func passwortSpeichern(_ neu: String, imKonto: Bool = false) async -> Absage? {
        // Das Konto, das der Schirm nennt: beim Link das eingeloeste, sonst das angemeldete.
        let gemeint = if case .bereit = passwort { genannt } else { client.auth.currentSession?.user.id }
        return await nacheinander { [self] in
            speichert = true
            defer { speichert = false }
            let auth = client.auth
            do {
                // Erst hier: Bis der Schritt dran ist, kann ein anderes Konto angemeldet sein.
                guard auth.currentSession?.user.id == gemeint else { throw AuthError.sessionMissing }
                _ = try await mitFrist(frist) { try await auth.update(user: UserAttributes(password: neu)) }
                if sperre.offen {
                    sperre.loesen()
                    WidgetBruecke.neuLaden()
                }
                return nil
            } catch is Zeitueberschreitung {
                return Absage(text: Anmeldefehler.verbindung, ohneAntwort: true)
            } catch {
                return Absage(error) { Anmeldefehler.passwortFehlerText($0, imKonto: imKonto) }
            }
        }.value
    }

    /**
     * Anmelden, Einloesen, Speichern und Abmelden schreiben alle die Sitzung,
     * und supabase-swift legt sie erst mit der Antwort ab. Liefen sie gleichzeitig,
     * gewaenne die spaetere Antwort statt des neueren Links - das neue Passwort
     * gaelte dann fuer das falsche Konto. Deshalb strikt der Reihe nach,
     * und jeder Schritt hat eine Frist, damit keiner die naechsten aufhaelt.
     */
    @discardableResult
    private func nacheinander<T: Sendable>(zaehlt: Bool = true, _ schritt: @escaping @MainActor () async -> T) -> Task<T, Never> {
        let vorher = letzterSchritt
        if zaehlt { schritte += 1 }
        let aufgabe = Task {
            await vorher?.value
            let ergebnis = await schritt()
            if zaehlt { schritte -= 1 }
            return ergebnis
        }
        letzterSchritt = Task { _ = await aufgabe.value }
        return aufgabe
    }

    private var angemeldetesKonto: AngemeldetesKonto? {
        guard let sitzung = client.auth.currentSession else { return nil }
        return AngemeldetesKonto(nutzerID: sitzung.user.id.uuidString.lowercased(), email: sitzung.user.email)
    }

    private func ausfuehren(_ schritt: PasswortAblauf.Schritt) {
        switch schritt {
        case let .rueckfrage(email):
            passwort = .rueckfrage(email: email)
        case .eigenesKonto:
            offenerLink = nil
            festlegen(fuer: client.auth.currentUser)
        case let .fehler(text):
            offenerLink = nil
            passwort = .fehler(text)
        case let .einloesen(vorherAbmelden):
            guard let link = offenerLink else { return }
            offenerLink = nil
            anmeldung?.cancel()
            passwort = .laden
            let meine = linkRunde
            nacheinander { [self] in await einloesen(link, vorherAbmelden: vorherAbmelden, runde: meine) }
        }
    }

    private func einloesen(_ link: LinkInhalt, vorherAbmelden: Bool, runde meine: Int) async {
        guard meine == linkRunde else { return }
        // Nie zwei Konten zugleich. Abgemeldet wird nur ueber die eine Stelle.
        if vorherAbmelden { await abmeldenJetzt() }
        // Waehrend des Wartens kam ein neuer Link oder "Abbrechen": dieser verfaellt uneingeloest.
        guard meine == linkRunde else { return }
        alteSeiteBeenden()
        let auth = client.auth
        do {
            // Vor dem Einloesen: danach ist man angemeldet, auch wenn die App jetzt endet.
            try sperre.setzen()
            WidgetBruecke.vergessen(umgebung: umgebung)
            standVergessen()
            let aufgabe = Task<User, any Error> { try await mitFrist(frist) {
                switch link {
                case let .token(tokenHash, typ):
                    let art: EmailOTPType = typ == .invite ? .invite : .recovery
                    return try await auth.verifyOTP(tokenHash: tokenHash, type: art).user
                case let .fragment(accessToken, refreshToken):
                    // Uebergang, bis die Cloud-Vorlagen token_hash schicken (S20).
                    return try await auth.setSession(accessToken: accessToken, refreshToken: refreshToken).user
                case .ungueltig, .ohne:
                    throw AuthError.sessionMissing
                }
            } }
            einloesung = aufgabe
            let nutzer = try await aufgabe.value
            guard meine == linkRunde else { return }
            festlegen(fuer: nutzer)
        } catch {
            // Laeuft schon ein neuerer Link, gehoert die Sperre ihm.
            guard meine == linkRunde else { return }
            if auth.currentSession == nil { sperre.loesen() }
            let frist = error is Zeitueberschreitung
            passwort = .fehler(PasswortAblauf.einloeseFehlerText(
                frist ? nil : AuthFehlerForm.aus(error),
                zeitUeberschritten: frist
            ))
        }
    }

    /**
     * Das Onboarding ist fertig (oder gar nicht noetig, etwa beim Kiosk): in
     * die Tabs. Ohne neue Frage an ich() - widerspraechen sich
     * mein_onboarding und ich(), pendelte die Weiche sonst zwischen Onboarding und Tabs.
     * Steht in ich() noch das offene Onboarding, gilt diese Antwort nicht mehr
     * (TCM-114: ein neues Mitglied galt bis zum Neustart als Nichtmitglied).
     * Sie wird vergessen und neu geladen, ohne die Weiche zu fragen.
     */
    func onboardingVerlassen() {
        guard ziel == .onboarding else { return }
        runde += 1
        if ich?.onboardingOffen == true {
            ich = nil
            Task { await ladeIch() }
        }
        ziel = .tabs
    }

    /// Von "Kein Zugang" zurueck zur Anmeldung.
    func zurAnmeldung() {
        runde += 1
        ziel = .anmelden
    }
}

/// Was "Passwort festlegen" gerade zeigt.
enum PasswortZustand: Equatable, Sendable {
    /// Ein anderes Konto ist angemeldet - erst fragen.
    case rueckfrage(email: String?)
    /// Der Link wird eingeloest.
    case laden
    /// Bereit fuer das neue Passwort; `konto` ist die Adresse, fuer die es gilt.
    case bereit(konto: String?)
    case fehler(String)
}
