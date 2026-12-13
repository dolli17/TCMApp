package de.tcmuckensturm.kern.golden

import de.tcmuckensturm.kern.BelegterSlot
import de.tcmuckensturm.kern.Belegung
import de.tcmuckensturm.kern.Belegungsmerkmale
import de.tcmuckensturm.kern.Geld
import de.tcmuckensturm.kern.Getraenkekauf
import de.tcmuckensturm.kern.Startseite
import de.tcmuckensturm.kern.TerminPerson
import de.tcmuckensturm.kern.Zeitraum
import kotlinx.serialization.SerialName
import kotlinx.serialization.Serializable
import kotlinx.serialization.builtins.ListSerializer
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.decodeFromJsonElement
import kotlinx.serialization.json.encodeToJsonElement
import kotlinx.serialization.json.intOrNull
import kotlinx.serialization.json.jsonArray
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive
import org.junit.jupiter.api.TestFactory

/** Home: Termine, freie Plaetze, Belegungsart, Getraenke und Geld gegen jeden Fall der Golden Files. */
class StartseiteGoldenTest {
    @Serializable
    data class Termin(
        override val beginn: String,
        override val ende: String,
    ) : Zeitraum

    @Serializable
    data class Slot(
        @SerialName("platz_id") override val platzId: String,
        override val beginn: String,
        override val ende: String,
    ) : BelegterSlot

    @Serializable
    data class Merkmale(
        override val sorte: String? = null,
        @SerialName("ist_eigene") override val istEigene: Boolean? = null,
        @SerialName("bin_dabei") override val binDabei: Boolean? = null,
        @SerialName("sucht_mitspieler") override val suchtMitspieler: Boolean? = null,
        override val frei: Int? = null,
        @SerialName("serie_id") override val serieId: String? = null,
    ) : Belegungsmerkmale

    @Serializable
    data class Kauf(
        @SerialName("summe_cent") override val summeCent: Int? = null,
        @SerialName("storniert_am") override val storniertAm: String? = null,
    ) : Getraenkekauf

    @Serializable
    data class Fenster(val courtId: String, val fromMinute: Int, val untilMinute: Int)

    private inline fun <reified T> JsonObject.liste(name: String): List<T> =
        Golden.json.decodeFromJsonElement(ListSerializer(kotlinx.serialization.serializer<T>()), getValue(name))

    private fun JsonObject.zahlOderNull(name: String): Int? = (this[name] as? JsonPrimitive)?.intOrNull

    /** Teil 24, Y-c: die Marke einer Veranstaltung der Vertretenen ("Kai (Warteliste), Lina"). */
    @TestFactory
    fun eventFuerText() = Golden.pruefen("eventFuerText") { input ->
        val fuer = input.getValue("fuer").jsonArray.map { it.jsonObject.text("vorname")!! to it.jsonObject.text("stand") }
        JsonPrimitive(Startseite.eventFuerText(fuer))
    }

    @TestFactory
    fun upcomingBookings() = Golden.pruefen("upcomingBookings") { input ->
        val termine = Startseite.upcomingBookings(input.liste<Termin>("termine"), input.zeitpunkt("now"))
        Golden.json.encodeToJsonElement(termine)
    }

    @Serializable
    data class KreisEingabe(val id: String, override val beginn: String, override val ende: String) : Zeitraum

    @Serializable
    data class Person(val id: String, val vorname: String, val selbst: Boolean)

    @Serializable
    data class Liste(val person: Person, val termine: List<KreisEingabe>)

    private fun Person.kern() = TerminPerson(id, vorname, selbst)

    private fun TerminPerson.json() = Golden.json.encodeToJsonElement(Person(id, vorname, selbst))

    /** Wie im Kern: der Termin mit person und auch daneben ({ ...t, person, auch }). */
    @TestFactory
    fun termineImKreis() = Golden.pruefen("termineImKreis") { input ->
        val listen = input.liste<Liste>("listen").map { it.person.kern() to it.termine }
        val ergebnis = Startseite.termineImKreis(listen, { it.id }, input.zeitpunkt("now"))
        JsonArray(
            ergebnis.map { k ->
                JsonObject(
                    Golden.json.encodeToJsonElement(k.termin).jsonObject +
                        mapOf("person" to k.person.json(), "auch" to JsonArray(k.auch.map { it.json() })),
                )
            },
        )
    }

    @TestFactory
    fun terminNamen() = Golden.pruefen("terminNamen") { input ->
        val t = input.getValue("t").jsonObject
        val person = Golden.json.decodeFromJsonElement<Person>(t.getValue("person")).kern()
        val auch = Golden.json.decodeFromJsonElement<List<Person>>(t.getValue("auch")).map { it.kern() }
        Startseite.terminNamen(person, auch)?.let(::JsonPrimitive)
    }

    @TestFactory
    fun canStartAt() = Golden.pruefen("canStartAt") { input ->
        JsonPrimitive(
            Belegung.canStartAt(
                day = input.text("day")!!,
                courtId = input.text("courtId")!!,
                minute = input.zahl("minute"),
                durationMinutes = input.zahl("durationMinutes"),
                closingMinutes = input.zahl("closingMinutes"),
                occupied = input.liste<Slot>("occupied"),
                leadDays = input.zahlOderNull("leadDays"),
                now = input.zeitpunkt("now"),
            ),
        )
    }

    @TestFactory
    fun freeCourtsNow() = Golden.pruefen("freeCourtsNow") { input ->
        val fenster = Belegung.freeCourtsNow(
            day = input.text("day")!!,
            courtIds = (input.getValue("courtIds") as JsonArray).map { it.jsonPrimitive.content },
            openingMinutes = input.zahl("openingMinutes"),
            closingMinutes = input.zahl("closingMinutes"),
            slotMinutes = input.zahl("slotMinutes"),
            durationMinutes = input.zahl("durationMinutes"),
            occupied = input.liste<Slot>("occupied"),
            leadDays = input.zahlOderNull("leadDays"),
            now = input.zeitpunkt("now"),
        )
        Golden.json.encodeToJsonElement(fenster.map { Fenster(it.courtId, it.fromMinute, it.untilMinute) })
    }

    @TestFactory
    fun occupancyKind() = Golden.pruefen("occupancyKind") { input ->
        val b = Golden.json.decodeFromJsonElement<Merkmale>(input.getValue("b"))
        JsonPrimitive(Startseite.occupancyKind(b).wert)
    }

    @TestFactory
    fun sumOpenDrinks() = Golden.pruefen("sumOpenDrinks") { input ->
        JsonPrimitive(Startseite.sumOpenDrinks(input.liste<Kauf>("kaeufe")))
    }

    @TestFactory
    fun formatCents() = Golden.pruefen("formatCents") { input ->
        JsonPrimitive(Geld.formatCents(input.zahl("cents")))
    }
}
