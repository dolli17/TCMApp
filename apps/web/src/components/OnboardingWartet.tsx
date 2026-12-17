"use client";

import Link from "next/link";
import { useRouter } from "next/navigation";
import { useState, useTransition } from "react";
import {
  ONBOARDING_ELTERNTEIL_NOCH_OFFEN,
  ONBOARDING_ELTERNTEIL_PRUEFEN,
  ONBOARDING_ELTERNTEIL_TEXT,
  ONBOARDING_ELTERNTEIL_TITEL,
} from "@tcm/core";
import { AbmeldeKnopf } from "@/components/AbmeldeKnopf";
import { KnopfInhalt } from "@/components/KnopfInhalt";

/**
 * Onboarding eines Kindes, das sein Konto nicht selbst einrichten darf
 * (wartetAufElternteil in @tcm/core, TCM-111). Statt der Schritte, deren
 * Formulare die Datenbank ohnehin abweist, ein ruhiger Hinweis im Rahmen des
 * Assistenten: oben rechts „Abmelden“, unten „Noch einmal prüfen“. Das lädt
 * die Seite neu; hat das Elternteil fertig eingerichtet, leitet sie in die App.
 */
export function OnboardingWartet() {
  const router = useRouter();
  const [laeuft, starte] = useTransition();
  const [geprueft, setGeprueft] = useState(false);

  function pruefen() {
    setGeprueft(false);
    starte(() => {
      router.refresh();
      setGeprueft(true);
    });
  }

  return (
    <div className="onboarding-seite neu onboarding-wartet">
      <header className="onboarding-leiste">
        <span className="onboarding-leiste-platz" aria-hidden="true" />
        <AbmeldeKnopf alsText />
      </header>
      <div className="onboarding-inhalt">
        <div className="onboarding-titel">
          <p className="onboarding-kicker">Konto einrichten</p>
          <h1>{`${ONBOARDING_ELTERNTEIL_TITEL}.`}</h1>
          <p className="onboarding-unterzeile">{ONBOARDING_ELTERNTEIL_TEXT}</p>
        </div>
        <div className="onboarding-knoepfe">
          <button type="button" className="knopf haupt gross block" onClick={pruefen} disabled={laeuft}>
            <KnopfInhalt laedt={laeuft} ladetext="Wird geprüft…">{ONBOARDING_ELTERNTEIL_PRUEFEN}</KnopfInhalt>
          </button>
          <p className="onboarding-wartet-stand" role="status">
            {geprueft && !laeuft ? ONBOARDING_ELTERNTEIL_NOCH_OFFEN : ""}
          </p>
        </div>
        <p className="onboarding-rechtliches">
          <Link href="/datenschutz">Datenschutz</Link>
          <Link href="/impressum">Impressum</Link>
        </p>
      </div>
    </div>
  );
}
