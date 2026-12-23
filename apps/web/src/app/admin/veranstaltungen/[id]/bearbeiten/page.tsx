import { ansicht, veranstaltungsLink, type Ansicht } from "../../ansicht";
import { notFound } from "next/navigation";
import { centsZuPreisText, isoZuBerlinLokal, stundenText, type VerwaltungEvent } from "@tcm/core";
import { createServerSupabase } from "@/lib/supabase/server";
import { VerwaltungsKopf } from "@/components/VerwaltungsKopf";
import { VeranstaltungsFormular } from "@/components/VeranstaltungsFormular";

export const dynamic = "force-dynamic";

export default async function VeranstaltungBearbeitenSeite({ params, searchParams }: {
  params: Promise<{ id: string }>;
  searchParams: Promise<Ansicht>;
}) {
  const { id } = await params;
  const filter = ansicht(await searchParams);
  const detail = veranstaltungsLink(filter, id);
  const supabase = await createServerSupabase();
  const { data } = await supabase.rpc("veranstaltungen_uebersicht").eq("id", id).maybeSingle();
  if (!data) notFound();
  const e: VerwaltungEvent = data;

  return (
    <div className="verwaltung veranstaltung-bearbeiten">
      <VerwaltungsKopf
        titel={`${e.titel} bearbeiten`}
        zurueck={{ href: detail, text: e.titel }}
      />
      {e.stand === "abgesagt" ? (
        <div className="hinweis fehler">Eine abgesagte Veranstaltung lässt sich nicht mehr bearbeiten.</div>
      ) : (
        <VeranstaltungsFormular
          id={id}
          detail={detail}
          entwurf={e.stand === "entwurf"}
          angemeldet={e.personen}
          // Jede Anmeldung zählt, auch wartend oder abgemeldet (eventFormularPruefen).
          bisher={{ art: e.art, hat_anmeldungen: e.anmeldungen + e.warteliste + e.abgemeldet > 0 }}
          anfang={{
            kind: e.art,
            title: e.titel,
            description: e.beschreibung ?? "",
            location: e.ort ?? "",
            start: isoZuBerlinLokal(e.beginn),
            ende: isoZuBerlinLokal(e.ende),
            anmeldung: e.mit_anmeldung,
            schluss: isoZuBerlinLokal(e.anmeldeschluss),
            plaetze: e.plaetze != null ? String(e.plaetze) : "",
            begleitung: e.begleitpersonen_erlaubt,
            gebuehr: Boolean(e.gebuehr_cent),
            preis: centsZuPreisText(e.gebuehr_cent),
            stunden: e.stunden != null ? stundenText(e.stunden) : "",
          }}
        />
      )}
    </div>
  );
}
