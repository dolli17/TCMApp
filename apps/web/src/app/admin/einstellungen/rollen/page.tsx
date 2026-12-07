import Link from "next/link";
import { ROLLEN, translateDbError } from "@tcm/core";
import { createServerSupabase } from "@/lib/supabase/server";
import { EinstellungenKopf } from "@/components/EinstellungenNav";
import { Fehlerzustand } from "@/components/Fehlerzustand";

export const dynamic = "force-dynamic";

/**
 * Wer welche Rolle hat. Vergeben wird eine Rolle beim Mitglied unter „Zugang“,
 * weil sie ohne Login nichts bedeutet und die Datenbank das dort prüft.
 */
export default async function RollenSeite() {
  const supabase = await createServerSupabase();
  const { data, error } = await supabase
    .from("member_roles")
    .select("role, member_id, members(first_name, last_name)");
  if (error) return <Fehlerzustand text={translateDbError(error)} />;

  return (
    <div className="verwaltung einstellungen-seite">
      <EinstellungenKopf titel="Rollen & Zugang" unterzeile="Wer im Verein was verwalten darf. Vergeben wird eine Rolle beim Mitglied unter „Zugang“." />
      {ROLLEN.map((r) => {
        const inhaber = (data ?? [])
          .filter((z) => z.role === r.rolle)
          .map((z) => {
            const m = z.members as unknown as { first_name: string; last_name: string } | null;
            return { id: z.member_id, name: m ? `${m.first_name} ${m.last_name}` : "Unbekannt" };
          })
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
                    <Link className="knopf leise klein" href={`/admin/mitglieder/${i.id}?teil=zugang`}>Zugang</Link>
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
