"use client";

import { useRouter } from "next/navigation";
import { BlattKopf } from "@/components/BlattKopf";
import { useEffect, useRef, useState, useTransition } from "react";
import { berlinDay, formatCents } from "@tcm/core";
import { mitgliedAnlegen } from "@/app/admin/mitglieder/aktionen";
import type { Beitragsart } from "@/lib/beitragsarten";
import { useVerwerfenFrage } from "@/components/VerwerfenFrage";
import { HinweisFeld } from "@/components/HinweisFeld";
import { KapselFeld } from "./KapselFeld";
import { KnopfInhalt } from "@/components/KnopfInhalt";
import { Rueckmeldung } from "@/components/Rueckmeldung";

/**
 * Neues Mitglied anlegen.
 *
 * Natives <dialog> wie im Buchungsfenster: es bringt Fokusfalle, Escape zum
 * Schließen und Inertheit des Hintergrunds mit. Breiter als das Standardfenster,
 * weil hier zwei Spalten Formular stehen statt einer.
 *
 * Erst die Person, dann die Einladung (person_anlegen, danach der
 * Anmeldedienst). Alles Weitere (Rechtliches, Mandat) ergänzt die Person
 * selbst im Onboarding.
 */
export function MitgliedAnlegenFenster({
  beitragsarten,
  onSchliessen,
}: {
  beitragsarten: Beitragsart[];
  onSchliessen: () => void;
}) {
  const dialog = useRef<HTMLDialogElement>(null);
  const router = useRouter();
  const [meldung, setMeldung] = useState<{ ok: boolean; text: string } | null>(null);
  const [laeuft, starte] = useTransition();
  // Mit Adresse geht die Einladung gleich mit raus – das sagt der Knopf (U47).
  const [email, setEmail] = useState("");
  const { fenster, rueckfrage } = useVerwerfenFrage(dialog, onSchliessen);

  useEffect(() => {
    const el = dialog.current;
    if (el && !el.open) el.showModal();
    // Sonst stünde der Fokus auf dem Schließen-Knopf oben (U61).
    el?.querySelector<HTMLInputElement>("input[name=vorname]")?.focus();
  }, []);

  function abschicken(fd: FormData) {
    starte(async () => {
      const e = await mitgliedAnlegen(fd);
      setMeldung({ ok: e.ok, text: e.meldung });
      // Direkt auf die Detailseite, um das neue Mitglied gleich zu sehen.
      if (e.ok && e.id) router.push(`/admin/mitglieder/${e.id}`);
    });
  }

  const heute = berlinDay(new Date());

  return (
    <dialog
      ref={dialog}
      className="fenster blatt blatt-neu kasten-felder breit"
      {...fenster}
      aria-label="Mitglied anlegen"
    >
      <span className="griff" aria-hidden="true" />
      <BlattKopf titel="Mitglied anlegen" onSchliessen={() => dialog.current?.close()} />
      {/* Kurz, damit die Beitragsart am Desktop ohne Rollen sichtbar bleibt (U61).
          Die Nummer erklärt sich über ihren Hinweis, der Eintritt über "freiwillig". */}
      <p className="gruppen-fuss blatt-einleitung">
        Mit E-Mail-Adresse geht sofort die Einladung zur App raus. Ohne Adresse entsteht
        die Person ohne Zugang; einladen geht später in der Akte.
      </p>
      {rueckfrage}

      <form action={abschicken}>
        <div className="fenster-inhalt">
          {meldung && (
            <Rueckmeldung meldung={meldung} />
          )}

          <div className="formraster">
            <label className="halb">
              <span>Vorname</span>
              <input placeholder=" " name="vorname" required autoComplete="off" />
            </label>
            <label className="halb">
              <span>Nachname</span>
              <input placeholder=" " name="nachname" required autoComplete="off" />
            </label>
            <label className="halb">
              <span>Geschlecht</span>
              <select name="geschlecht" required defaultValue="">
                <option value="" disabled>
                  Bitte wählen
                </option>
                <option value="weiblich">weiblich</option>
                <option value="maennlich">männlich</option>
                <option value="divers">divers</option>
              </select>
            </label>
            <label className="halb">
              <span>Geburtstag</span>
              <KapselFeld type="date" name="geburtsdatum" required max={heute} />
            </label>
            <label className="halb">
              <span>E-Mail <small className="freiwillig">(für den Zugang)</small></span>
              <input
                placeholder=" "
                type="email"
                name="email"
                autoComplete="off"
                value={email}
                onChange={(e) => setEmail(e.target.value)}
              />
            </label>
            <label className="halb">
              <span>Telefon</span>
              <input placeholder=" " type="tel" name="mobil" required autoComplete="off" />
            </label>
            <label className="breit">
              <span>Straße und Hausnummer</span>
              <input placeholder=" " name="strasse" required autoComplete="off" />
            </label>
            <label className="halb">
              <span>PLZ</span>
              <input placeholder=" " name="plz" required autoComplete="off" inputMode="numeric" />
            </label>
            <label className="halb">
              <span>Ort</span>
              <input placeholder=" " name="ort" required autoComplete="off" />
            </label>
            <HinweisFeld className="halb" name="Mitgliedsnummer" hinweis="Leer: automatisch vergeben.">
              {(angaben) => <input {...angaben} name="nummer" autoComplete="off" />}
            </HinweisFeld>
            <label className="halb">
              <span>Eintritt <small className="freiwillig">(freiwillig)</small></span>
              <KapselFeld type="date" name="beginn" defaultValue={heute} />
            </label>
            <label className="breit">
              <span>Beitragsart <small className="freiwillig">(freiwillig)</small></span>
              <select name="beitragsart" defaultValue="">
                <option value="">später festlegen</option>
                {beitragsarten.map((b) => (
                  <option key={b.id} value={b.id}>
                    {b.name}
                    {b.preis_cent !== null ? ` – ${formatCents(b.preis_cent)}` : ""}
                  </option>
                ))}
              </select>
            </label>
          </div>
        </div>

        <div className="fenster-fuss haftend">
          <button
            type="button"
            className="knopf leise"
            disabled={laeuft}
            onClick={() => dialog.current?.close()}
          >
            Abbrechen
          </button>
          <button className="knopf haupt" disabled={laeuft}>
            <KnopfInhalt laedt={laeuft} ladetext="Wird angelegt…">{email.trim() ? "Anlegen und einladen" : "Anlegen"}</KnopfInhalt>
          </button>
        </div>
      </form>
    </dialog>
  );
}
