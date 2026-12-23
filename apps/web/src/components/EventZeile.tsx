import Link from "next/link";
import {
  eventDatumKachel, eventKartenZeile, eventKartenZeit, eventMeineMarke, eventVorbei, stundenText,
  type MitgliedEvent,
} from "@tcm/core";
import { Vereinsbild, veranstaltungsbild } from "@/components/Vereinsbild";
import { ZeilenPfeil } from "@/components/Gruppe";

const DATUM = new Intl.DateTimeFormat("de-DE", { dateStyle: "long", timeZone: "Europe/Berlin" });

/**
 * Eine Veranstaltung als Zeile einer Gruppe (docs/design/ios-stil.md,
 * Abschnitt 2; Gegenstück zu `EventZeile` in iOS): links das Datum als
 * Kalender-Kachel, daneben Titel, Zeit und Ort, darunter Plätze oder Frist.
 * Darunter der eigene Stand - gelb heißt „deins“ - oder bei Arbeitsdiensten die
 * Stunden, die es gibt.
 */
export function EventZeile({ e, jetzt }: { e: MitgliedEvent; jetzt: Date }) {
  const vorbei = eventVorbei(e, jetzt) || e.stand === "abgesagt";
  const marke = eventMeineMarke(e, jetzt);
  // Abgesagt steht schon als Marke, nicht noch einmal darunter.
  const zeile = e.stand === "abgesagt" ? null : eventKartenZeile(e, jetzt);
  return (
    <Link
      href={`/verein/veranstaltungen/${e.id}`}
      className={`gruppen-zeile event-zeile${vorbei ? " vorbei" : ""}${e.stand === "abgesagt" ? " abgesagt" : ""}${e.mein_stand === "angemeldet" && !vorbei ? " deins" : ""}`}
    >
      <span className="event-datum">
        <DatumsKachel beginn={e.beginn} leise={vorbei} />
        {!vorbei && e.art !== "arbeitseinsatz" && <Vereinsbild motiv={veranstaltungsbild(e)} />}
      </span>
      <span className="titel">
        <span className="sr-only">{DATUM.format(new Date(e.beginn))}</span>
        <b lang="de">{e.titel}</b>
        <span className="zeit">{eventKartenZeit(e)}</span>
        {zeile && <small>{zeile}</small>}
        {e.stand === "abgesagt" ? (
          <span className="neben-marke rot">Abgesagt</span>
        ) : e.mein_stand === "angemeldet" && marke ? (
          <span className="dein-marker">
            {!vorbei && <svg viewBox="0 0 24 24" aria-hidden="true"><path d="m4 12 5 5 11-11" /></svg>}
            {marke.text}
          </span>
        ) : marke ? (
          <span className="neben-marke">
            {e.mein_stand === "wartend" && !vorbei && <svg viewBox="0 0 24 24" aria-hidden="true"><path d="M5 3h14M5 21h14M7 3v3l5 6-5 6v3m10-18v3l-5 6 5 6v3" /></svg>}
            {marke.text}
          </span>
        ) : e.art === "arbeitseinsatz" && e.stunden && e.stunden > 0 && !vorbei ? (
          <span className="stunden-marke">+{stundenText(e.stunden)} h</span>
        ) : null}
      </span>
      <ZeilenPfeil />
    </Link>
  );
}

/** Das Datum wie das Kalender-Symbol: oben der Monat auf Blau, darunter groß der Tag. 46×50, Radius 10. */
export function DatumsKachel({ beginn, leise = false }: { beginn: string; leise?: boolean }) {
  const k = eventDatumKachel(beginn);
  return (
    <span className={`kalender-kachel${leise ? " leise" : ""}`} aria-hidden="true">
      <small>{k.monat}</small>
      <b>{k.tag}</b>
    </span>
  );
}
