import { EINSTELLUNGS_UNTERSEITEN, einstellungenDerUnterseite, translateDbError } from "@tcm/core";
import { createServerSupabase } from "@/lib/supabase/server";
import { VerwaltungsKopf } from "@/components/VerwaltungsKopf";
import { Fehlerzustand } from "@/components/Fehlerzustand";
import { Gruppenkopf, Listenzeile } from "@/components/Listenzeile";

export const dynamic = "force-dynamic";

interface Zeile {
  href: string;
  titel: string;
  kontext?: string;
}

function unterseite(slug: string): Zeile {
  const s = EINSTELLUNGS_UNTERSEITEN.find((u) => u.slug === slug)!;
  return { href: `/admin/einstellungen/${s.slug}`, titel: s.titel, kontext: s.text };
}

/**
 * Einstellungen: alles, was man einmal einrichtet (TCM-72, docs/begriffe.md).
 *
 * Ein abgesetzter Bereich der Verwaltung, nur Zeilen mit Pfeil. Was schon
 * einen Ort hat (Finanzen › Regeln, Plätze, Getränke), verlinkt vorerst
 * dorthin; die Inhalte ziehen in eigenen Tickets um (TCM-73 bis TCM-75).
 * Die Werte selbst stehen auf Unterseiten mit je einem Formular.
 */
export default async function EinstellungenSeite() {
  const supabase = await createServerSupabase();
  const { data, error } = await supabase.from("settings").select("key, value").order("key");

  if (error) {
    return <Fehlerzustand text={translateDbError(error)} />;
  }

  const alle = data ?? [];
  const vereinsname = alle.find((e) => e.key === "sepa.creditor_name")?.value;
  const weitere = einstellungenDerUnterseite("weitere", alle);
  // Fehlt der Name, bleibt die Zeile weg (TCM-72).
  const mitName = einstellungenDerUnterseite("verein", alle).length > 0;

  const gruppen: { titel: string; zeilen: Zeile[] }[] = [
    {
      titel: "Verein",
      zeilen: [
        ...(mitName
          ? [{
              ...unterseite("verein"),
              kontext: typeof vereinsname === "string" && vereinsname.trim() ? vereinsname : unterseite("verein").kontext,
            }]
          : []),
        {
          href: "/admin/einstellungen/rollen",
          titel: "Rollen und Rechte",
          kontext: "Vorstand, App Admin, Platzwart und Mitglied",
        },
        unterseite("datenschutz"),
        { ...unterseite("benachrichtigungen"), kontext: "Was zusätzlich per E-Mail oder Push geht" },
      ],
    },
    {
      titel: "Finanzen",
      zeilen: [
        { href: "/admin/finanzen?abschnitt=arten", titel: "Beitragsarten", kontext: "Was ein Mitglied im Jahr zahlt" },
        {
          href: "/admin/finanzen?abschnitt=regeln",
          titel: "Regeln",
          kontext: "Fälligkeit, Gläubiger-ID, IBAN und Bankdatei",
        },
        unterseite("arbeitsdienst"),
      ],
    },
    {
      titel: "Plätze",
      zeilen: [
        {
          href: "/admin/plaetze",
          titel: "Plätze und Buchungsregeln",
          kontext: "Plätze, Öffnungszeiten, Buchungsarten und Regeln",
        },
      ],
    },
    {
      titel: "Getränke",
      zeilen: [{ href: "/admin/getraenke", titel: "Getränkekarte", kontext: "Getränke, Preise und Mindestbetrag" }],
    },
    {
      titel: "Mitglieder",
      zeilen: [
        {
          href: "/admin/einstellungen/merkmale",
          titel: "Merkmale",
          kontext: "Was der Verein am Mitglied festhält",
        },
      ],
    },
    {
      titel: "Nachvollziehen",
      zeilen: [
        { href: "/admin/einstellungen/protokoll", titel: "Protokoll", kontext: "Wer wann was geändert hat" },
      ],
    },
    // Nur, wenn etwas ohne festen Ort angekommen ist.
    ...(weitere.length > 0
      ? [{ titel: "Weitere", zeilen: [{ ...unterseite("weitere"), kontext: `${weitere.length} ohne festen Ort` }] }]
      : []),
  ];

  return (
    <div className="verwaltung">
      <VerwaltungsKopf titel="Einstellungen" unterzeile="Was man einmal einrichtet. Änderungen wirken sofort für alle." />

      {gruppen.map((g, i) => (
        <section key={g.titel} className="liste-abschnitt" aria-labelledby={`h-einstellungen-${i}`}>
          <Gruppenkopf titel={g.titel} id={`h-einstellungen-${i}`} />
          <ul className="liste-gruppe" aria-label={g.titel}>
            {g.zeilen.map((z) => (
              <li key={z.href}>
                <Listenzeile href={z.href} titel={z.titel} kontext={z.kontext} />
              </li>
            ))}
          </ul>
        </section>
      ))}
    </div>
  );
}
