# Begriffe in der Oberfläche

Stand: 13.12.2026 (U7, U11, TCM-65, Umbau W3, Umbau Teil 21, Buchen für). Web und App nennen dieselbe Sache gleich. Wer einen neuen Text schreibt, nimmt den Begriff aus der linken Spalte.

## Bereiche

| Begriff | Wofür | Nicht |
|---|---|---|
| **Start** | Die Startseite (`/`, App-Tab `home`). Menü und Tab heißen gleich. | Home |
| **Plätze** | Der Bereich zum Buchen (`/plan`, App-Tab `plaetze`): Menü, Tab und Seitentitel. In der Verwaltung heißt auch der Bereich für Plätze, Sperrungen und Serien (`/admin/plaetze`) nur „Plätze“. | Belegungsplan, Platzplan, Plätze & Serien |
| **Belegung** | Die Ansicht mit dem Raster aller Plätze, Segment neben „Meine & offene Spiele“. Im Text: „in der Belegung“. | Belegungsplan |
| **Verein** | Getränke, Veranstaltungen und Arbeitsdienst (`/verein`), drei Reiter. | |
| **Konto** | Der eigene Bereich (`/konto`): Menü, Tab, Avatar und großer Titel. Die Seite hinter der Zeile mit dem Namen (Persönlich, Einstellungen; `/konto/profil`) trägt den Namen des Mitglieds. Darunter „Meine Daten“ usw. | Mein Konto, Profil |
| **Verwaltung** | Alles für Vorstand und Platzwart (`/admin`, App-Tab `verwaltung`): Abschnitt in der Seitenleiste, Tab am Telefon, Titel der Übersicht. | Admin, Administration, Dashboard |
| **Finanzen** | Bereich der Verwaltung für Geld (`/admin/finanzen`): Forderungen, Einzüge, Abrechnen. | Kasse, Buchhaltung |
| **Einstellungen** | Abgesetzter Bereich der Verwaltung für alles, was man einmal einrichtet (`/admin/einstellungen`). | System |

## Konto und Personen

| Begriff | Wofür | Nicht |
|---|---|---|
| **Mitglied werden** | Der Antrag auf Mitgliedschaft (`/antrag`): ohne Anmeldung mit Bestätigungsmail, angemeldet aus dem Konto für sich und die eigenen Kinder. Menüeintrag, solange man kein Mitglied ist. | Aufnahmeantrag (als Titel), Registrieren |
| **Nur Abrechnung** | Zwischenzeile im Umschalter: Personen, für die man zahlt, ohne für sie zu handeln. Gewählt zeigt die Abrechnung deren Posten. | Zahler, Rechnungsempfänger |
| **Buchen für** | Zeile oben im Buchungsblatt, wenn man für mehr als sich selbst buchen kann: Kapseln „Ich“, dann die Vornamen der vertretenen Mitglieder. Vorgewählt ist immer „Ich“. Der Knopf nennt das Kind („Platz 2 für Kai buchen“). Dasselbe als „Mitspielen für“ bei offenen Spielen. | Buchen als, Person wählen |
| **Spiel von Kai** / **Kai ist dabei** / **Gebucht für Kai** | Marken an Spielen eines Kindes in Belegung und Terminen, statt „Dein Spiel“ und „Du bist dabei“. | |
| **Für** | Zeile oben auf Getränke, Veranstaltungen und Arbeitsdienst: „Ich“ und die Vornamen der vertretenen Personen, jeweils mit Mitgliedschaft. Im Detail einer Veranstaltung „Anmelden für“. Texte nennen dann das Kind („Für Kai eintragen“, „Kai ist angemeldet“, „Monat von Kai“). | Umschalter |
| **Du handelst für …** | Hinweis oben im Inhalt, solange man für eine vertretene Person handelt („Du handelst für Kai“). | Angemeldet als, Ansicht von |
| **Zurück zu mir** | Der Knopf im Hinweis, der wieder für die eigene Person handelt. | Abmelden, Wechseln |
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
| **Noch kein Mandat – der Vorstand meldet sich.** | Satz im Konto (Bank, Abrechnung), wenn es nie ein Mandat gab. Ein widerrufenes, erloschenes oder gesperrtes Mandat steht mit seiner Marke da („Mandat widerrufen · IBAN •••• 4321“). Für eine andere Person auch, wenn ihr Zahler kein aktives Mandat hat. | Es liegt noch kein SEPA-Mandat vor, Noch kein Mandat erteilt |
| **Die Lastschrift ist noch nicht eingerichtet. Bitte wende dich an den Vorstand.** | Satz im Onboarding, wenn der Mandatstext fehlt (Gläubigerdaten unvollständig). | Die Gläubigerdaten des Vereins fehlen noch |
| **Beträge in Euro** | Eingaben und Anzeigen immer in Euro („15,00“). Cent gibt es nur in der Datenbank. | Angaben in Cent |

## Einstellungen

Namen und Erklärungen der Einstellungen stehen in der Tabelle `einstellungen` (`bezeichnung`, `beschreibung`); wer eine Einstellung per Migration anlegt, schreibt sie dort nach diesen Begriffen. `packages/core/src/einstellungen.ts` legt nur Reihenfolge und Gruppen der Seite fest (`EINSTELLUNGS_GRUPPEN`). Die Oberfläche zeigt nie den Schlüssel (`buchung.vorlauf_tage`). Beträge gibt man in Euro ein, auch wenn der Schlüssel auf `_cent` endet.
