# Bewegung: Knöpfe und Eingabefelder

Gilt für Web, iOS und Android. Entschieden von Lucas am 25.12.2026 an einer anklickbaren
Vorschau (Branch `chore/bewegung-vorschau`). Farben, Kapseln, Kästen, Schriften und Maße
im Ruhezustand bleiben, wie sie sind; hier geht es nur um Bewegung und Rückmeldung.

**Leitidee:** Der Knopf bleibt gedrückt, bis die Sache erledigt ist. Er taucht ein, der
Balken füllt ihn, er zeigt das Ergebnis und geht danach in seine Ausgangsform zurück.

Werte in CSS-Pixeln, iOS-Punkten und Android-dp. Kurven:

| Name | Kurve | Wofür |
|---|---|---|
| weich | `cubic-bezier(.2, .8, .2, 1)` | Standard, im Web `--ease-weich` |
| schwung | `cubic-bezier(.65, 0, .25, 1)` | Zusammenziehen, Zurücklaufen |
| feder | rund 9 % Überschwingen, 420 ms (iOS etwa `.spring(duration: 0.42, bounce: 0.3)`) | Zurückspringen |

## 1. Eingabefelder

| Zustand | Darstellung |
|---|---|
| Leer, nicht aktiv | Der Feldname steht groß (Schriftgröße der Eingabe) in `muted` mittig im Kasten. Kein zweites, kleines Etikett. |
| Antippen | Der Name gleitet in 200 ms (weich) klein nach oben und wird `blueInk`. Rand `blue` in 160 ms, Ring 3 in `blueSoft` in 200 ms. Der Cursor steht sofort, Tippen geht ab dem ersten Moment. |
| Mit Inhalt | Name klein oben in `muted` bzw. `ink2`, Wert darunter. |
| Leer verlassen | Der Name gleitet in 200 ms zurück. |
| Vorbelegt, Autofill, Passwortmanager | Name sofort klein oben, ohne Bewegung beim Laden. |
| Fehler | Bestehender roter Rand, Grund unter dem Feld in `redInk`, bleibt bis zur Korrektur. |
| Gesperrt | Wie heute (neutral, Schloss), Name klein oben. |

- Die Höhe des Kastens ändert sich dabei nie. Nichts daneben oder darunter bewegt sich.
- **Beispiele und Hinweise** stehen nicht mehr als Platzhalter im Feld. Wiederholt der alte
  Platzhalter nur den Namen, entfällt er. Trägt er etwas bei (Format, „freiwillig“, was bei
  leerem Feld passiert), wird er zum dauerhaften Hinweis unter dem Feld. Jede Stelle einzeln
  entscheiden; Texte nach `docs/begriffe.md`.
- **Ausnahmen:** Auswahl, Datum und Uhrzeit zeigen immer einen Wert, ihr Name bleibt klein
  oben. Suchfelder behalten Lupe und Platzhalter; er blendet beim Antippen in 120 ms aus.
  Formularzeilen mit Etikett links (iOS `FormFeld`, Android `FormZeile`) behalten es; nur ihr
  Platzhalter blendet aus. Der Kiosk bleibt, wie er ist.
- Vorlesefunktion: Name genau einmal, dann Wert, Hinweis und Fehler. Animiert wird nur die
  Darstellung; Eingabefeld, `autocomplete`/Inhaltstyp, Passwortfeld und Auge bleiben echt.

## 2. Drücken und Neigen

| Moment | Verhalten |
|---|---|
| Drücken | In 80 ms 2 tiefer, insgesamt 4 schmaler (feste Punkte, nicht Prozent, sonst schrumpfen breite Knöpfe zu stark), Schatten nach innen (`0 2px 5px`, 28 %, auf hellen Flächen 16 %). Kleine Knöpfe 1 tiefer. |
| Loslassen oder Abbrechen | Mit feder zurück. |
| Maus darüber (nur Web, nur echte Maus) | Der Knopf wandert bis 3 waagerecht und 2 senkrecht zum Zeiger und neigt sich bis 6° (Perspektive 500), breite Knöpfe um die Hochachse entsprechend weniger. Er läuft dem Zeiger weich nach (Zeitkonstante 70 ms) und bekommt einen leichten Schatten. |
| Haptik (Apps) | Leichter Impuls beim Drücken von Haupt- und Zweitknöpfen. Erfolg und Fehler je einmal mit der Haptik des Systems, nie doppelt mit einer schon vorhandenen. |

- Kleine Knöpfe in Zeilen und rote Knöpfe tauchen nur ein, sie neigen sich nicht.
- **Die Trefferfläche schrumpft nie mit.** Sonst geht ein Klick am Rand verloren, weil der
  Knopf unter dem Zeiger wegrutscht (bis zu dieser Änderung im Web so, äußere rund 5 px).
- Gesperrte Knöpfe bewegen sich nicht. Wer scrollt und dabei einen Knopf streift, löst nichts aus.

## 3. Laden und Ergebnis

**Laden.** Der Knopf bleibt unten (1,5 tief) und ist sofort gegen einen zweiten Tipp gesperrt.
Ab 300 ms wird sein Grund dunkler (`blue` mit 30 % Schwarz), und die normale Knopffarbe füllt
ihn von links: Anteil `0,04 + 0,88 · (1 − e^(−t / 1,4 s))`. Die Beschriftung bleibt stehen.
Kommt die Antwort vorher, erscheint kein Balken. Keine Prozentzahl, denn der Fortschritt ist
geschätzt. Ist die Antwort da, läuft der Balken in 180 ms voll.

**Erfolg.** Nur wenn man auf der Seite bleibt:

1. Der Knopf zieht sich in 340 ms (schwung) zum Kreis zusammen und wird `greenSatt`.
2. Der Haken zeichnet sich in 240 ms, der Kreis federt kurz (0,94 → 1).
3. Der Kreis öffnet sich in 440 ms zur Kapsel mit kurzem Text („Gespeichert“, „Gebucht“).
4. Sie steht 1,5 s. Ab hier nimmt der Knopf wieder Tipps an.
5. In 480 ms (feder) zurück in die Ausgangsform mit der alten Beschriftung.

**Fehler.** Der Balken bleibt stehen, der Knopf zieht sich zum roten Kreis mit „!“ zusammen und
öffnet sich zur Karte (`red` 11 % auf `surf`, Radius 20) mit Grund in `redInk` und „Erneut
versuchen“. Sie bleibt, bis man es erneut versucht oder die Seite verlässt. Kein Schütteln.

- **Genau eine Rückmeldung je Aktion.** Schließt sich das Blatt, wechselt die Seite, hat der
  Ablauf eine eigene Bestätigung oder gibt es „Rückgängig“, bleibt es beim vorhandenen Toast
  bzw. dieser Ansicht, sofort und ohne Kapsel. Die Bewegung hält die App nie auf.
- Fehler an einem bestimmten Feld stehen am Feld, nicht in der Karte.
- Rote Aktionen zeigen dieselbe Kapsel, aber ohne Nachfedern.

## 4. Nichts springt: Platz im Layout

Wird nach der Abnahme an nachgebauten Seiten ergänzt, bevor Abschnitt 3 umgesetzt wird.

## 5. Zugänglichkeit

- **Bewegung reduzieren:** keine Neigung, kein Eintauchen, kein Zusammenziehen, kein Gleiten.
  Zustände wechseln mit Überblenden (120 ms), der Balken wächst ohne Übergang weiter.
- **Große Schrift:** Kasten, Knopf und Karte wachsen mit, nichts wird abgeschnitten.
- Kontrast mindestens 4,5 : 1 für Text und 3 : 1 für Ränder; Tippziel mindestens 44, Android 48.
- Laden, Erfolg und Fehler werden je einmal vorgelesen. Der Fokus bleibt am Knopf bzw. geht auf
  „Erneut versuchen“, das an derselben Stelle sitzt.
