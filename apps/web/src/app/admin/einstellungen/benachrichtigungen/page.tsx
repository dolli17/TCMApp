import { EinstellungsSeite } from "@/components/EinstellungsSeite";

export const dynamic = "force-dynamic";

export default function BenachrichtigungenSeite() {
  return (
    <EinstellungsSeite
      titel="Benachrichtigungen"
      unterzeile="In der App erscheint jede Benachrichtigung. Hier steht, welche zusätzlich per E-Mail oder als Push gehen."
      gruppen={[{ praefix: "notifications", titel: "E-Mail und Push", text: "Je Ereignis, ob es zusätzlich verschickt wird." }]}
    />
  );
}
