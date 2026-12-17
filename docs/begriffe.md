# Begriffe in der Oberfläche

Stand: 16.12.2026 (U7, U11, TCM-65, Umbau W3, Umbau Teil 21, Buchen für, Familie, Ideen & Fehler, TCM-111, TCM-120). Web und App nennen dieselbe Sache gleich. Wer einen neuen Text schreibt, nimmt den Begriff aus der linken Spalte.

## Bereiche

| Begriff | Wofür | Nicht |
|---|---|---|
| **Start** | Die Startseite (`/`, App-Tab `home`). Menü und Tab heißen gleich. | Home |
| **Plätze** | Der Bereich zum Buchen (`/plan`, App-Tab `plaetze`): Menü, Tab und Seitentitel. In der Verwaltung heißt auch der Bereich für Plätze, Sperrungen und Serien (`/admin/plaetze`) nur „Plätze“. | Belegungsplan, Platzplan, Plätze & Serien |
| **Belegung** | Die Ansicht mit dem Raster aller Plätze, Segment neben „Meine & offene Spiele“. Im Text: „in der Belegung“. | Belegungsplan |
| **Gebucht** | Steht in der Belegung statt des Namens, wenn der Verein die Namen ausgeschaltet hat (Einstellung „Namen in der Belegung“) und man an der Buchung nicht beteiligt ist. Art und Zeit bleiben („Gebucht“, darunter „Einzel“). | belegt, privat, anonym |
| **Verein** | Getränke, Veranstaltungen und Arbeitsdienst (`/verein`), drei Reiter. | |
| **Konto** | Der eigene Bereich (`/konto`): Menü, Tab, Avatar und großer Titel. Im Web steht „Persönlich“ mit „Meine Daten“ und weiteren Einträgen direkt auf der Kontoübersicht. Die Namenszeile öffnet die Einstellungen für Zugang und Erscheinungsbild (`/konto/profil`). Die Seite trägt den Namen des Mitglieds. | Mein Konto, Profil |
| **Verwaltung** | Alles für Vorstand und Platzwart (`/admin`, App-Tab `verwaltung`): Abschnitt in der Seitenleiste, Tab am Telefon, Titel der Übersicht. | Admin, Administration, Dashboard |
| **Finanzen** | Bereich der Verwaltung für Geld (`/admin/finanzen`): Forderungen, Einzüge, Abrechnen. | Kasse, Buchhaltung |
| **Einstellungen** | Abgesetzter Bereich der Verwaltung für alles, was man einmal einrichtet (`/admin/einstellungen`). | System |

## Konto und Personen

| Begriff | Wofür | Nicht |
|---|---|---|
| **Mitglied werden** | Der Antrag auf Mitgliedschaft (`/antrag`): ohne Anmeldung mit Bestätigungsmail, angemeldet aus dem Konto für sich und die eigenen Kinder. Menüeintrag, solange man kein Mitglied ist. | Aufnahmeantrag (als Titel), Registrieren |
| **Familie** | Gruppe im Konto mit einer Zeile je Person, für die man handelt oder zahlt. Jede führt zum „Konto von Kai“ mit Daten, Einstellungen und Abrechnung; zurück über „Mein Konto“. | Umschalter, Kinder |
| **Nur Abrechnung** | Marke in „Familie“: Personen, für die man zahlt, ohne für sie zu handeln. Ihre Seite zeigt die Abrechnung. | Zahler, Rechnungsempfänger |
| **Buchen für** | Zeile oben im Buchungsblatt, wenn man für mehr als sich selbst buchen kann: Kapseln „Ich“, dann die Vornamen der vertretenen Mitglieder. Vorgewählt ist immer „Ich“. Der Knopf nennt das Kind („Platz 2 für Kai buchen“). Dasselbe als „Mitspielen für“ bei offenen Spielen. | Buchen als, Person wählen |
| **Spiel von Kai** / **Kai ist dabei** / **Gebucht für Kai** | Marken an Spielen eines Kindes in Belegung und Terminen, statt „Dein Spiel“ und „Du bist dabei“. | |
| **Für** | Zeile oben auf Getränke, Veranstaltungen und Arbeitsdienst: „Ich“ und die Vornamen der vertretenen Personen, jeweils mit Mitgliedschaft. Im Detail einer Veranstaltung „Anmelden für“. Texte nennen dann das Kind („Für Kai eintragen“, „Kai ist angemeldet“, „Monat von Kai“). | Umschalter |
| **Mitgliedschaft kündigen** | Eintrag und Seite im Konto, solange eine Mitgliedschaft läuft. Die Kündigung gilt zum Jahresende, der Vorstand bestätigt sie; bis dahin „Kündigung zurücknehmen“. | Austritt beantragen, Kündigung beantragen |
| **Konto löschen** | Derselbe Eintrag ohne laufende Mitgliedschaft: löscht den Zugang, nicht die Daten, die der Verein aufbewahren muss. | Account löschen |
| **Antrag zurückziehen** | Knopf unter dem eigenen offenen Antrag (`/antrag`), mit Rückfrage. Nur wer den Antrag gestellt hat, und nur solange der Vorstand nicht entschieden hat. | Antrag löschen, stornieren |
| **Zugang pausieren** | Schalter im Konto eines Elternteils, wenn ein minderjähriges Kind gewählt ist: Das Kind kann sich nicht mehr anmelden, bis der Schalter wieder aus ist. | Zugang sperren (das ist die Verwaltung), deaktivieren |
| **Wieder aufnehmen** | Knopf und Blatt in der Akte eines Ausgetretenen: neue Mitgliedschaft mit Beginn, Beitragsart und Zahler. | Reaktivieren, Wiedereintritt (als Knopf) |

## Rollen

| Begriff | Wofür |
|---|---|
| **Vorstand**, **App Admin**, **Platzwart** | Die Rollen, wie sie `ROLLEN` in `@tcm/core` nennt. „App Admin“ ist nur der Name dieser Rolle, kein Bereich. |
| **volle Rechte** | Vorstand oder App Admin. Sperrhinweis: „… ist dem Vorstand und den App Admins vorbehalten.“ |
| **Spieler**, **Mitglied** | Ohne besondere Rolle. In der Seitenleiste steht „Mitglied“. |

## Geld und Bank

| Begriff | Wofür | Nicht |
|---|---|---|
| **Bankdatei** | Die Datei mit den Lastschriften, die im Onlinebanking hochgeladen wird. Knopf: „Bankdatei erzeugen“. | pain.008, Lastschriftdatei, SEPA-XML |
| **Format der Bankdatei** | Die Einstellung `sepa.pain_version`. Zur Auswahl stehen die Fassungsnummern selbst (`pain.008.001.08`), wie im Board „Lastschrift & Bank“. | pain-Version |
| **Forderung** | Was ein Mitglied dem Verein schuldet. Sie entsteht beim Abrechnen oder von Hand und wird mit einem Einzug bezahlt. Stände in der Oberfläche: offen, im Einzug, bezahlt, Rückläufer, erlassen. | Posten, Rechnung |
| **Abrechnen** | Aus einer Quelle (Getränkemonat, Jahresbeiträge, Arbeitsdienst) Forderungen erzeugen. Bucht noch nichts ab. | Forderungen erzeugen, Monat schließen |
| **Einzug** | Ein Lauf mit Abbuchungstag, von „Angekündigt“ bis „Abgeschlossen“. Auch der Reiter und die Liste in den Finanzen heißen „Einzüge“. Die einzelne Abbuchung darin bleibt eine „Lastschrift“. | Batch, Lastschriftlauf, Lastschriften (als Name eines Reiters) |
| **bisheriges Vereinsprogramm eBuSy** | Woher Gläubiger-ID und alte Mandate stammen. | eBuSy-Backend |
| **Person** (bei Forderungen) | Feld und Suche in „Forderung anlegen“ und in der Tabelle der Forderungen: Forderungen gehen an jede Person, auch ohne Mitgliedschaft. | Mitglied |
| **Stand der Beiträge** | Die Karte unter „Beitragslauf …“: was zum heutigen Tag an Beiträgen fehlt, mit „Jetzt nachziehen“. | Forderungen erzeugen |
| **Monatslauf jetzt starten** | Notweg in den Getränkemonaten, mit Rückfrage: startet von Hand, was sonst nachts läuft. | Monatslauf ausführen, Cron |
| **Ohne Mandat** | Kachel und Ansicht in den Mitgliedern: wer zahlen muss und kein aktives Mandat hat. | Kein Mandat (als Titel), Mandat fehlt |
| **Noch kein Mandat** | Zeile im Konto (Bank, Abrechnung), wenn es nie ein Mandat gab. Ein widerrufenes, erloschenes oder gesperrtes Mandat steht mit seiner Marke da („Mandat widerrufen · IBAN •••• 4321“). Für eine andere Person auch, wenn ihr Zahler kein aktives Mandat hat. | Noch kein Mandat – der Vorstand meldet sich, Es liegt noch kein SEPA-Mandat vor |
| **Kein Mandat, Lastschrifteinzug nicht möglich. Bitte Mandat hinzufügen.** | Satz auf der roten Karte „Offen“ im Konto, wenn etwas offen ist und das Mandat fehlt (TCM-123). Der Verein arbeitet nicht mit Überweisungen. | Ohne Mandat: bitte überweisen |
| **Mandat hinzufügen**, **Mandat wechseln** | Knöpfe und Titel des Blatts unter „Bankverbindung & Mandat“: hinzufügen ohne aktives Mandat, wechseln mit einem. Das bisherige wird dabei widerrufen. | Mandat ändern, Bankverbindung ändern |
| **Laufende Einzüge** | Was beim Wechsel des Mandats schon in einer Bankdatei steckt oder bei der Bank liegt: „Laufende Einzüge werden noch über dein bisheriges Mandat abgerechnet: …“ | Alte Lastschriften |
| **Die Lastschrift ist noch nicht eingerichtet. Bitte wende dich an den Vorstand.** | Satz im Onboarding, wenn der Mandatstext fehlt (Gläubigerdaten unvollständig). | Die Gläubigerdaten des Vereins fehlen noch |
| **Dein Elternteil richtet dein Konto ein** | Hinweis im Onboarding statt der Schritte, wenn ein minderjähriges Kind mit eigenem Zugang sein Onboarding noch offen hat (`wartetAufElternteil`, TCM-111). Dazu „Noch einmal prüfen“ und „Abmelden“. Das Elternteil richtet es unter Konto › Familie ein. | Deine Daten ändert dein Elternteil (als Fehler nach dem Absenden) |
| **Beträge in Euro** | Eingaben und Anzeigen immer in Euro („15,00“). Cent gibt es nur in der Datenbank. | Angaben in Cent |

## Ideen & Fehler

| Begriff | Wofür | Nicht |
|---|---|---|
| **Ideen** | Liste im Konto: die Vorschläge aller Mitglieder, ohne Namen, mit der Zahl der Herzen. Sortiert nach „Beliebt“ oder „Neu“. Ein Herz ist die eigene Stimme, ein zweiter Tipp nimmt sie zurück. | Feedback, Feature-Wünsche, Voting, Likes |
| **Idee vorschlagen** | Knopf und Formular über der Liste „Ideen“: Titel und, wenn man mag, eine Beschreibung. Die eigene Idee hat sofort das eigene Herz. | Feature-Wunsch einreichen, Feedback geben |
| **Fehler melden** | Eintrag im Konto und Formular: Titel und, wenn man mag, eine Beschreibung. Den Fehler sieht danach nur die Verwaltung, auch der Melder nicht mehr. | Bug melden, Problem melden |
| **Deine Idee** | Gelbe Marke an der eigenen Idee in der Liste „Ideen“. | Meine Idee, Eigene |
| **Ideen & Fehler** | Seite der Verwaltung in den Einstellungen unter „System“: alle Ideen und Fehler mit Namen, Herzen, Plattform und Version. | Feedback, Bugs, Rückmeldungen |
| **Entfernen** | Einzige Aktion auf „Ideen & Fehler“: Der Eintrag verschwindet aus beiden Listen und steht im Protokoll. | Löschen, Archivieren |

Im Kern und in der Datenbank heißt beides zusammen `rueckmeldung`; das Wort kommt in der Oberfläche nicht vor.

## Einstellungen

Namen und Erklärungen der Einstellungen stehen in der Tabelle `einstellungen` (`bezeichnung`, `beschreibung`); wer eine Einstellung per Migration anlegt, schreibt sie dort nach diesen Begriffen. `packages/core/src/einstellungen.ts` legt nur Reihenfolge und Gruppen der Seite fest (`EINSTELLUNGS_GRUPPEN`). Die Oberfläche zeigt nie den Schlüssel (`buchung.vorlauf_tage`). Beträge gibt man in Euro ein, auch wenn der Schlüssel auf `_cent` endet.
