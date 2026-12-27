"use client";

import Link from "next/link";
import { useState } from "react";
import { LINK_OHNE_ANTWORT_TEXT, authStoerungText, ohneAuthAntwort } from "@tcm/core";
import { AnmeldeBuehne } from "@/components/AnmeldeBuehne";
import { AnmeldeFeld, AnmeldeHinweis, useAnmeldePruefung } from "@/components/AnmeldeFeld";
import { createClient } from "@/lib/supabase/client";
import { KnopfInhalt } from "@/components/KnopfInhalt";
import { KnopfMitGrund, useFehlschlag } from "@/components/KnopfMitGrund";

/**
 * Passwort vergessen.
 *
 * Die Rückmeldung ist immer dieselbe, egal ob die Adresse im Verein bekannt
 * ist oder nicht. Andernfalls ließe sich hier durchprobieren, wer Mitglied ist –
 * dieselbe Überlegung wie auf der Anmeldeseite, die auch nicht verrät, ob die
 * Adresse oder das Passwort falsch war.
 */
export default function PasswortVergessenSeite() {
  const pruefung = useAnmeldePruefung();
  const [email, setEmail] = useState("");
  const [laeuft, setLaeuft] = useState(false);
  const [abgeschickt, setAbgeschickt] = useState(false);
  const { fehler, geaendert, versuch } = useFehlschlag();

  async function anfordern(e: React.FormEvent<HTMLFormElement>) {
    e.preventDefault();
    if (!pruefung.pruefen(e.currentTarget)) return;
    const gescheitert = versuch();
    setLaeuft(true);

    const ziel =
      typeof window === "undefined"
        ? undefined
        : `${window.location.origin}/passwort-setzen`;

    // Ob es die Adresse gibt, verrät die Antwort bewusst nicht. Eine Störung
    // (kein Netz, zu viele Versuche) schon - sonst wartet jemand auf eine
    // Mail, die nie verschickt wurde (U19). Kam keine Antwort, ist die Mail
    // vielleicht trotzdem unterwegs: erst nachsehen, nicht gleich wiederholen.
    const { error } = await createClient().auth.resetPasswordForEmail(email.trim(), { redirectTo: ziel });
    const ohneAntwort = ohneAuthAntwort(error);
    const text = ohneAntwort ? LINK_OHNE_ANTWORT_TEXT : authStoerungText(error);
    if (text) {
      gescheitert({ text }, ohneAntwort);
      setLaeuft(false);
      return;
    }

    setAbgeschickt(true);
    setLaeuft(false);
  }

  return (
    <AnmeldeBuehne karte bild={abgeschickt ? "postfach" : undefined} titel="Passwort vergessen" unterzeile="Du bekommst einen Link zum Zurücksetzen per E-Mail.">
      {abgeschickt ? (
        <>
          <div className="anmelde-gruppe">
            <AnmeldeHinweis ok>
              Wenn zu dieser Adresse ein Zugang besteht, ist der Link unterwegs. Schau auch im
              Spam-Ordner nach.
            </AnmeldeHinweis>
          </div>
          <div className="anmelde-knoepfe">
            <Link className="leiser-verweis" href="/login">
              Zurück zur Anmeldung
            </Link>
          </div>
        </>
      ) : (
        <form noValidate onSubmit={anfordern} onInput={geaendert}>
          <div className="anmelde-gruppe">
            <AnmeldeFeld
              {...pruefung.eingabe("email")}
              beschriftung="E-Mail"
              type="email"
              value={email}
              onChange={(e) => setEmail(e.target.value)}
              autoComplete="username"
              required
            />
            {pruefung.hinweis}
          </div>
          <p className="anmelde-fuss">
            Keine Einladung erhalten oder Adresse vergessen? Frag den Vorstand.
          </p>

          <div className="anmelde-knoepfe">
            <KnopfMitGrund fehler={fehler}>
              <button className="knopf haupt gross block" disabled={laeuft}>
                <KnopfInhalt laedt={laeuft} ladetext="Wird verschickt…" fehler={fehler}>Link anfordern</KnopfInhalt>
              </button>
            </KnopfMitGrund>
            <Link className="leiser-verweis" href="/login">Zurück zur Anmeldung</Link>
          </div>
        </form>
      )}
    </AnmeldeBuehne>
  );
}
