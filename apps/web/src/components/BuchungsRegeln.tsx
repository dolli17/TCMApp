"use client";

import { useState, useTransition, type FormEvent } from "react";
import { einstellungenSpeichern } from "@/app/admin/einstellungs-aktionen";
import { KnopfInhalt } from "@/components/KnopfInhalt";
import { Rueckmeldung } from "@/components/Rueckmeldung";

export interface RegelWerte {
  vorlauf: number;
  offen: number;
  oeffnung: string;
  schluss: string;
  raster: number;
  anzeige: number;
  /** Gastgebühr in Cent */
  gast: number;
  /** Die gespeicherten Rohwerte je Schlüssel, damit nur Geändertes gespeichert wird */
  roh: Record<string, string>;
}

const RASTER = [15, 30, 60, 90, 120];
const euro = (cents: number) => (cents / 100).toFixed(2).replace(".", ",");
const WOCHE = ["Mo", "Di", "Mi", "Do", "Fr", "Sa", "So"];

function plusTage(iso: string, tage: number): Date {
  const [j, m, t] = iso.split("-").map(Number);
  return new Date(Date.UTC(j!, m! - 1, t! + tage));
}

/**
 * „Regeln fürs Buchen“ als Sätze (Board VwBuchen), daneben, wie ein Mitglied
 * es sieht. Gespeichert wird über dieselbe Aktion wie alle Einstellungen.
 */
export function BuchungsRegeln({ werte, heute }: { werte: RegelWerte; heute: string }) {
  const [v, setV] = useState({ ...werte, gastText: euro(werte.gast) });
  const [meldung, setMeldung] = useState<{ ok: boolean; text: string } | null>(null);
  const [laeuft, starte] = useTransition();

  function abschicken(ev: FormEvent<HTMLFormElement>) {
    ev.preventDefault();
    const fd = new FormData();
    const setze = (key: string, wert: string, typ: string) => {
      fd.set(`wert:${key}`, wert);
      fd.set(`typ:${key}`, typ);
      fd.set(`alt:${key}`, werte.roh[key] ?? "");
    };
    setze("buchung.vorlauf_tage", String(v.vorlauf), "ganzzahl");
    setze("buchung.max_offen", String(v.offen), "ganzzahl");
    setze("buchung.oeffnung", v.oeffnung, "uhrzeit");
    setze("buchung.schluss", v.schluss, "uhrzeit");
    setze("buchung.raster_minuten", String(v.raster), "ganzzahl");
    setze("buchung.anzeige_minuten", String(v.anzeige), "ganzzahl");
    fd.set("euro:buchung.gastgebuehr_cent", v.gastText);
    fd.set("alt:buchung.gastgebuehr_cent", werte.roh["buchung.gastgebuehr_cent"] ?? "");
    starte(async () => {
      const r = await einstellungenSpeichern(fd);
      setMeldung({ ok: r.ok, text: r.meldung });
    });
  }

  const zahl = (feld: "vorlauf" | "offen", label: string, max: number) => (
    <span className="stepper">
      <button type="button" aria-label={`${label} verringern`} onClick={() => setV({ ...v, [feld]: Math.max(0, v[feld] - 1) })}>–</button>
      <input type="number" min={0} max={max} aria-label={label} value={v[feld]} onChange={(e) => setV({ ...v, [feld]: Number(e.target.value) })} />
      <button type="button" aria-label={`${label} erhöhen`} onClick={() => setV({ ...v, [feld]: Math.min(max, v[feld] + 1) })}>+</button>
    </span>
  );
  const auswahl = (feld: "raster" | "anzeige", label: string) => (
    <select className="satz-wahl" aria-label={label} value={v[feld]} onChange={(e) => setV({ ...v, [feld]: Number(e.target.value) })}>
      {[...new Set([...RASTER, v[feld]])].sort((a, b) => a - b).map((m) => <option key={m} value={m}>{m} Minuten</option>)}
    </select>
  );

  // Vorschau: der Monat von heute an, buchbar bis heute + Vorlauf
  const start = plusTage(heute, 0);
  const bis = plusTage(heute, v.vorlauf);
  const montag = plusTage(heute, -((start.getUTCDay() + 6) % 7));
  const tage = Array.from({ length: 28 }, (_, i) => new Date(montag.getTime() + i * 86_400_000));
  const lang = new Intl.DateTimeFormat("de-DE", { weekday: "long", day: "numeric", month: "long", timeZone: "UTC" });

  return (
    <div className="regeln-raster">
      <form className="einstellungen-karte regeln-karte" aria-labelledby="h-regeln" onSubmit={abschicken}>
        <header>
          <h2 id="h-regeln">Regeln fürs Buchen</h2>
          <p className="unterzeile">Gelten für alle Mitglieder in Web und Apps. Vorstand und Platzwart sind ausgenommen.</p>
        </header>
        {meldung && <Rueckmeldung meldung={meldung} />}

        <div className="satz">
          <p>Mitglieder können bis zu {zahl("vorlauf", "Buchungsvorlauf in Tagen", 365)} Tage im Voraus buchen.</p>
          <small>Buchungsvorlauf</small>
        </div>
        <div className="satz">
          <p>Jedes Mitglied hat höchstens {zahl("offen", "Maximale offene Buchungen", 50)} offene Buchungen gleichzeitig.</p>
          <small>Zählt nur Buchungsarten mit „zählt aufs Kontingent“. 0 heißt unbegrenzt.</small>
        </div>
        <div className="satz">
          <p>
            Die Plätze sind von{" "}
            <input className="satz-feld" type="time" step={900} aria-label="Öffnungszeit" value={v.oeffnung} onChange={(e) => setV({ ...v, oeffnung: e.target.value })} />{" "}
            bis{" "}
            <input className="satz-feld" type="time" step={900} aria-label="Schließzeit" value={v.schluss} onChange={(e) => setV({ ...v, schluss: e.target.value })} />{" "}
            buchbar.
          </p>
          <small>Öffnungs- und Schließzeit</small>
        </div>
        <div className="satz">
          <p>Gebucht wird im Raster von {auswahl("raster", "Buchungsraster in Minuten")}, die Belegung zeigt {auswahl("anzeige", "Raster der Belegung in Minuten")}.</p>
          <small>Buchungsraster und Raster der Belegung</small>
        </div>
        <div className="satz">
          <p>
            Spielt ein Gast mit, kostet das{" "}
            <span className="satz-euro">
              <input className="satz-feld" inputMode="decimal" aria-label="Gastgebühr (€)" value={v.gastText} onChange={(e) => setV({ ...v, gastText: e.target.value })} /> €
            </span>{" "}
            je Buchung.
          </p>
          <small>Gastgebühr · wird als Forderung beim buchenden Mitglied angelegt</small>
        </div>
        <div className="regeln-fuss">
          <button className="knopf haupt" disabled={laeuft}><KnopfInhalt laedt={laeuft} ladetext="Wird gespeichert…" erfolg={meldung?.ok}>Speichern</KnopfInhalt></button>
        </div>
      </form>

      <aside className="einstellungen-karte mitglied-vorschau" aria-label="So sieht es ein Mitglied">
        <h2>So sieht es ein Mitglied</h2>
        <p className="unterzeile">Heute ist {lang.format(start)}.</p>
        <div className="mini-kalender" aria-hidden="true">
          {WOCHE.map((w) => <b key={w}>{w}</b>)}
          {tage.map((d) => {
            const vorbei = d < start;
            const buchbar = !vorbei && d <= bis;
            const istHeute = d.getTime() === start.getTime();
            return <span key={d.getTime()} className={istHeute ? "heute" : buchbar ? "buchbar" : vorbei ? "vorbei" : undefined}>{d.getUTCDate()}</span>;
          })}
        </div>
        <p className="vorschau-fuss">
          <b>Buchbar bis {lang.format(bis)}</b>
          <span>täglich {v.oeffnung}–{v.schluss}{v.offen > 0 ? ` · bis zu ${v.offen} offene Buchungen` : " · ohne Kontingent"}</span>
        </p>
      </aside>
    </div>
  );
}
