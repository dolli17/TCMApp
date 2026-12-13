/*
 * Die Weiche
 *
 * Wie App/StartLogik.swift der iOS-App: ohne Sitzung zur Anmeldung; mit
 * Sitzung entscheidet ich(). Hat das Konto keinen Zugang (keine Person,
 * geloescht, gesperrt, pausiert), geht es auf "Kein Zugang" statt auf leere
 * Seiten (B22); ist das Onboarding offen, aufs Onboarding; sonst in die Tabs.
 * Wer angemeldet, aber kein Mitglied ist, kommt in die Tabs und sieht in
 * Buchen und Getraenke einen Leerzustand mit dem Weg zum Antrag. Als reine
 * Funktion, damit sie ohne Netz testbar ist.
 */

package de.tcmuckensturm.app.start

import de.tcmuckensturm.kern.Ich
import de.tcmuckensturm.kern.ZugangsGrund

sealed interface StartZiel {
    /** Noch nicht entschieden - Ladekreis. */
    data object Laden : StartZiel
    data object Anmelden : StartZiel
    data class KeinZugang(val grund: ZugangsGrund) : StartZiel
    data object Onboarding : StartZiel
    data object Tabs : StartZiel
}

object StartLogik {
    /**
     * @param ich die Antwort von ich(); null, wenn das Lesen ausfiel. Dann geht
     *   es in die Tabs: die Datenbank weist ein Konto ohne Zugang ohnehin ab.
     */
    fun ziel(angemeldet: Boolean, ich: Ich?): StartZiel {
        if (!angemeldet) return StartZiel.Anmelden
        if (ich == null) return StartZiel.Tabs
        if (!ich.zugang) return StartZiel.KeinZugang(ZugangsGrund.aus(ich.grund))
        return if (ich.onboardingOffen && !ich.theke) StartZiel.Onboarding else StartZiel.Tabs
    }

    /**
     * Wohin nach dem Abmelden. "Kein Zugang" meldet selbst ab und bleibt
     * stehen, bis man von dort zur Anmeldung geht - sonst verschwaende der
     * Hinweis sofort wieder.
     */
    fun nachAbmelden(aktuell: StartZiel): StartZiel =
        if (aktuell is StartZiel.KeinZugang) aktuell else StartZiel.Anmelden
}
