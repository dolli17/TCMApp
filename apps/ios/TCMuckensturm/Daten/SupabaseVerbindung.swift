/**
 * Der Supabase-Client
 *
 * Die Sitzung liegt im Schluesselbund (Schluesselbund.swift), mit der App
 * Group als Access Group, damit spaeter Widgets sie lesen koennen.
 */

import Foundation
import Supabase

enum SupabaseVerbindung {
    /// Der Schluesselbund der App Group: Sitzung und Sperre des Passwort-Links, fuer App und Widgets.
    static func ablage(fuer umgebung: Umgebung) -> Schluesselbund {
        Schluesselbund(accessGroup: umgebung.appGroup)
    }

    /// - Parameter autoRefreshToken: im Widget aus - die Erweiterung lebt nur Sekunden (WidgetLaden).
    /// - Parameter ablage: nur fuer Tests - statt des Schluesselbunds.
    static func client(
        fuer umgebung: Umgebung, autoRefreshToken: Bool = true, ablage: (any AuthLocalStorage)? = nil
    ) -> SupabaseClient {
        SupabaseClient(
            supabaseURL: umgebung.supabaseURL,
            supabaseKey: umgebung.supabaseKey,
            options: SupabaseClientOptions(
                auth: .init(
                    storage: ablage ?? self.ablage(fuer: umgebung),
                    // Wie supabase-js in der Expo-App. Mit PKCE (Vorgabe von
                    // supabase-swift) haengt "Passwort vergessen" den Link an einen
                    // Schluessel auf diesem Geraet - wer die Mail am Rechner oeffnet,
                    // kaeme nicht weiter. Der token_hash aus den Vorlagen braucht keinen.
                    flowType: .implicit,
                    autoRefreshToken: autoRefreshToken,
                    // Die gespeicherte Sitzung sofort melden, auch wenn sie
                    // abgelaufen ist - die Weiche erneuert sie selbst (Sitzung.ladeZugang).
                    emitLocalSessionAsInitialSession: true
                ),
                global: .init(session: EinmalSenden.netz)
            )
        )
    }
}

/**
 * Was in Auth etwas tut, geht hoechstens einmal zum Server
 *
 * supabase-swift schickt nach einem URLError und nach manchen Statuswerten
 * auch POST und PUT noch einmal, und das laesst sich nicht abstellen
 * (RetryRequestInterceptor). Kam der erste Auftrag an, lehnt Auth den zweiten
 * ab: Das neue Passwort gilt schon, der Link ist verbraucht. Deshalb kommt
 * beides hier in einer Form an, nach der es nicht wiederholt.
 *
 * RPCs brauchen das nicht: Dort wiederholt supabase-swift nur GET und HEAD.
 * URLSession selbst schickt POST und PUT nur dann noch einmal, wenn der Server
 * ausdruecklich sagt, dass er sie nicht angenommen hat.
 */
final class EinmalSenden: URLProtocol, @unchecked Sendable {
    /// Der Netzzugang des Clients. Was `canInit` nicht annimmt, geht den gewoehnlichen Weg.
    static let netz: URLSession = {
        let konfiguration = URLSessionConfiguration.default
        konfiguration.protocolClasses = [EinmalSenden.self] + (konfiguration.protocolClasses ?? [])
        return URLSession(configuration: konfiguration)
    }()

    /// So heisst der Fehler, wenn die Antwort fehlt; der URLError steht darunter.
    static let fehlerDomain = "EinmalSenden"

    private var aufgabe: URLSessionTask?

    /// Lesen darf sich wiederholen. Das Erneuern der Sitzung auch: Auth gibt fuer ein schon benutztes Token kurz
    /// darauf dieselbe Folge heraus.
    override class func canInit(with request: URLRequest) -> Bool {
        guard let url = request.url, url.path().hasPrefix("/auth/v1/") else { return false }
        return !["GET", "HEAD"].contains(request.httpMethod)
            && !(url.path() == "/auth/v1/token" && url.query() == "grant_type=refresh_token")
    }

    /// Ohne Frist an dieser Stelle: Die aeussere Sitzung meldete sonst selbst einen URLError. Es gilt die von `startLoading`.
    override class func canonicalRequest(for request: URLRequest) -> URLRequest {
        var anfrage = request
        anfrage.timeoutInterval = 86_400
        return anfrage
    }

    override func startLoading() {
        var anfrage = request
        anfrage.timeoutInterval = 60 // wie supabase-swift
        do {
            // URLSession reicht ihn sonst nur als Strom herein.
            anfrage.httpBody = try request.httpBody ?? request.httpBodyStream.map(Self.inhalt)
        } catch {
            return scheitern(error) // Nichts gesendet, auch nicht den halben Inhalt.
        }
        // `client` will seine Aufrufe auf dem Faden, auf dem auch `startLoading` und `stopLoading` laufen.
        nonisolated(unsafe) let faden = CFRunLoopGetCurrent()
        aufgabe = URLSession.shared.dataTask(with: anfrage) { [self] daten, antwort, fehler in
            CFRunLoopPerformBlock(faden, CFRunLoopMode.commonModes.rawValue) { self.fertig(daten, antwort, fehler) }
            CFRunLoopWakeUp(faden)
        }
        aufgabe?.resume()
    }

    override func stopLoading() {
        aufgabe?.cancel()
        aufgabe = nil
    }

    private func fertig(_ daten: Data?, _ antwort: URLResponse?, _ fehler: (any Error)?) {
        guard aufgabe != nil else { return } // Abgebrochen
        guard let daten, let antwort = antwort as? HTTPURLResponse else {
            return scheitern(fehler ?? URLError(.badServerResponse))
        }
        client?.urlProtocol(self, didReceive: Self.ohneAufforderung(antwort), cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: daten)
        client?.urlProtocolDidFinishLoading(self)
    }

    private func scheitern(_ grund: any Error) {
        client?.urlProtocol(self, didFailWithError: NSError(domain: Self.fehlerDomain, code: 0, userInfo: [NSUnderlyingErrorKey: grund]))
    }

    /// Nach diesen Statuswerten schickt supabase-swift noch einmal. Die Ersatzwerte heissen fuer Anmeldefehler.swift
    /// dasselbe, nur 408 zaehlt jetzt wie die anderen als Stoerung des Servers.
    private static func ohneAufforderung(_ antwort: HTTPURLResponse) -> HTTPURLResponse {
        let status = switch antwort.statusCode {
        case 500: 501
        case 408, 502...504, 520...524, 530: 544
        default: antwort.statusCode
        }
        return HTTPURLResponse(
            url: antwort.url!, statusCode: status, httpVersion: nil, headerFields: antwort.allHeaderFields as? [String: String]
        )!
    }

    private static func inhalt(_ strom: InputStream) throws -> Data {
        strom.open()
        defer { strom.close() }
        var daten = Data()
        var puffer = [UInt8](repeating: 0, count: 4096)
        while true {
            let n = strom.read(&puffer, maxLength: puffer.count)
            if n == 0 { return daten }
            guard n > 0 else { throw strom.streamError ?? URLError(.requestBodyStreamExhausted) }
            daten.append(puffer, count: n)
        }
    }
}
