/**
 * Der Text einer Push-Nachricht und die Daten, die die App beim Tippen liest.
 *
 * Wie die Mailvorlage hier und nicht neben der Edge Function, damit er
 * testbar ist. Neben supabase/functions/notification-pushes liegt ein
 * Symlink hierher. Keine Importe: die Function läuft in Deno.
 *
 * Wer welchen Push bekommt, hat die Datenbank schon entschieden
 * (pushes_abholen, private.push_zustellbar). Hier wird nur beschriftet.
 */

/** Ein Eintrag aus pushes_abholen.eintraege. Felder heißen wie in der Datenbank. */
export interface PushPosten {
  art: string;
  gruppe: string;
  titel: string;
  text: string;
  angelegt_am?: string;
  betrifft_name?: string | null;
  /** Der Vorname dazu; davor im Titel, wenn gesetzt */
  betrifft_vorname?: string | null;
  veranstaltung_id?: string | null;
  belegung_id?: string | null;
}

export interface PushMeldung {
  titel: string;
  text: string;
  /** Pfad in der App, den ein Tippen auf die Nachricht öffnet */
  ziel: string;
}

function textOderLeer(wert: unknown): string {
  return typeof wert === "string" ? wert : "";
}

function textOderNull(wert: unknown): string | null {
  return typeof wert === "string" ? wert : null;
}

/** Liest pushes_abholen.eintraege. Wirft nie; Fehlendes wird "" oder null. */
export function pushPostenLesen(json: unknown): PushPosten[] {
  if (!Array.isArray(json)) return [];
  return json.map((e) => {
    const o = (typeof e === "object" && e !== null && !Array.isArray(e) ? e : {}) as Record<string, unknown>;
    return {
      art: textOderLeer(o.art),
      gruppe: textOderLeer(o.gruppe),
      titel: textOderLeer(o.titel),
      text: textOderLeer(o.text),
      angelegt_am: textOderLeer(o.angelegt_am),
      betrifft_name: textOderNull(o.betrifft_name),
      betrifft_vorname: textOderNull(o.betrifft_vorname),
      veranstaltung_id: textOderNull(o.veranstaltung_id),
      belegung_id: textOderNull(o.belegung_id),
    };
  });
}

export type PushGruppe = "buchung" | "veranstaltung" | "geld" | "mitgliedschaft" | "verwaltung";

/** Sammeltitel, wenn alle Einträge aus einer Gruppe sind. */
export const PUSH_SAMMELTITEL: Record<PushGruppe, (n: number) => string> = {
  buchung: (n) => `${n} Änderungen an deinen Buchungen`,
  veranstaltung: (n) => `${n} Neuigkeiten zu Veranstaltungen`,
  geld: (n) => `${n} Neuigkeiten zu deinem Konto`,
  mitgliedschaft: (n) => `${n} Neuigkeiten zu deiner Mitgliedschaft`,
  verwaltung: (n) => `${n} Aufgaben in der Verwaltung`,
};

/**
 * Der Titel mit dem Namen der betroffenen Person davor, wie
 * benachrichtigungTitel: der Vorname, sonst der volle Name.
 */
export function pushTitel(p: { titel: string; betrifft_name?: string | null; betrifft_vorname?: string | null }): string {
  const name = p.betrifft_vorname?.trim() || p.betrifft_name?.trim();
  return name ? `${name}: ${p.titel}` : p.titel;
}

/** Der eine Wert, den alle Einträge teilen, sonst null. Leere Werte zählen nicht als Wert. */
function gemeinsam(werte: (string | null | undefined)[]): string | null {
  const menge = new Set(werte.map((w) => w ?? ""));
  const [w] = [...menge];
  return werte.length > 0 && menge.size === 1 && w ? w : null;
}

/**
 * Aus mehreren Posten wird eine Meldung.
 *
 * Eine Serienanlage mit sechzig Terminen erzeugt sechzig Benachrichtigungen in
 * Sekunden. Als sechzig Tonsignale wäre das ein Grund, Push abzuschalten.
 * Der Sammeltitel sagt, worum es geht - "Änderungen an deinen Buchungen"
 * stimmt nicht, sobald eine Veranstaltung dabei ist.
 */
export function pushMeldung(items: PushPosten[]): PushMeldung {
  const ziel = pushZiel(items);
  if (items.length === 1) {
    const eins = items[0]!;
    return { titel: pushTitel(eins), text: eins.text, ziel };
  }

  const gruppe = gemeinsam(items.map((i) => i.gruppe));
  const sammel = gruppe && Object.hasOwn(PUSH_SAMMELTITEL, gruppe) ? PUSH_SAMMELTITEL[gruppe as PushGruppe] : null;
  return {
    titel: sammel ? sammel(items.length) : `${items.length} Neuigkeiten vom TC Muckensturm`,
    text: items.map(pushTitel).join(" · "),
    ziel,
  };
}

/** Geht es um genau eine Veranstaltung, öffnet das Tippen sie; sonst die Nachrichten. */
export function pushZiel(items: PushPosten[]): string {
  const id = gemeinsam(items.map((i) => i.veranstaltung_id));
  return id ? `/verein/veranstaltung/${id}` : "/nachrichten";
}

/**
 * Was die App beim Tippen braucht: immer das Ziel, dazu Art, Gruppe,
 * Veranstaltung und Belegung, wenn alle Einträge denselben Wert haben. Nur
 * Zeichenketten, weil FCM in data nichts anderes nimmt.
 */
export function pushDaten(items: PushPosten[], ziel: string = pushZiel(items)): Record<string, string> {
  const d: Record<string, string> = { ziel };
  const art = gemeinsam(items.map((i) => i.art));
  if (art) d.art = art;
  const gruppe = gemeinsam(items.map((i) => i.gruppe));
  if (gruppe) d.gruppe = gruppe;
  const veranstaltung = gemeinsam(items.map((i) => i.veranstaltung_id));
  if (veranstaltung) d.veranstaltung_id = veranstaltung;
  const belegung = gemeinsam(items.map((i) => i.belegung_id));
  if (belegung) d.belegung_id = belegung;
  return d;
}
