"use client";

import Link from "next/link";
import { useRouter } from "next/navigation";
import { useEffect, useMemo, useRef, useState, useTransition, type MouseEvent } from "react";
import {
  CHARGE_KIND_LABEL, CHARGE_KINDS, FORDERUNGSSTAND, LASTSCHRIFTSTAND, RUECKGABEFOLGE, ZAHLUNGSWEG,
  beschriftung, formatCents, formatCentsZahl, isoDateLabel,
  type ForderungAkte, type ForderungUebersichtZeile, type ForderungVerlaufEintrag, type Forderungsart,
} from "@tcm/core";
import {
  forderungAkteLaden, forderungenErlassen, forderungErlassen, forderungStornieren, rueckgabeAufloesen,
  zahlungenErfassen, zahlungErfassen, zahlungZuruecknehmen, type HandWeg,
} from "@/app/admin/finanzen/aktionen";
import { meldungZeigen, mitAntwort, Rueckmeldung, useNochOffen } from "@/components/Rueckmeldung";
import { STAENDE } from "@/lib/forderungen";


/** Rückläufer und offene Posten zuerst (Board Finanzen). */
const RANG: Record<string, number> = {
  zur_klaerung: 0, ruecklaeufer: 0, offen: 1, angekuendigt: 2, im_einzug: 3, bezahlt: 4, erlassen: 5, storniert: 6,
};

/**
 * Wo sich von Hand noch etwas tun lässt: offen, angekündigt (die Forderung
 * wird aus dem Entwurf genommen), Rückläufer und Klärung. Im Einzug, bezahlt,
 * erlassen und storniert nicht; das prüft die Datenbank noch einmal.
 */
const HANDGRIFF = new Set<string>(["offen", "angekuendigt", "ruecklaeufer", "zur_klaerung"]);
const handgriff = (f: { stand: string }) => HANDGRIFF.has(f.stand);

const KURZ = new Intl.DateTimeFormat("de-DE", { day: "2-digit", month: "2-digit", timeZone: "Europe/Berlin" });
const LANG = new Intl.DateTimeFormat("de-DE", { day: "numeric", month: "long", year: "numeric", timeZone: "Europe/Berlin" });

const jahrVon = (f: ForderungUebersichtZeile) => f.faellig_ab.slice(0, 4);
const stand = (wert: string) => beschriftung(FORDERUNGSSTAND, wert);
const artText = (art: string) => CHARGE_KIND_LABEL[art as Forderungsart] ?? art;
/** Ein Tag (ISO) oder Zeitstempel als „18. November 2026“. */
const tag = (d: string) => LANG.format(new Date(d.length === 10 ? `${d}T12:00:00Z` : d));

/**
 * Alle Forderungen als Tabelle mit Suche, Art, Stand und Zeitraum (Board
 * Finanzen, forderungen_uebersicht). Ein Klick öffnet rechts den Verlauf
 * (forderung_akte) und „Wie geht es weiter?“: als bezahlt vermerken (für
 * Überweiser), erlassen, stornieren; bei einer Klärung auch erneut einziehen.
 * Ein Rückläufer mit der Folge „Erneut einziehen“ geht ohne Zutun in den
 * nächsten Einzug. Eine Zahlung oder einen Erlass von Hand nimmt man hier auch
 * wieder zurück (zahlung_zuruecknehmbar, TCM-134).
 *
 * Mit den Kästchen lassen sich mehrere wählen: als bezahlt vermerken und
 * erlassen gehen dann in einem Zug (alle oder keine), Exportieren nimmt genau
 * die Auswahl.
 */
export function ForderungsTabelle({
  forderungen, jahr, artVorwahl, standVorwahl, forderungVorwahl,
}: {
  forderungen: ForderungUebersichtZeile[];
  jahr: number;
  artVorwahl?: Forderungsart | null;
  standVorwahl?: string;
  /** Diese Forderung steht beim Laden offen (Link vom Mitglied). */
  forderungVorwahl?: string;
}) {
  const [suche, setSuche] = useState("");
  const [art, setArt] = useState<string>(artVorwahl ?? "");
  const [standFilter, setStandFilter] = useState<string>(standVorwahl ?? "");
  // Eine Vorwahl des Stands (aus Kennzahl oder Aufgabe) zeigt alle Jahre,
  // sonst fiele ein Rückläufer aus dem Vorjahr aus der Ansicht. Ebenso eine
  // einzelne Forderung vom Mitglied.
  const [zeitraum, setZeitraum] = useState<string>(standVorwahl || forderungVorwahl ? "" : String(jahr));
  const suchfeld = useRef<HTMLInputElement>(null);
  const ausloeser = useRef<HTMLButtonElement | null>(null);
  const [gewaehlt, setGewaehlt] = useState<string | null>(forderungVorwahl ?? null);
  const [markiert, setMarkiert] = useState<Set<string>>(new Set());
  const [stapelMeldung, setStapelMeldung] = useState<string | null>(null);

  const jahre = useMemo(
    () => [...new Set([String(jahr), ...forderungen.map(jahrVon)])].sort().reverse(),
    [forderungen, jahr],
  );
  const sichtbar = useMemo(() => {
    const s = suche.trim().toLowerCase();
    return forderungen
      .filter((f) => (!art || f.art === art) && (!standFilter || f.stand === standFilter) && (!zeitraum || jahrVon(f) === zeitraum))
      .filter((f) => !s || `${f.person} ${f.bezeichnung}`.toLowerCase().includes(s))
      .sort((a, b) => (RANG[a.stand] ?? 9) - (RANG[b.stand] ?? 9) || b.faellig_ab.localeCompare(a.faellig_ab));
  }, [forderungen, suche, art, standFilter, zeitraum]);
  const auswahl = forderungen.find((f) => f.id === gewaehlt) ?? null;

  // Nur was in der Ansicht steht, zählt zur Auswahl.
  const markierteZeilen = sichtbar.filter((f) => markiert.has(f.id));
  const alleMarkiert = sichtbar.length > 0 && markierteZeilen.length === sichtbar.length;

  function umschalten(id: string) {
    setMarkiert((m) => {
      const neu = new Set(m);
      if (neu.has(id)) neu.delete(id); else neu.add(id);
      return neu;
    });
  }

  function csv(zeilenAuswahl: ForderungUebersichtZeile[] = sichtbar) {
    const zeilen = [["Person", "Wofür", "Art", "Fällig ab", "Betrag", "Stand", "Mandat"]].concat(
      zeilenAuswahl.map((f) => [
        f.person, f.bezeichnung, artText(f.art), f.faellig_ab,
        formatCentsZahl(f.betrag_cent), stand(f.stand).bezeichnung, f.hat_mandat ? "ja" : "nein",
      ]),
    );
    const text = zeilen.map((z) => z.map((w) => `"${String(w).replace(/"/g, '""')}"`).join(";")).join("\n");
    const url = URL.createObjectURL(new Blob(["﻿" + text], { type: "text/csv;charset=utf-8" }));
    const a = document.createElement("a");
    a.href = url;
    a.download = `forderungen-${zeitraum || "alle"}.csv`;
    a.click();
    URL.revokeObjectURL(url);
  }

  return (
    <div className={`fz-rahmen${auswahl ? " mit-detail" : ""}`}>
      <section className="fz-karte" aria-label="Forderungen">
        <div className="fz-leiste">
          <label className="fz-suche">
            <svg viewBox="0 0 24 24" aria-hidden="true" focusable="false"><path d="M11 18a7 7 0 1 0 0-14 7 7 0 0 0 0 14zM20 20l-4-4" fill="none" stroke="currentColor" strokeWidth="2" strokeLinecap="round" /></svg>
            <input ref={suchfeld} value={suche} onChange={(e) => setSuche(e.target.value)} placeholder="Person oder Zweck" aria-label="Person oder Zweck suchen" />
          </label>
          <label className="fz-wahl">
            <span>Art:</span>
            <select value={art} onChange={(e) => setArt(e.target.value)} aria-label="Art">
              <option value="">alle</option>
              {CHARGE_KINDS.map((k) => <option key={k} value={k}>{CHARGE_KIND_LABEL[k]}</option>)}
            </select>
          </label>
          <label className="fz-wahl">
            <span>Stand:</span>
            <select value={standFilter} onChange={(e) => setStandFilter(e.target.value)} aria-label="Stand">
              <option value="">alle</option>
              {STAENDE.map((s) => <option key={s} value={s}>{FORDERUNGSSTAND[s].bezeichnung}</option>)}
            </select>
          </label>
          <label className="fz-wahl">
            <span>Zeitraum:</span>
            <select value={zeitraum} onChange={(e) => setZeitraum(e.target.value)} aria-label="Zeitraum">
              <option value="">alle</option>
              {jahre.map((j) => <option key={j} value={j}>{j}</option>)}
            </select>
          </label>
          <button type="button" className="fz-csv" onClick={() => csv()}>
            <svg viewBox="0 0 24 24" aria-hidden="true" focusable="false"><path d="M12 4v11M7 10l5 5 5-5M5 20h14" fill="none" stroke="currentColor" strokeWidth="2" strokeLinecap="round" strokeLinejoin="round" /></svg>
            CSV
          </button>
        </div>

        {sichtbar.length === 0 ? (
          <p className="fz-leer">Keine Forderungen in dieser Ansicht.</p>
        ) : (
          <table className="fz-tabelle" aria-label="Forderungen">
            <thead>
              <tr>
                <th className="fz-haken">
                  <input
                    type="checkbox"
                    aria-label="Alle in dieser Ansicht auswählen"
                    checked={alleMarkiert}
                    onChange={() => setMarkiert(alleMarkiert ? new Set() : new Set(sichtbar.map((f) => f.id)))}
                  />
                </th>
                <th>Person</th><th>Wofür</th><th className="zahl">Betrag</th><th className="zahl">Stand</th>
              </tr>
            </thead>
            <tbody>
              {sichtbar.map((f) => {
                const s = stand(f.stand);
                return (
                  <tr
                    key={f.id}
                    aria-selected={f.id === gewaehlt}
                    onClick={() => setGewaehlt(f.id === gewaehlt ? null : f.id)}
                  >
                    <td className="fz-haken" onClick={(e) => e.stopPropagation()}>
                      <input
                        type="checkbox"
                        aria-label={`${f.person}, ${f.bezeichnung} auswählen`}
                        checked={markiert.has(f.id)}
                        onChange={() => { setStapelMeldung(null); umschalten(f.id); }}
                      />
                    </td>
                    <td>
                      <button ref={f.id === gewaehlt ? ausloeser : undefined} type="button" className="fz-name" aria-label={`${f.person}, ${f.bezeichnung} öffnen`}>
                        <b>{f.person}</b>
                      </button>
                      <small className={f.hat_mandat ? undefined : "ohne"}>
                        {f.hat_mandat ? "Mandat gültig" : "kein Mandat"}
                      </small>
                    </td>
                    <td>
                      <span>{f.bezeichnung}</span>
                      <small>{`${artText(f.art)} · fällig ab ${KURZ.format(new Date(`${f.faellig_ab}T12:00:00Z`))}`}</small>
                    </td>
                    <td className="zahl tnum"><b>{formatCents(f.betrag_cent)}</b></td>
                    <td className="zahl"><span className={`statusmarke ${s.ton}`}>{s.bezeichnung}</span></td>
                  </tr>
                );
              })}
            </tbody>
          </table>
        )}
        {stapelMeldung && <div className="hinweis erfolg fz-stapel-erfolg" role="status">{stapelMeldung}</div>}
        <p className="fz-fuss">{sichtbar.length} angezeigt · Rückläufer und offene Forderungen zuerst</p>
        {markierteZeilen.length > 0 && (
          <StapelLeiste
            zeilen={markierteZeilen}
            onExport={() => csv(markierteZeilen)}
            onFertig={(text) => { setMarkiert(new Set()); setStapelMeldung(text); }}
          />
        )}
      </section>

      {auswahl && <ForderungDetail key={auswahl.id} f={auswahl} onSchliessen={() => {
        setGewaehlt(null);
        (ausloeser.current ?? suchfeld.current)?.focus();
      }} />}
    </div>
  );
}

type Weg = "weiter" | "erneut" | "bezahlt" | "erlassen" | "storniert";

/** Womit „Wie geht es weiter?“ bei diesem Stand anfängt. */
const ersterWeg = (stand: string): Weg => (stand === "ruecklaeufer" ? "weiter" : stand === "zur_klaerung" ? "erneut" : "bezahlt");

/** Ein Eintrag aus forderung_akte als Zeile im Verlauf. */
function verlaufZeile(v: ForderungVerlaufEintrag): { titel: string; text: string; ton: "gruen" | "rot" | "grau" } {
  const wann = v.datum ? tag(v.datum) : tag(v.zeit);
  switch (v.art) {
    case "angelegt":
      return { titel: "Angelegt", text: tag(v.zeit), ton: "gruen" };
    case "lastschrift": {
      const l = beschriftung(LASTSCHRIFTSTAND, v.stand ?? "");
      return {
        titel: `Lastschrift · ${l.bezeichnung}`,
        text: [v.einzugstag ? `Abbuchung ${isoDateLabel(v.einzugstag)}` : null, v.gilt === false ? "nicht mehr dabei" : null]
          .filter(Boolean).join(" · "),
        ton: l.ton === "gruen" ? "gruen" : l.ton === "rot" ? "rot" : "grau",
      };
    }
    case "zahlung": {
      const weg = beschriftung(ZAHLUNGSWEG, v.weg ?? "").bezeichnung;
      const zurueck = (v.betrag_cent ?? 0) < 0;
      if (v.weg === "erlass") {
        return { titel: zurueck ? "Erlass zurückgenommen" : "Erlassen", text: [wann, v.notiz].filter(Boolean).join(" · "), ton: "grau" };
      }
      return {
        titel: zurueck ? "Zahlung zurückgenommen" : "Bezahlt",
        text: [`${weg}, ${wann}`, v.notiz, v.gebucht_von ? `von ${v.gebucht_von}` : null].filter(Boolean).join(" · "),
        ton: zurueck ? "rot" : "gruen",
      };
    }
    case "rueckgabe":
      return {
        titel: "Zurückgegeben",
        text: [
          wann, v.grund,
          v.folge ? `Folge: ${beschriftung(RUECKGABEFOLGE, v.folge).bezeichnung}` : null,
          v.aufloesung ? `geklärt: ${beschriftung(RUECKGABEFOLGE, v.aufloesung).bezeichnung}` : null,
          v.bankgebuehr_cent ? `Bankgebühr ${formatCents(v.bankgebuehr_cent)}` : null,
        ].filter(Boolean).join(" · "),
        ton: "rot",
      };
    case "storniert":
      return { titel: "Storniert", text: [tag(v.zeit), v.grund].filter(Boolean).join(" · "), ton: "grau" };
    default:
      return { titel: v.art, text: tag(v.zeit), ton: "grau" };
  }
}

/** Die Rückgabe, die die Forderung gerade in Klärung hält. */
function offeneKlaerung(akte: ForderungAkte | null): string | null {
  const r = [...(akte?.verlauf ?? [])].reverse().find((v) => v.art === "rueckgabe" && v.folge === "melden" && !v.aufloesung);
  // Beim Eintrag der Rückgabe ist id die Kennung der Rückgabe.
  return r?.id ?? null;
}

function ForderungDetail({ f, onSchliessen }: { f: ForderungUebersichtZeile; onSchliessen: () => void }) {
  const router = useRouter();
  const detail = useRef<HTMLElement>(null);
  const [akte, setAkte] = useState<ForderungAkte | null>(null);
  const [akteFehler, setAkteFehler] = useState<string | null>(null);
  const [weg, setWeg] = useState<Weg>(ersterWeg(f.stand));
  const [zahlweg, setZahlweg] = useState<HandWeg>("ueberweisung");
  const [grund, setGrund] = useState("");
  const [meldung, setMeldung] = useState<{ ok: boolean; text: string } | null>(null);
  // Zählt jede Buchung: Auch bei gleichem Stand kann eine andere Zahlung gelten.
  const [ladung, setLadung] = useState(0);
  const [laeuft, starte] = useTransition();
  const nochOffen = useNochOffen();
  // Die Akte ist jünger als die Tabelle: Was hier steht und geht, folgt ihr.
  const jetzt = akte?.stand ?? f.stand;
  const s = stand(jetzt);

  useEffect(() => {
    // In der einspaltigen Ansicht steht das Detail vor der langen Tabelle.
    if (detail.current && getComputedStyle(detail.current).position === "static") {
      detail.current.focus({ preventScroll: true });
      detail.current.scrollIntoView({ block: "start" });
    }
  }, [f.id, f.stand]);

  useEffect(() => {
    let aktuell = true;
    forderungAkteLaden(f.id).then((e) => {
      if (!aktuell) return;
      setAkteFehler(e.ok ? null : e.meldung);
      // Ohne Akte bleibt nichts vom alten Stand stehen.
      if (!e.ok) return setAkte(null);
      setAkte(e.akte);
      // „weiter“ und „erneut“ gibt es nur beim passenden Stand.
      setWeg((w) => (w === "weiter" || w === "erneut" ? ersterWeg(e.akte.stand) : w));
      if (e.akte.stand !== f.stand) router.refresh();
    });
    return () => { aktuell = false; };
    // Mit dem Stand ändern sich auch Verlauf und Handgriffe.
  }, [f.id, f.stand, ladung, router]);

  const klaerung = offeneKlaerung(akte);
  const braucheGrund = weg === "erlassen" || weg === "storniert";

  function uebernehmen() {
    if (weg === "weiter") { onSchliessen(); return; }
    starte(async () => {
      const e =
        weg === "bezahlt" ? await zahlungErfassen(f.id, zahlweg, "von Hand als bezahlt vermerkt")
        : weg === "erlassen" ? await forderungErlassen(f.id, grund)
        : weg === "storniert" ? await forderungStornieren(f.id, grund)
        : klaerung ? await rueckgabeAufloesen(klaerung, "erneut")
        : { ok: false, meldung: "Die Rückgabe zu dieser Forderung ließ sich nicht finden." };
      if (nochOffen.current) setMeldung({ ok: e.ok, text: e.meldung });
      else meldungZeigen({ ok: e.ok, text: e.meldung });
      // Der Grund gehört zu dieser Buchung, nicht zur nächsten.
      if (e.ok) setGrund("");
    });
  }

  function zuruecknehmen() {
    starte(async () => {
      const e = await mitAntwort(
        zahlungZuruecknehmen(f.id, akte?.ruecknehmbare_zahlung_id ?? null, grund, jetzt === "erlassen"));
      setLadung((n) => n + 1);
      if (!e.ok) return (nochOffen.current ? setMeldung : meldungZeigen)({ ok: false, text: e.meldung });
      setMeldung(null);
      setGrund("");
      meldungZeigen({ ok: true, text: e.meldung });
    });
  }

  return (
    <aside ref={detail} tabIndex={-1} className="fz-detail" aria-label={`Forderung von ${f.person}`}>
      <div className="fz-detail-kopf">
        <span className={`statusmarke ${s.ton}`}>{s.bezeichnung}</span>
        <button type="button" className="fz-zu" aria-label="Schließen" onClick={onSchliessen}>×</button>
      </div>
      <p className="fz-betrag tnum">{formatCents(f.betrag_cent)}</p>
      <p className="fz-wofuer">
        {f.bezeichnung} · <Link href={`/admin/mitglieder/${f.person_id}?von=forderungen&forderung=${f.id}`}>{f.person}</Link>
      </p>

      {akteFehler ? (
        <div className="hinweis fehler" role="alert">{akteFehler}</div>
      ) : (
        <ol className="fz-verlauf" aria-label="Verlauf" aria-busy={akte === null}>
          {(akte?.verlauf ?? []).map((v, i) => {
            const z = verlaufZeile(v);
            return <li key={`${v.art}-${v.id ?? i}`} className={z.ton}><b>{z.titel}</b><small>{z.text}</small></li>;
          })}
          {akte && handgriff({ stand: jetzt }) && (
            <li className="grau">
              <b>Einzug</b>
              <small>
                {f.einzugstag
                  ? `Abbuchung am ${isoDateLabel(f.einzugstag)}`
                  : jetzt === "zur_klaerung"
                    ? "Wartet auf die Klärung"
                    : f.hat_mandat ? "geht mit dem nächsten Einzug mit" : "Ohne Mandat: wartet, bis ein Mandat da ist"}
              </small>
            </li>
          )}
        </ol>
      )}

      {f.storno_grund && jetzt === "storniert" && <p className="fz-hinweis">Grund: {f.storno_grund}</p>}
      {jetzt === "im_einzug" && (
        <p className="fz-hinweis">
          Diese Forderung steckt in einer eingereichten Lastschrift. Ändern lässt sie sich erst, wenn die
          Lastschrift eingezogen oder zurückgegeben ist.
        </p>
      )}

      {meldung && <Rueckmeldung meldung={meldung} />}

      {!handgriff({ stand: jetzt }) && akte?.zahlung_zuruecknehmbar && (
        <fieldset className="fz-weiter">
          <legend>{jetzt === "erlassen" ? "Erlass zurücknehmen" : "Zahlung zurücknehmen"}</legend>
          <p className="fz-hinweis">
            Danach ist die Forderung wieder offen.
            {f.art === "schluesselpfand" && " Ist der Schlüssel schon zurück oder die Mitgliedschaft beendet, wird sie storniert, außer das Pfand war schon ausgezahlt."}
          </p>
          <input
            className="fz-grund" value={grund} maxLength={500} disabled={laeuft} onChange={(e) => setGrund(e.target.value)}
            placeholder="Grund, z. B. falsche Person" aria-label="Grund"
          />
          <button data-laden type="button" className="knopf leise breit" disabled={laeuft || grund.trim() === ""} onClick={zuruecknehmen}>
            {jetzt === "erlassen" ? "Erlass zurücknehmen" : "Zahlung zurücknehmen"}
          </button>
        </fieldset>
      )}

      {handgriff({ stand: jetzt }) && !meldung?.ok && (
        <fieldset className={`fz-weiter ${jetzt === "ruecklaeufer" || jetzt === "zur_klaerung" ? "rot" : ""}`}>
          <legend>Wie geht es weiter?</legend>
          {jetzt === "ruecklaeufer" && (
            <label className={weg === "weiter" ? "an" : undefined}>
              <input type="radio" name="weg" checked={weg === "weiter"} onChange={() => setWeg("weiter")} />
              <span><b>Im nächsten Einzug erneut</b><small>Kommt von selbst in den nächsten Einzug</small></span>
            </label>
          )}
          {jetzt === "zur_klaerung" && (
            <label className={weg === "erneut" ? "an" : undefined}>
              <input type="radio" name="weg" checked={weg === "erneut"} onChange={() => setWeg("erneut")} disabled={!klaerung} />
              <span><b>Im nächsten Einzug erneut</b><small>Klärt die Rückgabe für alle Forderungen der Lastschrift</small></span>
            </label>
          )}
          <label className={weg === "bezahlt" ? "an" : undefined}>
            <input type="radio" name="weg" checked={weg === "bezahlt"} onChange={() => setWeg("bezahlt")} />
            <span><b>Als bezahlt vermerken</b><small>Das Geld kam per Überweisung oder bar</small></span>
          </label>
          <label className={weg === "erlassen" ? "an" : undefined}>
            <input type="radio" name="weg" checked={weg === "erlassen"} onChange={() => setWeg("erlassen")} />
            <span><b>Erlassen</b><small>Die Forderung wird geschlossen, bleibt aber als Beleg</small></span>
          </label>
          <label className={weg === "storniert" ? "an" : undefined}>
            <input type="radio" name="weg" checked={weg === "storniert"} onChange={() => setWeg("storniert")} />
            <span><b>Stornieren</b><small>Die Forderung war ein Fehler und gilt nicht</small></span>
          </label>
          {jetzt === "angekuendigt" && weg !== "weiter" && weg !== "erneut" && (
            <p className="fz-hinweis">Steckt die Forderung in einem Einzug ohne Bankdatei, wird sie dort herausgenommen.</p>
          )}
          {weg === "bezahlt" && (
            <select className="fz-grund" value={zahlweg} onChange={(e) => setZahlweg(e.target.value as HandWeg)} aria-label="Wie bezahlt">
              <option value="ueberweisung">{ZAHLUNGSWEG.ueberweisung.bezeichnung}</option>
              <option value="bar">{ZAHLUNGSWEG.bar.bezeichnung}</option>
            </select>
          )}
          {braucheGrund && (
            <input
              className="fz-grund" value={grund} onChange={(e) => setGrund(e.target.value)}
              placeholder={weg === "erlassen" ? "Grund, z. B. Austritt" : "Grund, z. B. doppelt angelegt"} aria-label="Grund"
            />
          )}
          <button data-laden
            type="button" className="knopf haupt breit"
            disabled={laeuft || (braucheGrund && grund.trim() === "") || (weg === "erneut" && !klaerung)}
            onClick={uebernehmen}
          >
            Übernehmen
          </button>
        </fieldset>
      )}
    </aside>
  );
}

/**
 * Leiste unter der Tabelle, sobald etwas ausgewählt ist. Bezahlt und Erlassen
 * gehen nur, wo sich von Hand etwas tun lässt (offen, angekündigt,
 * Rückläufer, Klärung); der Rest wird übersprungen und so benannt.
 */
function StapelLeiste({ zeilen, onExport, onFertig }: {
  zeilen: ForderungUebersichtZeile[];
  onExport: () => void;
  onFertig: (meldung: string) => void;
}) {
  const [erlassen, setErlassen] = useState(false);
  /** Mit der Tastatur umgeschaltet: Der Fokus geht mit, statt mit dem Knopf zu verschwinden. */
  const [tastatur, setTastatur] = useState(false);
  const [grund, setGrund] = useState("");
  const [zahlweg, setZahlweg] = useState<HandWeg>("ueberweisung");
  const [meldung, setMeldung] = useState<{ ok: boolean; text: string } | null>(null);
  const [laeuft, starte] = useTransition();
  const moeglich = zeilen.filter(handgriff);
  const uebersprungen = zeilen.length - moeglich.length;
  const summe = zeilen.reduce((s, f) => s + f.betrag_cent, 0);
  const ids = moeglich.map((f) => f.id);

  function umschalten(e: MouseEvent, auf: boolean) {
    setTastatur(e.detail === 0);
    setErlassen(auf);
  }

  function ausfuehren(was: "bezahlt" | "erlassen") {
    starte(async () => {
      const r = was === "bezahlt" ? await zahlungenErfassen(ids, zahlweg) : await forderungenErlassen(ids, grund);
      setMeldung({ ok: r.ok, text: r.meldung });
      if (r.ok) { setTastatur(false); setErlassen(false); setGrund(""); onFertig(r.meldung); }
    });
  }

  return (
    <div className="fz-stapel" role="region" aria-label="Auswahl">
      <p className="fz-stapel-zahl">
        <span><b>{zeilen.length} ausgewählt</b> · <span className="tnum">{formatCents(summe)}</span></span>
        {uebersprungen > 0 && (
          <small>{uebersprungen} {uebersprungen === 1 ? "ist" : "sind"} nicht mehr offen und {uebersprungen === 1 ? "bleibt" : "bleiben"} beim Bezahlen und Erlassen außen vor</small>
        )}
      </p>
      {meldung && <Rueckmeldung meldung={meldung} />}
      {/* Eigene Schlüssel: Sonst zeigten „N erlassen“ und „Als bezahlt vermerken“ den Druck auf „Erlassen …“ und „Zurück“. */}
      {erlassen ? (
        <div className="fz-stapel-knoepfe">
          <input autoFocus={tastatur} className="fz-grund" value={grund} onChange={(e) => setGrund(e.target.value)} placeholder="Grund für alle, z. B. Austritt" aria-label="Grund für alle" />
          <button key="zurueck" type="button" className="knopf leise" onClick={(e) => umschalten(e, false)}>Zurück</button>
          <button key="erlassen" data-laden type="button" className="knopf gefahr" disabled={laeuft || grund.trim() === "" || ids.length === 0} onClick={() => ausfuehren("erlassen")}>
            {ids.length} erlassen
          </button>
        </div>
      ) : (
        <div className="fz-stapel-knoepfe">
          <select className="fz-grund" value={zahlweg} onChange={(e) => setZahlweg(e.target.value as HandWeg)} aria-label="Wie bezahlt">
            <option value="ueberweisung">{ZAHLUNGSWEG.ueberweisung.bezeichnung}</option>
            <option value="bar">{ZAHLUNGSWEG.bar.bezeichnung}</option>
          </select>
          <button data-laden type="button" className="knopf leise" disabled={laeuft || ids.length === 0} onClick={() => ausfuehren("bezahlt")}>
            Als bezahlt vermerken
          </button>
          <button autoFocus={tastatur} type="button" className="knopf leise" disabled={laeuft || ids.length === 0} onClick={(e) => { setMeldung(null); umschalten(e, true); }}>
            Erlassen …
          </button>
          <button type="button" className="knopf leise" onClick={onExport}>Exportieren</button>
        </div>
      )}
    </div>
  );
}
