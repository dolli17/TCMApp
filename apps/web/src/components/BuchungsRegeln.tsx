"use client";

import { useState, useTransition, type FormEvent } from "react";
import { formatCentsZahl, NAMEN_VERBORGEN_TEXT } from "@tcm/core";
import { einstellungenSpeichern } from "@/app/admin/einstellungs-aktionen";
import { KapselFeld } from "@/components/KapselFeld";
import { KnopfInhalt } from "@/components/KnopfInhalt";
import { Rueckmeldung, type Meldung } from "@/components/Rueckmeldung";

export interface RegelWerte {
  vorlauf: number;
  offen: number;
  oeffnung: string;
  schluss: string;
  raster: number;
  anzeige: number;
  /** Gastgebühr in Cent */
  gast: number;
  /** buchung.namen_sichtbar: Sehen Mitglieder in der Belegung, wer gebucht hat? (TCM-120) */
  namenSichtbar: boolean;
}

const RASTER = [15, 30, 60, 90, 120];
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
  const [v, setV] = useState({ ...werte, gastText: formatCentsZahl(werte.gast) });
  const [meldung, setMeldung] = useState<Meldung | null>(null);
  const [laeuft, starte] = useTransition();

  function abschicken(ev: FormEvent<HTMLFormElement>) {
    ev.preventDefault();
    const fd = new FormData();
    // Was sich geändert hat und welche Art ein Wert hat, weiß die Tabelle
    // (einstellungenSpeichern): hier nur die Werte.
    const setze = (key: string, wert: string) => fd.set(`wert:${key}`, wert);
    setze("buchung.vorlauf_tage", String(v.vorlauf));
    setze("buchung.max_offen", String(v.offen));
    setze("buchung.oeffnung", v.oeffnung);
    setze("buchung.schluss", v.schluss);
    setze("buchung.raster_minuten", String(v.raster));
    setze("buchung.anzeige_minuten", String(v.anzeige));
    fd.set("euro:buchung.gastgebuehr_cent", v.gastText);
    setze("buchung.namen_sichtbar", String(v.namenSichtbar));
    starte(async () => {
      const r = await einstellungenSpeichern(fd);
      setMeldung({ ok: r.ok, text: r.meldung, amKnopf: r.ok && !r.mehr });
    });
  }

  const zahl = (feld: "vorlauf" | "offen", label: string, max: number) => (
    <span className="stepper">
      <button type="button" aria-label={`${label} verringern`} onClick={() => setV({ ...v, [feld]: Math.max(0, v[feld] - 1) })}><span>–</span></button>
      <input type="number" min={0} max={max} aria-label={label} value={v[feld]} onChange={(e) => setV({ ...v, [feld]: Number(e.target.value) })} />
      <button type="button" aria-label={`${label} erhöhen`} onClick={() => setV({ ...v, [feld]: Math.min(max, v[feld] + 1) })}><span>+</span></button>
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
            <KapselFeld type="time" step={900} aria-label="Öffnungszeit" value={v.oeffnung} onChange={(e) => setV({ ...v, oeffnung: e.target.value })} />{" "}
            bis{" "}
            <KapselFeld type="time" step={900} aria-label="Schließzeit" value={v.schluss} onChange={(e) => setV({ ...v, schluss: e.target.value })} />{" "}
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
        <div className="satz satz-schalter">
          <label className="schalter">
            <input
              type="checkbox"
              aria-describedby="namen-sichtbar-hilfe"
              checked={v.namenSichtbar}
              onChange={(e) => setV({ ...v, namenSichtbar: e.target.checked })}
            />
            <span>Mitglieder sehen in der Belegung, wer einen Platz gebucht hat.</span>
          </label>
          <small id="namen-sichtbar-hilfe">
            Namen in der Belegung · Aus: Bei fremden Buchungen steht nur „{NAMEN_VERBORGEN_TEXT}“. Wer mitspielt, Platzwart,
            Vorstand und App Admins sehen die Namen weiter.
          </small>
        </div>
        <div className="regeln-fuss">
          <button className="knopf haupt" disabled={laeuft}><KnopfInhalt laedt={laeuft} ladetext="Wird gespeichert…" erfolg={meldung?.amKnopf} verdeckt={() => setMeldung({ ...meldung!, amKnopf: false })}>Speichern</KnopfInhalt></button>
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
          <span>Belegung in Schritten von {v.anzeige} Minuten</span>
          <span>täglich {v.oeffnung}–{v.schluss}{v.offen > 0 ? ` · bis zu ${v.offen} offene Buchungen` : " · ohne Kontingent"}</span>
        </p>
        {/* Wie eine fremde Buchung im Raster steht (TCM-120): Name oder „Gebucht“, darunter die Art. */}
        <div className="vorschau-fremd">
          <span>Fremde Buchung in der Belegung</span>
          <div className="vorschau-beleg">
            <b>{v.namenSichtbar ? "Becker" : NAMEN_VERBORGEN_TEXT}</b>
            <small>Einzel</small>
          </div>
        </div>
      </aside>
    </div>
  );
}
