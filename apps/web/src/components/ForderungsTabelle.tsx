"use client";

import Link from "next/link";
import { useRouter } from "next/navigation";
import { memo, startTransition, useCallback, useEffect, useMemo, useRef, useState, type RefObject } from "react";
import {
  CHARGE_KIND_LABEL, CHARGE_KINDS, FORDERUNGSSTAND, LASTSCHRIFTSTAND, RUECKGABEFOLGE, VERBINDUNGSFEHLER_TEXT, ZAHLUNGSWEG,
  beschriftung, formatCents, formatCentsZahl, isoDateLabel,
  type ForderungAkte, type ForderungUebersichtZeile, type ForderungVerlaufEintrag, type Forderungsart,
} from "@tcm/core";
import {
  forderungAkteLaden, forderungenErlassen, forderungErlassen, forderungStornieren, rueckgabeAufloesen,
  zahlungenErfassen, zahlungErfassen, zahlungZuruecknehmen, type HandWeg,
} from "@/app/admin/finanzen/aktionen";
import { Fehlerzustand } from "@/components/Fehlerzustand";
import { KnopfInhalt } from "@/components/KnopfInhalt";
import { Rueckmeldung, toast, type Ergebnis } from "@/components/Rueckmeldung";
import { gesperrt, useAbschluss, useGehalten } from "@/lib/abschluss";
import { weitergegangen } from "@/instrumentation-client";
import { istAlt, mitNeuemStand, neuLaden, useStand } from "@/lib/finanzen";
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
  const detail = useAbschluss(), stapel = useAbschluss();
  useStand(forderungen);
  // Endet erst mit den neuen Zeilen. Bis dahin stünde Bezahltes noch als „Offen“ im Export und in der Auswahl.
  const laedt = detail.laeuft || stapel.laeuft;

  const jahre = useMemo(
    () => [...new Set([String(jahr), ...forderungen.map(jahrVon)])].sort().reverse(),
    [forderungen, jahr],
  );
  // Das Suchfeld wartet nicht auf die Liste. Mit einer Auswahl doch: Sonst ließe sich kurz noch bezahlen, was die Suche schon
  // ausschließt. Ebenso mit offenem Detail: Beim Schließen ginge der Fokus sonst an eine Zeile, die gleich wegfällt.
  const [spaeter, setSpaeter] = useState("");
  const sofort = markiert.size > 0 || gewaehlt !== null;
  const gesucht = sofort ? suche : spaeter;
  function suchen(wort: string) {
    setSuche(wort);
    if (sofort) setSpaeter(wort);
    else startTransition(() => setSpaeter(wort));
  }
  const sortiert = useMemo(
    () => [...forderungen].sort((a, b) => (RANG[a.stand] ?? 9) - (RANG[b.stand] ?? 9) || b.faellig_ab.localeCompare(a.faellig_ab)),
    [forderungen],
  );
  const passende = useCallback((wort: string) => {
    const s = wort.trim().toLowerCase();
    return sortiert
      .filter((f) => (!art || f.art === art) && (!standFilter || f.stand === standFilter) && (!zeitraum || jahrVon(f) === zeitraum))
      .filter((f) => !s || `${f.person} ${f.bezeichnung}`.toLowerCase().includes(s));
  }, [sortiert, art, standFilter, zeitraum]);
  const gefiltert = useMemo(() => passende(gesucht), [passende, gesucht]);
  // Bezahlt rücken sie nach unten oder fallen aus der Ansicht. Bis der Haken stand, bleiben die Zeilen, wo sie sind:
  // Sonst rutschten Leiste und Detail mit dem Knopf weg.
  const sichtbar = useGehalten(gefiltert, stapel.meldung?.danach ? stapel.meldung : detail.meldung);
  /** Für „Alle“ und CSV: Hängt die Liste noch hinter dem Suchfeld her, gilt das Feld. */
  const ansicht = () => (gesucht === suche ? sichtbar : passende(suche));
  const auswahl = forderungen.find((f) => f.id === gewaehlt) ?? null;

  // Nur was in der Ansicht steht, zählt zur Auswahl.
  const markierteZeilen = sichtbar.filter((f) => markiert.has(f.id));
  const alleMarkiert = sichtbar.length > 0 && markierteZeilen.length === sichtbar.length;

  // Beide bleiben dieselben, solange die Tabelle steht: Sonst zeichnete jedes Häkchen wieder alle Zeilen neu (Zeile).
  const { setMeldung } = detail;
  const oeffnen = useCallback((id: string | null) => {
    if (id && istAlt()) return;
    setMeldung(null); // gehört zur vorigen
    setGewaehlt(id);
  }, [setMeldung]);

  const umschalten = useCallback((id: string) => {
    setMarkiert((m) => {
      const neu = new Set(m);
      if (neu.has(id)) neu.delete(id); else neu.add(id);
      return neu;
    });
  }, []);

  function csv(zeilenAuswahl: ForderungUebersichtZeile[] = ansicht()) {
    if (istAlt()) return;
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
            <input ref={suchfeld} value={suche} onChange={(e) => suchen(e.target.value)} placeholder="Person oder Zweck" aria-label="Person oder Zweck suchen" />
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
          <button type="button" className="fz-csv" disabled={laedt} onClick={() => csv()}>
            <svg viewBox="0 0 24 24" aria-hidden="true" focusable="false"><path d="M12 4v11M7 10l5 5 5-5M5 20h14" fill="none" stroke="currentColor" strokeWidth="2" strokeLinecap="round" strokeLinejoin="round" /></svg>
            CSV
          </button>
        </div>

        {sichtbar.length === 0 ? (
          <p className="fz-leer">Keine Forderungen in dieser Ansicht.</p>
        ) : (
          <table role="table" className="fz-tabelle" aria-label="Forderungen">
            <thead role="rowgroup">
              <tr role="row">
                <th role="columnheader" className="fz-haken">
                  <input
                    type="checkbox"
                    aria-label="Alle in dieser Ansicht auswählen"
                    checked={alleMarkiert}
                    onChange={() => setMarkiert(alleMarkiert ? new Set() : new Set(ansicht().map((f) => f.id)))}
                  />
                </th>
                <th role="columnheader">Person</th><th role="columnheader">Wofür</th>
                <th role="columnheader" className="zahl">Betrag</th><th role="columnheader" className="zahl">Stand</th>
              </tr>
            </thead>
            <tbody role="rowgroup">
              {sichtbar.map((f) => (
                <Zeile
                  key={f.id} f={f} offen={f.id === gewaehlt} markiert={markiert.has(f.id)} ruht={detail.laeuft}
                  ausloeser={ausloeser} onOeffnen={oeffnen} onUmschalten={umschalten}
                />
              ))}
            </tbody>
          </table>
        )}
        <p className="fz-fuss">{sichtbar.length} angezeigt · Rückläufer und offene Forderungen zuerst</p>
        {markierteZeilen.length > 0 && (
          <StapelLeiste
            zeilen={markierteZeilen}
            abschluss={stapel}
            ruht={laedt}
            onExport={() => csv(markierteZeilen)}
            onFertig={() => setMarkiert(new Set())}
          />
        )}
      </section>

      {auswahl && <ForderungDetail key={auswahl.id} geladen={auswahl} abschluss={detail} onSchliessen={() => {
        oeffnen(null);
        (ausloeser.current ?? suchfeld.current)?.focus();
      }} />}
    </div>
  );
}

/**
 * Eine Zeile. Gemerkt: Ein Häkchen oder ein Klick zeichnet nur die Zeilen neu, die sich ändern. Die Rollen stehen
 * ausdrücklich da, weil die Zeilen im CSS Raster sind (.fz-tabelle) und Browser eine solche Tabelle sonst nicht
 * verlässlich als Tabelle vorlesen.
 */
const Zeile = memo(function Zeile({ f, offen, markiert, ruht, ausloeser, onOeffnen, onUmschalten }: {
  f: ForderungUebersichtZeile;
  offen: boolean;
  markiert: boolean;
  ruht: boolean;
  /** Bekommt den Knopf der offenen Zeile: Dorthin geht der Fokus nach dem Schließen zurück. */
  ausloeser: RefObject<HTMLButtonElement | null>;
  onOeffnen: (id: string | null) => void;
  onUmschalten: (id: string) => void;
}) {
  const s = stand(f.stand);
  return (
    <tr role="row" aria-selected={offen} onClick={ruht ? undefined : () => onOeffnen(offen ? null : f.id)}>
      <td role="cell" className="fz-haken" onClick={(e) => e.stopPropagation()}>
        <input
          type="checkbox"
          aria-label={`${f.person}, ${f.bezeichnung} auswählen`}
          checked={markiert}
          onChange={() => onUmschalten(f.id)}
        />
      </td>
      <td role="cell">
        <button ref={offen ? ausloeser : undefined} type="button" className="fz-name" aria-label={`${f.person}, ${f.bezeichnung} öffnen`} {...gesperrt(ruht)}>
          <b>{f.person}</b>
        </button>
        <small className={f.hat_mandat ? undefined : "ohne"}>
          {f.hat_mandat ? "Mandat gültig" : "kein Mandat"}
        </small>
      </td>
      <td role="cell">
        <span>{f.bezeichnung}</span>
        <small>{`${artText(f.art)} · fällig ab ${KURZ.format(new Date(`${f.faellig_ab}T12:00:00Z`))}`}</small>
      </td>
      <td role="cell" className="zahl tnum"><b>{formatCents(f.betrag_cent)}</b></td>
      <td role="cell" className="zahl"><span className={`statusmarke ${s.ton}`}>{s.bezeichnung}</span></td>
    </tr>
  );
});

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

type AkteAntwort = Awaited<ReturnType<typeof forderungAkteLaden>> & { nr: number };

function ForderungDetail({ geladen, abschluss: { meldung, setMeldung, laeuft, abschicken }, onSchliessen }: {
  geladen: ForderungUebersichtZeile;
  abschluss: ReturnType<typeof useAbschluss>;
  onSchliessen: () => void;
}) {
  const router = useRouter();
  const detail = useRef<HTMLElement>(null);
  const [zuletzt, setZuletzt] = useState<{ akte: ForderungAkte | null; akteFehler: string | null }>({ akte: null, akteFehler: null });
  const [gewaehlterWeg, setWeg] = useState<Weg>(ersterWeg(geladen.stand));
  const [zahlweg, setZahlweg] = useState<HandWeg>("ueberweisung");
  const [eingabe, setEingabe] = useState({ zu: "", text: "" });
  // Tabelle und Akte sind mit der Antwort schon neu. Bis der Haken stand, zeigt das Detail noch die alten.
  const { f, akte, akteFehler, weg } = useGehalten({ f: geladen, ...zuletzt, weg: gewaehlterWeg }, meldung);
  // Die Akte ist jünger als die Tabelle: Was hier steht und geht, folgt ihr.
  const jetzt = akte?.stand ?? f.stand;
  const s = stand(jetzt);
  // Der Grund gehört zu dieser einen Buchung, nicht zur nächsten: beim Zurücknehmen zur Zahlung, denn „bezahlt“ kann bald eine andere sein.
  const zu = akte?.ruecknehmbare_zahlung_id ?? jetzt;
  const grund = eingabe.zu === zu ? eingabe.text : "";
  const setGrund = (text: string) => setEingabe({ zu, text });
  // Lädt die Seite nach dem Haken noch, steht hier schon der Knopf für den Rückweg. Den hat niemand gedrückt.
  const [gesendetBei, setGesendetBei] = useState("");
  const laedt = laeuft && gesendetBei === jetzt;

  function herholen(nurEinspaltig = false) {
    const d = detail.current;
    if (!d) return;
    const einspaltig = getComputedStyle(d).position === "static"; // dort steht es vor der langen Tabelle
    if (einspaltig || !nurEinspaltig) d.focus({ preventScroll: true });
    if (einspaltig) d.scrollIntoView({ block: "start" });
  }
  useEffect(() => herholen(true), [f.id]);

  const gefragt = useRef(0), gezeigt = useRef(0);
  async function akteLaden(): Promise<AkteAntwort> {
    const nr = ++gefragt.current;
    return { nr, ...await forderungAkteLaden(geladen.id).catch(() => ({ ok: false as const, meldung: VERBINDUNGSFEHLER_TEXT })) };
  }

  function akteZeigen(e: AkteAntwort) {
    // Die zur Buchung kommt erst nach dem Haken dran. Bis dahin kann es eine jüngere geben.
    if (e.nr < gezeigt.current) return;
    gezeigt.current = e.nr;
    // Ohne Akte bleibt nichts vom alten Stand stehen.
    setZuletzt(e.ok ? { akte: e.akte, akteFehler: null } : { akte: null, akteFehler: e.meldung });
    // „weiter“ und „erneut“ gibt es nur beim passenden Stand.
    if (e.ok) setWeg((w) => (w === "weiter" || w === "erneut" ? ersterWeg(e.akte.stand) : w));
  }

  /** Auf einen Klick hin. Mit dem alten Stand geht auch der Knopf; wer inzwischen woanders schreibt, bleibt dort. */
  function wechseln(e: AkteAntwort) {
    const bleibt = e.ok ? akte?.stand === e.akte.stand : akteFehler !== null, fokus = document.activeElement;
    if (!bleibt && (fokus === document.body || detail.current?.contains(fokus))) herholen();
    akteZeigen(e);
  }

  useEffect(() => {
    let aktuell = true;
    // Die bisherige passt nicht mehr zur Zeile: Sonst stünde hier nach dem Haken wieder „Offen“, bis die neue da ist.
    setZuletzt((z) => (z.akte && z.akte.stand !== geladen.stand ? { akte: null, akteFehler: null } : z));
    akteLaden().then((e) => {
      if (!aktuell) return;
      akteZeigen(e);
      if (e.ok && e.akte.stand !== geladen.stand) router.refresh();
    });
    return () => { aktuell = false; };
    // Mit dem Stand ändern sich auch Verlauf und Handgriffe.
  }, [geladen.id, geladen.stand, router]);

  // Über dem Knopf: Darunter läge der Grund in der einspaltigen Ansicht oft außerhalb des Bilds.
  const grundZeile = meldung && <Rueckmeldung meldung={meldung} />;
  const klaerung = offeneKlaerung(akte);
  const braucheGrund = weg === "erlassen" || weg === "storniert";

  /**
   * Zur Antwort gehört die neue Akte: Der nächste Schritt baute sonst auf dem alten Stand auf. Ging derweil jemand weiter,
   * wartet niemand auf sie: Next startet sie dann womöglich nie (mitNeuemStand), und sie kommt erst mit der neuen Zeile.
   */
  function buchen(aktion: () => Promise<Ergebnis>, mehr = false) {
    const vorher = weitergegangen;
    let neu: AkteAntwort | undefined;
    setGesendetBei(jetzt);
    abschicken(async () => {
      const e = await mitNeuemStand(aktion(), "Sieh im Verlauf nach, ob es schon gebucht ist, bevor du es noch einmal versuchst.");
      const laden = akteLaden();
      if (weitergegangen === vorher) neu = await laden;
      else void laden.then(wechseln);
      return { ...e, meldung: `${f.person}${e.ok && mehr ? "" : `, ${formatCents(f.betrag_cent)}`}: ${e.meldung}`, mehr };
    }, () => {
      setGrund("");
      if (neu) wechseln(neu);
    }, (fehler) => {
      if (neu) wechseln(neu);
      if (!neu || neu.ok) return setMeldung(fehler);
      setMeldung(null);
      return toast(fehler); // fällt auch die Tabelle aus, ist das Detail gleich weg
    });
  }

  function uebernehmen() {
    if (weg === "weiter") return onSchliessen();
    buchen(() => (
      weg === "bezahlt" ? zahlungErfassen(f.id, zahlweg, "von Hand als bezahlt vermerkt")
      : weg === "erlassen" ? forderungErlassen(f.id, grund)
      : weg === "storniert" ? forderungStornieren(f.id, grund)
      : rueckgabeAufloesen(klaerung!, "erneut")
    ), weg === "erneut"); // gilt für alle Forderungen der Lastschrift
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
        <Fehlerzustand kompakt text={akteFehler} nachladen={async () => { void neuLaden(); void akteLaden().then(wechseln); }} />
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

      {/* Was der Knopf abschickt, ruht bis zur Antwort. Schließen geht immer. */}
      <section>
        {!handgriff({ stand: jetzt }) && akte?.zahlung_zuruecknehmbar && (
          <fieldset className="fz-weiter">
            <legend>{jetzt === "erlassen" ? "Erlass zurücknehmen" : "Zahlung zurücknehmen"}</legend>
            <p className="fz-hinweis">
              Danach ist die Forderung wieder offen.
              {f.art === "schluesselpfand" && " Ist der Schlüssel schon zurück oder die Mitgliedschaft beendet, wird sie storniert, außer das Pfand war schon ausgezahlt."}
            </p>
            <label className="feld-kasten">
              <span>Grund</span>
              <input placeholder=" " value={grund} maxLength={500} onChange={(e) => setGrund(e.target.value)} />
            </label>
            {grundZeile}
            <button
              type="button" className="knopf leise breit" disabled={laeuft || grund.trim() === ""}
              onClick={() => buchen(() => zahlungZuruecknehmen(f.id, akte.ruecknehmbare_zahlung_id ?? null, grund, jetzt === "erlassen"))}
            >
              <KnopfInhalt laedt={laedt} erfolg={meldung} ladetext="Wird zurückgenommen…">
                {jetzt === "erlassen" ? "Erlass zurücknehmen" : "Zahlung zurücknehmen"}
              </KnopfInhalt>
            </button>
          </fieldset>
        )}

        {handgriff({ stand: jetzt }) && (
          <fieldset className={`fz-weiter ${jetzt === "ruecklaeufer" || jetzt === "zur_klaerung" ? "rot" : ""}`} disabled={!akte}>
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
              <label className="feld-kasten">
                <span>Grund</span>
                <input placeholder=" " value={grund} onChange={(e) => setGrund(e.target.value)} />
              </label>
            )}
            {grundZeile}
            <button
              type="button" className="knopf haupt breit"
              disabled={laeuft || (braucheGrund && grund.trim() === "") || (weg === "erneut" && !klaerung)}
              onClick={uebernehmen}
            >
              <KnopfInhalt laedt={laedt} erfolg={meldung} ladetext="Wird übernommen…">Übernehmen</KnopfInhalt>
            </button>
          </fieldset>
        )}
        {!handgriff({ stand: jetzt }) && !akte?.zahlung_zuruecknehmbar && grundZeile}
      </section>
    </aside>
  );
}

/**
 * Leiste unter der Tabelle, sobald etwas ausgewählt ist. Bezahlt und Erlassen
 * gehen nur, wo sich von Hand etwas tun lässt (offen, angekündigt,
 * Rückläufer, Klärung); der Rest wird übersprungen und so benannt.
 */
function StapelLeiste({ zeilen, abschluss: { meldung, laeuft, abschicken }, ruht, onExport, onFertig }: {
  zeilen: ForderungUebersichtZeile[];
  abschluss: ReturnType<typeof useAbschluss>;
  ruht: boolean;
  onExport: () => void;
  onFertig: () => void;
}) {
  const [erlassen, setErlassen] = useState(false);
  const [grund, setGrund] = useState("");
  const [zahlweg, setZahlweg] = useState<HandWeg>("ueberweisung");
  const moeglich = zeilen.filter(handgriff);
  const uebersprungen = zeilen.length - moeglich.length;
  const summe = zeilen.reduce((s, f) => s + f.betrag_cent, 0);
  const ids = moeglich.map((f) => f.id);

  function ausfuehren(was: "bezahlt" | "erlassen") {
    if (istAlt()) return;
    // Ein Fehler kommt als Toast: Mit dem neuen Stand ist die Leiste womöglich weg.
    abschicken(() => mitNeuemStand(
      was === "bezahlt" ? zahlungenErfassen(ids, zahlweg) : forderungenErlassen(ids, grund),
      "Lade die Seite neu und sieh in der Liste nach, was schon gebucht ist, bevor du es noch einmal versuchst.",
    ), onFertig, toast);
  }

  return (
    <div className="fz-stapel" role="region" aria-label="Auswahl">
      <p className="fz-stapel-zahl">
        <span><b>{zeilen.length} ausgewählt</b> · <span className="tnum">{formatCents(summe)}</span></span>
        {uebersprungen > 0 && (
          <small>{uebersprungen} {uebersprungen === 1 ? "ist" : "sind"} nicht mehr offen und {uebersprungen === 1 ? "bleibt" : "bleiben"} beim Bezahlen und Erlassen außen vor</small>
        )}
      </p>
      {erlassen ? (
        <div className="fz-stapel-knoepfe">
          <label className="feld-kasten">
            <span>Grund für alle</span>
            <input placeholder=" " value={grund} onChange={(e) => setGrund(e.target.value)} />
          </label>
          <button type="button" className="knopf leise" disabled={laeuft} onClick={() => setErlassen(false)}>Zurück</button>
          <button type="button" className="knopf gefahr" disabled={ruht || grund.trim() === "" || ids.length === 0} onClick={() => ausfuehren("erlassen")}>
            <KnopfInhalt laedt={laeuft} erfolg={meldung} ladetext="Wird erlassen…">{ids.length} erlassen</KnopfInhalt>
          </button>
        </div>
      ) : (
        <div className="fz-stapel-knoepfe">
          <select className="fz-grund" value={zahlweg} onChange={(e) => setZahlweg(e.target.value as HandWeg)} aria-label="Wie bezahlt">
            <option value="ueberweisung">{ZAHLUNGSWEG.ueberweisung.bezeichnung}</option>
            <option value="bar">{ZAHLUNGSWEG.bar.bezeichnung}</option>
          </select>
          <button type="button" className="knopf leise" disabled={ruht || ids.length === 0} onClick={() => ausfuehren("bezahlt")}>
            <KnopfInhalt laedt={laeuft} erfolg={meldung} ladetext="Wird vermerkt…">Als bezahlt vermerken</KnopfInhalt>
          </button>
          <button type="button" className="knopf leise" disabled={ruht || ids.length === 0} onClick={() => setErlassen(!istAlt())}>
            Erlassen …
          </button>
          <button type="button" className="knopf leise" disabled={ruht} onClick={onExport}>Exportieren</button>
        </div>
      )}
    </div>
  );
}
