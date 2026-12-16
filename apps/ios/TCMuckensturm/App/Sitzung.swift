/**
 * Sitzung und Weiche der App
 *
 * Haelt den Supabase-Client, hoert auf An- und Abmeldung und legt danach
 * fest, welcher Bildschirm zu sehen ist (StartLogik). An- und Abmelden laufen
 * nur hier durch - so gibt es fuer beides genau eine Stelle.
 *
 * Dazu Handeln: die Sitzung laedt ich() und gibt die Antwort weiter. Einen
 * Umschalter gibt es nicht mehr (Entscheidung 13.12.2026): fuer wen
 * gehandelt wird, waehlt die Aktion selbst („Buchen für“, „Für“ im Verein,
 * Konto „Familie“). `rpc` laeuft deshalb ohne Kopf, wie `rpcOhneWahl`.
 *
 * Dazu der Link aus der E-Mail (Einladung, Passwort vergessen): Solange einer
 * offen ist, liegt "Passwort festlegen" ueber der Weiche (PasswortAblauf).
 * Der Link meldet schon an; ohne neues Passwort fuehrt er trotzdem nicht in
 * die App (linkOffen, TCM-115).
 */

import Foundation
import SwiftUI
import Observation
import Supabase

@MainActor
@Observable
final class Sitzung {
    let umgebung: Umgebung
    let client: SupabaseClient
    /// Fuer wen gehandelt wird; die Wahl ist je Geraet gemerkt (UserDefaults).
    let handeln: Handeln
    private(set) var ziel: StartZiel = .laden
    /// Der offene Link aus der E-Mail; nil, solange keiner offen ist.
    private(set) var passwort: PasswortZustand?
    /// Nach der Anmeldung mit Passwort: Aufschlag und "Hallo", bevor die Weiche wechselt.
    private(set) var begruessung = false
    /// Beim Abmelden: die Seite blendet nach Weiss aus, bevor die Anmeldung einglitt.
    private(set) var abmeldenBlende = false

    @ObservationIgnored private var beobachter: Task<Void, Never>?
    /// Zaehlt Entscheidungen mit; eine aeltere, die spaeter fertig wird, verfaellt.
    @ObservationIgnored private var runde = 0
    /// Der Link, ueber den noch die Rueckfrage entscheidet.
    @ObservationIgnored private var offenerLink: LinkInhalt?
    /// Wie `runde`, fuer Links: oeffnet jemand einen neuen, verfaellt das Ergebnis des alten.
    /// "Passwort festlegen" beginnt damit bei jedem neuen Link von vorn.
    private(set) var linkRunde = 0

    /// Schluessel von `linkOffen` in UserDefaults.
    static let linkOffenSchluessel = "passwort_link_offen"

    /**
     * Die Sitzung stammt aus einem Passwort-Link, und das neue Passwort steht
     * noch nicht. Gemerkt ueber den Neustart hinaus: sonst genuegte es, die
     * App zu beenden, um ohne neues Passwort hineinzukommen.
     */
    private var linkOffen: Bool {
        get { UserDefaults.standard.bool(forKey: Self.linkOffenSchluessel) }
        set {
            if newValue { UserDefaults.standard.set(true, forKey: Self.linkOffenSchluessel) } else { UserDefaults.standard.removeObject(forKey: Self.linkOffenSchluessel) }
        }
    }

    /// Laenger wartet niemand vor einem Ladekreis (wie FRIST_MS in passwort-setzen.tsx).
    static let frist = Duration.seconds(15)

    /// - Parameter client: nur fuer Tests - ein Client, der nicht ins Netz geht (TCMuckensturmTests/Hilfen).
    init(umgebung: Umgebung, client: SupabaseClient? = nil) {
        self.umgebung = umgebung
        self.client = client ?? SupabaseVerbindung.client(fuer: umgebung)
        self.handeln = Handeln()
        // Eine frueher im Umschalter gemerkte Wahl einmal loeschen; sie wirkt nie wieder (wie Android).
        if client == nil { HandelnUserDefaults().schreiben(nil) }
        handeln.ichNeuLaden = { [weak self] in _ = await self?.ladeIch() }
    }

    /// Aufrufe der Sitzung; ohne Umschalter ohne Kopf (die Wahl bleibt leer).
    var rpc: Rpc { Rpc(client: client, wahl: handeln.stand) }

    /// Aufrufe immer fuer die angemeldete Person (Widgets, Push, Startseite: eigene Werte).
    var rpcOhneWahl: Rpc { Rpc(client: client) }

    /// Die letzte Antwort von ich(); nil vor dem ersten Laden.
    var ich: Ich? { handeln.ich }

    /// Startet die Beobachtung. Das erste Ereignis meldet die gespeicherte Sitzung.
    func starten() {
        guard beobachter == nil else { return }
        let auth = client.auth
        beobachter = Task { [weak self] in
            for await (ereignis, sitzung) in auth.authStateChanges {
                guard let self else { return }
                switch ereignis {
                case .initialSession, .signedIn:
                    await self.entscheiden(angemeldet: sitzung != nil)
                case .signedOut:
                    // Keine Termine mehr auf dem Home-Bildschirm des Geraets.
                    WidgetBruecke.vergessen(umgebung: self.umgebung)
                    self.runde += 1
                    // Ruhig: die weisse Blende geht weg, die Anmeldung gleitet ein.
                    withAnimation(.smooth(duration: 0.55)) {
                        self.begruessung = false
                        self.abmeldenBlende = false
                        self.ziel = StartLogik.nachAbmelden(aktuell: self.ziel)
                    }
                default:
                    // Token erneuert, Nutzer geaendert usw.: kein Wechsel des Bildschirms.
                    break
                }
            }
        }
    }

    private func entscheiden(angemeldet: Bool) async {
        runde += 1
        let meine = runde
        guard angemeldet else {
            ziel = .anmelden
            return
        }
        // Neustart, bevor das Passwort stand: wieder danach fragen (TCM-115).
        if linkOffen && passwort == nil { passwort = .bereit(konto: client.auth.currentUser?.email) }
        let ich = await ladeIch()
        guard meine == runde else { return }
        let neu = StartLogik.ziel(angemeldet: true, ich: ich)
        ziel = neu
        if case .keinZugang = neu { begruessung = false }
        // Wie kein-zugang.tsx: abmelden, damit der naechste Start bei der Anmeldung beginnt.
        if case .keinZugang = neu { await abmelden(uebergang: false) }
    }

    /// ich() ohne Kopf; nil, wenn das Lesen ausfaellt (siehe StartLogik). Gibt die Antwort an Handeln.
    @discardableResult
    func ladeIch() async -> Ich? {
        do {
            // Erneuert eine abgelaufene Sitzung, bevor gefragt wird.
            let nutzer = try await client.auth.session.user.id
            let ich = try await Startdaten(rpcOhneWahl).ich()
            // Inzwischen abgemeldet oder ein anderes Konto: diese Antwort gilt nicht mehr.
            guard client.auth.currentSession?.user.id == nutzer else { return nil }
            handeln.ichSetzen(ich)
            return ich
        } catch {
            return nil
        }
    }

    // MARK: - An- und Abmelden

    /// Meldet an. Gibt bei Erfolg nil zurueck, sonst den Text fuer die Anzeige.
    /// Den Bildschirm wechselt danach die Weiche (Ereignis signedIn).
    func anmelden(email: String, passwort: String) async -> String? {
        // Vor signIn: das Ereignis signedIn kann vor der Antwort kommen.
        begruessung = true
        // Mit Passwort angemeldet: ein frueherer Link zaehlt nicht mehr.
        linkOffen = false
        do {
            try await client.auth.signIn(
                email: email.trimmingCharacters(in: .whitespacesAndNewlines),
                password: passwort
            )
            return nil
        } catch {
            begruessung = false
            return Anmeldefehler.anmeldeFehlerText(AuthFehlerForm.aus(error))
        }
    }

    /// "Zum Fortfahren tippen": weiter zu Start oder Onboarding.
    func begruessungFertig() {
        begruessung = false
    }

    /// Die eine Stelle zum Abmelden.
    func abmelden(uebergang: Bool = true) async {
        let link = linkRunde
        // Erst blendet die Seite nach Weiss aus, dann wird abgemeldet.
        if uebergang && !UIAccessibility.isReduceMotionEnabled {
            withAnimation(.easeIn(duration: 0.35)) { abmeldenBlende = true }
            try? await Task.sleep(for: .milliseconds(380))
        }
        // Erst das Geraet abmelden, solange die Sitzung noch gilt - sonst bekommt es
        // weiter die Nachrichten des Vorbesitzers (wie meldeGeraetAb in push.ts).
        _ = await PushZentrale.shared.abmelden(Pushdaten(client: client))
        handeln.abmelden()
        // signOut entfernt die Sitzung zuerst lokal und meldet dann den Server;
        // faellt der aus (kein Netz), ist man trotzdem abgemeldet.
        try? await client.auth.signOut()
        // Kam waehrenddessen ein neuer Link, gehoert die Sperre ihm.
        if link == linkRunde { linkOffen = false }
        // Sicherheitsnetz: kommt kein signedOut, bleibt die Seite nicht weiss.
        if abmeldenBlende {
            try? await Task.sleep(for: .seconds(2))
            if abmeldenBlende { withAnimation { abmeldenBlende = false } }
        }
    }

    // MARK: - Passwort vergessen und setzen

    /**
     * Fordert den Link zum Neusetzen an. Gibt bei Erfolg nil zurueck, sonst den
     * Text fuer die Anzeige. Erfolg heisst nur "abgeschickt": ob es die Adresse
     * gibt, verraet die Antwort nicht (PasswortTexte.unterwegs).
     */
    func passwortLinkAnfordern(email: String) async -> String? {
        do {
            try await client.auth.resetPasswordForEmail(
                email.trimmingCharacters(in: .whitespacesAndNewlines),
                redirectTo: umgebung.passwortRueckleitung
            )
            return nil
        } catch {
            let form = AuthFehlerForm.aus(error)
            // Kein Netz oder Server gestoert: sonst wartet jemand auf eine Mail, die
            // nie verschickt wurde (U19). "Zu viele Versuche" dagegen nicht - das
            // meldet Auth nur fuer Adressen, die es gibt.
            let zuViele = Anmeldefehler.stoerungText(form) == Anmeldefehler.zuVieleVersuche
            return zuViele ? nil : Anmeldefehler.stoerungText(form)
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
        offenerLink = nil
        guard linkOffen, client.auth.currentSession != nil else {
            linkOffen = false
            passwort = nil
            return
        }
        passwort = .laden
        let meine = linkRunde
        Task {
            await abmelden(uebergang: false)
            guard meine == linkRunde else { return }
            // Nicht auf signedOut warten: sonst blitzt die App unter der Seite auf.
            runde += 1
            ziel = .anmelden
            passwort = nil
        }
    }

    /// Speichert das neue Passwort. Gibt bei Erfolg nil zurueck, sonst den Text fuer die Anzeige.
    /// `imKonto`: aus dem Konto statt aus einem Mail-Link (andere Meldung ohne Sitzung).
    func passwortSpeichern(_ neu: String, imKonto: Bool = false) async -> String? {
        do {
            _ = try await client.auth.update(user: UserAttributes(password: neu))
            linkOffen = false
            return nil
        } catch {
            return Anmeldefehler.passwortFehlerText(AuthFehlerForm.aus(error), imKonto: imKonto)
        }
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
            passwort = .bereit(konto: client.auth.currentUser?.email)
        case let .fehler(text):
            offenerLink = nil
            passwort = .fehler(text)
        case let .einloesen(vorherAbmelden):
            guard let link = offenerLink else { return }
            offenerLink = nil
            passwort = .laden
            let meine = linkRunde
            Task { await einloesen(link, vorherAbmelden: vorherAbmelden, runde: meine) }
        }
    }

    private func einloesen(_ link: LinkInhalt, vorherAbmelden: Bool, runde meine: Int) async {
        // Nie zwei Konten zugleich. Abgemeldet wird nur ueber die eine Stelle.
        if vorherAbmelden { await abmelden() }
        let auth = client.auth
        // Vor dem Einloesen: danach ist man angemeldet, auch wenn die App jetzt endet.
        linkOffen = true
        do {
            let konto: String? = try await mitFrist(Self.frist) {
                switch link {
                case let .token(tokenHash, typ):
                    let art: EmailOTPType = typ == .invite ? .invite : .recovery
                    return try await auth.verifyOTP(tokenHash: tokenHash, type: art).user.email
                case let .fragment(accessToken, refreshToken):
                    // Uebergang, bis die Cloud-Vorlagen token_hash schicken (S20).
                    return try await auth.setSession(accessToken: accessToken, refreshToken: refreshToken).user.email
                case .ungueltig, .ohne:
                    throw AuthError.sessionMissing
                }
            }
            guard meine == linkRunde else { return }
            passwort = .bereit(konto: konto)
        } catch {
            // Laeuft schon ein neuerer Link, gehoert die Sperre ihm.
            guard meine == linkRunde else { return }
            if auth.currentSession == nil { linkOffen = false }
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
        if handeln.ich?.onboardingOffen == true {
            handeln.ichSetzen(nil)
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
