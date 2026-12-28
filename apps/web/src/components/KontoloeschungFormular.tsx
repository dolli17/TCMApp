"use client";

import Link from "next/link";
import { useRouter } from "next/navigation";
import { useState, useTransition } from "react";
import {
  KONTO_LOESCHEN_LAEUFT_NOCH,
  KONTO_LOESCHEN_TEXT as L,
  KUENDIGUNG_GRUND_MAX,
  KUENDIGUNG_TEXT as K,
  type KuendigungStand,
} from "@tcm/core";
import { kontoLoeschen, kuendigungEinreichen, kuendigungZuruecknehmen } from "@/app/konto/aktionen";
import { Rueckfrage } from "./Rueckfrage";
import { KnopfInhalt } from "@/components/KnopfInhalt";
import { Rueckmeldung } from "@/components/Rueckmeldung";
import { gesperrt, useAbschluss, useGehalten } from "@/lib/abschluss";

type Meldung = { ok: boolean; text: string } | null;

/**
 * Kündigung als Antrag (kuendigungStand aus dem Kern, vier Stände):
 *
 *   laeuft       Erklärung, freiwilliger Grund, Rückfrage, dann kuendigen
 *   eingereicht  der Stand und „Kündigung zurücknehmen“ mit Rückfrage
 *   bestaetigt   nur der Stand; zurück geht es nur über den Vorstand
 *   beendet      die Karte entfällt (die Seite zeigt sie nicht)
 *
 * Die Rückfrage steht auf der Seite selbst statt in einem Browser-Dialog.
 */
export function KuendigungKarte(props: { stand: KuendigungStand }) {
  const [grund, setGrund] = useState("");
  const [rueckfrage, setRueckfrage] = useState(false);
  const { meldung, setMeldung, laeuft, abschicken } = useAbschluss();
  const { stand } = useGehalten(props, meldung);
  const zu = () => setRueckfrage(false);
  /** Der Grund bleibt in der Karte: Sie steht gleich hinter der Rückfrage. */
  const mitGrund = (fehler: NonNullable<Meldung>) => { zu(); setMeldung(fehler); };

  function einreichen() {
    const fd = new FormData();
    fd.set("grund", grund);
    abschicken(() => kuendigungEinreichen(fd), zu, mitGrund);
  }

  return (
    <section className="karte einstellungen kuendigen" aria-label={K.titel}>
      {/* Entwurf "Kündigen": die Erklärung in einer ruhigen Karte, darunter der
          Grund, unten die beiden Knöpfe über die volle Breite. */}
      {stand.stand === "laeuft" ? (
        <div className="erklaerung">
          {K.erklaerung.map((satz) => (
            <p key={satz}>{satz}</p>
          ))}
        </div>
      ) : (
        <div className="erklaerung" role="status">
          <p><b>{stand.text}</b></p>
        </div>
      )}

      {meldung && <Rueckmeldung meldung={meldung} />}

      {stand.kuendbar && (
        <>
          <div className="formraster">
            <label>
              <span>{K.grundLabel}</span>
              <textarea
                placeholder=" "
                value={grund}
                onChange={(e) => setGrund(e.target.value)}
                maxLength={KUENDIGUNG_GRUND_MAX}
                rows={4}
                disabled={laeuft}
              />
            </label>
          </div>

          {rueckfrage ? (
            <Rueckfrage name="Rückfrage" gefahr onAbbrechen={zu}>
              <p><b>{K.bestaetigungFrage}</b></p>
              <button type="button" className="knopf gefahr gross block" onClick={einreichen} disabled={laeuft}>
                <KnopfInhalt laedt={laeuft} erfolg={meldung} ladetext="Wird gesendet…">{K.bestaetigen}</KnopfInhalt>
              </button>
              <button type="button" className="knopf leise gross block" onClick={zu} {...gesperrt(laeuft, meldung)}>
                {K.abbrechen}
              </button>
            </Rueckfrage>
          ) : (
            // Gefahr statt Blau: die Kündigung beendet die Mitgliedschaft (U44).
            <div className="knopf-stapel">
              <button
                type="button"
                className="knopf gefahr-leise gross block"
                onClick={() => {
                  setMeldung(null);
                  setRueckfrage(true);
                }}
                {...gesperrt(laeuft)}
              >
                {K.absenden}
              </button>
              <Link href="/konto" className="knopf leise gross block">{K.abbrechen}</Link>
            </div>
          )}
        </>
      )}

      {stand.zuruecknehmbar && (
        rueckfrage ? (
          <Rueckfrage name="Rückfrage" onAbbrechen={zu}>
            <p><b>{K.zuruecknehmenFrage}</b></p>
            <button type="button" className="knopf haupt gross block" onClick={() => abschicken(kuendigungZuruecknehmen, zu, mitGrund)} disabled={laeuft}>
              <KnopfInhalt laedt={laeuft} erfolg={meldung} ladetext="Wird gesendet…">{K.zuruecknehmenBestaetigen}</KnopfInhalt>
            </button>
            <button type="button" className="knopf leise gross block" onClick={zu} {...gesperrt(laeuft, meldung)}>
              {K.abbrechen}
            </button>
          </Rueckfrage>
        ) : (
          <div className="knopf-stapel">
            <button
              type="button"
              className="knopf gross block"
              onClick={() => {
                setMeldung(null);
                setRueckfrage(true);
              }}
              {...gesperrt(laeuft)}
            >
              {K.zuruecknehmen}
            </button>
          </div>
        )
      )}
    </section>
  );
}

/**
 * Konto löschen (konto_loeschen). Steht etwas dagegen
 * (konto_loeschen_pruefen, fertige Sätze der Datenbank), stehen nur diese
 * Sätze da. Sonst die Erklärung, der Nachname zur Bestätigung und eine
 * Rückfrage. Nach dem Löschen geht es zur Anmeldung.
 *
 * Dass man erst kündigen muss, steht nur da, wenn die Datenbank die laufende
 * Mitgliedschaft nennt, und dann einmal: der längere Satz aus dem Kern
 * ersetzt den kurzen der Datenbank.
 */
export function KontoLoeschenKarte({ hindernisse }: { hindernisse: string[] }) {
  const router = useRouter();
  const [nachname, setNachname] = useState("");
  const [rueckfrage, setRueckfrage] = useState(false);
  const [meldung, setMeldung] = useState<Meldung>(null);
  const [laeuft, starte] = useTransition();
  const fertig = meldung?.ok === true;
  const [anmeldung, aufbewahrung, erstKuendigen] = L.erklaerung;

  function loeschen() {
    const fd = new FormData();
    fd.set("bestaetigung", nachname);
    starte(async () => {
      const e = await kontoLoeschen(fd);
      setRueckfrage(false);
      setMeldung({ ok: e.ok, text: e.meldung });
      if (e.ok) router.replace("/login");
    });
  }

  return (
    <section className="karte einstellungen kuendigen" aria-label={L.titel}>
      <div className="erklaerung">
        <p>{anmeldung}</p>
        <p>{aufbewahrung}</p>
      </div>

      {hindernisse.length > 0 && (
        <div role="status">
          <ul className="loeschhindernisse">
            {hindernisse.map((h) => (
              <li key={h}>{h === KONTO_LOESCHEN_LAEUFT_NOCH ? erstKuendigen : h}</li>
            ))}
          </ul>
        </div>
      )}

      {meldung && <Rueckmeldung meldung={meldung} />}

      {hindernisse.length === 0 && !fertig && (
        <>
          <div className="formraster">
            <label>
              <span>{L.bestaetigungLabel}</span>
              <input
                placeholder=" "
                value={nachname}
                onChange={(e) => setNachname(e.target.value)}
                autoComplete="off"
                disabled={laeuft}
              />
            </label>
          </div>

          {rueckfrage ? (
            <Rueckfrage name="Rückfrage" gefahr onAbbrechen={() => setRueckfrage(false)}>
              <p><b>{L.bestaetigungFrage}</b></p>
              <button type="button" className="knopf gefahr gross block" onClick={loeschen} disabled={laeuft}>
                <KnopfInhalt laedt={laeuft} ladetext="Wird gelöscht…">{L.bestaetigen}</KnopfInhalt>
              </button>
              <button data-laden type="button" className="knopf leise gross block" onClick={() => setRueckfrage(false)} disabled={laeuft}>
                {L.abbrechen}
              </button>
            </Rueckfrage>
          ) : (
            <div className="knopf-stapel">
              <button
                type="button"
                className="knopf gefahr-leise gross block"
                disabled={!nachname.trim()}
                onClick={() => {
                  setMeldung(null);
                  setRueckfrage(true);
                }}
              >
                {L.absenden}
              </button>
            </div>
          )}
        </>
      )}
    </section>
  );
}
