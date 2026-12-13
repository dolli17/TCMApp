# Umbau, Teil 3: Beiträge

Stand: 08.12.2026 · Status: **Entwurf.** Fachliche Grundlage ist `docs/datenmodell-zielbild.md`, Abschnitt „Beiträge“. Die Regeln für den ganzen Umbau stehen in Teil 1, Abschnitt 1, und gelten unverändert. Was hier nicht steht, wird nicht mitgebaut; fällt etwas auf, kommt es als Frage in den PR.

Wer umsetzt, liest zuerst: `CLAUDE.md`, `supabase/CLAUDE.md`, das Zielbild, Teil 1 (Abschnitte 1 und 3), Teil 2 (Abschnitte 4.4 und 7.3), dann dieses Dokument.

## 1. Umfang und Grenzen

**In Paket 3:**

- Beitragsarten, Preise, Staffel für das Jahr des Eintritts
- Zuordnung der Beitragsart zur Mitgliedschaft, Wechsel zum 01.01., Wechsel mit dem Alter
- Beitragsgemeinschaft für Paare
- der tägliche Lauf „Beiträge nachziehen“ und die Vorschau
- Schlüssel und Schlüsselpfand
- Beitragsart im Antrag und bei der Annahme
- **die Tabelle `forderungen`,** vorgezogen aus Paket 4, weil Beiträge und Pfand Forderungen erzeugen

**Was sich gegenüber heute grundsätzlich ändert:**

| Heute | Neu |
|---|---|
| Zuordnung je Mitglied und Jahr, ohne Fortschreibung; ohne neue Zuordnung entsteht im Folgejahr still nichts | Zuordnung an der Mitgliedschaft mit „gültig ab“ und „gültig bis“; sie gilt, bis sie endet |
| mehrere Beitragsarten je Mitglied, summiert in einer Forderung | genau eine Beitragsart je Mitgliedschaft und Zeitraum |
| Lauf von Hand, einmal im Jahr, für alle mit Stand „aktiv“ | täglicher Lauf, je laufender Mitgliedschaft die fehlende Forderung des Jahres |
| Eintritt im Jahr: voller Beitrag, anteilig nur von Hand als Sonderbetrag | Staffel je Beitragsart |
| Sonderbetrag je Mitglied und Jahr | entfällt; wer nichts zahlt, bekommt eine Beitragsart mit Preis 0 |
| Fälligkeit am 15.01. laut Einstellung | fällig mit der Entstehung, also im nächsten Einzug |
| Schlüsselpfand als Beitragsart, jedes Jahr erneut in der Forderung | Merkmal der Mitgliedschaft, eine Forderung einmalig |
| fehlender Preis bricht den ganzen Lauf ab | die betroffene Zuordnung wird übersprungen und in der Vorschau gemeldet |

**Nicht in Paket 3:**

| Was | Kommt in |
|---|---|
| Zahlungen, Einzüge, Lastschriften, Rückgaben, Mandate; der berechnete Stand einer Forderung; Forderungen von Hand; Lesen der Forderungen für Person und Verwaltung | Paket 4 |
| „Ohne Mandat“ in der Vorschau | Paket 4 |
| Arbeitsdienst-Regeln (heute je Beitragsart) | Paket 7 |

## 2. Tabellen

### 2.1 `beitragsarten` (bisher `fee_types`)

| Spalte | Typ | Bisher | Anmerkung |
|---|---|---|---|
| `id` | uuid pk | | |
| `code` | text, eindeutig, `^[a-z0-9_]+$` | `code` | nach dem Anlegen nicht änderbar |
| `name` | text, Pflicht, höchstens 100 | `name` | |
| `beschreibung` | text, höchstens 500 | `description` | |
| `gemeinschaft` | enum `gemeinschaftsart` (keine, paar) | neu | später `familie` |
| `alter_hoechstens` | integer, 0 bis 120 | neu | die Art gilt bis zu diesem Alter; leer: keine Grenze |
| `laufzeit_jahre` | integer, 1 bis 10 | neu | die Art gilt nur so viele Kalenderjahre, gezählt ab dem Jahr von `gueltig_ab`; leer: unbegrenzt |
| `nachfolge_id` | uuid → beitragsarten | neu | die Art, auf die gewechselt wird, wenn die Altersgrenze überschritten, die Laufzeit um oder die Gemeinschaft beendet ist |
| `im_antrag` | boolean, Vorgabe true | neu | erscheint im Antragsformular |
| `aktiv` | boolean, Vorgabe true | `active` | |
| `reihenfolge` | integer | `sort_order` | |
| `angelegt_am`, `geaendert_am` | | | |

**Regeln:**

- Hat eine Art `alter_hoechstens`, `laufzeit_jahre` oder `gemeinschaft <> 'keine'`, ist `nachfolge_id` Pflicht.
- Die Nachfolge ist nicht die Art selbst, hat `gemeinschaft = 'keine'` und selbst weder Altersgrenze noch Laufzeit.
- Lesen: jede angemeldete Person die aktiven, volle Rechte alle.

**Seed:**

| code | Name | Gemeinschaft | Alter höchstens | Laufzeit | Nachfolge | im Antrag | Preis 2026 und 2027 |
|---|---|---|---|---|---|---|---|
| `erwachsener` | Erwachsener | keine | | | | ja | 190,00 |
| `erwachsener_passiv` | Erwachsener Passiv | keine | | | | ja | 70,00 |
| `jugend` | Kinder und Jugendliche | keine | 17 | | `erwachsener` | ja | 90,00 |
| `student` | Student | keine | | | | ja | 110,00 |
| `paare` | Erwachsener Paare | paar | | | `erwachsener` | ja | 150,00 |
| `schnuppern` | Erwachsener-Schnuppern | keine | | 1 | `erwachsener` | ja | 80,00 |
| `beitragsbefreit` | Beitragsbefreit | keine | | | | nein | 0,00 |
| `ehrenmitglied` | Ehrenmitglied | keine | | | | nein | 0,00 |
| `trainer` | Trainer | keine | | | | nein | 0,00 |

Wer nichts zahlt, bekommt eine dieser Arten mit dem Preis 0. Sie wird einmal zugeordnet und gilt, bis der Vorstand sie wechselt. Einen abweichenden Betrag je Mitglied gibt es nicht mehr (bisher `override_amount_cents`). Die Preise von 2026 stehen auch für 2027; die echten trägt der Vorstand ein. Für „Student“ gibt es weder Altersgrenze noch Nachweis.

`schluesselpfand` gibt es als Beitragsart nicht mehr.

### 2.2 `beitragspreise` (bisher `fee_prices`)

`beitragsart_id` (cascade), `gueltig_ab_jahr` (1970 bis 2200), `betrag_cent` (0 bis 500000), `angelegt_am`. Primärschlüssel (`beitragsart_id`, `gueltig_ab_jahr`). Ein Preis gilt ab seinem Jahr; maßgeblich ist der jüngste mit `gueltig_ab_jahr <= Jahr` (`private.beitragspreis(p_beitragsart uuid, p_jahr integer) → integer`, leer, wenn es keinen gibt).

### 2.3 `beitragsstaffeln` (neu)

`id`, `beitragsart_id` (cascade), `monat_von`, `monat_bis` (1 bis 12, `von <= bis`), `anteil_prozent` (0 bis 100), `angelegt_am`.

- Je Beitragsart überschneiden sich keine zwei Zeilen (Ausschlussregel über `int4range(monat_von, monat_bis, '[]')`).
- Der Monat ist der des Beginns der Mitgliedschaft. Deckt keine Zeile den Monat, gilt 100 %.
- Seed: keine Zeilen. Der Vorstand stellt die Staffel ein.

### 2.4 `beitragszuordnungen` (bisher `member_fees`)

| Spalte | Typ | Anmerkung |
|---|---|---|
| `id` | uuid pk | |
| `mitgliedschaft_id` | uuid, Pflicht, cascade | bisher `member_id` |
| `beitragsart_id` | uuid, Pflicht, restrict | |
| `gueltig_ab` | date, Pflicht | |
| `gueltig_bis` | date | leer: bis auf Weiteres |
| `hinweis` | text, höchstens 500 | bisher `note`; interner Vermerk des Vorstands |
| `berechnet_bis` | date | bis zu diesem Tag ist die Zuordnung abgerechnet |
| `wechsel_gemeldet_am` | timestamptz | die Nachricht zum Wechsel mit dem Alter ist raus |
| `angelegt_am`, `geaendert_am`, `angelegt_von` | | |

**Regeln:**

- `gueltig_bis is null or gueltig_bis >= gueltig_ab`.
- Je Mitgliedschaft überschneiden sich keine zwei Zuordnungen (Ausschlussregel über `daterange`). Es gibt also zu jedem Tag höchstens eine Beitragsart.
- `gueltig_ab` ist der Beginn der Mitgliedschaft oder ein 01.01. `gueltig_bis` ist ein 31.12. oder das Ende der Mitgliedschaft. Diese Regel prüfen die RPCs, nicht die Tabelle.
- Lesen: wer für die Person der Mitgliedschaft handeln darf, ihr Zahler (`sieht_abrechnung_von`), und volle Rechte.
- `hinweis` ist ein interner Vermerk (Entscheidung 11, Frage 8). `authenticated` hat das Leserecht nur auf die übrigen Spalten; die Verwaltung liest den Hinweis über `beitragszuordnungen(…)`, `mein_beitrag` liefert ihn nicht. Anders `forderungen.storno_grund`: Er ist eine Auskunft an das Mitglied und bleibt für Person und Zahler lesbar.

### 2.5 `beitragsgemeinschaften` (neu)

`id`, `art` (`gemeinschaftsart`, nicht `keine`), `angelegt_am`, `angelegt_von`, `aufgeloest_am`.

- `mitgliedschaften.beitragsgemeinschaft_id` (aus Paket 1) bekommt den Fremdschlüssel, `on delete set null`.
- Eine Gemeinschaft der Art `paar` hat genau zwei Mitgliedschaften verschiedener Personen. Das prüfen die RPCs.
- Später trägt diese Tabelle für die Familie einen gemeinsamen Zahler und eine gemeinsame Forderung. Jetzt nicht.
- Lesen: volle Rechte; die Mitglieder der Gemeinschaft über `mein_beitrag`.

### 2.6 `forderungen` (bisher `charges`), vorgezogen aus Paket 4

| Spalte | Typ | Bisher | Anmerkung |
|---|---|---|---|
| `id` | uuid pk | | |
| `person_id` | uuid, Pflicht, restrict | `member_id` | wen die Forderung betrifft |
| `mitgliedschaft_id` | uuid, restrict | neu | gesetzt bei Beitrag und Pfand |
| `art` | enum `forderungsart` | `kind` | beitrag, schluesselpfand, getraenke, gastgebuehr, veranstaltung, arbeitsdienst, bankgebuehr, sonstiges |
| `zeitraum` | text, höchstens 20 | `period_label` | beim Beitrag das Jahr, etwa `2027` |
| `betrag_cent` | integer > 0 | `amount_cents` | Forderungen über 0 gibt es nicht |
| `bezeichnung` | text, Pflicht, höchstens 200 | `description` | |
| `faellig_ab` | date, Pflicht | `due_date` | |
| `beitragszuordnung_id` | uuid, set null | neu | Herkunft beim Beitrag |
| `storniert_am`, `storniert_von`, `storno_grund` | timestamptz, uuid, text | Stand `waived` | |
| `angelegt_am`, `geaendert_am` | | | |

- **Kein Stand, kein Zahler.** Der Stand wird in Paket 4 aus Zahlungen und Lastschriften berechnet. Der Zahler ist `private.zahler_von(person_id)` zum Zeitpunkt des Einzugs.
- Eindeutig: (`beitragszuordnung_id`, `zeitraum`), solange nicht storniert. Das trägt die Wiederholbarkeit des Laufs.
- Weitere Herkunftsspalten (Belegung, Veranstaltung, Getränkemonat) ergänzen die jeweiligen Pakete.
- Lesen: `private.sieht_abrechnung_von(person_id)` oder volle Rechte. RPCs zum Lesen kommen in Paket 4.
- Protokoll wie heute: Bezeichnung, Betrag, Zeitraum; Sammeleintrag für den Lauf.

**Zwei Hilfsfunktionen, die Paket 4 erweitert:**

- `private.forderung_bezahlt(p_id uuid) → boolean`: in Paket 3 immer `false`. Paket 4 ersetzt den Körper.
- `private.forderung_stornieren(p_id uuid, p_grund text)`: setzt `storniert_*`. Paket 4 ergänzt die Sperre „nicht, solange die Forderung in einer eingereichten Lastschrift steckt“.

### 2.7 Änderungen an bestehenden Tabellen

| Tabelle | Änderung |
|---|---|
| `mitgliedschaften` | Fremdschlüssel für `beitragsgemeinschaft_id`; neue Spalten `pfand_rueckgabe_am date` und `pfand_vor_app boolean not null default false` (Altbestand: Pfand vor der App bezahlt, Berichtigung in PR #218) |
| `antragspersonen` | Fremdschlüssel für `gewuenschte_beitragsart_id`, `on delete set null` |

Neue Einstellung: `schluessel.pfand_cent` (Vorgabe 5000). Die alten Einstellungen `fees.annual_run_month` und `fees.annual_run_day` gibt es nicht mehr.

## 3. Beitragsarten pflegen

Alle für volle Rechte.

| RPC | Was | Ersetzt |
|---|---|---|
| `beitragsart_speichern(p_id uuid, p_daten jsonb)` → uuid | anlegen (`p_id` leer) oder ändern. Schlüssel: `code` (nur beim Anlegen), `name`, `beschreibung`, `gemeinschaft`, `alter_hoechstens`, `nachfolge_id`, `im_antrag`, `reihenfolge`. Unbekannte Schlüssel werden abgewiesen. `gemeinschaft` lässt sich nicht mehr ändern, sobald es Zuordnungen gibt. Meldungen wie heute: „Der Name ist Pflicht.“, „Der Code ist Pflicht.“, „Diese Beitragsart gibt es nicht.“, „Eine Beitragsart mit diesem Code gibt es schon.“ | `upsert_fee_type` |
| `beitragsart_aktiv_setzen(p_id uuid, p_aktiv boolean)` → integer | gibt die Zahl der heute gültigen Zuordnungen zurück. Eine stillgelegte Art bleibt bei denen, die sie haben, und rechnet weiter ab; neu vergeben lässt sie sich nicht. Eine Art, die Nachfolge einer anderen ist, lässt sich nicht stilllegen. | `set_fee_type_active` |
| `beitragspreis_setzen(p_beitragsart_id uuid, p_gueltig_ab_jahr integer, p_betrag_cent integer)` | Sperre: Abgewiesen, wenn es für **diese** Art eine nicht stornierte Beitragsforderung in einem Jahr gibt, in dem der neue Preis gelten würde (ab `p_gueltig_ab_jahr` bis vor den nächsten späteren Preis). Meldung: „Für % wurden mit dieser Beitragsart bereits Forderungen erzeugt. Der Preis lässt sich nicht mehr ändern.“ Betrag: „Der Betrag muss zwischen 0,00 und 5000,00 Euro liegen.“ | `set_fee_price` |
| `beitragsstaffel_setzen(p_beitragsart_id uuid, p_staffel jsonb)` | ersetzt alle Zeilen der Art. `p_staffel`: `[{ "monat_von": 7, "monat_bis": 9, "anteil_prozent": 50 }, …]`, leer löscht die Staffel. Wirkt nur auf Forderungen, die danach entstehen. | neu |
| `beitragsarten_uebersicht(p_jahr integer)` → table | je Art: Stammdaten, Preis und sein Jahr, nächster Preis und sein Jahr, Staffel als jsonb, Zahl der am 31.12. des Jahres oder heute gültigen Zuordnungen | `fee_type_overview` |

Zwei Fehler von heute sind damit behoben: Die Preissperre galt für alle Arten zugleich und übersah Preise, die aus einem früheren Jahr in ein berechnetes hineinwirken. Übersichten werfen `insufficient_privilege`, statt leer zu antworten.

## 4. Zuordnung

### 4.1 RPCs

| RPC | Wer | Was | Ersetzt |
|---|---|---|---|
| `beitragsart_zuordnen(p_mitgliedschaft_id uuid, p_beitragsart_id uuid, p_angaben jsonb)` → uuid | volle Rechte | siehe 4.2 | `set_member_fee` |
| `beitragszuordnung_aendern(p_id uuid, p_hinweis text)` | volle Rechte | ändert den Hinweis | `set_member_fee` |
| `beitragszuordnung_entfernen(p_id uuid)` | volle Rechte | nur eine Zuordnung, die erst in der Zukunft beginnt. Die vorige wird wieder „bis auf Weiteres“. | `remove_member_fee` |
| `beitragszuordnungen(p_mitgliedschaft_id uuid)` → table | volle Rechte | alle Zuordnungen der Mitgliedschaft mit Art, Zeitraum, Hinweis, Preis des Jahres, Betrag des Jahres | `member_fee_overview` |
| `mein_beitrag()` → jsonb | betroffene Person, auch ihr Zahler | laufende Beitragsart, Betrag des Jahres, die nächste Zuordnung, falls eine geplant ist, und der Partner der Beitragsgemeinschaft (nur der Name) | Teil von `my_onboarding` |

### 4.2 `beitragsart_zuordnen`

`p_angaben`: `ab` (Datum), `hinweis`, `korrektur` (boolean). Unbekannte Schlüssel werden abgewiesen.

- Die Art ist aktiv und hat `gemeinschaft = 'keine'`. Paar-Arten vergibt nur 5.1. Meldung: „Diese Beitragsart gibt es nicht oder sie ist stillgelegt.“ beziehungsweise „Diese Beitragsart gibt es nur für Paare. Bitte eine Beitragsgemeinschaft bilden.“
- **Erste Zuordnung** der Mitgliedschaft: `gueltig_ab` ist ihr Beginn. `ab` wird nicht angenommen.
- **Wechsel** (es gibt eine gültige Zuordnung): `ab` ist ein 01.01. nach heute, Vorgabe der nächste. Die bisherige Zuordnung bekommt `gueltig_bis` am Tag davor. Eine schon geplante spätere Zuordnung wird ersetzt.
- **Korrektur** (`korrektur: true`): gilt ab dem laufenden Jahr (Entscheidung 11). Die heute gültige Zuordnung (vor dem Beginn der Mitgliedschaft die erste) bekommt die neue Art. Beginnt sie in einem früheren Jahr, wird sie geteilt: Sie behält ihre Art und endet am 31.12. des Vorjahres, die neue beginnt am 01.01. des laufenden Jahres. Die Forderung des laufenden Jahres wird über `private.forderung_stornieren` storniert, und der Lauf erzeugt sie neu; frühere Jahre bleiben. Für den Fall, dass die falsche Art vergeben wurde.
- **Altersgrenze** (Entscheidung 11): Hat die Art eine Altersgrenze und hat die Person sie am 31.12. vor dem Jahr, ab dem die neue Zuordnung gilt, schon überschritten, wird abgewiesen: „Die Person ist für diese Beitragsart zu alt.“ Dieselbe Regel wie beim Wechsel mit dem Alter (6.2), dieselbe Prüfung bei der Annahme (4.3) und bei der gewünschten Art im Antrag (gemessen am laufenden Jahr). Ohne Geburtsdatum erlaubt.
- Ist die Mitgliedschaft in einer Beitragsgemeinschaft, wird abgewiesen: „Die Mitgliedschaft ist in einer Beitragsgemeinschaft. Bitte zuerst die Gemeinschaft auflösen.“

### 4.3 Im Antrag

- `antrag_optionen()` → table (für `anon` und `authenticated`): aktive Arten mit `im_antrag`, je Art `id`, `name`, `beschreibung`, `gemeinschaft`, `alter_hoechstens`, Preis des laufenden Jahres und die Staffel. Ersetzt `application_form_options`.
- `antrag_beginnen` und `antrag_aus_konto` prüfen `gewuenschte_beitragsart_id`: aktiv und `im_antrag`.
- `antragsperson_annehmen` (Teil 2, 4.4) nimmt in `p_angaben` zusätzlich `beitragsart_id`. Vorgabe ist die gewünschte Art. Mit der Mitgliedschaft entsteht die erste Zuordnung. Ist die Art eine Paar-Art, entsteht **keine** Zuordnung; der Vorstand bildet danach die Gemeinschaft (5.1). Ohne Art entsteht keine Zuordnung, und die Mitgliedschaft erscheint in der Vorschau unter „ohne Beitragsart“.
- Die Funktion wird per `create or replace` in der neuen Migration ersetzt.

## 5. Beitragsgemeinschaft (Paar)

### 5.1 RPCs

Beide für volle Rechte.

| RPC | Was |
|---|---|
| `beitragsgemeinschaft_bilden(p_mitgliedschaft_a uuid, p_mitgliedschaft_b uuid, p_beitragsart_id uuid, p_angaben jsonb)` → uuid | Beide Mitgliedschaften laufen oder beginnen noch, gehören verschiedenen Personen und sind in keiner Gemeinschaft. Die Art ist aktiv mit `gemeinschaft = 'paar'`. Es entsteht die Gemeinschaft, und beide bekommen die Art: als erste Zuordnung ab Beginn, sonst als Wechsel zum nächsten 01.01. (`p_angaben.ab` wie in 4.2, `korrektur` ebenso). Benachrichtigung `beitragsgemeinschaft` an beide. |
| `beitragsgemeinschaft_aufloesen(p_id uuid)` | ruft `private.beitragsgemeinschaft_aufloesen(p_id, private.heute())` |

### 5.2 Auflösen

`private.beitragsgemeinschaft_aufloesen(p_id uuid, p_tag date)`:

1. `aufgeloest_am` setzen, `beitragsgemeinschaft_id` bei allen Mitgliedschaften leeren.
2. Für jede Mitgliedschaft der Gemeinschaft, die am ersten 01.01. nach `p_tag` noch läuft: Die Paar-Zuordnung endet am 31.12. davor, ab dem 01.01. gilt die Nachfolge der Art. War `p_tag` ein 31.12., ist das der Folgetag.
3. Benachrichtigung `beitragsgemeinschaft_aufgeloest` an die verbleibenden Personen und an alle, die volle Rechte ausüben können, mit dem neuen Beitrag ab dem 01.01.

**Von selbst:** `private.austritt_vollziehen` (Teil 2, 7.3) wird ergänzt. Ist die Mitgliedschaft in einer Gemeinschaft, ruft sie die Funktion mit dem Ende der Mitgliedschaft als `p_tag`. So zahlt der verbleibende Partner den vollen Beitrag ab dem nächsten 01.01. nach dem Austritt.

## 6. Beiträge nachziehen

### 6.1 Der Lauf

`private.beitraege_nachziehen(p_stichtag date default private.heute())` → table (erzeugt integer, summe_cent integer, uebersprungen integer). Läuft täglich über `pg_cron` am frühen Morgen. Paket 4 ruft dieselbe Funktion am 1. des Monats vor dem Ankündigen auf.

In dieser Reihenfolge, das Jahr ist das von `p_stichtag`:

1. **`private.austritte_lauf()`** aufrufen, damit Austritte und aufgelöste Gemeinschaften vor der Berechnung wirken.
2. **Wechsel mit dem Alter und nach der Laufzeit** (6.2).
3. **Forderungen:** für jede Zuordnung, die am Stichtag gilt, an einer Mitgliedschaft, die am Stichtag läuft, mit `berechnet_bis` leer oder vor dem 31.12. des Jahres:
   - **Betrag:** der Preis des Jahres.
   - **Kein Preis:** überspringen, `berechnet_bis` bleibt. Die Zuordnung zählt in `uebersprungen`.
   - **Staffel:** Beginnt die Mitgliedschaft im Jahr des Stichtags und deckt eine Staffelzeile den Monat des Beginns, ist der Betrag `Preis × Anteil / 100`, kaufmännisch gerundet auf volle Euro. Das gilt bei jedem Beginn einer Mitgliedschaft, auch bei einem Wiedereintritt.
   - **Betrag 0:** keine Forderung.
   - **Forderung:** `art = 'beitrag'`, `zeitraum` das Jahr, `faellig_ab` der Stichtag, `bezeichnung` „Mitgliedsbeitrag 2027 (Erwachsener)“, mit Staffel „Mitgliedsbeitrag 2027 (Erwachsener, anteilig 50 %)“. `on conflict do nothing` auf die eindeutige Regel.
   - `berechnet_bis` auf den 31.12. des Jahres, auch bei Betrag 0.
4. Ein Sammeleintrag im Protokoll (`ereignis = 'beitragslauf'`, Jahr, Anzahl, Summe), nur wenn etwas entstanden ist.
5. Am 01.01.: Benachrichtigung `beitragslauf` an alle, die volle Rechte ausüben können, mit Anzahl, Summe und der Zahl der Übersprungenen.

Der Lauf ist beliebig oft wiederholbar. Eine stornierte Forderung entsteht nicht von selbst neu, weil `berechnet_bis` gesetzt bleibt; nur die Korrektur (4.2) leert es.

`beitraege_nachziehen_jetzt()` (volle Rechte) ruft den Lauf von Hand und gibt dasselbe zurück. Ersetzt `fee_run_execute`.

### 6.2 Wechsel mit dem Alter und nach der Laufzeit

`private.beitragsarten_wechsel(p_stichtag date)`, aufgerufen vom Lauf.

- **Wechsel:** Für jede am Stichtag gültige Zuordnung ohne `gueltig_bis`, deren Art eine Altersgrenze hat und deren Person am 01.01. des Jahres älter ist als die Grenze: Die Zuordnung endet am 31.12. des Vorjahres, ab dem 01.01. gilt die Nachfolge. Mit der Grenze 17 wechselt also, wer im Vorjahr 18 geworden ist.
- **Wechsel nach der Laufzeit:** Für jede am Stichtag gültige Zuordnung ohne `gueltig_bis`, deren Art eine Laufzeit hat, und bei der das Jahr des Stichtags nicht mehr in der Laufzeit liegt (`Jahr >= Jahr von gueltig_ab + laufzeit_jahre`): Sie endet am 31.12. des Vorjahres, ab dem 01.01. gilt die Nachfolge. Mit der Laufzeit 1 wechselt „Schnuppern“ also immer zum nächsten 01.01., egal in welchem Monat die Person eingetreten ist.
- **Geplanter Wechsel geht vor:** Hat der Vorstand schon eine andere Art ab dem 01.01. zugeordnet (etwa „Student“), hat die alte Zuordnung ein `gueltig_bis` und wird hier nicht angefasst.
- **Nachricht vorher:** Ab dem 01.12. meldet der Lauf jeden Wechsel nach Alter oder Laufzeit, der zum kommenden 01.01. ansteht, einmal (`wechsel_gemeldet_am`): Benachrichtigung `beitragsart_wechsel` an die Person, an ihren Vertreter und Zahler, und an alle, die volle Rechte ausüben können, mit der neuen Art und dem neuen Betrag.
- **Ohne Geburtsdatum** gibt es keinen Wechsel; die Zuordnung steht in der Vorschau.

### 6.3 Vorschau

`beitraege_vorschau(p_jahr integer)` → jsonb, volle Rechte. Ersetzt `fee_run_preview`. Rechnet mit denselben Funktionen wie der Lauf, für den 01.01. von `p_jahr` oder, im laufenden Jahr, für heute.

- `forderungen`: Anzahl und Summe dessen, was entstehen würde
- `ohne_beitragsart`: laufende Mitgliedschaften ohne gültige Zuordnung
- `ohne_preis`: Zuordnungen, für die der Preis fehlt, mit dem Namen der Art
- `wechsel`: anstehende Wechsel mit dem Alter, nach der Laufzeit und durch aufgelöste Gemeinschaften, mit alter und neuer Art
- `ohne_geburtsdatum`: Zuordnungen mit Altersgrenze an Personen ohne Geburtsdatum
- `paar_unvollstaendig`: Mitgliedschaften mit einer Paar-Art ohne Gemeinschaft mit zwei laufenden Mitgliedschaften

Vorschau und Lauf können nicht mehr auseinanderlaufen, weil beide `private.beitrag_berechnen(p_zuordnung_id uuid, p_stichtag date)` → table (betrag_cent integer, anteil_prozent integer, grund text) benutzen.

## 7. Schlüssel und Schlüsselpfand

| RPC | Was |
|---|---|
| `schluessel_setzen(p_mitgliedschaft_id uuid, p_schluessel boolean, p_ohne_forderung boolean default false)` | siehe unten |
| `pfand_erledigen(p_mitgliedschaft_id uuid)` | hakt den Hinweis ab, beide Arten: `pfand_erledigt_am = now()`, `schluessel = false`, `pfand_vor_app = false`, auch bei beendeter Mitgliedschaft |
| `pfand_hinweise()` → table | offene Hinweise: Person, Mitgliedsnummer, Art (`zurueckzahlen` oder `zurueckfordern`), Betrag, Zahler, seit wann |

Alle für volle Rechte.

**Auf „ja“:** `schluessel = true`, `pfand_rueckgabe_am` und `pfand_erledigt_am` leeren. War ein Hinweis offen (Schlüssel zurückgegeben, Pfand noch nicht ausgezahlt), entfällt er, und es entsteht keine neue Forderung: Das Pfand bleibt beim Verein (Entscheidung 11). Sonst entsteht eine Forderung `art = 'schluesselpfand'`, Bezeichnung „Schlüsselpfand“, Betrag aus `schluessel.pfand_cent`, fällig heute. Mit `p_ohne_forderung = true` entsteht keine, und `pfand_vor_app` wird gesetzt; das ist für Schlüssel, deren Pfand vor der App bezahlt wurde. Ein „ja“ mit Forderung leert `pfand_vor_app`. Ist der Betrag 0, entsteht keine Forderung.

**Auf „nein“** (Rückgabe ohne Austritt):

- Ist die Pfandforderung nicht bezahlt (`private.forderung_bezahlt`), wird sie storniert. Kein Hinweis.
- Ist sie bezahlt oder ist `pfand_vor_app` gesetzt (Altbestand), entsteht der Hinweis „zurückzahlen“: `pfand_rueckgabe_am = private.heute()`.
- `schluessel = false`.

**Beim Austritt:** `private.austritt_vollziehen` wird ergänzt. Steht `schluessel` auf „ja“, wird eine unbezahlte Pfandforderung storniert, und es entsteht **immer** der Hinweis (Entscheidung 11). `schluessel` bleibt bis zum Abhaken auf „ja“.

**Offen** ist ein Hinweis, wenn `pfand_rueckgabe_am` gesetzt und `pfand_erledigt_am` leer ist. „Zurückzahlen“ ist er, wenn es eine bezahlte, nicht stornierte Pfandforderung gibt (Betrag der Forderung) oder `pfand_vor_app` gesetzt ist (Betrag aus `schluessel.pfand_cent`). „Zurückfordern“ mit Betrag 0 bleibt nur für den Fall „Pfand gefordert, nie bezahlt, storniert“: Es ist nichts zurückzuzahlen, aber der Schlüssel ist noch draußen. `pfand_erledigen` leert auch `pfand_vor_app`. Die Rückzahlung geschieht außerhalb des Systems, es entsteht keine Buchung.

## 8. Tests

**Zurückholen aus `supabase/tests/alt/`:** die Beitragsteile aus `11_forderungen.sql`, `04_mitglieder.sql`, `36_pgtap_luecken.sql`, `46_ungetestete_rpcs.sql`, `23_onboarding.sql` (Beitragswahl im Antrag), `38_verwaltungsprotokoll.sql` (Sammeleintrag) und `01_constraints.sql` (doppelte Forderung). Erwartungen bleiben, soweit die Regel bleibt. Bewusst geändert: Ein fehlender Preis bricht den Lauf nicht mehr ab; eine erlassene oder stornierte Forderung entsteht nicht von selbst neu.

**Neu, Pflicht für die Abnahme:**

1. **Lauf:** erzeugt je laufender Mitgliedschaft mit Zuordnung eine Forderung; der zweite Lauf erzeugt nichts; eine Mitgliedschaft, die am Stichtag noch nicht läuft oder schon beendet ist, bekommt nichts.
2. **Neueintritt im Jahr:** Der Lauf am Tag nach der Annahme erzeugt die Forderung des laufenden Jahres.
3. **Staffel:** Beginn im Juli bei „Juli bis September 50 %“ ergibt die Hälfte; 195,00 € × 50 % ergibt 98,00 € (Rundung auf volle Euro, kaufmännisch); 0 % ergibt keine Forderung und trotzdem `berechnet_bis`; im Folgejahr der volle Preis; bei einem Wiedereintritt gilt die Staffel erneut.
4. **Preis 0:** Eine Art mit Preis 0 (Ehrenmitglied) erzeugt in keinem Jahr eine Forderung, und `berechnet_bis` wird trotzdem gesetzt; nach dem Wechsel von „Erwachsener“ auf „Ehrenmitglied“ zum 01.01. entsteht im neuen Jahr nichts.
5. **Fehlender Preis:** Die Zuordnung wird übersprungen, die anderen entstehen; nach dem Setzen des Preises holt der nächste Lauf sie nach.
6. **Eine Art je Zeitraum:** Eine zweite überschneidende Zuordnung wird abgewiesen.
7. **Wechsel:** endet am 31.12., beginnt am 01.01.; der Lauf im alten Jahr rechnet die alte Art, der im neuen die neue.
8. **Korrektur:** storniert die Forderung des Jahres, der Lauf erzeugt sie mit der neuen Art.
9. **Wechsel nach der Laufzeit:** Eintritt im August mit „Schnuppern“: im Eintrittsjahr der Schnupperbeitrag (mit Staffel, falls eingestellt), am 01.01. die Nachfolge zum vollen Preis; Eintritt im Januar ebenso.
10. **Wechsel mit dem Alter:** Wer im Vorjahr 18 wurde, hat am 01.01. die Nachfolge; wer erst im laufenden Jahr 18 wird, noch nicht; ein vom Vorstand geplanter Wechsel bleibt; die Nachricht kommt ab dem 01.12. genau einmal.
11. **Paar:** bilden mit zwei Mitgliedschaften; eine Paar-Art einzeln zuordnen wird abgewiesen; nach dem Austritt eines Partners zum 30.06. zahlt der andere im laufenden Jahr weiter den Paarbeitrag und ab dem 01.01. die Nachfolge; bei einem Austritt zum 31.12. gilt die Nachfolge schon am Folgetag.
12. **Preissperre:** nur für die betroffene Art; auch ein Preis aus einem früheren Jahr, der in ein berechnetes hineinwirkt, ist gesperrt.
13. **Schlüssel:** „ja“ erzeugt die Pfandforderung, mit `p_ohne_forderung` keine; „nein“ bei unbezahltem Pfand storniert ohne Hinweis; bei bezahltem Pfand entsteht der Hinweis (im Test `private.forderung_bezahlt` für die Dauer des Tests ersetzen); Austritt mit Schlüssel erzeugt den Hinweis; Abhaken schließt ihn.
14. **Antrag:** `antrag_optionen` ohne Anmeldung liefert nur aktive Arten mit `im_antrag`; die Annahme legt die erste Zuordnung an; bei einer Paar-Art entsteht keine.
15. **Vorschau gleich Lauf:** Die Summe der Vorschau entspricht dem, was der Lauf danach erzeugt.
16. **Rechte:** Ein Mitglied liest seine eigenen Forderungen und Zuordnungen, der Zahler die seines Kindes, ein Fremder nichts; niemand schreibt direkt.

## 9. Auftrag für Paket 3

1. Branch `feature/umbau-03-beitraege` von `origin/umbau`.
2. **Migrationen,** jeweils neu:
   - `20270101000900_beitraege.sql` (Abschnitt 2, Seed der Arten und Preise als Stammdaten in der Migration wie bei den Einstellungen, Abschnitte 3 und 4)
   - `20270101001000_beitragsgemeinschaft_schluessel.sql` (Abschnitte 5 und 7, Ergänzung von `austritt_vollziehen`)
   - `20270101001100_beitragslauf.sql` (Abschnitt 6, Cron)
3. **Seed** ergänzen: jede Mitgliedschaft bekommt eine Zuordnung (Kinder `jugend`, sonst `erwachsener`), ein Paar mit Gemeinschaft, eine Staffel für `erwachsener` (Juli bis September 50 %, Oktober bis Dezember 0 %), eine Mitgliedschaft mit Schlüssel.
4. **Tests** nach Abschnitt 8.
5. **`docs/umbau/funktionen.md`:** Paket 3 füllen.
6. `pnpm db:reset && pnpm db:test` grün, vorher `migrations-pruefer` und `pruefer`, dann PR nach `umbau` nach der Vorlage.

**Nicht anfassen:** wie in Teil 1. **Unklares:** als Frage in den PR, nicht raten.

## 10. Abnahme

- Alle 16 Pflichtpunkte aus Abschnitt 8 sind als Tests vorhanden.
- Vorschau und Lauf benutzen dieselbe Berechnung.
- `private.forderung_bezahlt` und `private.forderung_stornieren` sind im Kopfkommentar als Erweiterungsstellen für Paket 4 benannt.
- Keine Tabelle ohne RLS, keine Funktion ohne `search_path`, kein Schreibrecht für `authenticated`.
- In `docs/umbau/funktionen.md` ist jede Funktion des Pakets erledigt.

## 11. Entscheidungen von Lucas (08.12.2026)

| Frage | Entscheidung |
|---|---|
| Dauerhaft beitragsfrei | über die Beitragsart („Ehrenmitglied“, „Beitragsbefreit“, Preis 0), einmal zugeordnet, gilt jedes Jahr. Der Vorstand wechselt etwa von „Erwachsener“ auf „Ehrenmitglied“ wie jede andere Art. |
| Abweichender Betrag | entfällt ganz; solche Einzelfälle gibt es im Verein nicht |
| Fälligkeit | sofort; die Forderung geht in den nächsten Einzug am 1. des Monats |
| Schnuppern | wechselt immer zum nächsten 01.01. auf „Erwachsener“, egal wann im Jahr der Eintritt war (`laufzeit_jahre = 1`) |
| Student | keine Altersgrenze, kein Nachweis |
| Nachricht zum Wechsel | ab dem 01.12. vor dem Wechsel |
| Schlüssel im Altbestand | ohne neue Forderung eintragen (`p_ohne_forderung`) |
| Preise 2027 | im Seed die von 2026; die echten trägt der Vorstand ein |
| Schlüssel beim Austritt (PR #218, berichtigt) | immer ein Hinweis. Zurückzahlen bei bezahltem Pfand oder Altbestand (`pfand_vor_app`, Betrag aus der Einstellung), bei „nein“ und beim Austritt gleich. „Schlüssel zurückfordern“ mit Betrag 0 nur, wenn das Pfand gefordert, nie bezahlt und storniert ist. `pfand_erledigen` setzt `schluessel` auf „nein“, auch nach dem Ende |
| Wieder ein Schlüssel bei offenem Hinweis (PR #218) | der Hinweis entfällt, keine neue Forderung, das Pfand bleibt beim Verein |
| Korrektur (PR #218) | gilt nur ab dem laufenden Jahr; eine Zuordnung aus einem früheren Jahr wird geteilt |
| Altersgrenze beim Zuordnen (PR #218) | `beitragsart_zuordnen`, Annahme und gewünschte Art im Antrag prüfen sie wie der Wechsel; ohne Geburtsdatum erlaubt |
| Antrag aus dem Konto, `person_anlegen`, stillgelegte Wunschart (PR #218) | bleiben wie gebaut |
| Interne Texte (PR #218) | `beitragszuordnungen.hinweis` ist intern; `forderungen.storno_grund` ist eine Auskunft an das Mitglied |
