"use client";

import { useRouter } from "next/navigation";
import { useEffect, useMemo, useState, useTransition } from "react";
import { CHARGE_KIND_LABEL, chargeKindsText, formatCents, isoDateLabel, type Forderungsart } from "@tcm/core";
import {
  einzugVorbereiten, einzugVorschau,
} from "@/app/admin/finanzen/einzuege/aktionen";
import { ArtMarke } from "@/components/ArtMarke";
import { Listenzeile } from "@/components/Listenzeile";
import { SperrGrund } from "@/components/SperrGrund";
import { KapselFeld } from "./KapselFeld";
import { Rueckfrage } from "./Rueckfrage";
import { KnopfInhalt } from "@/components/KnopfInhalt";
import { Rueckmeldung } from "@/components/Rueckmeldung";

/** Was je Art gerade einziehbar ist (offen oder Rückläufer), zur Orientierung. */
export interface ArtZeile {
  art: Forderungsart;
  anzahl: number;
  personen: number;
  summe_cent: number;
}

/**
 * Das Formular zu „Einzug vorbereiten“ (Entwurf Kasse neu, Ansicht 2).
 *
 * Drei Fragen untereinander: was, wann, wer. Ein Einzug zieht alles
 * Einziehbare ein oder nur bestimmte Arten. Die Vorschau kommt aus derselben
 * Prüfung, die der Einzug nimmt (einzug_vorschau): wer hier mit Grund steht,
 * bekommt keine Lastschrift und keine Ankündigung.
 *
 * Ankündigen schickt jeder Person eine Nachricht, mit E-Mail-Adresse auch per E-Mail. Deshalb
 * erst nach einer Rückfrage mit Anzahl, Summe und Abbuchungstag (U10).
 */
export function EinzugVorbereiten({
  arten, vorgewaehlt, vorschlag, frueheste, vorlaufTage,
}: {
  arten: ArtZeile[];
  /** Vorgewählte Arten (?art=…); leer heißt alle */
  vorgewaehlt: Forderungsart[];
  /** Vorschlag für den Abbuchungstag (naechster_einzugstag), ISO */
  vorschlag: string;
  /** Frühester Abbuchungstag nach dem Vorlauf, ISO */
  frueheste: string;
  vorlaufTage: number;
}) {
  const router = useRouter();
  const [gewaehlt, setGewaehlt] = useState<Set<Forderungsart>>(
    () => new Set(vorgewaehlt.length > 0 ? vorgewaehlt : arten.map((a) => a.art)),
  );
  const [abbuchung, setAbbuchung] = useState(vorschlag < frueheste ? frueheste : vorschlag);
  const [bezeichnung, setBezeichnung] = useState("");
  const [antwort, setAntwort] = useState<{
    schluessel: string;
    ergebnis: Awaited<ReturnType<typeof einzugVorschau>>;
  } | null>(null);
  const [versuch, setVersuch] = useState(0);
  const [meldung, setMeldung] = useState<{ ok: boolean; text: string } | null>(null);
  const [frage, setFrage] = useState(false);
  const [sendet, starteSenden] = useTransition();


  const auswahl = useMemo(() => arten.filter((a) => gewaehlt.has(a.art)).map((a) => a.art), [arten, gewaehlt]);
  // Alle Arten gewählt: ohne Einschränkung, dann zieht der Einzug auch eine
  // Art ein, die zwischen Laden und Ankündigen neu dazukam.
  const artenFuerRpc = auswahl.length === arten.length ? null : auswahl;
  const datumOk = abbuchung !== "" && abbuchung >= frueheste;

  // Im ersten Render nach jeder Änderung müssen auch die alten Beträge verschwinden.
  const schluessel = datumOk && auswahl.length ? JSON.stringify([abbuchung, artenFuerRpc, versuch]) : null;
  const aktuell = antwort?.schluessel === schluessel ? antwort.ergebnis : null;
  const laedt = schluessel !== null && !aktuell;
  const vorschau = aktuell?.ok ? aktuell.zeilen : null;
  const vorschauFehler = aktuell && !aktuell.ok ? aktuell.meldung : null;
  useEffect(() => {
    if (!schluessel) return;
    let aktiv = true;
    void einzugVorschau(abbuchung, artenFuerRpc).then(
      (ergebnis) => {
        if (aktiv) setAntwort({ schluessel, ergebnis });
      },
      () => {
        if (aktiv) setAntwort({ schluessel, ergebnis: { ok: false, meldung: "Die Vorschau konnte nicht geladen werden." } });
      },
    );
    return () => { aktiv = false; };
  }, [schluessel, abbuchung, artenFuerRpc]);

  function zuruecksetzen() {
    setAntwort(null);
    setFrage(false);
  }

  function umschalten(k: Forderungsart) {
    zuruecksetzen();
    setGewaehlt((alt) => {
      const neu = new Set(alt);
      if (neu.has(k)) neu.delete(k);
      else neu.add(k);
      return neu;
    });
  }

  const dabei = (vorschau ?? []).filter((z) => !z.grund);
  const ausnahmen = (vorschau ?? []).filter((z) => z.grund);
  const summe = dabei.reduce((s, z) => s + z.summe_cent, 0);
  const ausgeschlossen = ausnahmen.reduce((s, z) => s + z.summe_cent, 0);
  const beispiel = dabei[0];
  const bereit = vorschau !== null && dabei.length > 0;
  function zusammenfassung() {
    if (!arten.length) return "Keine offenen Forderungen";
    if (!auswahl.length) return "Noch nichts ausgewählt";
    if (!datumOk) return "Gültigen Abbuchungstag wählen";
    if (laedt) return "Vorschau wird aktualisiert …";
    if (vorschauFehler) return "Vorschau nicht verfügbar";
    if (!dabei.length) {
      return ausnahmen.length
        ? `Keine einziehbaren Posten · ${ausnahmen.length} ${ausnahmen.length === 1 ? "Ausnahme" : "Ausnahmen"}`
        : "Keine einziehbaren Posten";
    }
    return `${dabei.length} ${dabei.length === 1 ? "Ankündigung" : "Ankündigungen"} · ${formatCents(summe)} · Abbuchung ${isoDateLabel(abbuchung)}`;
  }

  return (
    <>
      {meldung && <Rueckmeldung meldung={meldung} />}

      <section className="karte gross einzug-schritt" aria-labelledby="h-was">
        <div className="einzug-kopf">
          <span className="nr" aria-hidden="true">1</span>
          <h2 className="dpl" id="h-was">Was wird eingezogen?</h2>
        </div>
        {arten.length === 0 ? (
          <p className="leer-klein">
            Gerade ist nichts einzuziehen. Neue Forderungen entstehen unter Finanzen → Forderungen.
          </p>
        ) : (
          <fieldset className="einzug-gruppen" disabled={sendet}>
            <legend className="sr-only">Arten</legend>
            {arten.map((a) => {
              const an = gewaehlt.has(a.art);
              return (
                <label key={a.art} className={`einzug-gruppe${an ? " an" : ""}`}>
                  <input type="checkbox" checked={an} onChange={() => umschalten(a.art)} />
                  <span className="text">
                    <span className="zeile">
                      <ArtMarke art={a.art} />
                      <b>{CHARGE_KIND_LABEL[a.art]}</b>
                    </span>
                    <small>
                      {a.anzahl} {a.anzahl === 1 ? "Forderung" : "Forderungen"} · {a.personen}{" "}
                      {a.personen === 1 ? "Person" : "Personen"}
                    </small>
                  </span>
                  <b className="betrag dpl tnum">{formatCents(a.summe_cent)}</b>
                </label>
              );
            })}
          </fieldset>
        )}
      </section>

      <section className="karte gross einzug-schritt kasten-felder" aria-labelledby="h-wann">
        <div className="einzug-kopf">
          <span className="nr" aria-hidden="true">2</span>
          <h2 className="dpl" id="h-wann">Wann wird abgebucht?</h2>
        </div>
        <div className="formraster einzug-wann">
          <label className="halb">
            <span>Abbuchungstag</span>
            <KapselFeld
              type="date"
              min={frueheste}
              value={abbuchung}
              disabled={sendet}
              onChange={(e) => { zuruecksetzen(); setAbbuchung(e.target.value); }}
            />
          </label>
          <label className="halb">
            <span>Bezeichnung</span>
            <input
              type="text"
              disabled={sendet}
              value={bezeichnung}
              placeholder="leer: die App benennt den Einzug selbst"
              onChange={(e) => setBezeichnung(e.target.value)}
            />
          </label>
        </div>
        <p className="unterzeile">
          Frühestens am <b>{isoDateLabel(frueheste)}</b>: Zwischen Ankündigung und Abbuchung müssen{" "}
          {vorlaufTage} Tage liegen, und abgebucht wird nur an Bankarbeitstagen. Diesen Tag legst du nur
          hier fest – er gilt für Ankündigung und Datei.
        </p>
        {!datumOk && abbuchung !== "" && (
          <div className="hinweis fehler" role="status">
            Der Abbuchungstag liegt zu früh. Frühestens am {isoDateLabel(frueheste)}.
          </div>
        )}
      </section>

      <section className="karte gross einzug-schritt" aria-labelledby="h-wer" aria-busy={laedt}>
        <div className="einzug-kopf">
          <span className="nr" aria-hidden="true">3</span>
          <h2 className="dpl" id="h-wer">Wer ist dabei?</h2>
        </div>
        {vorschauFehler ? (
          <div className="hinweis fehler" role="alert">
            {vorschauFehler}{" "}
            <button type="button" className="textknopf" onClick={() => setVersuch((alt) => alt + 1)}>Erneut versuchen</button>
          </div>
        ) : auswahl.length === 0 ? (
          <p className="leer-klein">Wähle oben aus, was eingezogen wird.</p>
        ) : vorschau === null ? (
          <p className="leer-klein">{laedt ? "Vorschau wird aktualisiert …" : "Bitte einen gültigen Abbuchungstag wählen."}</p>
        ) : (
          <>
            <div className="einzug-wer">
              <div className="kachel gruen">
                <b className="dpl tnum">{dabei.length}</b>
                <span>{dabei.length === 1 ? "Lastschrift" : "Lastschriften"}</span>
                <small className="tnum">{formatCents(summe)}</small>
              </div>
              <div className={`kachel ${ausnahmen.length > 0 ? "gelb" : "grau"}`}>
                <b className="dpl tnum">{ausnahmen.length}</b>
                <span>{ausnahmen.length === 1 ? "Ausnahme" : "Ausnahmen"}</span>
                {ausnahmen.length > 0 && (
                  <small className="tnum">{formatCents(ausgeschlossen)} ohne Einzug und Ankündigung</small>
                )}
              </div>
            </div>
            {ausnahmen.length > 0 && (
              <ul className="liste-gruppe" aria-label="Ausnahmen">
                {ausnahmen.map((z) => (
                  <li key={z.person_id}>
                    {/* Zum Mandat der Person: dort wird die Ausnahme behoben. */}
                    <Listenzeile
                      href={`/admin/mitglieder/${z.person_id}?teil=bank`}
                      titel={z.name}
                      kontext={z.grund}
                      neben={<span className="neben"><span className="betrag tnum">{formatCents(z.summe_cent)}</span></span>}
                    />
                  </li>
                ))}
              </ul>
            )}
            {beispiel && (
              <details className="einzug-beispiel">
                <summary>So sieht die Ankündigung aus</summary>
                <div className="nachricht">
                  <b>Lastschrift am {isoDateLabel(abbuchung)}</b>
                  <p>
                    Am {isoDateLabel(abbuchung)} ziehen wir {formatCents(beispiel.summe_cent)} von deinem Konto
                    ein: <i>die Forderungen ({chargeKindsText(artenFuerRpc)})</i>, dazu Mandat und
                    Gläubiger-ID. Bitte sorge für Deckung.
                  </p>
                </div>
              </details>
            )}
          </>
        )}
      </section>

      <section className="naechster-schritt quer einzug-fuss" aria-label="Ankündigen">
        <div>
          <b className="titel" role="status" aria-atomic="true">{zusammenfassung()}</b>
          {bereit && <p>Danach kannst du die Bankdatei sofort erzeugen.</p>}
        </div>
        {!frage && (
          <button data-laden type="button" className="knopf haupt" disabled={!bereit || sendet} onClick={() => setFrage(true)}>
            Ankündigen und Einzug anlegen
          </button>
        )}
        {!frage && !sendet && (
          <SperrGrund
            grund={
              auswahl.length === 0
                ? "Erst eine Art auswählen."
                : !datumOk
                  ? "Erst einen gültigen Abbuchungstag wählen."
                  : vorschau !== null && dabei.length === 0
                    ? "Niemand in der Auswahl kann eingezogen werden."
                    : null
            }
          />
        )}
        {frage && (
          <Rueckfrage name="Rückfrage" onAbbrechen={() => setFrage(false)}>
            <span>
              {dabei.length} {dabei.length === 1 ? "Lastschrift" : "Lastschriften"}, {formatCents(summe)}, Abbuchung
              am {isoDateLabel(abbuchung)} – wirklich ankündigen? Jede Person bekommt eine Nachricht, mit E-Mail-Adresse
              auch per E-Mail.
            </span>
            <span className="knopfreihe">
              <button
                type="button"
                className="knopf haupt klein"
                disabled={!bereit || sendet}
                onClick={() =>
                  starteSenden(async () => {
                    const e = await einzugVorbereiten({ einzugstag: abbuchung, arten: artenFuerRpc, bezeichnung });
                    setMeldung({ ok: e.ok, text: e.meldung });
                    setFrage(false);
                    if (e.ok && e.id) router.push(`/admin/finanzen/einzuege/${e.id}`);
                  })
                }
              >
                <KnopfInhalt laedt={sendet} ladetext="Wird angekündigt…">Ja, ankündigen</KnopfInhalt>
              </button>
              <button type="button" className="knopf leise klein" disabled={sendet} onClick={() => setFrage(false)}>
                Abbrechen
              </button>
            </span>
          </Rueckfrage>
        )}
      </section>
    </>
  );
}
