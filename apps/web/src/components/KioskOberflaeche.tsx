"use client";

import { useEffect, useMemo, useRef, useState, type CSSProperties } from "react";
import Image from "next/image";
import logo from "@tcm/ui/logo.png";
import logoWeiss from "@tcm/ui/logo-weiss.png";
import {
  basketAfterBatch, basketSummary, changeBasket, drinkBatchReport, formatCents, MAX_DRINK_QUANTITY,
  type DrinkBasket, type DrinkBatchResult, type GetraenkekartenZeile,
} from "@tcm/core";
import { kioskBuchen } from "@/app/kiosk/aktionen";
import { KnopfInhalt } from "@/components/KnopfInhalt";

/** Plus und Minus der Stepper, wie GetraenkeAnsicht.swift in iOS. */
const PLUS = "M12 5v14M5 12h14";
const MINUS = "M5 12h14";

/** Zeile aus verzeichnis(): wer an der Theke buchen kann. */
interface Mitglied {
  id: string;
  vorname: string;
  nachname: string;
}
type Artikel = GetraenkekartenZeile;

/** Wer zuletzt an diesem Geraet genommen hat - nur hier, nur die Kennungen. */
const ZULETZT = "tcm-kiosk-zuletzt";
const ZULETZT_ANZAHL = 4;
/** So lange steht die Bestaetigung, bevor es von vorn losgeht. */
const BESTAETIGUNG_MS = 2500;
/** Ab so langem Druecken nimmt eine Kachel eins weg statt dazu. */
const LANG_MS = 500;

function leseZuletzt(): string[] {
  try {
    const roh = localStorage.getItem(ZULETZT);
    return roh ? (JSON.parse(roh) as string[]).slice(0, ZULETZT_ANZAHL) : [];
  } catch {
    return [];
  }
}

function merkeZuletzt(id: string) {
  try {
    const neu = [id, ...leseZuletzt().filter((x) => x !== id)].slice(0, ZULETZT_ANZAHL);
    localStorage.setItem(ZULETZT, JSON.stringify(neu));
  } catch {
    // Ohne Speicher gibt es eben keine Zuletzt-Liste.
  }
}

const initialen = (m: Mitglied) => (m.vorname.charAt(0) + m.nachname.charAt(0)).toUpperCase();

/**
 * Der Kiosk an der Theke im iOS-Stil (docs/design/ios-stil.md, „Nur im Web“;
 * Regeln in app/ios-stil-kiosk.css).
 *
 * Ab 1024 px stehen die drei Schritte nebeneinander, darunter einzeln.
 * Alle drei bleiben beim Drehen im DOM und teilen sich denselben Korb.
 * Tippen auf eine Kachel = eins mehr; langes Druecken oder der kleine Knopf
 * = eins weniger.
 *
 * Gebucht wird wie bisher je Artikel ueber kioskBuchen - es gibt keinen
 * Sammelauftrag. Die Meldung setzt drinkBatchReport zusammen (wie auf der
 * Getraenkeseite); was nicht geklappt hat, bleibt gewaehlt. Nach einer
 * gelungenen Buchung sind Korb und Person sofort leer, nur die Bestaetigung
 * steht noch kurz (B8): wer in dieser Zeit schon tippt, beginnt einen neuen
 * Vorgang, der Timer wird abgebrochen und kann ihm nichts mehr wegnehmen.
 * Waehrend des Sendens ist die Karte gesperrt.
 */
export function KioskOberflaeche({
  mitglieder,
  artikel,
}: {
  mitglieder: Mitglied[];
  artikel: Artikel[];
}) {
  const [suche, setSuche] = useState("");
  const [gewaehlt, setGewaehlt] = useState<Mitglied | null>(null);
  const [korb, setKorb] = useState<DrinkBasket>({});
  // Beim mobilen Zwischenschritt „Person ändern“ bleibt die bisherige Zuordnung erhalten.
  const [korbPerson, setKorbPerson] = useState<string | null>(null);
  const [meldung, setMeldung] = useState<{ ok: boolean; text: string } | null>(null);
  const [zuletzt, setZuletzt] = useState<string[]>([]);
  // Eigener Zustand statt useTransition: die Transition bliebe bis nach der
  // Revalidierung von /kiosk offen, und der Naechste koennte in der
  // Bestaetigung noch nicht tippen.
  const [laeuft, setLaeuft] = useState(false);
  const suchfeld = useRef<HTMLInputElement>(null);
  const [kasseOffen, setKasseOffen] = useState(false);
  const fertig = meldung?.ok === true;
  const schritt = !gewaehlt ? "wer" : kasseOffen ? "kasse" : "was";
  const getraenkeBereich = useRef<HTMLElement>(null);
  const kassenTitel = useRef<HTMLHeadingElement>(null);

  // Erst nach dem Einblenden fokussieren. Am großen Schirm bleibt der
  // Fokus beim gewählten Namen, damit man dort weiter suchen kann.
  useEffect(() => {
    if (fertig) return;
    const schmal = window.matchMedia("(width < 1024px)");
    const ziel = schritt === "wer" ? suchfeld : schritt === "was" ? getraenkeBereich : kassenTitel;
    if (schritt === "wer" || schmal.matches) ziel.current?.focus();

    // Beim Drehen nur dann nachführen, wenn das bisherige Ziel verschwindet.
    function fokusPruefen() {
      const aktiv = document.activeElement;
      if (aktiv === document.body || !aktiv?.getClientRects().length) ziel.current?.focus();
    }
    schmal.addEventListener("change", fokusPruefen);
    return () => schmal.removeEventListener("change", fokusPruefen);
  }, [schritt, fertig]);

  const druck = useRef<{ id: string; timer: ReturnType<typeof setTimeout>; lang: boolean } | null>(null);
  /** Laeuft, solange nach einer Buchung die Bestaetigung steht. */
  const bestaetigung = useRef<ReturnType<typeof setTimeout> | null>(null);

  useEffect(() => setZuletzt(leseZuletzt()), []);
  useEffect(() => () => bestaetigungAus(), []);

  // Passen nicht alle Kacheln auf den Schirm, zeigt der Kopf, wie
  // viele noch darunter liegen - ein Scrollbereich allein faellt am Tresen
  // niemandem auf.
  const kacheln = useRef<HTMLUListElement>(null);
  const [weitere, setWeitere] = useState(0);
  useEffect(() => {
    const liste = kacheln.current;
    if (!liste) return;
    const zaehlen = () => {
      const unten = liste.getBoundingClientRect().bottom;
      setWeitere(
        [...liste.children].filter((li) => li.getBoundingClientRect().bottom > unten + 1).length,
      );
    };
    zaehlen();
    liste.addEventListener("scroll", zaehlen, { passive: true });
    const beobachter = new ResizeObserver(zaehlen);
    beobachter.observe(liste);
    return () => {
      liste.removeEventListener("scroll", zaehlen);
      beobachter.disconnect();
    };
  }, [artikel.length]);

  const treffer = useMemo(() => {
    const q = suche.trim().toLowerCase();
    if (!q) return [];
    return mitglieder
      .filter(
        (m) =>
          m.nachname.toLowerCase().includes(q) ||
          m.vorname.toLowerCase().includes(q) ||
          `${m.vorname} ${m.nachname}`.toLowerCase().includes(q),
      )
      .slice(0, 20);
  }, [mitglieder, suche]);

  const zuletztMitglieder = zuletzt
    .map((id) => mitglieder.find((m) => m.id === id))
    .filter((m): m is Mitglied => Boolean(m));

  const { lines: positionen, count: anzahl, totalCents: summe } = basketSummary(artikel, korb);
  const uebernommen = anzahl > 0 && gewaehlt && korbPerson && korbPerson !== gewaehlt.id;
  const hinweis = `Auswahl übernommen · ${anzahl}\u00a0Artikel · ${formatCents(summe)}`;
  const uebernahme = uebernommen && <small className="uebernommen" aria-hidden="true">{hinweis}</small>;

  function bestaetigungAus() {
    if (bestaetigung.current) clearTimeout(bestaetigung.current);
    bestaetigung.current = null;
  }

  function vonVorn() {
    bestaetigungAus();
    setKasseOffen(false);
    setGewaehlt(null);
    setKorbPerson(null);
    setKorb({});
    setSuche("");
    setMeldung(null);
    suchfeld.current?.focus();
  }

  // Wer waehrend der Bestaetigung tippt, beginnt den naechsten Vorgang.
  function waehle(m: Mitglied | null) {
    if (laeuft) return;
    bestaetigungAus();
    setKasseOffen(false);
    if (anzahl > 0 && gewaehlt && gewaehlt.id !== m?.id) setKorbPerson(gewaehlt.id);
    setGewaehlt(m);
    setMeldung(null);
  }

  function aendern(id: string, um: number) {
    if (laeuft) return;
    bestaetigungAus();
    setMeldung(null);
    setKasseOffen(false);
    if (anzahl === 0) setKorbPerson(gewaehlt?.id ?? null);
    setKorb((k) => changeBasket(k, id, um));
  }

  // Langes Druecken: nach LANG_MS eins weg, und der folgende Klick zaehlt nicht.
  function druckAn(id: string) {
    druckAus();
    const d = { id, lang: false, timer: setTimeout(() => {
      d.lang = true;
      aendern(id, -1);
    }, LANG_MS) };
    druck.current = d;
  }
  function druckAus() {
    if (druck.current) clearTimeout(druck.current.timer);
  }
  function tippen(id: string) {
    const d = druck.current;
    druck.current = null;
    if (d?.id === id && d.lang) return;
    aendern(id, 1);
  }

  function eintragen() {
    if (!gewaehlt || positionen.length === 0) return;
    setKasseOffen(true);
    const fuer = gewaehlt;
    setLaeuft(true);
    void (async () => {
      const ergebnisse: (DrinkBatchResult & { id: string })[] = [];
      try {
        for (const a of positionen) {
          const menge = korb[a.id] ?? 0;
          const r = await kioskBuchen(fuer.id, a.id, menge);
          ergebnisse.push({ id: a.id, name: a.name, quantity: menge, ok: r.ok, message: r.meldung });
        }
      } catch {
        // Netz weg o. ae.: was nicht mehr drankam, gilt als nicht eingetragen.
        for (const a of positionen.slice(ergebnisse.length)) {
          ergebnisse.push({ id: a.id, name: a.name, quantity: korb[a.id] ?? 0, ok: false, message: "Keine Verbindung" });
        }
      } finally {
        setLaeuft(false);
      }
      const bericht = drinkBatchReport(ergebnisse);
      merkeZuletzt(fuer.id);
      setZuletzt(leseZuletzt());
      if (bericht.ok) {
        // Sofort leer, nicht erst nach der Bestaetigung - sonst bucht der
        // Naechste in den Korb des Vorgaengers (B8).
        setKasseOffen(false);
        setKorb({});
        setKorbPerson(null);
        setGewaehlt(null);
        setSuche("");
        setMeldung({ ok: true, text: `${bericht.text} Für ${fuer.vorname} ${fuer.nachname}.` });
        bestaetigungAus();
        bestaetigung.current = setTimeout(vonVorn, BESTAETIGUNG_MS);
      } else {
        // Was nicht geklappt hat, bleibt fuer einen neuen Versuch gewaehlt.
        setMeldung(bericht);
        setKorb(basketAfterBatch(ergebnisse));
      }
    })();
  }

  return (
    <div className="kiosk" data-schritt={schritt}>
      <header className="kiosk-kopf">
        <div>
          <span className="kiosk-logo">
            <Image src={logo} alt="TC Muckensturm" height={36} priority className="logo-hell" />
            <Image src={logoWeiss} alt="TC Muckensturm" height={36} priority className="logo-dunkel" />
          </span>
          <span className="trenner" aria-hidden="true" />
          <h1>Getränke an der Theke</h1>
        </div>
        <button type="button" className="kiosk-knopf" disabled={laeuft} onClick={vonVorn}>
          Von vorn
        </button>
      </header>

      <span className="sr-only" role="status">
        {uebernommen && `Für ${gewaehlt.vorname} ${gewaehlt.nachname}. ${hinweis}`}
      </span>
      <div className="kiosk-spalten">
        <section className="kiosk-wer" aria-labelledby="k1">
          <h2 id="k1"><span className="schritt">1</span>Wer nimmt etwas?</h2>
          <label className="kiosk-suche">
            <svg viewBox="0 0 24 24" aria-hidden="true" focusable="false">
              <path d="M11 18a7 7 0 1 0 0-14 7 7 0 0 0 0 14zM20 20l-4-4" fill="none" stroke="currentColor" strokeWidth="2.2" strokeLinecap="round" />
            </svg>
            <input
              ref={suchfeld}
              type="search"
              autoFocus
              aria-label="Name eingeben"
              placeholder="Name eingeben…"
              value={suche}
              onChange={(e) => {
                if (meldung?.ok) {
                  bestaetigungAus();
                  setMeldung(null);
                }
                setSuche(e.target.value);
              }}
            />
          </label>

          <div className="kiosk-treffer">
            {suche.trim() === "" ? (
              <p className="kiosk-hinweis">Ein paar Buchstaben des Namens genügen.</p>
            ) : treffer.length === 0 ? (
              <p className="kiosk-hinweis">Niemand gefunden.</p>
            ) : (
              treffer.map((m) => {
                const an = gewaehlt?.id === m.id;
                return (
                  <button
                    key={m.id}
                    type="button"
                    className={an ? "an" : undefined}
                    aria-pressed={an}
                    onClick={() => waehle(m)}
                  >
                    <span className="avatar" aria-hidden="true">{initialen(m)}</span>
                    <span className="name">{m.vorname} {m.nachname}</span>
                    {an && (
                      <svg viewBox="0 0 24 24" aria-hidden="true" focusable="false">
                        <path d="M5 12.5l4.5 4.5L19 7.5" fill="none" stroke="currentColor" strokeWidth="2.6" strokeLinecap="round" strokeLinejoin="round" />
                      </svg>
                    )}
                  </button>
                );
              })
            )}
          </div>

          {zuletztMitglieder.length > 0 && (
            <div className="kiosk-zuletzt">
              <div className="gruppen-kopf">Zuletzt an der Theke</div>
              <div className="chips">
                {zuletztMitglieder.map((m) => (
                  <button
                    key={m.id}
                    type="button"
                    aria-pressed={gewaehlt?.id === m.id}
                    onClick={() => waehle(m)}
                  >
                    {m.vorname} {m.nachname.charAt(0)}.
                  </button>
                ))}
              </div>
            </div>
          )}
        </section>

        <section ref={getraenkeBereich} tabIndex={-1} className="kiosk-was" aria-labelledby="k2">
          {gewaehlt && (
            <button type="button" className="kiosk-knopf kiosk-mobil person-wechseln" disabled={laeuft} onClick={() => waehle(null)}>
              <strong>{gewaehlt.vorname} {gewaehlt.nachname}{uebernahme}</strong>{" "}
              <span>Person ändern</span>
            </button>
          )}
          <div className="kiosk-artikelkopf">
            <h2 id="k2"><span className="schritt">2</span>Was?</h2>
            {weitere > 0 && (
              <div className="kiosk-mehr">
                <button
                  type="button"
                  onClick={() => kacheln.current?.scrollBy({ top: kacheln.current.clientHeight * 0.8, behavior: "smooth" })}
                >
                  <svg viewBox="0 0 24 24" aria-hidden="true" focusable="false">
                    <path d="M6 9.5l6 6 6-6" fill="none" stroke="currentColor" strokeWidth="2.4" strokeLinecap="round" strokeLinejoin="round" />
                  </svg>
                  {weitere === 1 ? "1 weiterer" : `${weitere} weitere`}
                </button>
              </div>
            )}
          </div>
          <div className="kiosk-kachelrahmen">
            <ul
              ref={kacheln}
              className="kiosk-kacheln"
              style={{ "--zeilen": Math.max(3, Math.ceil(artikel.length / 2)) } as CSSProperties}
            >
              {artikel.map((a) => {
                const menge = korb[a.id] ?? 0;
                return (
                  <li key={a.id} className={menge > 0 ? "an" : undefined}>
                    <button data-laden
                      type="button"
                      className="kachel-knopf"
                      disabled={laeuft || menge >= MAX_DRINK_QUANTITY}
                      onPointerDown={() => druckAn(a.id)}
                      onPointerCancel={druckAus}
                      onPointerUp={druckAus}
                      onPointerLeave={druckAus}
                      onContextMenu={(e) => e.preventDefault()}
                      onClick={() => tippen(a.id)}
                    >
                      <span className="name">{a.name}</span>
                      <span className="preis">{formatCents(a.preis_cent)}</span>
                      {/* Ohne aria-label: der Name des Knopfs ist der sichtbare
                          Text plus dieser Zusatz, so passt er zu dem, was man
                          sieht (WCAG 2.5.3). */}
                      <span className="sr-only">{` hinzufügen${menge > 0 ? `, ${menge} gewählt` : ""}`}</span>
                    </button>
                    {/* Das Plus gehört zur Kachel: wer darauf tippt, trifft den
                        Kachel-Knopf darunter. Nur das Minus ist ein eigener Knopf. */}
                    {menge > 0 ? (
                      <div className="kiosk-stepper">
                        <button
                          type="button"
                          className="weniger"
                          aria-label={`${a.name}: eins weniger`}
                          disabled={laeuft}
                          onClick={() => aendern(a.id, -1)}
                        >
                          <svg viewBox="0 0 24 24" aria-hidden="true" focusable="false">
                            <path d={MINUS} fill="none" stroke="currentColor" strokeWidth="2.6" strokeLinecap="round" />
                          </svg>
                        </button>
                        <output key={menge} className="zahl" aria-hidden="true">{menge}</output>
                        <svg className="plus" viewBox="0 0 24 24" aria-hidden="true" focusable="false">
                          <path d={PLUS} fill="none" stroke="currentColor" strokeWidth="2.6" strokeLinecap="round" />
                        </svg>
                      </div>
                    ) : (
                      <span className="kiosk-plus" aria-hidden="true">
                        <svg viewBox="0 0 24 24" focusable="false">
                          <path d={PLUS} fill="none" stroke="currentColor" strokeWidth="2.6" strokeLinecap="round" />
                        </svg>
                      </span>
                    )}
                  </li>
                );
              })}
            </ul>
          </div>
          <button type="button" className="knopf haupt kiosk-mobil kiosk-los"
            disabled={laeuft || positionen.length === 0} onClick={() => setKasseOffen(true)}>
            Zur Kasse · {formatCents(summe)}
          </button>
        </section>

        <section className="kiosk-eintragen" aria-labelledby="k3">
          <h2 id="k3" ref={kassenTitel} tabIndex={-1}><span className="schritt">3</span>Eintragen</h2>

          {meldung?.ok ? (
            <div className="kiosk-fertig hinweis erfolg" role="status">
              <svg viewBox="0 0 24 24" aria-hidden="true" focusable="false">
                <path d="M5 12.5l4.5 4.5L19 7.5" fill="none" stroke="currentColor" strokeWidth="2.6" strokeLinecap="round" strokeLinejoin="round" />
              </svg>
              {meldung.text}
            </div>
          ) : (
            <>
              <div className="fuer">für</div>
              <div key={gewaehlt?.id} className={gewaehlt ? "wer" : "wer unbesetzt"}>{gewaehlt ? `${gewaehlt.vorname} ${gewaehlt.nachname}` : "Noch niemand gewählt"}</div>

              {uebernahme}
              {positionen.length === 0 ? (
                <p className="leer-klein">Getränke antippen – jedes Tippen zählt eins dazu.</p>
              ) : (
                <ul className="posten">
                  {positionen.map((a) => (
                    <li key={a.id}>
                      <span>{a.name} × {korb[a.id]}</span>
                      <b>{formatCents((korb[a.id] ?? 0) * a.preis_cent)}</b>
                    </li>
                  ))}
                </ul>
              )}
              <button type="button" className="kiosk-knopf kiosk-mobil" disabled={laeuft} onClick={() => setKasseOffen(false)}>
                Getränke ändern
              </button>
              <div className="zusammen">
                <span>{anzahl ? `${anzahl} Artikel` : "Zusammen"}</span>
                <b className="tnum">{formatCents(summe)}</b>
              </div>

              {meldung && !meldung.ok && (
                <div className="hinweis fehler" role="status">{meldung.text}</div>
              )}

              <button
                type="button"
                className="knopf haupt kiosk-los"
                disabled={laeuft || !gewaehlt || positionen.length === 0}
                onClick={eintragen}
              >
                <KnopfInhalt laedt={laeuft} ladetext="Wird eingetragen…">
                  {gewaehlt ? `Für ${gewaehlt.vorname} eintragen` : "Erst den Namen wählen"}
                </KnopfInhalt>
              </button>
              <div className="fussnote">Wird mit der Monatsabrechnung eingezogen</div>
            </>
          )}
        </section>
      </div>
    </div>
  );
}
