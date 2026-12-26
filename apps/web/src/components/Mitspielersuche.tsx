"use client";

import { useId, useImperativeHandle, useMemo, useRef, useState, type Ref } from "react";
import { formatCents } from "@tcm/core";
import type { Mitglied } from "@/components/Belegungsplan";

interface Props {
  verzeichnis: Mitglied[];
  mitglieder: string[];
  gaeste: string[];
  /** Wie viele Mitspieler die Buchungsart neben dem Bucher noch zulaesst. */
  maxWeitere: number;
  /** Wie viele mitspielen, aus der Buchungsart: "1 weitere Person". */
  umfang: string;
  /** Es fehlt noch jemand: "+ Mitglied" ist dann der naechste Schritt. */
  gefragt?: boolean;
  /** Betrag je Gast in Cent. */
  gastgebuehrCents: number;
  /** Blatt "Wer spielt mit?": jede Person als eigene Zeile mit Avatar, vorn fest der Bucher. */
  zeilen?: { initialen: string; name: string; gelb: boolean };
  onMitglieder: (ids: string[]) => void;
  onGaeste: (namen: string[]) => void;
  ref?: Ref<MitspielerHandle>;
}

/** Damit der gesperrte Buchen-Knopf zur Suche fuehren kann, statt nichts zu tun. */
export interface MitspielerHandle {
  suchen: () => void;
}

/**
 * Gaeste haben keinen Namen.
 *
 * Der Verein braucht ihn nicht - es geht um die Gebuehr und um den belegten
 * Platz, nicht um eine Gaesteliste. Ein Freitextfeld hat frueher dazu gefuehrt,
 * dass Mitglieder als "Gast" mit falsch geschriebenem Namen eingetragen wurden
 * statt aus dem Verzeichnis gewaehlt. Die Datenbank verlangt einen nicht leeren
 * guest_name, also traegt jeder Gastplatz genau dieses Wort.
 */
const GAST = "Gast";

const TREFFER_MAX = 8;

export const initialen = (vor?: string | null, nach?: string | null) =>
  `${(vor ?? "").charAt(0)}${(nach ?? "").charAt(0)}`.toUpperCase() || "?";

/**
 * "Wer spielt mit?" - wie im Buchungsblatt der App.
 *
 * Aufbau nach dem Stitch-Entwurf "Platz buchen": die Gewaehlten als Chips,
 * darunter das Suchfeld (immer sichtbar, mit Lupe), darunter "+ Gast
 * hinzufuegen" als Textlink. Der Verein hat rund 300 Mitglieder, eine
 * Auswahlliste waere unbenutzbar. Gaeste kommen ueber einen eigenen Knopf -
 * sie kosten Geld, und das soll eine bewusste Handlung sein und kein
 * Nebeneffekt davon, dass die Suche nichts gefunden hat.
 */
export function Mitspielersuche(props: Props) {
  const [neu, setNeu] = useState<string>();
  const [suche, setSuche] = useState("");
  /** Fester Schlüssel je Gast: Mit der Position als Schlüssel übernähme der
      nachrückende Gast den Knopf des entfernten samt seiner Bewegung. */
  const [gastSchluessel, setGastSchluessel] = useState(() => props.gaeste.map((_, i) => `g${i}`));
  const naechsterGast = useRef(props.gaeste.length);
  const feldId = useId();
  const titelId = useId();
  const feld = useRef<HTMLInputElement>(null);

  const gewaehlteMitglieder = useMemo(
    () =>
      props.mitglieder
        .map((id) => props.verzeichnis.find((m) => m.id === id))
        .filter((m): m is Mitglied => Boolean(m)),
    [props.mitglieder, props.verzeichnis],
  );

  const voll = props.mitglieder.length + props.gaeste.length >= props.maxWeitere;

  useImperativeHandle(props.ref, () => ({
    suchen() {
      if (voll) return;
      feld.current?.focus();
    },
  }), [voll]);

  const treffer = useMemo(() => {
    const q = suche.trim().toLowerCase();
    if (q.length === 0) return [];
    return props.verzeichnis
      .filter((m) => !props.mitglieder.includes(m.id))
      .filter((m) => `${m.vorname} ${m.nachname}`.toLowerCase().includes(q)
        || `${m.nachname} ${m.vorname}`.toLowerCase().includes(q))
      .slice(0, TREFFER_MAX);
  }, [suche, props.verzeichnis, props.mitglieder]);

  function mitgliedHinzu(id: string) {
    if (voll) return;
    setNeu(id);
    props.onMitglieder([...props.mitglieder, id]);
    setSuche("");
  }

  function gastHinzu() {
    if (voll) return;
    const schluessel = `g${naechsterGast.current++}`;
    setNeu(schluessel);
    // Beim Wechsel der Buchungsart kürzt das Blatt die Liste hinten.
    setGastSchluessel([...gastSchluessel.slice(0, props.gaeste.length), schluessel]);
    props.onGaeste([...props.gaeste, GAST]);
  }

  function gastWeg(i: number, knopf: HTMLElement) {
    // Der nachrückende Gast übernimmt den Fokus, sonst ginge er mit dem Knopf verloren.
    if (document.activeElement === knopf) knopf.closest("li")?.nextElementSibling?.querySelector("button")?.focus({ preventScroll: true });
    setGastSchluessel(gastSchluessel.filter((_, k) => k !== i));
    props.onGaeste(props.gaeste.filter((_, k) => k !== i));
  }

  const gebuehr = props.gastgebuehrCents > 0 ? formatCents(props.gastgebuehrCents) : null;
  const frei = Math.max(props.maxWeitere - props.mitglieder.length - props.gaeste.length, 0);

  const sucheFeld = voll ? null : (
    <>
      <div className={`suche${props.gefragt ? " gefragt" : ""}`}>
        <svg className="lupe" viewBox="0 0 24 24" aria-hidden="true" focusable="false">
          <path d="M11 4a7 7 0 1 0 0 14 7 7 0 0 0 0-14zM20 20l-3.8-3.8" fill="none" stroke="currentColor" strokeWidth="2" strokeLinecap="round" />
        </svg>
        <input
          id={feldId}
          ref={feld}
          type="text"
          value={suche}
          autoComplete="off"
          placeholder="Namen tippen …"
          aria-label="Mitspieler suchen"
          aria-expanded={treffer.length > 0}
          onChange={(e) => setSuche(e.target.value)}
          onKeyDown={(e) => {
            // Enter im Suchfeld darf nicht das ganze Formular abschicken -
            // sonst bucht ein Tippfehler den Platz.
            if (e.key === "Enter") {
              e.preventDefault();
              const erster = treffer[0];
              if (erster) mitgliedHinzu(erster.id);
            }
            if (e.key === "Escape" && suche !== "") {
              // Escape leert erst das Feld, bevor es das Blatt schliesst.
              e.preventDefault();
              e.stopPropagation();
              setSuche("");
            }
          }}
        />

        {suche.trim().length > 0 && (
          <ul className="trefferliste" role="listbox" aria-label="Gefundene Mitglieder">
            {treffer.length === 0 ? (
              <li className="leer">Niemand gefunden.</li>
            ) : (
              treffer.map((m) => (
                <li key={m.id}>
                  <button type="button" onClick={() => mitgliedHinzu(m.id)}>
                    <span className="avatar" aria-hidden="true">{initialen(m.vorname, m.nachname)}</span>
                    {m.vorname} {m.nachname}
                  </button>
                </li>
              ))
            )}
          </ul>
        )}
      </div>
      <button type="button" className="gast-link" onClick={gastHinzu}>
        + Gast mitbringen{gebuehr ? ` · ${gebuehr}` : ""}
      </button>
    </>
  );

  // Blatt „Wer spielt mit?“ (Board Buchungsblätter, 12): jede Person als Zeile.
  if (props.zeilen) {
    const bucher = props.zeilen;
    return (
      <div className="mitspieler zeilen" role="group" aria-labelledby={titelId}>
        <p className="sr-only" id={titelId}>Wer spielt mit?{props.umfang ? ` · ${props.umfang}` : ""}</p>
        <ul className="spieler-zeilen" aria-label="Gewählte Mitspieler">
          <li>
            <span className={`avatar${bucher.gelb ? " ich" : ""}`} aria-hidden="true">{bucher.initialen}</span>
            <span className="wer"><b>{bucher.name}</b><small>hat gebucht</small></span>
          </li>
          {gewaehlteMitglieder.map((m) => (
            <li key={m.id} data-neu={neu === m.id}>
              <span className="avatar" aria-hidden="true">{initialen(m.vorname, m.nachname)}</span>
              <span className="wer"><b>{m.vorname} {m.nachname}</b></span>
              <button
                type="button"
                className="entfernen"
                aria-label={`${m.vorname} ${m.nachname} entfernen`}
                onClick={() => props.onMitglieder(props.mitglieder.filter((x) => x !== m.id))}
              >
                <Minus />
              </button>
            </li>
          ))}
          {props.gaeste.map((g, i) => (
            <li key={gastSchluessel[i]} data-neu={neu === gastSchluessel[i]} className="gast">
              <span className="avatar gast" aria-hidden="true">G</span>
              <span className="wer">
                <b>{g}</b>
                {gebuehr && <small>{gebuehr} · steht in deinem Konto</small>}
              </span>
              <button
                type="button"
                className="entfernen"
                aria-label={`Gast ${i + 1} entfernen`}
                onClick={(e) => gastWeg(i, e.currentTarget)}
              >
                <Minus />
              </button>
            </li>
          ))}
        </ul>
        {sucheFeld}
      </div>
    );
  }

  // Blatt „Neue Buchung“ (Board Buchungsblätter, 1): Kreise mit Du, den
  // Gewählten und den freien Plätzen, darunter Suche und Gast.
  return (
    <div className="mitspieler kreise" role="group" aria-labelledby={titelId}>
      <div className="blatt-abschnitt-kopf">
        <p className="blatt-abschnitt" id={titelId}>Spieler</p>
        <span>{frei > 0 ? `noch ${frei} frei` : "alle dabei"}</span>
      </div>
      <ul className="spieler-kreise" aria-label="Gewählte Mitspieler">
        <li className="kreis">
          <span className="avatar ich" aria-hidden="true">Du</span>
          <small>bucht</small>
        </li>
        {gewaehlteMitglieder.map((m) => (
          <li key={m.id} className="kreis gewaehlt" data-neu={neu === m.id}>
            <button
              type="button"
              className="avatar"
              aria-label={`${m.vorname} ${m.nachname} entfernen`}
              title={`${m.vorname} ${m.nachname} entfernen`}
              onClick={() => props.onMitglieder(props.mitglieder.filter((x) => x !== m.id))}
            >
              {initialen(m.vorname, m.nachname)}
            </button>
            <small>{m.vorname}</small>
          </li>
        ))}
        {props.gaeste.map((g, i) => (
          <li key={gastSchluessel[i]} data-neu={neu === gastSchluessel[i]} className="kreis gewaehlt">
            <button
              type="button"
              className="avatar gast"
              aria-label={`Gast ${i + 1} entfernen`}
              title={`Gast ${i + 1} entfernen`}
              onClick={(e) => gastWeg(i, e.currentTarget)}
            >
              G
            </button>
            <small>{g}</small>
          </li>
        ))}
        {Array.from({ length: frei }, (_, i) => (
          <li key={`f${i}`} className="kreis frei" aria-hidden="true">
            <span className="avatar leer" onClick={() => feld.current?.focus()}><Plus /></span>
            <small>frei</small>
          </li>
        ))}
      </ul>
      {sucheFeld}
      {props.gaeste.length > 0 && gebuehr && (
        <p className="mit gasthinweis">
          Für jeden Gast werden {gebuehr} berechnet und mit der nächsten Lastschrift eingezogen.
        </p>
      )}
    </div>
  );
}

function Minus() {
  return (
    <svg viewBox="0 0 24 24" aria-hidden="true" focusable="false">
      <path d="M6 12h12" fill="none" stroke="currentColor" strokeWidth="2.2" strokeLinecap="round" />
    </svg>
  );
}

function Plus() {
  return (
    <svg viewBox="0 0 24 24" aria-hidden="true" focusable="false">
      <path d="M12 5v14M5 12h14" fill="none" stroke="currentColor" strokeWidth="2.4" strokeLinecap="round" />
    </svg>
  );
}

