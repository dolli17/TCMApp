import { EinstellungsSeite } from "@/components/EinstellungsSeite";

export const dynamic = "force-dynamic";

export default function AllgemeinSeite() {
  return (
    <EinstellungsSeite
      titel="Allgemein"
      unterzeile="Werte, die man einmal einrichtet. Änderungen wirken sofort – auch für alle anderen."
      gruppen={[{ praefix: "privacy", titel: "Datenschutz", text: "Wie lange Protokolle aufbewahrt werden." }]}
      sonstige
    />
  );
}
