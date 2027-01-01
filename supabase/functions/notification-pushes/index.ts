/**
 * Benachrichtigungen als Push verschicken.
 *
 * Zwillingsstück zu notification-mails, mit demselben Ablauf: Aufrufer prüfen,
 * abholen und dabei abhaken, senden, bei Fehlschlag wieder freigeben. Warum
 * „erst abhaken, dann senden" richtig ist, steht dort ausführlich — über einen
 * HTTP-Aufruf hinweg gibt es keine Transaktionsklammer, und eine verlorene
 * Nachricht ist der bessere Fehler als dreihundert doppelte.
 *
 * Drei Dinge sind hier anders als beim Mailversand:
 *
 *   - Ein Push-Ziel kann dauerhaft tot sein. Meldet APNs oder FCM das Gerät
 *     als abgemeldet, wird es stillgelegt; sonst wüchse die Tabelle mit jeder
 *     Neuinstallation weiter.
 *   - Ein Mitglied hat womöglich mehrere Geräte. Jede Nachricht geht an alle.
 *   - Es gibt zwei Wege hinaus: direkt über APNs (iOS) und FCM (Android).
 *     Welcher Weg, steht je Gerät in `geraete` (anbieter). Fehlt die
 *     Konfiguration für einen Anbieter, bleiben dessen Geräte liegen, der
 *     andere läuft weiter.
 *
 * Ob ein Push zustellbar ist (Art, Vorliebe), hat die Datenbank in
 * `pushes_abholen` schon entschieden. Die Function filtert nicht mit.
 *
 * Ohne gesetzte Konfiguration läuft alles bis auf das Senden — derselbe
 * Trockenlauf wie beim Mailversand, damit sich die Kette lokal gefahrlos
 * prüfen lässt.
 */

import { createClient } from "jsr:@supabase/supabase-js@2";
import { pushDaten, pushMeldung, pushPostenLesen } from "./pushvorlage.ts";
// Symlink auf packages/core/src/dienstschluessel.ts, dort unter Test.
import { aufruferToken, istDienstschluessel, istNeuerSchluessel } from "./dienstschluessel.ts";
// Symlink auf packages/core/src/funktionsschluessel.ts, dort unter Test.
import { funktionsschluessel } from "./funktionsschluessel.ts";
import { Apns, apnsKonfiguration } from "./apns.ts";
import { Fcm, fcmKonfiguration } from "./fcm.ts";
import {
  freizugeben,
  geraeteLesen,
  type Meldung,
  nebenlaeufig,
  type Zusteller,
  type Zustellung,
} from "./zustellung.ts";

const SUPABASE_URL = Deno.env.get("SUPABASE_URL")!;
const { oeffentlich: ANON_KEY, geheim: SERVICE_KEY } = funktionsschluessel((name) => Deno.env.get(name));
/** Abschaltbar, damit ein Trockenlauf ohne APNs- und FCM-Zugang möglich bleibt. */
const PUSH_AKTIV = (Deno.env.get("PUSH_AKTIV") ?? "").toLowerCase() === "true";

/** APNS_KEY_ID, APNS_TEAM_ID, APNS_PRIVATE_KEY, APNS_BUNDLE_ID, APNS_UMGEBUNG */
const APNS = apnsKonfiguration((name) => Deno.env.get(name));
/** FCM_SERVICE_ACCOUNT: die JSON-Datei des Firebase-Dienstkontos */
const FCM = fcmKonfiguration(Deno.env.get("FCM_SERVICE_ACCOUNT"));

// Auf Modulebene, damit JWT und Zugriffstoken über Aufrufe hinweg halten,
// solange die Instanz warm ist.
const zusteller: Record<string, Zusteller | null> = {
  apns: APNS ? (() => {
    const apns = new Apns(APNS);
    return (marke, meldung) => apns.senden(marke, meldung);
  })() : null,
  fcm: FCM ? (() => {
    const fcm = new Fcm(FCM);
    return (marke, meldung) => fcm.senden(marke, meldung);
  })() : null,
};

/** Wie viele Benachrichtigungen ein Lauf höchstens anfasst. */
const JE_LAUF = 200;

/** So viele Aufrufe an APNs bzw. FCM laufen gleichzeitig. */
const GLEICHZEITIG = 20;

/** Eine Zeile von pushes_abholen, Namen wie in der Datenbank. */
interface Empfaenger {
  empfaenger_id: string;
  ids: string[] | null;
  eintraege: unknown;
  /** Alle aktiven Geräte als Liste aus token und anbieter. */
  geraete: unknown;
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

/** Eine Nachricht an ein Gerät. */
interface Direkt {
  anbieter: "apns" | "fcm";
  marke: string;
  meldung: Meldung;
  ids: string[];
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

  // Der Zeitgeber weist sich mit dem Dienstschlüssel aus. Jeder andere muss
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

  // Abholen und im selben Zug abhaken.
  const { data, error } = await alsDienst.rpc("pushes_abholen", {
    p_limit: JE_LAUF,
  });

  if (error) {
    return antwort({ ok: false, meldung: error.message }, 500);
  }

  const empfaenger = (data ?? []) as Empfaenger[];
  if (empfaenger.length === 0) {
    return antwort({ ok: true, meldung: "Nichts zu senden.", empfaenger: 0 });
  }

  // Je Gerät eine Nachricht: ein Mitglied kann Telefon und Tablet angemeldet
  // haben, und beide sollen es erfahren.
  const direkt: Direkt[] = [];
  const uebersprungen: Record<string, number> = {};
  for (const e of empfaenger) {
    // Texte, Ziel und Daten aus @tcm/core (pushvorlage.ts), dort getestet.
    const posten = pushPostenLesen(e.eintraege);
    const m = pushMeldung(posten);
    const daten = pushDaten(posten, m.ziel);
    for (const geraet of geraeteLesen(e.geraete)) {
      if ((geraet.anbieter === "apns" || geraet.anbieter === "fcm") && zusteller[geraet.anbieter]) {
        direkt.push({
          anbieter: geraet.anbieter,
          marke: geraet.token,
          meldung: { titel: m.titel, text: m.text, badge: posten.length, daten },
          ids: e.ids ?? [],
        });
      } else {
        uebersprungen[geraet.anbieter] = (uebersprungen[geraet.anbieter] ?? 0) + 1;
      }
    }
  }

  // Nur Anzahlen ins Log, keine Marken.
  for (const [anbieter, anzahl] of Object.entries(uebersprungen)) {
    console.warn(`${anbieter}: nicht eingerichtet oder unbekannt, ${anzahl} Gerät(e) übersprungen`);
  }
  const nUebersprungen = Object.values(uebersprungen).reduce((a, b) => a + b, 0);

  if (!PUSH_AKTIV) {
    // Trockenlauf: nichts senden, aber zeigen, was rausgegangen wäre.
    // Freigegeben wird trotzdem nicht - sonst liefe der nächste Lauf in
    // dieselbe Ausgabe, und lokal entstünde eine Endlosschleife.
    console.warn(`Trockenlauf: ${direkt.length} Push an ${empfaenger.length} Empfänger`);
    return antwort({
      ok: true,
      trockenlauf: true,
      empfaenger: empfaenger.length,
      direkt: direkt.map((d) => ({ anbieter: d.anbieter, to: d.marke, ...d.meldung })),
      uebersprungen: nUebersprungen,
    });
  }

  let gesendet = 0;
  const abgemeldet: string[] = [];

  // Je Gerät ein Aufruf, APNs und FCM zugleich. Ein Ausfall bei Apple hält
  // Android nicht auf und umgekehrt.
  const zustellungen = await nebenlaeufig(
    direkt,
    GLEICHZEITIG,
    (d): Promise<Zustellung> => zusteller[d.anbieter]!(d.marke, d.meldung),
  );

  // Was ein anderes Gerät schon zugestellt hat, bleibt abgehakt (B9).
  // Freigegeben wird nur, was vorübergehend scheiterte.
  const zugestellt: string[] = [];
  const gescheitert: string[] = [];
  const fehlermeldungen: string[] = [];

  zustellungen.forEach((z, i) => {
    const d = direkt[i]!;
    if (z.ergebnis === "gesendet") {
      gesendet += 1;
      zugestellt.push(...d.ids);
      return;
    }
    if (z.ergebnis === "tot") {
      abgemeldet.push(d.marke);
      return;
    }
    // Ohne Marke ins Log, nur Anbieter und Grund.
    console.warn(`${d.anbieter}: ${z.ergebnis} (${z.grund ?? "ohne Grund"})`);
    if (z.ergebnis === "fehler") {
      gescheitert.push(...d.ids);
      fehlermeldungen.push(`${d.anbieter === "apns" ? "APNs" : "FCM"} antwortete mit ${z.grund ?? "Fehler"}`);
    }
  });

  // Tote Ziele stilllegen. Das ist der Unterschied zur Mail: eine Adresse
  // bleibt gültig, eine Push-Marke stirbt mit der Neuinstallation.
  for (const ziel of abgemeldet) {
    await alsDienst.rpc("push_geraet_stilllegen", { p_token: ziel });
  }

  if (fehlermeldungen.length > 0) {
    // Das Abhaken war verfrüht, aber nur für das, was noch nicht draußen ist.
    const frei = freizugeben(gescheitert, zugestellt);
    if (frei.length > 0) {
      await alsDienst.rpc("pushes_freigeben", { p_ids: frei });
    }
    return antwort(
      {
        ok: false,
        meldung: [...new Set(fehlermeldungen)].join("; "),
        gesendet,
        stillgelegt: abgemeldet.length,
        freigegeben: frei.length,
      },
      502,
    );
  }

  return antwort({
    ok: true,
    empfaenger: empfaenger.length,
    gesendet,
    stillgelegt: abgemeldet.length,
    uebersprungen: nUebersprungen,
  });
});

