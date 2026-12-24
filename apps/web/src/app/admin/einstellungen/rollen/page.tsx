import Link from "next/link";
import { ROLLEN, translateDbError } from "@tcm/core";
import { createServerSupabase } from "@/lib/supabase/server";
import { EinstellungenKopf } from "@/components/EinstellungenNav";
import { Fehlerzustand } from "@/components/Fehlerzustand";

export const dynamic = "force-dynamic";

/**
 * Wer welche Rolle hat (Tabelle rollen, Beschreibung aus ROLLEN im Kern).
 * Vergeben und entzogen wird eine Rolle in der Akte der Person, Karte
 * „Rollen“ unter Mitgliedschaft (rolle_setzen): Vorstand und App Admin
 * brauchen einen Zugang, und die Datenbank prüft das dort.
 */
export default async function RollenSeite() {
  const supabase = await createServerSupabase();
  const { data, error } = await supabase
    .from("rollen")
    .select("rolle, person_id, personen!rollen_person_id_fkey(vorname, nachname)");
  if (error) return <Fehlerzustand text={translateDbError(error)} />;

  return (
    <div className="verwaltung einstellungen-seite">
      <EinstellungenKopf titel="Rollen & Zugang" unterzeile="Wer im Verein was verwalten darf. Vergeben wird eine Rolle bei der Person unter „Rollen“." />
      {ROLLEN.map((r) => {
        const inhaber = (data ?? [])
          .filter((z) => z.rolle === r.rolle)
          .map((z) => ({
            id: z.person_id,
            name: z.personen ? `${z.personen.vorname} ${z.personen.nachname}` : "Unbekannt",
          }))
          .sort((a, b) => a.name.localeCompare(b.name, "de"));
        return (
          <section key={r.rolle} className="einstellungen-karte" aria-label={r.label}>
            <header>
              <h2>{r.label}</h2>
              <p className="unterzeile">{r.beschreibung}</p>
            </header>
            {inhaber.length === 0 ? (
              <p className="leer">Niemand hat diese Rolle.</p>
            ) : (
              <ul className="rollen-liste">
                {inhaber.map((i) => (
                  <li key={i.id}>
                    <span className="avatar klein" aria-hidden="true">{i.name.split(" ").map((t) => t[0]).slice(0, 2).join("")}</span>
                    <span className="name">{i.name}</span>
                    <Link className="knopf leise klein" href={`/admin/mitglieder/${i.id}?teil=mitgliedschaft#rollen`}>Rollen</Link>
                  </li>
                ))}
              </ul>
            )}
          </section>
        );
      })}
    </div>
  );
}
