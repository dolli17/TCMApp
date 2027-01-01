/**
 * notification-mails gegen nachgebildetes Auth, PostgREST und Brevo (T6).
 *
 * Geprüft wird das Tor (Zeitgeber oder volle Rechte laut ich()), der Trockenlauf ohne
 * Brevo-Schlüssel und der Versand in Stapeln: was ein gescheiterter Stapel
 * nicht zugestellt hat, wird wieder freigegeben, was schon draußen ist, nicht
 * (B9). Die Vorlage und die Stapellogik selbst stehen in packages/core unter
 * Vitest.
 *
 *   deno test --allow-env --allow-read supabase/functions/_tests
 */

import { assert, assertEquals, assertMatch } from "jsr:@std/assert@1";
import {
  ANON,
  anfrage,
  authFehler,
  benutzer,
  DIENST,
  DIENST_ALT,
  ladeFunction,
  lies,
  NUR_ALTE_SCHLUESSEL,
  NUTZER,
  pgFehler,
  Router,
  rpcNamen,
  URL_,
} from "./attrappe.ts";

const MODUL = new URL("../notification-mails/index.ts", import.meta.url);
const BREVO = "xkeysib-test";
const SENDEN = "/v3/smtp/email";
const UUID = /^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/;

interface Koerper {
  to?: { email: string }[];
  messageVersions?: { to: { email: string }[] }[];
  headers?: { idempotencyKey: string };
}

/** Ein Eintrag, wie mails_abholen ihn in eintraege liefert. */
function eintrag(felder: Record<string, unknown> = {}) {
  return {
    art: "buchung_verdraengt",
    gruppe: "buchung",
    titel: "Hinweis",
    text: "Text",
    angelegt_am: "2026-10-20T10:00:00Z",
    pflichtmail: false,
    betrifft_name: null,
    betrifft_vorname: null,
    veranstaltung_id: null,
    belegung_id: null,
    ...felder,
  };
}

/** Ein Empfänger mit einer Benachrichtigung je Nummer, wie mails_abholen ihn liefert. */
function empfaenger(n: number, felder: Record<string, unknown> = {}) {
  return {
    empfaenger_id: `p-${n}`,
    email: `mitglied${n}@tcm.test`,
    vorname: `Vorname${n}`,
    ids: [`n-${n}`],
    eintraege: [eintrag({ titel: `Hinweis ${n}` })],
    ...felder,
  };
}

/** Antwort von ich() für eine Person mit vollen Rechten (gekürzt). */
const VOLLE_RECHTE = { zugang: true, grund: null, volle_rechte: true, rollen: ["vorstand"] };

function vorgaben(abzuholen: unknown[] = [empfaenger(1)]): Router {
  return new Router()
    .route("GET", "/auth/v1/user", () => ({ json: benutzer("a0000000-0000-4000-8000-000000000001") }))
    .rpc("ich", () => ({ json: VOLLE_RECHTE }))
    .rpc("mails_abholen", () => ({ json: abzuholen }))
    .rpc("mails_freigeben", () => ({ json: 0 }))
    .route("POST", SENDEN, () => ({ status: 201, json: { messageIds: [] } }));
}

async function rufe(
  router: Router,
  { token = NUTZER, apikey = null, methode = "POST", brevo = "", umgebung = {} }: {
    token?: string | null;
    apikey?: string | null;
    methode?: string;
    brevo?: string;
    umgebung?: Record<string, string>;
  } = {},
) {
  const handler = await ladeFunction(MODUL, router, { ...umgebung, ...(brevo ? { BREVO_API_KEY: brevo } : {}) });
  // Der Trockenlauf meldet sich per console.warn; im Test nur Rauschen.
  const warn = console.warn;
  console.warn = () => {};
  try {
    return await lies(await handler(anfrage({}, { token, apikey, methode })));
  } finally {
    console.warn = warn;
  }
}

// ---------------------------------------------------------------------------
// Tor
// ---------------------------------------------------------------------------

Deno.test("nur POST, nur mit Token", async () => {
  const router = vorgaben();
  assertEquals((await rufe(router, { methode: "GET" })).status, 405);
  assertEquals((await rufe(router, { token: null })).status, 401);
  assertEquals(router.aufrufe, []);
});

Deno.test("Mitglied ohne volle Rechte: 403, nichts wird abgeholt", async () => {
  const router = vorgaben().rpc("ich", () => ({ json: { ...VOLLE_RECHTE, volle_rechte: false, rollen: [] } }));
  const r = await rufe(router);
  assertEquals(r.status, 403);
  assertEquals(r.koerper.meldung, "Den Versand anzustoßen ist dem Vorstand und den App Admins vorbehalten.");
  assertEquals(router.an("/rest/v1/rpc/mails_abholen"), []);
  // ich() wird mit dem Token des Aufrufers gelesen, nicht mit dem Dienstschlüssel.
  const [ich] = router.an("/rest/v1/rpc/ich");
  assertEquals(ich.authorization, NUTZER);
  assertEquals(ich.schluessel, ANON);
});

Deno.test("ich() ohne Zugang, mit Fehler oder unklarer Antwort: 403", async () => {
  for (const antwort of [
    () => ({ json: { zugang: false, grund: "gesperrt", volle_rechte: true } }),
    () => pgFehler("Bitte melde dich an.", "42501", 403),
    () => ({ json: { zugang: "true", volle_rechte: "true" } }),
    () => ({ json: null }),
  ]) {
    const router = vorgaben().rpc("ich", antwort);
    assertEquals((await rufe(router)).status, 403);
    assertEquals(router.an("/rest/v1/rpc/mails_abholen"), []);
  }
});

Deno.test("ungültiges Token: 401", async () => {
  const router = vorgaben().route("GET", "/auth/v1/user", () => authFehler("invalid JWT", 401, "bad_jwt"));
  assertEquals((await rufe(router)).status, 401);
  assertEquals(router.an("/rest/v1/rpc/mails_abholen"), []);
});

Deno.test("Person mit vollen Rechten stößt an: abgeholt wird mit dem Service-Schlüssel", async () => {
  const router = vorgaben();
  const r = await rufe(router);
  assertEquals(r.status, 200);
  const [abholen] = router.an("/rest/v1/rpc/mails_abholen");
  assertEquals(abholen.koerper, { p_limit: 200 });
  assertEquals(abholen.schluessel, DIENST);
  assertEquals(router.an("/auth/v1/user")[0].schluessel, ANON);
});

Deno.test("Zeitgeber mit dem Dienstschlüssel im apikey-Kopf: kein getUser, kein ich()", async () => {
  const router = vorgaben();
  const r = await rufe(router, { token: null, apikey: DIENST });
  assertEquals(r.status, 200);
  assertEquals(router.an("/auth/v1/user"), []);
  assertEquals(router.an("/auth/v1/admin/users"), []);
  assertEquals(router.an("/rest/v1/rpc/ich"), []);
  assertEquals(router.an("/rest/v1/rpc/mails_abholen")[0].schluessel, DIENST);
});

Deno.test("öffentlicher Schlüssel im apikey-Kopf: es zählt das Token des Aufrufers", async () => {
  const router = vorgaben();
  assertEquals((await rufe(router, { apikey: ANON })).status, 200);
  assertEquals(router.an("/rest/v1/rpc/ich")[0].authorization, NUTZER);

  // Allein weist er niemanden aus; er steckt in jeder App.
  const ohneToken = vorgaben();
  assertEquals((await rufe(ohneToken, { token: null, apikey: ANON })).status, 401);
  assertEquals(ohneToken.aufrufe, []);
});

Deno.test("Übergang: im Vault steht noch der alte Schlüssel, die Function hat den neuen", async () => {
  const alt = `kopf.${btoa(JSON.stringify({ role: "service_role" }))}.signatur`;
  const router = vorgaben().route("GET", "/auth/v1/admin/users", (a) =>
    a.schluessel === alt ? { json: { users: [] } } : authFehler("nein", 401)
  );
  assertEquals((await rufe(router, { token: `Bearer ${alt}` })).status, 200);
  assertEquals(router.an("/auth/v1/user"), []);
  assertEquals(router.an("/rest/v1/rpc/mails_abholen")[0].schluessel, DIENST);
});

Deno.test("Stack ohne neue Schlüssel: die alten gelten weiter", async () => {
  const router = vorgaben();
  const r = await rufe(router, { token: `Bearer ${DIENST_ALT}`, umgebung: NUR_ALTE_SCHLUESSEL });
  assertEquals(r.status, 200);
  assertEquals(router.an("/rest/v1/rpc/mails_abholen")[0].schluessel, DIENST_ALT);
});

Deno.test("anderer sb_secret-Schlüssel: Auth bestätigt ihn über die Admin-Schnittstelle", async () => {
  const geheim = "sb_secret_zeitgeber";
  const router = vorgaben().route("GET", "/auth/v1/admin/users", (a) =>
    a.schluessel === geheim ? { json: { users: [] } } : authFehler("nein", 401)
  );
  assertEquals((await rufe(router, { token: null, apikey: geheim })).status, 200);
  assertEquals(router.an("/auth/v1/user"), []);

  // Lehnt Auth ab, ist es ein gewöhnliches Token - und das kennt getUser nicht.
  const abgelehnt = vorgaben()
    .route("GET", "/auth/v1/admin/users", () => authFehler("nein", 401))
    .route("GET", "/auth/v1/user", () => authFehler("invalid JWT", 401, "bad_jwt"));
  assertEquals((await rufe(abgelehnt, { token: null, apikey: "sb_secret_falsch" })).status, 401);
  assertEquals(abgelehnt.an("/rest/v1/rpc/mails_abholen"), []);
});

// ---------------------------------------------------------------------------
// Abholen und Trockenlauf
// ---------------------------------------------------------------------------

Deno.test("Abholen scheitert: 500", async () => {
  const router = vorgaben().rpc("mails_abholen", () => pgFehler("kaputt"));
  const r = await rufe(router);
  assertEquals(r.status, 500);
  assertEquals(r.koerper.ok, false);
});

Deno.test("nichts offen: nichts zu versenden", async () => {
  const router = vorgaben([]);
  const r = await rufe(router, { brevo: BREVO });
  assertEquals(r.koerper, { ok: true, meldung: "Nichts zu versenden.", empfaenger: 0 });
  assertEquals(router.an(SENDEN), []);
});

Deno.test("Trockenlauf ohne BREVO_API_KEY: zeigt die Mails, schickt und gibt nichts frei", async () => {
  const router = vorgaben([empfaenger(1), empfaenger(2, { ids: ["n-2", "n-3"] })]);
  const r = await rufe(router);
  assertEquals(r.status, 200);
  assertEquals(r.koerper.trockenlauf, true);
  assertEquals(r.koerper.empfaenger, 2);
  assertEquals(r.koerper.benachrichtigungen, 3);
  const mails = r.koerper.mails as { to: string; subject: string; html: string; text: string }[];
  assertEquals(mails.map((m) => m.to), ["mitglied1@tcm.test", "mitglied2@tcm.test"]);
  assertEquals(mails[0].subject, "Hinweis 1");
  assertMatch(mails[0].text, /Vorname1/);
  assertMatch(mails[0].html, /https:\/\/tcm\.test/);
  assertEquals(router.an(SENDEN), []);
  assertEquals(router.an("/rest/v1/rpc/mails_freigeben"), []);
});

Deno.test("die Mail nimmt Gruppe, betrifft_vorname und pflichtmail aus eintraege", async () => {
  const router = vorgaben([
    empfaenger(1, {
      vorname: "Eva",
      eintraege: [eintrag({
        art: "buchung_storniert",
        titel: "Deine Buchung wurde storniert",
        betrifft_name: "Kai Kramer",
        betrifft_vorname: "Kai",
      })],
    }),
    empfaenger(2, {
      eintraege: [eintrag({
        art: "lastschrift_angekuendigt",
        gruppe: "geld",
        titel: "Lastschrift am 15.01.2027",
        pflichtmail: true,
      })],
    }),
  ]);
  const r = await rufe(router);
  const [fremd, lastschrift] = r.koerper.mails as { subject: string; html: string; text: string }[];
  assertEquals(fremd.subject, "Kai: Deine Buchung wurde storniert");
  assertMatch(fremd.text, /Hallo Eva,/);
  assertMatch(fremd.text, /Meine Buchungen: https:\/\/tcm\.test\/plan\/meine/);
  assertMatch(fremd.text, /E-Mail-Benachrichtigungen/);
  assertEquals(lastschrift.subject, "Lastschrift am 15.01.2027");
  assertMatch(lastschrift.text, /Konto: https:\/\/tcm\.test\/konto/);
  assertMatch(lastschrift.text, /Diese E-Mail bekommst du immer/);
  assert(!/Einwilligungen/.test(lastschrift.text));
});

Deno.test("die Function filtert nicht: was mails_abholen liefert, geht hinaus", async () => {
  // Eine Art, die nach dem Katalog nie per Mail käme. Ob sie zustellbar ist,
  // entscheidet die Datenbank; die Function verschickt, was sie bekommt.
  const router = vorgaben([
    empfaenger(1, { eintraege: [eintrag({ art: "mitspieler_dazu" }), eintrag({ art: "unbekannt", gruppe: "" })] }),
  ]);
  const r = await rufe(router, { brevo: BREVO });
  assertEquals(r.status, 200);
  assertEquals(router.an(SENDEN).length, 1);
});

Deno.test("eine unlesbare Zeile bricht den Lauf nicht ab", async () => {
  const router = vorgaben([empfaenger(1, { eintraege: null, ids: null })]);
  const r = await rufe(router);
  assertEquals(r.status, 200);
  assertEquals(r.koerper.benachrichtigungen, 0);
});

// ---------------------------------------------------------------------------
// Versand
// ---------------------------------------------------------------------------

Deno.test("Versand in Stapeln zu 100 an Brevo, je Stapel ein eigener Idempotenzschlüssel", async () => {
  const alle = Array.from({ length: 150 }, (_, i) => empfaenger(i));
  const router = vorgaben(alle);
  const r = await rufe(router, { brevo: BREVO });
  assertEquals(r.status, 200);
  assertEquals(r.koerper.meldung, "150 Mails verschickt.");

  const stapel = router.an(SENDEN);
  assertEquals(stapel.map((s) => s.host), ["api.brevo.com", "api.brevo.com"]);
  const koerper = stapel.map((s) => s.koerper as Koerper);
  assertEquals(koerper.map((k) => k.messageVersions?.length), [100, 50]);
  assertEquals(koerper[0].messageVersions?.[0].to, [{ email: "mitglied0@tcm.test" }]);
  assertEquals(koerper[1].messageVersions?.[0].to, [{ email: "mitglied100@tcm.test" }]);
  for (const s of stapel) assertEquals(s.kopf.get("api-key"), BREVO);
  const schluessel = koerper.map((k) => k.headers?.idempotencyKey ?? "");
  assertMatch(schluessel[0], UUID);
  assertMatch(schluessel[1], UUID);
  assert(schluessel[0] !== schluessel[1]);
  assertEquals(router.an("/rest/v1/rpc/mails_freigeben"), []);
});

Deno.test("eine einzige Mail geht ohne messageVersions raus", async () => {
  const router = vorgaben([empfaenger(1)]);
  const r = await rufe(router, { brevo: BREVO });
  assertEquals(r.status, 200);
  const [aufruf] = router.an(SENDEN);
  const k = aufruf.koerper as Koerper;
  assertEquals(k.to, [{ email: "mitglied1@tcm.test" }]);
  assertEquals(k.messageVersions, undefined);
});

Deno.test("scheitert ein Stapel, wird nur freigegeben, was nicht draußen ist (B9)", async () => {
  const alle = Array.from({ length: 150 }, (_, i) => empfaenger(i));
  let n = 0;
  const router = vorgaben(alle).route("POST", SENDEN, () =>
    ++n === 1 ? { status: 201, json: { messageIds: [] } } : { status: 500, json: { message: "Brevo ist weg" } }
  );
  const r = await rufe(router, { brevo: BREVO });
  assertEquals(r.status, 502);
  assertMatch(String(r.koerper.meldung), /50 Nachrichten stehen wieder an/);
  assertMatch(String(r.koerper.meldung), /Brevo antwortete mit 500/);

  const [freigabe] = router.an("/rest/v1/rpc/mails_freigeben");
  const ids = (freigabe.koerper as { p_ids: string[] }).p_ids;
  assertEquals(ids, Array.from({ length: 50 }, (_, i) => `n-${i + 100}`));
  assert(!ids.includes("n-0"));
  assertEquals(freigabe.schluessel, DIENST);
});

// ---------------------------------------------------------------------------
// Attrappe
// ---------------------------------------------------------------------------

Deno.test("Attrappe: ein alter RPC-Name fällt beim Laden auf", async () => {
  const router = vorgaben().rpc("claim_notification_mails", () => ({ json: [] }));
  let fehler: unknown = null;
  try {
    await ladeFunction(MODUL, router);
  } catch (e) {
    fehler = e;
  }
  assertMatch(String(fehler), /claim_notification_mails gibt es nicht in database\.types\.ts/);
});

Deno.test("Attrappe: die RPCs dieser Function stehen in database.types.ts", () => {
  const namen = rpcNamen();
  for (const n of ["ich", "mails_abholen", "mails_freigeben", "pushes_abholen", "pushes_freigeben", "push_geraet_stilllegen"]) {
    assert(namen.has(n), n);
  }
  for (const alt of ["am_i_admin", "claim_notification_mails", "release_notification_mails", "disable_push_token"]) {
    assert(!namen.has(alt), alt);
  }
  // Nur das Schema public, nicht graphql_public.
  assert(!namen.has("graphql"));
});

Deno.test("Attrappe: ruft die Function einen unbekannten Namen, scheitert der Aufruf", async () => {
  const router = vorgaben();
  const handler = await ladeFunction(MODUL, router);
  // Wie eine Function, die nach dem Laden einen alten Namen ruft.
  let fehler: unknown = null;
  try {
    await router.fetch(`${URL_}/rest/v1/rpc/release_notification_mails`, { method: "POST", body: "{}" });
  } catch (e) {
    fehler = e;
  }
  assertMatch(String(fehler), /release_notification_mails gibt es nicht/);
  assertEquals(router.unbekannt, ["release_notification_mails"]);
  let danach: unknown = null;
  try {
    await handler(anfrage({}, { token: null, apikey: DIENST }));
  } catch (e) {
    danach = e;
  }
  assertMatch(String(danach), /rief RPCs, die es nicht gibt: release_notification_mails/);
});
