/**
 * Mehrere Aufrufe gleichzeitig, ohne `async let` (TCM-107)
 *
 * Mehrere `async let` in einer Funktion brechen im optimierten Build ab
 * ("freed pointer was not the last allocation"), sobald eine der Kindaufgaben
 * nicht in ihren vorbereiteten Platz passt, etwa wegen eines grossen
 * Ergebnistyps wie MeinProfil: Der Compiler (Xcode 26.3) gibt die
 * Zwischenspeicher der `async let` erst am Ende der Funktion frei, die
 * Laufzeit erwartet sie aber in umgekehrter Reihenfolge des Anlegens. Im
 * Debug-Build faellt das nicht auf; `scripts/test-optimiert.sh` prueft es.
 *
 * Hier laeuft jeder Aufruf als eigene Aufgabe. Wird die aufrufende Aufgabe
 * abgebrochen, werden es alle, wie bei `async let`.
 */

import Foundation

/// Startet alle Aufrufe sofort und liefert ihre Ergebnisse in derselben Reihenfolge.
func gleichzeitig<each T: Sendable>(
    _ arbeit: repeat @escaping @Sendable () async -> each T
) async -> (repeat each T) {
    let aufgaben = (repeat Task { await (each arbeit)() })
    return await withTaskCancellationHandler {
        (repeat await (each aufgaben).value)
    } onCancel: {
        for aufgabe in repeat each aufgaben { aufgabe.cancel() }
    }
}

/**
 * Wie `mitFrist`, kehrt aber auch zurueck, wenn sich die Arbeit nicht abbrechen laesst: supabase-swift erneuert die Sitzung
 * in einer eigenen Aufgabe, und wer darauf wartet, haengt bei haengendem Netz Minuten daran. Nur fuer Aufrufe, bei denen
 * es nicht schadet, wenn sie danach noch ankommen.
 */
func laengstens<T: Sendable>(_ frist: Duration, _ arbeit: @escaping @Sendable () async throws -> T) async throws -> T {
    let (antwort, ende) = AsyncThrowingStream<T, any Error>.makeStream()
    let aufgabe = Task {
        do {
            ende.yield(try await arbeit())
            ende.finish()
        } catch {
            ende.finish(throwing: error)
        }
    }
    let uhr = Task {
        try await Task.sleep(for: frist)
        ende.finish(throwing: URLError(.timedOut))
    }
    defer {
        aufgabe.cancel()
        uhr.cancel()
    }
    for try await wert in antwort { return wert }
    throw URLError(.cancelled)
}

extension Result where Failure == any Error {
    /// Fuer Aufrufe in `gleichzeitig`, die werfen: So entscheidet jede Stelle selbst, welcher Fehler zaehlt.
    static func von(_ laden: () async throws -> Success) async -> Self {
        do { return .success(try await laden()) } catch { return .failure(error) }
    }
}
