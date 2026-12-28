"use client";

import { useEffect, useState, useTransition } from "react";
import Link from "next/link";
import { FensterKnopf } from "./FensterKnopf";
import { KapselFeld } from "./KapselFeld";
import { berlinDay } from "@tcm/core";
import { useRouter } from "next/navigation";
import { serieAnlegen, serieVorschau, type Kollision } from "@/app/admin/plaetze/aktionen";
import { KnopfInhalt } from "@/components/KnopfInhalt";
import { mitAntwort, Rueckmeldung } from "@/components/Rueckmeldung";

const TAGE = [
  { wert: 1, kurz: "Mo", lang: "Montag" }, { wert: 2, kurz: "Di", lang: "Dienstag" },
  { wert: 3, kurz: "Mi", lang: "Mittwoch" }, { wert: 4, kurz: "Do", lang: "Donnerstag" },
  { wert: 5, kurz: "Fr", lang: "Freitag" }, { wert: 6, kurz: "Sa", lang: "Samstag" }, { wert: 0, kurz: "So", lang: "Sonntag" },
];
const TERMIN = new Intl.DateTimeFormat("de-DE", { weekday: "short", day: "2-digit", month: "2-digit", timeZone: "Europe/Berlin" });
const UHR = new Intl.DateTimeFormat("de-DE", { hour: "2-digit", minute: "2-digit", timeZone: "Europe/Berlin" });
const TAG_MONAT = new Intl.DateTimeFormat("de-DE", { day: "numeric", month: "long", timeZone: "UTC" });
const tagMonat = (iso: string) => TAG_MONAT.format(new Date(`${iso}T12:00:00Z`));

/**
 * Neue Serie (Board VwSerien): Titel, Art und Platz, der Wochentag als Chips,
 * Zeiten und Zeitraum. Die Vorschau läuft von selbst: darunter steht in einem
 * Satz, was entsteht, und gelb, welche Buchungen im Weg liegen. Der Knopf
 * nennt die Zahl der Termine. Eine Serie gilt für einen Platz.
 */
export function SerienFormular({
  plaetze,
  arten,
  zurueck,
}: {
  zurueck: string;
  plaetze: { id: string; name: string }[];
  arten: { schluessel: string; name: string }[];
}) {
  const router = useRouter();
  // Beim Drehen des Geräts bleibt der Entwurf im selben Zustand.
  const [mobil, setMobil] = useState<boolean | null>(null);
  useEffect(() => {
    const schmal = window.matchMedia("(max-width: 1023px)");
    const wechseln = () => setMobil(schmal.matches);
    wechseln();
    schmal.addEventListener("change", wechseln);
    return () => schmal.removeEventListener("change", wechseln);
  }, []);
  const heute = berlinDay(new Date());

  const [form, setForm] = useState({
    platzId: plaetze[0]?.id ?? "",
    artSchluessel: arten[0]?.schluessel ?? "training",
    wochentag: new Date(heute).getUTCDay(),
    beginn: "18:30",
    ende: "20:00",
    gueltigAb: heute,
    gueltigBis: heute,
    titel: "",
  });
  const zeitenVollstaendig = Boolean(form.gueltigAb && form.gueltigBis && form.beginn && form.ende);
  const [vorschau, setVorschau] = useState<Kollision[] | null>(null);
  const [meldung, setMeldung] = useState<{ ok: boolean; text: string } | null>(null);
  const [laeuft, starte] = useTransition();
  const [prueft, setPrueft] = useState(false);

  // Die Vorschau folgt jeder Änderung, kurz verzögert.
  useEffect(() => {
    setVorschau(null);
    setPrueft(false);
    if (!zeitenVollstaendig || !form.platzId || form.gueltigBis < form.gueltigAb || form.ende <= form.beginn) return;
    let aktuell = true;
    const uhr = setTimeout(async () => {
      setPrueft(true);
      const r = await serieVorschau(form);
      if (!aktuell) return;
      setPrueft(false);
      if (r.ok) setVorschau(r.termine);
      else setMeldung({ ok: false, text: r.meldung ?? "Vorschau fehlgeschlagen." });
    }, 350);
    return () => { aktuell = false; clearTimeout(uhr); };
  }, [form, zeitenVollstaendig]);

  const anzahl = vorschau?.length ?? 0;
  const kollisionen = (vorschau ?? []).filter((t) => t.belegung_id);
  const tag = TAGE.find((t) => t.wert === form.wochentag)!;
  const platz = plaetze.find((p) => p.id === form.platzId)?.name ?? "";
  const neu = (teil: Partial<typeof form>) => { setMeldung(null); setForm({ ...form, ...teil }); };

  function anlegen() {
    starte(async () => {
      const r = await mitAntwort(
        serieAnlegen({ ...form, verdraengen: kollisionen.length > 0 }),
        "Die Serie kann trotzdem schon angelegt sein: Lade die Seite neu und sieh in der Liste nach, bevor du sie noch einmal anlegst.",
      );
      setMeldung({ ok: r.ok, text: r.meldung });
      if (r.ok) {
        setForm({ ...form, titel: "" });
        router.refresh();
      }
    });
  }

  const sperrgrund = form.titel.trim() === "" ? "Erst einen Titel eingeben."
    : !zeitenVollstaendig ? "Bitte Zeitraum und Uhrzeiten ergänzen."
    : form.ende <= form.beginn ? "Bis liegt vor Von."
    : form.gueltigBis < form.gueltigAb ? "Das Ende liegt vor dem Anfang." : null;

  if (mobil === null) return null;
  const inhalt = (
    <div className="serienformular">
      <div className="formraster">
        <label>
          <span>Titel</span>
          <input value={form.titel} onChange={(e) => neu({ titel: e.target.value })} placeholder=" " />
        </label>
        <label className="halb">
          <span>Art</span>
          <select value={form.artSchluessel} onChange={(e) => neu({ artSchluessel: e.target.value })}>
            {arten.map((a) => <option key={a.schluessel} value={a.schluessel}>{a.name}</option>)}
          </select>
        </label>
        <label className="halb">
          <span>Platz</span>
          <select value={form.platzId} onChange={(e) => neu({ platzId: e.target.value })}>
            {plaetze.map((p) => <option key={p.id} value={p.id}>{p.name}</option>)}
          </select>
        </label>

        <fieldset className="sf-tage">
          <legend>Jeden</legend>
          <div>
            {TAGE.map((t) => (
              <button key={t.wert} type="button" aria-pressed={form.wochentag === t.wert} aria-label={t.lang} onClick={() => neu({ wochentag: t.wert })}>
                {t.kurz}
              </button>
            ))}
          </div>
        </fieldset>

        <label className="halb">
          <span>Von</span>
          <KapselFeld type="time" step={1800} value={form.beginn} onChange={(e) => neu({ beginn: e.target.value })} />
        </label>
        <label className="halb">
          <span>Bis</span>
          <KapselFeld type="time" step={1800} value={form.ende} onChange={(e) => neu({ ende: e.target.value })} />
        </label>
        <label className="halb">
          <span>Ab</span>
          <KapselFeld type="date" value={form.gueltigAb} onChange={(e) => neu({ gueltigAb: e.target.value })} />
        </label>
        <label className="halb">
          <span>Bis einschließlich</span>
          <KapselFeld type="date" value={form.gueltigBis} onChange={(e) => neu({ gueltigBis: e.target.value })} />
        </label>
      </div>

      <p className="sf-satz" role="status">
        {zeitenVollstaendig && (
          <>Jeden {tag.kurz} von {form.beginn} bis {form.ende} auf {platz}, vom {tagMonat(form.gueltigAb)} bis {tagMonat(form.gueltigBis)}.{" "}</>
        )}
        {prueft ? "Termine werden gezählt …"
          : !vorschau ? ""
          : anzahl === 0 ? "Kein passender Termin. Ändere Zeitraum, Wochentag oder Uhrzeit."
          : anzahl === 1 ? "Das ist 1 Termin." : `Das sind ${anzahl} Termine.`}
      </p>

      {kollisionen.length > 0 && (
        <div className="sf-konflikt" role="status">
          <b>
            <svg viewBox="0 0 24 24" aria-hidden="true" focusable="false">
              <path d="M12 3 2 20h20zM12 10v4M12 17.5v.5" fill="none" stroke="currentColor" strokeWidth="2" strokeLinecap="round" strokeLinejoin="round" />
            </svg>
            {kollisionen.length} {kollisionen.length === 1 ? "Termin überschneidet" : "Termine überschneiden"} sich mit Buchungen
          </b>
          <ul>
            {kollisionen.map((k, i) => (
              <li key={i}>
                {TERMIN.format(new Date(k.beginn))} · {UHR.format(new Date(k.beginn))}{" "}
                {k.belegt_von ?? (k.sorte === "sperrung" ? "andere Sperrung" : "unbekannt")}
              </li>
            ))}
          </ul>
          <p>Diese Buchungen werden abgesagt, die Spieler bekommen Nachricht.</p>
        </div>
      )}

      {meldung && <Rueckmeldung meldung={meldung} />}

      <button type="button" className="knopf haupt block gross" disabled={laeuft || anzahl === 0 || sperrgrund !== null} onClick={anlegen}>
        <KnopfInhalt laedt={laeuft} ladetext="Wird angelegt…">{anzahl > 0 ? `${anzahl} ${anzahl === 1 ? "Termin" : "Termine"} anlegen` : "Serie anlegen"}</KnopfInhalt>
      </button>
      {sperrgrund && <p className="sf-grund">{sperrgrund}</p>}
    </div>
  );

  if (mobil) {
    return <FensterKnopf titel="Neue Serie" offen zurueck={zurueck}>{inhalt}</FensterKnopf>;
  }

  return (
    <aside className="serien-blatt kasten-felder" aria-label="Neue Serie">
      <header>
        <h2>Neue Serie</h2>
        <Link className="blatt-zu" href={zurueck} aria-label="Schließen">
          <svg viewBox="0 0 24 24" width="18" height="18" aria-hidden="true">
            <path d="M6 6l12 12M18 6 6 18" fill="none" stroke="currentColor" strokeWidth="2" strokeLinecap="round" />
          </svg>
        </Link>
      </header>
      {inhalt}
    </aside>
  );
}
