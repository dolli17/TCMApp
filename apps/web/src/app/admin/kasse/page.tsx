import { redirect } from "next/navigation";

/**
 * Die Kasse heißt jetzt „Finanzen“ (TCM-67). Alte Lesezeichen und Links
 * landen dort; `?abschnitt=` und alle übrigen Parameter gehen mit, die
 * Finanzen übersetzen alte Abschnitte selbst (etwa `lastschriften` →
 * `einzuege`). Einen Anker behält der Browser bei der Umleitung bei.
 */
export default async function KasseUmleitung({
  searchParams,
}: {
  searchParams: Promise<Record<string, string | string[] | undefined>>;
}) {
  redirect(`/admin/finanzen${suchteil(await searchParams)}`);
}

function suchteil(parameter: Record<string, string | string[] | undefined>): string {
  const ziel = new URLSearchParams();
  for (const [k, v] of Object.entries(parameter)) {
    for (const w of Array.isArray(v) ? v : v === undefined ? [] : [v]) ziel.append(k, w);
  }
  const suche = ziel.toString();
  return suche ? `?${suche}` : "";
}
