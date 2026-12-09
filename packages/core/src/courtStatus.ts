/**
 * Was ist auf einem Platz zu einer gewaehlten Uhrzeit los?
 *
 * Die Statuszeile der Platzliste ("frei 17:00 – 18:00", "belegt bis 19:00",
 * "Deine Buchung · 17:00", "Doppel sucht 1 · 17:00", "gesperrt · Kategorie, Grund").
 * Ob gebucht werden kann, entscheidet dieselbe Regel wie ueberall:
 * canStartAt. Durchgesetzt wird sie weiterhin nur in buchung_anlegen.
 */

import {
  berlinTime, canStartAt, latestStart, localMinutes, minutesOf, minutesToTime, type OccupiedSlot,
} from "./booking";
import { blockingLabel, occupancyKind, type OccupancyFlags } from "./home";

export type CourtStatusKind =
  | "frei"
  | "eigen"
  | "sucht"
  | "belegt"
  | "serie"
  | "gesperrt"
  /** Um diese Zeit ist nichts, aber eine volle Stunde passt nicht mehr hinein. */
  | "knapp"
  /** Die Zeit ist schon vorbei. */
  | "vorbei"
  /** Eine volle Stunde endete nach Schluss. */
  | "schluss"
  /** Liegt hinter dem Buchungsvorlauf, ist also noch nicht buchbar. */
  | "vorlauf";

/** Eine Zeile aus tagesplan, soweit Status und Beschriftung sie brauchen. */
export type CourtSlot = OccupiedSlot &
  OccupancyFlags & {
    titel?: string | null;
    art_name?: string | null;
  };

export interface CourtStatus<T extends CourtSlot = CourtSlot> {
  art: CourtStatusKind;
  text: string;
  /** Die Belegung, um die es geht - zum Oeffnen im Blatt. */
  belegung?: T;
}

export function courtStatusAt<T extends CourtSlot>(opts: {
  day: string;
  courtId: string;
  minute: number;
  durationMinutes: number;
  closingMinutes: number;
  occupied: readonly T[];
  /** Buchungsvorlauf wie buchung.vorlauf_tage, siehe canStartAt. */
  leadDays?: number | undefined;
  now?: Date;
}): CourtStatus<T> {
  const jetzt = opts.now ?? new Date();
  const eigene = opts.occupied
    .filter((b) => b.platz_id === opts.courtId)
    .slice()
    .sort((a, b) => a.beginn.localeCompare(b.beginn));

  // Liegt zu dieser Minute etwas auf dem Platz?
  const jetztDa = eigene.find(
    (b) => minutesOf(b.beginn) <= opts.minute && minutesOf(b.ende) > opts.minute,
  );
  if (jetztDa) return beschreibe(jetztDa);

  if (canStartAt({ ...opts, now: jetzt })) {
    const naechste = eigene.find((b) => minutesOf(b.beginn) >= opts.minute);
    const bis = naechste ? minutesOf(naechste.beginn) : opts.closingMinutes;
    return {
      art: "frei",
      text:
        bis >= opts.closingMinutes
          ? `frei bis ${minutesToTime(opts.closingMinutes)}`
          : `frei ${minutesToTime(opts.minute)} – ${minutesToTime(bis)}`,
    };
  }

  if (berlinTime(opts.day, opts.minute).getTime() < jetzt.getTime()) {
    return { art: "vorbei", text: "vorbei" };
  }
  if (opts.minute + opts.durationMinutes > opts.closingMinutes) {
    return { art: "schluss", text: `Schluss um ${minutesToTime(opts.closingMinutes)}` };
  }
  const beginn = berlinTime(opts.day, opts.minute);
  if (opts.leadDays !== undefined && beginn.getTime() > latestStart(opts.leadDays, jetzt).getTime()) {
    // Frei wird die Zeit, sobald sie in den Vorlauf rutscht - am letzten
    // Vorlauftag also heute zur genannten Uhrzeit.
    const ab = new Date(beginn.getTime() - opts.leadDays * 86_400_000);
    return {
      art: "vorlauf",
      text: berlinTag.format(ab) === berlinTag.format(jetzt)
        ? `buchbar ab ${minutesToTime(localMinutes(ab))}`
        : "noch nicht buchbar",
    };
  }
  const gleichDanach = eigene.find(
    (b) => minutesOf(b.beginn) > opts.minute && minutesOf(b.beginn) < opts.minute + opts.durationMinutes,
  );
  if (!gleichDanach) return { art: "knapp", text: "nicht frei" };
  return {
    art: "knapp",
    text: `belegt ab ${minutesToTime(minutesOf(gleichDanach.beginn))}`,
    belegung: gleichDanach,
  };
}

const berlinTag = new Intl.DateTimeFormat("sv-SE", { timeZone: "Europe/Berlin" });

function beschreibe<T extends CourtSlot>(b: T): CourtStatus<T> {
  const von = minutesToTime(minutesOf(b.beginn));
  const bis = minutesToTime(minutesOf(b.ende));
  const art = occupancyKind(b);
  switch (art) {
    case "gesperrt":
    {
      const { kategorie, grund } = blockingLabel(b);
      return { art, text: `gesperrt · ${grund ? `${kategorie}, ${grund}` : kategorie}`, belegung: b };
    }
    case "serie":
      return { art, text: `${b.titel?.trim() || b.art_name || "Serie"} bis ${bis}`, belegung: b };
    case "eigen":
      return { art, text: `Deine Buchung · ${von}`, belegung: b };
    case "sucht":
      return { art, text: `${b.art_name ?? "Spiel"} sucht ${b.frei ?? 1} · ${von}`, belegung: b };
    default:
      return { art: "belegt", text: `belegt bis ${bis}`, belegung: b };
  }
}
