/**
 * Benachrichtigungen als E-Mail verschicken.
 *
 * Warum eine Edge Function und keine Server Action: hier laufen zwei
 * Schlüssel zusammen, die die Serverseite nie verlassen dürfen — der
 * Dienstschlüssel und der Brevo-Schlüssel. Beide gehören an genau einen eng
 * umrissenen Ort.
 *
 * Der Ablauf ist bewusst „erst abhaken, dann senden":
 *
 *   1. Aufrufer prüfen. Zwei sind erlaubt — der Zeitgeber mit Dienstschlüssel
 *      und eine angemeldete Person mit vollen Rechten (ich().volle_rechte),
 *      die von Hand anstößt. Der zweite Weg ist kein Luxus: er ist der Grund,
 *      warum sich die ganze Kette ohne Zeitgeber prüfen lässt.
 *   2. `mails_abholen` holt die offenen Benachrichtigungen und setzt dabei
 *      `gemailt_am`. Über einen HTTP-Aufruf hinweg gibt es keine
 *      Transaktionsklammer; wer erst sendet und danach markiert, verschickt bei
 *      einem Absturz dazwischen beim nächsten Lauf alles noch einmal.
 *   3. Senden. Scheitert ein Stapel, gibt `mails_freigeben` die Nachrichten
 *      frei, die noch nicht draußen sind, und der nächste Lauf versucht es
 *      erneut. Was in einem früheren Stapel rausging, bleibt abgehakt (B9).
 *
 * Ob eine Mail zustellbar ist (Art, Adresse, Vorliebe), hat die Datenbank in
 * `mails_abholen` schon entschieden. Die Function filtert nicht mit.
 *
 * Ohne `BREVO_API_KEY` läuft alles bis auf Schritt 3 — der Trockenlauf, den
 * .env.example seit jeher zusagt. So lässt sich die Funktion lokal gefahrlos
 * aufrufen, und ein vergessener Schlüssel führt nicht zu einer Fehlerlawine.
 */

import { createClient } from "jsr:@supabase/supabase-js@2";
// mailvorlage.ts ist ein Symlink auf packages/core/src/mailvorlage.ts. Die
// Vorlage liegt dort, weil sie dort unter Test steht - und hier, weil eine
// Edge Function nur mitnimmt, was neben ihr liegt. Ein Symlink statt einer
// Kopie: zwei Vorlagen waeren zwei Wahrheiten, und getestet wuerde die falsche.
import { betreff, html, postenLesen, text } from "./mailvorlage.ts";
// Symlink auf packages/core/src/dienstschluessel.ts, dort unter Test.
import { aufruferToken, istDienstschluessel, istNeuerSchluessel } from "./dienstschluessel.ts";
// Symlink auf packages/core/src/funktionsschluessel.ts, dort unter Test.
import { funktionsschluessel } from "./funktionsschluessel.ts";
// Symlink auf packages/core/src/versandstapel.ts, dort unter Test.
import { inStapelnSenden } from "./versandstapel.ts";
// Symlink auf packages/core/src/brevo.ts, dort unter Test.
import { beiBrevoSenden, type Mail } from "./brevo.ts";

const SUPABASE_URL = Deno.env.get("SUPABASE_URL")!;
const { oeffentlich: ANON_KEY, geheim: SERVICE_KEY } = funktionsschluessel((name) => Deno.env.get(name));
const SITE_URL = Deno.env.get("SITE_URL") ?? "http://localhost:3000";
const BREVO_API_KEY = Deno.env.get("BREVO_API_KEY") ?? "";
const MAIL_FROM = Deno.env.get("MAIL_FROM") ?? "TC Muckensturm <noreply@example.org>";

/** Wie viele Benachrichtigungen ein Lauf höchstens anfasst. */
const JE_LAUF = 200;

/** So viele Mails gehen als messageVersions in einen Aufruf an Brevo. */
const STAPEL = 100;

/** Eine Zeile von mails_abholen, Namen wie in der Datenbank. */
interface Empfaenger {
  empfaenger_id: string;
  email: string;
  vorname: string | null;
  ids: string[] | null;
  eintraege: unknown;
}

/**
 * Darf die Person mit diesem Token den Versand anstoßen? Gelesen wie
 * ichLesen in packages/core/src/ich.ts, nur die zwei Felder und streng auf
 * true: ohne Zugang oder ohne volle Rechte nicht.
 */
function darfAnstossen(ich: unknown): boolean {
  if (typeof ich !== "object" || ich === null || Array.isArray(ich)) return false;
  const o = ich as Record<string, unknown>;
  return o.zugang === true && o.volle_rechte === true;
}

function antwort(koerper: Record<string, unknown>, status = 200): Response {
  return new Response(JSON.stringify(koerper), {
    status,
    headers: { "Content-Type": "application/json" },
  });
}

Deno.serve(async (req) => {
  if (req.method !== "POST") {
    return antwort({ ok: false, meldung: "Nur POST." }, 405);
  }

  const token = aufruferToken(req.headers);
  if (!token) {
    return antwort({ ok: false, meldung: "Nicht angemeldet." }, 401);
  }

  // 1.: Der Zeitgeber weist sich mit dem Dienstschlüssel aus. Jeder andere muss
  // angemeldet sein und volle Rechte haben - geprüft über ich() in der
  // Datenbank, nicht über eine Liste in dieser Datei.
  const istZeitgeber = await istDienstschluessel(token, {
    supabaseUrl: SUPABASE_URL,
    dienstschluessel: SERVICE_KEY,
    holen: fetch,
  });

  if (!istZeitgeber) {
    // Ein Dienstschlüssel, den Auth nicht kennt, ist auch keine Person.
    if (istNeuerSchluessel(token)) return antwort({ ok: false, meldung: "Nicht angemeldet." }, 401);

    const alsAufrufer = createClient(SUPABASE_URL, ANON_KEY, {
      global: { headers: { Authorization: `Bearer ${token}` } },
      auth: { persistSession: false },
    });

    const { data: benutzer, error: authFehler } = await alsAufrufer.auth.getUser();
    if (authFehler || !benutzer?.user) {
      return antwort({ ok: false, meldung: "Nicht angemeldet." }, 401);
    }

    const { data: ich, error: ichFehler } = await alsAufrufer.rpc("ich");
    if (ichFehler || !darfAnstossen(ich)) {
      return antwort(
        { ok: false, meldung: "Den Versand anzustoßen ist dem Vorstand und den App Admins vorbehalten." },
        403,
      );
    }
  }

  const alsDienst = createClient(SUPABASE_URL, SERVICE_KEY, {
    auth: { persistSession: false },
  });

  // 2.: Abholen und im selben Zug abhaken.
  const { data, error } = await alsDienst.rpc("mails_abholen", {
    p_limit: JE_LAUF,
  });

  if (error) {
    return antwort({ ok: false, meldung: error.message }, 500);
  }

  const empfaenger = (data ?? []) as Empfaenger[];
  if (empfaenger.length === 0) {
    return antwort({ ok: true, meldung: "Nichts zu versenden.", empfaenger: 0 });
  }

  const mails: Mail[] = empfaenger.map((e) => {
    const posten = postenLesen(e.eintraege);
    return {
      to: e.email,
      subject: betreff(posten),
      html: html(e.vorname, posten, SITE_URL),
      text: text(e.vorname, posten, SITE_URL),
    };
  });
  const sendungen = mails.map((mail, i) => ({ nachricht: mail, ids: empfaenger[i].ids ?? [] }));

  const benachrichtigungen = sendungen.reduce((s, e) => s + e.ids.length, 0);

  if (!BREVO_API_KEY) {
    // Trockenlauf: nichts verschicken, aber zeigen, was rausgegangen wäre.
    // Freigegeben wird trotzdem nicht - sonst liefe der nächste Lauf in
    // dieselbe Ausgabe, und lokal entstünde eine Endlosschleife.
    // console.warn statt .log: die Projektregeln lassen nur warn und error zu,
    // und ein Trockenlauf ist genau das - ein Hinweis, dass hier nichts
    // wirklich rausgeht.
    console.warn(
      `Trockenlauf: ${mails.length} Mails an ${mails.map((m) => m.to).join(", ")}`,
    );
    return antwort({
      ok: true,
      trockenlauf: true,
      meldung: "Kein BREVO_API_KEY gesetzt - es wurde nichts verschickt.",
      empfaenger: empfaenger.length,
      benachrichtigungen,
      mails,
    });
  }

  // 3.: Senden. Ein Fehlschlag gibt frei, was noch nicht draußen ist - lieber
  // fünf Minuten später noch einmal als eine Nachricht, die niemand je
  // bekommt. Was ein früherer Stapel schon verschickt hat, bleibt abgehakt.
  // Jeder Stapel trägt einen eigenen Idempotenzschlüssel: Kommt derselbe
  // Aufruf doppelt bei Brevo an, verschickt Brevo ihn nur einmal.
  const { fehler, freizugeben } = await inStapelnSenden(sendungen, STAPEL, (teil) =>
    beiBrevoSenden(fetch, BREVO_API_KEY, teil, MAIL_FROM, crypto.randomUUID())
  );

  if (fehler !== null) {
    await alsDienst.rpc("mails_freigeben", { p_ids: freizugeben });
    return antwort(
      {
        ok: false,
        meldung: `Der Versand ist fehlgeschlagen; ${freizugeben.length} Nachrichten stehen wieder an. ${
          fehler instanceof Error ? fehler.message : String(fehler)
        }`,
      },
      502,
    );
  }

  return antwort({
    ok: true,
    meldung: `${mails.length} Mails verschickt.`,
    empfaenger: empfaenger.length,
    benachrichtigungen,
  });
});
