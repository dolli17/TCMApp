"use client";

import { useEffect, useState, useTransition } from "react";
import { berlinDay } from "@tcm/core";
import { useRouter } from "next/navigation";
import { serieAnlegen, serieVorschau, type Kollision } from "@/app/admin/plaetze/aktionen";
import { KnopfInhalt } from "@/components/KnopfInhalt";
import { Rueckmeldung } from "@/components/Rueckmeldung";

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
}: {
  plaetze: { id: string; name: string }[];
  arten: { code: string; name: string }[];
}) {
  const router = useRouter();
  const heute = berlinDay(new Date());

  const [form, setForm] = useState({
    courtId: plaetze[0]?.id ?? "",
    bookingTypeCode: arten[0]?.code ?? "training",
    weekday: 2,
    startTime: "18:30",
    endTime: "20:00",
    validFrom: heute,
    validTo: heute,
    title: "",
  });
  const [vorschau, setVorschau] = useState<Kollision[] | null>(null);
  const [meldung, setMeldung] = useState<{ ok: boolean; text: string } | null>(null);
  const [laeuft, starte] = useTransition();
  const [prueft, setPrueft] = useState(false);

  // Die Vorschau folgt jeder Änderung, kurz verzögert.
  useEffect(() => {
    setVorschau(null);
    if (!form.courtId || form.validTo < form.validFrom || form.endTime <= form.startTime) return;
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
  }, [form]);

  const kollisionen = (vorschau ?? []).filter((t) => t.conflict_booking_id);
  const tag = TAGE.find((t) => t.wert === form.weekday)!;
  const platz = plaetze.find((p) => p.id === form.courtId)?.name ?? "";
  const neu = (teil: Partial<typeof form>) => { setMeldung(null); setForm({ ...form, ...teil }); };

  function anlegen() {
    starte(async () => {
      const r = await serieAnlegen({ ...form, verdraengen: kollisionen.length > 0 });
      setMeldung({ ok: r.ok, text: r.meldung ?? "" });
      if (r.ok) {
        setForm({ ...form, title: "" });
        router.refresh();
      }
    });
  }

  const sperrgrund = form.title.trim() === "" ? "Erst einen Titel eingeben." : form.endTime <= form.startTime ? "Bis liegt vor Von." : form.validTo < form.validFrom ? "Das Ende liegt vor dem Anfang." : null;

  return (
    <div className="serienformular sf">
      <label className="sf-feld">
        <span>Titel</span>
        <input value={form.title} onChange={(e) => neu({ title: e.target.value })} placeholder="z. B. Training Damen 40" />
      </label>
      <div className="sf-zwei">
        <label className="sf-feld">
          <span>Art</span>
          <select value={form.bookingTypeCode} onChange={(e) => neu({ bookingTypeCode: e.target.value })}>
            {arten.map((a) => <option key={a.code} value={a.code}>{a.name}</option>)}
          </select>
        </label>
        <label className="sf-feld">
          <span>Platz</span>
          <select value={form.courtId} onChange={(e) => neu({ courtId: e.target.value })}>
            {plaetze.map((p) => <option key={p.id} value={p.id}>{p.name}</option>)}
          </select>
        </label>
      </div>

      <fieldset className="sf-tage">
        <legend>Jeden</legend>
        <div>
          {TAGE.map((t) => (
            <button key={t.wert} type="button" aria-pressed={form.weekday === t.wert} aria-label={t.lang} onClick={() => neu({ weekday: t.wert })}>
              {t.kurz}
            </button>
          ))}
        </div>
      </fieldset>

      <div className="sf-zwei">
        <label className="sf-feld">
          <span>Von</span>
          <input type="time" step={1800} value={form.startTime} onChange={(e) => neu({ startTime: e.target.value })} />
        </label>
        <label className="sf-feld">
          <span>Bis</span>
          <input type="time" step={1800} value={form.endTime} onChange={(e) => neu({ endTime: e.target.value })} />
        </label>
      </div>
      <div className="sf-zwei">
        <label className="sf-feld">
          <span>Ab</span>
          <input type="date" value={form.validFrom} onChange={(e) => neu({ validFrom: e.target.value })} />
        </label>
        <label className="sf-feld">
          <span>Bis einschließlich</span>
          <input type="date" value={form.validTo} onChange={(e) => neu({ validTo: e.target.value })} />
        </label>
      </div>

      <p className="sf-satz" role="status">
        Jeden {tag.kurz} von {form.startTime} bis {form.endTime} auf {platz}, vom {tagMonat(form.validFrom)} bis{" "}
        {tagMonat(form.validTo)}.{" "}
        {vorschau ? `Das sind ${vorschau.length} ${vorschau.length === 1 ? "Termin" : "Termine"}.` : prueft ? "Termine werden gezählt …" : ""}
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
                {TERMIN.format(new Date(k.starts_at))} · {UHR.format(new Date(k.starts_at))}{" "}
                {k.conflict_member_name ?? (k.conflict_kind === "blocking" ? "andere Sperrung" : "unbekannt")}
              </li>
            ))}
          </ul>
          <p>Diese Buchungen werden abgesagt, die Spieler bekommen Nachricht.</p>
        </div>
      )}

      {meldung && <Rueckmeldung meldung={meldung} />}

      <button type="button" className="knopf haupt block gross" disabled={laeuft || !vorschau || sperrgrund !== null} onClick={anlegen}>
        <KnopfInhalt laedt={laeuft} ladetext="Wird angelegt…">{vorschau ? `${vorschau.length} ${vorschau.length === 1 ? "Termin" : "Termine"} anlegen` : "Serie anlegen"}</KnopfInhalt>
      </button>
      {sperrgrund && <p className="sf-grund">{sperrgrund}</p>}
    </div>
  );
}
