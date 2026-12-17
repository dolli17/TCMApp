"use client";

import Link from "next/link";
import { useRouter } from "next/navigation";
import { useState, useTransition } from "react";
import {
  KONTO_LOESCHEN_TEXT as L,
  KUENDIGUNG_GRUND_MAX,
  KUENDIGUNG_TEXT as K,
  type KuendigungStand,
} from "@tcm/core";
import { kontoLoeschen, kuendigungEinreichen, kuendigungZuruecknehmen } from "@/app/konto/aktionen";
import { Rueckfrage } from "./Rueckfrage";
import { KnopfInhalt } from "@/components/KnopfInhalt";
import { Rueckmeldung } from "@/components/Rueckmeldung";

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
export function KuendigungKarte({ name, stand, zurueck = "/konto" }: {
  name: string | null;
  stand: KuendigungStand;
  /** Wohin „Abbrechen“ führt: das Konto der gezeigten Person (kontoBasis) */
  zurueck?: string;
}) {
  const router = useRouter();
  const [grund, setGrund] = useState("");
  const [rueckfrage, setRueckfrage] = useState(false);
  const [meldung, setMeldung] = useState<Meldung>(null);
  const [laeuft, starte] = useTransition();

  function ausfuehren(aktion: () => Promise<{ ok: boolean; meldung: string }>, erfolg: string) {
    starte(async () => {
      const e = await aktion();
      setRueckfrage(false);
      setMeldung({ ok: e.ok, text: e.ok && name ? erfolg : e.meldung });
      if (e.ok) router.refresh();
    });
  }

  function einreichen() {
    const fd = new FormData();
    fd.set("grund", grund);
    ausfuehren(() => kuendigungEinreichen(fd), `Die Kündigung für ${name} ist eingereicht. Der Vorstand bestätigt sie noch.`);
  }

  return (
    <section className="karte einstellungen kuendigen" aria-label={K.titel}>
      {/* Entwurf "Kündigen": die Erklärung in einer ruhigen Karte, darunter der
          Grund, unten die beiden Knöpfe über die volle Breite. */}
      {stand.stand === "laeuft" ? (
        <div className="erklaerung">
          {(name ? [
            `Die Mitgliedschaft von ${name} endet mit der Kündigung am 31.12. dieses Jahres.`,
            "Bis zur Bestätigung durch den Vorstand lässt sich die Kündigung hier zurücknehmen, danach nur noch über den Vorstand.",
          ] : K.erklaerung).map((satz) => (
            <p key={satz}>{satz}</p>
          ))}
        </div>
      ) : (
        <div className="erklaerung" role="status">
          <p><b>{name && `${name} · `}{stand.text}</b></p>
        </div>
      )}

      {meldung && <Rueckmeldung meldung={meldung} />}

      {stand.kuendbar && (
        <>
          <label>
            <span>{K.grundLabel}</span>
            <textarea
              value={grund}
              onChange={(e) => setGrund(e.target.value)}
              maxLength={KUENDIGUNG_GRUND_MAX}
              rows={4}
              disabled={laeuft}
            />
          </label>

          {rueckfrage ? (
            <Rueckfrage name="Rückfrage" gefahr onAbbrechen={() => setRueckfrage(false)}>
              <p><b>{name ? `Die Mitgliedschaft von ${name} wirklich zum Jahresende kündigen?` : K.bestaetigungFrage}</b></p>
              <button type="button" className="knopf gefahr gross block" onClick={einreichen} disabled={laeuft}>
                <KnopfInhalt laedt={laeuft} ladetext="Wird gesendet…">{K.bestaetigen}</KnopfInhalt>
              </button>
              <button data-laden type="button" className="knopf leise gross block" onClick={() => setRueckfrage(false)} disabled={laeuft}>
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
              >
                {K.absenden}
              </button>
              <Link href={zurueck} className="knopf leise gross block">{K.abbrechen}</Link>
            </div>
          )}
        </>
      )}

      {stand.zuruecknehmbar && (
        rueckfrage ? (
          <Rueckfrage name="Rückfrage" onAbbrechen={() => setRueckfrage(false)}>
            <p><b>{name ? `Kündigung für ${name} zurücknehmen? Die Mitgliedschaft läuft dann weiter.` : K.zuruecknehmenFrage}</b></p>
            <button type="button" className="knopf haupt gross block" onClick={() => ausfuehren(kuendigungZuruecknehmen, `Die Mitgliedschaft von ${name} läuft weiter.`)} disabled={laeuft}>
              <KnopfInhalt laedt={laeuft} ladetext="Wird gesendet…">{K.zuruecknehmenBestaetigen}</KnopfInhalt>
            </button>
            <button data-laden type="button" className="knopf leise gross block" onClick={() => setRueckfrage(false)} disabled={laeuft}>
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
            >
              {K.zuruecknehmen}
            </button>
          </div>
        )
      )}
    </section>
  );
}

// Die RPC liefert fertige Sätze für das eigene Konto. Nur die Anrede wechselt.
function hindernisFuer(satz: string, name: string) {
  return satz
    .replace(/^Du vertrittst /, () => `${name} vertritt `)
    .replace(/^Du zahlst /, () => `${name} zahlt `)
    .replace(/^Deine Getränke /, () => `Die Getränke von ${name} `);
}

/**
 * Konto löschen (konto_loeschen). Steht etwas dagegen
 * (konto_loeschen_pruefen, fertige Sätze der Datenbank), stehen nur diese
 * Sätze da. Sonst die Erklärung, der Nachname zur Bestätigung und eine
 * Rückfrage. Nach dem Löschen des eigenen Kontos geht es zur Anmeldung.
 */
export function KontoLoeschenKarte({ name, hindernisse, zurueck = "/konto" }: {
  name: string | null;
  hindernisse: string[];
  /** Wohin es nach dem Löschen eines Kindes geht: das Konto der gezeigten Person bzw. /konto */
  zurueck?: string;
}) {
  const router = useRouter();
  const [nachname, setNachname] = useState("");
  const [rueckfrage, setRueckfrage] = useState(false);
  const [meldung, setMeldung] = useState<Meldung>(null);
  const [laeuft, starte] = useTransition();
  const fertig = meldung?.ok === true;

  function loeschen() {
    const fd = new FormData();
    fd.set("bestaetigung", nachname);
    starte(async () => {
      const e = await kontoLoeschen(fd);
      setRueckfrage(false);
      setMeldung({ ok: e.ok, text: e.ok && name ? `Das Konto von ${name} ist gelöscht.` : e.meldung });
      if (e.ok) router.replace(e.abgemeldet ? "/login" : zurueck);
    });
  }

  return (
    <section className="karte einstellungen kuendigen" aria-label={L.titel}>
      <div className="erklaerung">
        {(name ? [
          `Das Konto von ${name} wird gelöscht. Damit entfällt auch der Zugang für ${name} zu App und Web.`,
          L.erklaerung[1],
          "Das Konto lässt sich erst nach dem Ende der Mitgliedschaft löschen.",
        ] : L.erklaerung).map((satz) => (
          <p key={satz}>{satz}</p>
        ))}
      </div>

      {hindernisse.length > 0 && (
        <div role="status">
          <ul className="loeschhindernisse">
            {hindernisse.map((h) => (
              <li key={h}>{name ? hindernisFuer(h, name) : h}</li>
            ))}
          </ul>
        </div>
      )}

      {meldung && <Rueckmeldung meldung={meldung} />}

      {hindernisse.length === 0 && !fertig && (
        <>
          <label>
            <span>{name ? `Zur Bestätigung den Nachnamen von ${name} eingeben` : L.bestaetigungLabel}</span>
            <input
              value={nachname}
              onChange={(e) => setNachname(e.target.value)}
              autoComplete="off"
              disabled={laeuft}
            />
          </label>

          {rueckfrage ? (
            <Rueckfrage name="Rückfrage" gefahr onAbbrechen={() => setRueckfrage(false)}>
              <p><b>{name ? `Das Konto von ${name} wirklich löschen? Das lässt sich nicht rückgängig machen.` : L.bestaetigungFrage}</b></p>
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
