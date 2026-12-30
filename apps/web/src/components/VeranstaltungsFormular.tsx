"use client";

import { useRouter } from "next/navigation";
import { useEffect, useLayoutEffect, useRef, useState, useTransition } from "react";
import {
  EVENT_KINDS, EVENT_KIND_LABEL, eventFormularPruefen, eventVorbei, type EventFormular, type EventKind,
} from "@tcm/core";
import { veranstaltungSpeichern } from "@/app/admin/veranstaltungen/aktionen";
import { HinweisFeld } from "@/components/HinweisFeld";
import { KnopfInhalt } from "@/components/KnopfInhalt";
import { mitAntwort, Rueckmeldung, toast } from "@/components/Rueckmeldung";
import { weitergegangen } from "@/instrumentation-client";
import { useAbschluss } from "@/lib/abschluss";
import { neuLaden, useNachladen } from "@/lib/finanzen";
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
  // Beim Veröffentlichen alle Mitglieder benachrichtigen - Vorgabe an.
  const [benachrichtigen, setBenachrichtigen] = useState(true);
  const { meldung, setMeldung, laeuft, abschicken } = useAbschluss("Veranstaltungen");
  /** Nach dem Haken lädt die Veranstaltung. Bis sie da ist, legte ein zweiter Klick sie noch einmal an. */
  const [geht, gehe] = useTransition();
  /** Dasselbe, wenn jemand während des Hakens selbst weitergeht: Das Formular steht noch da, bis die andere Seite kommt. */
  const [angelegt, setAngelegt] = useState(false);
  const ruht = laeuft || geht || angelegt;
  const nachladen = useNachladen(); // geht jemand selbst: In der Liste fehlte sie sonst, und man legte sie noch einmal an
  /** Wie viele benachrichtigt sind, sagt der Toast. Lud die nächste Seite so lange, dass ihn dort niemand mehr liest, kommt er noch einmal. */
  const gesagt = useRef({ text: "", um: 0 });
  useEffect(() => () => { const { text, um } = gesagt.current; if (text && Date.now() - um > 2000) toast({ ok: true, text }); }, []);

  const formular = useRef<HTMLFormElement>(null);
  /** Ein Fehler kommt ins Bild und nimmt den Fokus: Enter im Titelfeld schickte sonst noch einmal ab, was niemand gelesen hat. */
  useLayoutEffect(() => {
    const grund = meldung?.ok === false && formular.current?.querySelector<HTMLElement>(":scope > .hinweis.fehler");
    if (!grund) return;
    grund.tabIndex = -1;
    grund.scrollIntoView({ block: "center" });
    grund.focus({ preventScroll: true });
  }, [meldung]);

  const setze = <K extends keyof EventFormular>(k: K, v: EventFormular[K]) => setF((alt) => ({ ...alt, [k]: v }));

  function absenden(veroeffentlichen: boolean) {
    const r = eventFormularPruefen(f, { id, veroeffentlichen, bisher });
    if (!r.ok) return setMeldung({ ok: false, text: r.fehler });
    const vorher = weitergegangen, nachricht = veroeffentlichen && benachrichtigen;
    // Neu gibt es keinen Schutz vor einer zweiten: Die Datenbank kennt nur, was schon eine Kennung hat.
    const reiter = !veroeffentlichen ? "Entwürfe" : eventVorbei({ beginn: r.daten.p_beginn, ende: r.daten.p_ende }, new Date()) ? "Vergangen" : "Kommend";
    const pruefen = id
      ? `Deine Eingaben sind vielleicht schon gespeichert. Ein zweiter Versuch schadet nicht${nachricht ? ", die Nachricht geht nur einmal hinaus" : ""}.`
      : `Sieh zuerst in einem neuen Tab in der Liste der Veranstaltungen unter „${reiter}“ nach: Steht sie dort schon, legt ein zweiter Versuch sie doppelt an${nachricht ? ", und alle bekommen eine zweite Nachricht" : ""}.`;
    let ziel = "";
    nachladen.current = true;
    const weiter = () => {
      if (weitergegangen > vorher) return setAngelegt(!id);
      nachladen.current = false;
      gehe(() => { router.push(ziel); router.refresh(); });
    };
    abschicken(async () => {
      const e = await mitAntwort(veranstaltungSpeichern(r.daten, nachricht), pruefen);
      const text = `${r.daten.p_titel}: ${e.meldung}`;
      if ("id" in e && e.id) ziel = detail ?? `/admin/veranstaltungen/${e.id}`;
      if (weitergegangen > vorher) void neuLaden(); // sonst lädt es mit der nächsten Seite
      if (e.mehr) gesagt.current = { text, um: Date.now() };
      return { ...e, meldung: text };
      // Gespeichert, aber die Nachricht ging nicht hinaus: Es geht trotzdem weiter, und der Grund bleibt dort stehen.
    }, weiter, (fehler) => { setMeldung(ziel ? null : fehler); if (ziel) { weiter(); return toast(fehler); } });
  }

  return (
    <form
      ref={formular}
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

      {meldung && <Rueckmeldung meldung={meldung} rolle="alert" />}

      <div className="formular-fuss">
        {entwurf ? (
          <>
            <button type="button" className="knopf leise" disabled={ruht} onClick={() => absenden(false)}>
              <KnopfInhalt laedt={laeuft} erfolg={meldung} ladetext="Wird gespeichert…">Als Entwurf speichern</KnopfInhalt>
            </button>
            <button type="submit" className="knopf haupt" disabled={ruht}>
              <KnopfInhalt laedt={laeuft} erfolg={meldung} ladetext="Wird veröffentlicht…">Veröffentlichen</KnopfInhalt>
            </button>
          </>
        ) : (
          <button type="submit" className="knopf haupt" disabled={ruht}>
            <KnopfInhalt laedt={laeuft} erfolg={meldung} ladetext="Wird gespeichert…">Speichern</KnopfInhalt>
          </button>
        )}
      </div>
    </form>
  );
}
