"use client";

import { useState } from "react";
import { EINLADUNGS_STATUS_TEXT, type AnmeldungStand, type EinladungsStatus } from "@tcm/core";
// Die Aktion gehört der Verwaltung (Paket der Mitgliederakte); sie stellt
// loginVerwalten auf LoginAktion unten um (Regel 7 in docs/umbau/17-web-grundlage.md).
import { loginVerwalten } from "@/app/admin/mitglieder/[id]/login-aktionen";
import { Rueckfrage } from "./Rueckfrage";
import { KnopfInhalt } from "@/components/KnopfInhalt";
import { Rueckmeldung } from "@/components/Rueckmeldung";
import { useAbschluss } from "@/lib/abschluss";

/**
 * Was die Karte am Zugang auslösen kann. einladen, einladung_erneut und
 * passwort_zuruecksetzen gehen an den Anmeldedienst (anmeldedienst.ts im
 * Kern), sperren und entsperren an die RPC person_sperren.
 */
export type LoginAktion = "einladen" | "einladung_erneut" | "passwort_zuruecksetzen" | "sperren" | "entsperren";

/** Stand der Anmeldung (Aktion `stand` des Anmeldedienstes) und die Adresse der Person. */
export interface LoginZustand extends AnmeldungStand {
  email: string | null;
}

function zeitpunkt(wert: string | null): string {
  if (!wert) return "—";
  return new Intl.DateTimeFormat("de-DE", { dateStyle: "medium", timeStyle: "short" }).format(
    new Date(wert),
  );
}

/**
 * Zugang zur App.
 *
 * Der Verein vergibt Zugänge selbst, sieht aber nie ein Passwort: eingeladen
 * wird per E-Mail, das Passwort setzt die Person danach selbst. Deshalb gibt
 * es hier kein Feld dafür – und das ist kein fehlendes Bedienelement, sondern
 * der Punkt.
 *
 * Seit dem Umbau entsteht zuerst die Person, der Zugang mit der Einladung.
 * Eine Person ohne Zugang lässt sich einladen, solange nichts dagegen spricht
 * (grund aus anmeldung_stand). Einen Zugang entfernen geht nicht – sperren ja,
 * und mit dem Konto geht beim Löschen auch der Zugang.
 */
export function LoginKarte({
  mitgliedId,
  vorname,
  zustand,
  selbst,
  einladung = null,
}: {
  mitgliedId: string;
  vorname: string;
  zustand: LoginZustand;
  selbst: boolean;
  /** Nur bei offenem Onboarding: wo die Einladung steht. */
  einladung?: EinladungsStatus | null;
}) {
  const { meldung, setMeldung, laeuft, starte, abschicken } = useAbschluss();
  // Sperren und Zurücksetzen wirken nach außen, deshalb mit Rückfrage.
  // Sperre aufheben und neu einladen gehen sofort.
  const [frage, setFrage] = useState<"sperren" | "zuruecksetzen" | null>(null);

  function fuehreAus(aktion: LoginAktion) {
    const zu = () => setFrage(null);
    if (frage) return abschicken(() => loginVerwalten(mitgliedId, aktion), zu, zu);
    starte(async () => {
      const e = await loginVerwalten(mitgliedId, aktion);
      setMeldung({ ok: e.ok, text: e.meldung });
    });
  }

  const gesperrt = zustand.gesperrt;

  return (
    <section className="karte einstellungen" aria-label="Zugang">
      <h2 className="dpl">Zugang zur App</h2>
      <p className="unterzeile">
        Der Verein verschickt eine Einladung; das Passwort setzt die Person selbst. Niemand im
        Vorstand kennt es.
      </p>

      {meldung && (
        <Rueckmeldung meldung={meldung} />
      )}

      <div className="einstellung">
        <span className="titel">
          Status{" "}
          {gesperrt ? (
            <span className="marke-klein rot">gesperrt</span>
          ) : zustand.hat_zugang ? (
            <span className="marke-klein gruen">aktiv</span>
          ) : (
            <span className="marke-klein grau">kein Zugang</span>
          )}{" "}
          {einladung && (
            <span className={`marke-klein ${einladung === "abgelaufen" ? "rot" : "gold"}`}>
              {EINLADUNGS_STATUS_TEXT[einladung]}
            </span>
          )}
        </span>

        <span className="beschreibung">
          {zustand.email ? `E-Mail: ${zustand.email}` : "Keine E-Mail-Adresse hinterlegt."}
          {zustand.hat_zugang && (
            <>
              <br />
              Eingeladen: {zeitpunkt(zustand.eingeladen_am)}
              <br />
              Zuletzt angemeldet: {zeitpunkt(zustand.letzte_anmeldung)}
            </>
          )}
        </span>

        {zustand.grund && <p className="hinweis">{zustand.grund}</p>}
      </div>

      {!zustand.hat_zugang && !gesperrt && !zustand.grund && frage === null && (
        <div className="detailkopf aktionen">
          <button data-laden className="knopf" disabled={laeuft} onClick={() => fuehreAus("einladen")}>
            Einladen
          </button>
        </div>
      )}

      {(zustand.hat_zugang || gesperrt) && frage === null && (
        <div className="detailkopf aktionen">
          {zustand.hat_zugang && einladung && !gesperrt && (
            <button data-laden className="knopf" disabled={laeuft} onClick={() => fuehreAus("einladung_erneut")}>
              Einladung erneut senden
            </button>
          )}
          {zustand.hat_zugang && !gesperrt && (
            <button data-laden className="knopf leise" disabled={laeuft} onClick={() => setFrage("zuruecksetzen")}>
              Passwort zurücksetzen lassen
            </button>
          )}

          {selbst ? (
            <span className="beschreibung">Den eigenen Zugang kannst du hier nicht sperren.</span>
          ) : gesperrt ? (
            <button data-laden className="knopf leise" disabled={laeuft} onClick={() => fuehreAus("entsperren")}>
              Sperre aufheben
            </button>
          ) : (
            <button data-laden className="knopf gefahr-leise" disabled={laeuft} onClick={() => setFrage("sperren")}>
              Zugang sperren
            </button>
          )}
        </div>
      )}

      {frage === "zuruecksetzen" && (
        <Rueckfrage name="Passwort zurücksetzen" onAbbrechen={() => setFrage(null)}>
          <span>
            Mail mit Link an <strong>{zustand.email ?? "die hinterlegte Adresse"}</strong> senden?
          </span>
          <span className="knopfreihe">
            <button className="knopf leise klein" disabled={laeuft} onClick={() => setFrage(null)} autoFocus>
              Abbrechen
            </button>
            <button className="knopf klein" disabled={laeuft} onClick={() => fuehreAus("passwort_zuruecksetzen")}>
              <KnopfInhalt laedt={laeuft} erfolg={meldung} ladetext="Wird gesendet…">Mail senden</KnopfInhalt>
            </button>
          </span>
        </Rueckfrage>
      )}

      {frage === "sperren" && (
        <Rueckfrage name="Zugang sperren" gefahr onAbbrechen={() => setFrage(null)}>
          <span>
            {vorname} kann sich danach nicht mehr anmelden, auch nicht in der App. Lässt sich wieder
            aufheben.
          </span>
          <span className="knopfreihe">
            <button className="knopf leise klein" disabled={laeuft} onClick={() => setFrage(null)} autoFocus>
              Abbrechen
            </button>
            <button className="knopf gefahr klein" disabled={laeuft} onClick={() => fuehreAus("sperren")}>
              <KnopfInhalt laedt={laeuft} erfolg={meldung} ladetext="Wird gesperrt…">Wirklich sperren</KnopfInhalt>
            </button>
          </span>
        </Rueckfrage>
      )}

      {einladung && (
        <p className="beschreibung">
          {einladung === "onboarding_offen"
            ? "Die Person hat sich angemeldet, die Einrichtung des Kontos aber noch nicht abgeschlossen. Eine neue Einladung führt wieder zum Passwort und dann ins Onboarding."
            : "Ein Einladungslink gilt 24 Stunden. Eine neue Einladung macht den bisherigen Link ungültig."}
        </p>
      )}

      {zustand.hat_zugang && !selbst && (
        <p className="beschreibung">
          Sperren ist umkehrbar und lässt die Daten unberührt. Den Zugang ganz entfernen gibt es
          nicht: Er gehört zur Person und geht erst mit ihrem Konto, beim Löschen.
        </p>
      )}
    </section>
  );
}
