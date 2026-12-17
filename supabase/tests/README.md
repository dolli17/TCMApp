# Datenbank-Testsuite

pgTAP-Tests für Tabellen, Rechte und RPCs, aufgebaut im Umbau des Datenmodells
(`docs/datenmodell-zielbild.md`, Pakete 1 bis 8). Was aus den Tests vor dem
Umbau geworden ist, steht in `docs/umbau/alte-tests.md`.

## Ausführen

```bash
pnpm db:start          # lokaler Stack (Docker)
pnpm db:reset          # Migrationen und seed.sql neu einspielen
pnpm db:test           # supabase test db supabase/tests/*.sql
```

`pnpm db:test` nennt nur die Dateien dieser Ebene. Ohne Pfad ginge die CLI
auch in Unterordner.

## Aufbau

| Datei | Inhalt |
|---|---|
| `01_grundlagen.sql` | Helfer der Suite; RLS und Policy auf allen Tabellen; kein Schreibrecht für Clients auf den sieben Tabellen aus Paket 1; private Funktionen nur, wo Policies sie brauchen; `search_path` überall; `anon` sieht nichts; Einstellungen; Protokoll (Urheber, kein Leereintrag, ohne Notizen, nur volle Rechte, IBAN maskiert); Benachrichtigungen nur für den Empfänger |
| `02_rechte.sql` | `betroffene_person()` mit dem Kopf `x-tcm-person`; Vertretung bis zum Tag vor dem 18. Geburtstag, beendet, nachgeführt; `ist_mitglied`; `hat_rolle` endet mit der Mitgliedschaft, gilt beim Handeln für das Kind, nicht für Gesperrte; keine überschneidenden Mitgliedschaften; Zahler; was Minderjährige selbst dürfen; Zugang nach dem Austritt; Sichtbarkeit der Tabellen |
| `03_personen.sql` | RPCs aus Paket 1: `ich`, `mein_profil`, `person_aendern`, `verzeichnis`, die Verwaltung (`personen_uebersicht`, `person_akte`, `person_anlegen`, `person_aendern_verwaltung`, `person_sperren`, `mitgliedschaft_aendern`, `rolle_setzen`) und die RPCs für `member-login`; Regeln der Tabelle `personen`; E-Mail-Adresse aus Supabase Auth |
| `04_rechtstexte_merkmale_notizen.sql` | Rechtstexte (Fassungen, Schutz einer Fassung mit Zustimmung, Sichtbarkeit, `gilt_fuer`), Zustimmungen (für das Kind durch den Elternteil), Merkmale (Einwilligung nur durch den Elternteil, Wertarten, Verwaltung, Pflege der Arten), Notizen; dazu die Helfer für Paket 2 |
| `05_antrag.sql` | Mitgliedsantrag: Familie, einzeln entscheiden, bestehende Person, Regeln des Formulars, Grenzen gegen Missbrauch, Bestätigung und 24 Stunden, Spam, Akte mit Dubletten, Antrag aus dem Konto (geht einem unbestätigten Formularantrag vor), Wiedereintritt, Zurückziehen, Aufräumen alter Anträge, `zugang_protokollieren` |
| `06_onboarding.sql` | Schritte des Onboardings, Abschluss für sich und das Kind, fehlende Stammdaten, `ich()` mit `onboarding_offen`, Zugang für das Kind, Vertretung durch die Verwaltung, 18. Geburtstag |
| `07_lebenslauf.sql` | Kündigung, Beenden durch den Vorstand, Austritt, Konto löschen (Hindernisse, Anonymisierung, Verwaltung, Kind, Gesperrte), Erinnerung an ungenutzte Konten, Wiedereintritt ohne alte Rollen |
| `08_beitraege.sql` | Beitragsarten (Stammdaten, Nachfolge, Pflege, stilllegen), Preise mit Sperre, Staffel, Übersicht, Zuordnung (erste, Wechsel zum 01.01., Korrektur, entfernen), eine Art je Zeitraum, doppelte Forderung, `mein_beitrag`, Beitragsart im Antrag, Lesen und Schreiben aller Tabellen des Pakets, jede RPC nur mit vollen Rechten; dazu die Helfer für Paket 3 |
| `09_beitragsgemeinschaft_schluessel.sql` | Paar bilden und auflösen, Austritt eines Partners zum 30.06. und zum 31.12., Schlüssel mit Pfand (ja, nein, bezahlt, Austritt, abhaken) |
| `10_beitragslauf.sql` | Beiträge nachziehen: je Mitgliedschaft eine Forderung, Neueintritt, Staffel und Rundung, Preis 0, fehlender Preis, Wechsel, Laufzeit, Alter mit Nachricht ab dem 01.12., Vorschau gleich Lauf, Sammeleintrag, Nachricht am 01.01., Cron |
| `11_mandate.sql` | IBAN prüfen, Mandat vorschauen, erteilen (abgewiesene Fälle), ersetzen, Zahlen beenden, erfassen, widerrufen, sperren und entsperren, Bankverbindung und Mandat unveränderlich, `zahler_setzen`, `braucht_mandat`, `mein_mandat`, die IBAN liest niemand direkt, Protokoll ohne IBAN; dazu die Helfer für Paket 4 |
| `12_forderungen_zahlungen.sql` | Stand ohne Lastschrift, Zahlungen nur anlegen, keine Teilzahlung, Zahlung, Erlass und Storno von Hand je Stand, Stapel alles oder nichts, Forderung anlegen, Zahlung zurücknehmen, Lesen, Protokoll, nur volle Rechte |
| `13_einzug.sql` | Bankarbeitstage, Einzug anlegen und ankündigen (Mindestbetrag, Mandat, Zahler, eine lebende Lastschrift je Forderung), Stände schalten, Datei erzeugen, vermerken, verwerfen, einreichen, abbrechen, abgelehnt, Von Hand im Entwurf und nach der Datei, Mandat ersetzen oder sperren mit geplanten Lastschriften, Bucket `sepa`, Lesen und Rechte |
| `14_rueckgaben_laeufe.sql` | Rückgabe mit allen Folgen vor und nach „eingezogen“, Gebühr und Sperre, Klärung auflösen, Rückläufer im nächsten Einzug, eingezogen nach fünf Bankarbeitstagen, Erlöschen, Monatslauf, Lese-RPCs für Zahler und Verwaltung, Rechte der Läufe, Ergänzungen an Onboarding, Konto löschen, `ich` und `beitraege_vorschau` |
| `15_plaetze.sql` | Stammdaten der Arten und Einstellungen, keine Überschneidung auch als Tabellenbesitzer, Sorte der Art, Regeln der Belegung und der Mitspieler, Lesen und Schreiben der fünf Tabellen, Sichtbarkeit nach sieben Tagen und Spalten für Mitglieder, Plätze und Arten pflegen (nur volle Rechte), `plaetze_aktiv`, `belegungsarten_aktiv`, `belegung_text`, `belegung_melden`; dazu die Helfer für Paket 5 |
| `16_buchungen.sql` | Anlegen mit allen Prüfungen (Zeit, Kontingent, Platz belegt oder stillgelegt, Mitspieler Mitglied und einmalig, `p_sucht` leer, Mengengrenze), Buchen und Stornieren für ein Kind, Stornieren und Austragen mit Nachrichten, Sperre der Zeile, `meine_buchungen`, `tagesplan`, Protokoll, Onboarding, `anon` und Theke |
| `17_mitspieler_suche.sql` | Mitspielen, Suche ein und aus (Mindestbesetzung), `offene_spiele`, Suchfilter nach LK und Damen/Herren, Besetzung ändern (auch nach Spielbeginn), Mengengrenze der Besetzung, „spielt schon“ |
| `18_platzverwaltung.sql` | Rechte der Platzverwaltung, Sperrungen anlegen, ändern und aufheben, Verdrängen (ein Wortlaut, Suche endet, Gastgebühr), Sperrung über schon Gespieltes, Serien mit Vorschau, Ändern, Beenden und Absagen (nur Termine, die noch nicht begonnen haben), Umsetzen, `plaetze_uebersicht`, Protokoll, Austritt |
| `19_gastgebuehr.sql` | Gastgebühr erst mit Spielbeginn durch den Lauf, je Gast eine, einmal je Buchung, Zahler bei Kindern und Mitgliedschaft vom Spieltag, Berichtigung nur mit vollen Rechten, im Einzug, bezahlt und erlassen, Gebühr 0 |
| `20_getraenkekarte.sql` | Preise (eingefroren, nicht rückwirkend, geplant, Berliner Datum, zurücknehmen, Verlauf), Karte (aktiv mit Preis, stillgelegt, offenes Onboarding, Theke), Lesen und Schreiben der vier Tabellen, `getraenk_speichern` (Kategorie bleibt, doppelter Name, ohne Preis), Sortieren, Übersicht, jede RPC der Verwaltung nur mit vollen Rechten; dazu die Helfer für Paket 6 |
| `21_entnahmen.sql` | Buchen mit jeder Prüfung, Regeln der Tabelle, selbst nur als Mitglied, Elternteil für Kind, Kind ohne Erlaubnis, Theke und Verwaltung buchen für andere, Storno je Rolle mit Fenster, Fenster 0 und fehlender Einstellung, Sperre von Monat und Zeile, Protokoll, `meine_entnahmen` und `meine_getraenke_summe`, Lesen, Sperre des abgerechneten Monats (auch Verschieben heraus) |
| `22_getraenkemonat.sql` | Abrechnung des Getränkemonats (eine Forderung je Person, Sammeleintrag, Sperre), einmal je Monat auch nach Erlass und Storno, Nachholen, nur Stornierte, Ausgetretene und Gesperrte, ein Monat scheitert, Monatslauf mit Lastschrift, `entnahmen_zur_forderung`, `getraenkemonate`, Konto löschen, Rechte |
| `23_veranstaltungen.sql` | Stammdaten und Regeln der Tabellen, Speichern mit allen Prüfungen (auch nach dem Schluss), Veröffentlichen, Absagen, Löschen, Anmelden mit Gruppe und Warteliste, Ändern, Abmelden, Nachrücken nur für Mitglieder, `mein_wartelistenplatz`, Rundnachrichten (Empfänger, keine Doppel), Erinnerung (auch wann nicht und wann zurückgesetzt), Entwurf, eigene Forderung in `veranstaltungen_fuer_mich`, Verwaltung der Anmeldungen, „nachgerückt“ nur beim echten Nachrücken, Protokoll, Rechte; dazu die Helfer für Paket 7 |
| `24_veranstaltungsgebuehr.sql` | Gebühr erst mit dem Schluss durch den Lauf, keine davor, eine je Anmeldung, Abmelden und Ändern danach (bezahlt, erlassen, in der Bankdatei), Absage mit Sammelnachricht, Lauf ohne Gebühr (fasst nichts an), Gebühr steht fest (auch vor dem Lauf und ohne Gebühr), bezahlt nur mit dem Unterschied (Nachtrag, Erstatten), Abmelden zwischen Schluss und Lauf |
| `25_arbeitsdienst.sql` | Soll (Regel, erstes Jahr, Wiedereintritt, Wechsel, ohne Regel) und Ist, Einsatz bestätigen, berichtigen, zurücknehmen und nachtragen (eigene Stunden im Protokoll), Pflichtstunden in `beitragsarten_uebersicht`, abgewiesene Fälle, Abmelden mit bestätigten Stunden, Stunden ohne Einsatz, Regeln, Abrechnung (ausgetreten, gesperrt, erfüllt, Sammeleintrag, zweiter Lauf), Sperre nach der Abrechnung, `mein_arbeitsdienst` und `meine_arbeitsstunden`, Austritt meldet ab (auch zwischen Schluss und Lauf), Konto löschen, Verschieben nach der Abrechnung, Sperre des Jahres, Rechte und Sichtbarkeit, Lesen der Tabellen mit `x-tcm-person` |
| `26_theke.sql` | Thekengeräte anlegen, stilllegen und auflisten, `ist_theke` nur mit aktivem Gerät, `ich` und Melden an der Theke, Rechte, Buchen und Stornieren mit dem Gerät an der Entnahme, was die Theke liest (Verzeichnis auch mit künftigem Austritt, keine Personen, Mitgliedschaften, Rollen), die Anmeldung eines Geräts lässt sich keiner Person zuordnen |
| `27_einstellungen.sql` | Lesen nur für die Verwaltung (verborgene Gruppen), `einstellungen_setzen` mit Rechten, Normalfall, jeder Prüfung (Wertart, Länge, Grenzen, Liste, IBAN, Öffnung vor Schluss), alles oder nichts, Aufbewahrung des Protokolls |
| `28_benachrichtigungen.sql` | Katalog (jede gemeldete Art steht darin, Kanäle, Fremdschlüssel, Setzen mit Pflichtmail), `ist_testadresse`, `mail_zustellbar` und `push_zustellbar`, Umleitung an den Vertreter ohne Doppel, `meine_benachrichtigungen`, Gelesen, Push-Geräte (anmelden, umziehen, abmelden, aktiv, lesen, beim Löschen des Kontos), Onboarding-Schritt `einstellungen` |
| `29_versand.sql` | Abholen nur für den Dienst, Mails und Pushes abholen (Bündeln, je Empfänger höchstens 20, Pflichtmail verfällt nicht, Unzustellbares wird verworfen), Freigeben innerhalb einer Stunde, Gerät stilllegen, Zeitgeber in pg_cron, Aufräumen nach drei Monaten |
| `30_schluss.sql` | Prüfungen über den ganzen Stand: `anon` wird überall abgewiesen (mit Ausnahmeliste), künftige Funktionen und Tabellen ohne Rechte, kein `current_date`, keine Umschreibungen ae/oe/ue/ss, jeder Freitext mit Längenregel, jede gelesene Einstellung gibt es, Sammelmodus nur in den Läufen |
| `31_sammel.sql` | Sammel-Migration der Phase 2 (S1 bis S12): „Bankdatei erzeugt“, Beträge der Einstellungen in Euro, LK in den Stammdaten, `pflichtmail` und `betrifft_vorname` im Versand, bestätigte Kündigung im Profil, `eingeladen_am` als letzter Versand, Vertreter lädt sein Kind ein, Stunden ab 0,25 (seit Teil 21 ganze Stunden), deutsche Anführungszeichen, gesperrte Personen im Stand der Anmeldung, Akte ohne `import_hinweise` |
| `32_sammel_2.sql` | Zweite Sammel-Migration (S1 bis S12): Wiederaufnahme mit neuer Mitgliedschaft und erneuter Zustimmung, Kinderzugang pausieren, Filter „Ohne Mandat“, Summen der Forderungen, nur ganze Stunden, gescheiterter Versand, Zahler im Beitrag, kein Mandatsschritt für Kinder, Storno-Minuten der Getränke, Lesen für die Verwaltung (Sperrungen, Belegungsarten, Arbeitsstunden), Reihenfolge im Tagesplan, deutsche Anführungszeichen |
| `33_schlusspaket.sql` | Schlusspaket vor der Gesamtprüfung (Teil 23, Z-a und Z-b): Zustimmungen zu Texten für alle bleiben nach einer Wiederaufnahme stehen, `erteilt_von` gilt weiter für alle Texte, `personen_anzahl` zählt wie `personen_uebersicht` (je Filter, mit Suche, ohne die Grenze von 1000 Zeilen, nur volle Rechte) |
| `34_rueckmeldungen.sql` | Ideen & Fehler (TCM-100): Einreichen mit eigener Stimme und allen Prüfungen, wer darf (ohne Mitgliedschaft, minderjährig, Kopf wirkt nicht, Theke, gesperrt), höchstens 5 in 24 Stunden, `ideen` ohne Namen und Fehler mit Sortierung, Stimme setzen und zurücknehmen, Liste und Entfernen nur mit vollen Rechten, Protokoll, kein direkter Zugriff, Konto löschen |
| `35_namen_sichtbar.sql` | Namen im Belegungsplan (TCM-120): Einstellung `buchung.namen_sichtbar` (nur Vorstand und App Admins ändern), `tagesplan` ohne Namen für Fremde, Beteiligte samt Eltern und die Platzverwaltung sehen alles, Sperrung und Training unverändert, Suche mit freiem Platz (passt, passt nicht, voll) in `tagesplan` und `offene_spiele`, `mitspieler` und `belegungen.person_id` direkt, `person_belegungen` für die Akte |
| `99_runtests.sql` | Führt die Suite aus |

Die Dateien `01` bis `35` **definieren nur Funktionen** `tests.test_…`.
Ausgeführt wird alles in `99_runtests.sql`, jede Funktion in einer eigenen
Transaktion, die danach zurückgerollt wird.

## Regeln für neue Tests

Spezifikation 1.6: Jede RPC hat den Normalfall, einen abgelehnten Fall der
Regel, „unangemeldet wird abgewiesen“ und „eine fremde Person wird
abgewiesen“. Jede Tabelle hat einen Test, dass `authenticated` nicht direkt
schreibt und nur die eigenen Zeilen liest.

## Helfer

| Helfer | Zweck |
|---|---|
| `tests.person(vorname, rolle, zugang, mitglied, geburtsdatum)` | Person für einen Test; Vorgabe erwachsen, mit Zugang, Mitglied |
| `tests.kind(vertreter, zugang, geburtsdatum)` | Kind mit Vertretung und Zahler; Vorgabe zehn Jahre, ohne Zugang |
| `tests.anmeldung(email)` | Konto in `auth.users` |
| `tests.act_as(auth_id)` | als angemeldetes Konto, Rolle `authenticated` |
| `tests.act_as_fuer(auth_id, kopf)` | dazu der Kopf `x-tcm-person` |
| `tests.act_as_anon()` | als Besucher, Rolle `anon` |
| `tests.als(auth_id, kopf)` | nur die Anmeldung setzen, Rolle bleibt `postgres`; für Funktionen in `private`, die `authenticated` nicht aufrufen darf |
| `tests.texte()` | legt alle Rechtstexte still und zwei eigene an: `t_satzung` (mitglieder), `t_datenschutz` (alle) |
| `tests.zustimmen(person, von)` | Zustimmung zu allen aktiven Texten, erteilt von `von` (Vorgabe: die Person) |
| `tests.merkmalsarten()` | legt alle Merkmale still und drei eigene an: `t_foto`, `t_mail`, `t_intern` |
| `tests.antrag_erwachsen(…)`, `tests.antrag_kind(vorname)` | Personen für das Antragsformular |
| `tests.antrag_einreichen(personen, ip)`, `tests.antrag_bestaetigt(personen)` | Formular einreichen wie die Edge Function, auf Wunsch gleich bestätigen |
| `tests.antragszeile(antrag, vorname)` | ID einer Person im Antrag |
| `tests.passwort(auth_id)`, `tests.onboarding_offen(person)` | Passwort setzen, Onboarding öffnen |
| `tests.nur_noch(person)` | nur diese Person behält volle Rechte |
| `tests.jahr()` | das laufende Jahr in Europe/Berlin |
| `tests.beitragsart(preis, angaben)` | eigene Beitragsart, Preis ab 1970 (null: ohne Preis); `angaben` wie `name`, `gemeinschaft`, `alter_hoechstens`, `laufzeit_jahre`, `nachfolge_id`, `im_antrag`, `aktiv` |
| `tests.paarart(preis, nachfolge_preis)` | Paar-Art mit eigener Nachfolge |
| `tests.mitglied_ab(vorname, beginn, geburtsdatum)` | Mitglied ohne Zugang mit Beginn an einem bestimmten Tag |
| `tests.mitgliedschaft(person)`, `tests.zuordnen(person, art)` | jüngste Mitgliedschaft; Zuordnung ab ihrem Beginn, direkt |
| `tests.lauf(stichtag)` | `private.beitraege_nachziehen` wie über pg_cron, ohne Anmeldung |
| `tests.beitrag(person, jahr)`, `tests.beitraege(person, jahr)`, `tests.art_am(person, tag)` | Betrag und Zahl der Beitragsforderungen eines Jahres, gültige Art an einem Tag |
| `tests.glaeubiger()`, `tests.ohne_glaeubiger()` | Gläubigerdaten setzen (erfunden) oder leeren; der Seed setzt sie |
| `tests.iban(nr)` | erfundene deutsche IBAN mit gültiger Prüfziffer, Konto `nr` |
| `tests.mandat(person, nr, erteilt_am)` | Mandat auf Papier, direkt über `private.mandat_anlegen` |
| `tests.forderung(person, betrag, faellig, art)`, `tests.bezahlen(forderung, weg)` | Forderung ohne Mitgliedschaft; Zahlung von Hand über den vollen Betrag |
| `tests.zahler(vorname, nr, betrag)` | Mitglied mit Mandat und einer einziehbaren Forderung |
| `tests.einzug(tag, arten)`, `tests.lastschrift(einzug, zahler)` | Einzug von Hand anlegen (Vorgabe: frühester Tag); die lebende Lastschrift eines Zahlers |
| `tests.einreichen(einzug)`, `tests.zurueckdatieren(einzug, tage)`, `tests.eingezogen(einzug, tage)` | Datei erzeugt und eingereicht an den RPCs vorbei; Einzugstag in die Vergangenheit; alles eingezogen |
| `tests.rueckgabe(lastschrift, angaben)` | Rückgabe über `rueckgabe_erfassen` als Vorstand |
| `tests.platz(aktiv)` | eigener Platz, Vorgabe aktiv |
| `tests.art(schluessel)` | Id einer Belegungsart |
| `tests.slot(tage, stunde)` | heute plus `tage`, zur vollen Stunde in Europe/Berlin |
| `tests.buchung(platz, beginn, person, art, mitspieler, gaeste)`, `tests.sperrung(platz, von, bis, art)` | Belegung direkt in der Tabelle, an den RPCs vorbei |
| `tests.setze(schluessel, wert)` | eine Einstellung für die Dauer des Tests |
| `tests.name(person)` | Name einer Person, auch nach dem Rollenwechsel (Zeitpunkte und Plätze dagegen vorher berechnen) |
| `tests.sperrmodi(belegung)` | Sperrmodi auf der Zeile einer Belegung (pgrowlocks) |
| `tests.spieler(lk, geschlecht, rolle)`, `tests.suche(...)`, `tests.sieht(auth, belegung)`, `tests.plan_zeile(auth, belegung)` | Suche anlegen und prüfen, wer sie sieht |
| `tests.gastgebuehren(belegung)` | Zahl der nicht stornierten Gastgebühren |
| `tests.forderungen_der_belegung(belegung)` | Zahl aller Forderungen einer Belegung, auch stornierter |
| `tests.spielbeginn(belegung)` | lässt eine Buchung vor 10 Minuten beginnen, eine Stunde lang |
| `tests.lauf()` | der Lauf der Gastgebühr, wie pg_cron ihn startet |
| `tests.heutiger_serientermin(serie)` | legt einer Serie einen heutigen Termin an, der schon begonnen hat (00:00 bis 23:59) |
| `tests.wochentag(tage)` | Wochentag eines Tages ab heute, wie `serien.wochentag` zählt |
| `tests.getraenk(name, preis, kategorie)` | Getränk direkt in der Tabelle, Preis seit 30 Tagen (null: ohne Preis) |
| `tests.theke(name)` | Thekengerät: Anmeldung ohne Person mit aktiver Zeile in `kiosk_geraete` |
| `tests.entnahme(person, getraenk, angelegt_am, menge, quelle)` | Entnahme direkt in der Tabelle, Preis 200; den Monat setzt der Trigger |
| `tests.monat_vor(n)`, `tests.mitte(monat)` | Monatserster n Monate vor dem laufenden; Mitte eines Monats, 12 Uhr in Berlin |
| `tests.sperrmodi_entnahme(id)` | Sperrmodi auf der Zeile einer Entnahme (pgrowlocks) |
| `tests.abrechnen(stichtag)` | `private.getraenke_abrechnen` wie im Monatslauf, ohne Anmeldung |
| `tests.getraenkeforderungen(person)` | Getränkeforderungen einer Person, auch stornierte |
| `tests.veranstaltung(art, plaetze, gebuehr, begl, beginn, schluss, stand)` | Veranstaltung direkt in der Tabelle, Vorgabe ein veröffentlichtes Fest in sieben Tagen |
| `tests.anmelden(auth, veranstaltung, begl, kopf)`, `tests.anmeldestand(veranstaltung, person)` | Anmelden über die RPC als Konto (mit Kopf `x-tcm-person`); Stand einer Anmeldung |
| `tests.nachrichten(veranstaltung, empfaenger, art)` | Zahl der Benachrichtigungen zu einer Veranstaltung |
| `tests.speichern_sql(…)` | Aufruf von `veranstaltung_speichern` als SQL-Text für `als_wirft` |
| `tests.als_wirft(auth, sql, code, meldung, text)`, `tests.als_lebt(auth, sql, text)` | `throws_ok` und `lives_ok` als Konto, danach wieder `postgres` |
| `tests.gebuehren(veranstaltung, person)`, `tests.gebuehr(veranstaltung, person)` | Zahl der nicht stornierten Gebühren; die jüngste |
| `tests.schluss_vorbei(veranstaltung)`, `tests.gebuehrenlauf()` | Anmeldeschluss in die Vergangenheit; der Lauf wie über pg_cron |
| `tests.dienstart(stunden, erstes)` | Beitragsart mit Regel ab 2000 |
| `tests.pflichtig(art, beginn, rolle)` | Person mit Zugang, Mitglied ab `beginn`, der Art zugeordnet |
| `tests.einsatz(beginn)` | vergangener Arbeitseinsatz, drei Stunden |
| `tests.anmeldung_direkt(veranstaltung, person, stand)`, `tests.stunden_direkt(person)` | Anmeldung und Stunden direkt in der Tabelle |
| `tests.setzen_wirft(auth, werte, meldung, text)` | `einstellungen_setzen` als Konto, erwartet 22023 mit der Meldung |
| `tests.mailadresse(person)`, `tests.mailwahl(person, wert)` | zustellbare Adresse (`@zztest-verein.de`, keine Testadresse); Merkmal `mailbenachrichtigung` setzen |
| `tests.geraet(person, token, anbieter)` | Push-Gerät direkt in der Tabelle |
| `tests.art_argumente()` | jede Art, die eine Funktion an die Melde-Hilfen übergibt (für den Abgleich mit dem Katalog) |
| `tests.mails_abholen(limit)`, `tests.pushes_abholen(limit)` | Abholen wie der Dienst (`service_role`), Ergebnis als jsonb |
| `tests.zeile(ergebnis, person)`, `tests.nachricht(person, art, alter, text)` | Zeile eines Empfängers im Ergebnis; Benachrichtigung direkt in der Tabelle, auf Wunsch älter |
| `tests.ohne_kommentare(text)`, `tests.texte_der_funktionen()` | Quelltext ohne Kommentare; alle Zeichenketten in Funktionen, die wie Text für Menschen aussehen |

Nach einem Wechsel auf `authenticated` oder `anon` besteht **kein** Zugriff
mehr auf das Schema `tests`. Vor jedem weiteren Helfer deshalb zurück:

```sql
perform set_config('role', 'postgres', true);
```

## Umbenannte Testfunktionen

`create or replace` legt die neue Funktion an, löscht die alte aber nicht. Sie
läuft in der Suite weiter mit. Nach jedem Umbenennen oder Löschen einer
Testfunktion deshalb `pnpm db:reset`.
