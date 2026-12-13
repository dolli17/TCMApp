import { teilnehmerCsv } from "@tcm/core";
import { createServerSupabase, ichHolen } from "@/lib/supabase/server";

/**
 * Die Teilnehmerliste als CSV. Das Recht prüft veranstaltung_teilnehmer selbst:
 * ausser dem Vorstand bekommt niemand Namen.
 *
 * Das Rollenschloss steht trotzdem hier noch einmal: Route Handler laufen
 * nicht durch app/admin/layout.tsx (wie bei der Lastschriftdatei).
 */
export async function GET(_req: Request, { params }: { params: Promise<{ id: string }> }) {
  const { id } = await params;

  const angemeldet = await ichHolen();
  if (!angemeldet?.ich.volle_rechte) {
    return new Response("Diese Liste ist dem Vorstand und den App Admins vorbehalten.", { status: 403 });
  }

  const supabase = await createServerSupabase();

  const [teilnehmerRes, eventRes] = await Promise.all([
    supabase.rpc("veranstaltung_teilnehmer", { p_veranstaltung: id }),
    supabase.rpc("veranstaltungen_uebersicht").select("titel, beginn").eq("id", id).maybeSingle(),
  ]);
  if (teilnehmerRes.error || !eventRes.data) {
    return new Response("Nicht gefunden.", { status: 404 });
  }

  const csv = teilnehmerCsv(teilnehmerRes.data ?? []);
  const tag = eventRes.data.beginn.slice(0, 10);
  const name = `${eventRes.data.titel}-${tag}`.replace(/[^\p{L}\p{N}-]+/gu, "-");

  return new Response(csv, {
    headers: {
      "Content-Type": "text/csv; charset=utf-8",
      "Content-Disposition": `attachment; filename="teilnehmer.csv"; filename*=UTF-8''${encodeURIComponent(name)}.csv`,
      "Cache-Control": "no-store",
    },
  });
}
