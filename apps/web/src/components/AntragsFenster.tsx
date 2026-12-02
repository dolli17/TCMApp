"use client";

import { useRouter } from "next/navigation";
import { useEffect, useRef, useState, useTransition } from "react";
import { berlinDay, formatCents } from "@tcm/core";
import {
  antragAblehnen,
  antragAlsSpam,
  antragAnnehmen,
} from "@/app/admin/mitglieder/antraege/aktionen";
import type { Beitragsart } from "@/lib/beitragsarten";
import { useVerwerfenFrage } from "@/components/VerwerfenFrage";
import { KapselFeld } from "./KapselFeld";

export type { Beitragsart };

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

function datum(wert: string | null): string {
  return wert ? new Intl.DateTimeFormat("de-DE").format(new Date(wert)) : "—";
}

const GESCHLECHT: Record<string, string> = {
  female: "weiblich",
  male: "männlich",
  diverse: "divers",
};

function alter(geburtstag: string): number {
  return Math.floor((Date.now() - new Date(geburtstag).getTime()) / 31_557_600_000);
}

/**
 * Einen Antrag ansehen und entscheiden.
 *
 * Drei Wege hinaus: annehmen, ablehnen, als Spam kennzeichnen. Die Annahme ist
 * der einzige, der etwas anlegt – und sie verschickt gleich die Einladung,
 * weil ein Zugang ohne Einladung dem neuen Mitglied nichts nützt.
 */
export function AntragsFenster({
  antrag,
  beitragsarten,
  onSchliessen,
}: {
  antrag: Antrag;
  beitragsarten: Beitragsart[];
  onSchliessen: () => void;
}) {
  const dialog = useRef<HTMLDialogElement>(null);
  const router = useRouter();
  const [meldung, setMeldung] = useState<{ ok: boolean; text: string } | null>(null);
  const [laeuft, starte] = useTransition();
  const [ablehnenOffen, setAblehnenOffen] = useState(false);
  const [grund, setGrund] = useState("");

  useEffect(() => {
    const el = dialog.current;
    if (el && !el.open) el.showModal();
  }, []);

  const [aufgenommen, setAufgenommen] = useState<string | null>(null);
  const { fenster, rueckfrage } = useVerwerfenFrage(dialog, () => {
    // Erst jetzt auffrischen: währenddessen würde der Teilbau samt
    // Fenster ersetzt.
    if (aufgenommen) router.refresh();
    onSchliessen();
  });

  function annehmen(fd: FormData) {
    starte(async () => {
      const e = await antragAnnehmen(fd);
      setMeldung({ ok: e.ok, text: e.meldung });
      // Bewusst keine automatische Weiterleitung: in der Meldung steht die
      // vergebene Mitgliedsnummer, und ob die Einladung rausging. Wer das
      // wegblendet, bevor es jemand lesen konnte, hat nichts gewonnen.
      if (e.ok && e.memberId) setAufgenommen(e.memberId);
    });
  }

  function ablehnen() {
    starte(async () => {
      const e = await antragAblehnen(antrag.id, grund);
      setMeldung({ ok: e.ok, text: e.meldung });
      if (e.ok) dialog.current?.close();
    });
  }

  function spam() {
    starte(async () => {
      const e = await antragAlsSpam(antrag.id);
      setMeldung({ ok: e.ok, text: e.meldung });
      if (e.ok) dialog.current?.close();
    });
  }

  const jahre = alter(antrag.birthday);
  const einwilligungen = Object.entries(antrag.attribute_choices ?? {})
    .filter(([, v]) => v)
    .map(([k]) => k);

  return (
    <dialog
      ref={dialog}
      className="fenster blatt breit"
      {...fenster}
      aria-label={`Antrag von ${antrag.first_name} ${antrag.last_name}`}
    >
      <span className="griff" aria-hidden="true" />
      {/* Kopf wie das iOS-Blatt (TCM-57): Abbrechen links, Titel klein in der Mitte. */}
      <div className="fenster-kopf blatt-kopf">
        <button type="button" className="blatt-abbrechen" onClick={() => dialog.current?.close()}>
          Abbrechen
        </button>
        <div className="blatt-kopf-titel">
          <h2>
            {antrag.last_name}, {antrag.first_name}
          </h2>
          <p>
            Eingegangen am {datum(antrag.submitted_at)} · {jahre} Jahre
            {jahre < 18 ? " (minderjährig)" : ""}
          </p>
        </div>
        <span aria-hidden="true" />
      </div>

      {rueckfrage}

      {/* Ein Formular über Inhalt und Fuß statt eines Knopfes mit form-Attribut:
          das ist dieselbe Struktur wie im Anlegen-Fenster und kommt ohne
          Fernsteuerung aus. */}
      <form action={annehmen}>
      <input type="hidden" name="antrag" value={antrag.id} />

      <div className="fenster-inhalt">
        {meldung && (
          <div className={`hinweis ${meldung.ok ? "erfolg" : "fehler"}`} role="status">
            {meldung.text}
          </div>
        )}

        {antrag.possible_duplicate && (
          <div className="hinweis">
            Zu dieser E-Mail-Adresse gibt es bereits ein Mitglied. Bitte vor der Aufnahme prüfen,
            ob es sich um dieselbe Person handelt.
          </div>
        )}

        <dl className="angaben gruppe">
          <div>
            <dt>E-Mail</dt>
            <dd>{antrag.email}</dd>
          </div>
          <div>
            <dt>Telefon</dt>
            <dd>{antrag.mobile ?? antrag.phone ?? "—"}</dd>
          </div>
          <div>
            <dt>Geburtstag</dt>
            <dd>{datum(antrag.birthday)}</dd>
          </div>
          <div>
            <dt>Geschlecht</dt>
            <dd>{antrag.gender ? (GESCHLECHT[antrag.gender] ?? antrag.gender) : "—"}</dd>
          </div>
          <div>
            <dt>Anschrift</dt>
            <dd>
              {antrag.street ?? "—"}
              {antrag.postcode || antrag.city ? (
                <>
                  <br />
                  {antrag.postcode} {antrag.city}
                </>
              ) : null}
            </dd>
          </div>
          {/* Erziehungsberechtigte, Notfallkontakt und Einwilligungen fragt der
              Antrag nicht mehr ab, sie kommen im Onboarding. Alte Anträge
              zeigen sie weiter, falls vorhanden. */}
          {(antrag.guardian_name || antrag.guardian_email) && (
            <div>
              <dt>Erziehungsberechtigte</dt>
              <dd>
                {antrag.guardian_name ?? "—"}
                {antrag.guardian_email ? <> · {antrag.guardian_email}</> : null}
              </dd>
            </div>
          )}
          {antrag.emergency_contact_name && (
            <div>
              <dt>Notfallkontakt</dt>
              <dd>
                {antrag.emergency_contact_name} · {antrag.emergency_contact_phone ?? "—"}
              </dd>
            </div>
          )}
          {einwilligungen.length > 0 && (
            <div>
              <dt>Einwilligungen</dt>
              <dd>{einwilligungen.join(", ")}</dd>
            </div>
          )}
          {antrag.message && (
            <div>
              <dt>Nachricht</dt>
              <dd>{antrag.message}</dd>
            </div>
          )}
        </dl>

        {!ablehnenOffen ? (
          <>
            <h3 className="dpl">Aufnehmen</h3>
            <div className="formraster">
              <label>
                <span>Mitgliedsnummer</span>
                <input name="number" placeholder="automatisch" />
              </label>
              <label>
                <span>Eintritt</span>
                <KapselFeld
                  type="date"
                  name="started_on"
                  defaultValue={berlinDay(new Date())}
                />
              </label>
              <label>
                <span>Beitragsart</span>
                <select name="fee_type" defaultValue={antrag.desired_fee_type_id ?? ""}>
                  <option value="">später festlegen</option>
                  {beitragsarten.map((b) => (
                    <option key={b.id} value={b.id}>
                      {b.name}
                      {b.preis_cents !== null ? ` – ${formatCents(b.preis_cents)}` : ""}
                    </option>
                  ))}
                </select>
                {antrag.desired_fee_type_id && (
                  <span className="beschreibung">Vorbelegt mit dem Wunsch aus dem Antrag.</span>
                )}
              </label>
            </div>

            <p className="beschreibung">
              Das neue Mitglied bekommt sofort eine Einladung zur App an {antrag.email}.
            </p>
          </>
        ) : (
          <>
            <h3 className="dpl">Ablehnen</h3>
            <label>
              <span>Grund (nur für die Akte)</span>
              <input value={grund} onChange={(e) => setGrund(e.target.value)} />
              <span className="beschreibung">
                Es geht keine automatische Absage raus – die schreibt der Vorstand persönlich.
              </span>
            </label>
          </>
        )}
      </div>

      <div className="fenster-fuss">
        {aufgenommen ? (
          <>
            <button type="button" className="knopf leise" onClick={() => dialog.current?.close()}>
              Schließen
            </button>
            <button
              type="button"
              className="knopf"
              onClick={() => router.push(`/admin/mitglieder/${aufgenommen}`)}
            >
              Zum neuen Mitglied
            </button>
          </>
        ) : !ablehnenOffen ? (
          <>
            <button type="button" className="knopf leise klein" disabled={laeuft} onClick={spam}>
              Spam
            </button>
            <button
              type="button"
              className="knopf leise"
              disabled={laeuft}
              onClick={() => setAblehnenOffen(true)}
            >
              Ablehnen
            </button>
            <button className="knopf" disabled={laeuft}>
              {laeuft ? "Wird aufgenommen…" : "Aufnehmen"}
            </button>
          </>
        ) : (
          <>
            <button
              type="button"
              className="knopf leise"
              disabled={laeuft}
              onClick={() => setAblehnenOffen(false)}
            >
              Zurück
            </button>
            <button type="button" className="knopf gefahr" disabled={laeuft} onClick={ablehnen}>
              {laeuft ? "Wird abgelehnt…" : "Wirklich ablehnen"}
            </button>
          </>
        )}
      </div>
      </form>
    </dialog>
  );
}
