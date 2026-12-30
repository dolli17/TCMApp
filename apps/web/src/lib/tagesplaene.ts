import { berlinTime } from "@tcm/core";
import type { Belegung } from "@/components/Belegungsplan";

/** So lange braucht ein gemerkter Tag beim Ansehen keine neue Antwort. Beitritte zu einem Spiel meldet Realtime nicht. */
export const FRISCH_MS = 10_000;

/** "2026-12-31" plus 1 -> "2027-01-01" */
export function verschiebe(tag: string, tage: number): string {
  const d = new Date(`${tag}T12:00:00Z`);
  d.setUTCDate(d.getUTCDate() + tage);
  return d.toISOString().slice(0, 10);
}

/** Was Realtime über eine Zeile in belegungen sagt. Nach einem Löschen ist nur die Kennung bekannt, die Zeiten sind dann NaN. */
export interface Ereignis { art: "neu" | "geaendert" | "weg"; id?: string; von: number; bis: number }

export function ereignisAus(e: { eventType: string; new: object; old: object }): Ereignis {
  const zeile = { ...e.old, ...e.new } as { id?: string; zeit?: unknown; storniert_am?: string | null };
  // tstzrange als Text: ["2026-10-29 15:00:00+00","2026-10-29 16:00:00+00"). Safari liest erst "T" und "+00:00".
  const [von = NaN, bis = NaN] = (String(zeile.zeit).match(/\d{4}-[^",)\]]+/g) ?? [])
    .map((t) => Date.parse(t.replace(" ", "T").replace(/([+-]\d\d)$/, "$1:00")));
  const art = e.eventType === "DELETE" || zeile.storniert_am ? "weg" : e.eventType === "INSERT" ? "neu" : "geaendert";
  return { art, id: zeile.id, von, bis };
}

/** Berührt der Zeitraum diesen Tag in Berlin? Ohne lesbare Zeit: vielleicht, also ja. */
const liegtAn = (tag: string, von: number, bis: number) =>
  !(von >= berlinTime(verschiebe(tag, 1), 0).getTime() || bis <= berlinTime(tag, 0).getTime());

/**
 * Stimmt `plan` für diesen Tag danach vielleicht nicht mehr? Was schon darin steht oder schon fehlt, ist erledigt, etwa
 * die eigene Buchung. Eine verlegte nennt nur ihren neuen Tag, beim alten zählt deshalb die Kennung. Ohne `plan` ist
 * noch eine Antwort unterwegs, und was in ihr steht, weiß niemand.
 */
export function betrifft(e: Ereignis, tag: string, plan?: Belegung[]): boolean {
  const drin = plan?.some((b) => b.belegung_id === e.id);
  if (!e.id || (!plan && e.art !== "neu")) return true;
  if (e.art === "weg") return !!drin;
  return drin ? e.art === "geaendert" : liegtAn(tag, e.von, e.bis);
}

/** Zeigt `plan` andere eigene Termine als „Meine Buchungen“? Dann stimmen auch Kontingent und „stehen an“ nicht mehr. */
export function andereEigene(tag: string, plan: Belegung[], meine: { belegung_id: string; beginn: string; ende: string }[]): boolean {
  const ids = (liste: { belegung_id: string }[]) => liste.map((b) => b.belegung_id).sort().join();
  return ids(plan.filter((b) => b.ist_eigene || b.bin_dabei))
    !== ids(meine.filter((b) => liegtAn(tag, Date.parse(b.beginn), Date.parse(b.ende))));
}

interface Tag {
  belegungen?: Belegung[];
  /** Woran die letzte Frage scheiterte, nur beim gewählten Tag. */
  fehler?: string;
  /** Nummer der letzten Frage, der letzten verwerteten Antwort und der ersten Frage, deren Antwort noch gilt. */
  gefragt: number;
  beantwortet: number;
  gueltigAb: number;
  /** Wann zuletzt gefragt wurde, und wann zuletzt eine Antwort von hier aus statt mit der Seite kam. */
  um: number;
  antwortUm: number;
  unterwegs?: Promise<void>;
}

/**
 * Die Tagespläne, die der Browser schon kennt, nur im Speicher der offenen Seite. Einer, der nicht mehr gilt, bleibt
 * stehen, bis die neue Antwort da ist.
 */
export class Tagesplaene {
  private tage = new Map<string, Tag>();
  private server = "";
  private ziel: string;

  constructor(
    private frage: (tag: string) => Promise<Belegung[] | string>,
    /** Nach jeder Antwort, die zählt; bei einem Fehler ohne Plan */
    private geaendert: (tag: string, antwort?: Belegung[]) => void,
    ziel: string,
  ) {
    this.ziel = ziel;
  }

  tag(tag: string): Readonly<Tag> {
    let t = this.tage.get(tag);
    if (!t) this.tage.set(tag, (t = { gefragt: 0, beantwortet: 0, gueltigAb: 1, um: 0, antwortUm: 0 }));
    return t;
  }

  /** Der gewählte Tag. Ein Fehler von vorhin steht dem neuen Versuch nicht im Weg. */
  waehle(tag: string) {
    this.ziel = tag;
    for (const t of this.tage.values()) t.fehler = undefined;
  }

  /**
   * Der Plan, der mit der Seite kam. `stand` ist die Zeit des Servers: Zeigt Next beim Zurückblättern eine alte Seite
   * noch einmal, zählt sie nicht. Eine neue kommt nach jeder eigenen Aktion, danach gilt kein anderer Tag mehr.
   * `seit`: wann sie frühestens losging, nach der Uhr hier. 0, wenn das niemand weiß.
   */
  vomServer(tag: string, belegungen: Belegung[], stand: string, seit = 0) {
    if (stand <= this.server) return;
    this.server = stand;
    this.veraltet();
    const t = this.tag(tag) as Tag;
    // Kam seither auch von hier eine Antwort, oder kommt sie noch: Welche die neuere ist, weiß niemand. Dann entscheidet
    // eine dritte. Eine Seite kann auch lange liegen bleiben, bis Next sie zeigt.
    const unklar = t.gefragt > t.beantwortet || t.antwortUm > seit;
    t.beantwortet = ++t.gefragt;
    t.gueltigAb = t.gefragt + (unklar ? 1 : 0);
    t.um = Date.now();
    t.belegungen = belegungen;
    t.fehler = undefined;
  }

  /** Seither kann sich etwas geändert haben: Auch was gerade unterwegs ist, reicht nicht. */
  veraltet() {
    for (const t of this.tage.values()) t.gueltigAb = t.gefragt + 1;
  }

  /** Verwirft die Tage, die ein Ereignis betrifft. Ist der gewählte dabei? */
  melde(ereignisse: Ereignis[]): boolean {
    let gewaehlt = false;
    for (const [tag, t] of this.tage) {
      const plan = t.gefragt > t.beantwortet ? undefined : t.belegungen;
      if (!t.gefragt || !ereignisse.some((e) => betrifft(e, tag, plan))) continue;
      t.gueltigAb = t.gefragt + 1;
      gewaehlt ||= tag === this.ziel;
    }
    return gewaehlt;
  }

  /** Fragt nach diesem Tag, außer es gibt eine gültige Antwort oder Frage, die höchstens so alt ist. */
  hole(tag: string, hoechstens = FRISCH_MS): Promise<void> {
    const t = this.tag(tag) as Tag;
    if (t.gefragt >= t.gueltigAb && Date.now() - t.um < hoechstens) return t.unterwegs ?? Promise.resolve();
    const nr = ++t.gefragt;
    t.um = Date.now();
    return (t.unterwegs = this.frage(tag).then((antwort) => {
      t.antwortUm = Date.now();
      if (typeof antwort !== "string") {
        // Eine ältere Antwort, die später kommt, zeigt nicht wieder den alten Stand.
        if (nr <= t.beantwortet) return;
        t.beantwortet = nr;
        t.belegungen = antwort;
        t.fehler = undefined;
      } else {
        if (nr !== t.gefragt) return;
        t.beantwortet = nr;
        t.gueltigAb = nr + 1;
        t.fehler = tag === this.ziel ? antwort : undefined;
      }
      this.geaendert(tag, typeof antwort === "string" ? undefined : antwort);
    }));
  }
}
