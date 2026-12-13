/**
 * mitgliedsantrag gegen nachgebildetes PostgREST, Brevo und Mailpit (S22,
 * Umbau Teil 14, Abschnitt 4).
 *
 * Geprüft wird, dass das Token nur in der Mail landet und nie in der Antwort,
 * dass ohne Zeile keine Mail rausgeht und die Antwort trotzdem gleich lautet,
 * und dass ein gescheiterter Versand die Sperrfrist zurücknimmt. Die Vorlage
 * steht in packages/core unter Vitest.
 */

import { assert, assertEquals, assertStringIncludes } from "jsr:@std/assert@1";
import { anfrage, DIENST, ladeFunction, lies, pgFehler, Router } from "./attrappe.ts";

const MODUL = new URL("../mitgliedsantrag/index.ts", import.meta.url);
const TOKEN = "a".repeat(64);
const DATEN = {
  personen: [
    { ist_antragsteller: true, wird_mitglied: false, vorname: "Anna", nachname: "Neu", email: "anna@example.org" },
    { ist_antragsteller: false, wird_mitglied: true, vorname: "Finn", nachname: "Neu" },
    { ist_antragsteller: false, wird_mitglied: true, vorname: "Mia", nachname: "Neu" },
  ],
};

function eingang() {
  return [{ antrag_id: "app-1", email: "anna@example.org", vorname: "Anna", token: TOKEN }];
}

function vorgaben(zeilen: unknown[] = eingang()): Router {
  return new Router()
    .rpc("antrag_beginnen", () => ({ json: zeilen }))
    .rpc("antrag_mail_freigeben", () => ({ json: null }))
    .route("POST", "/v3/smtp/email", () => ({ status: 201, json: { messageId: "<b-1@brevo>" } }))
    .route("POST", "/api/v1/send", () => ({ json: { ID: "mp-1" } }));
}

async function rufe(
  router: Router,
  {
    umgebung = { MAILPIT_URL: "http://mailpit.test" } as Record<string, string>,
    koerper = { daten: DATEN, userAgent: "Test" } as unknown,
    ip = "203.0.113.7, 10.0.0.1",
    methode = "POST",
  } = {},
) {
  const handler = await ladeFunction(MODUL, router, umgebung);
  const req = anfrage(koerper, { token: null, methode });
  if (ip) req.headers.set("x-forwarded-for", ip);
  const fehler = console.error;
  console.error = () => {};
  try {
    return await lies(await handler(req));
  } finally {
    console.error = fehler;
  }
}

Deno.test("nur POST mit Daten", async () => {
  assertEquals((await rufe(vorgaben(), { methode: "GET" })).status, 405);
  const router = vorgaben();
  assertEquals((await rufe(router, { koerper: { daten: null } })).status, 400);
  assertEquals(router.aufrufe, []);
});

Deno.test("legt mit dem Dienstschlüssel an und reicht die Herkunft durch", async () => {
  const router = vorgaben();
  const r = await rufe(router);
  assertEquals(r.status, 200);
  const [anlegen] = router.an("/rest/v1/rpc/antrag_beginnen");
  assertEquals(anlegen.schluessel, DIENST);
  // daten geht unverändert als p_daten an die Datenbank.
  assertEquals(anlegen.koerper, { p_daten: DATEN, p_ip: "203.0.113.7", p_user_agent: "Test" });
});

Deno.test("das Token steht in der Mail, nie in der Antwort", async () => {
  const router = vorgaben();
  const r = await rufe(router);
  assertEquals(r.koerper, { ok: true, meldung: "Eingegangen." });
  assert(!JSON.stringify(r.koerper).includes(TOKEN));

  const [mail] = router.an("/api/v1/send");
  const m = mail.koerper as { To: { Email: string }[]; HTML: string; Text: string; Subject: string };
  assertEquals(m.To, [{ Email: "anna@example.org" }]);
  assertStringIncludes(m.HTML, `https://tcm.test/antrag/bestaetigen?token=${TOKEN}`);
  assertStringIncludes(m.Text, `https://tcm.test/antrag/bestaetigen?token=${TOKEN}`);
  assertEquals(m.Subject, "Bitte bestätige deinen Mitgliedsantrag");
  // Vorname aus der Rückgabe, die weiteren Vornamen aus p_daten.
  assertStringIncludes(m.Text, "Hallo Anna,");
  assertStringIncludes(m.Text, "danke für deinen Antrag beim TC Muckensturm, auch für Finn und Mia.");
});

Deno.test("eine Person: kein Zusatz mit weiteren Vornamen", async () => {
  const router = vorgaben();
  await rufe(router, { koerper: { daten: { personen: [DATEN.personen[0]] }, userAgent: "Test" } });
  const [mail] = router.an("/api/v1/send");
  assertStringIncludes((mail.koerper as { Text: string }).Text, "danke für deinen Antrag beim TC Muckensturm. Bitte");
});

Deno.test("keine Zeile: keine Mail, dieselbe Antwort", async () => {
  const router = vorgaben([]);
  const r = await rufe(router);
  assertEquals(r.koerper, { ok: true, meldung: "Eingegangen." });
  assertEquals(router.an("/api/v1/send"), []);
  assertEquals(router.an("/rest/v1/rpc/antrag_mail_freigeben"), []);
});

Deno.test("mit Brevo-Schlüssel geht die Mail an Brevo, nicht an Mailpit", async () => {
  const router = vorgaben();
  const r = await rufe(router, {
    umgebung: {
      BREVO_API_KEY: "xkeysib-test",
      MAILPIT_URL: "http://mailpit.test",
      MAIL_FROM: "TC Muckensturm <dev-noreply@tcm.test>",
    },
  });
  assertEquals(r.status, 200);
  assertEquals(router.an("/api/v1/send"), []);
  const [mail] = router.an("/v3/smtp/email");
  assertEquals(mail.host, "api.brevo.com");
  assertEquals(mail.kopf.get("api-key"), "xkeysib-test");
  const k = mail.koerper as { sender: unknown; to: unknown; subject: string; textContent: string };
  assertEquals(k.sender, { name: "TC Muckensturm", email: "dev-noreply@tcm.test" });
  assertEquals(k.to, [{ email: "anna@example.org" }]);
  assertEquals(k.subject, "Bitte bestätige deinen Mitgliedsantrag");
  assertStringIncludes(k.textContent, `https://tcm.test/antrag/bestaetigen?token=${TOKEN}`);
});

Deno.test("Brevo lehnt ab: Sperrfrist zurück, Fehler an den Absender", async () => {
  const router = vorgaben().route("POST", "/v3/smtp/email", () => ({ status: 401, json: { code: "unauthorized" } }));
  const r = await rufe(router, { umgebung: { BREVO_API_KEY: "xkeysib-test" } });
  assertEquals(r.status, 502);
  const [frei] = router.an("/rest/v1/rpc/antrag_mail_freigeben");
  assertEquals(frei.koerper, { p_antrag_id: "app-1" });
});

Deno.test("Versand scheitert: Sperrfrist zurück, Fehler an den Absender", async () => {
  const router = vorgaben().route("POST", "/api/v1/send", () => ({ status: 500, json: { error: "kaputt" } }));
  const r = await rufe(router);
  assertEquals(r.status, 502);
  assertEquals(r.koerper.ok, false);
  const [frei] = router.an("/rest/v1/rpc/antrag_mail_freigeben");
  assertEquals(frei.schluessel, DIENST);
  assertEquals(frei.koerper, { p_antrag_id: "app-1" });
});

Deno.test("ohne Versandweg: 503, und es wird gar nicht erst angelegt", async () => {
  const router = vorgaben();
  const r = await rufe(router, { umgebung: {} });
  assertEquals(r.status, 503);
  assertEquals(router.an("/rest/v1/rpc/antrag_beginnen"), []);
});

Deno.test("Fehler der RPC gehen mit Code durch", async () => {
  const router = vorgaben().rpc("antrag_beginnen", () =>
    pgFehler("Es sind gerade zu viele Anträge eingegangen. Bitte später erneut versuchen.", "P0003")
  );
  const r = await rufe(router);
  assertEquals(r.status, 400);
  assertEquals(r.koerper.code, "P0003");
  assertEquals(router.an("/api/v1/send"), []);
});
