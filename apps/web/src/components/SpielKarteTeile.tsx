/**
 * Gemeinsame Teile der Karten in „Meine & offene Spiele“ (Board Spiele):
 * relativer Tag, Datumskachel und Avatare.
 */

const BERLIN = "Europe/Berlin";
const TAG_ISO = new Intl.DateTimeFormat("en-CA", { timeZone: BERLIN });
const WOCHENTAG = new Intl.DateTimeFormat("de-DE", { weekday: "long", timeZone: BERLIN });
const WOCHENTAG_KURZ = new Intl.DateTimeFormat("de-DE", { weekday: "short", timeZone: BERLIN });
const TAG_ZAHL = new Intl.DateTimeFormat("de-DE", { day: "2-digit", timeZone: BERLIN });
const DATUM_KURZ = new Intl.DateTimeFormat("de-DE", { day: "2-digit", month: "2-digit", timeZone: BERLIN });
export const UHR = new Intl.DateTimeFormat("de-DE", { hour: "2-digit", minute: "2-digit", timeZone: BERLIN });
/** „Montag, 07. Dezember“ - nur vorgelesen, damit der Tag eindeutig bleibt. */
export const LANGDATUM = new Intl.DateTimeFormat("de-DE", {
  weekday: "long", day: "2-digit", month: "long", timeZone: BERLIN,
});

/** „Heute“, „Morgen“ oder der Wochentag mit Datum („Montag, 07.12.“). */
export function relativerTag(d: Date, jetzt: Date, kurz = false): string {
  const heute = TAG_ISO.format(jetzt);
  const morgen = TAG_ISO.format(new Date(jetzt.getTime() + 24 * 3600_000));
  const tag = TAG_ISO.format(d);
  if (tag === heute) return "Heute";
  if (tag === morgen) return "Morgen";
  return kurz ? WOCHENTAG.format(d) : `${WOCHENTAG.format(d)}, ${DATUM_KURZ.format(d)}`;
}

export function DatumKachel({ d }: { d: Date }) {
  return (
    <span className="datum-kachel klein" aria-hidden="true">
      <small>{WOCHENTAG_KURZ.format(d).replace(".", "").toUpperCase()}</small>
      <b className="tnum">{TAG_ZAHL.format(d)}</b>
    </span>
  );
}

export const kuerzel = (name: string) => {
  const teile = name.trim().split(/\s+/).filter(Boolean);
  return `${teile[0]?.charAt(0) ?? ""}${teile.length > 1 ? teile.at(-1)!.charAt(0) : ""}`.toUpperCase() || "?";
};

/** Avatare: „Du“ gelb, die anderen mit Kürzel, freie Plätze gestrichelt. */
export function Avatare({ namen, ich, frei = 0, eng }: {
  /** ich: true zeigt „Du“, ein Name zeigt dessen Kürzel (Termin eines Kindes). */
  namen: string[]; ich?: boolean | string; frei?: number; eng?: boolean;
}) {
  return (
    <span className={`avatare${eng ? " eng" : ""}`} aria-hidden="true">
      {ich && <span className="avatar ich">{typeof ich === "string" ? kuerzel(ich) : "Du"}</span>}
      {namen.map((n, i) => <span key={`${n}${i}`} className="avatar">{kuerzel(n)}</span>)}
      {Array.from({ length: frei }, (_, i) => <span key={`f${i}`} className="avatar leer" />)}
    </span>
  );
}
