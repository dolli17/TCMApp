"use client";

import { useMemo, useState, useTransition } from "react";
import { CHARGE_KIND_LABEL, CHARGE_KINDS, formatCents, type ChargeKind } from "@tcm/core";
import { forderungAbhaken, forderungenAbhaken, forderungenErlassen, forderungErlassen } from "@/app/admin/finanzen/aktionen";
import type { ForderungZeile } from "@/components/ForderungsListe";

const STAND: Record<ForderungZeile["status"], { text: string; ton: string }> = {
  open: { text: "Offen", ton: "gelb" },
  notified: { text: "Angekündigt", ton: "blau" },
  submitted: { text: "Im Einzug", ton: "blau" },
  settled: { text: "Bezahlt", ton: "gruen" },
  returned: { text: "Rückläufer", ton: "rot" },
  waived: { text: "Erlassen", ton: "grau" },
};

/** Rückläufer und offene Posten zuerst (Board Finanzen). */
const RANG: Record<ForderungZeile["status"], number> = { returned: 0, open: 1, notified: 2, submitted: 3, settled: 4, waived: 5 };

const KURZ = new Intl.DateTimeFormat("de-DE", { day: "2-digit", month: "2-digit", timeZone: "Europe/Berlin" });
const LANG = new Intl.DateTimeFormat("de-DE", { day: "numeric", month: "long", timeZone: "Europe/Berlin" });

const offen = (f: ForderungZeile) => f.status === "open" || f.status === "notified" || f.status === "returned";
const jahrVon = (f: ForderungZeile) => (f.due_date ?? f.created_at).slice(0, 4);

/**
 * Alle Forderungen als Tabelle mit Suche, Art und Zeitraum (Board Finanzen).
 * Ein Klick öffnet rechts den Verlauf der Forderung und „Wie geht es weiter?“
 * mit den beiden Handgriffen, die es gibt: als bezahlt vermerken (für
 * Überweiser) und erlassen. Ein Rückläufer kommt ohne Zutun als eigene Gruppe
 * in den nächsten Einzug.
 *
 * Mit den Kästchen lassen sich mehrere wählen: als bezahlt vermerken und
 * erlassen gehen dann in einem Zug (alle oder keine), Exportieren nimmt genau
 * die Auswahl.
 */
export function ForderungsTabelle({
  forderungen, jahr, artVorwahl, standVorwahl,
}: {
  forderungen: ForderungZeile[];
  jahr: number;
  artVorwahl?: ChargeKind | null;
  standVorwahl?: string;
}) {
  const [suche, setSuche] = useState("");
  const [art, setArt] = useState<string>(artVorwahl ?? "");
  const [stand, setStand] = useState<string>(standVorwahl ?? "");
  const [zeitraum, setZeitraum] = useState<string>(String(jahr));
  const [gewaehlt, setGewaehlt] = useState<string | null>(null);
  const [markiert, setMarkiert] = useState<Set<string>>(new Set());
  const [stapelMeldung, setStapelMeldung] = useState<string | null>(null);

  const jahre = useMemo(
    () => [...new Set([String(jahr), ...forderungen.map(jahrVon)])].sort().reverse(),
    [forderungen, jahr],
  );
  const sichtbar = useMemo(() => {
    const s = suche.trim().toLowerCase();
    return forderungen
      .filter((f) => (!art || f.kind === art) && (!stand || f.status === stand) && (!zeitraum || jahrVon(f) === zeitraum))
      .filter((f) => !s || `${f.member_name} ${f.description}`.toLowerCase().includes(s))
      .sort((a, b) => RANG[a.status] - RANG[b.status] || (b.due_date ?? "").localeCompare(a.due_date ?? ""));
  }, [forderungen, suche, art, stand, zeitraum]);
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

  function csv(zeilenAuswahl: ForderungZeile[] = sichtbar) {
    const zeilen = [["Mitglied", "Wofür", "Art", "Fällig", "Betrag", "Stand", "Mandat"]].concat(
      zeilenAuswahl.map((f) => [
        f.member_name, f.description, CHARGE_KIND_LABEL[f.kind], f.due_date ?? "",
        (f.amount_cents / 100).toFixed(2).replace(".", ","), STAND[f.status].text, f.hat_mandat ? "ja" : "nein",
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
            <input value={suche} onChange={(e) => setSuche(e.target.value)} placeholder="Mitglied oder Zweck" aria-label="Mitglied oder Zweck suchen" />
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
            <select value={stand} onChange={(e) => setStand(e.target.value)} aria-label="Stand">
              <option value="">alle</option>
              {(Object.keys(STAND) as ForderungZeile["status"][]).map((s) => <option key={s} value={s}>{STAND[s].text}</option>)}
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
                <th>Mitglied</th><th>Wofür</th><th className="zahl">Betrag</th><th className="zahl">Stand</th>
              </tr>
            </thead>
            <tbody>
              {sichtbar.map((f) => (
                <tr
                  key={f.id}
                  aria-selected={f.id === gewaehlt}
                  onClick={() => setGewaehlt(f.id === gewaehlt ? null : f.id)}
                >
                  <td className="fz-haken" onClick={(e) => e.stopPropagation()}>
                    <input
                      type="checkbox"
                      aria-label={`${f.member_name}, ${f.description} auswählen`}
                      checked={markiert.has(f.id)}
                      onChange={() => { setStapelMeldung(null); umschalten(f.id); }}
                    />
                  </td>
                  <td>
                    <button type="button" className="fz-name" aria-label={`${f.member_name}, ${f.description} öffnen`}>
                      <b>{f.member_name}</b>
                    </button>
                    <small className={f.hat_mandat ? undefined : "ohne"}>{f.hat_mandat ? "Mandat gültig" : "kein Mandat"}</small>
                  </td>
                  <td>
                    <span>{f.description}</span>
                    <small>{f.due_date ? `fällig ${KURZ.format(new Date(`${f.due_date}T12:00:00Z`))}` : CHARGE_KIND_LABEL[f.kind]}</small>
                  </td>
                  <td className="zahl tnum"><b>{formatCents(f.amount_cents)}</b></td>
                  <td className="zahl"><span className={`statusmarke ${STAND[f.status].ton}`}>{STAND[f.status].text}</span></td>
                </tr>
              ))}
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

      {auswahl && <ForderungDetail key={auswahl.id} f={auswahl} onSchliessen={() => setGewaehlt(null)} />}
    </div>
  );
}

function ForderungDetail({ f, onSchliessen }: { f: ForderungZeile; onSchliessen: () => void }) {
  const [weg, setWeg] = useState<"weiter" | "bezahlt" | "erlassen">(f.status === "returned" ? "weiter" : "bezahlt");
  const [grund, setGrund] = useState("");
  const [meldung, setMeldung] = useState<{ ok: boolean; text: string } | null>(null);
  const [laeuft, starte] = useTransition();
  const tag = (d: string) => LANG.format(new Date(d.length === 10 ? `${d}T12:00:00Z` : d));

  const schritte: { titel: string; text: string; ton: "gruen" | "rot" | "grau" }[] = [
    { titel: "Angelegt", text: [f.period_label, tag(f.created_at)].filter(Boolean).join(", "), ton: "gruen" },
  ];
  if (f.notified_at) schritte.push({ titel: "Angekündigt", text: `E-Mail am ${tag(f.notified_at)}`, ton: "gruen" });
  if (["submitted", "settled", "returned"].includes(f.status)) {
    schritte.push({ titel: "Eingezogen", text: f.due_date ? `Einzug ${tag(f.due_date)}` : "im Einzug", ton: "gruen" });
  }
  if (f.status === "returned") schritte.push({ titel: "Zurückgebucht", text: "Die Bank hat die Lastschrift zurückgegeben.", ton: "rot" });
  if (f.status === "settled") schritte.push({ titel: "Bezahlt", text: "Das Geld ist auf dem Vereinskonto.", ton: "gruen" });
  if (f.status === "waived") schritte.push({ titel: "Erlassen", text: "Wird nicht mehr eingezogen.", ton: "grau" });
  if (f.status === "open" || f.status === "notified") {
    schritte.push({ titel: "Einzug", text: f.hat_mandat ? `fällig ${f.due_date ? tag(f.due_date) : "beim nächsten Einzug"}` : "Ohne Mandat: braucht eine Überweisung", ton: "grau" });
  }

  function uebernehmen() {
    if (weg === "weiter") { onSchliessen(); return; }
    starte(async () => {
      const e = weg === "bezahlt" ? await forderungAbhaken(f.id, "von Hand als bezahlt vermerkt") : await forderungErlassen(f.id, grund);
      setMeldung({ ok: e.ok, text: e.meldung });
    });
  }

  return (
    <aside className="fz-detail" aria-label={`Forderung von ${f.member_name}`}>
      <div className="fz-detail-kopf">
        <span className={`statusmarke ${STAND[f.status].ton}`}>{STAND[f.status].text}</span>
        <button type="button" className="fz-zu" aria-label="Schließen" onClick={onSchliessen}>×</button>
      </div>
      <p className="fz-betrag tnum">{formatCents(f.amount_cents)}</p>
      <p className="fz-wofuer">{f.description} · <a href={`/admin/mitglieder/${f.member_id}`}>{f.member_name}</a></p>

      <ol className="fz-verlauf" aria-label="Verlauf">
        {schritte.map((s) => (
          <li key={s.titel} className={s.ton}><b>{s.titel}</b><small>{s.text}</small></li>
        ))}
      </ol>

      {meldung && <div className={`hinweis ${meldung.ok ? "erfolg" : "fehler"}`} role="status">{meldung.text}</div>}

      {offen(f) && !meldung?.ok && (
        <fieldset className={`fz-weiter ${f.status === "returned" ? "rot" : ""}`}>
          <legend>Wie geht es weiter?</legend>
          {f.status === "returned" && (
            <label className={weg === "weiter" ? "an" : undefined}>
              <input type="radio" name="weg" checked={weg === "weiter"} onChange={() => setWeg("weiter")} />
              <span><b>Im nächsten Einzug erneut</b><small>Kommt automatisch in den nächsten Einzug</small></span>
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
          {f.status === "notified" && weg !== "weiter" && (
            <p className="fz-hinweis">Steckt die Forderung in einem Einzug ohne Bankdatei, wird sie dort herausgenommen.</p>
          )}
          {weg === "erlassen" && (
            <input className="fz-grund" value={grund} onChange={(e) => setGrund(e.target.value)} placeholder="Grund, z. B. Austritt" aria-label="Grund" />
          )}
          <button
            type="button" className="knopf haupt breit"
            disabled={laeuft || (weg === "erlassen" && grund.trim() === "")}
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
 * Leiste unter der Tabelle, sobald etwas ausgewählt ist. Abhaken und Erlassen
 * gehen nur bei offenen Posten (offen, angekündigt, Rückläufer); was schon
 * bezahlt, erlassen oder im Einzug ist, wird übersprungen und so benannt.
 */
function StapelLeiste({ zeilen, onExport, onFertig }: {
  zeilen: ForderungZeile[];
  onExport: () => void;
  onFertig: (meldung: string) => void;
}) {
  const [erlassen, setErlassen] = useState(false);
  const [grund, setGrund] = useState("");
  const [meldung, setMeldung] = useState<{ ok: boolean; text: string } | null>(null);
  const [laeuft, starte] = useTransition();
  const moeglich = zeilen.filter(offen);
  const uebersprungen = zeilen.length - moeglich.length;
  const summe = zeilen.reduce((s, f) => s + f.amount_cents, 0);
  const ids = moeglich.map((f) => f.id);

  function ausfuehren(was: "bezahlt" | "erlassen") {
    starte(async () => {
      const r = was === "bezahlt" ? await forderungenAbhaken(ids) : await forderungenErlassen(ids, grund);
      setMeldung({ ok: r.ok, text: r.meldung });
      if (r.ok) { setErlassen(false); setGrund(""); onFertig(r.meldung); }
    });
  }

  return (
    <div className="fz-stapel" role="region" aria-label="Auswahl">
      <p className="fz-stapel-zahl">
        <span><b>{zeilen.length} ausgewählt</b> · <span className="tnum">{formatCents(summe)}</span></span>
        {uebersprungen > 0 && (
          <small>{uebersprungen} {uebersprungen === 1 ? "ist" : "sind"} nicht mehr offen und {uebersprungen === 1 ? "bleibt" : "bleiben"} beim Abhaken und Erlassen außen vor</small>
        )}
      </p>
      {meldung && <div className={`hinweis ${meldung.ok ? "erfolg" : "fehler"}`} role="status">{meldung.text}</div>}
      {erlassen ? (
        <div className="fz-stapel-knoepfe">
          <input className="fz-grund" value={grund} onChange={(e) => setGrund(e.target.value)} placeholder="Grund für alle, z. B. Austritt" aria-label="Grund für alle" />
          <button type="button" className="knopf leise" onClick={() => setErlassen(false)}>Zurück</button>
          <button type="button" className="knopf gefahr" disabled={laeuft || grund.trim() === "" || ids.length === 0} onClick={() => ausfuehren("erlassen")}>
            {ids.length} erlassen
          </button>
        </div>
      ) : (
        <div className="fz-stapel-knoepfe">
          <button type="button" className="knopf leise" disabled={laeuft || ids.length === 0} onClick={() => ausfuehren("bezahlt")}>
            Als bezahlt vermerken
          </button>
          <button type="button" className="knopf leise" disabled={laeuft || ids.length === 0} onClick={() => { setMeldung(null); setErlassen(true); }}>
            Erlassen …
          </button>
          <button type="button" className="knopf leise" onClick={onExport}>Exportieren</button>
        </div>
      )}
    </div>
  );
}
