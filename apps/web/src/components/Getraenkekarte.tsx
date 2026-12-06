"use client";

import { useRouter } from "next/navigation";
import { useEffect, useState, useTransition } from "react";
import {
  basketAfterBatch, basketReminder, basketSummary, canVoidSelf, changeBasket, drinkBatchReport,
  formatCents, MAX_DRINK_QUANTITY, parseBasket, type DrinkBasket, type DrinkBatchResult,
} from "@tcm/core";
import { getraenkBuchen, getraenkStornieren } from "@/app/verein/getraenke/aktionen";
import { Rueckfrage } from "@/components/Rueckfrage";
import { Toast, type Meldung } from "@/components/Toast";
import { kartenAbschnitte } from "@/lib/verein";

interface Artikel {
  id: string;
  name: string;
  description: string | null;
  price_cents: number;
  category?: string | null;
}

interface Buchung {
  id: string;
  item_name: string;
  quantity: number;
  unit_price_cents: number;
  total_cents: number | null;
  source: string;
  created_at: string;
  voided_at: string | null;
}

const ZEITPUNKT = new Intl.DateTimeFormat("de-DE", {
  weekday: "short", day: "2-digit", month: "2-digit", hour: "2-digit", minute: "2-digit",
  timeZone: "Europe/Berlin",
});
const QUELLE: Record<string, string> = { kiosk: "Theke", bar_duty: "Thekendienst", app: "App" };
const MARKIERT_MS = 5000;

/**
 * Die Getraenkekarte (docs/design/ios-stil.md, Abschnitt 4; TCM-42)
 *
 * Je Kategorie eine Gruppe mit Steppern wie in iOS: ohne Menge ein gefülltes
 * Plus in blue, mit Menge eine blueSoft-Kapsel −/Zahl/+. Man sammelt, was man genommen hat, und traegt es
 * ueber die Leiste auf einmal ein. Gebucht wird weiter je Artikel ueber
 * getraenkBuchen - es gibt keinen Sammelauftrag. Schlaegt einer fehl, sagt
 * die Meldung welcher, und er bleibt zum erneuten Versuch gewaehlt.
 *
 * Mit "+" ist noch nichts gebucht (U17). Damit niemand mit vollem Korb geht
 * und glaubt, es sei eingetragen: Die Leiste sagt "noch nicht eingetragen",
 * der Korb liegt im sessionStorage dieses Tabs (je Konto) und ist nach einem
 * Seitenwechsel oder Neuladen wieder da, und wer die Seite mit vollem Korb
 * verlaesst, wird gefragt. Waehrend des Sendens ist die Karte gesperrt, sonst
 * ueberschriebe das Ergebnis die neuen Eingaben (B18).
 *
 * Die Rueckmeldung kommt unten als Toast, und die neuen oder
 * zurueckgenommenen Zeilen unter "Zuletzt" sind kurz hervorgehoben (U16).
 */
export function Getraenkekarte({
  artikel,
  buchungen,
  stornoFensterMinuten,
  kontoId,
}: {
  artikel: Artikel[];
  buchungen: Buchung[];
  stornoFensterMinuten: number;
  /** Fuer den Speicherschluessel: wer sich im selben Tab neu anmeldet, sieht nicht den Korb des Vorgaengers. */
  kontoId: string;
}) {
  const [meldung, setMeldung] = useState<Meldung | null>(null);
  /**
   * Was hervorgehoben wird: die IDs, die es vor dem Eintragen schon gab (alles
   * andere ist neu), oder die eine zurueckgenommene Zeile.
   */
  const [markiert, setMarkiert] = useState<{ vorher: Set<string> } | { id: string } | null>(null);
  const [korb, setKorb] = useState<DrinkBasket>({});
  const [laeuft, starte] = useTransition();
  const speicher = `tcm-getraenkekorb:${kontoId}`;
  /** Ob der gemerkte Korb schon gelesen ist - vorher wird nichts geschrieben. */
  const [geladen, setGeladen] = useState(false);
  /** Ziel eines Links, den jemand mit vollem Korb angeklickt hat: dann steht die Rückfrage offen. */
  const [verlassenNach, setVerlassenNach] = useState<string | null>(null);
  const router = useRouter();

  const { lines: gewaehlt, count: stueck, totalCents: betrag } = basketSummary(artikel, korb);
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

  function eintragen() {
    const vorher = new Set(buchungen.map((b) => b.id));
    starte(async () => {
      const ergebnisse: (DrinkBatchResult & { id: string })[] = [];
      // Nacheinander, in der Reihenfolge der Karte - so liest sich auch die Meldung.
      for (const a of gewaehlt) {
        const menge = korb[a.id] ?? 0;
        const r = await getraenkBuchen(a.id, menge);
        ergebnisse.push({ id: a.id, name: a.name, quantity: menge, ok: r.ok, message: r.meldung });
      }
      setMeldung(drinkBatchReport(ergebnisse));
      if (ergebnisse.some((e) => e.ok)) setMarkiert({ vorher });
      // Was geklappt hat, verlaesst den Korb; was nicht, bleibt fuer einen neuen Versuch.
      setKorb(basketAfterBatch(ergebnisse));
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
      <Toast meldung={meldung} onSchliessen={() => setMeldung(null)} />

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
      {abschnitte.map((g, i) => (
        <section key={g.titel} className="gruppen-abschnitt" aria-labelledby={`h-karte-${i}`}>
          <h2 className="gruppen-kopf" id={`h-karte-${i}`}>{g.titel}</h2>
          <ul className="gruppe getraenke-liste">
            {g.artikel.map((a) => {
              const menge = korb[a.id] ?? 0;
              return (
                <li key={a.id} className={`gruppen-zeile${menge > 0 ? " gewaehlt" : ""}`}>
                  <span className="titel">
                    {a.name}
                    <small>
                      {formatCents(a.price_cents)}
                      {a.description ? ` · ${a.description}` : ""}
                    </small>
                  </span>
                  {/* Ohne Menge ein gefülltes Plus, mit Menge eine Kapsel −/Zahl/+.
                      Das Plus bleibt dasselbe Element, damit der Fokus beim
                      ersten Tippen nicht verloren geht. */}
                  <span className={`stepper${menge > 0 ? " an" : ""}`}>
                    {menge > 0 && (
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
                        <output aria-label={`${menge} gewählt, noch nicht eingetragen`}>{menge}</output>
                      </>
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
            <p className="gruppen-fuss">Mit + sammelst du. Gebucht ist erst, was du unten einträgst.</p>
          )}
        </section>
      ))}
      </div>

      <section className="gruppen-abschnitt" id="zuletzt" aria-labelledby="h-zuletzt">
        <h2 className="gruppen-kopf" id="h-zuletzt">Zuletzt</h2>
        {buchungen.length === 0 ? (
          <ul className="gruppe">
            <li className="gruppen-zeile leer-zeile">Noch nichts entnommen.</li>
          </ul>
        ) : (
          <ul className="gruppe zuletzt">
            {buchungen.map((b) => {
              const storniert = Boolean(b.voided_at);
              const stornierbar =
                !storniert &&
                canVoidSelf(
                  {
                    id: b.id,
                    memberId: "",
                    drinkItemId: "",
                    quantity: b.quantity,
                    unitPriceCents: b.unit_price_cents,
                    createdAt: b.created_at,
                    voidedAt: b.voided_at,
                  },
                  stornoFensterMinuten,
                );

              return (
                <li
                  key={b.id}
                  className={[storniert && "zurueck", istMarkiert(b.id) && "markiert"].filter(Boolean).join(" ") || undefined}
                >
                  <span className="was">
                    <b>
                      {b.quantity > 1 ? `${b.quantity}× ` : ""}
                      {b.item_name}
                    </b>
                    <small>
                      {ZEITPUNKT.format(new Date(b.created_at))} · {QUELLE[b.source] ?? "App"}
                      {storniert ? " · zurückgenommen" : ""}
                    </small>
                  </span>
                  {stornierbar && (
                    <button
                      type="button"
                      className="leise-rot"
                      onClick={() => zuruecknehmen(b.id)}
                      disabled={laeuft}
                    >
                      Zurücknehmen
                    </button>
                  )}
                  <span className="betrag dpl tnum">{formatCents(b.total_cents ?? 0)}</span>
                </li>
              );
            })}
          </ul>
        )}
        <p className="gruppen-fuss">
          Eine Entnahme lässt sich {stornoFensterMinuten} Minuten lang selbst zurücknehmen. Danach
          hilft der Vorstand weiter.
        </p>
      </section>

      {/* Die Leiste zum Eintragen - am Telefon ueber der schwebenden Leiste */}
      {stueck > 0 && (
        <div className="eintragen-leiste" role="region" aria-label="Gewählte Getränke">
          <div aria-live="polite">
            <b>
              {stueck} {stueck === 1 ? "Getränk" : "Getränke"} · {formatCents(betrag)}
            </b>
            <small className="offen">Noch nicht eingetragen</small>
          </div>
          <button type="button" className="knopf haupt" onClick={eintragen} disabled={laeuft}>
            {laeuft ? "Wird eingetragen…" : "Eintragen"}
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
