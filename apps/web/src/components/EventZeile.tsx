import Link from "next/link";
import {
  eventDatumKachel, eventKartenZeile, eventKartenZeit, eventMeineMarke, eventVorbei, stundenText,
  type MitgliedEvent,
} from "@tcm/core";
import { ZeilenPfeil } from "@/components/Gruppe";

/**
 * Eine Veranstaltung als Zeile einer Gruppe (docs/design/ios-stil.md,
 * Abschnitt 2; Gegenstück zu `EventZeile` in iOS): links das Datum als
 * Kalender-Kachel, daneben Titel, Zeit und Ort, darunter Plätze oder Frist.
 * Rechts der eigene Stand - gelb heißt „deins“ - oder bei Arbeitsdiensten die
 * Stunden, die es gibt.
 */
export function EventZeile({ e, jetzt }: { e: MitgliedEvent; jetzt: Date }) {
  const vorbei = eventVorbei(e, jetzt) || e.status === "cancelled";
  const marke = eventMeineMarke(e, jetzt);
  // Abgesagt steht schon als Marke rechts, nicht noch einmal darunter.
  const zeile = e.status === "cancelled" ? null : eventKartenZeile(e, jetzt);
  return (
    <Link
      href={`/verein/veranstaltungen/${e.id}`}
      className={`gruppen-zeile event-zeile${vorbei ? " vorbei" : ""}${e.status === "cancelled" ? " abgesagt" : ""}${e.mein_status === "registered" && !vorbei ? " deins" : ""}`}
    >
      <DatumsKachel startsAt={e.starts_at} leise={vorbei} />
      <span className="titel">
        <b>{e.title}</b>
        <span className="zeit">{eventKartenZeit(e)}</span>
        {zeile && <small>{zeile}</small>}
      </span>
      {e.status === "cancelled" ? (
        <span className="neben-marke rot">Abgesagt</span>
      ) : e.mein_status === "registered" && marke ? (
        <span className="dein-marker">{marke.text}</span>
      ) : marke ? (
        <span className="neben-marke">{marke.text}</span>
      ) : e.kind === "arbeitsdienst" && e.work_hours && e.work_hours > 0 && !vorbei ? (
        <span className="stunden-marke">+{stundenText(e.work_hours)} h</span>
      ) : null}
      <ZeilenPfeil />
    </Link>
  );
}

/** Das Datum wie das Kalender-Symbol: oben der Monat auf Blau, darunter groß der Tag. 46×50, Radius 10. */
export function DatumsKachel({ startsAt, leise = false }: { startsAt: string; leise?: boolean }) {
  const k = eventDatumKachel(startsAt);
  return (
    <span className={`kalender-kachel${leise ? " leise" : ""}`} aria-hidden="true">
      <small>{k.monat}</small>
      <b>{k.tag}</b>
    </span>
  );
}
