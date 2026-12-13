# Umbau, Teil 10: Phase 2, Paket 1 (Kern: Plätze und Startseite)

Stand: Entwurf, 09.12.2026. Grundlage: Teil 9 (`09-kern-grundlage.md`, Regeln 1.2), Teil 5 (`05-belegungen.md`), `docs/umbau/funktionen.md`.

Die Regeln für das Buchen haben sich mit dem Umbau nicht geändert (Teil 5, Abschnitt 11: „Die Regel selbst ändert sich nicht“). Dieses Paket stellt die Module für Plätze und Startseite auf die neuen Namen der Datenbank um. Die Rechenlogik bleibt.

## 1. Umfang und Grenzen

**Im Paket:** `booking.ts`, `home.ts`, `courtStatus.ts`, `freeSlots.ts`, `offeneSpiele.ts`, `mitspielerFilter.ts`, `tennisAngaben.ts` mit ihren Tests; die Golden-Bereiche `zeit` und `plaetze` (`src/golden/faelle/` und `aufrufe/`); die eigenen Zeilen in `index.ts`.

**Nicht im Paket:** alles aus Teil 9, Regel 9 (`errors.ts`, `client.ts`, `ich.ts`, `rollen.ts`, `zugang.ts`); `benachrichtigungen.ts` (Paket 3); die übrigen Golden-Bereiche; `apps/`, `supabase/`.

**Braucht keine Datenbank.** Kein `db:reset`, kein `db:test`; es läuft eine zweite Sitzung nebenher. Geprüft wird mit `pnpm --filter @tcm/core typecheck` und `test`, ESLint über `packages` und am Ende die CI.

## 2. Grundsatz für dieses Paket

- **Zeilen aus der Datenbank** tragen die Namen der Datenbank (Regel 2). Das betrifft die Typen der Zeilen und die Felder, die Funktionen aus ihnen lesen.
- **Eigene Formen des Kerns bleiben,** wie sie sind: Optionen von Funktionen (`courtId`, `durationMinutes`, `openingMinutes`), abgeleitete Typen (`BookingTypeInfo`, `BookingRules`, `FreeWindow`, `FreeGap`, `UmsetzZiel`, `BookingActions`, `TimelineSegment`) und Namen von Funktionen (Regel 3). iOS und Android führen dieselben Namen.
- **Kommentare** nennen die neuen RPCs und Tabellen. Kein Kommentar nennt mehr `create_booking`, `day_schedule`, `booking_types`, `members`.
- **Ergebnisse bleiben gleich.** In den Golden Files dieses Pakets ändern sich nur Schlüssel und Enum-Werte in `input`, kein `output` (Ausnahmen in Abschnitt 6).

## 3. Zeilen: alt nach neu

Die Spalten rechts sind aus den Migrationen zu prüfen (`20270101001600_plaetze.sql`, `20270101001700_buchungen.sql`, `20270101001900_*.sql`, `20270101002600_benachrichtigungen.sql`) und gegen `database.types.ts`; weicht etwas ab, gilt die Datenbank.

| Typ oder Stelle im Kern | Bisher | Neu | Quelle |
|---|---|---|---|
| `BookingTypeRow` | `code, name, duration_minutes, min_players, max_players, requires_partner` | `schluessel, name, dauer_minuten, min_spieler, max_spieler, mitspieler_pflicht` | `belegungsarten_aktiv` |
| `OccupiedSlot` | `court_id, starts_at, ends_at` | `platz_id, beginn, ende` | `tagesplan` |
| Kennung der Buchung (`UmsetzBuchung`, `occupied`) | `booking_id` | `belegung_id` | `tagesplan`, `meine_buchungen` |
| `OccupancyFlags` | `kind, is_own, bin_dabei, partner_wanted, frei, series_id` | `sorte, ist_eigene, bin_dabei, sucht_mitspieler, frei, serie_id` | `tagesplan` |
| Wert für eine Sperrung | `kind === "blocking"` | `sorte === "sperrung"` (Enum `belegungssorte`) | |
| `blockingLabel` | `title, type_name` | `titel, art_name` | `tagesplan` |
| `CourtSlot` | `title` | `titel` | |
| `upcomingBookings`, `bookingKicker`, `dayLabel`, `dayTag` | `starts_at, ends_at` | `beginn, ende` | `meine_buchungen` |
| `startseitenNeuigkeiten` | `read_at, created_at` | `gelesen_am, angelegt_am` | `meine_benachrichtigungen` |
| `sumOpenDrinks` | `total_cents, voided_at` | `summe_cent, storniert_am` | `meine_entnahmen` |
| `offenesSpielText` | `owner_name, players, frei` | `bucher_name, spieler, frei` | `offene_spiele` |
| `PartnerFuer` | `"female" \| "male"` | `"weiblich" \| "maennlich"` | `private.suchfilter_pruefen` |
| `TennisAngaben` | `tennis_lk, nuliga_id, mannschaft_interesse` | `lk, nuliga_id` | `mein_profil` |

`bookingTypeInfo(row)` bildet weiter auf `BookingTypeInfo` ab (`code` aus `schluessel`, `requiresPartner` aus `mitspieler_pflicht`).

## 4. Einzelheiten je Modul

### 4.1 `booking.ts`

- `buchungsregelnLesen(zeile)` (neu): macht aus der Zeile von `buchungsregeln()` (`max_offen, vorlauf_tage, oeffnung, schluss, raster_minuten, anzeige_minuten, gastgebuehr_cent`) ein `BookingRules`, erweitert um `anzeigeMinuten` und `gastgebuehrCent`. Uhrzeiten kommen als `HH:MM:SS` oder `HH:MM`; das Ergebnis trägt `HH:MM`. Der Leser wirft nicht (Regel 5); fehlt die Zeile, liefert er `null`.
- `checkQuota(used, allowed)` bleibt; der Kommentar nennt `mein_kontingent()` mit `belegt` und `erlaubt`.
- `bookingActions`: unverändert in der Regel. Die Kommentare nennen `buchung_stornieren`, `buchung_mitspieler_setzen`, `buchung_austragen`, `buchung_mitspielen`, `private.darf_plaetze`.
- `latestStart`, `checkSlot`, `checkPlayers`, `missingPlayers`, `canStartAt`, `nextSlotMinute`, `freeCourtsNow`, `umsetzZiele`, `slotsForDay`: nur die Felder aus Abschnitt 3.
- Die Meldungen in `checkSlot` schreiben „höchstens“ mit Umlaut (bisher „hoechstens“). Das ist die einzige Textänderung; sie ändert das Golden File nur, wenn ein Fall den Text trägt.

### 4.2 `home.ts`, `courtStatus.ts`, `freeSlots.ts`, `offeneSpiele.ts`

Nur die Felder aus Abschnitt 3. `occupancyKind` liest `sorte`, `ist_eigene`, `sucht_mitspieler`, `serie_id`; die Reihenfolge der Prüfungen bleibt.

### 4.3 `mitspielerFilter.ts`

- `PartnerFuer` und `PARTNER_FUER_TEXT` mit den deutschen Werten; die Texte „Damen“ und „Herren“ bleiben.
- `partnerFilterAusEingabe` erkennt `weiblich` und `maennlich`.
- `partnerFilterAusZeile` liest beide Formen: `lk_von, lk_bis, fuer` (aus `offene_spiele`) und `suche_lk_von, suche_lk_bis, suche_fuer` (aus `tagesplan`). Sind beide da, gilt die erste.
- Die Meldungen zur LK bleiben; wo die Datenbank denselben Fall meldet (`private.suchfilter_pruefen`), wird der Wortlaut verglichen und im PR genannt, wenn er abweicht. Angleichen ist nicht Teil des Pakets.

### 4.4 `tennisAngaben.ts`

- `MANNSCHAFT_INTERESSE_TEXT`, `MANNSCHAFT_INTERESSE_HINWEIS` und das Feld `mannschaft_interesse` entfallen (Teil 9, Entscheidung 4).
- `TennisRpcArgumente` entfällt. `tennisEingabePruefen({ lk, nuliga_id })` liefert bei Erfolg `{ ok: true, aenderung: { lk: string | null, nuliga_id: string | null } }`, passend zu `person_aendern(p_aenderung jsonb)`. Leere Eingabe wird `null`.
- `tennisKurzfassung` nennt LK und nuLiga-ID, sonst „Noch keine Angaben“.

## 5. Tests

1. Jeder bestehende Test der sieben Module läuft mit den neuen Namen; kein Fall entfällt, außer denen zum Mannschaftsinteresse.
2. `buchungsregelnLesen`: Zeile aus dem Seed als Beispiel (`src/beispiele/buchungsregeln.json`, Regel 5), dazu `null`, `{}`, Uhrzeit mit und ohne Sekunden. Das Beispiel holt die Sitzung lesend vom laufenden Stack (ein Aufruf der RPC als `anna@tcm.local`, kein `db:reset`). Läuft der Stack nicht oder nutzt ihn gerade die andere Sitzung für `db:reset`, wird das Beispiel aus der Migration von Hand gebildet und das im Test vermerkt.
3. `partnerFilterAusZeile` mit beiden Formen.
4. `tennisEingabePruefen`: leere Eingaben werden `null`; zu lange nuLiga-ID; ungültige LK.
5. Golden-Test grün.

## 6. Golden Files

- Bereiche `zeit` und `plaetze` (Teil 9, Abschnitt 10): Eingaben in `faelle/zeit.ts` und `faelle/plaetze.ts` umschreiben, `aufrufe/` anpassen, `build:golden`.
- **Prüfung:** Der Diff in `packages/core/golden/` zeigt für diese Dateien nur geänderte Schlüssel und Enum-Werte unter `input`. Jede Änderung unter `output` wird im PR einzeln begründet. Erwartet ist keine, außer einem Fall, der den Text aus 4.1 trägt.
- `sumOpenDrinks` gehört zu diesem Paket (liegt in `home.ts`).
- Der PR listet die geänderten Golden Files (Regel 7).

## 7. Was der PR nennt

- geänderte Golden Files und jede Änderung an einem `output`,
- Fundstellen in `apps/web`, die durch umbenannte Typen und Felder brechen (Liste für Phase 3, nach Modul),
- abweichende Wortlaute zwischen Kern und Datenbank (4.3),
- Fehler der Datenbank, die aufgefallen sind (Regel 1).

## 8. Bewusst anders als bisher

| Bisher | Neu |
|---|---|
| englische Feldnamen der alten Tabellen | Namen der Datenbank |
| `female`, `male` in der Mitspielersuche | `weiblich`, `maennlich` |
| Interesse an einer Mannschaft im Tennis-Profil | entfällt |
| drei eigene Argumente für `save_my_tennis` | eine Änderung für `person_aendern` |
