"use client";

import { useRouter } from "next/navigation";
import { useState, useTransition } from "react";
import {
  EVENT_KINDS, EVENT_KIND_LABEL, eventFormularPruefen, type EventFormular, type EventKind,
} from "@tcm/core";
import { veranstaltungSpeichern } from "@/app/admin/veranstaltungen/aktionen";
import { HinweisFeld } from "@/components/HinweisFeld";
import { KapselFeld } from "./KapselFeld";

/**
 * Neue Veranstaltung anlegen oder eine bestehende bearbeiten (Entwurf
 * AdminFormular).
 *
 * Geprüft wird zweimal: vorab mit eventFormularPruefen, damit ein Tippfehler
 * sofort auffällt, und verbindlich in veranstaltung_speichern. Was die Datenbank
 * zusätzlich weiß (wie viele schon angemeldet sind, ob der Anmeldeschluss
 * vorbei ist), meldet sie zurück.
 */
export function VeranstaltungsFormular({
  id,
  detail,
  anfang,
  entwurf,
  angemeldet = 0,
  bisher = null,
}: {
  /** null = neu */
  id: string | null;
  detail?: string;
  anfang: EventFormular;
  /** Noch nicht veröffentlicht: dann gibt es "Als Entwurf speichern" und "Veröffentlichen" */
  entwurf: boolean;
  /** Schon angemeldete Personen, für den Hinweis bei den Plätzen */
  angemeldet?: number;
  /** Die gespeicherte Art und ob es schon Anmeldungen gibt: dann bleibt die Art fest. */
  bisher?: { art: EventKind; hat_anmeldungen: boolean } | null;
}) {
  const router = useRouter();
  const [f, setF] = useState<EventFormular>(anfang);
  const [fehler, setFehler] = useState<string | null>(null);
  // Beim Veröffentlichen alle Mitglieder benachrichtigen - Vorgabe an.
  const [benachrichtigen, setBenachrichtigen] = useState(true);
  const [laeuft, starte] = useTransition();

  const setze = <K extends keyof EventFormular>(k: K, v: EventFormular[K]) => setF((alt) => ({ ...alt, [k]: v }));

  function absenden(veroeffentlichen: boolean) {
    const r = eventFormularPruefen(f, { id, veroeffentlichen, bisher });
    if (!r.ok) {
      setFehler(r.fehler);
      return;
    }
    setFehler(null);
    starte(async () => {
      const e = await veranstaltungSpeichern(r.daten, benachrichtigen);
      if (!e.ok) {
        setFehler(e.meldung);
        return;
      }
      router.push(detail ?? `/admin/veranstaltungen/${e.id ?? id}`);
      router.refresh();
    });
  }

  return (
    <form
      className="veranstaltungs-formular kasten-felder"
      onSubmit={(e) => {
        e.preventDefault();
        absenden(entwurf);
      }}
    >
      <section className="karte gross abschnitt" aria-labelledby="h-was">
        <h2 id="h-was" className="dpl">Was und wann</h2>
        <fieldset className="art-wahl-veranstaltung">
          <legend>Art</legend>
          <div>
            {EVENT_KINDS.map((k) => (
              <button
                key={k}
                type="button"
                aria-pressed={f.kind === k}
                onClick={() => setF((alt) => ({
                  ...alt, kind: k,
                  // Ein Arbeitseinsatz hat weder Gebühr noch Begleitpersonen.
                  gebuehr: k === "arbeitseinsatz" ? false : alt.gebuehr,
                  begleitung: k === "arbeitseinsatz" ? false : alt.begleitung,
                }))}
              >
                {EVENT_KIND_LABEL[k]}
              </button>
            ))}
          </div>
        </fieldset>
        <div className="formraster">
          <label>
            <span>Titel</span>
            <input placeholder=" " value={f.title} onChange={(e) => setze("title", e.target.value)} required maxLength={120} />
          </label>
          <label>
            <span>Beschreibung</span>
            <textarea placeholder=" " rows={3} value={f.description} onChange={(e) => setze("description", e.target.value)} />
          </label>
          <label className="halb">
            <span>Beginn</span>
            <KapselFeld type="datetime-local" value={f.start} onChange={(e) => setze("start", e.target.value)} zeitLabel="Uhrzeit Beginn" required />
          </label>
          <label className="halb">
            <span>Ende</span>
            <KapselFeld type="datetime-local" value={f.ende} onChange={(e) => setze("ende", e.target.value)} zeitLabel="Uhrzeit Ende" />
          </label>
          <label>
            <span>Ort</span>
            <input placeholder=" " value={f.location} onChange={(e) => setze("location", e.target.value)} />
          </label>
        </div>
      </section>

      <section className="karte gross abschnitt" aria-labelledby="h-anm">
        <h2 id="h-anm" className="dpl">Anmeldung</h2>
        <label className="schalter">
          <input type="checkbox" role="switch" className="schalter-feld" checked={f.anmeldung} onChange={(e) => setze("anmeldung", e.target.checked)} />
          <span>Mitglieder melden sich an</span>
        </label>
        {f.anmeldung && (
          <>
            <div className="formraster">
              <label className="halb">
                <span id="anmeldeschluss">Anmeldeschluss</span>
                <KapselFeld
                  type="datetime-local" value={f.schluss} onChange={(e) => setze("schluss", e.target.value)} zeitLabel="Uhrzeit Schluss"
                  aria-labelledby="anmeldeschluss" aria-describedby="anmeldeschluss-hinweis"
                />
                <small id="anmeldeschluss-hinweis">Leer: bis zum Beginn.</small>
              </label>
              <HinweisFeld
                className="halb" name="Plätze höchstens"
                hinweis={`Personen, Begleitpersonen eingerechnet. Leer: unbegrenzt.${angemeldet > 0 ? ` Schon angemeldet: ${angemeldet}.` : ""}`}
              >
                {(angaben) => <input {...angaben} inputMode="numeric" value={f.plaetze} onChange={(e) => setze("plaetze", e.target.value)} />}
              </HinweisFeld>
            </div>
            <label className="schalter">
              <input type="checkbox" role="switch" className="schalter-feld" checked={f.begleitung} onChange={(e) => setze("begleitung", e.target.checked)} />
              <span>Begleitpersonen erlaubt</span>
            </label>
            <p className="hinweis">
              Ist die Veranstaltung voll, kommen weitere auf die Warteliste und rücken bei einer Absage bis zum
              Anmeldeschluss automatisch nach.
            </p>
          </>
        )}
      </section>

      {f.kind === "arbeitseinsatz" && (
        <section className="karte gross abschnitt" aria-labelledby="h-std">
          <h2 id="h-std" className="dpl">Arbeitsdienst</h2>
          <div className="formraster">
            <label>
              <span>Stunden je Teilnahme</span>
              <input placeholder=" " type="number" min={1} max={24} step={1} inputMode="numeric" value={f.stunden} onChange={(e) => setze("stunden", e.target.value)} />
            </label>
          </div>
          <p className="hinweis">
            Nach dem Einsatz bestätigst du bei jedem Teilnehmer die Teilnahme; damit stehen die Stunden im
            Arbeitsdienst.
          </p>
        </section>
      )}

      <section className="karte gross abschnitt" aria-labelledby="h-geb">
        <h2 id="h-geb" className="dpl">Teilnahmegebühr</h2>
        {f.anmeldung ? (
          <>
            <label className="schalter">
              <input type="checkbox" role="switch" className="schalter-feld" checked={f.gebuehr} onChange={(e) => setze("gebuehr", e.target.checked)} />
              <span>Es wird eine Gebühr fällig</span>
            </label>
            {f.gebuehr && (
              <>
                <div className="formraster">
                  <label>
                    <span>Preis pro Person (€)</span>
                    <input inputMode="decimal" value={f.preis} onChange={(e) => setze("preis", e.target.value)} placeholder=" " />
                  </label>
                </div>
                <p className="hinweis">
                  Gilt auch für Begleitpersonen. Nach dem Anmeldeschluss legt der Verein für jede Anmeldung von selbst
                  eine Forderung an, sie geht mit dem nächsten Einzug. Bis dahin ist Abmelden kostenlos – wer sich
                  danach abmeldet, zahlt trotzdem.
                </p>
              </>
            )}
          </>
        ) : (
          <p className="unterzeile">Eine Gebühr gibt es nur mit Anmeldung.</p>
        )}
      </section>

      {entwurf ? (
        <label className="schalter">
          <input type="checkbox" role="switch" className="schalter-feld" checked={benachrichtigen} onChange={(e) => setBenachrichtigen(e.target.checked)} />
          <span>Mitglieder beim Veröffentlichen benachrichtigen</span>
        </label>
      ) : (
        <p className="unterzeile">
          Ändern sich Tag, Uhrzeit oder Ort, bekommen Angemeldete und Wartende eine Nachricht.
        </p>
      )}

      {fehler && <div className="hinweis fehler" role="alert">{fehler}</div>}

      <div className="formular-fuss">
        {entwurf ? (
          <>
            <button data-laden type="button" className="knopf leise" disabled={laeuft} onClick={() => absenden(false)}>
              Als Entwurf speichern
            </button>
            <button data-laden type="submit" className="knopf haupt" disabled={laeuft}>Veröffentlichen</button>
          </>
        ) : (
          <button data-laden type="submit" className="knopf haupt" disabled={laeuft}>Speichern</button>
        )}
      </div>
    </form>
  );
}
