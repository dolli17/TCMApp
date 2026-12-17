import Link from "next/link";
import { AntragZurueckziehen } from "@/components/AntragZurueckziehen";
import { ANTRAGSPERSONENSTAND, beschriftung, translateDbError } from "@tcm/core";
import { AnmeldeBuehne } from "@/components/AnmeldeBuehne";
import { createServerSupabase, ichHolen } from "@/lib/supabase/server";
import { AntragAusKonto, Antragsformular } from "@/components/Antragsformular";
import { Fehlerzustand } from "@/components/Fehlerzustand";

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
 * Angemeldet (etwa als Elternteil oder Zahler ohne Mitgliedschaft) der Antrag
 * aus dem Konto (antrag_aus_konto). Liegt schon ein offener Antrag vor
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
  const { data: antraege, error } = await supabase.rpc("meine_antraege");
  const offen = (antraege ?? []).filter((a) => a.stand === "neu");
  // Kinder, für die man handelt und die noch kein Mitglied sind.
  const kinder = ich.personen
    .filter((p) => p.art === "vertretung" && p.minderjaehrig && !p.mitglied)
    .filter((p) => !offen.some((a) => a.person_id === p.id))
    .map((p) => ({ id: p.id, vorname: p.vorname, nachname: p.nachname }));

  return (
    <div className="konto neu konto-unterseite antrag-konto">
      <header className="unterseite-kopf">
        <h1 className="pagetitle">Mitglied werden</h1>
        <p className="unterzeile">Der Vorstand entscheidet über den Antrag und meldet sich bei dir.</p>
      </header>
      {error ? (
        <Fehlerzustand kompakt titel="Deine Anträge ließen sich nicht laden." text={translateDbError(error)} />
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
            Eingegangen am {new Date(offen[0]!.eingegangen_am).toLocaleDateString("de-DE", { timeZone: "Europe/Berlin" })}.
            Solange er offen ist, lässt sich kein weiterer stellen.
          </p>
          {/* Nur wer den Antrag gestellt hat, kann ihn zurückziehen (Teil 21, W7). */}
          {offen.some((a) => a.ist_antragsteller) && <AntragZurueckziehen antragId={offen[0]!.antrag_id} />}
        </section>
      ) : (
        <AntragAusKonto selbstWaehlbar={!ich.mitglied} kinder={kinder} />
      )}
    </div>
  );
}
