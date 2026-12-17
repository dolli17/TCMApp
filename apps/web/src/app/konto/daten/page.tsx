import { meinProfilLesen, translateDbError } from "@tcm/core";
import { handelnAbgelehntBehandeln, kontoBasis, supabaseFuerPerson } from "@/lib/person";
import { Fehlerzustand } from "@/components/Fehlerzustand";
import { KontoUnterseite } from "@/components/KontoUnterseite";
import { Stammdatenkarte, type Feld } from "@/components/Stammdatenkarte";
import { eigeneDatenSpeichern } from "../aktionen";

export const dynamic = "force-dynamic";

/** Meine Daten (mein_profil, gespeichert über person_aendern), für die gewählte Person. */
export default async function MeineDatenSeite() {
  const supabase = await supabaseFuerPerson();
  const { data, error } = await supabase.rpc("mein_profil");
  await handelnAbgelehntBehandeln(error);
  const ich = error ? null : meinProfilLesen(data);

  const titel = (await kontoBasis()) === "/konto" ? "Meine Daten" : "Daten";

  const felder: Feld[] = ich
    ? [
        { name: "vorname", halb: true, label: "Vorname", art: "text", wert: ich.vorname, autoComplete: "given-name" },
        { name: "nachname", halb: true, label: "Nachname", art: "text", wert: ich.nachname, autoComplete: "family-name" },
        { name: "titel", label: "Titel", art: "text", wert: ich.titel, autoComplete: "honorific-prefix" },
        { name: "telefon", halb: true, label: "Telefon", art: "tel", wert: ich.telefon, autoComplete: "home tel" },
        { name: "mobil", halb: true, label: "Mobil", art: "tel", wert: ich.mobil, autoComplete: "mobile tel" },
        { name: "strasse", label: "Straße und Hausnummer", art: "text", wert: ich.strasse, breit: true, autoComplete: "street-address" },
        { name: "plz", halb: true, label: "PLZ", art: "text", wert: ich.plz, autoComplete: "postal-code" },
        { name: "ort", halb: true, label: "Ort", art: "text", wert: ich.ort, autoComplete: "address-level2" },
      ]
    : [];

  return (
    <KontoUnterseite pfad="/konto/daten"
      zuProfil
      titel={titel}
      text="E-Mail und Geburtsdatum ändert der Vorstand – sie hängen am Zugang und an den Beiträgen."
    >
      {error && <Fehlerzustand kompakt titel="Die Daten ließen sich nicht laden." text={translateDbError(error)} />}
      {ich && (
        <Stammdatenkarte
          titel={titel}
          ohneTitel
          hauptaktion
          felder={felder}
          aktion={eigeneDatenSpeichern}
        />
      )}
      {ich?.email && (
        <section className="vorstand-feld" aria-labelledby="h-vorstand">
          <h2 id="h-vorstand">Ändert der Vorstand</h2>
          <div className="gesperrt-feld">
            <span>E-Mail</span>
            <b>{ich.email}</b>
            <svg viewBox="0 0 24 24" aria-label="gesperrt" role="img"><path d="M7 11V8a5 5 0 0 1 10 0v3M6 11h12v9H6z" fill="none" stroke="currentColor" strokeWidth="1.8" strokeLinejoin="round" /></svg>
          </div>
        </section>
      )}
      <p className="beschreibung">Jede Änderung wird protokolliert und ist für den Vorstand einsehbar.</p>
    </KontoUnterseite>
  );
}
