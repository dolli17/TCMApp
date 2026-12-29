/**
 * Push auf Geraeteseite: Erlaubnis, APNs-Marke, Anmeldung in der Datenbank
 * und das Tippen auf eine Nachricht
 *
 * Wie apps/mobile/src/lib/push.ts. Gefragt wird erst, wenn jemand den
 * Schalter "Mitteilungen aufs Handy" umlegt (Konto oder Onboarding) - ein
 * Erlaubnisdialog vor dem Login erklaert sich nicht, und ohne Sitzung weist
 * die RPC ohnehin ab. Eine eigene Einwilligung in der Datenbank gibt es
 * nicht: die Zustimmung ist der Systemdialog plus die angemeldete Marke.
 *
 * Die Funktionen geben einen sprechenden Grund zurueck, statt zu werfen:
 * ein Fehler hier darf nichts anderes aufhalten.
 *
 * Anders als die Expo-Marke kann sich die APNs-Marke aendern (etwa nach
 * einer Wiederherstellung). Die zuletzt angemeldete steht deshalb in den
 * UserDefaults; zum Abmelden und zum Pruefen nimmt die App diese, und beim
 * Start der Tabs frischt `auffrischen` sie auf.
 */

import Foundation
import Observation
import UIKit
import UserNotifications

/**
 * Was die Zentrale vom Geraet braucht: Erlaubnis, die Bitte um die Marke und
 * den Geraetenamen. Als Naht, damit die Tests ohne Systemdialog und ohne
 * APNs auskommen; die App nimmt immer `.echt`.
 */
struct PushGeraet: Sendable {
    var status: @Sendable () async -> UNAuthorizationStatus
    var erlaubnisErbitten: @Sendable () async -> Bool
    /// Stoesst die Registrierung an; die Marke kommt ueber `markeAngekommen`.
    var markeAnfordern: @MainActor @Sendable () -> Void
    var name: @MainActor @Sendable () -> String

    static let echt = PushGeraet(
        status: { await UNUserNotificationCenter.current().notificationSettings().authorizationStatus },
        erlaubnisErbitten: {
            (try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .badge, .sound])) ?? false
        },
        markeAnfordern: { UIApplication.shared.registerForRemoteNotifications() },
        name: { UIDevice.current.name }
    )
}

@MainActor
@Observable
final class PushZentrale {
    static let shared = PushZentrale()

    /// Das Ziel der zuletzt angetippten Nachricht, bis die Tabs es oeffnen.
    var offenesZiel: PushZiel?

    /// Laenger wartet niemand auf die Marke von APNs.
    static let frist = Duration.seconds(15)
    @ObservationIgnored private let geraet: PushGeraet
    @ObservationIgnored private let speicher: UserDefaults
    @ObservationIgnored private let frist: Duration
    static let markeSchluessel = "tcm-push-marke"
    static let moeglicheSchluessel = "tcm-push-marken-moeglich"
    /// Der letzte Aufruf der Reihe (siehe `nacheinander`).
    @ObservationIgnored private var letzter: Task<Ergebnis, Never>?

    @ObservationIgnored private var wartende: [CheckedContinuation<Data?, Never>] = []

    /// Die App benutzt nur `shared`; die Parameter sind fuer Tests.
    init(geraet: PushGeraet = .echt, speicher: UserDefaults = .standard, frist: Duration = PushZentrale.frist) {
        self.geraet = geraet
        self.speicher = speicher
        self.frist = frist
    }

    /// Vom Server bestaetigt. Ohne sie weiss nur der Server, ob Push an ist.
    private var gespeicherteMarke: String? {
        get { speicher.string(forKey: Self.markeSchluessel) }
        set { speicher.set(newValue, forKey: Self.markeSchluessel) }
    }

    /// Was beim Server angemeldet sein kann: die gespeicherte Marke und jede, bei der eine Antwort fehlt.
    private var moeglicheMarken: [String] {
        get { (speicher.stringArray(forKey: Self.moeglicheSchluessel) ?? []).filter { $0 != gespeicherteMarke } + [gespeicherteMarke].compactMap(\.self) }
        set { speicher.set(newValue, forKey: Self.moeglicheSchluessel) }
    }

    // MARK: - An- und Abmelden

    /**
     * An- und Abmeldungen dieses iPhones, eine nach der anderen in der Reihenfolge der Aufrufe: Waeren zwei zugleich
     * unterwegs, gaelte, was zuletzt beim Server ankommt. Ein Schritt laeuft weiter, auch wenn sein Aufrufer abbricht.
     * Ausnahmen: `abmelden` bricht alle Schritte vor sich ab, und `anmelden` endet mit dem Konto (`Sitzung.imKonto`).
     */
    private func nacheinander(_ schritt: @escaping @MainActor () async -> Ergebnis) -> Task<Ergebnis, Never> {
        let vorher = letzter
        let aufgabe = Task {
            await withTaskCancellationHandler { _ = await vorher?.value } onCancel: { vorher?.cancel() }
            return await schritt()
        }
        letzter = aufgabe
        return aufgabe
    }

    /// Erlaubnis holen, Marke besorgen, in der Datenbank anmelden.
    func anmelden(_ daten: Pushdaten) async -> Ergebnis {
        let aufgabe = nacheinander { [self] in
            guard await erlaubnisHolen() else { return .fehler("Ohne Erlaubnis des Geräts geht es nicht.") }
            guard let marke = await markeHolen() else { return .fehler("Das Gerät hat keine Kennung geliefert.") }
            return await senden(marke, daten)
        }
        return await withTaskCancellationHandler { await aufgabe.value } onCancel: { aufgabe.cancel() }
    }

    /// Nur innerhalb von `nacheinander`. Die Marke ist vor dem Senden gemerkt: Fehlt die Antwort, kann sie angemeldet sein.
    private func senden(_ marke: String, _ daten: Pushdaten) async -> Ergebnis {
        let vorher = moeglicheMarken
        moeglicheMarken = vorher.filter { $0 != marke } + [marke]
        let r = await daten.anmelden(marke: marke, geraet: geraet.name())
        guard r.ok else {
            // Ein Nein gilt nur diesem Versuch. Blieb einer davor ohne Antwort, kann der angekommen sein.
            if !r.ohneAntwort { moeglicheMarken = vorher }
            return r
        }
        // Die alten gelten bei APNs nicht mehr. Gemerkt schalteten sie Push nach dem Ausschalten wieder ein (`auffrischen`),
        // deshalb werden sie vergessen und nur einmal abgemeldet, ob es klappt oder nicht.
        (moeglicheMarken, gespeicherteMarke) = ([marke], marke)
        _ = await entfernen(vorher.filter { $0 != marke }, daten)
        return r
    }

    /// Meldet die Marken ab, zugleich: Haengt eine, gehen die anderen trotzdem hinaus. Vergessen wird nur, was der Server
    /// wirklich geloescht hat. Sonst gehoert die Marke vielleicht noch dem Konto davor.
    private func entfernen(_ marken: [String], _ daten: Pushdaten) async -> Ergebnis {
        await withTaskGroup(of: (String, (Ergebnis, Bool)).self) { gruppe in
            for marke in marken { gruppe.addTask { (marke, await daten.abmelden(marke: marke)) } }
            var ergebnis = Ergebnis.erfolg("")
            for await (marke, (r, geloescht)) in gruppe {
                if geloescht { moeglicheMarken.removeAll { $0 == marke } }
                if ergebnis.ok { ergebnis = r }
            }
            return ergebnis
        }
    }

    /**
     * Vor dem Abmelden aufzurufen (Sitzung.abmelden). Bleibt die Marke stehen,
     * bekommt das Geraet weiter die Nachrichten des Vorbesitzers. Was noch
     * laeuft, auch das Warten auf APNs, bricht es ab, statt die Frist zu verbrauchen.
     */
    func abmelden(_ daten: Pushdaten) async -> Ergebnis {
        letzter?.cancel()
        markeAngekommen(nil)
        let aufgabe = nacheinander { [self] in
            // Auch ohne Antwort nicht mehr bestaetigt: Sonst schaltete der naechste Start Push fuer das naechste Mitglied ein.
            (moeglicheMarken, gespeicherteMarke) = (moeglicheMarken, nil)
            return await entfernen(moeglicheMarken, daten)
        }
        return await withTaskCancellationHandler { await aufgabe.value } onCancel: { aufgabe.cancel() }
    }

    /// Ist auf diesem Geraet gerade ein Empfang angemeldet - und erlaubt das Geraet ihn noch?
    func istAngemeldet(_ daten: Pushdaten) async -> Bool {
        guard !moeglicheMarken.isEmpty, Self.erlaubt(await geraet.status()) else { return false }
        for marke in moeglicheMarken where await daten.aktiv(marke: marke) { return true }
        return false
    }

    /// War Push an und hat APNs inzwischen eine andere Marke vergeben, wird die neue angemeldet.
    func auffrischen(_ daten: Pushdaten) async {
        _ = await nacheinander { [self] in
            // Fehlte beim Einschalten die Antwort, weiss nur der Server, ob Push an ist.
            let an = await gespeicherteMarke != nil ? true : istAngemeldet(daten)
            guard an, Self.erlaubt(await geraet.status()), let neu = await markeHolen(),
                  neu != gespeicherteMarke else { return .erfolg("") }
            return await senden(neu, daten)
        }.value
    }

    nonisolated static func erlaubt(_ status: UNAuthorizationStatus) -> Bool {
        status == .authorized || status == .provisional || status == .ephemeral
    }

    private func erlaubnisHolen() async -> Bool {
        let status = await geraet.status()
        if Self.erlaubt(status) { return true }
        guard status == .notDetermined, !Task.isCancelled else { return false }
        // Hier hat die App noch nie gefragt. Was gemerkt ist, kam mit der Sicherung und gehoert dem alten iPhone.
        (gespeicherteMarke, moeglicheMarken) = (nil, [])
        return await geraet.erlaubnisErbitten()
    }

    /// Bittet APNs um die Marke und wartet auf den App-Delegate - hoechstens `frist`.
    private func markeHolen() async -> String? {
        guard !Task.isCancelled else { return nil }
        let daten: Data? = await withCheckedContinuation { fortsetzung in
            wartende.append(fortsetzung)
            geraet.markeAnfordern()
            Task { [weak self, frist] in
                try? await Task.sleep(for: frist)
                self?.markeAngekommen(nil)
            }
        }
        return daten.map(Pushmarke.hex)
    }

    /// Vom App-Delegate: die Marke oder (nil) der Fehlschlag.
    func markeAngekommen(_ daten: Data?) {
        let alle = wartende
        wartende = []
        for f in alle { f.resume(returning: daten) }
    }

    // MARK: - Tippen auf eine Nachricht

    func geoeffnet(_ daten: [String: String]) {
        guard let ziel = PushZiel.aus(daten) else { return }
        offenesZiel = ziel
    }
}

/**
 * Nimmt die Marke von APNs entgegen und meldet das Tippen auf Nachrichten.
 * Der Delegate der Mitteilungszentrale muss vor dem Ende des Starts stehen,
 * sonst geht ein Tippen beim Kaltstart verloren.
 */
final class PushAppDelegate: NSObject, UIApplicationDelegate, UNUserNotificationCenterDelegate {
    func application(
        _ application: UIApplication,
        didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil
    ) -> Bool {
        UNUserNotificationCenter.current().delegate = self
        return true
    }

    func application(_ application: UIApplication, didRegisterForRemoteNotificationsWithDeviceToken deviceToken: Data) {
        PushZentrale.shared.markeAngekommen(deviceToken)
    }

    func application(_ application: UIApplication, didFailToRegisterForRemoteNotificationsWithError error: any Error) {
        PushZentrale.shared.markeAngekommen(nil)
    }

    /// Kommt eine Nachricht, waehrend die App offen ist: trotzdem zeigen (setzeAnzeigeverhalten).
    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification
    ) async -> UNNotificationPresentationOptions {
        [.banner, .list, .sound, .badge]
    }

    /// Nicht `async`: Swift riefe `fertig` sonst auf einem Hintergrundthread, und iOS bricht die App dabei ab.
    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        didReceive response: UNNotificationResponse,
        withCompletionHandler fertig: @escaping @Sendable () -> Void
    ) {
        let getippt = response.actionIdentifier == UNNotificationDefaultActionIdentifier
        let daten = getippt ? PushZiel.texte(response.notification.request.content.userInfo) : [:]
        Task { @MainActor in
            PushZentrale.shared.geoeffnet(daten)
            fertig()
        }
    }
}
