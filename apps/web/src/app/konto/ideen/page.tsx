import Link from "next/link";
import { redirect } from "next/navigation";
import { IDEEN_SORTIERUNGEN, translateDbError, type IdeenSortierung } from "@tcm/core";
import { createServerSupabase, ichHolen } from "@/lib/supabase/server";
import { Fehlerzustand } from "@/components/Fehlerzustand";
import { IdeenListe, type Idee } from "@/components/IdeenListe";
import { Leerzustand } from "@/components/Leerzustand";
import { RueckmeldungBlatt } from "@/components/RueckmeldungBlatt";
import { ZurueckKnopf } from "@/components/ZurueckKnopf";

export const dynamic = "force-dynamic";

/**
 * Ideen (TCM-101, docs/begriffe.md „Ideen & Fehler“): die Vorschläge aller
 * Mitglieder ohne Namen, sortiert nach „Beliebt“ oder „Neu“ (Wahl in der
 * Adresse), je Idee eine Karte mit Herz-Kapsel. Nur im eigenen Konto: Es
 * stimmt immer die angemeldete Person ab, nie ein Kind (ideen() liest den
 * Kopf x-tcm-person nicht).
 */
export default async function IdeenSeite({ searchParams }: { searchParams: Promise<{ sortierung?: string }> }) {
  const angemeldet = await ichHolen();
  if (!angemeldet) redirect("/login");
  const roh = (await searchParams).sortierung;
  const sortierung: IdeenSortierung = IDEEN_SORTIERUNGEN.includes(roh as IdeenSortierung) ? (roh as IdeenSortierung) : "beliebt";

  const supabase = await createServerSupabase();
  const { data, error } = await supabase.rpc("ideen", { p_sortierung: sortierung });
  const ideen = (data ?? []) as Idee[];

  return (
    // Eigener Kopf statt KontoUnterseite: deren Kopf weicht am Rechner den
    // Reitern des Kontos, „Ideen“ ist aber keiner davon.
    <div className="konto-unterseite neu ideen-seite">
      <header className="unterseite-kopf">
        <div className="titel-mit-zurueck">
          <ZurueckKnopf href="/konto" label="Zurück zum Konto" />
          <h1 className="pagetitle">Ideen</h1>
        </div>
        <p className="unterzeile">Alle Mitglieder sehen die Ideen ohne Namen. Nur die Verwaltung sieht deinen Namen.</p>
      </header>
      <div className="ideen">
        <nav className="segtoggle plan-segmente ideen-sortierung" aria-label="Sortierung">
          <Link href="/konto/ideen" aria-current={sortierung === "beliebt" ? "page" : undefined}>Beliebt</Link>
          <Link href="/konto/ideen?sortierung=neu" aria-current={sortierung === "neu" ? "page" : undefined}>Neu</Link>
        </nav>
        {/* Im Leerzustand steht die Handlung dort, nicht zweimal. */}
        {(error || ideen.length > 0) && (
          <div className="ideen-aktion">
            <RueckmeldungBlatt start="idee" als="knopf" />
          </div>
        )}
        {error ? (
          <Fehlerzustand kompakt titel="Die Ideen ließen sich nicht laden." text={translateDbError(error)} />
        ) : ideen.length === 0 ? (
          <Leerzustand
            text="Noch hat niemand eine Idee vorgeschlagen. Mach den Anfang."
            knopf={<RueckmeldungBlatt start="idee" als="leise" />}
          />
        ) : (
          <IdeenListe key={sortierung} ideen={ideen} />
        )}
      </div>
    </div>
  );
}
