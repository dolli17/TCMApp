/**
 * notification-mails gegen nachgebildetes Auth, PostgREST und Brevo (T6).
 *
 * Geprüft wird das Tor (Zeitgeber oder Administrator), der Trockenlauf ohne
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
  ladeFunction,
  lies,
  NUTZER,
  pgFehler,
  Router,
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

/** Ein Empfänger mit einer Benachrichtigung je Nummer. */
function empfaenger(n: number) {
  return {
    member_id: `m-${n}`,
    email: `mitglied${n}@tcm.test`,
    first_name: `Vorname${n}`,
    notification_ids: [`n-${n}`],
    items: [{ kind: "booking", title: `Hinweis ${n}`, body: "Text", created_at: "2026-10-20T10:00:00Z" }],
  };
}

function vorgaben(abzuholen: unknown[] = [empfaenger(1)]): Router {
  return new Router()
    .route("GET", "/auth/v1/user", () => ({ json: benutzer("a0000000-0000-4000-8000-000000000001") }))
    .rpc("am_i_admin", () => ({ json: true }))
    .rpc("claim_notification_mails", () => ({ json: abzuholen }))
    .rpc("release_notification_mails", () => ({ json: null }))
    .route("POST", SENDEN, () => ({ status: 201, json: { messageIds: [] } }));
}

async function rufe(
  router: Router,
  { token = NUTZER, methode = "POST", brevo = "" }: { token?: string | null; methode?: string; brevo?: string } = {},
) {
  const handler = await ladeFunction(MODUL, router, brevo ? { BREVO_API_KEY: brevo } : {});
  // Der Trockenlauf meldet sich per console.warn; im Test nur Rauschen.
  const warn = console.warn;
  console.warn = () => {};
  try {
    return await lies(await handler(anfrage({}, { token, methode })));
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

Deno.test("Mitglied ohne Adminrechte: 403, nichts wird abgeholt", async () => {
  const router = vorgaben().rpc("am_i_admin", () => ({ json: false }));
  const r = await rufe(router);
  assertEquals(r.status, 403);
  assertEquals(router.an("/rest/v1/rpc/claim_notification_mails"), []);
  assertEquals(router.an("/rest/v1/rpc/am_i_admin")[0].authorization, NUTZER);
});

Deno.test("ungültiges Token: 401", async () => {
  const router = vorgaben().route("GET", "/auth/v1/user", () => authFehler("invalid JWT", 401, "bad_jwt"));
  assertEquals((await rufe(router)).status, 401);
  assertEquals(router.an("/rest/v1/rpc/claim_notification_mails"), []);
});

Deno.test("Administrator stößt an: abgeholt wird mit dem Service-Schlüssel", async () => {
  const router = vorgaben();
  const r = await rufe(router);
  assertEquals(r.status, 200);
  const [abholen] = router.an("/rest/v1/rpc/claim_notification_mails");
  assertEquals(abholen.koerper, { p_limit: 200 });
  assertEquals(abholen.schluessel, DIENST);
  assertEquals(router.an("/auth/v1/user")[0].schluessel, ANON);
});

Deno.test("Zeitgeber mit dem Dienstschlüssel: kein getUser, kein am_i_admin", async () => {
  const router = vorgaben();
  const r = await rufe(router, { token: `Bearer ${DIENST}` });
  assertEquals(r.status, 200);
  assertEquals(router.an("/auth/v1/user"), []);
  assertEquals(router.an("/rest/v1/rpc/am_i_admin"), []);
});

Deno.test("neuer sb_secret-Schlüssel: Auth bestätigt ihn über die Admin-Schnittstelle", async () => {
  const geheim = "sb_secret_neu";
  const router = vorgaben().route("GET", "/auth/v1/admin/users", (a) =>
    a.schluessel === geheim ? { json: { users: [] } } : authFehler("nein", 401)
  );
  assertEquals((await rufe(router, { token: `Bearer ${geheim}` })).status, 200);
  assertEquals(router.an("/auth/v1/user"), []);

  // Lehnt Auth ab, ist es ein gewöhnliches Token - und das kennt getUser nicht.
  const abgelehnt = vorgaben()
    .route("GET", "/auth/v1/admin/users", () => authFehler("nein", 401))
    .route("GET", "/auth/v1/user", () => authFehler("invalid JWT", 401, "bad_jwt"));
  assertEquals((await rufe(abgelehnt, { token: "Bearer sb_secret_falsch" })).status, 401);
  assertEquals(abgelehnt.an("/rest/v1/rpc/claim_notification_mails"), []);
});

// ---------------------------------------------------------------------------
// Abholen und Trockenlauf
// ---------------------------------------------------------------------------

Deno.test("Abholen scheitert: 500", async () => {
  const router = vorgaben().rpc("claim_notification_mails", () => pgFehler("kaputt"));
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
  const router = vorgaben([empfaenger(1), { ...empfaenger(2), notification_ids: ["n-2", "n-3"] }]);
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
  assertEquals(router.an("/rest/v1/rpc/release_notification_mails"), []);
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
  assertEquals(router.an("/rest/v1/rpc/release_notification_mails"), []);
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

  const [freigabe] = router.an("/rest/v1/rpc/release_notification_mails");
  const ids = (freigabe.koerper as { p_ids: string[] }).p_ids;
  assertEquals(ids, Array.from({ length: 50 }, (_, i) => `n-${i + 100}`));
  assert(!ids.includes("n-0"));
  assertEquals(freigabe.schluessel, DIENST);
});
