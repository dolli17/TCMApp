# Zielbild Datenmodell

Stand: 08.12.2026 · Status: **Entwurf, noch nicht freigegeben.** Dieses Dokument beschreibt, wohin das Datenmodell umgebaut wird. Es ändert selbst nichts. Umgesetzt wird auf dem Branch `umbau` in Arbeitspaketen (Abschnitt „Umsetzung“); jedes ist ein eigener PR.

## Warum

- **Geldweg:** Ein Einzug kann hängen bleiben (Datei erzeugt und nie eingereicht, Bank lehnt die Datei ab, Einzugstag verstrichen). Rückläufer werden ohne Entscheidung wieder eingezogen. Zehn Funktionen setzen den Stand einer Forderung.
- **Beiträge:** Die Beitragsart hängt je Jahr an der Person. Nichts übernimmt sie ins Folgejahr, und wer nach dem Beitragslauf eintritt, bekommt keine Forderung.
- **Mitgliedsstatus:** Er steht an der Person und an der Mitgliedschaft.
- **Kinder:** Jedes Kind braucht heute eine eigene Anmeldung und ein eigenes Mandat. Die Zustimmung der Eltern klickt das Kind selbst an.

Prod gibt es noch nicht, der Import aus eBuSy schreibt noch nichts. Der Umbau kostet jetzt am wenigsten.

## Entscheidungen

| Thema | Entscheidung |
|---|---|
| Umfang | Das ganze Modell wird umgebaut. Zuerst entsteht die Datenbank als neue Grundlinie, danach ziehen Web, iOS und Android einmal um. |
| Dev | Wird neu aufgesetzt. Testdaten werden nicht übernommen. |
| Namen | Alles deutsch: Tabellen, Spalten, Funktionen und Werte. Regeln unter „Benennung“. |
| Neu entwerfen | Person, Mitgliedschaft, Vertretung, Beiträge, Geld. |
| Nur umbenennen und aufräumen | Buchungen, Getränke, Veranstaltungen. Dieselben Regeln, die pgTAP-Erwartungen werden übernommen. |
| Anbieter | Keiner. Eigene Bankdatei, eigene Gläubiger-ID. Das Modell lässt einen späteren Wechsel zu. |
| Beiträge | Entstehen von selbst. Staffel für den Eintritt im Lauf des Jahres ist einstellbar, Standard ist der volle Beitrag, sie gilt nur im ersten Jahr. Beim Austritt gibt es nichts zurück. |
| Paare | Jeder Partner zahlt selbst über sein eigenes Mandat. Zwei Mitgliedschaften in einer Beitragsgemeinschaft. Tritt einer aus, zahlt der andere ab dem nächsten 01.01. den vollen Beitrag. |
| Familie | Kommt später. Beitragsgemeinschaft und Zahler sind so gebaut, dass sie dazukommen kann. |
| Getränke | Der Monat schließt sich von selbst, die Forderungen entstehen von selbst. |
| Forderung | Storno und Erlass sind getrennt. Keine Teilzahlungen. Admins dürfen auf eigene Forderungen buchen. |
| Lastschrift | Gilt 5 Bankarbeitstage nach dem Einzugstag als eingezogen. |
| Rückläufer | Ohne Bankcodes. Der Kassenwart wählt, wie es weitergeht. |
| Eltern | Eigene Person mit eigenem Zugang, handeln für ihre Kinder. Ein Elternteil je Kind, kein zweiter Zugang. Ein Elternteil reicht für die Zustimmung. |
| Kinder | Zugang nur, wenn der Elternteil ihn gibt. Kein Mindestalter. Einzelne Funktionen sind Minderjährigen entzogen. Mit 18 endet die Vertretung von selbst. |
| Eigene Daten | Erwachsene ändern alle ihre Daten selbst, auch E-Mail-Adresse und Geburtsdatum. Bei Minderjährigen ändert sie der Elternteil. Mitgliedsnummer, Eintritt, Beitragsart, Rollen und Sperre bleiben beim Vorstand. |
| Zahler | Der Elternteil zahlt alles seiner Kinder über ein Mandat. Er bleibt Zahler, wenn das Kind 18 wird und wenn er selbst austritt. Ab dem 18. Geburtstag des Kindes kann er das Zahlen beenden; die Person wird dann gebeten, ein eigenes Mandat zu hinterlegen. |
| Antrag | Mehrere Kinder in einem Antrag, der Elternteil kann sich selbst mit anmelden. Jedes Kind bekommt eine eigene Mitgliedschaft. |
| Austritt | Bis zum Austrittsdatum alle Rechte. Danach endet nur die Mitgliedschaft: Das Konto bleibt, die Person ändert ihre Daten, löst aber nichts mehr aus. Offene Forderungen gehen in den nächsten Einzug. Erst „Konto löschen“ anonymisiert. |
| Schlüsselpfand | Merkmal ja/nein an der Mitgliedschaft. „Ja“ erzeugt die Forderung, beim Austritt erinnert die Verwaltung an die Rückzahlung. Die Rückzahlung selbst läuft außerhalb des Systems. |
| Kündigung | Im Konto, immer zum Jahresende, der Vorstand bestätigt, bis dahin widerrufbar. |
| Wiedereintritt | Mit bestehendem Konto über „Wieder Mitglied werden“, ohne neuen Antrag. |
| Beitragsart und Alter | Zum 01.01. nach dem 18. Geburtstag von selbst „Erwachsener“, mit Nachricht vorher. |
| Ohne Mandat | Forderungen warten, monatliche Erinnerung, Liste in der Verwaltung, keine Mahnstufe. |
| Arbeitsdienst | Gilt je Person. Ein Arbeitseinsatz bleibt eine Art von Veranstaltung. Stunden werden je Person bestätigt und gleich gutgeschrieben. Abgerechnet wird von Hand. |
| Mannschaften | Entfallen vollständig, siehe „Entfällt“. |

## Benennung

Die Oberfläche ist deutsch, also ist es auch das Modell: ein Wortschatz von der Satzung bis zur Datenbank, nach `docs/begriffe.md`.

1. **Fachwörter des Vereins sind deutsch:** `forderungen`, `einzuege`, `mitgliedschaften`, `erlassen`, `vorstand`.
2. **Technische und internationale Wörter bleiben:** `id`, `iban`, `bic`, `sepa`, `push`, `token`, `kiosk` und die Kürzel der Bank wie `FRST` und `RCUR`.
3. **Schreibweise:** Umlaute ausgeschrieben (`ae`, `oe`, `ue`, `ss`). Zeitstempel enden auf `_am`, Verweise auf Personen auf `_von`: `angelegt_am`, `bestaetigt_von`.
4. **Auch die Werte sind deutsch:** Stände (`aktiv`, `abgesagt`, `entwurf`), Rollen (`vorstand`, `app_admin`, `platzwart`), Schlüssel der Einstellungen (`einzug.tag`), Arten von Benachrichtigungen.

Was Supabase vorgibt, bleibt englisch (`auth.users` und Ähnliches).

## Überblick

```
personen ──1:n── mitgliedschaften ──1:n── beitragszuordnungen ──► beitragsarten
   │                  │    └── n:1 ── beitragsgemeinschaften (Paar, später Familie)
   │                  └── zahler ──► personen
   ├── vertretungen (Elternteil → Kind)
   ├── bankverbindungen ── mandate
   ├── belegungen, entnahmen, anmeldungen …
   │
forderungen ──► lastschrift_posten ──► lastschriften ──► einzuege
   └── zahlungen                            └── rueckgaben
```

## Person, Mitgliedschaft, Vertretung

### Tabellen

| Tabelle | Bisher | Inhalt |
|---|---|---|
| `personen` | `members` | Stammdaten, Anmeldung, Notfallkontakt. **Kein Status mehr.** |
| `mitgliedschaften` | `memberships` | Nummer, Beginn, Ende, Kündigung, Stand, Spielrecht, **Schlüssel** (ja/nein), **Zahler** (Person, leer heißt: zahlt selbst), Beitragsgemeinschaft (leer oder eine). |
| `vertretungen` | neu, ersetzt `guardian_*` | Vertreter, vertretene Person, gültig bis (18. Geburtstag), erteilt am. Je vertretener Person höchstens eine gültige. |
| `mitgliedsantraege` | `membership_applications` | Ein Antrag mit einer oder mehreren Personen, dazu der Elternteil. |
| `rollen` | `member_roles` | unverändert, hängt an der Person. |

Eine Person kann mehrere Mitgliedschaften nacheinander haben (Wiedereintritt), aber nur eine laufende.

### Wer ist Mitglied, wer hat Zugang

- **Mitglied** ist, wer eine laufende Mitgliedschaft hat und sein Onboarding abgeschlossen hat. Bei Minderjährigen schließt es der Vertreter ab.
- **Zugang** hat jede Person mit einem Konto, solange es nicht gelöscht oder vom Vorstand gesperrt ist. Was sie tun darf, hängt an der Mitgliedschaft: Ohne laufende Mitgliedschaft sieht und ändert sie ihre eigenen Daten, löst aber im Verein nichts aus. Ein Elternteil ohne Mitgliedschaft handelt nur für seine Kinder.

### Handeln für jemand anderen

Zwei zentrale Funktionen ersetzen `current_member_id()`:

- `handelnde_person()`: wer angemeldet ist. Steht im Protokoll.
- `betroffene_person()`: für wen gehandelt wird. Der Client schickt sie mit, die Datenbank prüft sie gegen `vertretungen`. Ohne Angabe ist es die handelnde Person.

Alle RLS-Regeln und RPCs fragen nur diese beiden. Funktionen, die immer die eigene Person meinen (Passwort, Rollen, Verwaltung), nehmen ausdrücklich die handelnde Person. Jede RPC bekommt einen Test „ein Fremder kann nicht für diese Person handeln“.

### Was Minderjährige selbst dürfen

Eine einstellbare Liste, zum Start so:

| Funktion | Kind | Elternteil |
|---|---|---|
| Eigene Daten ändern | nein | ja |
| Bankverbindung, Mandat | nein | ja |
| Rechtstexte, Einwilligungen | nein | ja |
| Plätze buchen | ja | ja |
| Getränke an der Theke | ja | – |
| Veranstaltungen, auch mit Gebühr | ja | ja |
| Kündigung beantragen | nein | ja |

### Eigene Daten ändern

Jede erwachsene Person ändert alle ihre Daten selbst: Name, Anrede, Geschlecht, Geburtsdatum, Adresse, Telefon, E-Mail-Adresse, Notfallkontakt, Bankverbindung. Bei Minderjährigen ändert sie der Elternteil, das Kind selbst nicht, auch nicht mit eigenem Zugang.

Beim Vorstand bleiben Rollen und Sperre sowie die Merkmale der Mitgliedschaft: Nummer, Eintrittsdatum, Beitragsart.

Eine Änderung des Geburtsdatums steht im Protokoll, und der Vorstand bekommt eine Benachrichtigung, weil daran Volljährigkeit und Vertretung hängen.

**E-Mail-Adresse ändern:**

1. Im Konto „E-Mail-Adresse ändern“, zuerst das Passwort eingeben, dann die neue Adresse.
2. Die neue Adresse bekommt einen Link zum Bestätigen (24 Stunden gültig). Die alte bekommt eine Nachricht mit einem Link zum Abbrechen; zustimmen muss sie nicht.
3. Bis zur Bestätigung gilt die alte Adresse. Im Konto steht „Wartet auf Bestätigung“ mit „Abbrechen“ und „Mail erneut senden“.
4. Mit dem Klick auf den Link wechseln Anmeldung und Person im selben Schritt. Andere Geräte werden abgemeldet, die Änderung steht im Protokoll.
5. Ob die neue Adresse schon vergeben ist, verrät die Oberfläche nicht.

Die Adresse eines Kindes mit eigenem Zugang ändert der Elternteil; bestätigt wird über die neue Adresse des Kindes. Ein Kind ohne eigenen Zugang hat keine Anmelde-Adresse. Wer weder an das alte Postfach noch an sein Passwort kommt, wendet sich an den Vorstand; auch dann muss die neue Adresse bestätigt werden.

Dafür muss in `supabase/config.toml` die doppelte Bestätigung (`double_confirm_changes`) aus.

### Mit 18

- Vier Wochen vorher: Nachricht an Elternteil und Kind. Fehlt dem Kind eine eigene E-Mail-Adresse, wird sie jetzt gebraucht.
- Am Geburtstag: Die Vertretung endet, der Elternteil verliert den Zugriff. Die Sperren fallen weg, weil sie am Alter hängen.
- Beim ersten Anmelden als Erwachsener: eigene Einwilligungen bestätigen.
- Der Elternteil bleibt Zahler. Sein Konto ist für diese Person nur noch Zahlerkonto.

### Zahlerkonto

Wer für jemanden zahlt, ohne ihn zu vertreten, hat für diese Person ein Zahlerkonto. Das gilt für den Elternteil eines erwachsen gewordenen Kindes. Ein Elternteil, der selbst austritt, vertritt seine minderjährigen Kinder weiter und bleibt ihr Zahler; nur seine eigenen Mitgliederfunktionen fallen weg.

Ein Zahlerkonto

- sieht, was vom eigenen Bankkonto abgebucht wird: Betrag, Bezeichnung, Person, Abbuchungstag, Rückläufer. Mehr sieht es von der Person nicht.
- bekommt die Vorabankündigung.
- kann die eigene Bankverbindung ändern.
- kann **das Zahlen beenden**, aber erst, wenn die Person 18 ist. Der Zahler an der Mitgliedschaft wird dann leer, die Person zahlt selbst.

Nach dem Beenden bekommt die Person die Benachrichtigung, bitte ein eigenes Mandat zu hinterlegen. Ihre offenen Forderungen warten, bis das Mandat da ist. Was schon in einer angekündigten oder eingereichten Lastschrift steckt, wird noch beim bisherigen Zahler eingezogen. Der Vorstand sieht in der Verwaltung, wer ohne Mandat ist.

Das Zahlen endet auch, wenn die Person selbst ein eigenes Mandat hinterlegt.

### Kündigung und Wiedereintritt

- **Kündigung:** Die Person kündigt im Konto, immer zum Jahresende. Bei Minderjährigen kündigt der Elternteil. Der Vorstand bestätigt. Bis zur Bestätigung kann die Person die Kündigung zurücknehmen.
- **Wiedereintritt:** Wer sein Konto behalten hat, wählt im Konto „Wieder Mitglied werden“. Es braucht keinen neuen Antrag. Der Vorstand nimmt an, es entsteht eine neue Mitgliedschaft an derselben Person. Das Onboarding fragt nur ab, was fehlt: neue Rechtstexte, Mandat.

### Wer im Verein auffindbar ist

Mitspielersuche und Theke zeigen jede Person mit laufender Mitgliedschaft, auch Kinder ohne eigenen Zugang. Eltern ohne Mitgliedschaft und Ausgetretene erscheinen dort nicht.

### Wenn die Mitgliedschaft endet

```
Kündigung ──► Austrittsdatum ──► Konto bleibt ──► „Konto löschen“ ──► anonymisiert
```

1. **Bis einschließlich Austrittsdatum** hat die Person alle Rechte: Plätze buchen, Getränke, Veranstaltungen.
2. **Am Austrittsdatum** endet nur die Mitgliedschaft. Rollen (Vorstand, Platzwart) fallen weg, künftige Buchungen, Mitspielerplätze und Anmeldungen werden abgesagt, im nächsten Jahr entsteht kein Beitrag.
3. **Das Konto der Person bleibt.** Vertritt oder bezahlt sie Kinder, bleibt sie deren Vertreter und Zahler. Sie kann sich anmelden, ihre Daten und ihre Bankverbindung ändern und ihre Abrechnung sehen. Sie kann nichts mehr auslösen: keine Plätze, keine Getränke, keine Veranstaltungen.
4. **Offene Forderungen** gehen in den nächsten Einzug. Das Mandat bleibt dafür gültig, die Vorabankündigung kommt per Mail.
5. **„Konto löschen“** ist ein eigener Schritt. Auslösen können ihn die Person selbst, der Vorstand und bei Minderjährigen der Elternteil. Er geht erst, wenn die Mitgliedschaft beendet, alles bezahlt und die letzte Lastschrift eingezogen ist; wer noch Mitglied ist, kündigt zuerst. Wer jemanden vertritt oder für jemanden zahlt, kann sein Konto nicht löschen. Erst er anonymisiert die Person (Name, Adresse, Kontakt, Geburtsdatum, Bankverbindung) und entfernt die Anmeldung. Forderungen, Zahlungen und Lastschriften bleiben als Belege ohne Personenbezug.

Von selbst wird nichts anonymisiert. Wird ein Konto nach dem Austritt eine einstellbare Zeit lang nicht benutzt, bekommt der Vorstand eine Erinnerung und löscht es von Hand. Ein Wiedereintritt vor dem Löschen ist eine neue Mitgliedschaft an derselben Person.

Eine Sperre durch den Vorstand ist ein eigenes Feld an der Person (`gesperrt_am`) und ersetzt den bisherigen Stand „archiviert“. Sie legt die Person im Verein still: Sie gilt nicht als Mitglied, auch wenn ein Elternteil für sie handelt, während Mitgliedschaft und Beitrag weiterlaufen und Eltern ihre Daten weiter sehen und pflegen. Pausieren (`zugang_pausiert_am`) legt dagegen nur die eigene Anmeldung still; die Person bleibt Mitglied, und der Elternteil bucht weiter für sie.

### Antrag und Onboarding

1. **Antrag:** eine oder mehrere Personen. Ist eine davon minderjährig, ist der Abschnitt „Erziehungsberechtigte/r“ Pflicht. Der Elternteil kann sich selbst mit anmelden.
2. **Bestätigung:** Der Link geht an die Adresse des Elternteils (bei Erwachsenen an die eigene).
3. **Annahme durch den Vorstand,** je Person einzeln möglich. Es entstehen Personen, Mitgliedschaften, Vertretungen und der Zahler. Gibt es zur bestätigten Adresse schon eine Person, wird sie verknüpft.
4. **Onboarding des Elternteils:** für sich (Passwort, Kontakt, Mandat), dann je Kind (Stammdaten, Rechtstexte, Notfallkontakt, Einwilligungen). Bei jeder Zustimmung steht, wer sie für wen erteilt hat.
5. **Zugang für das Kind:** gibt der Elternteil im Konto, mit einer eigenen E-Mail-Adresse des Kindes. Er kann ihn wieder sperren.
6. **Elternteil ist schon Mitglied:** meldet das Kind aus seinem Konto an, ohne Bestätigung per E-Mail.

## Beiträge

### Tabellen

| Tabelle | Bisher | Inhalt |
|---|---|---|
| `beitragsarten` | `fee_types` | dazu **Art der Gemeinschaft** (keine, Paar; später Familie), **Altersgrenze** (höchstes Alter am 01.01.), **Laufzeit** in Jahren und **Nachfolge**: die Art, die nach Altersgrenze, Laufzeit oder Ende der Gemeinschaft gilt. Die Nachfolge ist schlicht: selbst ohne Altersgrenze, Laufzeit, Gemeinschaft und Nachfolge. Beitragsarten zu Beginn: Erwachsener, Erwachsener passiv, Kinder und Jugendliche (bis 17, dann Erwachsener), Student, Paare (dann Erwachsener), Schnuppern (ein Jahr, dann Erwachsener), beitragsbefreit, **Ehrenmitglied** und Trainer; die letzten drei kosten nichts und stehen nicht im Antrag. |
| `beitragspreise` | `fee_prices` | Preis je Beitragsart, gültig ab Jahr. |
| `beitragsstaffeln` | neu | Je Beitragsart: Eintrittsmonat von bis, Anteil in Prozent. Leer heißt 100 %. |
| `beitragszuordnungen` | `member_fees` | Mitgliedschaft, Beitragsart, gültig ab, gültig bis, Hinweis, **berechnet bis**. Einen abweichenden Betrag gibt es nicht: Wer anders zahlt, bekommt eine eigene Beitragsart. |
| `beitragsgemeinschaften` | neu | Art, Mitgliedschaften darin. Später auch ein gemeinsamer Zahler und eine gemeinsame Forderung. |

### Beiträge nachziehen (täglich)

Ein Lauf für alles, nach dem Muster „Gebucht bis“:

- Für jede gültige Zuordnung einer laufenden Mitgliedschaft entsteht die fehlende Forderung des laufenden Jahres. Alle Beitragsarten sind jährlich; das einzige Einmalige ist das Schlüsselpfand, und das ist ein Merkmal.
- Im Jahr des Beginns der Mitgliedschaft gilt die Staffel, wenn eine eingestellt ist, auch bei einem Wiedereintritt. Der Betrag wird kaufmännisch auf volle Euro gerundet. 0 % ergibt keine Forderung.
- Danach steht `berechnet_bis` auf dem Jahresende. Eindeutig ist eine Beitragsforderung über Zuordnung und Jahr.

Am 01.01. ist das der Jahreslauf, im August erfasst er den Neueintritt am nächsten Morgen. Eine Woche vor dem 01.01. zeigt die Verwaltung eine Vorschau: wer keine Zuordnung hat, wer kein Mandat hat, welche Summe entsteht.

### Schlüsselpfand

Das Schlüsselpfand ist keine Beitragsart mehr, sondern ein Merkmal der Mitgliedschaft: Schlüssel ja oder nein. Der Vorstand setzt es.

- **Auf „ja“:** Es entsteht eine Forderung „Schlüsselpfand“ in der eingestellten Höhe. Sie geht in den nächsten Einzug.
- **Beim Austritt:** Steht das Merkmal auf „ja“, zeigt die Verwaltung den Hinweis „Schlüsselpfand zurückzahlen“ mit Betrag und Zahler.
- **Rückgabe ohne Austritt:** Der Vorstand setzt das Merkmal auf „nein“, und derselbe Hinweis erscheint.
- **Die Rückzahlung** geschieht außerhalb des Systems. Es entsteht keine Buchung. Der Vorstand hakt den Hinweis ab, wenn er überwiesen hat.

### Wechsel und Ende

- **Wechsel der Beitragsart:** Die alte Zuordnung endet am 31.12., die neue beginnt am 01.01.
- **Wechsel mit dem Alter:** Zum 01.01. nach dem 18. Geburtstag wechselt die Zuordnung von „Kinder und Jugendliche“ von selbst auf ihre Nachfolge „Erwachsener“. Allgemein: Hat eine Art eine Altersgrenze, gilt am ersten 01.01., an dem die Person älter ist, die Nachfolge. Person, Vertreter, Zahler und Vorstand bekommen ab dem 01.12. vorher eine Nachricht; der Vorstand kann stattdessen eine andere Art wählen, etwa „Student“.
- **Wechsel nach der Laufzeit:** Hat eine Art eine Laufzeit (Schnuppern: ein Jahr), gilt nach so vielen Kalenderjahren ab Beginn der Zuordnung zum 01.01. die Nachfolge, auch wenn das erste Jahr wegen der Staffel wenig oder nichts gekostet hat.
- **Austritt:** Die Mitgliedschaft bekommt ihr Ende. Im nächsten Jahr entsteht nichts, zurück gibt es nichts.
- **Paar:** Endet eine der beiden Mitgliedschaften, löst sich die Gemeinschaft auf. Die Zuordnung des anderen wechselt zum nächsten 01.01. auf die Beitragsart ohne Gemeinschaft. Beide und der Kassenwart bekommen eine Nachricht. Eine Paar-Beitragsart lässt sich nur mit zwei Partnern vergeben.

## Geld

### Tabellen

| Tabelle | Bisher | Inhalt |
|---|---|---|
| `forderungen` | `charges` | Mitgliedschaft oder Person, Art, Zeitraum, Betrag, fällig ab, Herkunft (Zuordnung, Monat, Buchung, Veranstaltung), `storniert_am` mit Grund. **Kein Stand.** |
| `zahlungen` | neu | Forderung, Betrag (immer der volle, plus oder minus), Datum, Weg (Lastschrift, Überweisung, bar, Erlass), Quelle (Lastschrift, Rückgabe, von Hand), wer gebucht hat. Nur anlegen, nie ändern oder löschen. |
| `einzuege` | `debit_batches` | Einzugstag, automatisch, Stand, Bankdatei. |
| `lastschriften` | neu | Einzug, Zahler, Betrag, Kennung, festgehalten: Mandatsreferenz, Mandatsdatum, Bankverbindung. Stand. |
| `lastschrift_posten` | `debit_items` | Lastschrift, Forderung, Betrag. |
| `rueckgaben` | neu | Lastschrift, Datum, Bankgebühr, **Folge**, wer erfasst hat. Bei „melden“ die **Auflösung** (Folge, wer, wann), einmal gesetzt. Sonst nur anlegen. |
| `bankverbindungen`, `mandate` | `bank_accounts`, `sepa_mandates` | wie bisher an der Person. Mandat mit Stand aktiv, gesperrt, widerrufen, erloschen. Eine Bankverbindung wird nie geändert, nur ersetzt. **Kein Sequenztyp:** jede Lastschrift geht als `RCUR`. |

Der Zahler einer Forderung ist der Zahler der Mitgliedschaft, sonst die Person selbst. Einen Zahler gibt es vorerst nur zwischen Elternteil und Kind; Erwachsene, auch Paare, zahlen selbst. Alle Forderungen eines Zahlers ergeben je Einzug eine Lastschrift.

### Stand einer Forderung (berechnet)

| Stand | Wenn |
|---|---|
| storniert | `storniert_am` gesetzt. Zählt nicht. Der Zeitraum ist nicht gesperrt; eine neue Forderung von Hand ist möglich. |
| erlassen | Zahlung mit Weg „Erlass“. Der Zeitraum bleibt belegt. |
| bezahlt | Summe der Zahlungen gleich Betrag. |
| im Einzug | Lastschrift eingereicht. |
| angekündigt | Lastschrift geplant. |
| zur Klärung | Letzte Rückgabe mit Folge „melden“, noch nicht aufgelöst. Die Auflösung steht an der Rückgabe. |
| Rückläufer | Letzte Rückgabe mit Folge „erneut einziehen“. |
| offen | sonst. |

### Stände

```
Einzug       entwurf → datei_erzeugt → eingereicht → abgeschlossen
             datei_erzeugt → entwurf („Datei verwerfen“, die Ankündigung gilt weiter)
             jeder Stand vor „abgeschlossen“ → abgebrochen

Lastschrift  geplant → eingereicht → eingezogen
             geplant → verworfen
             eingereicht → zurueckgegeben | verworfen (Bank hat die Datei abgelehnt)
             eingezogen → zurueckgegeben (auch nach Wochen)
```

Eine einzige Funktion schaltet den Stand einer Lastschrift und prüft gegen diese Liste.

### Ablauf

1. **Am 1. des Monats** (Cron, in dieser Reihenfolge): Getränkemonat schließen und abrechnen, Beiträge nachziehen, dann ankündigen: Einzug und Lastschriften für alles Fällige anlegen, eine Vorabankündigung je Zahler. Die Ankündigung geht immer per Mail, auch an Ausgetretene und an Mitglieder, die Mails abbestellt haben.
2. **Kassenwart:** Bankdatei erzeugen, hochladen, „eingereicht“. Ist die Datei falsch, führt „Datei verwerfen“ zurück in den Entwurf.
3. **5 Bankarbeitstage nach dem Einzugstag** (Cron): Lastschriften „eingezogen“, je Forderung eine Zahlung. Gilt auch für Einzüge, die von Hand vorbereitet wurden. Bankarbeitstage ohne Wochenenden und TARGET-Feiertage.
4. **Rückgabe:** Der Kassenwart wählt die Lastschrift, Datum, Bankgebühr und die Folge. Die Folge gilt für alle Forderungen der Lastschrift, auch wenn sie mehrere Personen betrifft:
   - im nächsten Einzug erneut einziehen
   - anderweitig bezahlt (Überweisung, bar)
   - stornieren
   - ich melde mich beim Mitglied, mit der Möglichkeit, das Mandat zu sperren

   Mit einem Haken gibt der Kassenwart die Bankgebühr als eigene Forderung an den Zahler weiter.
5. **Wenn etwas schiefgeht:** „Einzug abbrechen“ vor dem Einreichen. „Bank hat die Datei abgelehnt“ danach, solange keine Lastschrift eingezogen ist; die Mitglieder bekommen dabei keine Nachricht über eine Rücklastschrift.

Von Hand an einer Forderung: Zahlung erfassen, erlassen, stornieren. Im Entwurf geht das, die Forderung verlässt dann die Lastschrift. Sobald die Datei erzeugt ist, geht keins davon, bis die Lastschrift eingezogen oder zurückgegeben ist.

### Forderungen ohne Mandat

Hat der Zahler kein gültiges Mandat, warten seine Forderungen. Es gibt keine Frist und keine Mahnstufe. Die Person bekommt jeden Monat eine Erinnerung, und die Verwaltung zeigt die Liste „Ohne Mandat“ mit Betrag und Alter der Forderungen.

### Getränke

- Der Monat schließt sich am 1. um 00:05 und bleibt danach gesperrt.
- Korrektur nach dem Schluss: Forderung stornieren und mit dem richtigen Betrag neu anlegen. Sie geht in den nächsten Einzug.

## Arbeitsdienst

### Tabellen

| Tabelle | Bisher | Inhalt |
|---|---|---|
| `arbeitsdienst_regeln` | `work_duty_rules` | Beitragsart, **gültig ab Jahr**, Pflichtstunden, **Pflichtstunden im ersten Jahr**. Es gilt die jüngste Regel bis zum gefragten Jahr. |
| `veranstaltungen` | `events` | wie bisher, mit den Arten Fest, Termin und **Arbeitseinsatz**. Ein Arbeitseinsatz hat Stunden als Vorgabe. |
| `anmeldungen` | `event_registrations` | wie bisher, dazu **Stunden** und **bestätigt am und von**. Beide gelten nur bei einem Arbeitseinsatz und ersetzen „anwesend“. |
| `arbeitsstunden` | `work_duty_entries` | Person, Einsatztag, Stunden, Beschreibung, Anmeldung (leer bei Stunden ohne Einsatz), eingetragen von. Das Jahr ergibt sich aus dem Tag. |
| `arbeitsdienst_abrechnungen` | `work_duty_settlements` | Person, Jahr, Soll, Ist, Stundensatz, Betrag, Forderung. |

Arbeitseinsätze bekommen bewusst keine eigenen Tabellen: Anmelden, Frist, Warteliste und Erinnerung gibt es so nur einmal. Getrennt wird erst, wenn Einsätze Schichten oder Aufgaben mit eigenen Plätzen brauchen.

### Soll

Das Soll einer Person in einem Jahr kommt aus der Beitragsart, die ihrer Mitgliedschaft in diesem Jahr zugeordnet ist. Im Jahr, in dem die Mitgliedschaft beginnt, gilt „Pflichtstunden im ersten Jahr“, auch bei einem Wiedereintritt. Der Vorstand stellt beide Zahlen je Beitragsart ein. Es sind feste Zahlen, bewusst ohne Staffel nach Eintrittsmonat. Ohne Mitgliedschaft im Jahr gibt es kein Soll.

### Einsatz bestätigen

1. Mitglieder melden sich zu einem Arbeitseinsatz an.
2. Nach dem Einsatz zeigt die Verwaltung unter „Arbeitsdienst“ die Arbeitseinsätze, je Einsatz mit der Liste der Angemeldeten. Bei jeder Person steht die Stundenzahl des Einsatzes als Vorgabe.
3. Platzwart oder Vorstand können die Stunden je Person erhöhen oder verringern und haken die Person ab.
4. Mit dem Haken werden die Stunden der Person sofort gutgeschrieben. Wer nicht da war, wird nicht abgehakt.
5. Wer ohne Anmeldung geholfen hat, lässt sich in der Liste nachtragen.

Ein Haken lässt sich zurücknehmen, solange das Jahr der Person nicht abgerechnet ist. Stunden ohne Einsatz trägt der Vorstand weiter einzeln ein.

### Abrechnung

Von Hand, nach Jahresende: fehlende Stunden mal Stundensatz ergeben eine Forderung. Sie entsteht auch für Personen, die zum Jahresende ausgetreten sind, und geht in den nächsten Einzug.

## Mitgliederansicht

`meine_forderungen` liefert Stand, Abbuchungstag, „bezahlt am“ und den Text zur Rückgabe. Die Abrechnung zeigt vier Gruppen: **Braucht dich**, **Demnächst**, **Unterwegs**, **Erledigt**. Ein Elternteil sieht dort die Forderungen aller, für die er zahlt, getrennt nach Person.

## Umbenennung der übrigen Tabellen

| Bisher | Neu |
|---|---|
| `courts`, `bookings`, `booking_players`, `booking_series`, `booking_types` | `plaetze`, `belegungen`, `mitspieler`, `serien`, `belegungsarten` |
| `drink_items`, `drink_prices`, `drink_purchases`, `billing_periods` | `getraenke`, `getraenkepreise`, `entnahmen`, `abrechnungsmonate` |
| `events`, `event_registrations` | `veranstaltungen`, `anmeldungen` |
| `member_attribute_types`, `member_attribute_options`, `member_attribute_values` | `merkmalsarten`, `merkmalsoptionen`, `merkmalswerte` |
| `member_consents`, `legal_documents`, `member_note_entries` | `einwilligungen`, `rechtstexte`, `notizen` |
| `notifications`, `push_tokens`, `kiosk_devices` | `benachrichtigungen` (dazu **betrifft Person**), `push_geraete`, `kiosk_geraete` |
| `settings`, `change_log` | `einstellungen`, `protokoll` |

Dabei ändert sich an der Struktur:

- **`belegungen`** enthält Buchungen und Sperrungen in einer Tabelle, mit der Art „Buchung“ oder „Sperrung“. Nur so garantiert die Datenbank, dass sich auf einem Platz nichts überschneidet.
- **`booking_code`** entfällt. Die Spalte stammt aus eBuSy und wird nirgends gelesen.
- **`abrechnungsmonate`** haben nur noch zwei Stände, offen und abgerechnet, weil Schließen und Abrechnen ein Schritt sind.
- **`benachrichtigungen`** nennen neben dem Empfänger die Person, die es betrifft. Ein Elternteil sieht so, um welches Kind es geht.
- **`account_deletion_requests`** entfällt. „Konto löschen“ ist ein eigener Schritt der Person, kein Antrag mehr.

Die Regeln dieser Bereiche ändern sich nicht. Fällt beim Umschreiben etwas Fachliches auf, entsteht ein Ticket.

## Entfällt

**Mannschaften** werden nicht gebraucht und kommen nicht ins neue Modell. Sie hängen an keinem anderen Bereich, auch nicht an den Buchungen.

| Was | Im Einzelnen |
|---|---|
| Tabellen | `teams`, `team_invitations` |
| Spalten an der Person | `team_id`, `is_team_captain`, `team_phone_visible` |
| Funktionen | alles mit `team_…` und `mannschaft_…`: Übersicht, Kader, Zuweisen, Anlegen, Löschen, Einladen, Antworten, Zurückziehen, Austragen, Mannschaftsführer |
| Merkmal | `mannschaft_interesse` im Onboarding-Schritt „Tennis“ |
| Benachrichtigungen | Einladung zur Mannschaft und Antwort darauf |
| Oberfläche | Konto → Mannschaft, die Mannschaften in der Verwaltung und am Mitglied, in Web, iOS und Android |

LK und nuLiga-Kennung bleiben an der Person; sie sind Angaben zum Spieler, nicht zur Mannschaft.

## Sicherheit

- Clients schreiben in keine Tabelle direkt. Alles läuft über RPCs mit `security definer`, leerem `search_path` und Rechteprüfung.
- `zahlungen` und `rueckgaben` lassen sich nur anlegen. Ein Trigger verbietet Ändern und Löschen.
- Rückgaben und Mandatsstand liest nur der Vorstand, die Person selbst und ihr Vertreter, Mitglieder nur über RPCs.
- „Bank hat die Datei abgelehnt“ ist nur kurz nach dem Einzugstag möglich, damit niemand doppelt belastet wird.
- „Konto löschen“ kennt alle neuen Tabellen. Belege bleiben, der Personenbezug geht.
- Die IBAN bleibt verschlüsselt in `bankverbindungen`, der Schlüssel im Vault.

## Umsetzung

Das neue Schema entsteht als **neue Grundlinie** und nicht als Umbau der bestehenden Tabellen. Niemand hängt an den Clients, also muss die App zwischendurch nicht laufen. Dafür wird das Schema so geschrieben, wie es entworfen ist, und die Clients ziehen nur einmal um, gegen eine fertige und getestete Schnittstelle.

Geprüft und verworfen wurde der schrittweise Umbau auf `main` mit einer Übergangsansicht `members`. Er funktioniert (Versuch am 08.12.2026 in der lokalen Datenbank), hält die App nach jedem Schritt lauffähig, kostet aber Brückencode und fasst jeden Client mehrfach an.

### Branch

- Gearbeitet wird auf dem Branch **`umbau`**, abgezweigt von `main`. Jedes Arbeitspaket ist ein PR nach `umbau`.
- `main` und Dev bleiben auf dem alten Stand und ruhen. Die stündliche Routine pausiert so lange.
- Am Ende geht ein PR von `umbau` nach `main`. Er durchläuft die volle CI mit E2E. Danach wird Dev neu aufgesetzt.

### Phasen

| Phase | Inhalt | Geprüft durch |
|---|---|---|
| 1 Datenbank | Die 94 alten Migrationen werden durch neue Dateien je Bereich ersetzt. Reihenfolge: Personen und Rechte, Vertretung und Antrag, Beiträge, Geld, Belegungen, Getränke, Veranstaltungen und Arbeitsdienst, Übriges, Seed. | pgTAP |
| 2 Kern | `packages/core`: Typen, Geschäftslogik, Golden Files, `docs/native/app-api.json`. Edge Functions. | Vitest, Deno |
| 3 Clients | Web, iOS und Android gegen die fertige Schnittstelle. Sie können parallel laufen, weil es keine Migrationen mehr gibt. | Typecheck, Lint, Tests der Apps |
| 4 Gesamtprüfung | E2E, Durchsicht der Rechte, Probebetrieb auf Dev. | E2E, von Hand |
| 5 Import | Übernahme aus eBuSy auf das neue Modell. Mandate werden nicht übernommen, jede Person erteilt ihres im Onboarding neu. | Probelauf |

### Nichts vergessen

- **Tests:** Die alten pgTAP-Dateien wandern in `supabase/tests/alt/` und laufen dort nicht. Jeder Bereich holt seine Dateien übersetzt zurück. Bei den Bereichen, die nur umbenannt werden, bleiben die Erwartungen gleich. Ist der Ordner leer, fehlt nichts.
- **Funktionen:** Die Spezifikation führt alle 293 heutigen Funktionen in einer Liste, jede mit „neu als …“ oder „entfällt“.
- **Rechte:** Für jede RPC gibt es einen Test, dass Unangemeldete und Fremde abgewiesen werden.

### CI

Die CI prüft auch PRs nach `umbau`. Was sie dort prüft, steht in `scripts/ci-lokal.sh` auf dem Branch und wächst mit den Phasen: in Phase 1 nur die Datenbank, ab Phase 2 und 3 wieder Typecheck, Lint und Tests. E2E läuft für PRs nach `umbau` nicht; es läuft im Schluss-PR nach `main`.

## Abweichung von den Projektregeln

Lucas hat am 08.12.2026 zwei Ausnahmen erteilt. Sie gelten nur für diesen Umbau.

1. **Abwärtskompatibel:** `CLAUDE.md` verlangt abwärtskompatible Schemaänderungen. Dieser Umbau bricht das Schema bewusst. Ältere App-Versionen funktionieren danach nicht mehr; das ist hingenommen.
2. **Gemergte Migrationen:** Die 94 bestehenden Dateien werden auf `umbau` entfernt und durch die neue Grundlinie ersetzt. Sie bleiben in der Git-Geschichte.

Nach dem Merge von `umbau` gelten beide Regeln wieder ohne Ausnahme.

## Offen

Fachlich ist das Zielbild entschieden. Zurückgestellt ist eine Frage, die erst vor Phase 5 (Import) geklärt werden muss:

- Wie kommen die bestehenden Mitglieder aus eBuSy ins neue System, und wie werden dabei Kinder mit ihren Eltern verbunden?
