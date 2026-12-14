import { expect, test, type Page } from "@playwright/test";
import { anmelden, erfolgIn, NUTZER, PERSON_ID } from "./hilfen";
import { formatCents, formatCentsZahl } from "@tcm/core";
import { sqlLokal, sqlWert } from "./lokale-db";
import { zeileIn } from "./verwaltung-hilfen";
import onboardingZuruecksetzen from "./onboarding-zuruecksetzen";

/**
 * Zweite Sammel-Migration mit Nachzug im Web (docs/umbau/21-sammel-2.md).
 *
 * Je Punkt mit Oberfläche ein Test. Kein Test überspringt still: Fehlt der
 * Zustand aus dem Seed, scheitert er. Was ein Test an der Datenbank ändert,
 * räumt er am Ende selbst wieder ab (sqlLokal, nur gegen den lokalen Stack).
 */

/** Ein Wert aus einer RPC, aufgerufen als Adam Admin (volle Rechte). */
function alsAdmin(ausdruck: string, zweck: string): string {
  return sqlWert(
    `select set_config('request.jwt.claims', json_build_object('sub',
       (select auth_user_id from public.personen where id = '${PERSON_ID.admin}'), 'role', 'authenticated')::text, false) \\g /dev/null
     select (${ausdruck})::text;`,
    zweck,
  );
}

/** Im Umschalter der Seitenleiste für eine Person handeln (am Rechner). */
async function handelnFuer(page: Page, name: string) {
  const umschalter = page.locator(".seitenleiste details.person-umschalter");
  await umschalter.locator("summary").click();
  await umschalter.locator(".umschalter-liste").getByRole("button", { name }).click();
  await expect(umschalter.locator("summary")).toContainText(name);
}

// ---------------------------------------------------------------------------
// W1 Wieder aufnehmen
// ---------------------------------------------------------------------------

test.describe("W1 Wieder aufnehmen", () => {
  const otto = PERSON_ID.ausgetreten;

  test.afterEach(() => {
    sqlLokal(
      `delete from public.beitragszuordnungen
        where mitgliedschaft_id in (select id from public.mitgliedschaften where person_id = '${otto}' and ende is null);
       delete from public.mitgliedschaften where person_id = '${otto}' and ende is null;
       update public.personen set onboarding_abgeschlossen_am = coalesce(onboarding_abgeschlossen_am, now()) where id = '${otto}';`,
      "Otto wieder ausgetreten",
    );
  });

  test("die Akte eines Ausgetretenen nimmt ihn mit neuer Mitgliedschaft wieder auf", async ({ page }) => {
    await anmelden(page, NUTZER.vorstand);
    await page.goto(`/admin/mitglieder/${otto}`);
    const profil = page.getByRole("region", { name: "Profil" });
    await expect(profil.locator(".statusmarke").first()).toHaveText("ausgetreten");

    await page.getByRole("button", { name: "Wieder aufnehmen" }).click();
    const blatt = page.getByRole("dialog", { name: "Wieder aufnehmen" });
    await expect(blatt).toBeVisible();
    // Ohne Beitragsart nimmt das Formular nichts an.
    await blatt.getByLabel("Beitragsart").selectOption({ index: 1 });
    await blatt.getByRole("button", { name: "Wieder aufnehmen" }).click();

    await expect(erfolgIn(page)).toContainText("Wieder aufgenommen.");
    await expect(blatt).toBeHidden();
    await expect(profil.locator(".statusmarke").first()).toHaveText("Mitglied");
    await expect(page.getByRole("button", { name: "Wieder aufnehmen" })).toHaveCount(0);
  });

  test("ein Beginn vor dem alten Ende wird mit dem Satz der Datenbank abgewiesen", async ({ page }) => {
    await anmelden(page, NUTZER.vorstand);
    await page.goto(`/admin/mitglieder/${otto}`);
    await page.getByRole("button", { name: "Wieder aufnehmen" }).click();
    const blatt = page.getByRole("dialog", { name: "Wieder aufnehmen" });
    // Das Feld begrenzt den Beginn (min); die Datenbank prüft trotzdem.
    await blatt.locator('input[name="beginn"]').evaluate((el: HTMLInputElement) => {
      el.removeAttribute("min");
      el.value = "2025-06-01";
    });
    await blatt.getByLabel("Beitragsart").selectOption({ index: 1 });
    await blatt.getByRole("button", { name: "Wieder aufnehmen" }).click();
    await expect(blatt.locator(".hinweis.fehler")).toContainText("Der Beginn liegt vor dem Ende der letzten Mitgliedschaft.");
  });
});

// ---------------------------------------------------------------------------
// W2 Zugang pausieren
// ---------------------------------------------------------------------------

test.describe("W2 Zugang pausieren", () => {
  test.use({ viewport: { width: 1280, height: 900 } });
  const kai = PERSON_ID.kind;

  test.afterEach(() => {
    sqlLokal(`update public.personen set zugang_pausiert_am = null where id = '${kai}';`, "Pause von Kai aufheben");
  });

  test("der Elternteil pausiert den Zugang des Kindes und gibt ihn wieder frei", async ({ page, browser }) => {
    await anmelden(page, NUTZER.eltern);
    await handelnFuer(page, "Kai Elternteil");
    await page.goto("/konto/profil");

    const schalter = page.getByRole("switch", { name: "Zugang pausieren" });
    await expect(schalter).not.toBeChecked();
    await schalter.click();
    await expect(erfolgIn(page)).toContainText("Der Zugang von Kai ist pausiert.");
    await page.reload();
    await expect(page.getByRole("switch", { name: "Zugang pausieren" })).toBeChecked();

    // Kai selbst kommt jetzt nicht mehr hinein.
    const kaiSeite = await (await browser.newContext()).newPage();
    await anmelden(kaiSeite, NUTZER.kind);
    await expect(kaiSeite).toHaveURL(/\/kein-zugang\?grund=pausiert$/);
    await kaiSeite.context().close();

    await page.getByRole("switch", { name: "Zugang pausieren" }).click();
    await expect(erfolgIn(page)).toContainText("Kai kann sich wieder anmelden.");
    await page.reload();
    await expect(page.getByRole("switch", { name: "Zugang pausieren" })).not.toBeChecked();
  });

  test("für sich selbst gibt es keinen Schalter", async ({ page }) => {
    await anmelden(page, NUTZER.eltern);
    await page.goto("/konto/profil");
    await expect(page.getByRole("switch", { name: "Zugang pausieren" })).toHaveCount(0);
  });
});

// ---------------------------------------------------------------------------
// W3 Ohne Mandat
// ---------------------------------------------------------------------------

test.describe("W3 Ohne Mandat", () => {
  test("die Kachel zählt und filtert wie die Datenbank, auch Gesperrte und Personen im Onboarding", async ({ page }) => {
    await anmelden(page, NUTZER.admin);
    await page.goto("/admin/mitglieder");
    const kachel = page.getByRole("navigation", { name: "Ansichten" }).getByRole("link", { name: /^Ohne Mandat/ });
    const zahl = Number(await kachel.locator(".zahl").textContent());
    expect(zahl).toBeGreaterThanOrEqual(3);

    await kachel.click();
    await expect(page).toHaveURL(/art=ohne-mandat/);
    const liste = page.locator('.liste-gruppe[aria-label="Mitglieder"]');
    // Im Seed: Clara ohne Mandat, Gerd gesperrt, Nora im Onboarding. Anna hat ein Mandat.
    await expect(liste).toContainText("Cross");
    await expect(liste).toContainText("Gesperrt");
    await expect(liste).toContainText("Neu");
    await expect(liste).not.toContainText("Aufschlag");
    await expect(page.locator(".tabellenfuss")).toContainText(new RegExp(`^${zahl} Personen ·`));
  });
});

// ---------------------------------------------------------------------------
// W4 Summen aus der Datenbank
// ---------------------------------------------------------------------------

test.describe("W4 Summen", () => {
  test("die Karten der Finanzen und das Geld der Akte zeigen die Summen aus forderungen_summen", async ({ page }) => {
    const summe = (filter: string, staende: string[]) =>
      Number(alsAdmin(
        `select coalesce(sum(summe_cent), 0) from public.forderungen_summen('${filter}'::jsonb)
          where stand in (${staende.map((s) => `'${s}'`).join(", ")})`,
        "Summe lesen",
      ));
    const offen = summe("{}", ["offen"]);
    const zurueck = summe("{}", ["ruecklaeufer", "zur_klaerung"]);
    const bernd = summe(`{"person_id": "${PERSON_ID.bernd}"}`, ["offen", "ruecklaeufer", "zur_klaerung", "angekuendigt", "im_einzug"]);
    expect(bernd).toBeGreaterThan(0);

    await anmelden(page, NUTZER.admin);
    await page.goto("/admin/finanzen");
    const karte = (stand: string) => page.locator(`a.stand-karte[href$="stand=${stand}"] b`);
    await expect(karte("offen")).toHaveText(formatCents(offen));
    await expect(karte("ruecklaeufer")).toHaveText(formatCents(zurueck));

    await page.goto(`/admin/mitglieder/${PERSON_ID.bernd}`);
    await expect(page.locator(".geld-karte .geld-summe")).toHaveText(formatCents(bernd));
  });
});

// ---------------------------------------------------------------------------
// W5 Ganze Stunden
// ---------------------------------------------------------------------------

test.describe("W5 Ganze Stunden", () => {
  test("Einsatz anlegen und Stunden eintragen nehmen nur ganze Zahlen, die Liste zeigt keine Nachkommastellen", async ({ page }) => {
    await anmelden(page, NUTZER.admin);
    await page.goto("/admin/veranstaltungen/neu");
    await page.getByRole("button", { name: "Arbeitseinsatz", exact: true }).click();
    const jeTeilnahme = page.getByLabel("Stunden je Teilnahme");
    await expect(jeTeilnahme).toHaveAttribute("step", "1");
    await expect(jeTeilnahme).toHaveAttribute("min", "1");

    // Clara hat im Seed in jedem Jahr 3 Stunden.
    const vorjahr = Number(new Intl.DateTimeFormat("sv-SE", { timeZone: "Europe/Berlin" }).format(new Date()).slice(0, 4)) - 1;
    await page.goto(`/admin/arbeitsdienst?jahr=${vorjahr}&stand=alle&q=Cross`);
    const zeile = zeileIn(page, `Arbeitsdienst ${vorjahr}`, "Cross");
    await expect(zeile).toContainText("3 / 8 Std");
    await expect(zeile).not.toContainText(",");
    await zeile.getByRole("link").click();
    const blatt = page.getByRole("complementary", { name: /^Arbeitsdienst von / });
    const feld = blatt.getByLabel("Stunden");
    await expect(feld).toHaveAttribute("step", "1");
    await expect(feld).toHaveAttribute("min", "1");
  });
});

// ---------------------------------------------------------------------------
// W6 Stand der Beiträge, Person
// ---------------------------------------------------------------------------

test.describe("W6 Benennungen", () => {
  test("die Karte heißt „Stand der Beiträge“, Forderung anlegen fragt nach der Person", async ({ page }) => {
    await anmelden(page, NUTZER.admin);
    const jahr = Number(new Intl.DateTimeFormat("sv-SE", { timeZone: "Europe/Berlin" }).format(new Date()).slice(0, 4));
    await page.goto(`/admin/finanzen?abschnitt=beitraege&jahr=${jahr}`);
    await expect(page.getByRole("heading", { name: "Stand der Beiträge" })).toBeVisible();
    await expect(page.getByText("Forderungen erzeugen")).toHaveCount(0);

    await page.goto("/admin/finanzen?abschnitt=forderungen");
    await expect(page.getByLabel("Person oder Zweck suchen")).toBeVisible();
    await page.getByRole("button", { name: /Forderung anlegen/ }).first().click();
    const fenster = page.locator(".blatt-neu, [role=dialog]").filter({ hasText: "Betrag in Euro" }).first();
    await expect(fenster.getByLabel("Person", { exact: true })).toBeVisible();
    await expect(fenster.getByLabel("Mitglied", { exact: true })).toHaveCount(0);
  });
});

// ---------------------------------------------------------------------------
// W7 Antrag zurückziehen
// ---------------------------------------------------------------------------

test.describe("W7 Antrag zurückziehen", () => {
  test.afterEach(() => {
    sqlLokal(`delete from public.mitgliedsantraege where antragsteller_id = '${PERSON_ID.eltern}';`, "Anträge von Eva löschen");
  });

  test("wer einen Antrag aus dem Konto gestellt hat, kann ihn zurückziehen", async ({ page }) => {
    await anmelden(page, NUTZER.eltern);
    await page.goto("/antrag");
    await page.getByRole("switch", { name: "Ich werde Mitglied" }).check();
    await page.getByRole("button", { name: "Antrag stellen" }).click();
    await expect(page.getByRole("heading", { name: "Dein Antrag" })).toBeVisible({ timeout: 20_000 });

    await page.getByRole("button", { name: "Antrag zurückziehen" }).click();
    const frage = page.getByRole("dialog", { name: "Antrag zurückziehen" });
    await expect(frage).toContainText("Wirklich zurückziehen?");
    // „Nein“ lässt den Antrag stehen.
    await frage.getByRole("button", { name: "Nein" }).click();
    await expect(page.getByRole("heading", { name: "Dein Antrag" })).toBeVisible();

    await page.getByRole("button", { name: "Antrag zurückziehen" }).click();
    await page.getByRole("dialog", { name: "Antrag zurückziehen" }).getByRole("button", { name: "Ja, zurückziehen" }).click();
    await expect(erfolgIn(page)).toContainText("Dein Antrag ist zurückgezogen.", { timeout: 20_000 });
    await expect(page.getByRole("button", { name: "Antrag stellen" })).toBeVisible();
    expect(sqlWert(
      `select count(*) from public.mitgliedsantraege where antragsteller_id = '${PERSON_ID.eltern}'`, "Anträge zählen",
    )).toBe("0");
  });
});

// ---------------------------------------------------------------------------
// W8 Monatslauf jetzt starten
// ---------------------------------------------------------------------------

test.describe("W8 Monatslauf jetzt starten", () => {
  // Der Lauf legt bei eingeschalteter Automatik einen Einzug an; der würde
  // die Tests danach stören. Für diesen Test ist sie aus.
  let automatik = "true";
  test.beforeEach(() => {
    automatik = sqlWert(`select wert from public.einstellungen where schluessel = 'einzug.automatisch'`, "Automatik lesen") || "true";
    sqlLokal(`update public.einstellungen set wert = 'false' where schluessel = 'einzug.automatisch';`, "Automatik aus");
  });
  test.afterEach(() => {
    sqlLokal(`update public.einstellungen set wert = '${automatik}' where schluessel = 'einzug.automatisch';`, "Automatik zurück");
  });

  test("der Notweg fragt nach und startet dann den Monatslauf", async ({ page }) => {
    const einzuegeVorher = sqlWert(`select count(*) from public.einzuege`, "Einzüge zählen");
    await anmelden(page, NUTZER.admin);
    await page.goto("/admin/getraenke");

    await page.getByRole("button", { name: "Monatslauf jetzt starten" }).click();
    const frage = page.getByRole("dialog", { name: "Monatslauf jetzt starten" });
    await expect(frage).toContainText("Jetzt starten?");
    await frage.getByRole("button", { name: "Abbrechen" }).click();
    await expect(frage).toHaveCount(0);

    await page.getByRole("button", { name: "Monatslauf jetzt starten" }).click();
    await page.getByRole("dialog", { name: "Monatslauf jetzt starten" }).getByRole("button", { name: "Ja, starten" }).click();
    await expect(erfolgIn(page)).toContainText("Der Monatslauf ist durch.", { timeout: 30_000 });
    // Vergangene Monate sind danach abgerechnet; keiner wartet mehr.
    await expect(page.getByText("wartet auf den Monatslauf")).toHaveCount(0);
    expect(sqlWert(`select count(*) from public.einzuege`, "Einzüge zählen")).toBe(einzuegeVorher);
  });
});

// ---------------------------------------------------------------------------
// W9 Jahr abrechnen (Pflicht)
// ---------------------------------------------------------------------------

test.describe("W9 Jahr abrechnen", () => {
  const vorjahr = Number(new Intl.DateTimeFormat("sv-SE", { timeZone: "Europe/Berlin" }).format(new Date()).slice(0, 4)) - 1;

  // Die Abrechnung bleibt, wie sie ist (Trigger); nur im lokalen Stack und nur
  // für diesen Test setzt das Aufräumen sie mit ausgesetzten Triggern zurück.
  // Die neuen Forderungen hängen an nichts anderem.
  test.afterEach(() => {
    sqlLokal(
      `begin;
       set local session_replication_role = replica;
       with weg as (delete from public.arbeitsdienst_abrechnungen where jahr = ${vorjahr} returning forderung_id)
       delete from public.forderungen where id in (select forderung_id from weg where forderung_id is not null);
       commit;`,
      "Abrechnung des Vorjahrs zurücksetzen",
    );
  });

  test("„Jahr abrechnen …“ erzeugt die Forderungen für fehlende Stunden, danach ist das Jahr fest", async ({ page }) => {
    // Kein stilles Überspringen: ist das Vorjahr schon abgerechnet, stimmt der Seed nicht.
    expect(
      sqlWert(`select count(*) from public.arbeitsdienst_abrechnungen where jahr = ${vorjahr}`, "Abrechnungen zählen"),
      `Der Seed lässt ${vorjahr} offen (Teil 21, W9)`,
    ).toBe("0");

    await anmelden(page, NUTZER.admin);
    await page.goto(`/admin/arbeitsdienst?jahr=${vorjahr}&stand=alle`);
    const band = page.getByRole("region", { name: `Jahresausgleich ${vorjahr}` });
    // Im Seed fehlen Clara 5 und Gerd 8 Stunden, zu 15 € je Stunde. Andere
    // Tests der Suite legen eventuell weitere Mitglieder an, die im Vorjahr
    // schon dabei waren; deshalb zählt der Knopf mindestens diese beiden.
    await band.getByRole("button", { name: "Jahr abrechnen …" }).click();
    const erzeugen = band.getByRole("button", { name: /^\d+ Forderungen? über .* erzeugen$/ });
    await expect(erzeugen).toBeVisible();
    const [, anzahlText, summeText] = /^(\d+) Forderungen? über (.*) erzeugen$/.exec((await erzeugen.textContent())!.trim())!;
    const anzahl = Number(anzahlText);
    expect(anzahl).toBeGreaterThanOrEqual(2);
    await erzeugen.click();
    await expect(erfolgIn(band)).toContainText(new RegExp(`Mitglieder abgerechnet, ${anzahl} Forderungen? entstanden\\.`), { timeout: 20_000 });

    // So viele Forderungen wie angekündigt, zur angekündigten Summe.
    expect(sqlWert(
      `select count(*) || ':' || sum(betrag_cent) from public.forderungen where art = 'arbeitsdienst' and zeitraum = '${vorjahr}'`,
      "Forderungen zählen",
    )).toBe(`${anzahl}:${Number((summeText ?? "").replace(/[^\d]/g, ""))}`);

    // Forderungen für die fehlenden Stunden, je Person mit Betrag und Text.
    const forderungen = sqlWert(
      `select string_agg(p.nachname || ':' || f.betrag_cent || ':' || f.bezeichnung, '|' order by p.nachname)
         from public.forderungen f join public.personen p on p.id = f.person_id
        where f.art = 'arbeitsdienst' and f.zeitraum = '${vorjahr}' and p.nachname in ('Cross', 'Gesperrt')`,
      "Forderungen lesen",
    );
    expect(forderungen).toBe(
      `Cross:7500:Arbeitsdienst ${vorjahr}: 5 von 8 Stunden nicht geleistet|` +
      `Gesperrt:12000:Arbeitsdienst ${vorjahr}: 8 von 8 Stunden nicht geleistet`,
    );

    // Danach ist das Jahr fest: das Band sagt es, der Knopf ist weg, und
    // Stunden lassen sich nicht mehr nachtragen.
    await page.reload();
    await expect(band).toContainText(`Für ${vorjahr} ist bereits alles abgerechnet.`);
    await expect(band.getByRole("button", { name: "Jahr abrechnen …" })).toHaveCount(0);
    const clara = zeileIn(page, `Arbeitsdienst ${vorjahr}`, "Cross");
    await clara.getByRole("link").click();
    await expect(page.getByRole("complementary", { name: /^Arbeitsdienst von / }))
      .toContainText(`${vorjahr} ist eingefroren, Stunden lassen sich nicht mehr nachtragen.`);
  });
});

// ---------------------------------------------------------------------------
// W10 Mandat
// ---------------------------------------------------------------------------

test.describe("W10 Mandat", () => {
  test.use({ viewport: { width: 1280, height: 900 } });
  const OHNE = "Noch kein Mandat – der Vorstand meldet sich.";

  test("ohne Mandat: Bank und Abrechnung sagen, dass der Vorstand sich meldet", async ({ page }) => {
    await anmelden(page, NUTZER.clara);
    await page.goto("/konto/bank");
    await expect(page.locator(".bank-ohne-mandat")).toContainText(OHNE);
    await page.goto("/konto/abrechnung");
    await expect(page.locator("a.abr-mandat")).toContainText(OHNE);
  });

  test("für ein gewähltes Kind zeigt das Konto den Zahler und sein Mandat", async ({ page }) => {
    await anmelden(page, NUTZER.eltern);
    await handelnFuer(page, "Kai Elternteil");
    await page.goto("/konto");
    await expect(page.getByRole("link", { name: /Bankverbindung & Mandat/ })).toContainText("zahlt Eva");
    await page.goto("/konto/abrechnung");
    await expect(page.getByRole("group", { name: "SEPA-Lastschrift" })).toContainText("Zahlt Eva Elternteil · Mandat aktiv");
  });

  test.describe("ohne Gläubigerdaten", () => {
    let vorher = "";
    test.beforeEach(async () => {
      // Frühere Tests der Suite haben Nora eventuell schon durchs Onboarding geführt.
      await onboardingZuruecksetzen();
      vorher = sqlWert(`select wert::text from public.einstellungen where schluessel = 'sepa.glaeubiger_id'`, "Gläubiger lesen");
      sqlLokal(`update public.einstellungen set wert = '""'::jsonb where schluessel = 'sepa.glaeubiger_id';`, "Gläubiger leeren");
    });
    test.afterEach(async () => {
      sqlLokal(`update public.einstellungen set wert = '${vorher}'::jsonb where schluessel = 'sepa.glaeubiger_id';`, "Gläubiger zurück");
      await onboardingZuruecksetzen();
    });

    test("das Onboarding sagt, dass die Lastschrift noch nicht eingerichtet ist", async ({ page }) => {
      expect(vorher).not.toBe("");
      await anmelden(page, NUTZER.neu);
      await expect(page).toHaveURL(/\/onboarding/);
      await page.getByLabel("Mobil").fill("0170 1234567");
      await page.getByRole("button", { name: "Daten bestätigen" }).click();
      await page.getByLabel(/Ich akzeptiere die Satzung/).check();
      await page.getByLabel(/Ich akzeptiere die Beitragsordnung/).check();
      await page.getByLabel(/Datenschutzerklärung zur Kenntnis genommen/).check();
      await page.getByRole("button", { name: "Zustimmen und weiter" }).click();
      await page.getByRole("button", { name: "Überspringen" }).click();
      await expect(page.locator(".hinweis.fehler"))
        .toHaveText("Die Lastschrift ist noch nicht eingerichtet. Bitte wende dich an den Vorstand.", { timeout: 20_000 });
    });
  });
});

// ---------------------------------------------------------------------------
// W11 Kein Mandatsschritt für ein Kind
// ---------------------------------------------------------------------------

test.describe("W11 Onboarding eines Kindes", () => {
  test.use({ viewport: { width: 1280, height: 900 } });

  test("für ein gewähltes Kind hat das Onboarding keinen Mandatsschritt", async ({ page }) => {
    await anmelden(page, NUTZER.eltern);
    await handelnFuer(page, "Ida Elternteil");
    await page.goto("/onboarding");
    await expect(page.locator(".onboarding-kicker")).toHaveText(/Schritt 1 von 3$/);
    await expect(page.locator(".onboarding-schritte li")).toHaveCount(3);
    await expect(page.locator(".onboarding-schritte")).not.toContainText("Mandat");
    // Auch über die Adresse gibt es den Schritt nicht.
    await page.goto("/onboarding?schritt=mandat");
    await expect(page.locator(".mandatstext")).toHaveCount(0);
    await expect(page.locator(".onboarding-kicker")).toHaveText(/Schritt 1 von 3$/);
  });
});

// ---------------------------------------------------------------------------
// W12 Storno-Minuten aus der Getränkekarte
// ---------------------------------------------------------------------------

test.describe("W12 Getränke", () => {
  let vorher = "";
  test.beforeEach(() => {
    vorher = sqlWert(`select wert::text from public.einstellungen where schluessel = 'getraenke.storno_minuten'`, "Minuten lesen");
    sqlLokal(`update public.einstellungen set wert = '23'::jsonb where schluessel = 'getraenke.storno_minuten';`, "Minuten setzen");
  });
  test.afterEach(() => {
    sqlLokal(`update public.einstellungen set wert = '${vorher}'::jsonb where schluessel = 'getraenke.storno_minuten';`, "Minuten zurück");
  });

  test("der Hinweis zum Zurücknehmen nennt die Minuten aus getraenkekarte", async ({ page }) => {
    expect(vorher).not.toBe("");
    await anmelden(page, NUTZER.mitglied);
    await page.goto("/verein/getraenke");
    await expect(page.getByText("Eine Entnahme lässt sich 23 Minuten lang selbst zurücknehmen.")).toBeVisible();
  });
});

// ---------------------------------------------------------------------------
// W13 Termine des Kreises auf der Startseite
// ---------------------------------------------------------------------------

test.describe("W13 Startseite", () => {
  test.use({ viewport: { width: 1280, height: 900 } });

  test("ein Elternteil sieht die Termine seiner Kinder mit Namen, ein Klick öffnet die Spiele", async ({ page }) => {
    await anmelden(page, NUTZER.eltern);
    await page.goto("/");
    // Im Seed: Kai hat in drei Tagen Platz 3 gebucht, Lina spielt mit.
    const karte = page.locator("a.termin-karte");
    await expect(karte.locator(".termin-fuer")).toHaveText("Kai, Lina");
    await expect(karte).toContainText("Platz 3");
    // Gebucht hat nur Kai: der Hinweis nennt ihn allein, nicht beide.
    await expect(karte.locator(".dein-marker")).toHaveText("Kai hat gebucht");
    // Eva ist kein Mitglied: buchen kann sie nur für ihre Kinder („Buchen für“).
    await expect(page.getByText("Plätze buchen und Getränke eintragen können nur Mitglieder.")).toBeVisible();

    await karte.click();
    await expect(page).toHaveURL(/\/plan\/spiele/);
    // Kein Umschalten mehr (Entscheidung 13.12.2026): die Spiele zeigen Kais Termin ohnehin.
    await expect(page.locator(".seitenleiste details.person-umschalter summary")).toContainText("Ich (Eva)");
  });

  test("wer nur zahlt, sieht die Termine der Person nicht", async ({ page }) => {
    // Pia spielt in sechs Tagen abends mit Bernd; Paul zahlt für Pia, vertritt sie aber nicht.
    const id = sqlWert(
      `select set_config('request.jwt.claims', json_build_object('sub', '00000000-0000-4000-b000-000000000005', 'role', 'authenticated')::text, false) \\g /dev/null
       select public.buchung_anlegen('00000000-0000-4000-c000-000000000006',
         (((now() at time zone 'Europe/Berlin')::date + 6) + time '20:00') at time zone 'Europe/Berlin', 'einzel',
         array['${PERSON_ID.pia}']::uuid[])::text;`,
      "Buchung für Pia anlegen",
    );
    try {
      await anmelden(page, NUTZER.platzwart);
      await page.goto("/");
      await expect(page.getByRole("heading", { level: 1 })).toContainText("Hallo");
      await expect(page.locator(".termin-fuer")).toHaveCount(0);
      await expect(page.locator(".home-spalten")).not.toContainText("Pia");
    } finally {
      sqlLokal(`delete from public.belegungen where id = '${id}';`, "Buchung für Pia löschen");
    }
  });
});

// ---------------------------------------------------------------------------
// W14 Ein Euro-Formatierer
// ---------------------------------------------------------------------------

test.describe("W14 Euro", () => {
  test("Gastgebühr im Feld und in der Abrechnung kommen aus dem Formatierer des Kerns", async ({ page }) => {
    const gast = Number(sqlWert(`select wert::text from public.einstellungen where schluessel = 'buchung.gastgebuehr_cent'`, "Gastgebühr lesen"));
    expect(gast).toBeGreaterThan(0);
    await anmelden(page, NUTZER.admin);
    await page.goto("/admin/einstellungen/buchen");
    await expect(page.getByLabel("Gastgebühr (€)")).toHaveValue(formatCentsZahl(gast));

    // Die Finanzen zeigen jeden Betrag mit formatCents („12,00 €“), nie gekürzt.
    await page.goto("/admin/finanzen");
    const betraege = await page.locator("a.stand-karte b").allTextContents();
    expect(betraege.length).toBe(5);
    for (const b of betraege) expect(b).toMatch(/^-?[\d.]+,\d\d\s€$/);
  });
});

// ---------------------------------------------------------------------------
// W15 Lesefunktionen statt Tabellen
// ---------------------------------------------------------------------------

test.describe("W15 Lesefunktionen", () => {
  // Eine eigene Sperrung: die aus dem Seed hebt ein früherer Test der Suite auf.
  const TITEL = "W15 Netz spannen";
  test.beforeEach(() => {
    alsAdmin(
      `(select angelegt from public.sperrung_anlegen(array['00000000-0000-4000-c000-000000000007']::uuid[],
         ((now() at time zone 'Europe/Berlin')::date + 5 + time '13:00') at time zone 'Europe/Berlin',
         ((now() at time zone 'Europe/Berlin')::date + 5 + time '14:00') at time zone 'Europe/Berlin',
         'platzpflege', '${TITEL}'))`,
      "Sperrung anlegen",
    );
  });
  test.afterEach(() => {
    sqlLokal(`delete from public.belegungen where titel = '${TITEL}';`, "Sperrung entfernen");
  });

  test("Sperrungen, Buchungsarten, Einsätze und Akte zeigen, was die Lesefunktionen liefern", async ({ page }) => {
    await anmelden(page, NUTZER.admin);

    // sperrungen_uebersicht: die Sperrung in fünf Tagen.
    await page.goto("/admin/plaetze?ansicht=sperrungen&zeit=7");
    await expect(page.locator("main")).toContainText(TITEL);
    await expect(page.locator("main")).toContainText("Platz 7");

    // belegungsarten_uebersicht: alle Arten, auch stillgelegte.
    const arten = Number(alsAdmin(`select count(*) from public.belegungsarten_uebersicht()`, "Arten zählen"));
    await page.goto("/admin/einstellungen/buchen");
    await expect(page.getByRole("table", { name: "Buchungsarten" }).locator("tbody tr")).toHaveCount(arten);

    // arbeitsstunden_verwaltung: Claras Einsatz im Vorjahr, im Blatt rechts und in der Akte.
    const vorjahr = Number(new Intl.DateTimeFormat("sv-SE", { timeZone: "Europe/Berlin" }).format(new Date()).slice(0, 4)) - 1;
    await page.goto(`/admin/arbeitsdienst?jahr=${vorjahr}&stand=alle&id=${PERSON_ID.clara}`);
    await expect(page.getByRole("complementary", { name: /^Arbeitsdienst von / }).getByRole("list", { name: "Einsätze" }))
      .toContainText("3 Std");
    await page.goto(`/admin/mitglieder/${PERSON_ID.clara}`);
    await expect(page.getByRole("region", { name: "Verlauf" })).toContainText("Arbeitsdienst: 3 Stunden");
  });
});

// ---------------------------------------------------------------------------
// Aussehen der neuen Bausteine (docs/design/web.md, Abschnitt 3 und 7)
// ---------------------------------------------------------------------------

test.describe("Aussehen der neuen Bausteine", () => {
  test.use({ viewport: { width: 1280, height: 900 } });

  test("Name am Termin, Blatt „Wieder aufnehmen“, Schalter und Rückfragen folgen dem Webdesign", async ({ page }) => {
    // Name am Termin eines Kindes: Kapsel in der Anzeigeschrift.
    await anmelden(page, NUTZER.eltern);
    await page.goto("/");
    const fuer = page.locator("a.termin-karte .termin-fuer");
    await expect(fuer).toHaveCSS("border-top-left-radius", "99px");
    await expect(fuer).toHaveCSS("font-weight", "600");
    expect(await fuer.evaluate((el) => getComputedStyle(el).fontFamily)).toMatch(/Space Grotesk/i);

    // Zugang pausieren: ein Schalter, kein eckiges Häkchen.
    await handelnFuer(page, "Kai Elternteil");
    await page.goto("/konto/profil");
    const schalter = page.getByRole("switch", { name: "Zugang pausieren" });
    await expect(schalter).toHaveClass(/schalter-feld/);

    // Wieder aufnehmen: Hauptknopf in der Karte, das Blatt im neuen Design mit Kästen.
    await anmelden(page, NUTZER.vorstand);
    await page.goto(`/admin/mitglieder/${PERSON_ID.ausgetreten}`);
    const knopf = page.getByRole("button", { name: "Wieder aufnehmen" });
    await expect(knopf).toHaveClass(/knopf haupt/);
    await knopf.click();
    const blatt = page.locator(".blatt-neu.kasten-felder");
    await expect(blatt).toBeVisible();
    await expect(blatt.getByRole("heading", { name: "Wieder aufnehmen" })).toBeVisible();
    await page.keyboard.press("Escape");

    // Monatslauf: leiser Knopf, Rückfrage als modaler Dialog.
    await page.goto("/admin/getraenke");
    const lauf = page.getByRole("button", { name: "Monatslauf jetzt starten" });
    await expect(lauf).toHaveClass(/knopf leise/);
    await lauf.click();
    const frage = page.getByRole("dialog", { name: "Monatslauf jetzt starten" });
    await expect(frage).toBeVisible();
    expect(await frage.evaluate((el) => (el as HTMLDialogElement).open && el.matches(":modal"))).toBe(true);
    await frage.getByRole("button", { name: "Abbrechen" }).click();
  });
});
