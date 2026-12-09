/**
 * Der Vertrag zwischen Client und der Edge Function member-login
 * (Anmeldedienst, Teil 14, Abschnitte 3.1 und 5).
 *
 * Die Datei hat bewusst keine Importe: Neben der Function liegt ein Symlink
 * hierher (wie bei mailvorlage.ts), und Deno lädt sie dort ohne den Rest des
 * Kerns. Die Function prüft jede Anfrage mit genau dieser anfrageLesen, und
 * die festen Sätze stehen hier, damit Vitest und die Deno-Tests denselben
 * Wortlaut prüfen.
 *
 * Was der Anmeldedienst nicht mehr tut, macht der Client direkt über die
 * RPCs: Personen anlegen (person_anlegen), Anträge annehmen
 * (antragsperson_annehmen), sperren (person_sperren), Konten löschen
 * (konto_loeschen, konto_loeschen_verwaltung). Die Function lädt nur noch
 * ein, setzt Passwörter zurück, ändert die Adresse in auth, legt Konten für
 * die Theke an und liefert den Stand der Anmeldung.
 */

export const ANMELDEDIENST_AKTIONEN = [
  "einladen",
  "kind_einladen",
  "einladung_erneut",
  "passwort_zuruecksetzen",
  "email_aendern",
  "stand",
  "theke_anlegen",
  "theke_passwort",
] as const;

export type AnmeldedienstAktion = (typeof ANMELDEDIENST_AKTIONEN)[number];

/** So viele Personen lädt ein Aufruf von `einladen` höchstens ein. */
export const EINLADEN_HOECHSTENS = 20;

/** Für so viele Personen liefert ein Aufruf von `stand` höchstens den Stand. */
export const STAND_HOECHSTENS = 200;

/** Mindestlänge des Passworts eines Thekengeräts. */
export const THEKE_PASSWORT_MIN = 12;

export type AnmeldedienstAnfrage =
  /** Volle Rechte. Personen ohne Zugang einladen, etwa nach person_anlegen oder antragsperson_annehmen. */
  | { aktion: "einladen"; personIds: string[] }
  /** Der Vertreter, nach kind_zugang_vorbereiten: dem Kind einen Zugang geben. */
  | { aktion: "kind_einladen"; personId: string }
  /** Volle Rechte. Neuer Link, solange das Onboarding offen ist. */
  | { aktion: "einladung_erneut"; personId: string }
  /** Volle Rechte. Link zum Zurücksetzen des Passworts. */
  | { aktion: "passwort_zuruecksetzen"; personId: string }
  /** Volle Rechte. Neue Adresse in der Datenbank und in auth. */
  | { aktion: "email_aendern"; personId: string; email: string }
  /** Volle Rechte. Stand der Anmeldung je Person, ersetzt einladung_status. */
  | { aktion: "stand"; personIds: string[] }
  /** Volle Rechte. Konto anlegen und zum Thekengerät machen; das Passwort wählt der Vorstand. */
  | { aktion: "theke_anlegen"; email: string; passwort: string; name: string; ort: string | null }
  /** Volle Rechte. Neues Passwort für das Konto eines Thekengeräts. */
  | { aktion: "theke_passwort"; geraetId: string; passwort: string };

/** Ergebnis je Person bei `einladen`. */
export interface EinladenErgebnis {
  personId: string;
  ok: boolean;
  meldung: string;
}

/**
 * Stand der Anmeldung einer Person (aus anmeldung_stand). `email` und
 * `volle_rechte` aus der RPC gehen nicht mit.
 */
export interface AnmeldungStand {
  hat_zugang: boolean;
  /** Erster Versand einer Einladung (personen.eingeladen_am), nicht der letzte. */
  eingeladen_am: string | null;
  letzte_anmeldung: string | null;
  gesperrt: boolean;
  /** Warum die Person keinen Zugang bekommen kann, sonst null. */
  grund: string | null;
}

export interface AnmeldedienstAntwort {
  ok: boolean;
  meldung: string;
  /** Code einer RPC, die mit dem Token des Aufrufers lief (für translateDbError). */
  code?: string;
  details?: string | null;
  /** Ein Teil ist geschehen, ein Teil nicht; `meldung` sagt, welcher. */
  teilweise?: boolean;
  /** `email_aendern`: der Satz, wenn der Hinweis an die alte Adresse nicht rausging. */
  hinweis?: string;
  /** `einladen`: je Person das Ergebnis. */
  ergebnisse?: EinladenErgebnis[];
  /** `stand`: je Kennung der Person. Personen, die es nicht gibt, fehlen. */
  stand?: Record<string, AnmeldungStand>;
  /** `theke_anlegen`: die Id des Geräts. */
  id?: string;
}

/** Die festen Sätze der Function. Sätze mit Einsetzung stehen als Funktion darunter. */
export const ANMELDEDIENST_TEXT = {
  nurPost: "Nur POST.",
  nichtAngemeldet: "Nicht angemeldet.",
  unvollstaendig: "Die Anfrage ist unvollständig.",
  unbekannteAktion: "Unbekannte Aktion.",
  keineVollenRechte: "Zugänge verwaltet der Vorstand oder ein App Admin.",
  nurVertretenesKind: "Das geht nur für ein Kind, das du vertrittst.",
  personFehlt: "Diese Person gibt es nicht.",
  schonZugang: "Diese Person hat schon einen Zugang. Für einen neuen Link gibt es „Einladung erneut senden“.",
  keinZugang: "Diese Person hat keinen Zugang.",
  gesperrt: "Diese Person ist gesperrt.",
  /** Wortgleich mit anmeldung_stand.grund für gelöschte Personen. */
  geloescht: "Gelöschte Konten bekommen keinen Zugang.",
  /** Wortgleich mit anmeldung_stand.grund für Personen ohne Adresse. */
  ohneEmail: "Ohne E-Mail-Adresse gibt es keinen Zugang.",
  testadresse:
    "Das ist eine Testadresse (z. B. @example.org) – dorthin wird keine Mail verschickt. " +
    "Bitte zuerst eine echte E-Mail-Adresse bei der Person eintragen.",
  kontoEingerichtet:
    "Diese Person hat ihr Konto schon eingerichtet. Für ein neues Passwort gibt es „Passwort zurücksetzen lassen“.",
  kontoFehlt: "Den Zugang gibt es nicht mehr.",
  zugangUebernommen: "Zu dieser Adresse gab es bereits einen Zugang – er ist jetzt mit der Person verbunden.",
  emailUnveraendert: "Die E-Mail-Adresse ist unverändert.",
  emailGespeichert: "E-Mail-Adresse gespeichert.",
  emailGespeichertMitZugang: "E-Mail-Adresse gespeichert, auch für die Anmeldung.",
  hinweisNichtEingerichtet:
    "Der Hinweis an die alte Adresse ging nicht raus: Der Mailversand ist nicht eingerichtet.",
  alleEingeladen: "Alle Einladungen sind raus.",
  teilweiseEingeladen: "Nicht alle Einladungen gingen raus. Die Liste nennt, woran es lag.",
  standGeliefert: "Erledigt.",
  thekePasswortKurz: `Das Passwort der Theke braucht mindestens ${THEKE_PASSWORT_MIN} Zeichen.`,
  thekeKontoVorhanden: "Zu dieser Adresse gibt es schon ein Konto.",
  thekeGeraetFehlt: "Dieses Thekengerät gibt es nicht.",
  thekePasswortGesetzt: "Das neue Passwort der Theke gilt ab sofort.",
} as const;

/** Sätze mit Einsetzung. */
export const anmeldedienstSatz = {
  eingeladen: (email: string) => `Einladung an ${email} verschickt.`,
  testadresseEingerichtet: (email: string) =>
    `Zugang für ${email} eingerichtet. Das ist eine Testadresse, deshalb ging keine Einladung raus.`,
  einladungGescheitert: (grund: string) => `Die Einladung konnte nicht verschickt werden: ${grund}`,
  zuruecksetzenVerschickt: (email: string) => `Der Link zum Zurücksetzen ging an ${email}.`,
  einladungErneut: (email: string) =>
    `Ein neuer Einladungslink ging an ${email}. Der bisherige Link gilt nicht mehr.`,
  emailAuthGescheitert: (grund: string) =>
    `Die Adresse ließ sich in der Anmeldung nicht ändern, deshalb bleibt die alte: ${grund}`,
  emailAuseinander: (grund: string, zurueck: string) =>
    "Die neue Adresse steht jetzt bei der Person, die Anmeldung läuft aber weiter über die alte. " +
    `Bitte die Adresse noch einmal speichern. (${grund}; ${zurueck})`,
  hinweisGescheitert: (alt: string) =>
    `Der Hinweis an die alte Adresse ${alt} ließ sich nicht verschicken. Bitte die Person selbst informieren.`,
  thekeAngelegt: (name: string) => `Das Thekengerät „${name}“ ist angelegt.`,
  /** Hängt an die Meldung, wenn ein eben angelegtes Konto nach einem Fehler nicht wieder verschwand. */
  kontoBleibt: (grund: string) => `Das eben angelegte Konto ließ sich nicht wieder löschen: ${grund}`,
} as const;

export type AnfrageGelesen = { ok: true; anfrage: AnmeldedienstAnfrage } | { ok: false; meldung: string };

const UUID = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;

/** Sieht der Wert aus wie eine UUID? */
export function istKennung(wert: unknown): wert is string {
  return typeof wert === "string" && UUID.test(wert);
}

function kennungen(wert: unknown, min: number, max: number): string[] | null {
  if (!Array.isArray(wert) || !wert.every(istKennung)) return null;
  const ohneDoppel = [...new Set(wert.map((k) => k.toLowerCase()))];
  return ohneDoppel.length >= min && ohneDoppel.length <= max ? ohneDoppel : null;
}

/** Ein nicht leerer Text, getrimmt; sonst null. */
function pflichttext(wert: unknown): string | null {
  return typeof wert === "string" && wert.trim() !== "" ? wert.trim() : null;
}

/**
 * Prüft Aktion und Pflichtfelder einer Anfrage an member-login. Wirft nie.
 * Kennungen müssen wie eine UUID aussehen, doppelte fallen weg. Die Antwort
 * enthält nur die Felder der Aktion, alles andere im Körper fällt weg.
 * Ob ein Passwort lang genug ist, prüft thekePasswortPruefen.
 */
export function anfrageLesen(json: unknown): AnfrageGelesen {
  const unvollstaendig: AnfrageGelesen = { ok: false, meldung: ANMELDEDIENST_TEXT.unvollstaendig };
  if (typeof json !== "object" || json === null || Array.isArray(json)) return unvollstaendig;
  const o = json as Record<string, unknown>;
  if (typeof o.aktion !== "string" || o.aktion === "") return unvollstaendig;
  if (!(ANMELDEDIENST_AKTIONEN as readonly string[]).includes(o.aktion)) {
    return { ok: false, meldung: ANMELDEDIENST_TEXT.unbekannteAktion };
  }
  const aktion = o.aktion as AnmeldedienstAktion;

  switch (aktion) {
    case "einladen":
    case "stand": {
      const ids = kennungen(o.personIds, aktion === "einladen" ? 1 : 0,
        aktion === "einladen" ? EINLADEN_HOECHSTENS : STAND_HOECHSTENS);
      return ids ? { ok: true, anfrage: { aktion, personIds: ids } } : unvollstaendig;
    }
    case "kind_einladen":
    case "einladung_erneut":
    case "passwort_zuruecksetzen":
      return istKennung(o.personId)
        ? { ok: true, anfrage: { aktion, personId: o.personId.toLowerCase() } }
        : unvollstaendig;
    case "email_aendern": {
      const email = pflichttext(o.email);
      return istKennung(o.personId) && email
        ? { ok: true, anfrage: { aktion, personId: o.personId.toLowerCase(), email: email.toLowerCase() } }
        : unvollstaendig;
    }
    case "theke_anlegen": {
      const email = pflichttext(o.email);
      const name = pflichttext(o.name);
      const ortGueltig = o.ort === undefined || o.ort === null || typeof o.ort === "string";
      if (!email || !name || typeof o.passwort !== "string" || o.passwort === "" || !ortGueltig) {
        return unvollstaendig;
      }
      const ort = typeof o.ort === "string" && o.ort.trim() !== "" ? o.ort.trim() : null;
      return { ok: true, anfrage: { aktion, email: email.toLowerCase(), passwort: o.passwort, name, ort } };
    }
    case "theke_passwort":
      return istKennung(o.geraetId) && typeof o.passwort === "string" && o.passwort !== ""
        ? { ok: true, anfrage: { aktion, geraetId: o.geraetId.toLowerCase(), passwort: o.passwort } }
        : unvollstaendig;
  }
}

/** Der Satz, wenn das Passwort eines Thekengeräts zu kurz ist, sonst null. */
export function thekePasswortPruefen(passwort: string): string | null {
  return [...passwort].length >= THEKE_PASSWORT_MIN ? null : ANMELDEDIENST_TEXT.thekePasswortKurz;
}
