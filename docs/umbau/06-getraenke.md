# Umbau, Teil 6: Getränke

Stand: zur Umsetzung, 09.12.2026. Grundlage: `docs/datenmodell-zielbild.md` („Getränke“, „Umbenennung der übrigen Tabellen“), Teile 1 bis 5.

Dieser Bereich wird umbenannt und aufgeräumt. Die Regeln bleiben, wie sie auf `main` gelten. Wo dieser Text nichts anderes sagt, gilt die alte Regel mit dem alten Wortlaut der Meldung. Der alte Stand steht in den Migrationen auf `origin/main` und in `supabase/tests/alt/`.

## 1. Umfang und Grenzen

**Im Paket:** Getränkekarte mit Preisen, Entnahmen (selbst, an der Theke, Nachtrag der Verwaltung), Storno, der Getränkemonat mit seiner Abrechnung im Monatslauf, die Übersichten der Verwaltung.

**Nicht im Paket:**

- Die Theke selbst: `kiosk_geraete`, Anmeldung des Geräts, `zuletzt_gesehen_am` (Paket 8). Die RPCs dieses Pakets fragen schon `private.ist_theke()`; bis Paket 8 liefert sie `false`, die Tests ersetzen sie vorübergehend wie in Paket 5.
- Versand von Mail und Push, die RPC zum Ändern einer Einstellung (Paket 8).
- Der Mindestbetrag des Einzugs. Er heißt seit Paket 4 `einzug.mindestbetrag_cent`; `drinks.min_debit_cents` entfällt ersatzlos.
- `packages/`, `apps/`, `tools/` (Phasen 2 bis 5).

**Neu durch das Modell, nicht durch dieses Paket:**

- Gehandelt wird für die **betroffene Person** (`private.betroffene_person()`, Teil 1). Ein Elternteil bucht über den Umschalter für sein Kind, auch für ein Kind ohne eigenen Zugang. Belastet ist dann das Kind; den Zahler bestimmt Teil 4.
- „Mitglied“ heißt `private.ist_mitglied()`: laufende Mitgliedschaft, Onboarding abgeschlossen, nicht gesperrt.
- Eine Getränkeforderung ist eine Forderung nach Teil 4 (`art = 'getraenke'`). Zahler, Einzug, Erlass und Storno regelt Teil 4.
- Der Monat hat zwei Stände, offen und abgerechnet. Schließen und Abrechnen sind ein Schritt (Zielbild).

## 2. Tabellen

Für alle gilt wie in den Teilen 1 bis 5: RLS an, kein Schreibrecht für `authenticated`, Schreiben nur über RPCs (`security definer`, `set search_path = ''`), Längen-Checks für jeden Freitext.

Neue Typen:

| Typ | Werte | Bisher |
|---|---|---|
| `getraenkekategorie` | `getraenk`, `speise`, `sonstiges` | `drink_category` (`drink`, `food`, `other`) |
| `entnahmequelle` | `app`, `theke`, `verwaltung` | `purchase_source` (`app`, `kiosk`, `bar_duty`) |

### 2.1 `getraenke` (bisher `drink_items`)

| Spalte | Typ | Bisher | Regel |
|---|---|---|---|
| `id` | uuid | | |
| `name` | text | `name` | Pflicht, eindeutig ohne Groß- und Kleinschreibung, höchstens 100 Zeichen |
| `beschreibung` | text | `description` | höchstens 200 Zeichen |
| `kategorie` | `getraenkekategorie` | `category` | Pflicht, Vorgabe `getraenk` |
| `aktiv` | boolean | `active` | Vorgabe `true` |
| `position` | integer | `sort_order` | |
| `angelegt_am`, `geaendert_am` | timestamptz | | |

Protokoll-Trigger wie bisher (Kennfeld `name`). Ein Getränk wird nie gelöscht, nur stillgelegt.

### 2.2 `getraenkepreise` (bisher `drink_prices`)

| Spalte | Typ | Bisher | Regel |
|---|---|---|---|
| `getraenk_id` | uuid | `drink_item_id` | Pflicht; Löschen des Getränks gesperrt (`restrict`) |
| `gueltig_ab` | date | `valid_from` | Pflicht |
| `preis_cent` | integer | `price_cents` | zwischen 1 und 10000 |
| `angelegt_am` | timestamptz | | |

Primärschlüssel `(getraenk_id, gueltig_ab)`. Ein Preis gilt bis zum nächsten. Protokoll-Trigger wie bisher.

### 2.3 `abrechnungsmonate` (bisher `billing_periods`)

| Spalte | Typ | Bisher | Regel |
|---|---|---|---|
| `monat` | date | `year`, `month` | Primärschlüssel, immer der Monatserste |
| `abgerechnet_am` | timestamptz | `charged_at` | Pflicht |
| `entnahmen` | integer | | Zahl der abgerechneten Entnahmen |
| `forderungen` | integer | | Zahl der erzeugten Forderungen |
| `summe_cent` | integer | | Summe der erzeugten Forderungen |

- Eine Zeile entsteht **nur durch die Abrechnung** (4). Gibt es zu einem Monat keine Zeile, ist er offen. `status`, `closed_at`, `closed_by` entfallen.
- Die erste Entnahme eines Monats legt nichts mehr an. Damit entfällt der Protokolleintrag, den bisher jede erste Entnahme eines Monats auslöste.
- Kein Protokoll-Trigger; die Abrechnung schreibt ihren Sammeleintrag selbst (4).

### 2.4 `entnahmen` (bisher `drink_purchases`)

| Spalte | Typ | Bisher | Regel |
|---|---|---|---|
| `id` | uuid | | |
| `person_id` | uuid | `member_id` | Pflicht; `restrict` |
| `getraenk_id` | uuid | `drink_item_id` | Pflicht; `restrict` |
| `menge` | integer | `quantity` | zwischen 1 und 50 |
| `einzelpreis_cent` | integer | `unit_price_cents` | größer 0; beim Buchen kopiert |
| `summe_cent` | integer | `total_cents` | berechnet: `menge * einzelpreis_cent` |
| `quelle` | `entnahmequelle` | `source` | Pflicht |
| `eingetragen_von` | uuid | `recorded_by` | die handelnde Person, bei einem Elternteil für sein Kind der Elternteil; leer bei der Theke; `set null` |
| `monat` | date | `billing_period_id` | Pflicht, der Monatserste des Berliner Tags von `angelegt_am`; setzt ein Trigger, kein Client |
| `forderung_id` | uuid | | die Forderung, in der die Entnahme abgerechnet wurde; `set null`. Leer = noch nicht abgerechnet |
| `storniert_am` | timestamptz | `voided_at` | |
| `storniert_von` | uuid | `voided_by` | `set null`; leer, wenn die Theke storniert |
| `storno_grund` | text | `void_reason` | höchstens 200 Zeichen |
| `angelegt_am` | timestamptz | | |

- Check: Grund und `storniert_von` nur mit `storniert_am`. (Bisher verlangte der Check `storniert_von`; die Theke hat keine Person.)
- Check: eine stornierte Entnahme hat keine `forderung_id`.
- **Sperre des abgerechneten Monats:** Ein Trigger weist jedes Einfügen, Ändern und Löschen ab, wenn es zu `monat` eine Zeile in `abrechnungsmonate` gibt, und bei einem Update auch, wenn es sie zum **alten** `monat` gibt (bisher nur zum neuen). Ausgenommen ist nur das Setzen von `forderung_id` durch die Abrechnung selbst. Meldung: „Der Monat % ist abgerechnet. Entnahmen lassen sich nicht mehr ändern.“ mit dem Monat als „November 2026“.
- **Kein Rennen mit der Abrechnung:** Jedes Schreiben an `entnahmen` und die Abrechnung eines Monats schließen sich gegenseitig aus (etwa ein Advisory-Lock je Monat, geteilt beim Schreiben, ausschließlich bei der Abrechnung). Eine Entnahme oder ein Storno, das die Abrechnung überholt, darf es nicht geben.
- Indizes: `(person_id, monat)`, `(monat) where storniert_am is null and forderung_id is null`, `(forderung_id)`, `(getraenk_id)`, dazu je Fremdschlüssel.

### 2.5 Einstellungen

| Schlüssel | Vorgabe | Art | Bisher |
|---|---|---|---|
| `getraenke.storno_minuten` | 15 | ganzzahl | `drinks.void_window_minutes` |

Bezeichnung „Storno-Fenster Getränke“, Beschreibung „So lange lässt sich eine Fehlbuchung selbst zurücknehmen, in Minuten. 0 heißt: gar nicht.“

### 2.6 Sichtbarkeit

| Tabelle | Lesen (`authenticated`) |
|---|---|
| `getraenke` | Mitglieder, Theke, volle Rechte |
| `getraenkepreise` | nur volle Rechte. Mitglieder und Theke bekommen den geltenden Preis über `getraenkekarte()`; geplante Preise sehen sie nicht mehr |
| `entnahmen` | die betroffene Person ihre eigenen; volle Rechte alle. Die Theke keine |
| `abrechnungsmonate` | volle Rechte |

„Volle Rechte“ heißt `private.hat_volle_rechte()`. Policies ohne passendes Schreibrecht gibt es nicht mehr.

## 3. Entnahmen

### 3.1 Hilfen

| Funktion | Inhalt |
|---|---|
| `private.getraenkepreis(p_getraenk uuid)` → integer | der jüngste Preis mit `gueltig_ab <= private.heute()`, sonst null. Bisher `current_drink_price` |
| `private.entnahme_anlegen(p_person, p_getraenk, p_menge, p_quelle)` → uuid | **die eine Stelle** für eine Entnahme. Prüfungen in dieser Reihenfolge, Wortlaut wie bisher: Menge 1 bis 50 (auch leer: „Menge muss zwischen 1 und 50 liegen.“), „Unbekannter Artikel.“, „"%" wird nicht mehr geführt.“, Person (siehe unten), „Für "%" ist kein Preis hinterlegt.“ Dann die Zeile mit dem Preis von jetzt und `eingetragen_von` = handelnde Person |
| `private.monat_text(p_monat date)` → text | „November 2026“ |

**Wer belastet werden kann:** eine Person mit laufender Mitgliedschaft, die nicht gesperrt ist. Das Onboarding spielt dabei keine Rolle (Zielbild: die Theke zeigt jede Person mit laufender Mitgliedschaft, auch Kinder ohne eigenen Zugang). Sonst „Kein aktives Mitglied.“ wie bisher.

### 3.2 RPCs

Alle verlangen `authenticated`.

| RPC | Wer | Inhalt | Bisher |
|---|---|---|---|
| `entnahme_buchen(p_getraenk uuid, p_menge integer default 1)` → uuid | die betroffene Person; ein Elternteil über den Umschalter für sein Kind | `private.pruefe_mitglied()` (für die betroffene Person), `private.darf_selbst('getraenke')` (sonst „Getränke bucht für dich dein Elternteil.“). Belastet ist die betroffene Person. Quelle `app` | `record_drink_purchase` |
| `entnahme_buchen_fuer(p_person uuid, p_getraenk uuid, p_menge integer default 1)` → uuid | Theke oder volle Rechte | Theke: Quelle `theke`. Volle Rechte: Quelle `verwaltung`. Sonst „Das ist der Theke, Vorstand und App Admins vorbehalten.“ | `record_drink_purchase_for` |
| `entnahme_stornieren(p_id uuid, p_grund text default null)` → void | siehe 3.3 | | `void_drink_purchase` |
| `getraenkekarte()` → Tabelle | Mitglied oder Theke | aktive Getränke mit geltendem Preis: `id`, `name`, `beschreibung`, `kategorie`, `preis_cent`, `position`. Ohne Recht: „Das geht nur für Mitglieder.“ (bisher leer) | `drink_menu` |
| `meine_entnahmen(p_monat date default null)` → Tabelle | die betroffene Person; ein Elternteil über den Umschalter auch für sein Kind | Entnahmen eines Monats (Vorgabe: der laufende), auch stornierte, neueste zuerst: `id`, `getraenk_name`, `menge`, `einzelpreis_cent`, `summe_cent`, `quelle`, `angelegt_am`, `storniert_am`, `stornierbar_bis` (leer, wenn die Person sie nicht selbst zurücknehmen kann), `forderung_id` | `my_drink_purchases`, `drink_void_window_minutes` |
| `meine_getraenke_summe(p_monat date default null)` → Tabelle | wie oben | nicht stornierte Entnahmen des Monats je Getränk: `getraenk_name`, `menge`, `summe_cent` | `my_drink_summary` |
| `entnahmen_zur_forderung(p_forderung uuid)` → Tabelle | wer die Forderung nach Teil 4 sehen darf (Person, Zahler, volle Rechte) | die Entnahmen hinter einer Getränkeforderung, Spalten wie `meine_entnahmen` ohne `stornierbar_bis` | neu |

`meine_entnahmen` verlangt eine Anmeldung und eine Person, aber kein Mitglied: Auch wer ausgetreten ist, sieht, was abgerechnet wird.

### 3.3 Storno

`entnahme_stornieren` sperrt die Zeile, bevor sie prüft. Eine schon stornierte Entnahme bleibt, wie sie ist (kein Fehler).

| Wer | Was | Bis wann |
|---|---|---|
| die Person selbst oder ihr Elternteil über den Umschalter (`person_id` = betroffene Person) | jede Entnahme der Person, gleich wer sie eingetragen hat | `getraenke.storno_minuten` nach `angelegt_am`. Danach wie bisher: „Eigene Buchungen können nur innerhalb von % Minuten zurückgenommen werden. Bitte beim Vorstand melden.“ |
| die Theke | Entnahmen mit Quelle `theke` | dasselbe Fenster; danach „An der Theke lässt sich eine Buchung nur innerhalb von % Minuten zurücknehmen. Bitte beim Vorstand melden.“ Andere Quellen: „An der Theke lassen sich nur Buchungen der Theke zurücknehmen.“ |
| volle Rechte | jede Entnahme | solange der Monat nicht abgerechnet ist. Bei einer fremden Entnahme ist der Grund Pflicht („Bitte einen Grund angeben.“) |
| sonst | | „Du kannst nur eigene Buchungen zurückgeben.“ |

Für das Storno durch die Person selbst gilt `private.darf_selbst('getraenke')` wie beim Buchen. Fehlt die Einstellung, gelten 15 Minuten (bisher ein Fehler).

### 3.4 Protokoll

Im Verwaltungsprotokoll stehen: der Nachtrag der Verwaltung für eine andere Person und das Storno einer fremden Entnahme durch die Verwaltung, jeweils mit betroffener Person, Getränk, Menge und Grund. Nicht im Protokoll: was jemand für sich selbst oder ein Elternteil für sein Kind bucht oder storniert (wie in Teil 5, 5.3), und was die Theke bucht oder storniert. (Der Modus `fremd` aus Teil 1 protokolliert auch ein Konto ohne Person; für die Theke darf das hier nicht greifen.)

## 4. Der Getränkemonat

### 4.1 Abrechnung

`private.getraenke_abrechnen(p_stichtag date)` → integer ist **die eine Stelle.** `private.monatslauf_vorab(p_stichtag)` aus Teil 4 ruft sie auf; damit läuft sie am 1. jedes Monats vor dem Nachziehen der Beiträge und vor dem Einzug, und `monatslauf_jetzt` (Teil 4) holt sie von Hand nach.

Für **jeden** Monat vor dem Monat des Stichtags, zu dem es nicht stornierte Entnahmen ohne Forderung und noch keine Zeile in `abrechnungsmonate` gibt, vom ältesten an, je Monat in einem eigenen Ausnahmeblock (scheitert einer, bekommt die Verwaltung `lauf_gescheitert` wie in Teil 4, die übrigen laufen):

1. Sperre des Monats (2.4).
2. Je Person mit Summe größer 0 **eine Forderung** über `private.forderung_anlegen`:
   - `art = 'getraenke'`, `zeitraum` = `JJJJ-MM`, Betrag = Summe der `summe_cent`
   - Bezeichnung „Getränke November 2026“ (bisher „Getränke 2026-11 (7 Entnahmen)“)
   - `mitgliedschaft_id` = die Mitgliedschaft der Person am letzten Tag des Monats, sonst leer
   - fällig ab dem Stichtag
3. `entnahmen.forderung_id` der abgerechneten Entnahmen setzen.
4. Die Zeile in `abrechnungsmonate` anlegen, mit Zahl und Summe.
5. Ein Sammeleintrag im Protokoll: Ereignis `getraenke_abgerechnet`, mit Monat, Zahl der Forderungen und Summe.

Abgerechnet wird jede Person, auch ausgetretene und gesperrte, wie bisher. Einen Mindestbetrag gibt es hier nicht; er gilt erst beim Einzug.

Ein Monat ohne Entnahmen bekommt keine Zeile. Ein Monat mit nur stornierten Entnahmen ebenfalls nicht; er bleibt offen, es gibt nichts zu sperren.

**Einmal je Monat:** Ein abgerechneter Monat wird nie wieder abgerechnet, auch nicht, wenn eine seiner Forderungen erlassen oder storniert wurde. (Bisher entstand eine erlassene Getränkeforderung beim nächsten Abrechnen neu.)

Liefert die Zahl der abgerechneten Monate.

### 4.2 Korrektur nach der Abrechnung

Wie im Zielbild: Die Entnahmen bleiben gesperrt. Die Verwaltung storniert die Forderung (`forderung_stornieren`, Teil 4) und legt sie mit dem richtigen Betrag neu an (`forderung_anlegen`, Teil 4). Sie geht in den nächsten Einzug. Dieses Paket fügt dafür nichts hinzu.

### 4.3 Konto löschen

`private.konto_loeschen_hindernisse` (Paket 2) bekommt einen weiteren Grund: Die Person hat nicht stornierte Entnahmen, die noch nicht abgerechnet sind. Meldung: „Deine Getränke aus diesem Monat sind noch nicht abgerechnet. Das Konto lässt sich löschen, sobald sie bezahlt sind.“ Sonst entstünde später eine Forderung an eine anonymisierte Person.

Der Austritt ändert an Entnahmen nichts.

## 5. Verwaltung

Alle RPCs verlangen volle Rechte (`private.pruefe_volle_rechte()`). Die Übersichten werfen ohne Recht, statt leer zu antworten.

| RPC | Inhalt | Bisher |
|---|---|---|
| `getraenk_speichern(p_id uuid, p_name text, p_beschreibung text, p_kategorie getraenkekategorie, p_preis_cent integer default null, p_position integer default null)` → uuid | legt an (`p_id` leer) oder ändert. Wie bisher, anders: `p_kategorie` ist Pflicht („Bitte eine Kategorie wählen.“), damit ein Ändern ohne Kategorie sie nicht mehr auf die Vorgabe zurücksetzt. Nur ein doppelter Name wird als „Ein Getränk mit diesem Namen gibt es schon.“ gemeldet, kein anderer Fehler | `upsert_drink_item` |
| `getraenk_aktiv_setzen(p_id uuid, p_aktiv boolean)` → integer | wie bisher; liefert die nicht abgerechneten Entnahmen des Getränks | `set_drink_item_active` |
| `getraenke_sortieren(p_ids uuid[])` → integer | wie bisher; doppelte Einträge zählen einmal | `reorder_drink_items` |
| `getraenkepreis_setzen(p_getraenk uuid, p_preis_cent integer, p_gueltig_ab date default null)` → integer | wie bisher: nicht rückwirkend, 1 bis 10000, derselbe Tag überschreibt. Liefert die nicht abgerechneten Entnahmen des Getränks | `set_drink_price` |
| `getraenkepreis_entfernen(p_getraenk uuid, p_gueltig_ab date)` → void | wie bisher nur geplante Preise. Neu: Gibt es den Preis nicht, „Diesen Preis gibt es nicht.“ | `remove_drink_price` |
| `getraenke_uebersicht()` → Tabelle | wie bisher: alle Getränke mit geltendem und nächstem Preis, Zahl der Entnahmen gesamt und nicht abgerechnet | `drink_item_overview` |
| `getraenkepreis_verlauf(p_getraenk uuid)` → Tabelle | wie bisher, höchstens 10 Zeilen | `drink_price_history` |
| `getraenkemonate(p_anzahl integer default 12)` → Tabelle | je Monat, neueste zuerst: `monat`, `abgerechnet_am`, `entnahmen`, `personen`, `summe_cent` (nicht stornierte Entnahmen), `forderungen`, `offen`, `offen_cent`. Enthält auch offene Monate mit Entnahmen. Die Forderungen findet sie über `entnahmen.forderung_id`, nicht mehr über den Text des Zeitraums. „Offen“ heißt Stand `offen`, `ruecklaeufer` oder `zur_klaerung` nach Teil 4 | `billing_period_overview` |

**Entfällt:** `close_billing_period`, `charge_billing_period`, `close_and_charge_billing_period` (der Monatslauf rechnet ab, `monatslauf_jetzt` holt nach), `drink_void_window_minutes` (steht je Zeile in `meine_entnahmen`), `assign_billing_period`.

## 6. Benachrichtigungen

Keine, wie bisher. Die Vorabankündigung des Einzugs aus Teil 4 nennt die Getränkeforderung.

## 7. Tests

Dateien: `20_getraenkekarte.sql`, `21_entnahmen.sql`, `22_getraenkemonat.sql`. Alte Tests mit Bezug zu Getränken werden übernommen und aus `supabase/tests/alt/` entfernt (Liste im Inventar des PR). Pflicht:

1. Rechte: Mitglied, Theke, volle Rechte, `anon` je RPC; kein Schreibrecht auf den Tabellen; Mitglied und Theke lesen `getraenkepreise` nicht, die Theke liest keine Entnahmen.
2. Karte: nur aktive Getränke mit geltendem Preis; ein geplanter Preis gilt erst ab seinem Tag (Berliner Datum).
3. Buchen: jede Prüfung aus 3.1 mit ihrem Wortlaut; der Preis friert ein.
4. Selbst buchen verlangt Mitglied; ein Elternteil bucht und storniert über den Umschalter für sein Kind, belastet ist das Kind, `eingetragen_von` der Elternteil; für eine fremde Person abgewiesen; ein Kind ohne Erlaubnis `getraenke` abgewiesen, sein Elternteil bucht trotzdem für es.
5. Theke und Verwaltung buchen auf eine Person mit offenem Onboarding; nicht auf Ausgetretene und Gesperrte.
6. Storno: jede Zeile der Tabelle in 3.3, innerhalb und außerhalb des Fensters; Fenster 0; fehlende Einstellung.
7. Storno durch die Verwaltung ohne Grund an fremder Entnahme abgewiesen.
8. Protokoll nach 3.4: Nachtrag und fremdes Storno ja, eigenes und Theke nein.
9. `meine_entnahmen`: Monat, stornierte, `stornierbar_bis`; Elternteil für Kind; fremde Person abgewiesen; nach dem Austritt lesbar.
10. Abrechnung: eine Forderung je Person, Betrag, Bezeichnung, Zeitraum, Fälligkeit, Mitgliedschaft; stornierte zählen nicht; `forderung_id` gesetzt; Zeile im Abrechnungsmonat; Sammeleintrag.
11. Abrechnung zweimal erzeugt nichts; nach Erlass und nach Storno der Forderung ebenfalls nichts.
12. Abrechnung holt einen ausgelassenen älteren Monat nach; der laufende Monat bleibt offen.
13. Der Monatslauf ruft die Abrechnung vor dem Einzug: Die Getränkeforderung steht im selben Lauf in der Lastschrift.
14. Abgerechneter Monat: Einfügen, Ändern, Löschen, Storno und Verschieben hinein und **heraus** abgewiesen, auch für volle Rechte.
15. Ausgetretene werden abgerechnet.
16. Ein Monat mit nur stornierten Entnahmen bleibt offen.
17. `entnahmen_zur_forderung`: Person, Zahler, volle Rechte ja, Fremde nein.
18. `getraenkemonate`: offene und abgerechnete Monate, offene Beträge.
19. Konto löschen mit nicht abgerechneten Entnahmen abgewiesen.
20. `getraenk_speichern`: Kategorie bleibt beim Ändern; doppelter Name; neues Getränk ohne Preis abgewiesen.

## 8. Auftrag für Paket 6

1. Branch `feature/umbau-06-getraenke` von `origin/umbau`.
2. **Migrationen,** jeweils neu, je Datei ein Commit mit ihren Tests:
   - `20270101001900_getraenke.sql`: Abschnitte 2, 3 und 5 ohne `getraenkemonate`
   - `20270101002000_getraenkemonat.sql`: Abschnitt 4, `getraenkemonate`, `private.monatslauf_vorab` per `create or replace`
3. **Seed:** die neun Getränke des alten Seeds mit Preisen, dazu Schokoriegel und Brezel als Speise (Entscheidung 11), ein geplanter Preis, Entnahmen im laufenden Monat für einige Personen (eine eines Kindes, eine storniert), ein abgerechneter Vormonat.
4. **Tests** nach Abschnitt 7.
5. **`docs/umbau/funktionen.md`:** Paket 6 füllen, dazu die drei aus Paket 4 hierher verschobenen Zeilen.
6. `pnpm db:reset && pnpm db:test` grün, vorher `migrations-pruefer` und `pruefer`, dann PR nach `umbau` nach der Vorlage. Im PR steht eine Tabelle „alte Meldung, neue Meldung“ für jeden geänderten Wortlaut.

Den `migrations-pruefer` ausdrücklich ansetzen auf: (a) Entnahme oder Storno gleichzeitig mit der Abrechnung, (b) doppelte oder fehlende Forderungen, auch nach Erlass, (c) was die Theke lesen und auf wen sie buchen kann.

**Nicht anfassen:** wie in Teil 1. **Unklares:** als Frage in den PR, nicht raten. Fällt eine alte Regel auf, die dieser Text nicht nennt und die falsch wirkt: so übernehmen, wie sie ist, und im PR melden.

## 9. Abnahme

- Alle 20 Pflichtpunkte aus Abschnitt 7 sind als Tests vorhanden.
- Entnahme anlegen und Abrechnen haben je genau eine Stelle.
- Keine Tabelle ohne RLS, keine Funktion ohne `search_path`, kein Schreibrecht für `authenticated`.
- In `docs/umbau/funktionen.md` ist jede Funktion des Pakets erledigt.

## 10. Bewusst anders als bisher

| Bisher | Neu |
|---|---|
| Monat schließen und abrechnen von Hand, drei RPCs | der Monatslauf rechnet ab, ein Schritt, zwei Stände |
| erlassene Getränkeforderung entstand beim erneuten Abrechnen neu | einmal je Monat |
| Storno konnte die Abrechnung überholen | Schreiben und Abrechnen schließen sich aus |
| Entnahme ließ sich per SQL aus einem geschlossenen Monat schieben | alter und neuer Monat geprüft |
| Forderung „Getränke 2026-11 (7 Entnahmen)“, fällig erst mit der Ankündigung | „Getränke November 2026“, fällig ab dem Lauf |
| Forderung und Entnahmen nur über den Text des Zeitraums verbunden | `entnahmen.forderung_id` |
| nach dem Schließen sah das Mitglied seine Entnahmen nicht mehr | `meine_entnahmen` je Monat, `entnahmen_zur_forderung` |
| `my_drink_purchases` zeigte alle offenen Monate | der gewählte Monat |
| die Theke konnte nichts stornieren | Theken-Entnahmen im Fenster |
| die erste Entnahme eines Monats schrieb ins Protokoll | nichts mehr |
| Nachtrag und Storno der Verwaltung standen nicht im Protokoll, Grund freiwillig | im Protokoll, Grund Pflicht |
| Mitglieder und Theke lasen geplante Preise | nur der geltende Preis über die Karte |
| Übersichten antworteten ohne Recht leer | werfen |
| Ändern eines Getränks ohne Kategorie setzte sie zurück | Kategorie Pflicht |
| Quelle `bar_duty` für Nachträge der Verwaltung | `verwaltung` |
| fehlende Einstellung zum Storno-Fenster warf | 15 Minuten |
| Konto mit nicht abgerechneten Entnahmen ließ sich anonymisieren | Hindernis |
| `drinks.min_debit_cents` | `einzug.mindestbetrag_cent` (Teil 4) |

## 11. Entscheidungen von Lucas (09.12.2026)

1. **Eltern und Kinder:** Ein Elternteil bucht und storniert über den Umschalter für sein Kind. Es gibt Kinder ohne eigenen Zugang.
2. **Storno an der Theke:** Die Theke nimmt Buchungen der Theke innerhalb des Fensters zurück.
3. **Die Theke bucht ohne Nachweis** auf jede Person mit laufender Mitgliedschaft, ohne Benachrichtigung. Bleibt.
4. **Jugendschutz** (Kennzeichnung für Alkohol, Altersprüfung): nicht in diesem Paket, eigenes Ticket.
5. **Sperre des Monats:** ab der Abrechnung im Monatslauf am 1., nicht um 00:05. Bis dahin storniert die Verwaltung noch.
6. **Offenes Onboarding:** Theke und Verwaltung buchen auch auf Personen mit offenem Onboarding. Selbst buchen verlangt ein abgeschlossenes.

Zur Umsetzung (PR 224, 09.12.2026):

7. **Ohne eigenes Konto:** `meine_entnahmen` und `meine_getraenke_summe` werfen für eine Anmeldung ohne Person (die Theke) „Das geht nur mit einem eigenen Konto.“, statt leer zu antworten. Bleibt.
8. **Abgerechneter Monat bleibt abgerechnet:** Der Schutz-Trigger auf `abrechnungsmonate` weist Ändern und Löschen ab, auch für den Tabellenbesitzer („Ein abgerechneter Monat bleibt abgerechnet.“), dazu `nicht_leeren` auf `entnahmen` und `abrechnungsmonate`. Bleibt.
9. **Protokoll beim eigenen Kind:** Nachtrag oder Storno der Verwaltung für ihr eigenes Kind gilt als „für sich“ (`darf_handeln_fuer`) und steht nicht im Protokoll. Bleibt.
10. **Ohne Anmeldung:** `entnahme_stornieren` meldet „Bitte melde dich an.“ wie die Pakete 1 bis 5, nicht mehr „Nicht angemeldet.“
11. **Seed:** Schokoriegel (1,00 Euro) und Brezel (1,30 Euro) aus dem alten Seed kommen als Kategorie `speise` dazu.
12. **`getraenkemonate`:** findet die Forderungen nur über `entnahmen.forderung_id`; eine nach 4.2 von Hand angelegte Ersatzforderung zählt dort nicht. Monate mit nur stornierten Entnahmen erscheinen mit `entnahmen = 0`. Bleibt.
13. **`entnahmen_zur_forderung`:** Eine fremde oder unsichtbare Forderung meldet „Diese Forderung gibt es nicht.“ (`P0002`), keinen Rechte-Fehler. Bleibt.
14. **Abweichungen aus PR 224 angenommen:** keine Ausnahme der Sperre für die Abrechnung (sie setzt `forderung_id`, bevor sie den Monat anlegt), kein Protokoll-Trigger auf `entnahmen` (die zwei Ereignisse aus 3.4 schreibt `private.entnahme_protokollieren`), Advisory-Sperre je Monat, die Theke bucht auch auf ein Kind ohne Zugang, Spalten der Übersichten auf Deutsch, im Seed hat den abgerechneten Vormonat Clara und Gerd (ohne Mandat).
