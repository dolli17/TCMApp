import Link from "next/link";
import {
  CHARGE_KINDS, forderungenUebersichtLesen, isoPlusTage, translateDbError, type Forderungsart,
} from "@tcm/core";
import { createServerSupabase } from "@/lib/supabase/server";
import { EinzugVorbereiten, type ArtZeile } from "@/components/EinzugVorbereiten";
import { VerwaltungsKopf } from "@/components/VerwaltungsKopf";
import { einstellungenLaden, einstellungText, einstellungZahl, GLAEUBIGER_PFLICHT, glaeubigerHinweis } from "@/lib/einstellungen";

export const dynamic = "force-dynamic";

function heuteInBerlin(): string {
  return new Intl.DateTimeFormat("sv-SE", { timeZone: "Europe/Berlin" }).format(new Date());
}

/** Vorgabe von einzug.vorlauf_tage, falls die Einstellung fehlt. */
const VORLAUF_TAGE = 14;

/**
 * Einen Einzug vorbereiten: Arten wählen, Abbuchungstag festlegen,
 * ankündigen - der Einzug entsteht dabei mit je einer Lastschrift je Person
 * (einzug_vorschau, einzug_vorbereiten).
 *
 * `?art=getraenke` (auch mehrfach) wählt Arten vor, etwa aus den
 * Getränkemonaten oder einer Veranstaltung.
 */
export default async function EinzugVorbereitenSeite({
  searchParams,
}: {
  searchParams: Promise<{ art?: string | string[] }>;
}) {
  const { art } = await searchParams;
  const supabase = await createServerSupabase();

  const [offenRes, rueckRes, tagRes, einstellungRes] = await Promise.all([
    supabase.rpc("forderungen_uebersicht", { p_filter: { stand: "offen", grenze: 5000 } }),
    supabase.rpc("forderungen_uebersicht", { p_filter: { stand: "ruecklaeufer", grenze: 5000 } }),
    supabase.rpc("naechster_einzugstag"),
    einstellungenLaden(supabase, ["sepa", "einzug"]),
  ]);

  const ladefehler = offenRes.error ?? rueckRes.error ?? tagRes.error ?? einstellungRes.error;
  const einstellungen = einstellungRes.zeilen;
  const vorlauf = einstellungZahl(einstellungen, "einzug.vorlauf_tage", VORLAUF_TAGE);
  const heute = heuteInBerlin();
  const frueheste = isoPlusTage(heute, vorlauf);
  const vorschlag = typeof tagRes.data === "string" ? tagRes.data : frueheste;
  const fehlend = GLAEUBIGER_PFLICHT.filter((p) => einstellungText(einstellungen, p.schluessel) === "");

  // Was je Art einziehbar ist: offen und Rückläufer mit der Folge „Erneut“.
  const einziehbar = ladefehler
    ? []
    : [...forderungenUebersichtLesen(offenRes.data), ...forderungenUebersichtLesen(rueckRes.data)];
  const arten: ArtZeile[] = CHARGE_KINDS.map((k) => {
    const z = einziehbar.filter((f) => f.art === k);
    return { art: k, anzahl: z.length, personen: new Set(z.map((f) => f.person_id)).size, summe_cent: z.reduce((s, f) => s + f.betrag_cent, 0) };
  }).filter((a) => a.anzahl > 0);
  const vorgewaehlt = (Array.isArray(art) ? art : art ? [art] : [])
    .filter((k): k is Forderungsart => arten.some((a) => a.art === k));

  return (
    <div className="verwaltung einzug-vorbereiten">
      <VerwaltungsKopf
        titel="Einzug vorbereiten"
        zurueck={{ href: "/admin/finanzen?abschnitt=einzuege", text: "Einzüge" }}
        unterzeile="Wähle aus, was eingezogen wird, und lege den Abbuchungstag fest. Mit einem Klick bekommt jede Person ihre Ankündigung, und der Einzug ist angelegt."
      />

      {/* Mit dem Weg direkt zu den Einstellungen (U50) */}
      {fehlend.length > 0 && (
        <div className={`hinweis ${fehlend.some((f) => f.schon_zum_ankuendigen) ? "fehler" : "gold"}`}>
          {/* Ein Satz: Ohne eigenen Block würde der Link zur zweiten Spalte des Hinweises. */}
          <div>
            {glaeubigerHinweis(fehlend)}{" "}
            <Link href="/admin/einstellungen/lastschrift">Jetzt eintragen</Link>
          </div>
        </div>
      )}
      {ladefehler && <div className="hinweis fehler">Die Forderungen ließen sich nicht laden. {translateDbError(ladefehler)}</div>}

      <EinzugVorbereiten
        fehlt={!!ladefehler}
        arten={arten}
        vorgewaehlt={vorgewaehlt}
        vorschlag={vorschlag}
        frueheste={frueheste}
        vorlaufTage={vorlauf}
      />
    </div>
  );
}
