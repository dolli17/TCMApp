package de.tcmuckensturm.app.bildschirme

import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.text.input.TextFieldState
import androidx.compose.runtime.Composable
import androidx.compose.ui.Modifier
import androidx.compose.ui.autofill.ContentType
import androidx.compose.ui.test.junit4.v2.createComposeRule
import androidx.compose.ui.test.onRoot
import androidx.compose.ui.unit.dp
import androidx.test.ext.junit.runners.AndroidJUnit4
import com.github.takahirom.roborazzi.captureRoboImage
import de.tcmuckensturm.app.bildschirme.anmeldung.AnmeldeFeld
import de.tcmuckensturm.app.theme.TcmTheme
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.annotation.Config
import org.robolectric.annotation.GraphicsMode

/**
 * Die Formularzeilen auf einen Blick (docs/design/ios-stil.md, Abschnitt 2):
 * Feldzeile mit und ohne Fehler, Anmeldefeld mit Auge, Datum und Uhrzeit als
 * Kapsel, Menuezeile, Segment, Haken, Schalter, Suche und das Eingabefeld leer,
 * gefuellt, mit Fehler, gesperrt und mehrzeilig.
 */
@RunWith(AndroidJUnit4::class)
@GraphicsMode(GraphicsMode.Mode.NATIVE)
@Config(qualifiers = "w412dp-h1700dp-xxhdpi")
class FormularBildfotoTest {
    @get:Rule val compose = createComposeRule()

    private fun foto(name: String, dunkel: Boolean) {
        compose.setContent { TcmTheme(dunkel = dunkel) { Zeilen() } }
        compose.onRoot().captureRoboImage("../docs/$name.png")
    }

    @Composable
    private fun Zeilen() {
        Column(
            Modifier
                .fillMaxWidth()
                .background(TcmTheme.farben.gruppenGrund)
                .padding(16.dp),
            verticalArrangement = Arrangement.spacedBy(8.dp),
        ) {
            SuchFeld("Suchen", "", {})
            GruppenKopf("Person")
            Gruppe {
                FeldZeile("Vorname", "Nora", {}, erste = true)
                FeldZeile("Nachname", "", {})
                FeldZeile("PLZ", "7037", {}, fehler = "Die PLZ hat fünf Ziffern.")
                DatumZeile("Geburtsdatum", "19.09.1992", {})
                FeldZeile("E-Mail", "nora@tcm.local", {}, gesperrt = true)
            }
            GruppenFuss("Telefon oder Mobil genügt.")
            GruppenKopf("Anmelden")
            Gruppe {
                AnmeldeFeld("E-Mail", TextFieldState("nora@tcm.local"), ContentType.EmailAddress)
                AnmeldeFeld("Passwort", TextFieldState("geheim123"), ContentType.Password, passwort = true)
            }
            GruppenKopf("Wann")
            Gruppe {
                AuswahlZeile("Wochentag", listOf(2 to "Dienstag", 3 to "Mittwoch"), 2, {}, erste = true)
                ZeitZeile("Von", "18:30", {})
                ZeitZeile("Bis", "", {})
            }
            GruppenKopf("Geschlecht")
            Segment(listOf("female" to "weiblich", "male" to "männlich", "diverse" to "divers"), "female") {}
            GruppenKopf("E-Mails zu deinen Buchungen")
            Gruppe {
                HakenZeile("Alle", true, {}, erste = true)
                HakenZeile("Nur Absagen", false, {})
                HakenZeile("Belegt", false, {}, aus = true)
            }
            Gruppe {
                SchalterZeile("Mitspieler gesucht", true, {}, erste = true, beschreibung = "Dein Spiel erscheint unter „Offene Spiele“.")
                SchalterZeile("Erinnerung am Vortag", false, {})
            }
            RahmenFeld("Straße und Hausnummer", "", {})
            RahmenFeld("Verhältnis", "Mutter", {}, hinweis = "z. B. Mutter, Partner")
            RahmenFeld("PLZ", "7037", {}, fehler = "Die PLZ hat fünf Ziffern.")
            RahmenFeld("Mitgliedsnummer", "", {}, gesperrt = true)
            RahmenFeld("Beschreibung (freiwillig)", "", {}, stil = FeldStil.GRAU, zeilen = 4..8)
        }
    }

    @Test
    fun formularHell() = foto("formular-zeilen-hell", dunkel = false)

    @Test
    fun formularDunkel() = foto("formular-zeilen-dunkel", dunkel = true)
}
