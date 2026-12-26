"use client";

import { useEffect, useRef, useState, useTransition } from "react";
import {
  eventAbmeldbar, eventAbmeldenKnopf, eventAenderbar, eventAnmeldbar, eventAnmeldenKnopf, eventBegonnen,
  eventGebuehrCents, eventGebuehrHinweis, eventNurWarteliste, eventPersonenText, eventSchlussVorbei,
  eventIchDabei, eventMeineGebuehrText, eventVorbei, eventWartelisteText, formatCents, type MitgliedEvent,
} from "@tcm/core";
import { abmelden, anmelden, anmeldungAendern, wartelisteAktualisieren } from "@/app/verein/veranstaltungen/aktionen";
import { HinweisFeld } from "@/components/HinweisFeld";
import { Rueckfrage } from "./Rueckfrage";
import { Rueckmeldung } from "@/components/Rueckmeldung";

const MAX_BEGLEITUNG = 20;

/**
 * Die eigene Anmeldung (Entwurf Detail): anmelden mit Begleitpersonen und
 * Bemerkung, ändern, abmelden, Stand auf der Warteliste.
 *
 * Ob es klappt, entscheidet die Datenbank; die Knöpfe zeigen nur an, was
 * gerade geht, und die Meldung sagt, was daraus geworden ist.
 */
export function EventAnmeldung({
  e, jetztIso, wartePlatz,
}: {
  e: MitgliedEvent;
  jetztIso: string;
  /** mein_wartelistenplatz() */
  wartePlatz: number | null;
}) {
  const jetzt = new Date(jetztIso);
  // Abgesagt ist abgesagt: dann zaehlt die Anmeldung nicht mehr, es gibt nur den Hinweis.
  const dabei = e.stand !== "abgesagt" && eventIchDabei(e);
  const [begleitung, setBegleitung] = useState(dabei ? e.meine_begleitpersonen ?? 0 : 0);
  const [bemerkung, setBemerkung] = useState(dabei ? e.meine_bemerkung ?? "" : "");
  const [bearbeiten, setBearbeiten] = useState(false);
  const [abmeldenFrage, setAbmeldenFrage] = useState(false);
  const [meldung, setMeldung] = useState<{ ok: boolean; text: string } | null>(null);
  const [standVeraltet, setStandVeraltet] = useState(false);
  const [laeuft, starte] = useTransition();
  const status = useRef<HTMLDivElement>(null);
  const vorher = useRef(e.mein_stand);

  // Während der Tab im Hintergrund war, kann jemand abgesagt haben.
  useEffect(() => {
    if (e.mein_stand !== "wartend" || e.stand === "abgesagt" || laeuft) return;
    let aktiv = true;
    async function beimZurueckkehren() {
      if (document.visibilityState !== "visible") return;
      setMeldung((m) => m?.ok ? null : m);
      // Bei einem Netzfehler darf der Browser die offene Seite nicht ersetzen.
      try {
        await wartelisteAktualisieren(e.id);
        if (aktiv) setStandVeraltet(false);
      } catch {
        if (aktiv) setStandVeraltet(true);
      }
    }
    document.addEventListener("visibilitychange", beimZurueckkehren);
    window.addEventListener("online", beimZurueckkehren);
    return () => {
      aktiv = false;
      document.removeEventListener("visibilitychange", beimZurueckkehren);
      window.removeEventListener("online", beimZurueckkehren);
    };
  }, [e.id, e.mein_stand, e.stand, laeuft]);

  useEffect(() => {
    if (vorher.current === e.mein_stand) return;
    const nachgerueckt = vorher.current === "wartend" && e.mein_stand === "angemeldet";
    vorher.current = e.mein_stand;
    if (window.matchMedia("(prefers-reduced-motion: reduce)").matches) return;
    status.current?.animate([{ opacity: 0.3 }, { opacity: 1 }], {
      duration: nachgerueckt ? 300 : 250, easing: "ease-out",
    });
  }, [e.mein_stand]);

  function tue(aktion: () => Promise<{ ok: boolean; meldung: string }>, danach?: () => void) {
    starte(async () => {
      const r = await aktion();
      setMeldung({ ok: r.ok, text: r.meldung });
      if (r.ok) {
        setStandVeraltet(false);
        danach?.();
      }
    });
  }

  const gebuehr = eventGebuehrHinweis(e, begleitung);
  const hinweis = meldung && (
    <Rueckmeldung meldung={meldung} />
  );

  const formular = (aendern: boolean) => (
    <form
      className="event-formular kasten-felder"
      onSubmit={(ev) => {
        ev.preventDefault();
        tue(
          () => aendern ? anmeldungAendern(e.id, begleitung, bemerkung) : anmelden(e.id, begleitung, bemerkung),
          () => setBearbeiten(false),
        );
      }}
    >
      {e.begleitpersonen_erlaubt && (
        <div className="event-begleitung">
          <span>
            <b>Begleitpersonen</b>
            <small>{e.gebuehr_cent ? `je ${formatCents(e.gebuehr_cent)}` : "Familie, Freunde"}</small>
          </span>
          <div className="zaehler">
            <button
              type="button" aria-label="Eine Begleitperson weniger" disabled={begleitung <= 0}
              onClick={() => setBegleitung((b) => Math.max(0, b - 1))}
            >
              <Zeichen d="M5 12h14" />
            </button>
            <output className="dpl" aria-label={`${begleitung} ${begleitung === 1 ? "Begleitperson" : "Begleitpersonen"}`}>{begleitung}</output>
            <button
              type="button" aria-label="Eine Begleitperson mehr" disabled={begleitung >= MAX_BEGLEITUNG}
              onClick={() => setBegleitung((b) => Math.min(MAX_BEGLEITUNG, b + 1))}
            >
              <Zeichen d="M12 5v14M5 12h14" />
            </button>
          </div>
        </div>
      )}
      <div className="formraster">
        <HinweisFeld name="Bemerkung" hinweis={e.art === "arbeitseinsatz" ? "z. B. ab 10 Uhr" : "z. B. vegetarisch"}>
          {(angaben) => (
            <input {...angaben} value={bemerkung} maxLength={500} onChange={(ev) => setBemerkung(ev.target.value)} />
          )}
        </HinweisFeld>
      </div>
      {!aendern && eventNurWarteliste(e, begleitung) && (
        <p className="unterzeile">
          Für {begleitung > 0 ? "euch alle" : "dich"} ist gerade kein Platz frei – du kommst auf die Warteliste
          und rückst automatisch nach, wenn etwas frei wird.
        </p>
      )}
      {/* Was es kostet, steht vor dem Knopf und nicht erst danach. */}
      {!aendern && gebuehr && <p className="unterzeile gebuehr-hinweis">{gebuehr}</p>}
      <button data-laden type="submit" className="knopf haupt block" disabled={laeuft}>
        {aendern
          ? e.gebuehr_cent && e.mein_stand === "angemeldet"
            ? `Änderung sichern · ${formatCents(eventGebuehrCents(e.gebuehr_cent, begleitung))}`
            : "Änderung sichern"
          : eventAnmeldenKnopf(e, begleitung)}
      </button>
      {aendern && (
        <button type="button" className="knopf leise block" onClick={() => setBearbeiten(false)}>
          Abbrechen
        </button>
      )}
    </form>
  );

  // --- Schon dabei -----------------------------------------------------------
  if (dabei) {
    const wartet = e.mein_stand === "wartend";
    // Die Gebühr entsteht erst nach dem Anmeldeschluss; bis dahin Betrag und Tag, danach der Stand der Forderung.
    const meineGebuehr = eventMeineGebuehrText(e);
    return (
      <section className={`karte event-mein ${wartet ? "wartet" : "angemeldet"}`} aria-labelledby="h-mein">
        <div className="kopf" ref={status} aria-live="polite">
          {wartet ? (
            <span className="haken" aria-hidden="true">
              <svg viewBox="0 0 24 24" focusable="false">
                <path d="M5 3h14M5 21h14M7 3v3l5 6-5 6v3m10-18v3l-5 6 5 6v3" fill="none" stroke="currentColor" strokeWidth="2" strokeLinecap="round" />
              </svg>
            </span>
          ) : (
            <span className="haken" aria-hidden="true">
              <svg viewBox="0 0 24 24" focusable="false">
                <path d="m6 12.5 4 4 8-9" fill="none" stroke="currentColor" strokeWidth="2.4" strokeLinecap="round" strokeLinejoin="round" />
              </svg>
            </span>
          )}
          <h2 id="h-mein" className="dpl">{wartet ? "Du stehst auf der Warteliste" : "Du bist angemeldet"}</h2>
        </div>
        {hinweis}
        {wartet && standVeraltet && (
          <p className="unterzeile" role="status">Die Warteliste ließ sich nicht aktualisieren. Du siehst den letzten Stand.</p>
        )}
        {bearbeiten ? (
          formular(true)
        ) : (
          <>
            <p className="personen">
              <b>{eventPersonenText(e.meine_begleitpersonen ?? 0)}</b>
            </p>
            {wartet ? (
              <p className="unterzeile">{eventSchlussVorbei(e, jetzt) ? "Der Anmeldeschluss ist vorbei. Du bist nicht nachgerückt." : eventWartelisteText(wartePlatz, e.warteliste)}</p>
            ) : meineGebuehr ? (
              <p className="betrag">{meineGebuehr}</p>
            ) : null}
            {e.meine_bemerkung && <p className="unterzeile">Bemerkung: {e.meine_bemerkung}</p>}

            {abmeldenFrage ? (
              <Rueckfrage name="Abmelden" gefahr onAbbrechen={() => setAbmeldenFrage(false)}>
                <p>
                  {!wartet && e.gebuehr_cent && eventSchlussVorbei(e, jetzt)
                    ? "Der Anmeldeschluss ist vorbei – die Gebühr bleibt trotzdem fällig. Wirklich abmelden?"
                    : "Wirklich abmelden?"}
                </p>
                <button data-laden
                  type="button" className="knopf gefahr" disabled={laeuft}
                  onClick={() => tue(() => abmelden(e.id), () => {
                    setAbmeldenFrage(false);
                    setBegleitung(0);
                    setBemerkung("");
                  })}
                >
                  Ja, abmelden
                </button>
                <button type="button" className="knopf leise" onClick={() => setAbmeldenFrage(false)}>Nein</button>
              </Rueckfrage>
            ) : (
              <div className="event-knoepfe">
                {eventAenderbar(e, jetzt) && (
                  <button type="button" className="knopf" onClick={() => { setMeldung(null); setBearbeiten(true); }}>
                    Anmeldung ändern
                  </button>
                )}
                {eventAbmeldbar(e, jetzt) && (
                  <button type="button" className="gefahr-link" onClick={() => setAbmeldenFrage(true)}>
                    {eventAbmeldenKnopf(e, jetzt)}
                  </button>
                )}
              </div>
            )}
          </>
        )}
      </section>
    );
  }

  // --- Anmelden --------------------------------------------------------------
  if (eventAnmeldbar(e, jetzt)) {
    return (
      <section className="karte event-anmelden" aria-labelledby="h-anmelden">
        <h2 id="h-anmelden" className="dpl">Anmelden</h2>
        {hinweis}
        {formular(false)}
      </section>
    );
  }

  // --- Nichts zu tun ---------------------------------------------------------
  const text = e.stand === "abgesagt"
    ? "Diese Veranstaltung ist abgesagt."
    : eventVorbei(e, jetzt)
      ? "Diese Veranstaltung ist vorbei."
      : !e.mit_anmeldung
        ? "Ohne Anmeldung – komm einfach vorbei."
        : eventBegonnen(e, jetzt)
          ? "Die Veranstaltung läuft schon."
          : "Der Anmeldeschluss ist vorbei.";
  return (
    <section className="karte event-anmelden" aria-label="Anmeldung">
      {hinweis}
      <p className="leer-klein">{text}</p>
    </section>
  );
}

function Zeichen({ d }: { d: string }) {
  return (
    <svg viewBox="0 0 24 24" stroke="currentColor" aria-hidden="true" focusable="false">
      <path d={d} strokeWidth="2.4" fill="none" strokeLinecap="round" />
    </svg>
  );
}
