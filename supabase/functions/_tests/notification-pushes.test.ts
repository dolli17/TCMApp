/**
 * notification-pushes gegen nachgebildetes PostgREST, APNs und FCM (N7).
 *
 * Geprüft wird die Aufteilung nach Anbieter (`geraete`), dass nichts mehr an
 * Expo geht, fehlende Konfiguration, das Stilllegen toter Geräte und die
 * Freigabe nach vorübergehenden Fehlern. Die Schlüssel für APNs und das
 * Dienstkonto entstehen zur Laufzeit; die Signaturen werden mit dem
 * öffentlichen Gegenstück geprüft.
 *
 *   deno test --allow-env --allow-read supabase/functions/_tests
 */

import { assert, assertEquals, assertMatch, assertNotEquals } from "jsr:@std/assert@1";
import {
  ANON,
  type Aufruf,
  anfrage,
  authFehler,
  benutzer,
  DIENST,
  json,
  ladeFunction,
  lies,
  NUTZER,
  Router,
} from "./attrappe.ts";
import { Apns, apnsKonfiguration } from "../notification-pushes/apns.ts";
import { Fcm, fcmKonfiguration } from "../notification-pushes/fcm.ts";
import { freizugeben, geraeteLesen, nebenlaeufig } from "../notification-pushes/zustellung.ts";

const MODUL = new URL("../notification-pushes/index.ts", import.meta.url);
/** So ruft private.versand_anstossen mit einem neuen Schlüssel: nur der apikey-Kopf. */
const ZEITGEBER = { token: null, apikey: DIENST };
const APNS_PFAD = /^\/3\/device\//;
const FCM_PFAD = /^\/v1\/projects\/tcm-test\/messages:send$/;

// ---------------------------------------------------------------------------
// Testschlüssel
// ---------------------------------------------------------------------------

function pem(art: string, bytes: ArrayBuffer): string {
  const b64 = btoa(String.fromCharCode(...new Uint8Array(bytes)));
  return `-----BEGIN ${art}-----\n${b64.match(/.{1,64}/g)!.join("\n")}\n-----END ${art}-----\n`;
}

const apnsPaar = await crypto.subtle.generateKey({ name: "ECDSA", namedCurve: "P-256" }, true, [
  "sign",
  "verify",
]);
const APNS_P8 = pem("PRIVATE KEY", await crypto.subtle.exportKey("pkcs8", apnsPaar.privateKey));

const googlePaar = await crypto.subtle.generateKey(
  { name: "RSASSA-PKCS1-v1_5", modulusLength: 2048, publicExponent: new Uint8Array([1, 0, 1]), hash: "SHA-256" },
  true,
  ["sign", "verify"],
);
const DIENSTKONTO = JSON.stringify({
  type: "service_account",
  project_id: "tcm-test",
  client_email: "push@tcm-test.iam.gserviceaccount.com",
  private_key: pem("PRIVATE KEY", await crypto.subtle.exportKey("pkcs8", googlePaar.privateKey)),
  token_uri: "https://oauth2.googleapis.com/token",
});

const APNS_UMGEBUNG = {
  APNS_KEY_ID: "KEY1234567",
  APNS_TEAM_ID: "93Z2KKGMV7",
  APNS_PRIVATE_KEY: APNS_P8,
  APNS_BUNDLE_ID: "de.tcmuckensturm.app",
};
const ALLES = { PUSH_AKTIV: "true", ...APNS_UMGEBUNG, FCM_SERVICE_ACCOUNT: DIENSTKONTO };

function b64urlBytes(teil: string): Uint8Array<ArrayBuffer> {
  const b64 = teil.replace(/-/g, "+").replace(/_/g, "/");
  const bin = atob(b64.padEnd(Math.ceil(b64.length / 4) * 4, "="));
  return Uint8Array.from(bin, (c) => c.charCodeAt(0));
}

/** Kopf und Nutzlast eines JWT, nachdem die Signatur mit `pruefen` bestätigt ist. */
async function jwtPruefen(
  jwt: string,
  schluessel: CryptoKey,
  verfahren: AlgorithmIdentifier | EcdsaParams,
): Promise<{ kopf: Record<string, unknown>; nutzlast: Record<string, unknown> }> {
  const [k, n, s] = jwt.split(".");
  const gueltig = await crypto.subtle.verify(
    verfahren,
    schluessel,
    b64urlBytes(s!),
    new TextEncoder().encode(`${k}.${n}`),
  );
  assert(gueltig, "Signatur ungültig");
  const lesen = (t: string) => JSON.parse(new TextDecoder().decode(b64urlBytes(t)));
  return { kopf: lesen(k!), nutzlast: lesen(n!) };
}

// ---------------------------------------------------------------------------
// Attrappe
// ---------------------------------------------------------------------------

/** Ein Eintrag, wie pushes_abholen ihn in eintraege liefert. */
function eintrag(felder: Record<string, unknown> = {}) {
  return {
    art: "veranstaltung_geaendert",
    gruppe: "veranstaltung",
    titel: "Hinweis",
    text: "Text",
    angelegt_am: "2026-10-29T10:00:00Z",
    betrifft_name: null,
    betrifft_vorname: null,
    veranstaltung_id: "e-1",
    belegung_id: null,
    ...felder,
  };
}

/** Ein Empfänger, wie pushes_abholen ihn liefert. */
function empfaenger(n: number, geraete: { token: string; anbieter: string }[] | undefined, felder = {}) {
  return {
    empfaenger_id: `p-${n}`,
    ids: [`n-${n}`],
    eintraege: [eintrag({ titel: `Hinweis ${n}` })],
    ...(geraete ? { geraete } : {}),
    ...felder,
  };
}

/** Antwort von ich() für eine Person mit vollen Rechten (gekürzt). */
const VOLLE_RECHTE = { zugang: true, grund: null, volle_rechte: true, rollen: ["app_admin"] };

function vorgaben(abzuholen: unknown[]): Router {
  return new Router()
    .route("GET", "/auth/v1/user", () => ({ json: benutzer("a0000000-0000-4000-8000-000000000001") }))
    .rpc("ich", () => ({ json: VOLLE_RECHTE }))
    .rpc("pushes_abholen", () => ({ json: abzuholen }))
    .rpc("pushes_freigeben", () => ({ json: 0 }))
    .rpc("push_geraet_stilllegen", () => ({ json: null }))
    .route("POST", APNS_PFAD, () => new Response(null, { status: 200 }))
    .route("POST", "/token", () => ({ json: { access_token: "ya29.zugriff", expires_in: 3600 } }))
    .route("POST", FCM_PFAD, () => ({ json: { name: "projects/tcm-test/messages/1" } }));
}

async function rufe(
  router: Router,
  umgebung: Record<string, string> = ALLES,
  zugang: { token: string | null; apikey?: string } = ZEITGEBER,
) {
  const handler = await ladeFunction(MODUL, router, umgebung);
  const warn = console.warn;
  const log: string[] = [];
  console.warn = (...teile: unknown[]) => log.push(teile.join(" "));
  try {
    return { ...await lies(await handler(anfrage({}, zugang))), log };
  } finally {
    console.warn = warn;
  }
}

const stillgelegt = (r: Router) =>
  r.an("/rest/v1/rpc/push_geraet_stilllegen").map((a) => (a.koerper as { p_token: string }).p_token);

const apnsMarke = (a: Aufruf) => decodeURIComponent(a.pfad.replace(APNS_PFAD, ""));

// ---------------------------------------------------------------------------
// Tor
// ---------------------------------------------------------------------------

Deno.test("Person ohne volle Rechte: 403, nichts wird abgeholt", async () => {
  const router = vorgaben([empfaenger(1, [{ token: "aabbcc", anbieter: "apns" }])])
    .rpc("ich", () => ({ json: { ...VOLLE_RECHTE, volle_rechte: false, rollen: ["platzwart"] } }));
  const r = await rufe(router, ALLES, { token: NUTZER });
  assertEquals(r.status, 403);
  assertEquals(r.koerper.meldung, "Den Versand anzustoßen ist dem Vorstand und den App Admins vorbehalten.");
  assertEquals(router.an("/rest/v1/rpc/pushes_abholen"), []);
  const [ich] = router.an("/rest/v1/rpc/ich");
  assertEquals(ich.authorization, NUTZER);
  assertEquals(ich.schluessel, ANON);
});

Deno.test("ich() mit zugang false: 403, auch mit vollen Rechten", async () => {
  const router = vorgaben([]).rpc("ich", () => ({ json: { zugang: false, grund: "gesperrt", volle_rechte: true } }));
  assertEquals((await rufe(router, ALLES, { token: NUTZER })).status, 403);
  assertEquals(router.an("/rest/v1/rpc/pushes_abholen"), []);
});

Deno.test("Person mit vollen Rechten stößt an: abgeholt wird mit dem Dienstschlüssel", async () => {
  const router = vorgaben([empfaenger(1, [{ token: "aabbcc", anbieter: "apns" }])]);
  const r = await rufe(router, ALLES, { token: NUTZER });
  assertEquals(r.status, 200);
  assertEquals(r.koerper.gesendet, 1);
  const [abholen] = router.an("/rest/v1/rpc/pushes_abholen");
  assertEquals(abholen.koerper, { p_limit: 200 });
  assertEquals(abholen.schluessel, DIENST);
});

Deno.test("Zeitgeber: kein getUser, kein ich()", async () => {
  const router = vorgaben([]);
  assertEquals((await rufe(router)).status, 200);
  assertEquals(router.an("/auth/v1/user"), []);
  assertEquals(router.an("/rest/v1/rpc/ich"), []);
});

Deno.test("geratener sb_secret_… im apikey-Kopf: 401, nichts wird abgeholt", async () => {
  const router = vorgaben([])
    .route("GET", "/auth/v1/admin/users", () => authFehler("nein", 401))
    .route("GET", "/auth/v1/user", () => authFehler("invalid JWT", 401, "bad_jwt"));
  assertEquals((await rufe(router, ALLES, { token: null, apikey: "sb_secret_geraten" })).status, 401);
  assertEquals(router.an("/rest/v1/rpc/pushes_abholen"), []);
});

// ---------------------------------------------------------------------------
// Aufteilung nach Anbieter
// ---------------------------------------------------------------------------

Deno.test("Aufteilung: APNs und FCM direkt, je mit Ziel und Daten", async () => {
  const router = vorgaben([
    empfaenger(1, [
      { token: "aabbcc", anbieter: "apns" },
      { token: "fcm-1", anbieter: "fcm" },
      { token: "fcm-2", anbieter: "fcm" },
    ]),
  ]);
  const r = await rufe(router);
  assertEquals(r.status, 200);
  assertEquals(r.koerper, { ok: true, empfaenger: 1, gesendet: 3, stillgelegt: 0, uebersprungen: 0 });

  // APNs: Produktion, Bundle-ID als Topic, Alert, signiertes JWT.
  const [apns] = router.an(APNS_PFAD);
  assertEquals(apns.host, "api.push.apple.com");
  assertEquals(apnsMarke(apns), "aabbcc");
  assertEquals(apns.kopf.get("apns-topic"), "de.tcmuckensturm.app");
  assertEquals(apns.kopf.get("apns-push-type"), "alert");
  assertEquals(apns.koerper, {
    aps: { alert: { title: "Hinweis 1", body: "Text" }, sound: "default", badge: 1 },
    ziel: "/verein/veranstaltung/e-1",
    art: "veranstaltung_geaendert",
    gruppe: "veranstaltung",
    veranstaltung_id: "e-1",
  });
  const jwt = apns.kopf.get("authorization")!.replace(/^bearer /, "");
  const { kopf, nutzlast } = await jwtPruefen(jwt, apnsPaar.publicKey, { name: "ECDSA", hash: "SHA-256" });
  assertEquals(kopf.alg, "ES256");
  assertEquals(kopf.kid, "KEY1234567");
  assertEquals(nutzlast.iss, "93Z2KKGMV7");
  assert(typeof nutzlast.iat === "number");

  // FCM: ein Zugriffstoken für beide Geräte.
  const [tausch] = router.an("/token");
  assertEquals(router.an("/token").length, 1);
  assertEquals(tausch.host, "oauth2.googleapis.com");
  const form = new URLSearchParams(tausch.koerper as string);
  assertEquals(form.get("grant_type"), "urn:ietf:params:oauth:grant-type:jwt-bearer");
  const g = await jwtPruefen(form.get("assertion")!, googlePaar.publicKey, { name: "RSASSA-PKCS1-v1_5" });
  assertEquals(g.kopf.alg, "RS256");
  assertEquals(g.nutzlast.iss, "push@tcm-test.iam.gserviceaccount.com");
  assertEquals(g.nutzlast.aud, "https://oauth2.googleapis.com/token");
  assertEquals(g.nutzlast.scope, "https://www.googleapis.com/auth/firebase.messaging");

  const fcm = router.an(FCM_PFAD);
  assertEquals(fcm.map((a) => (a.koerper as { message: { token: string } }).message.token).sort(), [
    "fcm-1",
    "fcm-2",
  ]);
  assertEquals(fcm[0].host, "fcm.googleapis.com");
  assertEquals(fcm[0].authorization, "Bearer ya29.zugriff");
  const nachricht = (fcm[0].koerper as { message: Record<string, unknown> }).message;
  assertEquals(nachricht.notification, { title: "Hinweis 1", body: "Text" });
  assertEquals(nachricht.data, {
    ziel: "/verein/veranstaltung/e-1",
    art: "veranstaltung_geaendert",
    gruppe: "veranstaltung",
    veranstaltung_id: "e-1",
  });

  assertEquals(router.an("/rest/v1/rpc/pushes_freigeben"), []);
  assertEquals(stillgelegt(router), []);
});

Deno.test("APNS_UMGEBUNG=sandbox geht an den Sandbox-Rechner", async () => {
  const router = vorgaben([empfaenger(1, [{ token: "aabbcc", anbieter: "apns" }])]);
  await rufe(router, { ...ALLES, APNS_UMGEBUNG: "sandbox" });
  assertEquals(router.an(APNS_PFAD)[0].host, "api.sandbox.push.apple.com");
});

Deno.test("nichts mehr an Expo: ein altes expo-Gerät wird übersprungen, geraete null schadet nicht", async () => {
  const router = vorgaben([
    empfaenger(1, [{ token: "ExponentPushToken[alt]", anbieter: "expo" }, { token: "aabbcc", anbieter: "apns" }]),
    { ...empfaenger(2, undefined), geraete: null },
    // Ein Gerät ohne Marke fällt weg, statt einen Aufruf ohne Ziel zu machen.
    empfaenger(3, [{ token: "", anbieter: "apns" }]),
  ]);
  const r = await rufe(router);
  assertEquals(r.status, 200);
  assertEquals(r.koerper.gesendet, 1);
  assertEquals(r.koerper.uebersprungen, 1);
  assertEquals(router.an(APNS_PFAD).map(apnsMarke), ["aabbcc"]);
  assertEquals(router.an(FCM_PFAD), []);
  assertEquals(router.aufrufe.filter((a) => a.host === "exp.host"), []);
});

Deno.test("mehrere Einträge gemischt: Sammeltitel, nur das Ziel in den Daten", async () => {
  const e = empfaenger(1, [{ token: "aabbcc", anbieter: "apns" }], {
    ids: ["n-1", "n-2"],
    eintraege: [
      eintrag({ art: "buchung_storniert", gruppe: "buchung", titel: "A", veranstaltung_id: null, belegung_id: "b-1" }),
      eintrag({ titel: "B", betrifft_name: "Kai Kramer", betrifft_vorname: "Kai" }),
    ],
  });
  const router = vorgaben([e]);
  await rufe(router);
  assertEquals(router.an(APNS_PFAD)[0].koerper, {
    aps: { alert: { title: "2 Neuigkeiten vom TC Muckensturm", body: "A · Kai: B" }, sound: "default", badge: 2 },
    ziel: "/nachrichten",
  });
});

Deno.test("Daten im Push: ziel immer, art, gruppe, veranstaltung_id und belegung_id nur, wenn alle gleich", async () => {
  const buchung = (felder: Record<string, unknown> = {}) =>
    eintrag({ art: "buchung_verlegt", gruppe: "buchung", veranstaltung_id: null, belegung_id: "b-1", ...felder });
  const faelle: [string, Record<string, unknown>[], Record<string, string>][] = [
    // dieselbe Art, Gruppe und Belegung
    ["fcm-1", [buchung(), buchung()], { ziel: "/nachrichten", art: "buchung_verlegt", gruppe: "buchung", belegung_id: "b-1" }],
    // verschiedene Arten, eine Gruppe, verschiedene Belegungen
    ["fcm-2", [buchung(), buchung({ art: "buchung_storniert", belegung_id: "b-2" })], { ziel: "/nachrichten", gruppe: "buchung" }],
    // eine Veranstaltung, zwei Arten
    [
      "fcm-3",
      [eintrag(), eintrag({ art: "veranstaltung_nachgerueckt" })],
      { ziel: "/verein/veranstaltung/e-1", gruppe: "veranstaltung", veranstaltung_id: "e-1" },
    ],
    // zwei Gruppen
    ["fcm-4", [buchung(), eintrag({ art: "buchung_verlegt", gruppe: "verwaltung" })], { ziel: "/nachrichten", art: "buchung_verlegt" }],
    // ein Eintrag ohne Kennungen
    ["fcm-5", [eintrag({ art: "antrag_neu", gruppe: "verwaltung", veranstaltung_id: null })], {
      ziel: "/nachrichten",
      art: "antrag_neu",
      gruppe: "verwaltung",
    }],
  ];
  const router = vorgaben(
    faelle.map(([marke, eintraege], i) => empfaenger(i, [{ token: marke, anbieter: "fcm" }], { eintraege })),
  );
  await rufe(router);
  const daten = Object.fromEntries(
    router.an(FCM_PFAD).map((a) => {
      const m = (a.koerper as { message: { token: string; data: Record<string, string> } }).message;
      return [m.token, m.data];
    }),
  );
  for (const [marke, , erwartet] of faelle) assertEquals(daten[marke], erwartet, marke);
  for (const d of Object.values(daten)) {
    assert(!("kind" in d) && !("event_id" in d));
  }
});

// ---------------------------------------------------------------------------
// Fehlende Konfiguration und Trockenlauf
// ---------------------------------------------------------------------------

Deno.test("ohne APNs- und FCM-Konfiguration: Geräte übersprungen, Log ohne Marken", async () => {
  const router = vorgaben([
    empfaenger(1, [
      { token: "geheime-apns-marke", anbieter: "apns" },
      { token: "geheime-fcm-marke", anbieter: "fcm" },
    ]),
  ]);
  const r = await rufe(router, { PUSH_AKTIV: "true" });
  assertEquals(r.status, 200);
  assertEquals(r.koerper.gesendet, 0);
  assertEquals(r.koerper.uebersprungen, 2);
  assertEquals(router.an(APNS_PFAD), []);
  assertEquals(router.an(FCM_PFAD), []);
  assertEquals(router.an("/token"), []);
  assertEquals(router.an("/rest/v1/rpc/pushes_freigeben"), []);
  assertEquals(r.log.length, 2);
  for (const zeile of r.log) assert(!/geheime/.test(zeile), zeile);
});

Deno.test("unvollständige APNs-Konfiguration oder kaputtes Dienstkonto gilt als fehlend", () => {
  const env = (werte: Record<string, string>) => (n: string) => werte[n];
  assertEquals(apnsKonfiguration(env({ ...APNS_UMGEBUNG, APNS_KEY_ID: "" })), null);
  assertEquals(apnsKonfiguration(env(APNS_UMGEBUNG))?.umgebung, "production");
  assertEquals(fcmKonfiguration("kein json"), null);
  assertEquals(fcmKonfiguration(JSON.stringify({ project_id: "p" })), null);
  assertEquals(fcmKonfiguration(DIENSTKONTO)?.projektId, "tcm-test");
});

Deno.test("Trockenlauf ohne PUSH_AKTIV: zeigt die Nachrichten, schickt nichts", async () => {
  const { PUSH_AKTIV: _, ...ohne } = ALLES;
  const router = vorgaben([
    empfaenger(1, [{ token: "aabbcc", anbieter: "apns" }, { token: "fcm-1", anbieter: "fcm" }]),
  ]);
  const r = await rufe(router, ohne);
  assertEquals(r.koerper.trockenlauf, true);
  assertEquals((r.koerper.direkt as { anbieter: string; to: string }[]).map((d) => [d.anbieter, d.to]), [
    ["apns", "aabbcc"],
    ["fcm", "fcm-1"],
  ]);
  assertEquals(router.an(APNS_PFAD), []);
  assertEquals(router.an(FCM_PFAD), []);
});

// ---------------------------------------------------------------------------
// Tote Geräte und Fehler
// ---------------------------------------------------------------------------

Deno.test("APNs 410 und 400 BadDeviceToken: stilllegen; DeviceTokenNotForTopic nicht", async () => {
  const router = vorgaben([
    empfaenger(1, [
      { token: "weg", anbieter: "apns" },
      { token: "kaputt", anbieter: "apns" },
      { token: "falschesthema", anbieter: "apns" },
    ]),
  ]).route("POST", APNS_PFAD, (a) => {
    const marke = apnsMarke(a);
    if (marke === "weg") return { status: 410, json: { reason: "Unregistered", timestamp: 1 } };
    if (marke === "kaputt") return { status: 400, json: { reason: "BadDeviceToken" } };
    return { status: 400, json: { reason: "DeviceTokenNotForTopic" } };
  });
  const r = await rufe(router);
  assertEquals(r.status, 200);
  assertEquals(stillgelegt(router).sort(), ["kaputt", "weg"]);
  assertEquals(r.koerper.stillgelegt, 2);
  assertEquals(r.koerper.gesendet, 0);
  assertEquals(router.an("/rest/v1/rpc/pushes_freigeben"), []);
});

Deno.test("FCM UNREGISTERED, 404 und INVALID_ARGUMENT an der Marke: stilllegen; anderer INVALID_ARGUMENT nicht", async () => {
  const fehler = (status: number, code: string, extra: Record<string, unknown> = {}) => ({
    status,
    json: {
      error: {
        code: status,
        status: code,
        message: "x",
        details: [{ "@type": "type.googleapis.com/google.firebase.fcm.v1.FcmError", errorCode: code }, extra],
      },
    },
  });
  const router = vorgaben([
    empfaenger(1, [
      { token: "abgemeldet", anbieter: "fcm" },
      { token: "unbekannt", anbieter: "fcm" },
      { token: "ungueltig", anbieter: "fcm" },
      { token: "nachricht-kaputt", anbieter: "fcm" },
    ]),
  ]).route("POST", FCM_PFAD, (a) => {
    const marke = (a.koerper as { message: { token: string } }).message.token;
    if (marke === "abgemeldet") return fehler(404, "UNREGISTERED");
    if (marke === "unbekannt") return fehler(404, "NOT_FOUND");
    if (marke === "ungueltig") {
      return fehler(400, "INVALID_ARGUMENT", { fieldViolations: [{ field: "message.token" }] });
    }
    return fehler(400, "INVALID_ARGUMENT", { fieldViolations: [{ field: "message.data" }] });
  });
  const r = await rufe(router);
  assertEquals(r.status, 200);
  assertEquals(stillgelegt(router).sort(), ["abgemeldet", "unbekannt", "ungueltig"]);
});

Deno.test("vorübergehender Fehler: freigegeben wird nur, was auf keinem Gerät ankam", async () => {
  const router = vorgaben([
    // Nur ein iPhone, und Apple ist weg: wieder freigeben.
    empfaenger(1, [{ token: "nur-apns", anbieter: "apns" }]),
    // iPhone weg, aber Android kam an: abgehakt lassen.
    empfaenger(2, [{ token: "auch-apns", anbieter: "apns" }, { token: "fcm-2", anbieter: "fcm" }]),
    // Nur Android, kam an.
    empfaenger(3, [{ token: "fcm-3", anbieter: "fcm" }]),
  ]).route("POST", APNS_PFAD, () => ({ status: 503, json: { reason: "ServiceUnavailable" } }));
  const r = await rufe(router);
  assertEquals(r.status, 502);
  assertEquals(r.koerper.ok, false);
  assertMatch(String(r.koerper.meldung), /APNs antwortete mit 503 ServiceUnavailable/);
  assertEquals(r.koerper.gesendet, 2);
  const [freigabe] = router.an("/rest/v1/rpc/pushes_freigeben");
  assertEquals((freigabe.koerper as { p_ids: string[] }).p_ids, ["n-1"]);
  assertEquals(stillgelegt(router), []);
});

Deno.test("FCM gestört, APNs kommt an: nur die reinen Android-Empfänger werden frei, tote Marken trotzdem stillgelegt", async () => {
  const router = vorgaben([
    empfaenger(1, [{ token: "fcm-a", anbieter: "fcm" }]),
    empfaenger(2, [{ token: "fcm-b", anbieter: "fcm" }, { token: "ios-2", anbieter: "apns" }]),
    empfaenger(3, [{ token: "tot", anbieter: "apns" }]),
  ])
    .route("POST", FCM_PFAD, () => ({ status: 503, json: { error: { code: 503, status: "UNAVAILABLE" } } }))
    .route("POST", APNS_PFAD, (a) =>
      apnsMarke(a) === "tot" ? { status: 410, json: { reason: "Unregistered" } } : new Response(null, { status: 200 })
    );
  const r = await rufe(router);
  assertEquals(r.status, 502);
  assertMatch(String(r.koerper.meldung), /FCM antwortete mit 503 UNAVAILABLE/);
  const [freigabe] = router.an("/rest/v1/rpc/pushes_freigeben");
  assertEquals((freigabe.koerper as { p_ids: string[] }).p_ids, ["n-1"]);
  assertEquals(stillgelegt(router), ["tot"]);
});

// ---------------------------------------------------------------------------
// Anmeldetokens zwischenspeichern
// ---------------------------------------------------------------------------

const MELDUNG = { titel: "T", text: "x", badge: 1, daten: { ziel: "/nachrichten" } };

Deno.test("APNs-JWT gilt fünfzig Minuten; nach 403 ExpiredProviderToken gibt es ein neues", async () => {
  let uhr = 1_800_000_000_000;
  const router = new Router().route("POST", APNS_PFAD, () => new Response(null, { status: 200 }));
  const apns = new Apns(apnsKonfiguration((n) => (APNS_UMGEBUNG as Record<string, string>)[n])!, router.fetch, () => uhr);

  const erstes = await apns.token();
  uhr += 49 * 60 * 1000;
  assertEquals(await apns.token(), erstes);
  uhr += 2 * 60 * 1000;
  const zweites = await apns.token();
  assertNotEquals(zweites, erstes);

  router.route("POST", APNS_PFAD, () => ({ status: 403, json: { reason: "ExpiredProviderToken" } }));
  uhr += 1000;
  assertEquals((await apns.senden("aabbcc", MELDUNG)).ergebnis, "fehler");
  assertNotEquals(await apns.token(), zweites);
});

Deno.test("FCM-Zugriffstoken bis kurz vor Ablauf behalten, nach 401 neu holen", async () => {
  let uhr = 1_800_000_000_000;
  let n = 0;
  const router = new Router()
    .route("POST", "/token", () => ({ json: { access_token: `t-${++n}`, expires_in: 3600 } }))
    .route("POST", FCM_PFAD, () => ({ json: {} }));
  const fcm = new Fcm(fcmKonfiguration(DIENSTKONTO)!, router.fetch, () => uhr);

  // Gleichzeitige Abrufe teilen sich einen Tausch.
  assertEquals(await Promise.all([fcm.token(), fcm.token()]), ["t-1", "t-1"]);
  uhr += 54 * 60 * 1000;
  assertEquals(await fcm.token(), "t-1");
  uhr += 2 * 60 * 1000;
  assertEquals(await fcm.token(), "t-2");

  router.route("POST", FCM_PFAD, () => ({ status: 401, json: { error: { code: 401, status: "UNAUTHENTICATED" } } }));
  assertEquals((await fcm.senden("fcm-1", MELDUNG)).ergebnis, "fehler");
  assertEquals(await fcm.token(), "t-3");
});

Deno.test("FCM: scheitert die Google-Anmeldung, ist das ein vorübergehender Fehler", async () => {
  const router = new Router().route("POST", "/token", () => json({ error: "invalid_grant" }, 400));
  const fcm = new Fcm(fcmKonfiguration(DIENSTKONTO)!, router.fetch);
  const z = await fcm.senden("fcm-1", MELDUNG);
  assertEquals(z.ergebnis, "fehler");
  assertMatch(z.grund ?? "", /400/);
  assertEquals(router.an(FCM_PFAD), []);
});

// ---------------------------------------------------------------------------
// Hilfen
// ---------------------------------------------------------------------------

Deno.test("nebenlaeufig: höchstens n gleichzeitig, Ergebnisse in Eingabereihenfolge", async () => {
  let laufend = 0;
  let hoechstens = 0;
  const ergebnis = await nebenlaeufig([5, 1, 4, 2, 3, 0], 2, async (ms) => {
    hoechstens = Math.max(hoechstens, ++laufend);
    await new Promise((r) => setTimeout(r, ms));
    laufend--;
    return ms * 10;
  });
  assertEquals(ergebnis, [50, 10, 40, 20, 30, 0]);
  assertEquals(hoechstens, 2);
  assertEquals(await nebenlaeufig([], 3, () => Promise.resolve(1)), []);
});

Deno.test("freizugeben: gescheitert minus zugestellt, ohne Doppelte", () => {
  assertEquals(freizugeben(["a", "b", "a", "c"], ["b"]), ["a", "c"]);
  assertEquals(freizugeben([], ["a"]), []);
});

Deno.test("geraeteLesen: wirft nie, ohne Marke fällt weg, unbekannter Anbieter bleibt stehen", () => {
  assertEquals(geraeteLesen(null), []);
  assertEquals(geraeteLesen("x"), []);
  assertEquals(geraeteLesen([{ token: "a", anbieter: "apns" }, { token: "" }, null, { token: "b", anbieter: 3 }, { token: "c", anbieter: "expo" }]), [
    { token: "a", anbieter: "apns" },
    { token: "b", anbieter: "" },
    { token: "c", anbieter: "expo" },
  ]);
});
