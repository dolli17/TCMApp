import Link from "next/link";
import { AntragZurueckziehen } from "@/components/AntragZurueckziehen";
import { ANTRAGSPERSONENSTAND, berlinDay, beschriftung, istMinderjaehrig, meinProfilLesen, translateDbError } from "@tcm/core";
import { AnmeldeBuehne } from "@/components/AnmeldeBuehne";
import { createServerSupabase, ichHolen } from "@/lib/supabase/server";
import { AntragAusKonto, Antragsformular } from "@/components/Antragsformular";
import { Fehlerzustand } from "@/components/Fehlerzustand";
import { Leerzustand } from "@/components/Leerzustand";

export const dynamic = "force-dynamic";

export const metadata = {
  title: "Mitglied werden – TC Muckensturm",
  description: "Aufnahmeantrag beim TC Muckensturm",
};

/**
 * Mitglied werden.
 *
 * Ohne Anmeldung der Aufnahmeantrag mit Bestätigungsmail (Edge Function
 * mitgliedsantrag, dahinter antrag_beginnen). Die Beitragsarten kommen über
 * antrag_optionen, das auch `anon` aufrufen darf.
 *
 * Angemeldet und noch kein Mitglied: der Antrag aus dem Konto
 * (antrag_aus_konto) für sich selbst, bei Minderjährigen (Geburtsdatum aus
 * mein_profil, wie im öffentlichen Formular) mit der erziehungsberechtigten
 * Person; das Konto selbst kennt kein Alter. Liegt schon ein offener Antrag vor
 * (meine_antraege), steht er da statt des Formulars; es gibt höchstens einen.
 */
export default async function AntragSeite() {
  const angemeldet = await ichHolen();
  const supabase = await createServerSupabase();

  if (!angemeldet?.ich.person) {
    const { data } = await supabase.rpc("antrag_optionen");
    return (
      <AnmeldeBuehne titel="Mitglied werden." unterzeile="Dein Antrag ist unverbindlich." breit karte>
        <p className="anmelde-fusszeile">
          Schon ein Konto? <Link href="/login?weiter=/antrag">Im Konto beantragen</Link>
        </p>
        <p className="antrag-einleitung">
          Bitte fülle alle Felder ohne den Zusatz „freiwillig“ aus. Nach dem Absenden bestätigst du
          deine E-Mail-Adresse. Dann prüft der Vorstand deinen Antrag und meldet sich bei dir.
        </p>
        <Antragsformular optionen={data ?? []} />
      </AnmeldeBuehne>
    );
  }

  const { ich } = angemeldet;
  const [{ data: antraege, error }, profilRes] = await Promise.all([
    supabase.rpc("meine_antraege"),
    supabase.rpc("mein_profil"),
  ]);
  // Ohne Profil wüsste die Seite nicht, ob die Felder zur
  // erziehungsberechtigten Person dazugehören: dann lieber der Fehler.
  const fehler = error ?? profilRes.error;
  const minderjaehrig = !fehler && istMinderjaehrig(meinProfilLesen(profilRes.data).geburtsdatum, berlinDay(new Date()));
  const offen = (antraege ?? []).filter((a) => a.stand === "neu");

  return (
    <div className="konto neu konto-unterseite antrag-konto">
      <header className="unterseite-kopf">
        <h1 className="pagetitle">Mitglied werden</h1>
        <p className="unterzeile">Der Vorstand entscheidet über den Antrag und meldet sich bei dir.</p>
      </header>
      {fehler ? (
        <Fehlerzustand kompakt titel="Die Seite ließ sich nicht laden." text={translateDbError(fehler)} />
      ) : offen.length > 0 ? (
        <section className="gruppen-abschnitt" aria-labelledby="h-antrag">
          <h2 className="gruppen-kopf" id="h-antrag">Dein Antrag</h2>
          <ul className="gruppe">
            {offen.map((a) => {
              const m = beschriftung(ANTRAGSPERSONENSTAND, a.stand);
              return (
                <li key={a.antragsperson_id} className="gruppen-zeile">
                  <span className="titel">{`${a.vorname} ${a.nachname}`.trim()}</span>
                  <span className={`statusmarke ${m.ton}`}>{m.bezeichnung}</span>
                </li>
              );
            })}
          </ul>
          <p className="beschreibung">
            Eingegangen am {new Date(offen[0]!.eingegangen_am).toLocaleDateString("de-DE", { timeZone: "Europe/Berlin", day: "2-digit", month: "2-digit", year: "numeric" })}.
            Solange er offen ist, lässt sich kein weiterer stellen.
          </p>
          {/* meine_antraege nennt nur eigene Anträge; zurückziehen geht, solange nichts entschieden ist (Teil 21, W7). */}
          <AntragZurueckziehen antragId={offen[0]!.antrag_id} />
        </section>
      ) : ich.mitglied ? (
        <Leerzustand text="Du bist bereits Mitglied." aktion={{ href: "/konto", label: "Zum Konto" }} />
      ) : (
        <AntragAusKonto minderjaehrig={minderjaehrig} />
      )}
    </div>
  );
}
