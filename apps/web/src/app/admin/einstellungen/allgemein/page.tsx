import { EinstellungsSeite } from "@/components/EinstellungsSeite";

export const dynamic = "force-dynamic";

export default function AllgemeinSeite() {
  return (
    <EinstellungsSeite
      titel="Allgemein"
      unterzeile="Werte, die man einmal einrichtet. Änderungen wirken sofort – auch für alle anderen."
      gruppen={[
        { id: "minderjaehrige", text: "Was Kinder und Jugendliche in der App selbst tun dürfen." },
        { id: "antrag", text: "Wie viele Personen ein Antrag umfassen darf und wann alte Anträge gelöscht werden." },
        { id: "konto", text: "Wann an ein ungenutztes Konto erinnert wird." },
        { id: "schluessel", text: "Was für einen Schlüssel zum Clubheim als Pfand fällig wird." },
        { id: "protokoll", text: "Wie lange das Protokoll aufbewahrt wird." },
      ]}
      sonstige
    />
  );
}
