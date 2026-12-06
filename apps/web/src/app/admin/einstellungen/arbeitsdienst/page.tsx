import Link from "next/link";
import { EinstellungsSeite } from "@/components/EinstellungsSeite";

export const dynamic = "force-dynamic";

export default function ArbeitsdienstEinstellungen() {
  return (
    <EinstellungsSeite
      titel="Arbeitsdienst"
      unterzeile="Stundensatz für die Abrechnung. Das Soll je Beitragsart steht beim Arbeitsdienst."
      gruppen={[{ praefix: "work_duty", titel: "Abrechnung", text: "Was eine fehlende Stunde am Jahresende kostet." }]}
      vorher={<p className="einstellungen-verweis"><Link href="/admin/arbeitsdienst">Zum Arbeitsdienst</Link> – Stunden eintragen, Soll je Beitragsart, Jahr abrechnen.</p>}
    />
  );
}
