"use client";

import { useRouter } from "next/navigation";
import { useEffect, useRef, useState, useTransition } from "react";
import { berlinDay, formatCents } from "@tcm/core";
import { antragAblehnen, antragAlsSpam, antragAnnehmen } from "@/app/admin/mitglieder/antraege/aktionen";
import type { Beitragsart } from "@/lib/beitragsarten";
import { Leerzustand } from "@/components/Leerzustand";
import { KnopfInhalt } from "@/components/KnopfInhalt";
import { Rueckmeldung } from "@/components/Rueckmeldung";

export interface Antrag {
  id: string;
  first_name: string;
  last_name: string;
  salutation: string | null;
  gender: string | null;
  birthday: string;
  email: string;
  phone: string | null;
  mobile: string | null;
  street: string | null;
  postcode: string | null;
  city: string | null;
  emergency_contact_name: string | null;
  emergency_contact_phone: string | null;
  guardian_name: string | null;
  guardian_email: string | null;
  desired_fee_type_id: string | null;
  attribute_choices: Record<string, boolean> | null;
  message: string | null;
  status: string;
  possible_duplicate: boolean;
  submitted_at: string;
}

const STATUS_TEXT: Record<string, string> = { new: "offen", accepted: "aufgenommen", declined: "abgelehnt", spam: "Spam" };
const GESCHLECHT: Record<string, string> = { female: "weiblich", male: "männlich", diverse: "divers" };

const datum = (w: string) => new Intl.DateTimeFormat("de-DE", { timeZone: "Europe/Berlin" }).format(new Date(w));
const langDatum = (w: string) => new Intl.DateTimeFormat("de-DE", { timeZone: "Europe/Berlin", day: "numeric", month: "long" }).format(new Date(w));
const alter = (g: string) => Math.floor((Date.now() - new Date(g).getTime()) / 31_557_600_000);

function vorTagen(w: string): string {
  const tage = Math.floor((Date.now() - new Date(w).getTime()) / 864e5);
  return tage <= 0 ? "heute" : tage === 1 ? "gestern" : `vor ${tage} Tagen`;
}

/**
 * Die Anträge in drei Spalten (Board VwAntraege): links die Liste, in der
 * Mitte der gewählte Antrag, rechts „Aufnehmen“ mit Nummer, Eintritt und
 * Beitragsart, darunter Ablehnen und Spam. Taste A nimmt auf, Pfeil runter
 * springt zum nächsten Antrag.
 */
export function AntragsAkte({ antraege, beitragsarten, jahr }: {
  antraege: Antrag[];
  beitragsarten: Beitragsart[];
  jahr: number;
}) {
  const router = useRouter();
  const [gewaehlt, setGewaehlt] = useState<string | null>(antraege[0]?.id ?? null);
  const antrag = antraege.find((a) => a.id === gewaehlt) ?? antraege[0] ?? null;
  const index = antrag ? antraege.indexOf(antrag) : -1;

  if (!antrag) return <Leerzustand text="Keine Anträge in dieser Ansicht." />;

  function waehle(id: string) {
    setGewaehlt(id);
  }

  return (
    <div className="antrag-raster">
      <ul className="liste-gruppe antrag-liste" aria-label="Anträge">
        {antraege.map((a) => (
          <li key={a.id}>
            <button
              type="button"
              className="listenzeile"
              aria-current={a.id === antrag.id ? "true" : undefined}
              onClick={() => waehle(a.id)}
            >
              <span className="avatar" aria-hidden="true">{`${a.first_name.charAt(0)}${a.last_name.charAt(0)}`.toUpperCase()}</span>
              <span className="text">
                <b className="titel">{a.first_name} {a.last_name}</b>
                <small>
                  {[beitragsarten.find((b) => b.id === a.desired_fee_type_id)?.name, vorTagen(a.submitted_at)].filter(Boolean).join(" · ")}
                  <span className="sr-only"> · {a.email}</span>
                </small>
              </span>
              {a.status === "new" && a.possible_duplicate ? (
                <span className="antrag-marke gelb">Dublette?</span>
              ) : a.status !== "new" ? (
                <span className="antrag-marke">{STATUS_TEXT[a.status] ?? a.status}</span>
              ) : null}
            </button>
          </li>
        ))}
      </ul>

      <AntragsInhalt
        key={antrag.id}
        antrag={antrag}
        nummer={index + 1}
        gesamt={antraege.length}
        beitragsarten={beitragsarten}
        jahr={jahr}
        onNaechster={() => {
          const n = antraege[index + 1] ?? antraege[0];
          if (n) waehle(n.id);
        }}
        onErledigt={() => router.refresh()}
      />
    </div>
  );
}

function AntragsInhalt({ antrag, nummer, gesamt, beitragsarten, jahr, onNaechster, onErledigt }: {
  antrag: Antrag;
  nummer: number;
  gesamt: number;
  beitragsarten: Beitragsart[];
  jahr: number;
  onNaechster: () => void;
  onErledigt: () => void;
}) {
  const router = useRouter();
  const form = useRef<HTMLFormElement>(null);
  const [meldung, setMeldung] = useState<{ ok: boolean; text: string } | null>(null);
  const [laeuft, starte] = useTransition();
  const [ablehnenOffen, setAblehnenOffen] = useState(false);
  const [grund, setGrund] = useState("");
  const [aufgenommen, setAufgenommen] = useState<string | null>(null);
  const [art, setArt] = useState(antrag.desired_fee_type_id ?? "");
  const offen = antrag.status === "new";
  const jahre = alter(antrag.birthday);
  const beitrag = beitragsarten.find((b) => b.id === art);
  const einwilligungen = Object.entries(antrag.attribute_choices ?? {}).filter(([, v]) => v).map(([k]) => k);

  // Tastatur wie im Board: A nimmt auf, Pfeil runter (oder J) zeigt den nächsten.
  useEffect(() => {
    function taste(e: KeyboardEvent) {
      const ziel = e.target as HTMLElement;
      if (e.metaKey || e.ctrlKey || e.altKey || ziel.closest("input, select, textarea, [contenteditable]")) return;
      if (e.key === "ArrowDown" || e.key === "j") {
        e.preventDefault();
        onNaechster();
      } else if ((e.key === "a" || e.key === "A") && offen && !aufgenommen && !ablehnenOffen) {
        e.preventDefault();
        form.current?.requestSubmit();
      }
    }
    window.addEventListener("keydown", taste);
    return () => window.removeEventListener("keydown", taste);
  }, [onNaechster, offen, aufgenommen, ablehnenOffen]);

  function annehmen(fd: FormData) {
    starte(async () => {
      const e = await antragAnnehmen(fd);
      setMeldung({ ok: e.ok, text: e.meldung });
      // Keine Weiterleitung: in der Meldung steht die vergebene Nummer.
      if (e.ok && e.memberId) setAufgenommen(e.memberId);
    });
  }
  function ablehnen() {
    starte(async () => {
      const e = await antragAblehnen(antrag.id, grund);
      setMeldung({ ok: e.ok, text: e.meldung });
      if (e.ok) onErledigt();
    });
  }
  function spam() {
    starte(async () => {
      const e = await antragAlsSpam(antrag.id);
      setMeldung({ ok: e.ok, text: e.meldung });
      if (e.ok) onErledigt();
    });
  }

  const anschrift = [antrag.street, [antrag.postcode, antrag.city].filter(Boolean).join(" ")].filter(Boolean).join(", ");

  return (
    <>
      <section className="antrag-akte antrag-detail" aria-label={`Antrag von ${antrag.first_name} ${antrag.last_name}`}>
        <header className="antrag-kopf">
          <span className="avatar gross" aria-hidden="true">{`${antrag.first_name.charAt(0)}${antrag.last_name.charAt(0)}`.toUpperCase()}</span>
          <div>
            <h2>{antrag.first_name} {antrag.last_name}</h2>
            <p>Eingegangen am {langDatum(antrag.submitted_at)} · E-Mail bestätigt</p>
          </div>
          <span className="antrag-zaehler">{nummer} von {gesamt}</span>
        </header>

        {antrag.possible_duplicate && (
          <div className="hinweis">
            Zu dieser E-Mail-Adresse gibt es bereits ein Mitglied. Bitte vor der Aufnahme prüfen, ob es sich um dieselbe Person handelt.
          </div>
        )}
        {antrag.message && <blockquote className="antrag-nachricht">„{antrag.message}“</blockquote>}

        <h3>Person</h3>
        <dl className="antrag-angaben">
          <div><dt>Geburtstag</dt><dd>{datum(antrag.birthday)}{jahre < 18 ? ` (${jahre}, minderjährig)` : ""}</dd></div>
          {antrag.gender && <div><dt>Geschlecht</dt><dd>{GESCHLECHT[antrag.gender] ?? antrag.gender}</dd></div>}
          <div><dt>E-Mail</dt><dd>{antrag.email}</dd></div>
          <div><dt>Mobil</dt><dd>{antrag.mobile ?? antrag.phone ?? "—"}</dd></div>
          <div><dt>Adresse</dt><dd>{anschrift || "—"}</dd></div>
          {antrag.emergency_contact_name && (
            <div><dt>Notfallkontakt</dt><dd>{antrag.emergency_contact_name}{antrag.emergency_contact_phone ? ` · ${antrag.emergency_contact_phone}` : ""}</dd></div>
          )}
          {(antrag.guardian_name || antrag.guardian_email) && (
            <div><dt>Erziehungsberechtigt</dt><dd>{[antrag.guardian_name, antrag.guardian_email].filter(Boolean).join(" · ")}</dd></div>
          )}
        </dl>

        <h3>Angaben zum Verein</h3>
        <dl className="antrag-angaben">
          <div><dt>Gewünschte Beitragsart</dt><dd>{beitragsarten.find((b) => b.id === antrag.desired_fee_type_id)?.name ?? "keine Angabe"}</dd></div>
          {einwilligungen.length > 0 && <div><dt>Einwilligungen</dt><dd>{einwilligungen.join(", ")}</dd></div>}
          <div><dt>Datenschutz</dt><dd>zugestimmt am {langDatum(antrag.submitted_at)}</dd></div>
        </dl>
      </section>

      <aside className="antrag-akte antrag-entscheidung" aria-label="Entscheidung">
        {meldung && (
          <Rueckmeldung bleibt meldung={meldung} />
        )}
        {!offen ? (
          <>
            <h2>{STATUS_TEXT[antrag.status] ?? antrag.status}</h2>
            <p className="beschreibung">Dieser Antrag ist erledigt.</p>
          </>
        ) : aufgenommen ? (
          <div className="antrag-knoepfe">
            <button type="button" className="knopf haupt" onClick={() => router.push(`/admin/mitglieder/${aufgenommen}`)}>
              Zum neuen Mitglied
            </button>
            <button type="button" className="knopf leise" onClick={onErledigt}>Nächster Antrag</button>
          </div>
        ) : !ablehnenOffen ? (
          <form ref={form} action={annehmen}>
            <input type="hidden" name="antrag" value={antrag.id} />
            <h2>Aufnehmen</h2>
            <p className="beschreibung">Legt das Mitglied an und schickt die Einladung zur App.</p>
            <label className="antrag-feld">
              <span>Mitgliedsnummer</span>
              <input name="number" placeholder="automatisch" />
            </label>
            <label className="antrag-feld">
              <span>Mitglied ab</span>
              <input type="date" name="started_on" defaultValue={berlinDay(new Date())} />
            </label>
            <label className="antrag-feld">
              <span>Beitragsart</span>
              <select name="fee_type" value={art} onChange={(e) => setArt(e.target.value)}>
                <option value="">später festlegen</option>
                {beitragsarten.map((b) => (
                  <option key={b.id} value={b.id}>{b.name}</option>
                ))}
              </select>
            </label>
            {beitrag?.preis_cents != null && (
              <p className="beschreibung">Beitrag {jahr}: <b>{formatCents(beitrag.preis_cents)}</b>, im nächsten Beitragslauf.</p>
            )}
            <p className="beschreibung klein">Das neue Mitglied bekommt sofort eine Einladung zur App an {antrag.email}.</p>
            <button className="knopf haupt breit" disabled={laeuft}>
              <svg viewBox="0 0 24 24" aria-hidden="true" focusable="false"><path d="m5 12 5 5 9-10" fill="none" stroke="currentColor" strokeWidth="2.2" strokeLinecap="round" strokeLinejoin="round" /></svg>
              <KnopfInhalt laedt={laeuft} ladetext="Wird aufgenommen…">Aufnehmen</KnopfInhalt>
            </button>
            <div className="antrag-knoepfe">
              <button data-laden type="button" className="knopf leise gefahr-text" disabled={laeuft} onClick={() => setAblehnenOffen(true)}>Ablehnen …</button>
              <button data-laden type="button" className="knopf leise" disabled={laeuft} onClick={spam}>
                <svg viewBox="0 0 24 24" aria-hidden="true" focusable="false"><path d="M12 21a9 9 0 1 0 0-18 9 9 0 0 0 0 18zM9 9l6 6M15 9l-6 6" fill="none" stroke="currentColor" strokeWidth="1.8" strokeLinecap="round" /></svg>
                Spam
              </button>
            </div>
            <p className="tasten" aria-hidden="true"><kbd>A</kbd> Aufnehmen <kbd>↓</kbd> Nächster Antrag</p>
          </form>
        ) : (
          <div>
            <h2>Ablehnen</h2>
            <label className="antrag-feld">
              <span>Grund (nur für die Akte)</span>
              <input value={grund} onChange={(e) => setGrund(e.target.value)} />
            </label>
            <p className="beschreibung klein">Es geht keine automatische Absage raus – die schreibt der Vorstand persönlich.</p>
            <div className="antrag-knoepfe">
              <button data-laden type="button" className="knopf leise" disabled={laeuft} onClick={() => setAblehnenOffen(false)}>Zurück</button>
              <button type="button" className="knopf gefahr" disabled={laeuft} onClick={ablehnen}>
                <KnopfInhalt laedt={laeuft} ladetext="Wird abgelehnt…">Wirklich ablehnen</KnopfInhalt>
              </button>
            </div>
          </div>
        )}
      </aside>
    </>
  );
}
