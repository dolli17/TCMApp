"use client";

import Link from "next/link";
import { useRouter, useSearchParams } from "next/navigation";
import { Suspense, useState } from "react";
import { ZU_VIELE_VERSUCHE_TEXT, anmeldeFehlerText, ohneAuthAntwort, sichererWeiterPfad } from "@tcm/core";
import { AnmeldeBuehne } from "@/components/AnmeldeBuehne";
import { AnmeldeFeld, useAnmeldePruefung } from "@/components/AnmeldeFeld";
import { aktivitaetMerken } from "@/lib/inaktivitaet";
import { kontoGewechselt } from "@/lib/konto-kanal";
import { createClient } from "@/lib/supabase/client";
import { KnopfInhalt } from "@/components/KnopfInhalt";
import { KnopfMitGrund, useFehlschlag } from "@/components/KnopfMitGrund";
import { useNochOffen } from "@/components/Rueckmeldung";

function Formular() {
  const router = useRouter();
  const params = useSearchParams();
  // Ziel "/" statt "/plan": die Startseite entscheidet, ob jemand ein Mitglied
  // ist oder ein Kiosk-Geraet, und leitet entsprechend weiter. Nur Pfade der
  // eigenen Seite - sonst waere der Login ein Sprungbrett nach aussen.
  const weiter = sichererWeiterPfad(params.get("weiter"));
  // Nach der automatischen Abmeldung (lib/inaktivitaet.ts) sagen, warum.
  const grund = params.get("grund");
  const hinweis =
    grund === "inaktiv"
      ? "Du wurdest nach 30 Minuten ohne Aktivität abgemeldet. Bitte melde dich erneut an."
      : grund === "anderes-konto"
        ? "Du wurdest in diesem Tab abgemeldet, weil sich im selben Browser ein anderes Konto angemeldet hat."
        : grund === "abgemeldet"
          ? "Du wurdest in diesem Tab abgemeldet, weil du dich in einem anderen Tab abgemeldet hast."
          : null;

  const pruefung = useAnmeldePruefung();
  const [email, setEmail] = useState("");
  const [passwort, setPasswort] = useState("");
  const { fehler, geaendert, versuch } = useFehlschlag();
  const [laeuft, setLaeuft] = useState(false);
  const offen = useNochOffen();

  async function anmelden(e: React.FormEvent<HTMLFormElement>) {
    e.preventDefault();
    if (!pruefung.pruefen(e.currentTarget)) return;
    const gescheitert = versuch();
    setLaeuft(true);

    const supabase = createClient();

    // Nie zwei Konten zugleich (lib/konto-kanal.ts): ist hier schon ein
    // anderes Konto angemeldet, wird dessen Sitzung erst beendet - auch bei
    // Supabase, nicht nur im Browser.
    const {
      data: { session: bisher },
    } = await supabase.auth.getSession();
    if (bisher && bisher.user.email?.toLowerCase() !== email.trim().toLowerCase()) {
      await supabase.auth.signOut({ scope: "local" });
    }

    const { error } = await supabase.auth.signInWithPassword({
      email: email.trim(),
      password: passwort,
    });

    if (error) {
      // Falsche Adresse und falsches Passwort bleiben ein Satz - sonst
      // liesse sich herausfinden, wer im Verein ist. Kein Netz oder zu viele
      // Versuche dagegen werden gesondert gemeldet (U19).
      // Kam keine Antwort, schadet ein zweiter Versuch nicht; nach zu
      // vielen heißt es warten.
      const text = anmeldeFehlerText(error), ohneAntwort = ohneAuthAntwort(error);
      gescheitert({ text, erneut: ohneAntwort && text !== ZU_VIELE_VERSUCHE_TEXT }, ohneAntwort);
      setLaeuft(false);
      return;
    }

    // Frischer Stempel, bevor die erste Seite hinter dem Login geladen wird.
    aktivitaetMerken();
    kontoGewechselt();
    if (!offen.current) return; // inzwischen auf einer anderen Seite
    router.push(weiter);
    router.refresh();
  }

  return (
    <AnmeldeBuehne karte anmeldungLaeuft={laeuft} titel="Willkommen zurück auf dem Platz." unterzeile="Melde dich mit deiner Vereins-E-Mail an.">
      <form noValidate onSubmit={anmelden} onInput={geaendert}>
        {hinweis && !pruefung.hinweis && (
          <div className="hinweis" role="status">
            {hinweis}
          </div>
        )}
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
          <AnmeldeFeld
            {...pruefung.eingabe("passwort")}
            beschriftung="Passwort"
            passwort
            value={passwort}
            onChange={(e) => setPasswort(e.target.value)}
            autoComplete="current-password"
            required
          />
          {pruefung.hinweis}
        </div>
        <Link className="leiser-verweis vergessen" href="/passwort-vergessen">Passwort vergessen?</Link>

        <div className="anmelde-knoepfe">
          <KnopfMitGrund fehler={fehler}>
            <button className="knopf haupt gross block" disabled={laeuft}>
              <KnopfInhalt laedt={laeuft} ladetext="Anmelden…" fehler={fehler}>Anmelden</KnopfInhalt>
            </button>
          </KnopfMitGrund>
          <p className="anmelde-fusszeile">
            Noch kein Mitglied? <Link href="/antrag">Antrag stellen</Link>
          </p>
        </div>
      </form>
    </AnmeldeBuehne>
  );
}

export default function LoginSeite() {
  return (
    <Suspense fallback={null}>
      <Formular />
    </Suspense>
  );
}
