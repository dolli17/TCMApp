/**
 * member-login gegen nachgebildetes Auth und PostgREST (Teil 14, Abschnitt 6).
 *
 * Geprüft wird, was die Function selbst entscheidet: die Reihenfolge des
 * Tors (Identität, Anfrage, ich(), erst dann der Dienstschlüssel), dass
 * Adressen aus der Datenbank kommen und nicht aus der Anfrage, welcher
 * Schlüssel welche Anfrage stellt, in welcher Reihenfolge die Aufrufe kommen
 * und dass ein eben angelegtes Konto nach einem Fehler wieder verschwindet.
 * Die Regeln in den RPCs selbst prüft pgTAP.
 *
 *   pnpm test:functions
 */

import { assert, assertEquals, assertStringIncludes } from "jsr:@std/assert@1";
import { ANMELDEDIENST_TEXT as T } from "../../../packages/core/src/anmeldedienst.ts";
import {
  ANON,
  anfrage,
  authFehler,
  type Aufruf,
  benutzer,
  DIENST,
  ladeFunction,
  lies,
  NUTZER,
  OHNE_NAMENSPRUEFUNG,
  pgFehler,
  Router,
} from "./attrappe.ts";

const MODUL = new URL("../member-login/index.ts", import.meta.url);

// Personen (anfrageLesen verlangt UUIDs).
const EIGEN = "00000000-0000-4000-a000-000000000001";
const NINA = "00000000-0000-4000-a000-000000000002";
const OLE = "00000000-0000-4000-a000-000000000003";
const KIRA = "00000000-0000-4000-a000-000000000004";
const KIND = "00000000-0000-4000-a000-000000000005";
const UNBEKANNT = "00000000-0000-4000-a000-0000000000ff";
const GERAET = "00000000-0000-4000-d000-000000000001";

// Konten in auth.users (auth-js prüft, dass es UUIDs sind).
const AUFRUFER_LOGIN = "a0000000-0000-4000-8000-000000000001";
const KIRA_LOGIN = "a0000000-0000-4000-8000-000000000002";
const NEU_LOGIN = "a0000000-0000-4000-8000-000000000003";
const ALT_LOGIN = "a0000000-0000-4000-8000-000000000004";
const THEKE_LOGIN = "a0000000-0000-4000-8000-000000000005";

const ICH_VORSTAND = {
  zugang: true,
  grund: null,
  theke: false,
  person: { id: EIGEN, vorname: "Vera", nachname: "Vorstand" },
  rollen: ["vorstand"],
  volle_rechte: true,
  mitglied: true,
  onboarding_offen: false,
  personen: [],
};

const ICH_ELTERNTEIL = { ...ICH_VORSTAND, rollen: [], volle_rechte: false, person: { id: EIGEN, vorname: "Eva", nachname: "Eltern" } };

interface Person {
  id: string;
  email: string | null;
  auth_user_id: string | null;
  name: string;
  gesperrt: boolean;
  geloescht: boolean;
}

function person(id: string, felder: Partial<Person> = {}): Person {
  return { id, email: null, auth_user_id: null, name: "Jemand", gesperrt: false, geloescht: false, ...felder };
}

const PERSONEN: Record<string, Person> = {
  [NINA]: person(NINA, { email: "nina@tcm.test", name: "Nina Neu" }),
  [OLE]: person(OLE, { email: "ole@example.org", name: "Ole Test" }),
  [KIRA]: person(KIRA, { email: "kira@tcm.test", auth_user_id: KIRA_LOGIN, name: "Kira Kasse" }),
  [KIND]: person(KIND, { email: "kind@tcm.test", name: "Kim Kind" }),
};

function standZeile(p: Person, felder: Record<string, unknown> = {}) {
  return {
    hat_zugang: p.auth_user_id !== null,
    email: p.email,
    eingeladen_am: null,
    gesperrt_am: p.gesperrt ? "2026-12-01T00:00:00Z" : null,
    letzte_anmeldung: null,
    volle_rechte: false,
    // Wie anmeldung_stand nach der Sammel-Migration (S12a): gelöscht, gesperrt, ohne Adresse.
    grund: p.geloescht
      ? "Gelöschte Konten bekommen keinen Zugang."
      : p.gesperrt
      ? "Diese Person ist gesperrt."
      : null,
    ...felder,
  };
}

const p_person = (a: Aufruf) => (a.koerper as { p_person_id: string }).p_person_id;

/** Ein Router für einen Aufrufer mit vollen Rechten und die Personen oben. */
function vorgaben(personen: Record<string, Person> = PERSONEN): Router {
  return new Router()
    .route("GET", "/auth/v1/user", () => ({ json: benutzer(AUFRUFER_LOGIN) }))
    .rpc("ich", () => ({ json: ICH_VORSTAND }))
    .rpc("ist_testadresse", (a) => ({
      json: String((a.koerper as { p_email: string }).p_email).endsWith("@example.org"),
    }))
    .rpc("person_fuer_anmeldung", (a) => ({ json: personen[p_person(a)] ? [personen[p_person(a)]] : [] }))
    .rpc("anmeldung_stand", (a) => ({ json: personen[p_person(a)] ? [standZeile(personen[p_person(a)]!)] : [] }))
    .rpc("zugang_protokollieren", () => ({ json: null }))
    .rpc("zugang_versand_gescheitert", () => ({ json: null }))
    .rpc("anmeldung_verknuepfen", () => ({ json: null }))
    .rpc("mein_profil", (a) => ({
      json: { id: a.kopf.get("x-tcm-person") ?? EIGEN, minderjaehrig: a.kopf.get("x-tcm-person") === KIND },
    }))
    .rpc("person_aendern_verwaltung", () => ({ json: null }))
    .rpc("kiosk_geraet_anlegen", () => ({ json: GERAET }))
    .route("POST", "/auth/v1/invite", (a) => ({
      json: benutzer(NEU_LOGIN, { email: (a.koerper as { email: string }).email }),
    }))
    .route("POST", "/auth/v1/admin/users", (a) => ({
      json: benutzer(NEU_LOGIN, { email: (a.koerper as { email: string }).email }),
    }))
    .route("POST", "/auth/v1/recover", () => ({ json: {} }))
    .route("GET", "/auth/v1/admin/users", () => ({ json: { users: [], aud: "authenticated" } }))
    // Seit supabase-js 2.119 holt auth.admin.deleteUser das Konto vor dem
    // DELETE per GET (supabase-js#2751).
    .route("GET", /^\/auth\/v1\/admin\/users\/[0-9a-f-]{36}$/, (a) => ({ json: benutzer(a.pfad.split("/").pop()!) }))
    .route("PUT", /^\/auth\/v1\/admin\/users\/[0-9a-f-]{36}$/, (a) => ({ json: benutzer(a.pfad.split("/").pop()!) }))
    .route("DELETE", /^\/auth\/v1\/admin\/users\/[0-9a-f-]{36}$/, () => ({ json: {} }))
    .route("GET", "/rest/v1/personen", () => ({ json: [{ onboarding_abgeschlossen_am: null }] }))
    .route("GET", "/rest/v1/kiosk_geraete", () => ({ json: [{ anmeldung_id: THEKE_LOGIN }] }))
    .route("POST", "/v3/smtp/email", () => ({ status: 201, json: { messageId: "<b-1@brevo>" } }));
}

async function rufe(
  router: Router,
  koerper: unknown,
  optionen?: Parameters<typeof anfrage>[1],
  umgebung?: Record<string, string>,
) {
  const handler = await ladeFunction(MODUL, router, umgebung);
  const warn = console.warn;
  const fehler = console.error;
  console.warn = () => {};
  console.error = () => {};
  try {
    return await lies(await handler(anfrage(koerper, optionen)));
  } finally {
    console.warn = warn;
    console.error = fehler;
  }
}

/** Kein einziger Aufruf mit dem Dienstschlüssel. */
function ohneDienst(router: Router) {
  assertEquals(router.aufrufe.filter((a) => a.schluessel === DIENST), []);
}

/** Die Pfade der Aufrufe, ohne die Prüfung des Tokens und ohne ist_testadresse. */
function reihenfolge(router: Router): string[] {
  return router.aufrufe
    .map((a) => `${a.methode} ${a.pfad.replace(/^\/rest\/v1\/rpc\//, "rpc:")}`)
    .filter((p) => p !== "GET /auth/v1/user" && p !== "POST rpc:ist_testadresse");
}

/** Der Dienstschlüssel kommt erst nach ich() zum Einsatz. */
function dienstErstNachIch(router: Router) {
  const ich = router.aufrufe.findIndex((a) => a.pfad === "/rest/v1/rpc/ich");
  const dienst = router.aufrufe.findIndex((a) => a.schluessel === DIENST);
  assert(ich >= 0, "ich() wurde nicht gerufen");
  assert(dienst === -1 || dienst > ich, "Dienstschlüssel vor ich()");
  assertEquals(router.aufrufe[ich]!.authorization, NUTZER);
  assertEquals(router.aufrufe[ich]!.schluessel, ANON);
}

const ALLE: unknown[] = [
  { aktion: "einladen", personIds: [NINA] },
  { aktion: "einladung_erneut", personId: KIRA },
  { aktion: "passwort_zuruecksetzen", personId: KIRA },
  { aktion: "email_aendern", personId: KIRA, email: "neu@tcm.test" },
  { aktion: "stand", personIds: [KIRA] },
  { aktion: "theke_anlegen", email: "theke2@tcm.test", passwort: "ein-langes-passwort", name: "Bar" },
  { aktion: "theke_passwort", geraetId: GERAET, passwort: "ein-langes-passwort" },
  { aktion: "kind_einladen", personId: KIND },
];

// ---------------------------------------------------------------------------
// Tor
// ---------------------------------------------------------------------------

Deno.test("Tor: nur POST", async () => {
  const router = vorgaben();
  const r = await rufe(router, null, { methode: "GET" });
  assertEquals(r.status, 405);
  assertEquals(r.koerper.meldung, T.nurPost);
  assertEquals(router.aufrufe, []);
});

Deno.test("Tor: ohne Token 401, für jede Aktion, ohne einen Aufruf", async () => {
  for (const koerper of ALLE) {
    const router = vorgaben();
    const r = await rufe(router, koerper, { token: null });
    assertEquals(r.status, 401, JSON.stringify(koerper));
    assertEquals(r.koerper.meldung, T.nichtAngemeldet);
    assertEquals(router.aufrufe, []);
  }
});

Deno.test("Tor: ungültiges Token 401, Auth entscheidet mit dem Anon-Schlüssel", async () => {
  const router = vorgaben().route("GET", "/auth/v1/user", () => authFehler("invalid JWT", 401, "bad_jwt"));
  const r = await rufe(router, ALLE[0]);
  assertEquals(r.status, 401);
  const [frage] = router.an("/auth/v1/user");
  assertEquals(frage!.authorization, NUTZER);
  assertEquals(frage!.schluessel, ANON);
  assertEquals(router.an("/rest/v1/rpc/ich"), []);
  ohneDienst(router);
});

Deno.test("Tor: unvollständige oder unbekannte Anfrage 400, noch vor ich()", async () => {
  const faelle: [unknown, string][] = [
    ["kein json", T.unvollstaendig],
    [{}, T.unvollstaendig],
    [{ aktion: "einladen" }, T.unvollstaendig],
    [{ aktion: "einladen", personIds: ["m-1"] }, T.unvollstaendig],
    [{ aktion: "einladen", personIds: Array.from({ length: 21 }, (_, i) => `00000000-0000-4000-a000-${String(i).padStart(12, "0")}`) }, T.unvollstaendig],
    [{ aktion: "loeschen", personId: KIRA }, T.unbekannteAktion],
    [{ aktion: "login_deaktivieren", personId: KIRA }, T.unbekannteAktion],
  ];
  for (const [koerper, meldung] of faelle) {
    const router = vorgaben();
    const r = await rufe(router, koerper);
    assertEquals(r.status, 400, JSON.stringify(koerper));
    assertEquals(r.koerper.meldung, meldung);
    assertEquals(router.an("/rest/v1/rpc/ich"), []);
    ohneDienst(router);
  }
});

Deno.test("Tor: ohne volle Rechte 403 für jede Aktion außer kind_einladen, der Dienstschlüssel bleibt unbenutzt", async () => {
  const ohne = [
    { json: ICH_ELTERNTEIL },
    { json: { ...ICH_VORSTAND, zugang: false, grund: "gesperrt" } },
    { json: { ...ICH_VORSTAND, volle_rechte: "true" } },
    { json: null },
    pgFehler("Bitte melde dich an.", "42501", 403),
  ];
  for (const koerper of ALLE.slice(0, -1)) {
    for (const ich of ohne) {
      const router = vorgaben().rpc("ich", () => ich);
      const r = await rufe(router, koerper);
      assertEquals(r.status, 403, JSON.stringify([koerper, ich]));
      assertEquals(r.koerper.meldung, T.keineVollenRechte);
      assertEquals(router.an("/rest/v1/rpc/ich")[0]!.authorization, NUTZER);
      ohneDienst(router);
    }
  }
});

Deno.test("Tor: kein Aufruf mit dem Dienstschlüssel vor ich(), bei jeder Aktion", async () => {
  for (const koerper of ALLE) {
    const router = vorgaben();
    if ((koerper as { aktion: string }).aktion === "kind_einladen") router.rpc("ich", () => ({ json: ICH_ELTERNTEIL }));
    await rufe(router, koerper);
    dienstErstNachIch(router);
  }
});

// ---------------------------------------------------------------------------
// einladen
// ---------------------------------------------------------------------------

Deno.test("einladen: echte Adresse bekommt eine Einladung, in der erwarteten Reihenfolge", async () => {
  const router = vorgaben();
  const r = await rufe(router, { aktion: "einladen", personIds: [NINA] });
  assertEquals(r.status, 200);
  assertEquals(r.koerper.ok, true);
  assertEquals(r.koerper.meldung, "Einladung an nina@tcm.test verschickt.");
  assertEquals(r.koerper.ergebnisse, [{ personId: NINA, ok: true, meldung: "Einladung an nina@tcm.test verschickt." }]);
  assertEquals(r.koerper.teilweise, undefined);

  assertEquals(reihenfolge(router), [
    "POST rpc:ich",
    "POST rpc:person_fuer_anmeldung",
    "POST rpc:anmeldung_stand",
    "POST rpc:zugang_protokollieren",
    "GET /auth/v1/admin/users",
    "POST /auth/v1/invite",
    "POST rpc:anmeldung_verknuepfen",
  ]);

  const [protokoll] = router.an("/rest/v1/rpc/zugang_protokollieren");
  assertEquals(protokoll!.authorization, NUTZER);
  assertEquals(protokoll!.koerper, { p_person_id: NINA, p_ereignis: "einladung" });

  const [einladung] = router.an("/auth/v1/invite");
  assertEquals(einladung!.schluessel, DIENST);
  assertEquals((einladung!.koerper as { email: string }).email, "nina@tcm.test");
  assertEquals(einladung!.suche.get("redirect_to"), "https://tcm.test/passwort-setzen");

  const [verknuepfen] = router.an("/rest/v1/rpc/anmeldung_verknuepfen");
  assertEquals(verknuepfen!.schluessel, DIENST);
  assertEquals(verknuepfen!.koerper, { p_person_id: NINA, p_auth_user_id: NEU_LOGIN });

  for (const name of ["person_fuer_anmeldung", "anmeldung_stand"]) {
    assertEquals(router.an(`/rest/v1/rpc/${name}`)[0]!.schluessel, DIENST);
  }
});

Deno.test("einladen: Testadresse bekommt ein stilles Konto ohne Mail", async () => {
  const router = vorgaben();
  const r = await rufe(router, { aktion: "einladen", personIds: [OLE] });
  assertEquals(r.koerper.ok, true);
  assertEquals(
    r.koerper.meldung,
    "Zugang für ole@example.org eingerichtet. Das ist eine Testadresse, deshalb ging keine Einladung raus.",
  );
  assertEquals(router.an("/auth/v1/invite"), []);
  const [konto] = router.an("/auth/v1/admin/users", "POST");
  assertEquals(konto!.koerper, { email: "ole@example.org", email_confirm: true });
});

Deno.test("einladen: die Adresse kommt aus der Datenbank, nie aus der Anfrage", async () => {
  const router = vorgaben();
  await rufe(router, { aktion: "einladen", personIds: [NINA], email: "angreifer@tcm.test" });
  assertEquals((router.an("/auth/v1/invite")[0]!.koerper as { email: string }).email, "nina@tcm.test");
});

/** Die Einladung scheitert, weil es die Adresse schon gibt; listUsers findet sie. */
function vorhandenRouter(): Router {
  return vorgaben()
    .route("POST", "/auth/v1/invite", () => authFehler("already been registered", 422, "email_exists"))
    .route("GET", "/auth/v1/admin/users", () => ({
      json: { users: [benutzer(KIRA_LOGIN), benutzer(ALT_LOGIN, { email: "NINA@tcm.test" })], aud: "authenticated" },
    }));
}

Deno.test("einladen: ein vorhandenes Konto wird übernommen", async () => {
  const router = vorhandenRouter();
  const r = await rufe(router, { aktion: "einladen", personIds: [NINA] });
  assertEquals(r.koerper.ok, true);
  assertEquals(r.koerper.meldung, T.zugangUebernommen);
  assertEquals((router.an("/rest/v1/rpc/anmeldung_verknuepfen")[0]!.koerper as { p_auth_user_id: string }).p_auth_user_id, ALT_LOGIN);
});

Deno.test("einladen: scheitert anmeldung_verknuepfen, verschwindet ein neues Konto, ein übernommenes nicht", async () => {
  const satz = "Dieser Zugang gehört zu einem Thekengerät und lässt sich keiner Person zuordnen.";

  const neu = vorgaben().rpc("anmeldung_verknuepfen", () => pgFehler(satz, "23514"));
  const r1 = await rufe(neu, { aktion: "einladen", personIds: [NINA] });
  assertEquals(r1.koerper.ok, false);
  assertEquals(r1.koerper.ergebnisse, [{ personId: NINA, ok: false, meldung: satz }]);
  assertEquals(neu.an(`/auth/v1/admin/users/${NEU_LOGIN}`, "DELETE").length, 1);
  assertEquals(neu.an(`/auth/v1/admin/users/${NEU_LOGIN}`, "DELETE")[0]!.schluessel, DIENST);

  const alt = vorhandenRouter().rpc("anmeldung_verknuepfen", () => pgFehler(satz, "23514"));
  const r2 = await rufe(alt, { aktion: "einladen", personIds: [NINA] });
  assertEquals(r2.koerper.meldung, satz);
  assertEquals(alt.an(/\/auth\/v1\/admin\/users\/.+/, "DELETE"), []);
});

Deno.test("einladen: ein vorhandenes, unbestätigtes Konto gilt nicht als neu und wird beim Scheitern nicht gelöscht", async () => {
  // inviteUserByEmail meldet für ein unbestätigtes Konto Erfolg; es gab es aber schon.
  const router = vorgaben()
    .route("POST", "/auth/v1/invite", () => ({ json: benutzer(ALT_LOGIN, { email: "nina@tcm.test" }) }))
    .route("GET", "/auth/v1/admin/users", () => ({
      json: { users: [benutzer(ALT_LOGIN, { email: "nina@tcm.test" })], aud: "authenticated" },
    }))
    .rpc("anmeldung_verknuepfen", () => pgFehler("Dieser Zugang gehört bereits zu einer anderen Person.", "23514"));
  const r = await rufe(router, { aktion: "einladen", personIds: [NINA] });
  assertEquals(r.koerper.meldung, "Dieser Zugang gehört bereits zu einer anderen Person.");
  assertEquals(router.an(/^\/auth\/v1\/admin\/users\/.+/, "DELETE"), []);
});

Deno.test("einladen: lässt sich das neue Konto nicht löschen, sagt die Meldung das", async () => {
  const router = vorgaben()
    .rpc("anmeldung_verknuepfen", () => pgFehler("Diese Person hat bereits einen Zugang.", "23514"))
    .route("DELETE", /^\/auth\/v1\/admin\/users\//, () => authFehler("kaputt", 500));
  const r = await rufe(router, { aktion: "einladen", personIds: [NINA] });
  assertStringIncludes(String(r.koerper.meldung), "Diese Person hat bereits einen Zugang.");
  assertStringIncludes(String(r.koerper.meldung), "Das eben angelegte Konto ließ sich nicht wieder löschen");
});

Deno.test("einladen: ohne Protokolleintrag geht keine Einladung raus", async () => {
  const router = vorgaben().rpc("zugang_protokollieren", () =>
    pgFehler("Das dürfen nur Vorstand und App Admin.", "42501", 403)
  );
  const r = await rufe(router, { aktion: "einladen", personIds: [NINA] });
  assertEquals(r.koerper.ok, false);
  assertEquals(r.koerper.meldung, "Das dürfen nur Vorstand und App Admin.");
  assertEquals(router.an(/^\/auth\/v1\/(invite|admin)/), []);
  assertEquals(router.an("/rest/v1/rpc/anmeldung_verknuepfen"), []);
});

Deno.test("einladen: die Abbrüche vor dem Versand, je mit ihrem Satz", async () => {
  const personen: Record<string, Person> = {
    ...PERSONEN,
    [NINA]: person(NINA, { geloescht: true }),
    [OLE]: person(OLE, { email: "ole@tcm.test", gesperrt: true }),
  };
  const faelle: [string, string][] = [
    [UNBEKANNT, T.personFehlt],
    [NINA, "Gelöschte Konten bekommen keinen Zugang."],
    [KIRA, T.schonZugang],
    // Der Satz kommt aus anmeldung_stand.grund und ist wortgleich mit T.gesperrt.
    [OLE, T.gesperrt],
  ];
  for (const [id, satz] of faelle) {
    const router = vorgaben(personen);
    const r = await rufe(router, { aktion: "einladen", personIds: [id] });
    assertEquals(r.koerper.ergebnisse, [{ personId: id, ok: false, meldung: satz }], id);
    assertEquals(router.an("/rest/v1/rpc/zugang_protokollieren"), []);
    assertEquals(router.an(/^\/auth\/v1\/(invite|admin)/), []);
  }
});

Deno.test("einladen: gesperrt, auch wenn anmeldung_stand keinen Grund nennt (zweite Sicherung)", async () => {
  const router = vorgaben({ [OLE]: person(OLE, { email: "ole@tcm.test", gesperrt: true }) })
    .rpc("anmeldung_stand", () => ({ json: [standZeile(person(OLE, { gesperrt: true }), { grund: null })] }));
  const r = await rufe(router, { aktion: "einladen", personIds: [OLE] });
  assertEquals(r.koerper.meldung, T.gesperrt);
  assertEquals(router.an("/rest/v1/rpc/zugang_protokollieren"), []);
});

Deno.test("einladen: der Grund aus anmeldung_stand hält auf", async () => {
  const grund = "Ohne E-Mail-Adresse gibt es keinen Zugang.";
  const router = vorgaben({ [NINA]: person(NINA) })
    .rpc("anmeldung_stand", () => ({ json: [standZeile(person(NINA), { grund })] }));
  const r = await rufe(router, { aktion: "einladen", personIds: [NINA] });
  assertEquals(r.koerper.meldung, grund);
  assertEquals(router.an("/rest/v1/rpc/zugang_protokollieren"), []);
});

Deno.test("einladen: zwei Personen, eine scheitert: teilweise, die andere geht durch", async () => {
  const router = vorgaben();
  const r = await rufe(router, { aktion: "einladen", personIds: [KIRA, NINA] });
  assertEquals(r.status, 200);
  assertEquals(r.koerper.ok, false);
  assertEquals(r.koerper.teilweise, true);
  assertEquals(r.koerper.meldung, T.teilweiseEingeladen);
  assertEquals(r.koerper.ergebnisse, [
    { personId: KIRA, ok: false, meldung: T.schonZugang },
    { personId: NINA, ok: true, meldung: "Einladung an nina@tcm.test verschickt." },
  ]);
  assertEquals(router.an("/auth/v1/invite").length, 1);
});

Deno.test("einladen: alle gehen durch", async () => {
  const r = await rufe(vorgaben(), { aktion: "einladen", personIds: [NINA, OLE] });
  assertEquals(r.koerper.ok, true);
  assertEquals(r.koerper.meldung, T.alleEingeladen);
});

// ---------------------------------------------------------------------------
// kind_einladen
// ---------------------------------------------------------------------------

function kindRouter(): Router {
  return vorgaben().rpc("ich", () => ({ json: ICH_ELTERNTEIL }));
}

Deno.test("kind_einladen: der Vertreter lädt sein Kind ein, mit Protokoll vor dem Versand", async () => {
  const router = kindRouter();
  const r = await rufe(router, { aktion: "kind_einladen", personId: KIND });
  assertEquals(r.status, 200);
  assertEquals(r.koerper.meldung, "Einladung an kind@tcm.test verschickt.");

  const [profil] = router.an("/rest/v1/rpc/mein_profil");
  assertEquals(profil!.kopf.get("x-tcm-person"), KIND);
  assertEquals(profil!.authorization, NUTZER);
  assertEquals(profil!.schluessel, ANON);
  // ich() lief ohne den Kopf.
  assertEquals(router.an("/rest/v1/rpc/ich")[0]!.kopf.get("x-tcm-person"), null);

  assertEquals(reihenfolge(router), [
    "POST rpc:ich",
    "POST rpc:mein_profil",
    "POST rpc:person_fuer_anmeldung",
    "POST rpc:anmeldung_stand",
    "POST rpc:zugang_protokollieren",
    "GET /auth/v1/admin/users",
    "POST /auth/v1/invite",
    "POST rpc:anmeldung_verknuepfen",
  ]);
  // Mit dem Token des Elternteils, ohne Kopf: Die Datenbank prüft die Vertretung selbst (S10).
  const [protokoll] = router.an("/rest/v1/rpc/zugang_protokollieren");
  assertEquals(protokoll!.authorization, NUTZER);
  assertEquals(protokoll!.kopf.get("x-tcm-person"), null);
  assertEquals(protokoll!.koerper, { p_person_id: KIND, p_ereignis: "einladung" });
});

Deno.test("kind_einladen: ohne Protokolleintrag geht keine Einladung raus", async () => {
  const router = kindRouter().rpc("zugang_protokollieren", () =>
    pgFehler("Das dürfen nur Vorstand und App Admin.", "42501", 403)
  );
  const r = await rufe(router, { aktion: "kind_einladen", personId: KIND });
  assertEquals(r.status, 400);
  assertEquals(r.koerper.meldung, "Das dürfen nur Vorstand und App Admin.");
  assertEquals(router.an(/^\/auth\/v1\/(invite|admin)/), []);
  assertEquals(router.an("/rest/v1/rpc/anmeldung_verknuepfen"), []);
});

Deno.test("kind_einladen: fremdes Kind 403", async () => {
  const router = kindRouter().rpc("mein_profil", () =>
    pgFehler("Für diese Person darfst du nicht handeln.", "42501", 403)
  );
  const r = await rufe(router, { aktion: "kind_einladen", personId: KIND });
  assertEquals(r.status, 403);
  assertEquals(r.koerper.meldung, T.nurVertretenesKind);
  ohneDienst(router);
});

Deno.test("kind_einladen: volljährige Person 403", async () => {
  const router = kindRouter().rpc("mein_profil", () => ({ json: { id: KIND, minderjaehrig: false } }));
  const r = await rufe(router, { aktion: "kind_einladen", personId: KIND });
  assertEquals(r.status, 403);
  ohneDienst(router);
});

Deno.test("kind_einladen: die eigene Person 403, ohne mein_profil", async () => {
  const router = kindRouter();
  const r = await rufe(router, { aktion: "kind_einladen", personId: EIGEN });
  assertEquals(r.status, 403);
  assertEquals(router.an("/rest/v1/rpc/mein_profil"), []);
  ohneDienst(router);
});

Deno.test("kind_einladen: Profil einer anderen Person, ohne Zugang oder ohne Person 403", async () => {
  const faelle: [Router, string][] = [
    [kindRouter().rpc("mein_profil", () => ({ json: { id: NINA, minderjaehrig: true } })), "anderes Profil"],
    [kindRouter().rpc("ich", () => ({ json: { ...ICH_ELTERNTEIL, zugang: false } })), "ohne Zugang"],
    [kindRouter().rpc("ich", () => ({ json: { ...ICH_ELTERNTEIL, person: null } })), "ohne Person"],
  ];
  for (const [router, fall] of faelle) {
    const r = await rufe(router, { aktion: "kind_einladen", personId: KIND });
    assertEquals(r.status, 403, fall);
    ohneDienst(router);
  }
});

Deno.test("kind_einladen: ein Abbruch kommt mit 400 und seinem Satz", async () => {
  const router = vorgaben({ [KIND]: person(KIND, { email: "kind@tcm.test", auth_user_id: KIRA_LOGIN }) })
    .rpc("ich", () => ({ json: ICH_ELTERNTEIL }));
  const r = await rufe(router, { aktion: "kind_einladen", personId: KIND });
  assertEquals(r.status, 400);
  assertEquals(r.koerper.meldung, T.schonZugang);
});

// ---------------------------------------------------------------------------
// einladung_erneut, passwort_zuruecksetzen
// ---------------------------------------------------------------------------

Deno.test("passwort_zuruecksetzen: erst das Protokoll, dann der Link an die Adresse aus der Datenbank", async () => {
  const router = vorgaben();
  const r = await rufe(router, { aktion: "passwort_zuruecksetzen", personId: KIRA });
  assertEquals(r.status, 200);
  assertEquals(r.koerper.meldung, "Der Link zum Zurücksetzen ging an kira@tcm.test.");
  assertEquals(reihenfolge(router), [
    "POST rpc:ich",
    "POST rpc:person_fuer_anmeldung",
    "POST rpc:zugang_protokollieren",
    "POST /auth/v1/recover",
  ]);
  assertEquals(router.an("/rest/v1/rpc/zugang_protokollieren")[0]!.koerper, {
    p_person_id: KIRA, p_ereignis: "passwort_zuruecksetzen",
  });
  const [mail] = router.an("/auth/v1/recover");
  assertEquals((mail!.koerper as { email: string }).email, "kira@tcm.test");
  assertEquals(mail!.suche.get("redirect_to"), "https://tcm.test/passwort-setzen");
});

Deno.test("passwort_zuruecksetzen und einladung_erneut: die Abbrüche", async () => {
  const personen: Record<string, Person> = {
    [NINA]: person(NINA, { email: "nina@tcm.test" }),
    [OLE]: person(OLE, { email: "ole@example.org", auth_user_id: ALT_LOGIN }),
    [KIRA]: person(KIRA, { email: "kira@tcm.test", auth_user_id: KIRA_LOGIN, gesperrt: true }),
    [KIND]: person(KIND, { geloescht: true }),
  };
  const faelle: [string, number, string][] = [
    [UNBEKANNT, 404, T.personFehlt],
    [NINA, 400, T.keinZugang],
    [OLE, 400, T.testadresse],
    [KIRA, 400, T.gesperrt],
    [KIND, 400, T.geloescht],
  ];
  for (const aktion of ["passwort_zuruecksetzen", "einladung_erneut"]) {
    for (const [id, status, satz] of faelle) {
      const router = vorgaben(personen);
      const r = await rufe(router, { aktion, personId: id });
      assertEquals([r.status, r.koerper.meldung], [status, satz], `${aktion} ${id}`);
      assertEquals(router.an("/rest/v1/rpc/zugang_protokollieren"), []);
      assertEquals(router.an(/^\/auth\/v1\/(recover|invite)/), []);
    }
  }
});

Deno.test("passwort_zuruecksetzen: ohne Protokolleintrag kein Link", async () => {
  const router = vorgaben().rpc("zugang_protokollieren", () => pgFehler("kaputt", "XX000", 500));
  const r = await rufe(router, { aktion: "passwort_zuruecksetzen", personId: KIRA });
  assertEquals(r.status, 400);
  assertEquals(r.koerper.code, "XX000");
  assertEquals(router.an("/auth/v1/recover"), []);
});

Deno.test("einladung_erneut: unbestätigt eine neue Einladung, bestätigt ein Recovery-Link", async () => {
  for (const bestaetigt of [false, true]) {
    const router = vorgaben().route("GET", `/auth/v1/admin/users/${KIRA_LOGIN}`, () => ({
      json: benutzer(KIRA_LOGIN, { email_confirmed_at: bestaetigt ? "2026-12-01T00:00:00Z" : null }),
    }));
    const r = await rufe(router, { aktion: "einladung_erneut", personId: KIRA });
    assertEquals(r.status, 200);
    assertEquals(r.koerper.meldung, "Ein neuer Einladungslink ging an kira@tcm.test. Der bisherige Link gilt nicht mehr.");
    assertEquals(reihenfolge(router), [
      "POST rpc:ich",
      "POST rpc:person_fuer_anmeldung",
      "GET /rest/v1/personen",
      `GET /auth/v1/admin/users/${KIRA_LOGIN}`,
      "POST rpc:zugang_protokollieren",
      bestaetigt ? "POST /auth/v1/recover" : "POST /auth/v1/invite",
    ]);
    const [lesen] = router.an("/rest/v1/personen");
    assertEquals(lesen!.authorization, NUTZER);
    assertEquals(lesen!.suche.get("id"), `eq.${KIRA}`);
    assertEquals(router.an("/rest/v1/rpc/zugang_protokollieren")[0]!.koerper, {
      p_person_id: KIRA, p_ereignis: "einladung_erneut",
    });
  }
});

Deno.test("einladung_erneut: nach dem Onboarding nicht mehr", async () => {
  const router = vorgaben().route("GET", "/rest/v1/personen", () => ({
    json: [{ onboarding_abgeschlossen_am: "2026-12-01T00:00:00Z" }],
  }));
  const r = await rufe(router, { aktion: "einladung_erneut", personId: KIRA });
  assertEquals(r.status, 400);
  assertEquals(r.koerper.meldung, T.kontoEingerichtet);
  assertEquals(router.an("/rest/v1/rpc/zugang_protokollieren"), []);
  assertEquals(router.an(/^\/auth\/v1\/(recover|invite)/), []);
});

// ---------------------------------------------------------------------------
// Gescheiterter Versand (Teil 21, S6)
// ---------------------------------------------------------------------------

const VORHER = "2026-11-20T08:00:00Z";

Deno.test("Versand gescheitert: einladen setzt eingeladen_am zurück und vermerkt den Grund, mit dem Token des Aufrufers", async () => {
  const router = vorgaben()
    .rpc("anmeldung_stand", (a) => ({ json: [standZeile(PERSONEN[p_person(a)]!, { eingeladen_am: VORHER })] }))
    .route("POST", "/auth/v1/invite", () => authFehler("Mailserver antwortet nicht", 500));
  const r = await rufe(router, { aktion: "einladen", personIds: [NINA] });
  assertEquals(r.koerper.ok, false);
  assertStringIncludes(String(r.koerper.meldung), "Mailserver antwortet nicht");
  const folge = reihenfolge(router);
  assertEquals(folge.at(-1), "POST rpc:zugang_versand_gescheitert");
  assert(folge.indexOf("POST rpc:zugang_protokollieren") < folge.indexOf("POST /auth/v1/invite"), "erst das Protokoll");
  const aufrufe = router.an("/rest/v1/rpc/zugang_versand_gescheitert");
  assertEquals(aufrufe.length, 1);
  assertEquals(aufrufe[0]!.authorization, NUTZER);
  assertEquals(aufrufe[0]!.koerper, {
    p_person_id: NINA, p_ereignis: "einladung", p_eingeladen_am: VORHER,
    p_grund: "Die Einladung konnte nicht verschickt werden: Mailserver antwortet nicht",
  });
  assertEquals(router.an("/rest/v1/rpc/anmeldung_verknuepfen"), []);
});

Deno.test("Versand gescheitert: erste Einladung ohne früheren Versand gibt null zurück", async () => {
  const router = vorgaben().route("POST", "/auth/v1/invite", () => authFehler("kaputt", 500));
  await rufe(router, { aktion: "einladen", personIds: [NINA] });
  const [aufruf] = router.an("/rest/v1/rpc/zugang_versand_gescheitert");
  assertEquals((aufruf!.koerper as { p_eingeladen_am: unknown }).p_eingeladen_am, null);
});

Deno.test("Versand gescheitert: kind_einladen auch, mit dem Token des Elternteils", async () => {
  const router = vorgaben()
    .rpc("ich", () => ({ json: ICH_ELTERNTEIL }))
    .route("POST", "/auth/v1/invite", () => authFehler("kaputt", 500));
  const r = await rufe(router, { aktion: "kind_einladen", personId: KIND });
  assertEquals(r.koerper.ok, false);
  const [aufruf] = router.an("/rest/v1/rpc/zugang_versand_gescheitert");
  assertEquals(aufruf!.authorization, NUTZER);
  assertEquals((aufruf!.koerper as { p_person_id: string; p_ereignis: string }).p_ereignis, "einladung");
  assertEquals((aufruf!.koerper as { p_person_id: string }).p_person_id, KIND);
});

Deno.test("Versand gescheitert: einladung_erneut gibt den vorherigen Zeitpunkt zurück", async () => {
  const router = vorgaben()
    .route("GET", "/rest/v1/personen", () => ({ json: [{ onboarding_abgeschlossen_am: null, eingeladen_am: VORHER }] }))
    .route("POST", "/auth/v1/invite", () => authFehler("Rate limit", 429));
  const r = await rufe(router, { aktion: "einladung_erneut", personId: KIRA });
  assertEquals([r.status, r.koerper.meldung], [400, "Rate limit"]);
  assertEquals(reihenfolge(router).slice(-2), ["POST /auth/v1/invite", "POST rpc:zugang_versand_gescheitert"]);
  assertEquals(router.an("/rest/v1/rpc/zugang_versand_gescheitert")[0]!.koerper, {
    p_person_id: KIRA, p_ereignis: "einladung_erneut", p_eingeladen_am: VORHER, p_grund: "Rate limit",
  });
});

Deno.test("Versand gescheitert: passwort_zuruecksetzen vermerkt es ebenso", async () => {
  const router = vorgaben().route("POST", "/auth/v1/recover", () => authFehler("Rate limit", 429));
  const r = await rufe(router, { aktion: "passwort_zuruecksetzen", personId: KIRA });
  assertEquals([r.status, r.koerper.meldung], [400, "Rate limit"]);
  assertEquals(router.an("/rest/v1/rpc/zugang_versand_gescheitert")[0]!.koerper, {
    p_person_id: KIRA, p_ereignis: "passwort_zuruecksetzen", p_eingeladen_am: null, p_grund: "Rate limit",
  });
});

Deno.test("Versand gescheitert: scheitert auch der Vermerk, bleibt die Meldung des Versands", async () => {
  const router = vorgaben()
    .route("POST", "/auth/v1/recover", () => authFehler("Rate limit", 429))
    .rpc("zugang_versand_gescheitert", () => pgFehler("kaputt", "XX000", 500));
  const r = await rufe(router, { aktion: "passwort_zuruecksetzen", personId: KIRA });
  assertEquals([r.status, r.koerper.meldung], [400, "Rate limit"]);
});

Deno.test("Versand gescheitert: nach Erfolg kein Vermerk", async () => {
  for (const koerper of [
    { aktion: "einladen", personIds: [NINA] },
    { aktion: "einladung_erneut", personId: KIRA },
    { aktion: "passwort_zuruecksetzen", personId: KIRA },
  ]) {
    const router = vorgaben();
    const r = await rufe(router, koerper);
    assertEquals(r.koerper.ok, true);
    assertEquals(router.an("/rest/v1/rpc/zugang_versand_gescheitert"), []);
  }
});

// ---------------------------------------------------------------------------
// email_aendern
// ---------------------------------------------------------------------------

Deno.test("email_aendern: erst die Datenbank mit dem Token, dann auth, dann der Hinweis", async () => {
  const router = vorgaben();
  const r = await rufe(router, { aktion: "email_aendern", personId: KIRA, email: " Neu@TCM.test " }, undefined, {
    BREVO_API_KEY: "xkeysib-test",
  });
  assertEquals(r.status, 200);
  assertEquals(r.koerper.meldung, T.emailGespeichertMitZugang);
  assertEquals(reihenfolge(router), [
    "POST rpc:ich",
    "POST rpc:person_fuer_anmeldung",
    "POST rpc:person_aendern_verwaltung",
    `PUT /auth/v1/admin/users/${KIRA_LOGIN}`,
    "POST /v3/smtp/email",
  ]);
  const [db] = router.an("/rest/v1/rpc/person_aendern_verwaltung");
  assertEquals(db!.authorization, NUTZER);
  assertEquals(db!.koerper, { p_person_id: KIRA, p_aenderung: { email: "neu@tcm.test" } });
  assertEquals(router.an(`/auth/v1/admin/users/${KIRA_LOGIN}`, "PUT")[0]!.koerper, {
    email: "neu@tcm.test", email_confirm: true,
  });
  const [hinweis] = router.an("/v3/smtp/email");
  assertEquals((hinweis!.koerper as { to: unknown }).to, [{ email: "kira@tcm.test" }]);
});

Deno.test("email_aendern: unverändert, nichts passiert", async () => {
  const router = vorgaben();
  const r = await rufe(router, { aktion: "email_aendern", personId: KIRA, email: "KIRA@tcm.test" });
  assertEquals(r.koerper.meldung, T.emailUnveraendert);
  assertEquals(router.an("/rest/v1/rpc/person_aendern_verwaltung"), []);
});

Deno.test("email_aendern: lehnt die Datenbank ab, wird auth nicht angefasst", async () => {
  const router = vorgaben().rpc("person_aendern_verwaltung", () =>
    pgFehler("Diese E-Mail-Adresse ist schon vergeben.", "23505", 409)
  );
  const r = await rufe(router, { aktion: "email_aendern", personId: KIRA, email: "neu@tcm.test" });
  assertEquals(r.status, 400);
  assertEquals(r.koerper.code, "23505");
  assertEquals(r.koerper.meldung, "Diese E-Mail-Adresse ist schon vergeben.");
  assertEquals(router.an(/^\/auth\/v1\/admin\/users\//, "PUT"), []);
});

Deno.test("email_aendern: scheitert auth, zurück auf die alte Adresse", async () => {
  const router = vorgaben().route("PUT", `/auth/v1/admin/users/${KIRA_LOGIN}`, () => authFehler("email_exists"));
  const r = await rufe(router, { aktion: "email_aendern", personId: KIRA, email: "neu@tcm.test" });
  assertEquals(r.status, 400);
  assertEquals(r.koerper.meldung, "Die Adresse ließ sich in der Anmeldung nicht ändern, deshalb bleibt die alte: email_exists");
  assertEquals(r.koerper.teilweise, undefined);
  const aenderungen = router.an("/rest/v1/rpc/person_aendern_verwaltung").map((a) => a.koerper);
  assertEquals(aenderungen, [
    { p_person_id: KIRA, p_aenderung: { email: "neu@tcm.test" } },
    { p_person_id: KIRA, p_aenderung: { email: "kira@tcm.test" } },
  ]);
});

Deno.test("email_aendern: scheitert beides, teilweise mit dem bisherigen Satz", async () => {
  let n = 0;
  const router = vorgaben()
    .route("PUT", `/auth/v1/admin/users/${KIRA_LOGIN}`, () => authFehler("email_exists"))
    .rpc("person_aendern_verwaltung", () => (++n === 1 ? { json: null } : pgFehler("zurück kaputt")));
  const r = await rufe(router, { aktion: "email_aendern", personId: KIRA, email: "neu@tcm.test" });
  assertEquals(r.status, 400);
  assertEquals(r.koerper.teilweise, true);
  assertEquals(
    r.koerper.meldung,
    "Die neue Adresse steht jetzt bei der Person, die Anmeldung läuft aber weiter über die alte. " +
      "Bitte die Adresse noch einmal speichern. (email_exists; zurück kaputt)",
  );
});

Deno.test("email_aendern: Person ohne Zugang bekommt nur die Änderung in der Datenbank", async () => {
  const router = vorgaben();
  const r = await rufe(router, { aktion: "email_aendern", personId: NINA, email: "nina2@tcm.test" });
  assertEquals(r.status, 200);
  assertStringIncludes(String(r.koerper.meldung), T.emailGespeichert);
  assertEquals(router.an(/^\/auth\/v1\/admin\/users\//, "PUT"), []);
});

Deno.test("email_aendern: ohne Brevo Trockenlauf, die Meldung sagt es", async () => {
  const router = vorgaben();
  const r = await rufe(router, { aktion: "email_aendern", personId: KIRA, email: "neu@tcm.test" });
  assertEquals(r.status, 200);
  assertEquals(r.koerper.teilweise, true);
  assertEquals(r.koerper.hinweis, T.hinweisNichtEingerichtet);
  assertEquals(router.an("/v3/smtp/email"), []);
});

Deno.test("email_aendern: scheitert der Hinweis, bleibt die Änderung und die Meldung sagt es", async () => {
  const router = vorgaben().route("POST", "/v3/smtp/email", () => ({ status: 500, json: { code: "kaputt" } }));
  const r = await rufe(router, { aktion: "email_aendern", personId: KIRA, email: "neu@tcm.test" }, undefined, {
    BREVO_API_KEY: "xkeysib-test",
  });
  assertEquals(r.status, 200);
  assertEquals(r.koerper.ok, true);
  assertEquals(r.koerper.teilweise, true);
  assertStringIncludes(String(r.koerper.hinweis), "kira@tcm.test");
});

// ---------------------------------------------------------------------------
// stand
// ---------------------------------------------------------------------------

Deno.test("stand: aus anmeldung_stand, ohne email und volle_rechte, ohne Admin-API", async () => {
  const router = vorgaben().rpc("anmeldung_stand", (a) => ({
    json: p_person(a) === KIRA
      ? [{
        hat_zugang: true, email: "kira@tcm.test", eingeladen_am: "2026-12-01T10:00:00Z",
        gesperrt_am: "2026-12-05T10:00:00Z", letzte_anmeldung: "2026-12-02T10:00:00Z", volle_rechte: true, grund: null,
      }]
      : [],
  }));
  const r = await rufe(router, { aktion: "stand", personIds: [KIRA, UNBEKANNT] });
  assertEquals(r.status, 200);
  assertEquals(r.koerper.stand, {
    [KIRA]: {
      hat_zugang: true, eingeladen_am: "2026-12-01T10:00:00Z", letzte_anmeldung: "2026-12-02T10:00:00Z",
      gesperrt: true, grund: null,
    },
  });
  assertEquals(router.an(/^\/auth\/v1\/admin/), []);
  assert(router.an("/rest/v1/rpc/anmeldung_stand").every((a) => a.schluessel === DIENST));
});

// ---------------------------------------------------------------------------
// Theke
// ---------------------------------------------------------------------------

const PASSWORT = "ein-langes-passwort";
const THEKE = { aktion: "theke_anlegen", email: "theke2@tcm.test", passwort: PASSWORT, name: "Bar", ort: "Halle" };

Deno.test("theke_anlegen: Konto mit Passwort, dann das Gerät mit dem Token; das Passwort steht in keiner Antwort", async () => {
  const router = vorgaben();
  const r = await rufe(router, THEKE);
  assertEquals(r.status, 200);
  assertEquals(r.koerper.id, GERAET);
  assertEquals(r.koerper.meldung, "Das Thekengerät „Bar“ ist angelegt.");
  assert(!JSON.stringify(r.koerper).includes(PASSWORT));

  assertEquals(reihenfolge(router), ["POST rpc:ich", "POST /auth/v1/admin/users", "POST rpc:kiosk_geraet_anlegen"]);
  const [konto] = router.an("/auth/v1/admin/users", "POST");
  assertEquals(konto!.schluessel, DIENST);
  assertEquals(konto!.koerper, { email: "theke2@tcm.test", password: PASSWORT, email_confirm: true });
  const [geraet] = router.an("/rest/v1/rpc/kiosk_geraet_anlegen");
  assertEquals(geraet!.authorization, NUTZER);
  assertEquals(geraet!.koerper, { p_anmeldung: NEU_LOGIN, p_name: "Bar", p_ort: "Halle" });
});

Deno.test("theke_anlegen: zu kurzes Passwort, kein Konto", async () => {
  const router = vorgaben();
  const r = await rufe(router, { ...THEKE, passwort: "kurz" });
  assertEquals(r.status, 400);
  assertEquals(r.koerper.meldung, "Das Passwort der Theke braucht mindestens 12 Zeichen.");
  assertEquals(router.an(/^\/auth\/v1\/admin/), []);
});

Deno.test("theke_anlegen: scheitert kiosk_geraet_anlegen, wird das Konto gelöscht", async () => {
  const router = vorgaben().rpc("kiosk_geraet_anlegen", () => pgFehler("Der Name ist Pflicht.", "22023"));
  const r = await rufe(router, THEKE);
  assertEquals(r.status, 400);
  assertEquals(r.koerper.code, "22023");
  assertEquals(r.koerper.meldung, "Der Name ist Pflicht.");
  assertEquals(router.an(`/auth/v1/admin/users/${NEU_LOGIN}`, "DELETE").length, 1);
  assert(!JSON.stringify(r.koerper).includes(PASSWORT));
});

Deno.test("theke_anlegen: ein vorhandenes Konto wird nicht übernommen", async () => {
  const router = vorgaben()
    .route("POST", "/auth/v1/admin/users", () => authFehler("already been registered", 422, "email_exists"))
    .route("GET", "/auth/v1/admin/users", () => ({
      json: { users: [benutzer(ALT_LOGIN, { email: "theke2@tcm.test" })], aud: "authenticated" },
    }));
  const r = await rufe(router, THEKE);
  assertEquals(r.status, 400);
  assertEquals(r.koerper.meldung, T.thekeKontoVorhanden);
  assertEquals(router.an("/rest/v1/rpc/kiosk_geraet_anlegen"), []);
  assertEquals(router.an(/^\/auth\/v1\/admin\/users\/.+/, "DELETE"), []);
});

Deno.test("theke_passwort: das Konto des Geräts mit dem Token lesen, dann das Passwort setzen", async () => {
  const router = vorgaben();
  const r = await rufe(router, { aktion: "theke_passwort", geraetId: GERAET, passwort: PASSWORT });
  assertEquals(r.status, 200);
  assertEquals(r.koerper.meldung, T.thekePasswortGesetzt);
  assert(!JSON.stringify(r.koerper).includes(PASSWORT));
  const [lesen] = router.an("/rest/v1/kiosk_geraete");
  assertEquals(lesen!.authorization, NUTZER);
  assertEquals(lesen!.suche.get("id"), `eq.${GERAET}`);
  assertEquals(router.an(`/auth/v1/admin/users/${THEKE_LOGIN}`, "PUT")[0]!.koerper, { password: PASSWORT });
});

Deno.test("theke_passwort: unbekanntes Gerät, zu kurzes Passwort", async () => {
  const fremd = vorgaben().route("GET", "/rest/v1/kiosk_geraete", () => ({ json: [] }));
  const r1 = await rufe(fremd, { aktion: "theke_passwort", geraetId: GERAET, passwort: PASSWORT });
  assertEquals([r1.status, r1.koerper.meldung], [404, T.thekeGeraetFehlt]);
  assertEquals(fremd.an(/^\/auth\/v1\/admin\/users\//, "PUT"), []);

  const kurz = vorgaben();
  const r2 = await rufe(kurz, { aktion: "theke_passwort", geraetId: GERAET, passwort: "kurz" });
  assertEquals(r2.status, 400);
  assertEquals(kurz.an("/rest/v1/kiosk_geraete"), []);
});

// ---------------------------------------------------------------------------
// Attrappe
// ---------------------------------------------------------------------------

Deno.test("die Prüfung der RPC-Namen gilt für alle Functions", () => {
  assertEquals(OHNE_NAMENSPRUEFUNG.size, 0);
});

Deno.test("der Kopf heißt wie HANDELN_KOPF in packages/core/src/ich.ts", () => {
  const ich = Deno.readTextFileSync(new URL("../../../packages/core/src/ich.ts", import.meta.url));
  const fn = Deno.readTextFileSync(MODUL);
  const name = /HANDELN_KOPF = "([^"]+)"/;
  assertEquals(name.exec(fn)?.[1], name.exec(ich)?.[1]);
  assert(name.exec(ich));
});
