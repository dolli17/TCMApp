import type { EventKind } from "@tcm/core";

export type Ansicht = { reiter?: string; art?: string };
export type Reiter = "kommend" | "entwuerfe" | "vergangen" | "abgesagt";
export const REITER: { wert: Reiter; label: string }[] = [
  { wert: "kommend", label: "Kommend" },
  { wert: "entwuerfe", label: "Entwürfe" },
  { wert: "vergangen", label: "Vergangen" },
  { wert: "abgesagt", label: "Abgesagt" },
];
export const ARTEN: { wert: EventKind | ""; label: string }[] = [
  { wert: "", label: "Alle Arten" },
  { wert: "fest", label: "Feste" },
  { wert: "termin", label: "Termine" },
  { wert: "arbeitseinsatz", label: "Arbeitsdienst" },
];

export function ansicht(p: Ansicht) {
  const reiter = REITER.find((r) => r.wert === p.reiter)?.wert ?? "kommend";
  const art = ARTEN.find((a) => a.wert === p.art)?.wert ?? "";
  return { reiter, art };
}

/** Dieselbe gefilterte Liste nach dem Öffnen oder Bearbeiten eines Termins. */
export function veranstaltungsLink({ reiter, art }: ReturnType<typeof ansicht>, id?: string, bearbeiten = false) {
  const q = new URLSearchParams();
  if (reiter !== "kommend") q.set("reiter", reiter);
  if (art) q.set("art", art);
  const pfad = id ? `/${id}${bearbeiten ? "/bearbeiten" : ""}` : "";
  return `/admin/veranstaltungen${pfad}${q.size ? `?${q}` : ""}`;
}
