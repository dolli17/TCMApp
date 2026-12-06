import { createServerSupabase, getCurrentMember } from "@/lib/supabase/server";
import { KontoUnterseite } from "@/components/KontoUnterseite";
import { Stammdatenkarte, type Feld } from "@/components/Stammdatenkarte";
import { eigeneDatenSpeichern } from "../aktionen";

export const dynamic = "force-dynamic";

/** Meine Daten - dasselbe Formular wie vorher auf der Konto-Seite. */
export default async function MeineDatenSeite() {
  const supabase = await createServerSupabase();
  const angemeldet = await getCurrentMember();
  const meineId = angemeldet?.member?.id;

  // Die Spalten sind genau die, die der Spalten-Grant änderbar macht.
  const { data: ich } = meineId
    ? await supabase
        .from("members")
        .select("first_name, last_name, title, phone, mobile, street, postcode, city")
        .eq("id", meineId)
        .maybeSingle()
    : { data: null };

  const felder: Feld[] = ich
    ? [
        { name: "first_name", halb: true, label: "Vorname", art: "text", wert: ich.first_name, autoComplete: "given-name" },
        { name: "last_name", halb: true, label: "Nachname", art: "text", wert: ich.last_name, autoComplete: "family-name" },
        { name: "title", label: "Titel", art: "text", wert: ich.title, autoComplete: "honorific-prefix" },
        { name: "phone", label: "Telefon", art: "tel", wert: ich.phone, autoComplete: "home tel" },
        { name: "mobile", label: "Mobil", art: "tel", wert: ich.mobile, autoComplete: "mobile tel" },
        { name: "street", label: "Straße und Hausnummer", art: "text", wert: ich.street, breit: true, autoComplete: "street-address" },
        { name: "postcode", halb: true, label: "PLZ", art: "text", wert: ich.postcode, autoComplete: "postal-code" },
        { name: "city", halb: true, label: "Ort", art: "text", wert: ich.city, autoComplete: "address-level2" },
      ]
    : [];

  return (
    <KontoUnterseite pfad="/konto/daten"
      zuProfil
      titel="Meine Daten"
      text="Adresse und Rufnummern pflegst du selbst. E-Mail und Geburtsdatum ändert der Vorstand – sie hängen am Zugang und an den Beiträgen."
    >
      {ich && (
        <Stammdatenkarte
          titel="Meine Daten"
          ohneTitel
          hauptaktion
          felder={felder}
          aktion={eigeneDatenSpeichern}
        />
      )}
      {angemeldet?.member?.email && (
        <section className="vorstand-feld" aria-labelledby="h-vorstand">
          <h2 id="h-vorstand">Ändert der Vorstand</h2>
          <div className="gesperrt-feld">
            <span>E-Mail</span>
            <b>{angemeldet.member.email}</b>
            <svg viewBox="0 0 24 24" aria-label="gesperrt" role="img"><path d="M7 11V8a5 5 0 0 1 10 0v3M6 11h12v9H6z" fill="none" stroke="currentColor" strokeWidth="1.8" strokeLinejoin="round" /></svg>
          </div>
        </section>
      )}
      <p className="beschreibung">Jede Änderung wird protokolliert und ist für den Vorstand einsehbar.</p>
    </KontoUnterseite>
  );
}
