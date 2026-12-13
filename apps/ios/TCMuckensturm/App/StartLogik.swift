/**
 * Die Weiche
 *
 * Ohne Sitzung zur Anmeldung; mit Sitzung entscheidet public.ich(). Hat das
 * Konto keinen Zugang (keine Person, geloescht, gesperrt, pausiert), geht es
 * auf "Kein Zugang" statt auf leere Seiten (B22); ist das Onboarding offen,
 * aufs Onboarding; sonst in die Tabs. Wer kein Mitglied ist, kommt auch in
 * die Tabs (Buchen und Getraenke zeigen dann den Weg zum Antrag). Als reine
 * Funktion, damit sie ohne Netz testbar ist.
 */

enum StartZiel: Equatable, Sendable {
    /// Noch nicht entschieden - Ladekreis.
    case laden
    case anmelden
    case keinZugang(ZugangsGrund)
    case onboarding
    case tabs
}

enum StartLogik {
    /**
     * - Parameter ich: die Antwort von ich(); nil, wenn das Lesen ausfiel.
     *   Dann geht es in die Tabs: die Datenbank weist ein Konto ohne Zugang
     *   ohnehin selbst ab.
     */
    static func ziel(angemeldet: Bool, ich: Ich?) -> StartZiel {
        guard angemeldet else { return .anmelden }
        guard let ich else { return .tabs }
        if !ich.zugang { return .keinZugang(ZugangsGrund(wert: ich.grund)) }
        // Ein Thekenkonto hat kein Onboarding (wie Android).
        return ich.onboardingOffen && !ich.theke ? .onboarding : .tabs
    }

    /**
     * Wohin nach dem Abmelden. "Kein Zugang" meldet selbst ab und bleibt
     * stehen, bis man von dort zur Anmeldung geht - sonst verschwaende der
     * Hinweis sofort wieder.
     */
    static func nachAbmelden(aktuell: StartZiel) -> StartZiel {
        if case .keinZugang = aktuell { return aktuell }
        return .anmelden
    }
}
