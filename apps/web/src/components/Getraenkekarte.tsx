"use client";

import { useRouter } from "next/navigation";
import { useEffect, useState, useTransition, type ReactNode } from "react";
import {
  basketReminder, basketSummary, canVoidSelf, changeBasket,
  ENTNAHMEQUELLE, entnahmeStornoHinweis, formatCents, MAX_DRINK_QUANTITY, parseBasket, type DrinkBasket,
  type Entnahme, type GetraenkekartenZeile,
} from "@tcm/core";
import { getraenkBuchen, getraenkStornieren, getraenkeAktualisieren } from "@/app/verein/getraenke/aktionen";
import { Fehlerzustand } from "@/components/Fehlerzustand";
import { Rueckfrage } from "@/components/Rueckfrage";
import { LeisteUnten, meldungZeigen, Rueckmeldung, type Meldung } from "@/components/Rueckmeldung";
import { haeufigGewaehlt, kartenAbschnitte, korbEintragen } from "@/lib/verein";
import { KnopfInhalt } from "@/components/KnopfInhalt";


const ZEITPUNKT = new Intl.DateTimeFormat("de-DE", {
  weekday: "short", day: "2-digit", month: "2-digit", hour: "2-digit", minute: "2-digit",
  timeZone: "Europe/Berlin",
});
const MARKIERT_MS = 5000;

/**
 * Die Getraenkekarte (docs/design/ios-stil.md, Abschnitt 4; TCM-42)
 *
 * Je Kategorie eine Gruppe mit Steppern wie in iOS: ohne Menge ein gefülltes
 * Plus in blue, mit Menge eine blueSoft-Kapsel −/Zahl/+. Man sammelt, was man genommen hat, und traegt es
 * ueber die Leiste auf einmal ein. Gebucht wird weiter je Artikel ueber
 * getraenkBuchen. Nur abgelehnte und noch nicht gesendete Positionen
 * bleiben für den nächsten Versuch im Korb.
 *
 * Mit "+" ist noch nichts gebucht (U17). Damit niemand mit vollem Korb geht
 * und glaubt, es sei eingetragen: Die Leiste sagt "noch nicht eingetragen",
 * der Korb liegt im sessionStorage dieses Tabs (je Konto) und ist nach einem
 * Seitenwechsel oder Neuladen wieder da, und wer die Seite mit vollem Korb
 * verlaesst, wird gefragt. Waehrend des Sendens ist die Karte gesperrt, sonst
 * ueberschriebe das Ergebnis die neuen Eingaben (B18).
 *
 * Bestätigte Entnahmen lassen sich im Toast zurücknehmen. Eine unklare
 * Buchung steht bei „Zuletzt“, damit der Hinweis das Nachladen nicht verdeckt.
 */
export function Getraenkekarte({
  artikel: karte,
  buchungen: entnahmen,
  children,
  stornoFensterMinuten,
  kontoId,
}: {
  artikel: GetraenkekartenZeile[] | null;
  /** null bedeutet, dass der Stand fehlt. Dann entfällt auch die Monatssumme. */
  buchungen: Entnahme[] | null;
  children: ReactNode;
  /**
   * Nur fuer den Satz unter "Zuletzt" (entnahmeStornoHinweis); null, wenn die
   * Karte keine Minuten nennt. Ob eine Zeile zuruecknehmbar ist, sagt
   * stornierbar_bis.
   */
  stornoFensterMinuten: number | null;
  /**
   * Fuer den Speicherschluessel: wer sich im selben Tab neu anmeldet, sieht
   * nicht den Korb des anderen.
   */
  kontoId: string;
}) {
  const [meldung, setMeldung] = useState<Meldung | null>(null);
  /**
   * Was hervorgehoben wird: die IDs, die es vor dem Eintragen schon gab (alles
   * andere ist neu), oder die eine zurueckgenommene Zeile.
   */
  const [markiert, setMarkiert] = useState<{ vorher: Set<string> } | { id: string } | null>(null);
  const [korb, setKorb] = useState<DrinkBasket>({});
  const [fehlgeschlagen, setFehlgeschlagen] = useState<string[]>([]);
  const [standVeraltet, setStandVeraltet] = useState(false);
  const artikel = karte ?? [];
  const buchungen = entnahmen ?? [];
  const [laeuft, starte] = useTransition();
  const speicher = `tcm-getraenkekorb:${kontoId}`;
  /** Ob der gemerkte Korb schon gelesen ist - vorher wird nichts geschrieben. */
  const [geladen, setGeladen] = useState(false);
  /** Ziel eines Links, den jemand mit vollem Korb angeklickt hat: dann steht die Rückfrage offen. */
  const [verlassenNach, setVerlassenNach] = useState<string | null>(null);
  const router = useRouter();

  const { lines: gewaehlt, count: stueck, totalCents: betrag } = basketSummary(artikel, korb);
  const auswahl = `${stueck} ${stueck === 1 ? "Getränk" : "Getränke"} · ${gewaehlt.length} ${gewaehlt.length === 1 ? "Sorte" : "Sorten"}`;
  const haeufig = haeufigGewaehlt(artikel, buchungen);
  const abschnitte = kartenAbschnitte(artikel);

  // Merken - erst nachdem der gemerkte Korb gelesen ist, sonst loeschte der
  // erste Lauf ihn mit dem leeren Anfangszustand. Als State, nicht als Ref:
  // im Strict Mode laufen die Effekte doppelt, und eine Ref waere beim
  // zweiten Lauf schon gesetzt.
  useEffect(() => {
    if (!geladen) return;
    try {
      if (Object.keys(korb).length === 0) sessionStorage.removeItem(speicher);
      else sessionStorage.setItem(speicher, JSON.stringify(korb));
    } catch {
      // Ohne Speicher bleibt der Korb eben nur, solange die Seite offen ist.
    }
  }, [korb, speicher, geladen]);

  useEffect(() => {
    try {
      setKorb(parseBasket(sessionStorage.getItem(speicher)));
    } catch {
      // siehe oben
    }
    setGeladen(true);
  }, [speicher]);

  // Rueckfrage beim Verlassen mit vollem Korb: Schliessen und Neuladen fragt
  // der Browser selbst, interne Links fangen wir vor dem Router ab und fragen
  // im Aktionsblatt statt mit window.confirm (TCM-55).
  useEffect(() => {
    if (stueck === 0) return;

    function vorDemEntladen(e: BeforeUnloadEvent) {
      e.preventDefault();
      e.returnValue = "";
    }
    function beimKlick(e: MouseEvent) {
      if (e.defaultPrevented || e.button !== 0 || e.metaKey || e.ctrlKey || e.shiftKey || e.altKey) return;
      const link = e.target instanceof Element ? e.target.closest("a[href]") : null;
      if (!(link instanceof HTMLAnchorElement) || link.target === "_blank" || link.hasAttribute("download")) return;
      const ziel = new URL(link.href, window.location.href);
      if (ziel.origin === window.location.origin && ziel.pathname === window.location.pathname) return;
      e.preventDefault();
      e.stopPropagation();
      setVerlassenNach(ziel.pathname + ziel.search + ziel.hash);
    }

    window.addEventListener("beforeunload", vorDemEntladen);
    document.addEventListener("click", beimKlick, true);
    return () => {
      window.removeEventListener("beforeunload", vorDemEntladen);
      document.removeEventListener("click", beimKlick, true);
    };
  }, [stueck]);

  function verlassen() {
    if (!verlassenNach) return;
    setVerlassenNach(null);
    router.push(verlassenNach);
  }

  function aendern(id: string, um: number, knopf?: HTMLElement) {
    // Waehrend des Sendens gesperrt: das Ergebnis setzt den Korb neu (B18).
    if (laeuft) return;
    setMeldung(null);
    setKorb((k) => changeBasket(k, id, um));
    setFehlgeschlagen((alt) => alt.filter((art) => art !== id));
    // Mit dem ersten Getraenk erscheint unten die Leiste und kann die Kachel
    // verdecken, die man gerade angetippt hat. Nach dem Zeichnen rueckt sie
    // darueber - scroll-margin-bottom haelt den Abstand zur Leiste (U72).
    const kachel = knopf?.closest("li");
    // Das letzte Minus verschwindet mit der Menge: der Fokus geht aufs Plus.
    const aufsPlus = um < 0 && (korb[id] ?? 0) <= 1;
    if (kachel) {
      requestAnimationFrame(() => {
        if (aufsPlus) kachel.querySelector<HTMLButtonElement>("button.mehr")?.focus();
        const ruhig = window.matchMedia("(prefers-reduced-motion: reduce)").matches;
        kachel.scrollIntoView({ block: "nearest", behavior: ruhig ? "auto" : "smooth" });
      });
    }
  }

  useEffect(() => {
    if (!markiert) return;
    const uhr = setTimeout(() => setMarkiert(null), MARKIERT_MS);
    return () => clearTimeout(uhr);
  }, [markiert]);

  const istMarkiert = (id: string) =>
    markiert !== null && ("id" in markiert ? markiert.id === id : !markiert.vorher.has(id));

  useEffect(() => {
    // Nach dem Nachladen kann die Monatskarte wegfallen oder wieder Platz einnehmen.
    if (!meldung || meldung.ok || laeuft) return;
    const block = window.matchMedia("(min-width: 1024px)").matches ? "center" : "start";
    document.getElementById("h-zuletzt")?.scrollIntoView({ block, behavior: "instant" });
  }, [meldung, laeuft, standVeraltet]);

  async function nachladen() {
    try {
      await getraenkeAktualisieren();
      setStandVeraltet(false);
    } catch {
      setStandVeraltet(true);
    }
  }

  function eintragen() {
    const vorher = new Set(buchungen.map((b) => b.id));
    starte(async () => {
      const { bericht, neu, rest, unbestaetigt } = await korbEintragen(
        gewaehlt, korb, getraenkBuchen, "Prüfe „Zuletzt“, bevor du das Getränk erneut auswählst.",
      );
      setFehlgeschlagen(Object.keys(rest));
      setKorb(rest);
      setMeldung(bericht.ok ? null : bericht);
      // Nur eindeutig bestätigte Buchungen lassen sich im Toast zurücknehmen.
      if (neu.length) meldungZeigen(bericht.ok ? bericht : {
        ok: true, text: `${neu.length} von ${gewaehlt.length} Einträgen bestätigt.`,
      }, {
        label: "Rückgängig",
        ausfuehren: async () => {
          const r = await Promise.all(neu.map((id) => getraenkStornieren(id)));
          const fehler = r.find((x) => !x.ok);
          return fehler ? { ok: false, text: fehler.meldung } : { ok: true, text: "Zurückgenommen." };
        },
      });
      if (unbestaetigt) await nachladen();
      else if (neu.length) setStandVeraltet(false);
      if (neu.length || unbestaetigt) setMarkiert({ vorher });
    });
  }

  function zuruecknehmen(id: string) {
    starte(async () => {
      const r = await getraenkStornieren(id);
      setMeldung({ ok: r.ok, text: r.meldung });
      if (r.ok) setMarkiert({ id });
    });
  }

  return (
    <>
      {entnahmen && !standVeraltet && children}

      {verlassenNach && stueck > 0 && (
        <Rueckfrage name="Seite verlassen?" onAbbrechen={() => setVerlassenNach(null)}>
          <span>
            <strong>{basketReminder(stueck, betrag)}</strong> Gebucht wird erst mit „Eintragen“. Die
            Auswahl bleibt in diesem Tab gemerkt.
          </span>
          <span className="knopfreihe">
            <button type="button" className="knopf haupt klein" onClick={verlassen}>
              Seite verlassen
            </button>
            <button type="button" className="knopf leise klein" onClick={() => setVerlassenNach(null)} autoFocus>
              Weiter auswählen
            </button>
          </span>
        </Rueckfrage>
      )}

      <div className="getraenke-haupt">
      {!karte && <Fehlerzustand kompakt titel="Die Getränkekarte ließ sich nicht laden." nachladen={nachladen} />}
      {haeufig.length > 0 && (
        <section className="haeufig-gewaehlt" aria-label="Häufig gewählt">
          <strong>Häufig gewählt</strong>
          {haeufig.map((a) => (
            <button
              key={a.id}
              type="button"
              className="knopf"
              disabled={laeuft || (korb[a.id] ?? 0) >= MAX_DRINK_QUANTITY}
              onClick={() => aendern(a.id, 1)}
            >
              + {a.name} · {formatCents(a.preis_cent)}
            </button>
          ))}
        </section>
      )}
      {abschnitte.map((g, i) => (
        <section key={g.titel} className="gruppen-abschnitt" aria-labelledby={`h-karte-${i}`}>
          <div className="karte-kopfzeile">
            <h2 className="gruppen-kopf" id={`h-karte-${i}`}>{g.titel}</h2>
            {i === 0 && <span className="nur-rechner">Mit + auswählen, rechts eintragen</span>}
          </div>
          <ul className="gruppe getraenke-liste">
            {g.artikel.map((a) => {
              const menge = korb[a.id] ?? 0;
              return (
                <li key={a.id} className={`gruppen-zeile${menge > 0 ? " gewaehlt" : ""}`}>
                  <span className="artikel-symbol" aria-hidden="true"><Zeichen d={artikelSymbol(a.name, g.titel)} /></span>
                  <span className="titel">
                    {a.name}
                    <small>
                      {formatCents(a.preis_cent)}
                      {a.beschreibung ? ` · ${a.beschreibung}` : ""}
                    </small>
                    {fehlgeschlagen.includes(a.id) && <small className="eintrag-fehlt">Nicht eingetragen</small>}
                  </span>
                  {/* Ohne Menge ein gefülltes Plus, mit Menge eine Kapsel −/Zahl/+.
                      Das Plus bleibt dasselbe Element, damit der Fokus beim
                      ersten Tippen nicht verloren geht. */}
                  <span className={`stepper${menge > 0 ? " an" : ""}`}>
                    {menge > 0 ? (
                      <>
                        <button
                          type="button"
                          className="weniger"
                          aria-label={`${a.name}: eins weniger`}
                          disabled={laeuft}
                          onClick={(e) => aendern(a.id, -1, e.currentTarget)}
                        >
                          <Zeichen d="M6 12h12" />
                        </button>
                        <output aria-label={`${menge} gewählt, noch nicht eingetragen`}>
                          <span key={menge}>{menge}</span>
                        </output>
                      </>
                    ) : (
                      // Am Rechner steht die Kapsel immer da (Board Getränke), mit 0
                      <span className="null-anzeige" aria-hidden="true"><span className="weniger-leer"><Zeichen d="M6 12h12" /></span><span>0</span></span>
                    )}
                    <button
                      type="button"
                      className="mehr"
                      aria-label={`${a.name}: eins mehr`}
                      disabled={laeuft || menge >= MAX_DRINK_QUANTITY}
                      onClick={(e) => aendern(a.id, 1, e.currentTarget)}
                    >
                      <Zeichen d="M12 6v12M6 12h12" />
                    </button>
                  </span>
                </li>
              );
            })}
          </ul>
          {i === abschnitte.length - 1 && (
            <p className="gruppen-fuss nur-einspaltig">Mit + sammelst du. Gebucht ist erst, was du unten einträgst.</p>
          )}
        </section>
      ))}
      </div>

      {/* Am Rechner rechts: was gewählt, aber noch nicht eingetragen ist (Board Getränke) */}
      <section className="korb-karte nur-rechner" aria-labelledby="h-korb">
        <div className="korb-kopf">
          <h2 id="h-korb">Noch nicht eingetragen</h2>
          <span aria-live="polite" aria-atomic="true">{stueck > 0 && `${auswahl} · ${formatCents(betrag)}`}</span>
        </div>
        {gewaehlt.length === 0 ? (
          <p className="korb-leer">Wähle links, was du genommen hast.</p>
        ) : (
          <ul>
            {gewaehlt.map((a) => (
              <li key={a.id}>
                <span><b>{korb[a.id] ?? 0}×</b> {a.name}</span>
                <b className="tnum">{formatCents((korb[a.id] ?? 0) * a.preis_cent)}</b>
              </li>
            ))}
          </ul>
        )}
        <button type="button" className="knopf haupt breit" onClick={eintragen} disabled={laeuft || stueck === 0}>
          <KnopfInhalt laedt={laeuft} ladetext="Wird eingetragen…">{`Eintragen${stueck > 0 ? ` · ${formatCents(betrag)}` : ""}`}</KnopfInhalt>
        </button>
      </section>

      <section className="gruppen-abschnitt" id="zuletzt" aria-labelledby="h-zuletzt">
        <h2 className="gruppen-kopf" id="h-zuletzt">Zuletzt</h2>
        <Rueckmeldung meldung={meldung} rolle="alert" />
        {!entnahmen || standVeraltet ? (
          <Fehlerzustand kompakt titel="Deine Entnahmen ließen sich nicht laden." nachladen={nachladen} />
        ) : buchungen.length === 0 ? (
          <ul className="gruppe">
            <li className="gruppen-zeile leer-zeile">Noch nichts entnommen.</li>
          </ul>
        ) : (
          <ul className="gruppe zuletzt">
            {buchungen.map((b) => {
              const storniert = Boolean(b.storniert_am);
              const stornierbar = canVoidSelf(b);

              return (
                <li
                  key={b.id}
                  className={[storniert && "zurueck", istMarkiert(b.id) && "markiert"].filter(Boolean).join(" ") || undefined}
                >
                  <span className="was">
                    <b>
                      {b.menge > 1 ? `${b.menge}× ` : ""}
                      {b.getraenk_name}
                    </b>
                    <small>
                      {ZEITPUNKT.format(new Date(b.angelegt_am))} · {ENTNAHMEQUELLE[b.quelle]?.bezeichnung ?? "App"}
                      {storniert ? " · zurückgenommen" : ""}
                    </small>
                  </span>
                  {stornierbar && (
                    <button data-laden
                      type="button"
                      className="leise-rot"
                      onClick={() => zuruecknehmen(b.id)}
                      disabled={laeuft}
                    >
                      Zurücknehmen
                    </button>
                  )}
                  <span className="betrag dpl tnum">{formatCents(b.summe_cent)}</span>
                </li>
              );
            })}
          </ul>
        )}
        <p className="gruppen-fuss">{entnahmeStornoHinweis(stornoFensterMinuten)}</p>
      </section>

      {/* Die Leiste zum Eintragen - am Telefon ueber der schwebenden Leiste */}
      {stueck > 0 && (
        <div className="eintragen-leiste nur-einspaltig" role="region" aria-label="Gewählte Getränke">
          <LeisteUnten art="eintragen" />
          <div aria-live="polite" aria-atomic="true">
            <b className="tnum">{formatCents(betrag)}</b>
            <small className="offen">{auswahl}</small>
            <small className="offen">Noch nicht eingetragen</small>
          </div>
          <button type="button" className="knopf haupt" onClick={eintragen} disabled={laeuft}>
            <KnopfInhalt laedt={laeuft} ladetext="Wird eingetragen…">Eintragen</KnopfInhalt>
          </button>
        </div>
      )}
    </>
  );
}

function Zeichen({ d }: { d: string }) {
  return (
    <svg viewBox="0 0 24 24" aria-hidden="true" focusable="false">
      <path d={d} fill="none" stroke="currentColor" strokeWidth="2.6" strokeLinecap="round" />
    </svg>
  );
}

/** Ein Symbol je Artikel: Kaffee, Bier, Snack oder Glas. */
function artikelSymbol(name: string, abschnitt: string): string {
  const n = name.toLowerCase();
  if (/kaffee|tee|cappuccino|espresso/.test(n)) return "M5 9h11v5a5 5 0 0 1-5 5h-1a5 5 0 0 1-5-5zM16 11h1.5a2 2 0 0 1 0 4H16M8 4v2M11 4v2";
  if (/bier|radler|wein|sekt/.test(n)) return "M8 3h8l-1 8a3 3 0 0 1-6 0zM12 14v6M9 20h6";
  if (/snack|essen/i.test(abschnitt) || /riegel|brezel|wurst|kuchen/.test(n)) return "M12 4a8 8 0 1 0 0 16 8 8 0 0 0 0-16zM9 9l6 6M15 9l-6 6";
  return "M7 3h10l-1.5 17h-7zM7.5 8h9";
}
