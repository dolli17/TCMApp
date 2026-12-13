# Umbau, Teil 18: Web, die Bereiche (Phase 3, Pakete W1 bis W6)

Sechs Pakete stellen das Web Bereich für Bereich auf die neue Datenbank und den neuen Kern um. Sie laufen nebeneinander, jedes in einer eigenen Sitzung und einem eigenen Worktree. Grundlage ist W0 (`17-web-grundlage.md`); dessen **Abschnitt 1 (Regeln für alle Web-Pakete) gilt hier vollständig** und wird nicht wiederholt.

Zum Nachschlagen: `16-uebergabe-phase-3.md` (Zuordnung alt → neu für RPCs, Tabellen und Spalten, je Bereich die RPCs, der Kopf `x-tcm-person`), `funktionen.md`, `packages/core/src/database.types.ts`, die Leser und Beispiele des Kerns.

## 1. Was jedes Paket tut

1. **Alle Dateien seines Bereichs umstellen** (Abschnitt 3), nicht nur die mit Typfehlern. Eine Komponente ohne Typfehler kann trotzdem alte Namen in ihren Props tragen (`first_name`, `member_id`, `status`): Felder heißen danach wie in der Datenbank und im Kern, eigene Zwischentypen mit alten Namen entfallen.
2. **Kein direkter Zugriff auf Tabellen,** wo es eine RPC gibt. Bleibt einer übrig, nennt ihn der PR unter „Fehlt“.
3. **Rechnen und Sätze aus dem Kern.** Was die Seite bisher selbst ausrechnete oder formulierte und der Kern jetzt kann, nimmt sie von dort.
4. **Der richtige Client** (`17-web-grundlage.md`, Abschnitt 3): `supabaseFuerPerson()` in den Mitgliederbereichen, `supabaseFuerAbrechnung()` nur für `mein_beitrag` und `meine_forderungen`, `createServerSupabase()` in der Verwaltung, an der Theke und für das Konto selbst. Nach jedem Aufruf mit Kopf `handelnAbgelehntBehandeln(error)`.
5. **Wer kein Mitglied ist:** Seiten, die nur Mitgliedern etwas zeigen (Buchen, Getränke), zeigen Personen ohne laufende Mitgliedschaft einen Leerzustand mit dem Weg zum Antrag statt eines Fehlers. Maßgeblich ist die handelnde Person (`handelndePerson(ich)?.mitglied`).
6. **Minderjährige:** Was ein Kind selbst darf, sagt die Datenbank (Einstellung `minderjaehrige.erlaubt`). Lehnt sie ab, zeigt die Seite ihren Satz.
7. **Seine Dateien aus `apps/web/umbau-offen.txt` nehmen.** Am Ende steht keine Datei des Bereichs mehr in der Liste. `node scripts/web-umbau.mjs` ist grün.
8. **Seine E2E-Dateien** auf die Helfer und Konten aus W0 umziehen, ohne sie auszuführen (`e2e/hilfen.ts`: `NUTZER`, `PERSON_ID`, `MITSPIELER`, `ZAHLERIN`). `e2e/` ist vom Typecheck ausgenommen; ESLint muss grün sein.
9. **Fremde Dateien nicht anfassen.** Braucht das Paket eine Änderung in einer Datei eines anderen Pakets oder von W0, steht sie im PR unter „Für andere“. Einzige gemeinsame Datei ist `apps/web/umbau-offen.txt`: Dort löscht jedes Paket nur seine eigenen Zeilen.
10. **Vor dem PR** auf `origin/umbau` rebasen. Ein Konflikt in `umbau-offen.txt` wird gelöst, indem die Zeilen beider Seiten entfallen, die jeweils gelöscht wurden.

## 2. Was sich quer durch alle Bereiche ändert

| Früher | Jetzt |
|---|---|
| Mitglied (`members`) mit Status | Person (`personen`) und, wenn sie Mitglied ist, eine Mitgliedschaft. „Archiviert“ gibt es nicht mehr; wer keine laufende Mitgliedschaft hat, behält den Zugang und ist kein Mitglied |
| `getCurrentMember()`, `isAdmin(roles)` | `ichHolen()`, `ich.volle_rechte`, `hatPlatzRechte(ich.rollen)` |
| Familie, Kind hängt am Elternteil | Vertretung (`art = vertretung`) und Zahler (`art = zahler`); der Umschalter |
| Beträge und Posten (`charges`) | Forderungen, Zahlungen, Einzüge, Lastschriften (`geld.ts`, `forderungen.ts`, `einzug.ts` im Kern) |
| Buchungen und Sperren getrennt | Belegungen mit Arten (`booking.ts`, `plaetze` im Kern) |
| Kündigung sofort | Kündigung als Antrag, der Vorstand bestätigt (`kuendigungStand`, `KUENDIGUNG_TEXT`) |
| Login entsteht mit dem Mitglied | erst die Person, dann die Einladung (`anmeldedienst`) |
| Mannschaften | entfallen |

## 3. Die Pakete und ihre Dateien

Pfade unter `apps/web/src`, E2E unter `apps/web/e2e`. Steht eine Datei in keiner Zeile, gehört sie dem Paket, dessen Seiten sie als einziges einbinden; im Zweifel nennt der PR sie unter „Für andere“ und lässt sie liegen.

Gemeinsame Bausteine ohne Daten (`Rueckmeldung`, `KnopfInhalt`, `Fehlerzustand`, `Leerzustand`, `Listenzeile`, `BlattKopf`, `FensterKnopf`, `VerwerfenFrage`, `ZurueckKnopf`, `Gruppe`, `KapselFeld`, `LiveSuche`, `Toast`, `Reiter`, `VerwaltungsKopf`) ändert kein Paket.

### W1 Plätze

- `app/page.tsx` (Startseite), `app/plan/**`, `app/admin/plaetze/**`
- `components/`: `Belegungsplan`, `BuchungsFenster`, `GebuchtAnsicht`, `MeineBuchungen`, `Mitspielersuche`, `OffeneSpiele`, `PlanAbo`, `PlanSegmente`, `PlatzVerwaltung`, `SerienFormular`, `SerienListe`, `SperrungenListe`, `SperrGrund`, `TagImBlick`, `SpielKarteTeile`, `MiniZeitleiste`, `BuchungsRegeln`
- E2E: `buchungsregeln`, `plaetze-serien`, `sperrungen`, `mitspielersuche-filter`
- Besonderes: Realtime hört auf `belegungen`. Die Startseite zeigt auch Veranstaltungen und Getränke; sie ruft dafür die neuen RPCs selbst und importiert keine Aktionen aus W2.

### W2 Verein und Theke

- `app/verein/**`, `app/admin/veranstaltungen/**`, `app/admin/arbeitsdienst/**`, `app/admin/getraenke/**`, `app/kiosk/**`
- `components/`: `EventAnmeldung`, `EventKarte`, `EventZeile`, `Getraenkekarte`, `GetraenkemonatKarte`, `GetraenkeVerwaltung`, `KioskOberflaeche`, `TeilnehmerVerwaltung`, `VeranstaltungsAktionen`, `VeranstaltungsFormular`, `VereinSegmente`, `ArbeitsdienstTeile`, `DienstBalken`, `Hochzaehlen`, `Rueckfrage`
- `lib/veranstaltungen.ts`, `lib/verein.ts`
- E2E: `getraenke-korb`, `getraenke-verwaltung`, `veranstaltungen`, `kiosk-ios-stil`
- Besonderes: Die Theke arbeitet als Thekengerät (`ich.theke`), ohne Person. Stornieren richtet sich nach `stornierbar_bis` (`canVoidSelf`). Veranstaltungen: `eventSchritte`, `eventTodos`, `eventFormularPruefen`, `eventMeineGebuehrText` aus dem Kern.

### W3 Konto, Onboarding, Antrag

- `app/konto/**`, `app/onboarding/**`, `app/antrag/**`, `app/benachrichtigungen-aktionen.ts`, `app/merkmale-aktionen.ts`
- `components/`: `KontoReiter`, `KontoSymbole`, `KontoUnterseite`, `KontoloeschungFormular`, `Benachrichtigungen`, `OnboardingAssistent`, `Antragsformular`, `MerkmaleKarte`, `Stammdatenkarte`, `Bewegung`
- `lib/konto.ts`
- E2E: `konto`, `konto-tennis`, `onboarding`, `verein-konto`
- Besonderes:
  - Der Umschalter am Telefon oben auf der Seite „Konto“ (`PersonUmschalter` aus W0).
  - Abrechnung über `supabaseFuerAbrechnung()`; ist eine Person mit `art = zahler` gewählt, zeigt nur die Abrechnung deren Daten.
  - Kündigung als Antrag mit den vier Ständen aus `kuendigungStand`; Konto löschen über `konto_loeschen_pruefen` und `konto_loeschen`.
  - Antrag ohne Konto über die Edge Function `mitgliedsantrag` (`antragEingabe`), aus dem Konto über `antrag_aus_konto` (`antragAusKontoEingabe`): Wer kein Mitglied ist, stellt ihn für sich, ein Elternteil auch für Kinder. Bestätigung über `ANTRAG_BESTAETIGUNG`.
  - Kinderzugang: `kind_zugang_vorbereiten`, danach `anmeldedienst({ aktion: "kind_einladen", … })`.
  - Onboarding nach `meinOnboardingLesen` und `ONBOARDING_SCHRITT_TITEL`.
  - `MerkmaleKarte` und `Stammdatenkarte` nutzt auch die Verwaltung (W4). W3 stellt die Komponenten um und hält ihre Props so, dass W4 sie mit den Daten aus `person_akte` füllen kann; die Aktionen der Verwaltung reicht W4 als Prop hinein.
  - Die neuen Wörter aus W0 (`Mitglied werden`, `Nur Abrechnung`, `Du handelst für …`, `Zurück zu mir`) kommen in `docs/begriffe.md`.

### W4 Verwaltung: Mitglieder und Anträge

- `app/admin/page.tsx`, `app/admin/layout.tsx`, `app/admin/mitglieder/**`
- `components/`: `AntragsAkte`, `BankUndMandatKarte`, `BeitragsartenKarte`, `GefahrenzoneKarte`, `LoginKarte` (nur die Anbindung an die Aktion), `MitgliedAkte`, `MitgliedAnlegenFenster`, `MitgliederKopf`, `MitgliederTabelle`, `MitgliedschaftsKarte`, `NotizFeld`, `Personensuche`, `ZugehoerigkeitKarte`, `FilterMenue`, `VerwaltungSuche`, `VerwaltungRahmen`
- `lib/beitragsarten.ts`
- E2E: `mitglieder`, `mitglieder-verwaltung`
- Besonderes:
  - Die Akte liest `person_akte` (`personAkteLesen`) statt elf Tabellen; Anträge über `antraege_uebersicht` und `antrag_akte` (`antragAkteLesen`).
  - Anlegen: `person_anlegen`, danach `anmeldedienst({ aktion: "einladen" })`. Annehmen: `antragsperson_annehmen`, danach `einladenNachAnnahme` und `einladen`.
  - Sperren über `person_sperren`, Löschen über `konto_loeschen_verwaltung`, Kündigung bestätigen über `kuendigung_bestaetigen`, Rollen über `rolle_setzen`.
  - Der Stand der Anmeldung kommt aus `ladeAnmeldungStand` (`lib/einladungen.ts`).
  - Vertretungen und Zahler in `ZugehoerigkeitKarte`.
  - Finanzen in der Akte (`finanz-aktionen.ts`, `BankUndMandatKarte`, `BeitragsartenKarte`) rufen die neuen RPCs selbst; Komponenten aus W5 werden nicht geändert.

### W5 Verwaltung: Finanzen

- `app/admin/finanzen/**`, `app/admin/kasse/**`
- `components/`: `ArtMarke`, `BeitragslaufKarte`, `EinzugVorbereiten`, `ForderungAnlegen`, `ForderungVonHand`, `ForderungsListe`, `ForderungsTabelle`, `Geldweg`, `KassenKennzahlen`, `LastschriftLauf`, `LaufListe`
- E2E: `kasse-geld`, `sepa`
- Besonderes: Geldweg Variante A wie im Zielbild. Die drei schon neuen Aufrufe (`einzug_vorbereiten`, `einzug_vorschau`, `naechster_einzugstag`) prüfen. Wörter und Töne der Stände aus dem Kern (`EINZUGSSTAND` und Nachbarn). Die Bankdatei kommt aus `einzug_datei_daten` und dem Kern; die Route `einzuege/[id]/datei` bleibt der einzige Ort, der sie ausliefert.

### W6 Verwaltung: Einstellungen

- `app/admin/einstellungen/**`, `app/admin/einstellungs-aktionen.ts`
- `components/`: `EinstellungenNav`, `EinstellungsGruppe`, `EinstellungsSeite`, `BeitragsartenPflege`, `MerkmalsFormular`
- E2E: `einstellungen`, `protokoll`
- Besonderes: Einstellungen über den Katalog (`einstellungen.ts` im Kern: Vorprüfung, Euro-Felder), Rollen über `ROLLEN` und `rolle_setzen`, Thekengeräte über `kiosk_geraet_anlegen` und den Anmeldedienst (`theke_anlegen`, `theke_passwort`). Seiten der Einstellungen binden Komponenten aus W1 (`PlatzVerwaltung`, `BuchungsRegeln`), W2 (`GetraenkeVerwaltung`, `ArbeitsdienstTeile`) ein: W6 stellt nur die Seite um und reicht die Daten in der Form hinein, die die Komponente nach ihrem Paket erwartet. Passt das beim Rebase noch nicht zusammen, bleibt die Seite in der Liste und steht im PR.

## 4. Was dem Schlusspaket bleibt

Nicht Teil von W1 bis W6: die übergreifenden E2E-Dateien (`ablaeufe`, `barrierefreiheit`, `bewegung`, `darstellung`, `lesbarkeit`, `formulare-ios-stil`, `knoepfe-ios-stil`, `reste-ios-stil`, `verwaltung-ios-stil`), der Seed (ein Kind mit offenem Onboarding, die Sperrung auf Platz 8), `next build`, das Ausführen aller E2E-Tests, `UMBAU_PHASE=3` und `.github/workflows/ci.yml`.

## 5. Prüfung und PR

1. `node scripts/web-umbau.mjs` grün; keine Datei des Pakets steht in der Liste, oder sie steht mit Grund im PR.
2. `pnpm exec eslint apps/web/e2e` grün für die eigenen Dateien.
3. `pnpm --filter @tcm/core test` grün, falls der Kern berührt wurde.
4. Agent `pruefer` vor dem PR.
5. PR nach `umbau`, Titel „Umbau W<n>: Web, <Bereich>“. Er nennt: die Seiten des Bereichs mit den RPCs, die sie jetzt rufen; „Fehlt“ (im Kern oder in der Datenbank); „Für andere“; Entscheidungen; Fragen an Lucas mit Vorschlag; und ehrlich, was nicht geprüft wurde (kein Build, kein E2E, nichts im Browser gesehen).
