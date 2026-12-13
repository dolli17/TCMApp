import { einzugLesen } from "@tcm/core";
import { createServerSupabase, ichHolen } from "@/lib/supabase/server";

/**
 * Die Bankdatei herunterladen - der einzige Ort, der sie ausliefert.
 *
 * Ein Route Handler und keine signierte URL: die landete in der
 * Browserhistorie und wäre für ihre Laufzeit für jeden nutzbar, der sie hat.
 * Bei einer Datei mit dreihundert IBANs im Klartext ist das kein hinnehmbarer
 * Nebeneffekt.
 *
 * Das Rechteschloss steht hier noch einmal: Route Handler laufen nicht durch
 * app/admin/layout.tsx. Wer das vergisst, hat die Datei ungeschützt im Netz.
 * Maßgeblich bleiben RLS auf dem Bucket sepa und die RPC einzug(), die
 * volle Rechte verlangt.
 *
 * Erzeugt wird die Datei einmal (dateiErzeugen in ../../aktionen.ts) und
 * danach nur noch so ausgeliefert, wie sie abgelegt ist: sie ist ein Beleg.
 */
export async function GET(
  _request: Request,
  { params }: { params: Promise<{ id: string }> },
) {
  const { id } = await params;

  const angemeldet = await ichHolen();
  if (!angemeldet?.ich.volle_rechte) {
    return new Response("Diese Datei ist dem Vorstand und den App Admins vorbehalten.", { status: 403 });
  }

  const supabase = await createServerSupabase();

  const { data, error: einzugFehler } = await supabase.rpc("einzug", { p_id: id });
  const pfad = einzugFehler ? null : einzugLesen(data).datei_pfad;

  if (!pfad) {
    return new Response("Zu diesem Einzug gibt es keine Bankdatei.", { status: 404 });
  }

  const { data: datei, error } = await supabase.storage.from("sepa").download(pfad);

  if (error || !datei) {
    return new Response("Die Datei ließ sich nicht laden.", { status: 500 });
  }

  const name = pfad.split("/").pop() ?? "lastschrift.xml";

  return new Response(await datei.arrayBuffer(), {
    headers: {
      "Content-Type": "application/xml; charset=utf-8",
      "Content-Disposition": `attachment; filename="${name}"`,
      // Eine Datei mit Bankverbindungen gehört in keinen Zwischenspeicher.
      "Cache-Control": "no-store",
    },
  });
}
