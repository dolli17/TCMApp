import { createServerSupabase } from "@/lib/supabase/server";
import { FensterKnopf } from "@/components/FensterKnopf";
import { Listenzeile } from "@/components/Listenzeile";
import { EinstellungenKopf } from "@/components/EinstellungenNav";
import { MerkmalsFormular, type MerkmalsDefinition } from "@/components/MerkmalsFormular";
import { translateDbError } from "@tcm/core";
import { Fehlerzustand } from "@/components/Fehlerzustand";
import { Leerzustand } from "@/components/Leerzustand";

export const dynamic = "force-dynamic";

const ART_TEXT: Record<string, string> = {
  liste: "Auswahl",
  ja_nein: "Ja/Nein",
  text: "Freitext",
  datum: "Datum",
  zahl: "Zahl",
};

export default async function MerkmaleSeite({
  searchParams,
}: {
  searchParams: Promise<{ bearbeiten?: string }>;
}) {
  const { bearbeiten } = await searchParams;
  // Das Rollenschloss steht im Layout - siehe app/admin/layout.tsx. Es gibt
  // keine RPC, die alle Merkmalsarten mit Optionen und Zahl der Werte liefert
  // (merkmale_verwaltung gilt je Person); die Verwaltung liest die Tabellen.

  const supabase = await createServerSupabase();

  const [typenRes, optionenRes, werteRes] = await Promise.all([
    supabase
      .from("merkmalsarten")
      .select("id, code, name, beschreibung, wertart, mehrfach, selbst_aenderbar, einwilligung, aktiv, reihenfolge")
      .order("reihenfolge")
      .order("name"),
    supabase
      .from("merkmalsoptionen")
      .select("merkmalsart_id, wert, bezeichnung, reihenfolge")
      .eq("aktiv", true)
      .order("reihenfolge"),
    supabase.from("merkmale").select("merkmalsart_id"),
  ]);

  if (typenRes.error) {
    return <Fehlerzustand text={translateDbError(typenRes.error)} />;
  }

  const zaehler = new Map<string, number>();
  for (const w of werteRes.data ?? []) {
    zaehler.set(w.merkmalsart_id, (zaehler.get(w.merkmalsart_id) ?? 0) + 1);
  }

  const merkmale: MerkmalsDefinition[] = (typenRes.data ?? []).map((t) => ({
    ...t,
    optionen: (optionenRes.data ?? [])
      .filter((o) => o.merkmalsart_id === t.id)
      .map((o) => ({ wert: o.wert, bezeichnung: o.bezeichnung })),
    anzahl_werte: zaehler.get(t.id) ?? 0,
  }));

  const inBearbeitung = merkmale.find((m) => m.code === bearbeiten);

  return (
    <div className="verwaltung einstellungen-seite">
      <EinstellungenKopf
        titel="Mitgliederfelder"
        unterzeile="Was der Verein zusätzlich am Mitglied festhält: Einwilligungen, Ehrungen, eigene Kennzeichnungen"
      >
        <FensterKnopf titel="Merkmal anlegen" knopf="Merkmal anlegen" breit>
          <MerkmalsFormular key="neu" />
        </FensterKnopf>
      </EinstellungenKopf>

      {merkmale.length === 0 ? (
        <Leerzustand text="Noch keine Merkmale angelegt. Das erste legst du oben über „Merkmal anlegen“ an." />
      ) : (
        <ul className="liste-gruppe" aria-label="Merkmale">
          {merkmale.map((m) => (
            <li key={m.id}>
              <Listenzeile
                href={`/admin/einstellungen/mitgliederfelder?bearbeiten=${m.code}`}
                titel={m.name}
                // Der Code steht im Bearbeiten-Fenster; in der Liste genügt der Name (U49).
                kontext={[
                  `${ART_TEXT[m.wertart] ?? m.wertart}${m.mehrfach ? ", mehrfach" : ""}`,
                  m.selbst_aenderbar ? "Mitglied selbst" : "Vorstand",
                  m.einwilligung ? "Einwilligung" : null,
                  m.aktiv ? null : "stillgelegt",
                ].filter(Boolean).join(" · ")}
                hinweis={`${m.anzahl_werte} vergeben`}
              />
            </li>
          ))}
        </ul>
      )}

      {inBearbeitung && (
        // Der Schlüssel im key baut das Formular beim Wechsel neu auf.
        <FensterKnopf
          key={inBearbeitung.code}
          titel="Merkmal bearbeiten"
          offen
          zurueck="/admin/einstellungen/mitgliederfelder"
          breit
        >
          <MerkmalsFormular vorhanden={inBearbeitung} />
        </FensterKnopf>
      )}
    </div>
  );
}
