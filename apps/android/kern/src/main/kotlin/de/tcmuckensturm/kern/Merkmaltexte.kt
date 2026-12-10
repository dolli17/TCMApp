/*
 * Forderungsarten und Beschreibungen der Einwilligungen
 *
 * Portierung von CHARGE_KIND_LABEL (packages/core/src/forderungen.ts) und
 * merkmalBeschreibung (packages/core/src/merkmaltexte.ts), wie
 * Kern/Merkmaltexte.swift der iOS-App. Geprueft gegen die Golden Files
 * CHARGE_KIND_LABEL.json und merkmalBeschreibung.json (KontoGoldenTest).
 */

package de.tcmuckensturm.kern

object Forderungen {
    /** In der Reihenfolge von CHARGE_KINDS (Enum forderungsart). */
    val arten: List<Pair<String, String>> = listOf(
        "beitrag" to "Beitrag",
        "schluesselpfand" to "Pfand",
        "getraenke" to "Getränke",
        "gastgebuehr" to "Gastgebühr",
        "veranstaltung" to "Veranstaltung",
        "arbeitsdienst" to "Arbeitsdienst",
        "bankgebuehr" to "Bankgebühr",
        "sonstiges" to "Sonstiges",
    )

    /** Farbe der Marke (CHARGE_KIND_TON): Beitrag blau, Getraenke gold, sonst grau. */
    fun ton(art: String): String = when (art) {
        "beitrag" -> "blau"
        "getraenke" -> "gold"
        else -> "grau"
    }

    /** Unbekannte Arten zeigt die App mit ihrem Code (wie `?? f.kind` in konto.tsx). */
    fun chargeKindLabel(kind: String): String? = arten.firstOrNull { it.first == kind }?.second
}

object Merkmaltexte {
    enum class Sicht(val wert: String) {
        MITGLIED("mitglied"),
        VERWALTUNG("verwaltung"),
        ;

        companion object {
            fun aus(wert: String): Sicht? = entries.firstOrNull { it.wert == wert }
        }
    }

    /** Die Ausgangstexte aus Seed und Migrationen, an denen ein Ersatz haengt. */
    val ausgang = mapOf(
        "foto" to
            "Darf die Person auf Fotos der Website, in Aushängen und in der Presse erscheinen? " +
            "Bei Minderjährigen erteilt der Elternteil die Einwilligung.",
    )

    val ersatz: Map<String, Map<Sicht, String>> = mapOf(
        "foto" to mapOf(
            Sicht.MITGLIED to
                "Dürfen wir dich auf Fotos der Website, in Aushängen und in der Presse zeigen? " +
                "Bei Minderjährigen willigt der Elternteil ein.",
        ),
    )

    /** Die Beschreibung eines Merkmals in der Anrede der Sicht (U71). */
    fun merkmalBeschreibung(code: String, beschreibung: String?, sicht: Sicht): String {
        if (beschreibung == null) return ""
        val neu = ersatz[code]?.get(sicht)
        val alt = ausgang[code]
        if (neu != null && alt != null && beschreibung.trim() == alt) return neu
        return beschreibung
    }

    fun ohneUmlaute(s: String): String {
        var t = s
        for ((von, nach) in listOf("ä" to "ae", "ö" to "oe", "ü" to "ue", "Ä" to "Ae", "Ö" to "Oe", "Ü" to "Ue", "ß" to "ss")) {
            t = t.replace(von, nach)
        }
        return t
    }
}
