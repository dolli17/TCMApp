import { redirect } from "next/navigation";

/** Früher `/admin/kasse/einzug`, jetzt unter den Einzügen der Finanzen (TCM-67). */
export default async function EinzugUmleitung({
  searchParams,
}: {
  searchParams: Promise<Record<string, string | string[] | undefined>>;
}) {
  const ziel = new URLSearchParams();
  for (const [k, v] of Object.entries(await searchParams)) {
    for (const w of Array.isArray(v) ? v : v === undefined ? [] : [v]) ziel.append(k, w);
  }
  const suche = ziel.toString();
  redirect(`/admin/finanzen/einzuege/neu${suche ? `?${suche}` : ""}`);
}
