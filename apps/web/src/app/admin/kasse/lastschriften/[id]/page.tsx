import { redirect } from "next/navigation";

/** Früher `/admin/kasse/lastschriften/[id]`, jetzt `/admin/finanzen/einzuege/[id]` (TCM-67). */
export default async function LaufUmleitung({ params }: { params: Promise<{ id: string }> }) {
  const { id } = await params;
  redirect(`/admin/finanzen/einzuege/${encodeURIComponent(id)}`);
}
