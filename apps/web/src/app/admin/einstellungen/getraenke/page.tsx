import Link from "next/link";
import { EinstellungsSeite } from "@/components/EinstellungsSeite";

export const dynamic = "force-dynamic";

export default function GetraenkeEinstellungen() {
  return (
    <EinstellungsSeite
      titel="Getränke"
      unterzeile="Regeln für die Strichliste. Abgerechnet wird je Monat in den Finanzen."
      gruppen={[{ praefix: "drinks", titel: "Strichliste", text: "Storno-Fenster und Mindestbetrag für den Einzug." }]}
      vorher={<p className="einstellungen-verweis"><Link href="/admin/getraenke">Zu den Getränkemonaten</Link> – Karte, Preise und Abrechnung.</p>}
    />
  );
}
