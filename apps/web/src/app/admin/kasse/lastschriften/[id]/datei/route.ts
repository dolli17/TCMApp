/**
 * Alte Adresse der Bankdatei (TCM-67). Die Umleitung gibt nichts preis:
 * Die Rechteprüfung steht an der neuen Adresse. Das Ziel ist relativ, damit
 * hinter dem Proxy nicht der interne Hostname im Location-Kopf landet.
 */
export async function GET(
  _request: Request,
  { params }: { params: Promise<{ id: string }> },
) {
  const { id } = await params;
  return new Response(null, {
    status: 308,
    headers: { Location: `/admin/finanzen/einzuege/${encodeURIComponent(id)}/datei` },
  });
}
