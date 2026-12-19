import { EinstellungsSeite } from "@/components/EinstellungsSeite";

export const dynamic = "force-dynamic";

export default function AllgemeinSeite() {
  return (
    <EinstellungsSeite
      titel="Allgemein"
      unterzeile="Werte, die man einmal einrichtet. Änderungen wirken sofort – auch für alle anderen."
      gruppen={[
        { id: "antrag", text: "Wann abgelehnte und als Spam markierte Anträge gelöscht werden." },
        { id: "konto", text: "Wann an ein ungenutztes Konto erinnert wird." },
        { id: "schluessel", text: "Was für einen Schlüssel zum Clubheim als Pfand fällig wird." },
        { id: "protokoll", text: "Wie lange das Protokoll aufbewahrt wird." },
      ]}
      sonstige
    />
  );
}
