/**
 * Der Anmeldedienst: Zugänge in auth.users (Teil 14, Abschnitt 5).
 *
 * Seit dem Umbau entsteht zuerst die Person, danach der Zugang. Personen
 * anlegen, Anträge annehmen, sperren und Konten löschen tut der Client direkt
 * über die RPCs (person_anlegen, antragsperson_annehmen, person_sperren,
 * konto_loeschen, konto_loeschen_verwaltung). Hier bleibt nur, was den
 * Dienstschlüssel braucht: Konten in auth.users anlegen, einladen, Passwörter
 * zurücksetzen, die Adresse in auth ändern, Konten für die Theke anlegen und
 * den Stand der Anmeldung lesen. Der Dienstschlüssel darf die Serverseite nie
 * verlassen; deshalb dieser eine, eng umrissene Ort.
 *
 * Der Vertrag (Aktionen, Felder, Antwort, Sätze) steht in
 * packages/core/src/anmeldedienst.ts; daneben liegt ein Symlink.
 *
 * Das Tor, in dieser Reihenfolge:
 *
 *   1. Nur POST, sonst 405. Ohne Authorization 401.
 *   2. getUser() mit dem Token des Aufrufers an einem Anon-Client. Das prüft
 *      Signatur und Ablauf serverseitig; ein selbst dekodiertes Token würde
 *      nichts beweisen. Sonst 401.
 *   3. anfrageLesen, sonst 400.
 *   4. ich() mit dem Token des Aufrufers. Alle Aktionen außer kind_einladen
 *      verlangen zugang und volle_rechte streng true. kind_einladen verlangt
 *      zugang und ein vertretenes, minderjähriges Kind (kindPruefen). Sonst
 *      403. Die Berechtigung entscheidet die Datenbank, nicht eine Liste in
 *      dieser Datei.
 *   5. Erst danach entsteht der Client mit dem Dienstschlüssel.
 *
 * Die E-Mail-Adresse kommt immer aus der Datenbank (person_fuer_anmeldung),
 * nie aus der Anfrage, außer bei email_aendern und theke_anlegen, wo sie der
 * Gegenstand ist. Sonst könnte jemand mit vollen Rechten eine Einladung an
 * eine beliebige Adresse schicken und hätte damit Zugang zu einer fremden
 * Person.
 *
 * Kein Bann in auth: Eine gesperrte Person bekommt von der Datenbank nichts
 * mehr (ich() liefert grund gesperrt). Ein zweiter Schalter in auth könnte
 * nur auseinanderlaufen (Teil 14, Abschnitt 2).
 */

import { createClient } from "jsr:@supabase/supabase-js@2";
// Symlinks auf packages/core/src, dort unter Test.
import { ADRESSHINWEIS_BETREFF, adresshinweisHtml, adresshinweisText } from "./adresshinweis.ts";
import {
  anfrageLesen,
  ANMELDEDIENST_TEXT as T,
  anmeldedienstSatz as S,
  type AnmeldedienstAnfrage,
  type AnmeldungStand,
  type EinladenErgebnis,
  thekePasswortPruefen,
} from "./anmeldedienst.ts";
import { beiBrevoSenden } from "./brevo.ts";

const SUPABASE_URL = Deno.env.get("SUPABASE_URL")!;
const ANON_KEY = Deno.env.get("SUPABASE_ANON_KEY")!;
const SERVICE_KEY = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!;
const SITE_URL = Deno.env.get("SITE_URL") ?? "http://localhost:3000";
// Derselbe Versandweg wie notification-mails: Auth verschickt beim Ändern der
// Adresse durch die Verwaltung selbst keinen Hinweis (adminUserUpdate).
const BREVO_API_KEY = Deno.env.get("BREVO_API_KEY") ?? "";
const MAIL_FROM = Deno.env.get("MAIL_FROM") ?? "TC Muckensturm <noreply@example.org>";

/** Der Kopf, mit dem der Client für eine vertretene Person handelt (HANDELN_KOPF in packages/core/src/ich.ts). */
const HANDELN_KOPF = "x-tcm-person";

type Client = ReturnType<typeof createClient>;

interface DbFehler {
  message: string;
  code?: string;
  details?: string | null;
}

function antwort(ok: boolean, meldung: string, status = 200, zusatz: Record<string, unknown> = {}): Response {
  return new Response(JSON.stringify({ ok, meldung, ...zusatz }), {
    status,
    headers: { "Content-Type": "application/json" },
  });
}

/**
 * Ein Fehler aus einer RPC, die mit dem Token des Aufrufers lief. Code und
 * Details gehen mit, damit der Client ihn wie einen direkten RPC-Fehler
 * übersetzen kann (translateDbError).
 */
function dbFehler(error: DbFehler): Response {
  return antwort(false, error.message, 400, { code: error.code, details: error.details });
}

function istObjekt(wert: unknown): wert is Record<string, unknown> {
  return typeof wert === "object" && wert !== null && !Array.isArray(wert);
}

function grundVon(fehler: unknown): string {
  return fehler instanceof Error ? fehler.message : String(fehler);
}

Deno.serve(async (req) => {
  // Tor 1
  if (req.method !== "POST") return antwort(false, T.nurPost, 405);
  const token = req.headers.get("Authorization");
  if (!token) return antwort(false, T.nichtAngemeldet, 401);

  // Tor 2: ohne Dienstschlüssel.
  const alsAufrufer = createClient(SUPABASE_URL, ANON_KEY, {
    global: { headers: { Authorization: token } },
    auth: { persistSession: false },
  });
  const { data: benutzer, error: authFehler } = await alsAufrufer.auth.getUser();
  if (authFehler || !benutzer?.user) return antwort(false, T.nichtAngemeldet, 401);

  // Tor 3
  let json: unknown;
  try {
    json = await req.json();
  } catch {
    return antwort(false, T.unvollstaendig, 400);
  }
  const gelesen = anfrageLesen(json);
  if (!gelesen.ok) return antwort(false, gelesen.meldung, 400);
  const anfrage = gelesen.anfrage;

  // Tor 4: ich() mit dem Token des Aufrufers, ohne Kopf.
  const { data: ich, error: ichFehler } = await alsAufrufer.rpc("ich");
  const mitZugang = !ichFehler && istObjekt(ich) && ich.zugang === true;
  if (anfrage.aktion === "kind_einladen") {
    if (!mitZugang || !(await kindPruefen(token, ich, anfrage.personId))) {
      return antwort(false, T.nurVertretenesKind, 403);
    }
  } else if (!mitZugang || ich.volle_rechte !== true) {
    return antwort(false, T.keineVollenRechte, 403);
  }

  // Tor 5: ab hier mit Dienstschlüssel.
  const alsDienst = createClient(SUPABASE_URL, SERVICE_KEY, {
    auth: { persistSession: false },
  });

  try {
    return await ausfuehren(anfrage, alsAufrufer, alsDienst);
  } catch (fehler) {
    return antwort(false, grundVon(fehler), 400);
  }
});

function ausfuehren(anfrage: AnmeldedienstAnfrage, alsAufrufer: Client, alsDienst: Client): Promise<Response> {
  switch (anfrage.aktion) {
    case "einladen":
      return einladen(alsAufrufer, alsDienst, anfrage.personIds);
    case "kind_einladen":
      return kindEinladen(alsAufrufer, alsDienst, anfrage.personId);
    case "einladung_erneut":
    case "passwort_zuruecksetzen":
      return erneutOderZuruecksetzen(alsAufrufer, alsDienst, anfrage.aktion, anfrage.personId);
    case "email_aendern":
      return emailAendern(alsAufrufer, alsDienst, anfrage.personId, anfrage.email);
    case "stand":
      return stand(alsDienst, anfrage.personIds);
    case "theke_anlegen":
      return thekeAnlegen(alsAufrufer, alsDienst, anfrage.email, anfrage.passwort, anfrage.name, anfrage.ort);
    case "theke_passwort":
      return thekePasswort(alsAufrufer, alsDienst, anfrage.geraetId, anfrage.passwort);
  }
}

// ---------------------------------------------------------------------------
// kind_einladen: Prüfung im Tor
// ---------------------------------------------------------------------------

/**
 * Darf der Aufrufer für dieses Kind einen Zugang anstoßen? Ein Client mit
 * dem Token des Aufrufers und dem Kopf x-tcm-person ruft mein_profil(); die
 * Datenbank lässt das nur für Personen zu, für die der Aufrufer handeln darf
 * (private.betroffene_person). Verlangt: das Profil ist die genannte Person,
 * sie ist minderjährig, und sie ist nicht die eigene Person (ich().person.id,
 * wie Ich in packages/core/src/ich.ts).
 */
async function kindPruefen(token: string, ich: unknown, personId: string): Promise<boolean> {
  if (!istObjekt(ich) || !istObjekt(ich.person)) return false;
  const eigene = ich.person.id;
  if (typeof eigene !== "string" || eigene.toLowerCase() === personId) return false;

  const alsVertreter = createClient(SUPABASE_URL, ANON_KEY, {
    global: { headers: { Authorization: token, [HANDELN_KOPF]: personId } },
    auth: { persistSession: false },
  });
  const { data: profil, error } = await alsVertreter.rpc("mein_profil");
  return !error && istObjekt(profil) && profil.id === personId && profil.minderjaehrig === true;
}

// ---------------------------------------------------------------------------
// Lesen über den Dienstschlüssel
// ---------------------------------------------------------------------------

interface PersonFuerAnmeldung {
  id: string;
  email: string | null;
  auth_user_id: string | null;
  name: string;
  gesperrt: boolean;
  geloescht: boolean;
}

interface StandZeile {
  hat_zugang: boolean;
  email: string | null;
  eingeladen_am: string | null;
  gesperrt_am: string | null;
  letzte_anmeldung: string | null;
  volle_rechte: boolean;
  grund: string | null;
}

/** Ruft eine RPC auf und wirft, wenn sie einen Fehler meldet. */
async function rpc<R = unknown>(client: Client, name: string, args: Record<string, unknown>): Promise<R | null> {
  const { data, error } = await client.rpc(name, args);
  if (error) throw new Error(error.message);
  return (data ?? null) as R | null;
}

/** Die erste Zeile einer RPC, die eine Tabelle liefert. */
async function ersteZeile<R>(client: Client, name: string, args: Record<string, unknown>): Promise<R | null> {
  const zeilen = await rpc<R[]>(client, name, args);
  return Array.isArray(zeilen) && zeilen[0] ? zeilen[0] : null;
}

function personLesen(alsDienst: Client, personId: string): Promise<PersonFuerAnmeldung | null> {
  return ersteZeile<PersonFuerAnmeldung>(alsDienst, "person_fuer_anmeldung", { p_person_id: personId });
}

function standLesen(alsDienst: Client, personId: string): Promise<StandZeile | null> {
  return ersteZeile<StandZeile>(alsDienst, "anmeldung_stand", { p_person_id: personId });
}

/**
 * Geht an diese Adresse keine Mail? Dieselbe Regel wie beim Versand der
 * Benachrichtigungen (public.ist_testadresse): Mails an reservierte
 * Test-Domains kommen garantiert zurück, und eine hohe Rücklaufquote
 * gefährdet das Absenderkonto bei Brevo.
 */
async function istTestadresse(alsDienst: Client, email: string): Promise<boolean> {
  return (await rpc<boolean>(alsDienst, "ist_testadresse", { p_email: email })) === true;
}

/**
 * Ein Eintrag im Protokoll für einen Zugang, den die Verwaltung oder ein
 * Elternteil anstößt. Mit dem Token des Aufrufers: Die Datenbank nimmt den
 * Urheber selbst daraus und verlangt volle Rechte, beim Ereignis einladung
 * für ein vertretenes minderjähriges Kind auch den Vertreter. Bei einladung
 * und einladung_erneut setzt sie personen.eingeladen_am auf den Versand.
 * Geschrieben wird vor dem Versand; ohne Eintrag geht nichts raus. Gibt den
 * Fehler zurück, sonst null.
 */
async function protokollieren(
  alsAufrufer: Client,
  personId: string,
  ereignis: "einladung" | "einladung_erneut" | "passwort_zuruecksetzen",
): Promise<DbFehler | null> {
  const { error } = await alsAufrufer.rpc("zugang_protokollieren", { p_person_id: personId, p_ereignis: ereignis });
  return error ?? null;
}

/**
 * Der Versand ist nach dem Protokolleintrag gescheitert (Teil 21, S6): Die
 * Datenbank setzt personen.eingeladen_am auf den Wert vor dem Versand zurück
 * und vermerkt den Grund im Protokoll. Mit dem Token des Aufrufers, dieselben
 * Rechte wie zugang_protokollieren. Scheitert auch das, bleibt es bei einem
 * Eintrag im Log; die Meldung an den Aufrufer ist die des Versands.
 */
async function versandGescheitert(
  alsAufrufer: Client,
  personId: string,
  ereignis: "einladung" | "einladung_erneut" | "passwort_zuruecksetzen",
  eingeladenAm: string | null,
  grund: string,
): Promise<void> {
  try {
    const { error } = await alsAufrufer.rpc("zugang_versand_gescheitert", {
      p_person_id: personId,
      p_ereignis: ereignis,
      p_eingeladen_am: eingeladenAm,
      p_grund: grund,
    });
    if (error) console.error("member-login: gescheiterter Versand ließ sich nicht vermerken:", personId, error.message);
  } catch (fehler) {
    console.error("member-login: gescheiterter Versand ließ sich nicht vermerken:", personId, grundVon(fehler));
  }
}

// ---------------------------------------------------------------------------
// einladen, kind_einladen
// ---------------------------------------------------------------------------

async function einladen(alsAufrufer: Client, alsDienst: Client, personIds: string[]): Promise<Response> {
  // Der Reihe nach: Ein Fehler bei einer Person hält die anderen nicht auf.
  const ergebnisse: EinladenErgebnis[] = [];
  for (const personId of personIds) {
    ergebnisse.push({ personId, ...(await einladenEine(alsDienst, personId, alsAufrufer)) });
  }

  const alle = ergebnisse.every((e) => e.ok);
  const meldung = ergebnisse.length === 1
    ? ergebnisse[0]!.meldung
    : alle ? T.alleEingeladen : T.teilweiseEingeladen;
  return antwort(alle, meldung, 200, alle ? { ergebnisse } : { ergebnisse, teilweise: true });
}

async function kindEinladen(alsAufrufer: Client, alsDienst: Client, personId: string): Promise<Response> {
  // Mit Protokoll wie einladen: Der Vertreter darf die Einladung seines
  // Kindes festhalten (Sammel-Migration, S10).
  const r = await einladenEine(alsDienst, personId, alsAufrufer);
  return antwort(r.ok, r.meldung, r.ok ? 200 : 400);
}

/**
 * Eine Person einladen (5.2). Der Versand wird vorher mit dem Token des
 * Aufrufers protokolliert. Wirft nie.
 */
async function einladenEine(
  alsDienst: Client,
  personId: string,
  alsAufrufer: Client,
): Promise<{ ok: boolean; meldung: string }> {
  const nein = (meldung: string) => ({ ok: false, meldung });
  try {
    // 1. und 2.
    const person = await personLesen(alsDienst, personId);
    if (!person) return nein(T.personFehlt);
    const stand = await standLesen(alsDienst, personId);
    if (person.geloescht) return nein(stand?.grund ?? T.geloescht);
    if (person.auth_user_id) return nein(T.schonZugang);
    // Den Grund nennt die Datenbank (anmeldung_stand: gelöscht, gesperrt,
    // ohne Adresse). Die Sperre prüft die Function zur Sicherheit noch
    // einmal selbst: Eine gesperrte Person bekäme einen Zugang, mit dem sie
    // nichts sieht.
    if (stand?.grund) return nein(stand.grund);
    if (person.gesperrt) return nein(T.gesperrt);
    const email = (person.email ?? "").trim().toLowerCase();
    if (!email) return nein(T.ohneEmail);

    // 3.
    const fehler = await protokollieren(alsAufrufer, personId, "einladung");
    if (fehler) return nein(fehler.message);

    // 4. Scheitert der Versand, nimmt die Datenbank eingeladen_am zurück.
    const vorher = stand?.eingeladen_am ?? null;
    let konto: Konto;
    try {
      konto = await kontoAnlegen(alsDienst, email);
    } catch (fehler) {
      await versandGescheitert(alsAufrufer, personId, "einladung", vorher, grundVon(fehler));
      return nein(grundVon(fehler));
    }

    // 5. Die Datenbank prüft: gleiche Adresse, kein Konto der Theke, Person
    // ohne anderen Zugang, Konto bei keiner anderen Person.
    const { error } = await alsDienst.rpc("anmeldung_verknuepfen", {
      p_person_id: personId,
      p_auth_user_id: konto.id,
    });
    if (error) {
      const bleibt = await kontoVerwerfen(alsDienst, konto);
      await versandGescheitert(alsAufrufer, personId, "einladung", vorher, error.message);
      return nein(bleibt ? `${error.message} ${S.kontoBleibt(bleibt)}` : error.message);
    }
    return { ok: true, meldung: konto.meldung };
  } catch (fehler) {
    return nein(grundVon(fehler));
  }
}

interface Konto {
  id: string;
  /** Eben angelegt und deshalb beim Scheitern wieder zu löschen? */
  neu: boolean;
  meldung: string;
}

/**
 * Das Konto zu einer Adresse anlegen. Echte Adressen bekommen eine
 * Einladung. An Testadressen geht keine Mail: Dort entsteht das Konto still
 * und bestätigt, ohne Passwort. Gibt es zur Adresse schon ein Konto, wird es
 * übernommen; ob das erlaubt ist (kein Konto der Theke, keiner anderen
 * Person), prüft danach anmeldung_verknuepfen. Wirft, wenn kein Konto
 * zustande kommt.
 */
async function kontoAnlegen(alsDienst: Client, email: string): Promise<Konto> {
  const test = await istTestadresse(alsDienst, email);
  // Vorher nachsehen: Für ein vorhandenes, unbestätigtes Konto meldet auch
  // inviteUserByEmail Erfolg. Als neu (und beim Scheitern zu löschen) gilt nur
  // ein Konto, das es vorher nicht gab.
  const vorher = await findeBenutzer(alsDienst, email);
  const { data, error } = test
    ? await alsDienst.auth.admin.createUser({ email, email_confirm: true })
    : await alsDienst.auth.admin.inviteUserByEmail(email, { redirectTo: `${SITE_URL}/passwort-setzen` });

  if (!error && data?.user) {
    return {
      id: data.user.id,
      neu: vorher === null,
      meldung: test ? S.testadresseEingerichtet(email) : S.eingeladen(email),
    };
  }

  // Gibt es das Konto schon, aber ohne Person? Dann übernehmen statt neu
  // einzuladen; das ist der häufigste Fall beim Umzug von eBuSy.
  const vorhanden = vorher ?? await findeBenutzer(alsDienst, email);
  if (vorhanden) return { id: vorhanden, neu: false, meldung: T.zugangUebernommen };

  throw new Error(S.einladungGescheitert(error?.message ?? "unbekannt"));
}

/** Ein eben angelegtes Konto wieder löschen, ein übernommenes nicht. Gibt den Grund zurück, wenn das Löschen scheitert. */
async function kontoVerwerfen(alsDienst: Client, konto: Konto): Promise<string | null> {
  if (!konto.neu) return null;
  const { error } = await alsDienst.auth.admin.deleteUser(konto.id);
  if (!error) return null;
  console.error("member-login: Konto ließ sich nicht wieder löschen:", konto.id, error.message);
  return error.message;
}

// ---------------------------------------------------------------------------
// einladung_erneut, passwort_zuruecksetzen
// ---------------------------------------------------------------------------

async function erneutOderZuruecksetzen(
  alsAufrufer: Client,
  alsDienst: Client,
  aktion: "einladung_erneut" | "passwort_zuruecksetzen",
  personId: string,
): Promise<Response> {
  const person = await personLesen(alsDienst, personId);
  if (!person) return antwort(false, T.personFehlt, 404);
  if (person.geloescht) return antwort(false, T.geloescht, 400);
  if (person.gesperrt) return antwort(false, T.gesperrt, 400);
  if (!person.auth_user_id || !person.email) return antwort(false, T.keinZugang, 400);
  if (await istTestadresse(alsDienst, person.email)) return antwort(false, T.testadresse, 400);

  const redirectTo = `${SITE_URL}/passwort-setzen`;

  if (aktion === "passwort_zuruecksetzen") {
    const fehler = await protokollieren(alsAufrufer, person.id, aktion);
    if (fehler) return dbFehler(fehler);
    const { error } = await alsDienst.auth.resetPasswordForEmail(person.email, { redirectTo });
    if (error) {
      await versandGescheitert(alsAufrufer, person.id, aktion, null, error.message);
      return antwort(false, error.message, 400);
    }
    return antwort(true, S.zuruecksetzenVerschickt(person.email));
  }

  // Nur, solange das Onboarding offen ist. Danach ist das ein gewöhnliches
  // Konto, und für ein vergessenes Passwort gibt es „Passwort zurücksetzen“.
  // Gelesen mit dem Token des Aufrufers: Die Policy personen_lesen lässt
  // volle Rechte lesen, der Dienstschlüssel liest keine Tabelle.
  const { data: zeile, error: leseFehler } = await alsAufrufer
    .from("personen")
    .select("onboarding_abgeschlossen_am, eingeladen_am")
    .eq("id", person.id)
    .maybeSingle();
  if (leseFehler) return dbFehler(leseFehler);
  const gelesen = zeile as { onboarding_abgeschlossen_am: string | null; eingeladen_am?: string | null } | null;
  if (gelesen?.onboarding_abgeschlossen_am) {
    return antwort(false, T.kontoEingerichtet, 400);
  }
  // Der letzte Versand vor diesem; scheitert der neue, gilt wieder er.
  const vorher = gelesen?.eingeladen_am ?? null;

  const { data: konto, error: kontoFehler } = await alsDienst.auth.admin.getUserById(person.auth_user_id);
  if (kontoFehler || !konto?.user) return antwort(false, kontoFehler?.message ?? T.kontoFehlt, 400);

  const fehler = await protokollieren(alsAufrufer, person.id, aktion);
  if (fehler) return dbFehler(fehler);

  // Das Konto bleibt, wie es ist:
  //  - Unbestätigt (Link nie geöffnet): inviteUserByEmail schickt für das
  //    bestehende Konto eine neue Einladung. Der alte Link verfällt.
  //  - Bestätigt, aber nicht fertig: Eine zweite Einladung lehnt Supabase ab
  //    („already been registered“). Dann ein Recovery-Link auf dieselbe Seite.
  // personen.eingeladen_am setzt zugang_protokollieren oben auf jetzt: Dort
  // steht der letzte Versand, die Frist der Einladung läuft ab hier.
  const { error } = konto.user.email_confirmed_at
    ? await alsDienst.auth.resetPasswordForEmail(person.email, { redirectTo })
    : await alsDienst.auth.admin.inviteUserByEmail(person.email, { redirectTo });
  if (error) {
    await versandGescheitert(alsAufrufer, person.id, aktion, vorher, error.message);
    return antwort(false, error.message, 400);
  }
  return antwort(true, S.einladungErneut(person.email));
}

// ---------------------------------------------------------------------------
// email_aendern
// ---------------------------------------------------------------------------

async function emailAendern(alsAufrufer: Client, alsDienst: Client, personId: string, neu: string): Promise<Response> {
  const person = await personLesen(alsDienst, personId);
  if (!person) return antwort(false, T.personFehlt, 404);
  if (neu === (person.email ?? "").toLowerCase()) return antwort(true, T.emailUnveraendert);

  // Erst die Datenbank: Dort sitzen Rechte, Format und Eindeutigkeit. Was sie
  // ablehnt, erreicht auth gar nicht.
  const { error: dbError } = await alsAufrufer.rpc("person_aendern_verwaltung", {
    p_person_id: person.id,
    p_aenderung: { email: neu },
  });
  if (dbError) return dbFehler(dbError);

  if (person.auth_user_id) {
    // Der Auslöser personen_email_uebernehmen auf auth.users schreibt dabei
    // dieselbe Adresse noch einmal in personen; er ändert nichts, weil sie
    // dort schon steht.
    const { error } = await alsDienst.auth.admin.updateUserById(person.auth_user_id, {
      email: neu,
      email_confirm: true,
    });
    if (error) {
      // Zurück auf die alte Adresse, damit Person und Anmeldung nicht
      // auseinanderlaufen.
      const { error: zurueck } = await alsAufrufer.rpc("person_aendern_verwaltung", {
        p_person_id: person.id,
        p_aenderung: { email: person.email },
      });
      if (zurueck) {
        return antwort(false, S.emailAuseinander(error.message, zurueck.message), 400, { teilweise: true });
      }
      return antwort(false, S.emailAuthGescheitert(error.message), 400);
    }
  }

  // Eine Person ohne Zugang bekommt nur die Änderung in der Datenbank.
  const gespeichert = person.auth_user_id ? T.emailGespeichertMitZugang : T.emailGespeichert;

  // Die alte Adresse erfährt davon. Die Änderung ist da schon durch; scheitert
  // nur der Hinweis, sagt die Meldung genau das.
  const hinweis = await hinweisAnAlteAdresse(alsDienst, person);
  if (hinweis === null) return antwort(true, gespeichert);
  return antwort(true, `${gespeichert} ${hinweis}`, 200, { teilweise: true, hinweis });
}

/**
 * Der Hinweis an die bisherige Adresse, dass sie nicht mehr gilt. Gibt null
 * zurück, wenn er rausging oder nicht nötig war, sonst den Satz für die
 * Meldung. Wirft nie: Die Adresse ist da schon geändert.
 */
async function hinweisAnAlteAdresse(alsDienst: Client, person: PersonFuerAnmeldung): Promise<string | null> {
  const alt = (person.email ?? "").trim();
  if (!alt) return null;

  try {
    if (await istTestadresse(alsDienst, alt)) return null;

    if (!BREVO_API_KEY) {
      // Trockenlauf wie in notification-mails: Lokal geht nichts raus.
      console.warn(`Trockenlauf: Hinweis zur geänderten Adresse an ${alt}`);
      return T.hinweisNichtEingerichtet;
    }

    await beiBrevoSenden(fetch, BREVO_API_KEY, [{
      to: alt,
      subject: ADRESSHINWEIS_BETREFF,
      html: adresshinweisHtml(person.name, SITE_URL),
      text: adresshinweisText(person.name, SITE_URL),
    }], MAIL_FROM);
    return null;
  } catch (fehler) {
    console.error("Hinweis an die alte Adresse gescheitert:", grundVon(fehler));
    return S.hinweisGescheitert(alt);
  }
}

// ---------------------------------------------------------------------------
// stand
// ---------------------------------------------------------------------------

/** Stand der Anmeldung je Person aus anmeldung_stand. Kein Aufruf der Admin-API. */
async function stand(alsDienst: Client, personIds: string[]): Promise<Response> {
  const ergebnis: Record<string, AnmeldungStand> = {};
  await Promise.all(personIds.map(async (id) => {
    const z = await standLesen(alsDienst, id);
    if (!z) return;
    // email und volle_rechte aus der RPC gehen bewusst nicht mit.
    ergebnis[id] = {
      hat_zugang: z.hat_zugang === true,
      eingeladen_am: z.eingeladen_am ?? null,
      letzte_anmeldung: z.letzte_anmeldung ?? null,
      gesperrt: Boolean(z.gesperrt_am),
      grund: z.grund ?? null,
    };
  }));
  return antwort(true, T.standGeliefert, 200, { stand: ergebnis });
}

// ---------------------------------------------------------------------------
// Theke
// ---------------------------------------------------------------------------

/**
 * Ein Konto für ein Thekengerät. Das Passwort wählt der Vorstand; es steht
 * in keiner Antwort und in keinem Log. Gibt es zur Adresse schon ein Konto,
 * wird nichts übernommen.
 */
async function thekeAnlegen(
  alsAufrufer: Client,
  alsDienst: Client,
  email: string,
  passwort: string,
  name: string,
  ort: string | null,
): Promise<Response> {
  const zuKurz = thekePasswortPruefen(passwort);
  if (zuKurz) return antwort(false, zuKurz, 400);

  const { data, error } = await alsDienst.auth.admin.createUser({ email, password: passwort, email_confirm: true });
  if (error || !data?.user) {
    if (await findeBenutzer(alsDienst, email)) return antwort(false, T.thekeKontoVorhanden, 400);
    return antwort(false, error?.message ?? T.thekeKontoVorhanden, 400);
  }
  const konto: Konto = { id: data.user.id, neu: true, meldung: "" };

  // Mit dem Token des Aufrufers: Die RPC verlangt volle Rechte und trägt den
  // Anleger ein.
  const { data: id, error: geraetFehler } = await alsAufrufer.rpc("kiosk_geraet_anlegen", {
    p_anmeldung: konto.id,
    p_name: name,
    p_ort: ort,
  });
  if (geraetFehler || typeof id !== "string") {
    const bleibt = await kontoVerwerfen(alsDienst, konto);
    const fehler: DbFehler = geraetFehler ?? { message: T.thekeGeraetFehlt };
    return bleibt
      ? antwort(false, `${fehler.message} ${S.kontoBleibt(bleibt)}`, 400, {
        code: fehler.code, details: fehler.details, teilweise: true,
      })
      : dbFehler(fehler);
  }
  return antwort(true, S.thekeAngelegt(name), 200, { id });
}

async function thekePasswort(alsAufrufer: Client, alsDienst: Client, geraetId: string, passwort: string): Promise<Response> {
  const zuKurz = thekePasswortPruefen(passwort);
  if (zuKurz) return antwort(false, zuKurz, 400);

  // Mit dem Token des Aufrufers: Die Policy kiosk_geraete_lesen lässt volle
  // Rechte lesen, der Dienstschlüssel liest keine Tabelle.
  const { data: zeile, error } = await alsAufrufer
    .from("kiosk_geraete")
    .select("anmeldung_id")
    .eq("id", geraetId)
    .maybeSingle();
  if (error) return dbFehler(error);
  const anmeldung = (zeile as { anmeldung_id: string | null } | null)?.anmeldung_id;
  if (!anmeldung) return antwort(false, T.thekeGeraetFehlt, 404);

  const { error: authError } = await alsDienst.auth.admin.updateUserById(anmeldung, { password: passwort });
  if (authError) return antwort(false, authError.message, 400);
  return antwort(true, T.thekePasswortGesetzt);
}

// ---------------------------------------------------------------------------
// Hilfen
// ---------------------------------------------------------------------------

/**
 * Ein Konto über seine E-Mail-Adresse finden. Die Admin-API hat keinen
 * direkten Filter dafür; sie liefert Seiten. Bei dreihundert Personen reichen
 * wenige davon, und der Aufruf passiert nur, wenn das Anlegen scheitert.
 */
async function findeBenutzer(alsDienst: Client, email: string): Promise<string | null> {
  const gesucht = email.trim().toLowerCase();
  for (let seite = 1; seite <= 20; seite++) {
    const { data, error } = await alsDienst.auth.admin.listUsers({ page: seite, perPage: 200 });
    if (error || !data?.users?.length) return null;
    const treffer = data.users.find((u) => (u.email ?? "").toLowerCase() === gesucht);
    if (treffer) return treffer.id;
    if (data.users.length < 200) return null;
  }
  return null;
}
