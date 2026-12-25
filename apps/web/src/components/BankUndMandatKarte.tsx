"use client";

import { useState, useTransition } from "react";
import {
  beschriftung, berlinDay, formatCents, formatIban, isValidIban, isoDateLabel, LASTSCHRIFTSTAND, MANDAT_INHABER_HINWEIS, MANDATSSTAND,
  normalizeIban, type GeldTon, type PersonFinanzen,
} from "@tcm/core";
import { mandatEntsperren, mandatErfassen, mandatWiderrufen } from "@/app/admin/mitglieder/[id]/finanz-aktionen";
import { HinweisFeld } from "@/components/HinweisFeld";
import { Listenzeile, type HinweisTon } from "@/components/Listenzeile";
import { KapselFeld } from "./KapselFeld";
import { KnopfInhalt } from "@/components/KnopfInhalt";
import { Rueckfrage } from "@/components/Rueckfrage";
import { meldungZeigen, Rueckmeldung } from "@/components/Rueckmeldung";

/** Ton einer Beschriftung des Kerns für Listenzeile: gelb wird gold, grau wird leise. */
function ton(t: GeldTon): HinweisTon {
  return t === "gelb" ? "gold" : t === "grau" ? "leise" : t;
}

/**
 * Bankverbindungen und SEPA-Mandate einer Person (person_finanzen).
 *
 * Eine Bankverbindung entsteht nur mit einem Mandat: Wer ein Papiermandat
 * erfasst, gibt IBAN, Kontoinhaber und den Tag der Unterschrift ein
 * (mandat_erfassen). Ein neues Mandat legt die bisherige Bankverbindung
 * still.
 *
 * Die IBAN wird beim Tippen geprüft und formatiert – dieselbe Prüfziffer-
 * rechnung wie in der Datenbank, damit der Fehler gleich im Feld steht.
 * Gespeicherte IBANs kommen nie wieder heraus: angezeigt werden die letzten
 * vier Stellen, auch für den Vorstand.
 */
export function BankUndMandatKarte({
  personId,
  finanzen,
}: {
  personId: string;
  finanzen: PersonFinanzen;
}) {
  const [meldung, setMeldung] = useState<{ ok: boolean; text: string } | null>(null);
  const [laeuft, starte] = useTransition();
  const [iban, setIban] = useState("");
  /** Den Fehler erst nach dem ersten Verlassen zeigen, sonst meldet er sich beim ersten Zeichen. */
  const [ibanVerlassen, setIbanVerlassen] = useState(false);
  const [offen, setOffen] = useState(false);
  const [widerrufOffen, setWiderrufOffen] = useState<string | null>(null);
  const [entsperren, setEntsperren] = useState<string | null>(null);

  const ibanRoh = normalizeIban(iban);
  const ibanGeprueft = ibanRoh.length === 0 ? null : isValidIban(ibanRoh);
  const heute = berlinDay(new Date());

  function erfassen(fd: FormData) {
    starte(async () => {
      const e = await mandatErfassen(fd);
      setMeldung({ ok: e.ok, text: e.meldung });
      if (e.ok) {
        setOffen(false);
        setIban("");
        setIbanVerlassen(false);
      }
    });
  }

  function widerrufen(mandatId: string) {
    starte(async () => {
      const e = await mandatWiderrufen(personId, mandatId);
      setMeldung({ ok: e.ok, text: e.meldung });
      setWiderrufOffen(null);
    });
  }

  function sperreAufheben(mandatId: string) {
    starte(async () => {
      const e = await mandatEntsperren(personId, mandatId);
      setEntsperren(null);
      meldungZeigen({ ok: e.ok, text: e.meldung });
    });
  }

  const { bankverbindungen, mandate, lastschriften } = finanzen;

  return (
    <section className="karte einstellungen" aria-label="Bankverbindung und Mandat">
      <h2 className="dpl">Bankverbindung und SEPA-Mandat</h2>
      <p className="unterzeile">
        {finanzen.braucht_mandat
          ? "Ohne gültiges Mandat kommen die Forderungen in keinen Einzug. Das Mandat kann auch die Person selbst in ihrem Konto hinzufügen."
          : "Gerade ist nichts einzuziehen."}
      </p>

      {meldung && <Rueckmeldung meldung={meldung} />}

      {bankverbindungen.length === 0 && <p className="leer">Keine Bankverbindung erfasst.</p>}

      {bankverbindungen.map((k) => {
        const zuKonto = mandate.filter((m) => m.bankverbindung_id === k.id);
        return (
          <div key={k.id} className="einstellung">
            {/* Nur die vier Stellen, die wir wirklich haben. */}
            <span className="titel">
              IBAN •••• {k.iban_ende ?? "????"}{" "}
              {k.aktiv ? <span className="marke-klein gruen">aktiv</span> : <span className="marke-klein grau">stillgelegt</span>}
            </span>
            <span className="beschreibung">
              {k.inhaber ?? "—"}
              {k.bank_name ? ` · ${k.bank_name}` : ""}
            </span>

            {zuKonto.length === 0 ? (
              <p className="beschreibung">Kein Mandat zu dieser Bankverbindung.</p>
            ) : (
              <ul className="liste-gruppe" aria-label={`Mandate zu IBAN •••• ${k.iban_ende ?? ""}`}>
                {zuKonto.map((m) => {
                  const stand = beschriftung(MANDATSSTAND, m.stand);
                  const aktiv = m.stand === "aktiv";
                  return (
                    <li key={m.id}>
                      <Listenzeile
                        titel={m.referenz}
                        kontext={[
                          `${m.online ? "online erteilt" : "unterschrieben"} ${isoDateLabel(m.erteilt_am)}`,
                          m.zuletzt_genutzt_am ? `zuletzt genutzt ${isoDateLabel(m.zuletzt_genutzt_am)}` : "noch nicht genutzt",
                          m.sperrgrund,
                        ].filter(Boolean).join(" · ")}
                        hinweis={stand.bezeichnung}
                        hinweisTon={ton(stand.ton)}
                      />
                      {/* Keine Knöpfe in der Zeile: Widerrufen steht als rote Zeile darunter, mit Rückfrage. */}
                      {aktiv &&
                        (widerrufOffen === m.id ? (
                          <div className="zeilen-aktionen">
                            <button data-laden className="knopf gefahr klein" disabled={laeuft} onClick={() => widerrufen(m.id)}>
                              Wirklich widerrufen
                            </button>
                            <button className="knopf leise klein" disabled={laeuft} onClick={() => setWiderrufOffen(null)}>
                              Abbrechen
                            </button>
                          </div>
                        ) : (
                          <Listenzeile
                            titel="Widerrufen"
                            label="Widerrufen"
                            gefahr
                            pfeil={false}
                            onClick={laeuft ? undefined : () => setWiderrufOffen(m.id)}
                          />
                        ))}
                      {m.stand === "gesperrt" && (
                        <Listenzeile
                          titel="Sperre aufheben"
                          label="Sperre aufheben"
                          pfeil={false}
                          onClick={laeuft ? undefined : () => setEntsperren(m.id)}
                        />
                      )}
                    </li>
                  );
                })}
              </ul>
            )}
          </div>
        );
      })}

      {entsperren && (
        <Rueckfrage name="Sperre aufheben?" onAbbrechen={() => setEntsperren(null)}>
          <span>
            <strong>Sperre aufheben?</strong> Danach zieht der Verein wieder über dieses Mandat ein.
          </span>
          <span className="knopfreihe">
            <button data-laden type="button" className="knopf haupt klein" disabled={laeuft} onClick={() => sperreAufheben(entsperren)}>
              Sperre aufheben
            </button>
            <button type="button" className="knopf leise klein" disabled={laeuft} onClick={() => setEntsperren(null)}>
              Abbrechen
            </button>
          </span>
        </Rueckfrage>
      )}

      {lastschriften.length > 0 && (
        <ul className="liste-gruppe" aria-label="Laufende Lastschriften">
          {lastschriften.map((l) => {
            const stand = beschriftung(LASTSCHRIFTSTAND, l.stand);
            return (
              <li key={l.id}>
                <Listenzeile
                  titel={`Lastschrift ${formatCents(l.betrag_cent)}`}
                  kontext={`Abbuchung ${isoDateLabel(l.einzugstag)} · ${l.mandatsreferenz}`}
                  href={`/admin/finanzen/einzuege/${l.einzug_id}`}
                  hinweis={stand.bezeichnung}
                  hinweisTon={ton(stand.ton)}
                />
              </li>
            );
          })}
        </ul>
      )}

      {!offen ? (
        <button data-laden className="knopf" disabled={laeuft} onClick={() => setOffen(true)}>
          Mandat erfassen
        </button>
      ) : (
        <form action={erfassen}>
          <input type="hidden" name="person" value={personId} />
          <div className="formraster">
            <HinweisFeld
              className="breit"
              name="IBAN"
              fehler={ibanVerlassen && ibanGeprueft === false && "Diese IBAN ist nicht gültig – bitte die Ziffern prüfen."}
              ergebnis={ibanGeprueft === true && `Prüfziffer stimmt: ${formatIban(ibanRoh)}`}
            >
              {(angaben) => (
                <input
                  {...angaben}
                  name="iban"
                  value={iban}
                  autoComplete="off"
                  spellCheck={false}
                  onChange={(e) => setIban(e.target.value)}
                  onBlur={() => {
                    setIbanVerlassen(true);
                    if (ibanGeprueft) setIban(formatIban(ibanRoh));
                  }}
                />
              )}
            </HinweisFeld>
            <HinweisFeld name="Kontoinhaber" hinweis={MANDAT_INHABER_HINWEIS}>
              {(angaben) => <input {...angaben} name="inhaber" required autoComplete="off" />}
            </HinweisFeld>
            <label>
              <span>Unterschrieben am</span>
              <KapselFeld type="date" name="erteilt_am" required defaultValue={heute} max={heute} />
            </label>
          </div>

          <p className="beschreibung">
            Die IBAN wird verschlüsselt gespeichert und danach nur noch mit den letzten vier Stellen
            angezeigt – auch für den Vorstand. Eine bisherige Bankverbindung wird stillgelegt.
          </p>

          <div className="detailkopf aktionen">
            <button
              type="button"
              className="knopf leise"
              disabled={laeuft}
              onClick={() => {
                setOffen(false);
                setIban("");
                setIbanVerlassen(false);
              }}
            >
              Abbrechen
            </button>
            <button className="knopf haupt" disabled={laeuft || ibanGeprueft !== true}>
              <KnopfInhalt laedt={laeuft} ladetext="Wird gespeichert…" erfolg={meldung?.ok}>Mandat erfassen</KnopfInhalt>
            </button>
          </div>
        </form>
      )}
    </section>
  );
}
