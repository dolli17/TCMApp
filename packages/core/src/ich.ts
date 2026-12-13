/**
 * Wer bin ich, und fuer wen handle ich?
 *
 * public.ich() liefert in einem Aufruf, was Web und App nach der Anmeldung
 * brauchen: Zugang und Grund (zugang.ts), Rollen und volle Rechte, ob die
 * Person Mitglied ist, offene Schritte (Onboarding, Mandat) und die Personen
 * im Umschalter. Es ersetzt mein_zugang und am_i_admin.
 *
 * Der Umschalter: Die Datenbank liest aus dem Kopf x-tcm-person, fuer wen
 * gehandelt wird (private.betroffene_person). Erlaubt sind die eigene Person
 * und Personen mit art = vertretung. Fuer Personen mit art = zahler darf man
 * nicht handeln; man sieht nur ihre Abrechnung. Nennt der Kopf eine andere
 * Person, lehnt die Datenbank ab (istHandelnAbgelehnt in errors.ts).
 *
 * Welcher Kopf zu welchem Aufruf gehoert:
 *
 *   abrechnungKopf  alles, was private.abrechnung_fuer liest: heute
 *                   mein_beitrag und meine_forderungen. Dort darf der Kopf
 *                   auch eine Person mit art = zahler nennen.
 *   handelnKopf     alle anderen Aufrufe (private.betroffene_person). Eine
 *                   Person mit art = zahler bekommt dort keinen Kopf, sonst
 *                   lehnte die Datenbank ab.
 */

export type HandelnArt = "selbst" | "vertretung" | "zahler";

/** Eine Person im Umschalter. Unbekannte Werte von art bleiben als Text stehen. */
export interface IchPerson {
  id: string;
  vorname: string;
  nachname: string;
  minderjaehrig: boolean;
  mitglied: boolean;
  art: HandelnArt | string;
  onboarding_offen: boolean;
}

/** Antwort von public.ich(). */
export interface Ich {
  zugang: boolean;
  grund: string | null;
  theke: boolean;
  person: { id: string; vorname: string; nachname: string } | null;
  rollen: string[];
  volle_rechte: boolean;
  mitglied: boolean;
  onboarding_offen: boolean;
  /** Fehlt in der Antwort ohne Person; dann false. */
  braucht_mandat: boolean;
  /** Fehlt in der Antwort ohne Person; dann false. */
  hat_mandat: boolean;
  personen: IchPerson[];
}

type Objekt = Record<string, unknown>;

function istObjekt(wert: unknown): wert is Objekt {
  return typeof wert === "object" && wert !== null && !Array.isArray(wert);
}

function text(wert: unknown): string {
  return typeof wert === "string" ? wert : "";
}

function textOderNull(wert: unknown): string | null {
  return typeof wert === "string" ? wert : null;
}

function wahr(wert: unknown): boolean {
  return wert === true;
}

function liste(wert: unknown): unknown[] {
  return Array.isArray(wert) ? wert : [];
}

function personLesen(json: unknown): IchPerson {
  const o = istObjekt(json) ? json : {};
  return {
    id: text(o.id),
    vorname: text(o.vorname),
    nachname: text(o.nachname),
    minderjaehrig: wahr(o.minderjaehrig),
    mitglied: wahr(o.mitglied),
    art: text(o.art),
    onboarding_offen: wahr(o.onboarding_offen),
  };
}

/** Liest die Antwort von ich(). Wirft nie; Fehlendes bekommt die Vorgabe. */
export function ichLesen(json: unknown): Ich {
  const o = istObjekt(json) ? json : {};
  const p = istObjekt(o.person) ? o.person : null;
  return {
    zugang: wahr(o.zugang),
    grund: textOderNull(o.grund),
    theke: wahr(o.theke),
    person: p ? { id: text(p.id), vorname: text(p.vorname), nachname: text(p.nachname) } : null,
    rollen: liste(o.rollen).filter((r): r is string => typeof r === "string"),
    volle_rechte: wahr(o.volle_rechte),
    mitglied: wahr(o.mitglied),
    onboarding_offen: wahr(o.onboarding_offen),
    braucht_mandat: wahr(o.braucht_mandat),
    hat_mandat: wahr(o.hat_mandat),
    personen: liste(o.personen).filter(istObjekt).map(personLesen),
  };
}

/** Name des Kopfs, aus dem die Datenbank liest, fuer wen gehandelt wird. */
export const HANDELN_KOPF = "x-tcm-person";

/** Die eigene Person aus der Liste, sonst null (Theke, kein Zugang). */
function eigenePerson(ich: Ich): IchPerson | null {
  if (!ich.person) return null;
  const id = ich.person.id;
  return ich.personen.find((p) => p.id === id && p.art === "selbst") ?? ich.personen.find((p) => p.id === id) ?? null;
}

/** Fuer wen die Person im Umschalter handeln kann: sie selbst zuerst, dann die Vertretenen. */
export function handelbarePersonen(ich: Ich): IchPerson[] {
  const selbst = eigenePerson(ich);
  if (!selbst) return [];
  return [selbst, ...ich.personen.filter((p) => p.art === "vertretung" && p.id !== selbst.id)];
}

/** Personen, deren Abrechnung man als Zahler sieht, ohne fuer sie zu handeln. */
export function zahlerPersonen(ich: Ich): IchPerson[] {
  return ich.personen.filter((p) => p.art === "zahler");
}

/**
 * Wessen Abrechnung man sehen kann: die eigene Person zuerst, dann die
 * Vertretenen, dann die Personen mit art = zahler. Jede Person nur einmal.
 */
export function abrechnungsPersonen(ich: Ich): IchPerson[] {
  const handelbar = handelbarePersonen(ich);
  if (handelbar.length === 0) return [];
  const gesehen = new Set(handelbar.map((p) => p.id));
  const zahler = zahlerPersonen(ich).filter((p) => {
    if (gesehen.has(p.id)) return false;
    gesehen.add(p.id);
    return true;
  });
  return [...handelbar, ...zahler];
}

/** Die gewaehlte Person, wenn sie erlaubt ist, sonst die eigene. Nie eine fremde. */
export function gewaehltePerson(ich: Ich, personId: string | null | undefined): IchPerson | null {
  const erlaubt = handelbarePersonen(ich);
  return erlaubt.find((p) => p.id === personId) ?? erlaubt[0] ?? null;
}

/**
 * Kopfzeilen fuer einen Aufruf, der fuer die gewaehlte Person handelt: leer
 * fuer die eigene Person, sonst der Kopf. Nur fuer handelbare Personen; fuer
 * die Abrechnung gilt abrechnungKopf.
 */
export function handelnKopf(ich: Ich, personId: string | null | undefined): Record<string, string> {
  const selbst = eigenePerson(ich);
  const gewaehlt = handelbarePersonen(ich).find((p) => p.id === personId);
  if (!gewaehlt || !selbst || gewaehlt.id === selbst.id) return {};
  return { [HANDELN_KOPF]: gewaehlt.id };
}

/**
 * Kopfzeilen fuer Aufrufe, die private.abrechnung_fuer lesen (mein_beitrag,
 * meine_forderungen): der Kopf fuer eine Person aus abrechnungsPersonen, die
 * nicht die eigene ist, sonst leer.
 */
export function abrechnungKopf(ich: Ich, personId: string | null | undefined): Record<string, string> {
  const selbst = eigenePerson(ich);
  const gewaehlt = abrechnungsPersonen(ich).find((p) => p.id === personId);
  if (!gewaehlt || !selbst || gewaehlt.id === selbst.id) return {};
  return { [HANDELN_KOPF]: gewaehlt.id };
}

/** Beschriftung im Umschalter: "Vorname Nachname", bei der eigenen Person "Ich (Vorname)". */
export function umschalterText(ich: Ich, person: IchPerson): string {
  if (ich.person && person.id === ich.person.id) return `Ich (${person.vorname})`;
  return `${person.vorname} ${person.nachname}`.trim();
}

/*
 * Handeln ohne Umschalter (Entscheidung 13.12.2026): Die Person wird dort
 * gewaehlt, wo sie zaehlt, etwa im Buchungsblatt unter "Buchen fuer". Ein
 * Aufruf nennt sie ausdruecklich; es gibt keinen gespeicherten Zustand.
 */

/** Fuer wen man Plaetze buchen kann: handelbare Personen mit Mitgliedschaft, die eigene zuerst. */
export function buchbarePersonen(ich: Ich): IchPerson[] {
  return handelbarePersonen(ich).filter((p) => p.mitglied);
}

/**
 * Wer unter "Buchen fuer" vorgewaehlt ist: immer die eigene Person, wenn sie
 * buchen kann, sonst die erste buchbare (ein Elternteil ohne Mitgliedschaft
 * bucht fuer sein Kind). Null, wenn niemand buchen kann.
 */
export function vorbelegtePerson(ich: Ich): IchPerson | null {
  return buchbarePersonen(ich)[0] ?? null;
}

/**
 * Kopfzeilen fuer einen Aufruf, der ausdruecklich fuer personId handelt:
 * leer fuer die eigene Person, der Kopf fuer eine vertretene, null fuer jede
 * andere Kennung. Anders als handelnKopf faellt eine unbekannte Kennung nicht
 * auf die eigene Person zurueck; wer null bekommt, ruft nicht auf.
 */
export function kopfFuer(ich: Ich, personId: string | null | undefined): Record<string, string> | null {
  const selbst = eigenePerson(ich);
  const gewaehlt = handelbarePersonen(ich).find((p) => p.id === personId);
  if (!selbst || !gewaehlt) return null;
  return gewaehlt.id === selbst.id ? {} : { [HANDELN_KOPF]: gewaehlt.id };
}

/** Beschriftung unter "Buchen fuer": "Ich" fuer die eigene Person, sonst der Vorname. */
export function fuerText(ich: Ich, person: IchPerson): string {
  return ich.person && person.id === ich.person.id ? "Ich" : person.vorname;
}

/** Wie eine vertretene Person an einer Belegung beteiligt ist. */
export interface KreisBezug {
  personId: string;
  vorname: string;
  rolle: "bucht" | "spielt";
}

/**
 * Ist eine vertretene Person an der Belegung beteiligt? Zuerst als Bucher,
 * sonst als Mitspieler, in der Reihenfolge von handelbarePersonen. Die eigene
 * Person zaehlt nicht: dafuer gibt es ist_eigene und bin_dabei. So zeigt die
 * Belegung eines Elternteils die Spiele seiner Kinder mit Namen.
 */
export function kreisBezug(
  ich: Ich,
  bucherId: string | null | undefined,
  spielerIds: readonly (string | null)[] | null | undefined,
): KreisBezug | null {
  const selbst = eigenePerson(ich);
  const andere = handelbarePersonen(ich).filter((p) => p.id !== selbst?.id);
  const bucher = andere.find((p) => p.id === bucherId);
  if (bucher) return { personId: bucher.id, vorname: bucher.vorname, rolle: "bucht" };
  const spieler = andere.find((p) => (spielerIds ?? []).includes(p.id));
  return spieler ? { personId: spieler.id, vorname: spieler.vorname, rolle: "spielt" } : null;
}

/** Wie eine Belegung im Plan eines Elternteils erscheint (kreisSicht). */
export interface KreisSicht {
  /** Gebucht von der eigenen Person oder einer vertretenen: als eigenes Spiel zeigen. */
  istEigene: boolean;
  /** Die eigene oder eine vertretene Person spielt mit, ohne zu buchen. */
  binDabei: boolean;
  /**
   * Fuer wen man an dieser Belegung handelt, wenn nicht fuer sich selbst:
   * das Kind, das gebucht hat oder (ohne eigene Rolle) mitspielt. Statt "Du"
   * steht sein Vorname, und Stornieren, Austragen und Mitspieler laufen mit
   * seinem Kopf. Null heisst: die eigene Person.
   */
  fuer: { personId: string; vorname: string } | null;
}

/**
 * Die Sicht auf eine Belegung ohne Umschalter. tagesplan rechnet ist_eigene
 * und bin_dabei fuer eine Person; ein Elternteil soll aber die Spiele seiner
 * Kinder wie eigene sehen, mit Namen. Die eigene Rolle geht vor: bucht die
 * eigene Person, handelt man als sie, auch wenn ein Kind mitspielt.
 */
export function kreisSicht(
  ich: Ich,
  bucherId: string | null | undefined,
  spielerIds: readonly (string | null)[] | null | undefined,
): KreisSicht {
  const selbst = ich.person?.id ?? null;
  const selbstBucht = selbst !== null && bucherId === selbst;
  const selbstDabei = selbst !== null && (spielerIds ?? []).includes(selbst);
  const bezug = kreisBezug(ich, bucherId, spielerIds);
  const kindBucht = bezug?.rolle === "bucht";
  const kindSpielt = bezug?.rolle === "spielt";
  const fuer = selbstBucht ? null
    : kindBucht ? bezug
    : selbstDabei ? null
    : kindSpielt ? bezug
    : null;
  return {
    istEigene: selbstBucht || kindBucht,
    binDabei: selbstDabei || (!selbstBucht && !kindBucht && kindSpielt),
    fuer: fuer ? { personId: fuer.personId, vorname: fuer.vorname } : null,
  };
}
