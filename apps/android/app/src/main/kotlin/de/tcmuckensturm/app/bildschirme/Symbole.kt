/*
 * Symbole des Entwurfs "hell und luftig", die material-icons-core nicht hat
 *
 * Die iOS-App nimmt SF Symbols (Uhr, Personen, Tasse, Schild …). Hier sind sie
 * als duenne Linien auf 24 x 24 nachgezeichnet, damit keine weitere
 * Abhaengigkeit (material-icons-extended) noetig ist. Gefaerbt wird wie bei
 * jedem Icon ueber `tint`.
 */

package de.tcmuckensturm.app.bildschirme

import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.SolidColor
import androidx.compose.ui.graphics.StrokeCap
import androidx.compose.ui.graphics.StrokeJoin
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.graphics.vector.PathBuilder
import androidx.compose.ui.graphics.vector.path
import androidx.compose.ui.unit.dp

private fun linie(name: String, staerke: Float = 1.7f, pfad: PathBuilder.() -> Unit): ImageVector =
    ImageVector.Builder(name, 24.dp, 24.dp, 24f, 24f)
        .path(
            stroke = SolidColor(Color.Black),
            strokeLineWidth = staerke,
            strokeLineCap = StrokeCap.Round,
            strokeLineJoin = StrokeJoin.Round,
            pathBuilder = pfad,
        ).build()

private fun flaeche(name: String, pfad: PathBuilder.() -> Unit): ImageVector =
    ImageVector.Builder(name, 24.dp, 24.dp, 24f, 24f)
        .path(fill = SolidColor(Color.Black), pathBuilder = pfad).build()

/** Kreis um (x, y) mit Radius r. */
private fun PathBuilder.kreis(x: Float, y: Float, r: Float) {
    moveTo(x, y - r)
    arcTo(r, r, 0f, true, true, x, y + r)
    arcTo(r, r, 0f, true, true, x, y - r)
    close()
}

/** Kopf und Schultern einer Person, Mitte bei x. */
private fun PathBuilder.person(x: Float, kopfY: Float, r: Float, fussY: Float, breite: Float) {
    kreis(x, kopfY, r)
    moveTo(x - breite, fussY)
    curveTo(x - breite, fussY - breite * 0.9f, x - breite * 0.45f, kopfY + r + 2.2f, x, kopfY + r + 2.2f)
    curveTo(x + breite * 0.45f, kopfY + r + 2.2f, x + breite, fussY - breite * 0.9f, x + breite, fussY)
}

object Symbol {
    /** clock */
    val uhr: ImageVector by lazy {
        linie("Uhr") {
            kreis(12f, 12f, 9f)
            moveTo(12f, 7f); lineTo(12f, 12f); lineTo(15.5f, 14f)
        }
    }

    /** person */
    val person: ImageVector by lazy { linie("Person") { person(12f, 8f, 4f, 21f, 7f) } }

    /** person.2 */
    val personen2: ImageVector by lazy {
        linie("Personen2") {
            person(9f, 8.5f, 3.3f, 20f, 6f)
            moveTo(15.2f, 5.4f); arcTo(3.1f, 3.1f, 0f, false, true, 15.2f, 11.6f)
            moveTo(17.2f, 14.2f); curveTo(19.6f, 14.9f, 21f, 17f, 21f, 20f)
        }
    }

    /** person.3 */
    val personen3: ImageVector by lazy {
        linie("Personen3", 1.5f) {
            person(12f, 7.5f, 3f, 19.5f, 5f)
            kreis(5f, 9.5f, 2.2f)
            moveTo(1.5f, 19.5f); curveTo(1.5f, 16.5f, 3f, 14.5f, 5f, 14.5f)
            kreis(19f, 9.5f, 2.2f)
            moveTo(22.5f, 19.5f); curveTo(22.5f, 16.5f, 21f, 14.5f, 19f, 14.5f)
        }
    }

    /** person.badge.plus */
    val personPlus: ImageVector by lazy {
        linie("PersonPlus") {
            person(9.5f, 8f, 3.8f, 20.5f, 6.5f)
            moveTo(19f, 7f); lineTo(19f, 13f)
            moveTo(16f, 10f); lineTo(22f, 10f)
        }
    }

    /** person.badge.minus */
    val personMinus: ImageVector by lazy {
        linie("PersonMinus") {
            person(9.5f, 8f, 3.8f, 20.5f, 6.5f)
            moveTo(16f, 10f); lineTo(22f, 10f)
        }
    }

    /** shield */
    val schild: ImageVector by lazy {
        linie("Schild") {
            moveTo(12f, 3f); lineTo(19.5f, 6f); lineTo(19.5f, 11.5f)
            curveTo(19.5f, 16f, 16.3f, 19.4f, 12f, 21f)
            curveTo(7.7f, 19.4f, 4.5f, 16f, 4.5f, 11.5f); lineTo(4.5f, 6f); close()
        }
    }

    /** cup.and.saucer */
    val tasse: ImageVector by lazy {
        linie("Tasse") {
            moveTo(5f, 7f); lineTo(16f, 7f); lineTo(16f, 12f)
            curveTo(16f, 15f, 13.8f, 17f, 11f, 17f); lineTo(10f, 17f)
            curveTo(7.2f, 17f, 5f, 15f, 5f, 12f); close()
            moveTo(16f, 8.5f); lineTo(17.5f, 8.5f)
            curveTo(19f, 8.5f, 20f, 9.5f, 20f, 11f); curveTo(20f, 12.5f, 19f, 13.5f, 17.5f, 13.5f); lineTo(16f, 13.5f)
            moveTo(3.5f, 20f); lineTo(17.5f, 20f)
        }
    }

    /** wineglass */
    val glas: ImageVector by lazy {
        linie("Glas") {
            moveTo(7f, 3f); lineTo(17f, 3f); lineTo(17f, 7.5f)
            curveTo(17f, 10.3f, 14.8f, 12.5f, 12f, 12.5f)
            curveTo(9.2f, 12.5f, 7f, 10.3f, 7f, 7.5f); close()
            moveTo(12f, 12.5f); lineTo(12f, 20.5f)
            moveTo(8.5f, 20.5f); lineTo(15.5f, 20.5f)
        }
    }

    /** Flasche (Wasser, Schorle) */
    val flasche: ImageVector by lazy {
        linie("Flasche") {
            moveTo(10f, 2.5f); lineTo(14f, 2.5f)
            moveTo(10.5f, 2.5f); lineTo(10.5f, 6f)
            curveTo(8.5f, 7f, 7.5f, 8.5f, 7.5f, 10.5f); lineTo(7.5f, 20f)
            curveTo(7.5f, 20.8f, 8.2f, 21.5f, 9f, 21.5f); lineTo(15f, 21.5f)
            curveTo(15.8f, 21.5f, 16.5f, 20.8f, 16.5f, 20f); lineTo(16.5f, 10.5f)
            curveTo(16.5f, 8.5f, 15.5f, 7f, 13.5f, 6f); lineTo(13.5f, 2.5f)
            moveTo(7.5f, 12f); lineTo(16.5f, 12f)
            moveTo(7.5f, 17f); lineTo(16.5f, 17f)
        }
    }

    /** fork.knife */
    val besteck: ImageVector by lazy {
        linie("Besteck") {
            moveTo(7f, 3f); lineTo(7f, 21f)
            moveTo(4.5f, 3f); lineTo(4.5f, 8f); curveTo(4.5f, 9.4f, 5.6f, 10.5f, 7f, 10.5f)
            curveTo(8.4f, 10.5f, 9.5f, 9.4f, 9.5f, 8f); lineTo(9.5f, 3f)
            moveTo(17.5f, 21f); lineTo(17.5f, 3f)
            curveTo(15.5f, 4f, 14.5f, 7f, 14.5f, 10.5f); lineTo(14.5f, 13.5f); lineTo(17.5f, 13.5f)
        }
    }

    /** sportscourt */
    val platz: ImageVector by lazy {
        linie("Platz", 1.5f) {
            moveTo(3f, 5.5f); lineTo(21f, 5.5f); lineTo(21f, 18.5f); lineTo(3f, 18.5f); close()
            moveTo(12f, 5.5f); lineTo(12f, 18.5f)
            moveTo(6.5f, 8.5f); lineTo(17.5f, 8.5f); lineTo(17.5f, 15.5f); lineTo(6.5f, 15.5f); close()
            moveTo(6.5f, 12f); lineTo(17.5f, 12f)
        }
    }

    /** tennisball */
    val tennisball: ImageVector by lazy {
        linie("Tennisball") {
            kreis(12f, 12f, 9f)
            moveTo(5.6f, 5.6f); curveTo(9.2f, 9.2f, 9.2f, 14.8f, 5.6f, 18.4f)
            moveTo(18.4f, 5.6f); curveTo(14.8f, 9.2f, 14.8f, 14.8f, 18.4f, 18.4f)
        }
    }

    /** envelope */
    val brief: ImageVector by lazy {
        linie("Brief") {
            moveTo(3f, 6f); lineTo(21f, 6f); lineTo(21f, 18f); lineTo(3f, 18f); close()
            moveTo(3.5f, 6.5f); lineTo(12f, 13f); lineTo(20.5f, 6.5f)
        }
    }

    /** paperplane */
    val papierflieger: ImageVector by lazy {
        linie("Papierflieger") {
            moveTo(21f, 3f); lineTo(3f, 10.5f); lineTo(10f, 13.5f); lineTo(13f, 21f); close()
            moveTo(10f, 13.5f); lineTo(21f, 3f)
        }
    }

    /** rectangle.portrait.and.arrow.right */
    val abmelden: ImageVector by lazy {
        linie("Abmelden") {
            moveTo(14f, 4f); lineTo(5f, 4f); lineTo(5f, 20f); lineTo(14f, 20f)
            moveTo(10f, 12f); lineTo(21f, 12f)
            moveTo(17.5f, 8.5f); lineTo(21f, 12f); lineTo(17.5f, 15.5f)
        }
    }

    /** arrow.up.right.square */
    val extern: ImageVector by lazy {
        linie("Extern") {
            moveTo(18f, 13.5f); lineTo(18f, 19f); lineTo(5f, 19f); lineTo(5f, 6f); lineTo(10.5f, 6f)
            moveTo(14f, 4f); lineTo(20f, 4f); lineTo(20f, 10f)
            moveTo(20f, 4f); lineTo(11f, 13f)
        }
    }

    /** square.grid.2x2 */
    val raster: ImageVector by lazy {
        linie("Raster") {
            moveTo(4f, 4f); lineTo(10.5f, 4f); lineTo(10.5f, 10.5f); lineTo(4f, 10.5f); close()
            moveTo(13.5f, 4f); lineTo(20f, 4f); lineTo(20f, 10.5f); lineTo(13.5f, 10.5f); close()
            moveTo(4f, 13.5f); lineTo(10.5f, 13.5f); lineTo(10.5f, 20f); lineTo(4f, 20f); close()
            moveTo(13.5f, 13.5f); lineTo(20f, 13.5f); lineTo(20f, 20f); lineTo(13.5f, 20f); close()
        }
    }

    /** arrow.left.arrow.right */
    val tauschen: ImageVector by lazy {
        linie("Tauschen") {
            moveTo(4f, 8f); lineTo(20f, 8f); moveTo(16.5f, 4.5f); lineTo(20f, 8f); lineTo(16.5f, 11.5f)
            moveTo(20f, 16f); lineTo(4f, 16f); moveTo(7.5f, 12.5f); lineTo(4f, 16f); lineTo(7.5f, 19.5f)
        }
    }

    /** repeat */
    val wiederholen: ImageVector by lazy {
        linie("Wiederholen") {
            moveTo(4f, 11f); lineTo(4f, 9f); curveTo(4f, 7.3f, 5.3f, 6f, 7f, 6f); lineTo(19f, 6f)
            moveTo(16f, 3f); lineTo(19f, 6f); lineTo(16f, 9f)
            moveTo(20f, 13f); lineTo(20f, 15f); curveTo(20f, 16.7f, 18.7f, 18f, 17f, 18f); lineTo(5f, 18f)
            moveTo(8f, 21f); lineTo(5f, 18f); lineTo(8f, 15f)
        }
    }

    /** wrench.and.screwdriver */
    val werkzeug: ImageVector by lazy {
        linie("Werkzeug") {
            moveTo(14.5f, 6.5f); curveTo(14.5f, 4.6f, 16.1f, 3f, 18f, 3f); lineTo(18.6f, 3.1f); lineTo(16.5f, 5.2f)
            lineTo(17f, 7f); lineTo(18.8f, 7.5f); lineTo(20.9f, 5.4f); lineTo(21f, 6f)
            curveTo(21f, 7.9f, 19.4f, 9.5f, 17.5f, 9.5f); lineTo(16.6f, 9.4f); lineTo(6f, 20f)
            curveTo(5.4f, 20.6f, 4.4f, 20.6f, 3.9f, 20f); curveTo(3.4f, 19.5f, 3.4f, 18.6f, 4f, 18f); lineTo(14.6f, 7.4f); close()
        }
    }

    /** eurosign */
    val euro: ImageVector by lazy {
        linie("Euro") {
            moveTo(17.5f, 6f); curveTo(16.3f, 4.7f, 14.7f, 4f, 13f, 4f); curveTo(9.1f, 4f, 6.5f, 7.6f, 6.5f, 12f)
            curveTo(6.5f, 16.4f, 9.1f, 20f, 13f, 20f); curveTo(14.7f, 20f, 16.3f, 19.3f, 17.5f, 18f)
            moveTo(4f, 10f); lineTo(13f, 10f); moveTo(4f, 14f); lineTo(13f, 14f)
        }
    }

    /** bell */
    val glocke: ImageVector by lazy {
        linie("Glocke") {
            moveTo(6f, 16.5f); lineTo(6f, 10.5f); curveTo(6f, 7.2f, 8.7f, 4.5f, 12f, 4.5f)
            curveTo(15.3f, 4.5f, 18f, 7.2f, 18f, 10.5f); lineTo(18f, 16.5f); lineTo(19.5f, 18f); lineTo(4.5f, 18f); close()
            moveTo(10f, 20.5f); curveTo(10.4f, 21.3f, 11.1f, 21.7f, 12f, 21.7f); curveTo(12.9f, 21.7f, 13.6f, 21.3f, 14f, 20.5f)
            moveTo(12f, 2.5f); lineTo(12f, 4.5f)
        }
    }

    /** gearshape */
    val zahnrad: ImageVector by lazy {
        linie("Zahnrad", 1.6f) {
            kreis(12f, 12f, 3f)
            // Acht Zaehne als Kranz
            for (i in 0 until 8) {
                val w = Math.toRadians(i * 45.0)
                val c = Math.cos(w).toFloat()
                val s = Math.sin(w).toFloat()
                moveTo(12f + c * 6.2f, 12f + s * 6.2f); lineTo(12f + c * 8.8f, 12f + s * 8.8f)
            }
            kreis(12f, 12f, 6.2f)
        }
    }

    /** pencil */
    val stift: ImageVector by lazy {
        linie("Stift") {
            moveTo(15f, 5f); lineTo(19f, 9f); lineTo(8.5f, 19.5f); lineTo(4f, 20f); lineTo(4.5f, 15.5f); close()
            moveTo(13f, 7f); lineTo(17f, 11f)
        }
    }

    /** Ausrufezeichen im Kreis, gefuellt (exclamationmark.circle.fill) */
    val achtung: ImageVector by lazy {
        flaeche("Achtung") {
            kreis(12f, 12f, 10f)
        }
    }

    /** hourglass */
    val sanduhr: ImageVector by lazy {
        linie("Sanduhr") {
            moveTo(6f, 3.5f); lineTo(18f, 3.5f); moveTo(6f, 20.5f); lineTo(18f, 20.5f)
            moveTo(7.5f, 3.5f); curveTo(7.5f, 8f, 12f, 9.5f, 12f, 12f); curveTo(12f, 14.5f, 7.5f, 16f, 7.5f, 20.5f)
            moveTo(16.5f, 3.5f); curveTo(16.5f, 8f, 12f, 9.5f, 12f, 12f); curveTo(12f, 14.5f, 16.5f, 16f, 16.5f, 20.5f)
        }
    }

    /** calendar */
    val kalender: ImageVector by lazy {
        linie("Kalender") {
            moveTo(5.5f, 5f); lineTo(18.5f, 5f); curveTo(19.6f, 5f, 20.5f, 5.9f, 20.5f, 7f); lineTo(20.5f, 18.5f)
            curveTo(20.5f, 19.6f, 19.6f, 20.5f, 18.5f, 20.5f); lineTo(5.5f, 20.5f); curveTo(4.4f, 20.5f, 3.5f, 19.6f, 3.5f, 18.5f)
            lineTo(3.5f, 7f); curveTo(3.5f, 5.9f, 4.4f, 5f, 5.5f, 5f); close()
            moveTo(3.5f, 9.5f); lineTo(20.5f, 9.5f); moveTo(8f, 3f); lineTo(8f, 6.5f); moveTo(16f, 3f); lineTo(16f, 6.5f)
        }
    }

    /** square.and.arrow.up */
    val teilen: ImageVector by lazy {
        linie("Teilen") {
            moveTo(12f, 3f); lineTo(12f, 14.5f); moveTo(8f, 7f); lineTo(12f, 3f); lineTo(16f, 7f)
            moveTo(8.5f, 10f); lineTo(6.5f, 10f); curveTo(5.4f, 10f, 4.5f, 10.9f, 4.5f, 12f); lineTo(4.5f, 19f)
            curveTo(4.5f, 20.1f, 5.4f, 21f, 6.5f, 21f); lineTo(17.5f, 21f); curveTo(18.6f, 21f, 19.5f, 20.1f, 19.5f, 19f)
            lineTo(19.5f, 12f); curveTo(19.5f, 10.9f, 18.6f, 10f, 17.5f, 10f); lineTo(15.5f, 10f)
        }
    }

    /** mappin */
    val ort: ImageVector by lazy {
        linie("Ort") {
            kreis(12f, 8f, 3.5f)
            moveTo(12f, 11.5f); lineTo(12f, 21f)
        }
    }

    /** Der Umriss des Herzens (heart), wie im Entwurf der Ideen. */
    private fun PathBuilder.herzPfad() {
        moveTo(12f, 20.6f); lineTo(10.7f, 19.4f)
        curveTo(5.9f, 15.1f, 3f, 12.4f, 3f, 8.9f)
        curveTo(3f, 6.1f, 5.2f, 4f, 7.9f, 4f)
        curveTo(9.5f, 4f, 11f, 4.8f, 12f, 6f)
        curveTo(13f, 4.8f, 14.5f, 4f, 16.1f, 4f)
        curveTo(18.8f, 4f, 21f, 6.1f, 21f, 8.9f)
        curveTo(21f, 12.4f, 18.1f, 15.1f, 13.3f, 19.4f)
        close()
    }

    /** heart: keine eigene Stimme */
    val herz: ImageVector by lazy { linie("Herz", 1.8f) { herzPfad() } }

    /** heart.fill: die eigene Stimme */
    val herzVoll: ImageVector by lazy { flaeche("Herz gefuellt") { herzPfad() } }

    /** lightbulb: Ideen */
    val gluehbirne: ImageVector by lazy {
        linie("Glühbirne") {
            moveTo(9f, 18f); lineTo(15f, 18f); moveTo(10f, 21f); lineTo(14f, 21f)
            moveTo(9f, 15f); curveTo(7.2f, 13.8f, 6f, 11.8f, 6f, 9.5f)
            curveTo(6f, 6.2f, 8.7f, 3.5f, 12f, 3.5f)
            curveTo(15.3f, 3.5f, 18f, 6.2f, 18f, 9.5f)
            curveTo(18f, 11.8f, 16.8f, 13.8f, 15f, 15f)
            lineTo(15f, 18f); moveTo(9f, 15f); lineTo(9f, 18f)
        }
    }

    /** ladybug: Fehler melden */
    val kaefer: ImageVector by lazy {
        linie("Käfer") {
            moveTo(12f, 7f); curveTo(15.3f, 7f, 17.5f, 9.7f, 17.5f, 13.5f)
            curveTo(17.5f, 17.3f, 15.3f, 20.5f, 12f, 20.5f)
            curveTo(8.7f, 20.5f, 6.5f, 17.3f, 6.5f, 13.5f)
            curveTo(6.5f, 9.7f, 8.7f, 7f, 12f, 7f); close()
            moveTo(9f, 7.8f); curveTo(9f, 5.6f, 10.3f, 4f, 12f, 4f); curveTo(13.7f, 4f, 15f, 5.6f, 15f, 7.8f)
            moveTo(12f, 7f); lineTo(12f, 20.5f)
            moveTo(6.6f, 12f); lineTo(3.5f, 11f); moveTo(17.4f, 12f); lineTo(20.5f, 11f)
            moveTo(6.8f, 16f); lineTo(4f, 17.5f); moveTo(17.2f, 16f); lineTo(20f, 17.5f)
            moveTo(10f, 4.5f); lineTo(8.5f, 2.5f); moveTo(14f, 4.5f); lineTo(15.5f, 2.5f)
        }
    }
}
