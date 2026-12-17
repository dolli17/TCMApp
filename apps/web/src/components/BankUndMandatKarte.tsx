"use client";

import Link from "next/link";
import { useState, useTransition } from "react";
import {
  beschriftung, berlinDay, formatCents, formatIban, isValidIban, isoDateLabel, LASTSCHRIFTSTAND, MANDATSSTAND,
  normalizeIban, type GeldTon, type PersonFinanzen,
} from "@tcm/core";
import { mandatErfassen, mandatWiderrufen } from "@/app/admin/mitglieder/[id]/finanz-aktionen";
import { Listenzeile, type HinweisTon } from "@/components/Listenzeile";
import { KapselFeld } from "./KapselFeld";
import { KnopfInhalt } from "@/components/KnopfInhalt";
import { Rueckmeldung } from "@/components/Rueckmeldung";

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
  vorname,
  finanzen,
}: {
  personId: string;
  vorname: string;
  finanzen: PersonFinanzen;
}) {
  const [meldung, setMeldung] = useState<{ ok: boolean; text: string } | null>(null);
  const [laeuft, starte] = useTransition();
  const [iban, setIban] = useState("");
  const [offen, setOffen] = useState(false);
  const [widerrufOffen, setWiderrufOffen] = useState<string | null>(null);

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

  const { zahler, zahlt_fuer: zahltFuer, bankverbindungen, mandate, lastschriften } = finanzen;

  return (
    <section className="karte einstellungen" aria-label="Bankverbindung und Mandat">
      <h2 className="dpl">Bankverbindung und SEPA-Mandat</h2>
      <p className="unterzeile">
        {zahler
          ? `Für ${vorname} zahlt ${zahler.name}. Eingezogen wird über dessen Mandat.`
          : finanzen.braucht_mandat
            ? "Ohne gültiges Mandat kommen die Forderungen in keinen Einzug. Das Mandat kann auch die Person selbst in ihrem Konto hinzufügen."
            : "Gerade ist nichts einzuziehen."}
      </p>
      {zahler && (
        <p className="beschreibung">
          <Link href={`/admin/mitglieder/${zahler.id}?teil=bank`}>Zum Mandat von {zahler.name} →</Link>
        </p>
      )}
      {zahltFuer.length > 0 && (
        <p className="beschreibung">
          Zahlt auch für {zahltFuer.map((p, i) => (
            <span key={p.id}>{i > 0 ? ", " : ""}<Link href={`/admin/mitglieder/${p.id}`}>{p.name}</Link></span>
          ))}.
        </p>
      )}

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
                    </li>
                  );
                })}
              </ul>
            )}
          </div>
        );
      })}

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
            <label className="breit">
              <span>IBAN</span>
              <input
                name="iban"
                value={iban}
                autoComplete="off"
                spellCheck={false}
                aria-invalid={ibanGeprueft === false}
                placeholder="DE00 0000 0000 0000 0000 00"
                onChange={(e) => setIban(e.target.value)}
                onBlur={() => ibanGeprueft && setIban(formatIban(ibanRoh))}
              />
              {ibanGeprueft === false && (
                <span className="feldfehler">Diese IBAN ist nicht gültig – bitte die Ziffern prüfen.</span>
              )}
              {ibanGeprueft === true && <span className="beschreibung">Prüfziffer stimmt: {formatIban(ibanRoh)}</span>}
            </label>
            <label>
              <span>Kontoinhaber</span>
              <input name="inhaber" required autoComplete="off" />
            </label>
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
