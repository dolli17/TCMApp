"use client";

import { useRouter } from "next/navigation";
import { useEffect, useMemo, useState } from "react";
import { CHARGE_KIND_LABEL, chargeKindsText, formatCents, isoDateLabel, type Forderungsart } from "@tcm/core";
import {
  einzugVorbereiten, einzugVorschau,
} from "@/app/admin/finanzen/einzuege/aktionen";
import { HinweisFeld } from "@/components/HinweisFeld";
import { Listenzeile } from "@/components/Listenzeile";
import { SperrGrund } from "@/components/SperrGrund";
import { KapselFeld } from "./KapselFeld";
import { Rueckfrage } from "./Rueckfrage";
import { KnopfInhalt } from "@/components/KnopfInhalt";
import { LeisteUnten, Rueckmeldung, type Meldung } from "@/components/Rueckmeldung";
import { gesperrt, undToast, useAbschluss, useGehalten } from "@/lib/abschluss";
import { mitNeuemStand } from "@/lib/finanzen";
import { weitergegangen } from "@/instrumentation-client";

/** Was je Art gerade einziehbar ist (offen oder Rückläufer), zur Orientierung. */
export interface ArtZeile {
  art: Forderungsart;
  anzahl: number;
  personen: number;
  summe_cent: number;
}

/** Für useGehalten: festhalten, auch wenn der Haken schon weg ist. */
const BLEIBT: Meldung = { ok: true, text: "", danach: () => {} };

/**
 * Das Formular zu „Einzug vorbereiten“ (Entwurf Kasse neu, Ansicht 2).
 *
 * Drei Fragen untereinander: was, wann, wer. Ein Einzug zieht alles
 * Einziehbare ein oder nur bestimmte Arten. Die Vorschau kommt aus derselben
 * Prüfung, die der Einzug nimmt (einzug_vorschau): wer hier mit Grund steht,
 * bekommt keine Lastschrift und keine Ankündigung.
 *
 * Ankündigen schickt jeder Person eine Nachricht, mit E-Mail-Adresse auch per E-Mail. Deshalb
 * erst nach einer Rückfrage mit Anzahl, Summe und Abbuchungstag (U10). Hinaus geht nur, was darin stand; ändert sich
 * daneben etwas, lehnt die Aktion ab, und mit der neuen Vorschau fragt es noch einmal.
 */
export function EinzugVorbereiten({
  fehlt, vorgewaehlt, vorschlag, ...geladen
}: {
  /** Die Seite ließ sich nicht laden. Was vorher dastand, bleibt: Ohne Arten hieße es „nichts einzuziehen“. */
  fehlt: boolean;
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
  const { meldung, laeuft, abschicken } = useAbschluss("Einzug vorbereiten");
  /** Der neue Einzug. Angekündigt fallen seine Forderungen aus dem Formular: Bis zu seiner Seite bleibt es, wie es war. */
  const [angelegt, setAngelegt] = useState<{ id: string; bei: number } | null>(null);
  const ruht = laeuft || !!angelegt;
  const { arten, frueheste, vorlaufTage } = useGehalten(geladen, angelegt || fehlt ? BLEIBT : null);
  /** null heißt alle Arten, die dastehen. Kommt eine dazu, ist sie angehakt; hinaus geht sie erst, wenn die Seite sie zeigt (`auswahl`). */
  const [gewaehlt, setGewaehlt] = useState(vorgewaehlt.length > 0 ? vorgewaehlt : null);
  const [abbuchung, setAbbuchung] = useState(vorschlag < frueheste ? frueheste : vorschlag);
  const [bezeichnung, setBezeichnung] = useState("");
  const [antwort, setAntwort] = useState<{
    schluessel: string;
    ergebnis: Awaited<ReturnType<typeof einzugVorschau>>;
  } | null>(null);
  const [versuch, setVersuch] = useState(0);
  /** Was in der offenen Rückfrage steht, geht auch hinaus: Eine Vorschau, die erst danach ankommt, ändert daran nichts mehr. */
  const [frage, setFrage] = useState<Omit<Parameters<typeof einzugVorbereiten>[0], "bezeichnung"> | null>(null);

  const auswahl = useMemo(() => arten.filter((a) => gewaehlt?.includes(a.art) ?? true).map((a) => a.art), [arten, gewaehlt]);
  const datumOk = abbuchung !== "" && abbuchung >= frueheste;

  // Im ersten Render nach jeder Änderung müssen auch die alten Beträge verschwinden.
  const schluessel = datumOk && auswahl.length ? JSON.stringify([abbuchung, auswahl, versuch]) : null;
  const aktuell = antwort?.schluessel === schluessel ? antwort.ergebnis : null;
  const laedt = schluessel !== null && !aktuell;
  const vorschau = aktuell?.ok ? aktuell.zeilen : null;
  const vorschauFehler = aktuell && !aktuell.ok ? aktuell.meldung : null;
  useEffect(() => {
    if (!schluessel) return;
    let aktiv = true;
    // Aus dem Schlüssel: Lädt die Seite dieselben Arten neu, bleibt die Vorschau stehen.
    const [tag, was] = JSON.parse(schluessel) as [string, Forderungsart[]];
    void einzugVorschau(tag, was).then(
      (ergebnis) => {
        if (aktiv) setAntwort({ schluessel, ergebnis });
      },
      () => {
        if (aktiv) setAntwort({ schluessel, ergebnis: { ok: false, meldung: "Die Vorschau konnte nicht geladen werden." } });
      },
    );
    return () => { aktiv = false; };
  }, [schluessel]);

  function zuruecksetzen() {
    setAntwort(null);
    setFrage(null);
  }

  function umschalten(k: Forderungsart) {
    zuruecksetzen();
    const neu = auswahl.includes(k) ? auswahl.filter((a) => a !== k) : [...auswahl, k];
    setGewaehlt(neu.length === arten.length ? null : neu);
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

  const zu = () => setFrage(null);
  function ankuendigen(was: NonNullable<typeof frage>) {
    let id: string | undefined;
    const vorher = weitergegangen;
    abschicken(async () => {
      const e = await mitNeuemStand(
        einzugVorbereiten({ ...was, bezeichnung })
          .then((antwort) => { id = antwort.id; return antwort; }),
        "Sieh unter „Einzüge“ nach, ob der Einzug schon da ist, bevor du es noch einmal versuchst.",
      );
      if (id) setAngelegt({ id, bei: vorher });
      else setVersuch((alt) => alt + 1); // die Vorschau ist womöglich von vorher
      return e.ok ? e : { ...e, meldung: `Einzug am ${isoDateLabel(was.einzugstag)}: ${e.meldung}` };
    }, zu, undToast(zu));
  }
  // Zum neuen Einzug, sobald die Rückfrage zu ist: nach dem Haken, oder weil sie jemand vorher schloss. Wer weiterging, bleibt dort.
  useEffect(() => {
    if (angelegt && !frage && weitergegangen === angelegt.bei) router.push(`/admin/finanzen/einzuege/${angelegt.id}`);
  }, [angelegt, frage, router]);

  return (
    <>
      <Rueckmeldung meldung={meldung} />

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
          <fieldset className="einzug-gruppen" disabled={ruht}>
            <legend className="sr-only">Arten</legend>
            {arten.map((a) => {
              const an = auswahl.includes(a.art);
              return (
                <label key={a.art} className={`einzug-gruppe${an ? " an" : ""}`}>
                  <input type="checkbox" checked={an} onChange={() => umschalten(a.art)} />
                  <span className="text">
                    <b>{CHARGE_KIND_LABEL[a.art]}</b>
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
              disabled={ruht}
              onChange={(e) => { zuruecksetzen(); setAbbuchung(e.target.value); }}
            />
          </label>
          <HinweisFeld className="halb" name="Bezeichnung" hinweis="Leer: Die App benennt den Einzug selbst.">
            {(angaben) => (
              <input
                {...angaben}
                type="text"
                disabled={ruht}
                value={bezeichnung}
                onChange={(e) => setBezeichnung(e.target.value)}
              />
            )}
          </HinweisFeld>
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
            <div>
              {vorschauFehler}{" "}
              <button type="button" className="textknopf blau" onClick={() => setVersuch((alt) => alt + 1)}>Erneut versuchen</button>
            </div>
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
                    ein: <i>die Forderungen ({chargeKindsText(auswahl)})</i>, dazu Mandat und
                    Gläubiger-ID. Bitte sorge für Deckung.
                  </p>
                </div>
              </details>
            )}
          </>
        )}
      </section>

      <section className="naechster-schritt quer einzug-fuss" aria-label="Ankündigen">
        <LeisteUnten art="einzug" />
        <div>
          <b className="titel" role="status" aria-atomic="true">{zusammenfassung()}</b>
          {bereit && <p>Danach kannst du die Bankdatei sofort erzeugen.</p>}
        </div>
        {!frage && (
          <button
            data-laden type="button" className="knopf haupt" disabled={!bereit || ruht}
            onClick={() => setFrage({ einzugstag: abbuchung, arten: auswahl, gezeigt: { anzahl: dabei.length, summe_cent: summe } })}
          >
            Ankündigen und Einzug anlegen
          </button>
        )}
        {!frage && !ruht && (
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
          <Rueckfrage name="Rückfrage" onAbbrechen={zu}>
            <span>
              {frage.gezeigt.anzahl} {frage.gezeigt.anzahl === 1 ? "Lastschrift" : "Lastschriften"}, {formatCents(frage.gezeigt.summe_cent)}, Abbuchung
              am {isoDateLabel(frage.einzugstag)} – wirklich ankündigen? Jede Person bekommt eine Nachricht, mit E-Mail-Adresse
              auch per E-Mail.
            </span>
            <span className="knopfreihe">
              <button type="button" className="knopf haupt klein" disabled={laeuft} onClick={() => ankuendigen(frage)}>
                <KnopfInhalt laedt={laeuft} erfolg={meldung} ladetext="Wird angekündigt…">Ja, ankündigen</KnopfInhalt>
              </button>
              <button type="button" className="knopf leise klein" onClick={zu} {...gesperrt(laeuft, meldung)}>Abbrechen</button>
            </span>
          </Rueckfrage>
        )}
      </section>
    </>
  );
}
