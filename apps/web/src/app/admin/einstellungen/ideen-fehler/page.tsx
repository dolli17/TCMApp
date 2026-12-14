import Link from "next/link";
import { translateDbError, type Rueckmeldungsart } from "@tcm/core";
import { createServerSupabase } from "@/lib/supabase/server";
import { EinstellungenKopf } from "@/components/EinstellungenNav";
import { Fehlerzustand } from "@/components/Fehlerzustand";
import { Leerzustand } from "@/components/Leerzustand";
import { RueckmeldungenTabelle, type RueckmeldungZeile } from "@/components/RueckmeldungenTabelle";

export const dynamic = "force-dynamic";

const ANSICHTEN: { wert: Rueckmeldungsart | null; label: string }[] = [
  { wert: null, label: "Alle" },
  { wert: "idee", label: "Ideen" },
  { wert: "fehler", label: "Fehler" },
];

/**
 * Ideen & Fehler (TCM-101): alles, was Mitglieder vorschlagen und melden, mit
 * Namen, Herzen, Plattform und Version. Wie das Protokoll nur mit vollen
 * Rechten (das Layout der Verwaltung, die RPC prüft selbst). Die Ansicht
 * steht in der Adresse; geladen wird einmal alles, damit die Zahlen an den
 * Ansichten stimmen.
 */
export default async function IdeenFehlerSeite({ searchParams }: { searchParams: Promise<{ art?: string }> }) {
  const roh = (await searchParams).art;
  const art: Rueckmeldungsart | null = roh === "idee" || roh === "fehler" ? roh : null;

  const supabase = await createServerSupabase();
  const { data, error } = await supabase.rpc("rueckmeldungen_uebersicht", {});
  const alle = (data ?? []) as RueckmeldungZeile[];
  const zeilen = art ? alle.filter((z) => z.art === art) : alle;

  return (
    <div className="verwaltung einstellungen-seite ideen-fehler">
      <EinstellungenKopf
        titel="Ideen & Fehler"
        unterzeile="Was Mitglieder vorschlagen und melden. Fehler sieht nur die Verwaltung."
      />

      {error ? (
        <Fehlerzustand text={translateDbError(error)} />
      ) : (
        <>
          <nav className="ansichten" aria-label="Ansichten">
            {ANSICHTEN.map((a) => (
              <Link
                key={a.label}
                href={a.wert ? `/admin/einstellungen/ideen-fehler?art=${a.wert}` : "/admin/einstellungen/ideen-fehler"}
                aria-current={a.wert === art ? "true" : undefined}
              >
                {a.label}
                <span className="zahl tnum">{a.wert ? alle.filter((z) => z.art === a.wert).length : alle.length}</span>
              </Link>
            ))}
          </nav>

          {zeilen.length === 0 ? (
            <Leerzustand
              text={art === "idee" ? "Noch keine Ideen." : art === "fehler" ? "Keine Fehler gemeldet." : "Noch nichts vorgeschlagen oder gemeldet."}
            />
          ) : (
            <RueckmeldungenTabelle zeilen={zeilen} />
          )}
        </>
      )}
    </div>
  );
}
