/*
 * Benachrichtigungen und Push
 *
 * Portierung aus packages/core/src/benachrichtigungen.ts (notificationSymbol,
 * notificationZiel, benachrichtigungTitel) und pushvorlage.ts (pushMeldung),
 * wie Kern/Benachrichtigungen.swift der iOS-App. Welche Art zu welcher Gruppe
 * gehoert, liefert die Datenbank je Eintrag (art, gruppe); keine Art wird an
 * einem Praefix erkannt. Gepruefte Faelle: packages/core/golden/
 * notificationSymbol.json, notificationZiel.json, benachrichtigungTitel.json,
 * pushMeldung.json (VersandGoldenTest).
 */

package de.tcmuckensturm.kern

/** Welches Symbol eine Nachricht bekommt; `wert` wie in TypeScript. */
enum class NotificationSymbol(val wert: String) {
    PLATZ("platz"),
    STORNO("storno"),
    GELD("geld"),
    PERSON("person"),
    GLOCKE("glocke"),
}

/** Wohin eine Nachricht fuehrt. Nativ zaehlt die Kennung, die Pfade bleiben fuer Links. */
data class NotificationZiel(val veranstaltungId: String) {
    val web: String get() = "/verein/veranstaltungen/$veranstaltungId"
    val app: String get() = "/verein/veranstaltung/$veranstaltungId"
}

/** Ein Eintrag, wie pushes_abholen ihn liefert (PushPosten). */
data class PushPosten(
    val art: String,
    val gruppe: String,
    val titel: String,
    val text: String,
    val betrifftName: String? = null,
    val betrifftVorname: String? = null,
    val veranstaltungId: String? = null,
    val belegungId: String? = null,
)

data class PushMeldung(val titel: String, val text: String, val ziel: String)

object Benachrichtigungen {
    /** Symbol je Gruppe des Katalogs (BENACHRICHTIGUNGS_GRUPPEN). */
    private val gruppenSymbol = mapOf(
        "buchung" to NotificationSymbol.PLATZ,
        "veranstaltung" to NotificationSymbol.GLOCKE,
        "geld" to NotificationSymbol.GELD,
        "mitgliedschaft" to NotificationSymbol.PERSON,
        "verwaltung" to NotificationSymbol.GLOCKE,
    )

    /** Die Arten, die etwas absagen. Sie bekommen storno statt des Symbols ihrer Gruppe. */
    val stornoArten = listOf("buchung_storniert", "buchung_verdraengt", "buchung_ausgetragen", "veranstaltung_abgesagt")

    /** storno fuer die Absagen, sonst das der Gruppe, fuer eine unbekannte Gruppe glocke. */
    fun notificationSymbol(art: String, gruppe: String?): NotificationSymbol {
        if (art in stornoArten) return NotificationSymbol.STORNO
        return gruppenSymbol[gruppe] ?: NotificationSymbol.GLOCKE
    }

    /** Zur Veranstaltung, wenn die Nachricht eine nennt, sonst nirgends. */
    fun notificationZiel(veranstaltungId: String?): NotificationZiel? =
        veranstaltungId?.takeIf { it.isNotEmpty() }?.let(::NotificationZiel)

    /**
     * Der Titel mit dem Namen der betroffenen Person davor, wenn die Nachricht
     * eine andere Person betrifft (etwa an die Verwaltung oder an den Zahler):
     * der Vorname, sonst der volle Name („Kai: Gastgebühr prüfen“).
     */
    fun benachrichtigungTitel(titel: String, betrifftName: String?, betrifftVorname: String?): String {
        val name = Platzplan.nichtLeer(betrifftVorname) ?: Platzplan.nichtLeer(betrifftName)
        return if (name != null) "$name: $titel" else titel
    }

    private val sammeltitel: Map<String, (Int) -> String> = mapOf(
        "buchung" to { n -> "$n Änderungen an deinen Buchungen" },
        "veranstaltung" to { n -> "$n Neuigkeiten zu Veranstaltungen" },
        "geld" to { n -> "$n Neuigkeiten zu deinem Konto" },
        "mitgliedschaft" to { n -> "$n Neuigkeiten zu deiner Mitgliedschaft" },
        "verwaltung" to { n -> "$n Aufgaben in der Verwaltung" },
    )

    /** Der eine Wert, wenn alle gleich und nicht leer sind, sonst null. */
    private fun gemeinsam(werte: List<String?>): String? {
        val menge = werte.map { it ?: "" }.toSet()
        val w = menge.firstOrNull()
        return if (werte.isNotEmpty() && menge.size == 1 && !w.isNullOrEmpty()) w else null
    }

    fun pushZiel(items: List<PushPosten>): String =
        gemeinsam(items.map { it.veranstaltungId })?.let { "/verein/veranstaltung/$it" } ?: "/nachrichten"

    private fun pushTitel(p: PushPosten) = benachrichtigungTitel(p.titel, p.betrifftName, p.betrifftVorname)

    /** Titel, Text und Ziel einer Push-Nachricht; mehrere Eintraege werden zu einer Sammelnachricht. */
    fun pushMeldung(items: List<PushPosten>): PushMeldung {
        val ziel = pushZiel(items)
        if (items.size == 1) {
            val eins = items[0]
            return PushMeldung(pushTitel(eins), eins.text, ziel)
        }
        val sammel = gemeinsam(items.map { it.gruppe })?.let { sammeltitel[it] }
        return PushMeldung(
            titel = sammel?.invoke(items.size) ?: "${items.size} Neuigkeiten vom TC Muckensturm",
            text = items.joinToString(" · ") { pushTitel(it) },
            ziel = ziel,
        )
    }
}
