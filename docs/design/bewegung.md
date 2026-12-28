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
  entscheiden; Texte nach `docs/begriffe.md`. Beispiele beginnen mit „z. B.“ und lauten auf
  allen Plattformen gleich (LK: „z. B. 18,5“, Verhältnis: „z. B. Mutter, Partner“).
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

**Laden.** Nur der ausgelöste Knopf bleibt unten (1,5 tief) und ist sofort gegen einen zweiten Tipp
gesperrt. Die Beschriftung bleibt stehen. Ab 300 ms füllt ihn seine normale Farbe von links:
Anteil `0,04 + 0,88 · (1 − e^(−t / 1,4 s))`, `t` seit Erscheinen des Balkens. Keine Prozentzahl,
denn der Fortschritt ist geschätzt.

- Gefüllte Knöpfe bekommen als Grund ihre Farbe mit 30 % Schwarz. Bei getönten Knöpfen läuft eine
  Füllung mit 8 % der Schriftfarbe über den bisherigen Grund (sonst reicht der Kontrast nicht).
  Reine Text- und Symbolknöpfe behalten ihren Ladehinweis.
- Kommt die Antwort vorher, entfällt der Balken. Wartet der Knopf danach noch auf die nächste
  Ansicht (Anmelden, bis die Rechte da sind), erscheint er trotzdem ab 300 ms und bleibt bis zum
  Wechsel. Nur bei Erfolg läuft ein schon sichtbarer Balken in 180 ms voll.
- Die alte Beschriftung blendet in 80 ms aus. Die neue blendet in 120 ms ein, sobald sie ganz
  hineinpasst; Wortteile sind nie zu sehen.

**Erfolg.** Bleibt derselbe Knopf mit derselben Aufgabe stehen:

1. In 340 ms (schwung) zum Kreis in `greenSatt`.
2. Der Haken zeichnet sich in 240 ms, der Kreis federt kurz (0,94 → 1).
3. In 440 ms (weich) zur Kapsel mit kurzem Text („Gespeichert“, „Gebucht“).
4. Sie steht 1,5 s. Ab hier nimmt der Knopf wieder Tipps an, sofern die Aktion noch möglich ist.
   Ein neuer Tipp beendet die Bewegung sofort.
5. In 480 ms (feder) zurück zur Ausgangsform. Rote Aktionen ohne Nachfedern (weich).

**Erfolg, und danach geht es weiter** (entschieden von Lucas am 26.12.2026). Schließt sich das
Blatt, wechselt die Ansicht oder weicht der Knopf einer Marke oder einer anderen Aktion, zeigt er
nur den grünen Kreis mit Haken (Schritte 1 und 2), ohne Kapsel und Text. Rote Aktionen ohne Federn.

- 580 ms vom bestätigten Erfolg bis zum Beginn des Wechsels. Nur ein schon sichtbarer Balken läuft
  in den ersten 180 ms davon voll. Bei „Bewegung reduzieren“ in 120 ms zum fertigen Kreis mit Haken
  überblenden und bis zum Wechsel stehen lassen.
- Sofort nachladen. Inhalt, Knopfname und Platz bleiben bis zum Wechsel erhalten, Eingaben und
  weitere Aktionen sind gesperrt. Schließen, Wegwischen und Zurück gehen sofort, ohne Rückfrage.
  Damit entfällt der geplante Wechsel, auch wenn dasselbe Blatt erneut aufgeht.
- Nach Drehen, Neuaufbau oder Rückkehr den noch offenen Wechsel sofort abschließen. Nach Prozessende
  den Stand neu laden, nie erneut senden.
- Im Onboarding nur bei „Mandat erteilen“ samt Freischaltung und beim letzten Speichern. Ohne Haken
  geht es weiter bei Zwischenschritten, reiner Navigation, Anmeldung am Konto, kleinen Knöpfen in
  Zeilen und im Kopf, Textknöpfen und am Kiosk.
- Die Seite dahinter meldet nur, was der Haken nicht sagt (Platz und Zeit), oder ersetzt einen
  verpassten Haken. Eine reine Wiederholung („Gespeichert.“) entfällt. Vorgelesen wird das Ergebnis
  einmal, von der Seite dahinter. Haptik einmal mit dem Haken, sonst wie bisher.

**Fehler.** Der Balken hält an. In 220 ms (schwung) zum roten Kreis mit „!“, dann ohne Pause in
320 ms (weich) zurück zum Knopf. Gleichzeitig klappt der Grund in `redInk` auf. Kein Schütteln.

- Wo man sicher wiederholen kann, heißt der Knopf „Erneut versuchen“, schmal „Noch einmal“. Bei
  gefährlichen Aktionen (löschen, kündigen, verdrängen, einziehen) bleibt der konkrete Name. Fehlt
  nur die Antwort, kann die Aktion trotzdem angekommen sein: Dann sagt die App, was zuerst zu
  prüfen ist, und lädt nicht zum Wiederholen ein.
- **Ohne Antwort vom Server entscheidet die Folge einer Wiederholung.** Ob die Anfrage noch
  ankam, weiß die App nicht. Dasselbe gilt, wenn nur antwortet, was vor dem Server steht: ein
  Gateway (408, 502–504, 520–530, 544) oder eine Seite statt JSON, gleich mit welchem Status.
  „Erneut versuchen“ heißt der Knopf, wenn danach derselbe Stand gilt: Anmelden, Profil
  speichern, Suche ändern, Mitspieler speichern, Veranstaltungsanmeldung senden und ändern,
  Serienvorschau. Sonst bleibt der Name, und der Grund sagt, was zuerst zu prüfen ist:
  beim Passwortlink das Postfach, beim neuen Passwort die Anmeldung damit. Bei zu vielen
  Versuchen (429) heißt es beim Anmelden erst warten, auch von einem Gateway: Der Name bleibt.
- Sagt der Server ausdrücklich nein, bleiben Name und Text des Ablaufs.
- Bei einem neuen Versuch bleibt der Platz des Grundes erhalten. Ein weiterer Fehler ersetzt den
  bisherigen. Bei Erfolg, einer zugehörigen Änderung oder beim Verlassen verschwindet er.
- Feldfehler stehen am Feld. Eine bestehende Fehlerzeile wird aktualisiert, keine zweite Karte.

**Genau eine Rückmeldung je Ergebnis.** Eigene Bestätigungsseiten, Teilfehler, „Rückgängig“,
Rückfragen und abweichende Ergebnisse (Warteliste statt Zusage) kommen sofort, ohne Kreis oder Kapsel.

Die Antwort gehört zum ausgelösten Vorgang. Eine gemeinsame Sperre ist kein Ergebnis. Neuaufbau,
Drehen und erneutes Anzeigen spielen weder Bewegung noch Ansage noch Haptik ein zweites Mal ab.
Jeder neue Versuch zählt für sich.

## 4. Nichts springt: Platz im Layout

Vorlage: `designpruefung/bewegung/seiten.html` auf `chore/bewegung-vorschau`.

**Der Knopf behält seinen Platz im eigenen Block.** Breite, Höhe und Trefferfläche bleiben während
der Bewegung erhalten. Nur seine sichtbare Form verändert sich. Erfolg braucht keinen zusätzlichen
Platz, nur der Fehlergrund.

| Wo der Knopf sitzt | Grund | Was sich verschiebt |
|---|---|---|
| Formular, Detailspalte oder mitscrollendes Blatt | darunter | Nur der folgende Inhalt desselben Bereichs gleitet nach unten. |
| Feste oder haftende Leiste unten | darüber | Die Leiste wächst nach oben. Der Scrollbereich wird entsprechend kürzer. |
| Mehrere Knöpfe neben- oder untereinander | einmal über die Breite der Gruppe | Wie Formular oder Leiste. Nur der ausgelöste Knopf bewegt sich. |
| Listenzeile oder Eingabe mit Knopf daneben | unten über die ganze Zeile, ohne zusätzliche Karte | Die folgenden Zeilen gleiten nach unten. |
| Kleine Tabellen-, Kopf-, Menü- und Symbolknöpfe | vorhandene Meldung der aktiven Ansicht, ohne Karte | Nichts. |
| Rückfrage | im offenen Dialog über der Knopfgruppe | Der Dialog darf als Ganzes mitwachsen. |

Es zählt die tatsächliche Anordnung: Sitzt ein Knopf nur auf schmalen Fenstern in einer haftenden
Leiste, gilt dort die Leiste und sonst das Formular.

- In Listen zur rechten Kante zusammenziehen, sonst zur Mitte. Reicht die Breite nicht, entfällt
  zuerst das Wiederholsymbol, dann bleibt der ursprüngliche Knopfname. Für einen schmalen Erfolg
  genügt der Haken.
- Die Karte (`red` 11 % auf `surf`) liegt hinter der Gruppe und nimmt selbst keinen Platz ein. Sie
  ragt höchstens 8 in den freien Abstand hinein (Radius = Knopfradius + Überstand) und verdeckt
  weder Nachbarn noch Fokusring.
- Aufklappen in 320 ms (weich), Zuklappen in 200 ms (schwung). Karte, Grund und folgender Inhalt
  bewegen sich gemeinsam. Ein anderer Grund gleitet direkt zur neuen Höhe.
- Maßgeblich ist der sichtbare Bereich über Tastatur und Systemleisten. Das aktive Feld und die
  letzte Zeile bleiben erreichbar. Reicht der Platz neben der Leiste nicht mehr für ein Feld,
  scrollt die Leiste mit. Ein Fehler wechselt keine Größenstufe des Blatts.
- War man am Ende, bleibt das Ende sichtbar. Sonst nur bei noch sichtbarem Knopf den eigenen
  Scrollbereich einmal so wenig wie nötig nachführen. Wer selbst weitergescrollt hat, wird nicht
  zurückgeholt; den Fehler meldet dann die aktive Ansicht.
- Kurze Blätter und zentrierte Dialoge dürfen durch den Grund als Ganzes wachsen. Dabei wird nichts
  künstlich gegengeschoben.
- Beim Drehen und bei Schrift- oder Größenwechseln endet die Formbewegung. Der aktuelle Zustand
  bleibt erhalten und wird neu ausgelegt. Drei Zeilen sind das Schreibziel für den Grund. Nichts
  wird gekürzt.
- Der Knopf behält immer einen zugänglichen Namen. Verborgene Texte und Schmuckzeichen werden nicht
  vorgelesen. Die Rückmeldung nimmt weder einem aktiven Feld noch einem inzwischen gewählten anderen
  Ziel den Fokus.

## 5. Zugänglichkeit

- **Bewegung reduzieren:** keine Neigung, kein Eintauchen, kein Zusammenziehen, kein Gleiten.
  Zustände wechseln mit Überblenden (120 ms), der Balken wächst ohne Übergang weiter.
- **Große Schrift:** Kasten, Knopf und Karte wachsen mit, nichts wird abgeschnitten.
- Kontrast mindestens 4,5 : 1 für Text und 3 : 1 für Ränder; Tippziel mindestens 44, Android 48.
- Laden, Erfolg und Fehler werden je Vorgang einmal vorgelesen. Der Fokus bleibt am Knopf.
