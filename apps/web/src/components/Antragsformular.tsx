"use client";

import { useRouter } from "next/navigation";
import { useState, useTransition, type FormEvent } from "react";
import { berlinDay, formatCents, istMinderjaehrig, type Database } from "@tcm/core";
import { antragAusKontoStellen, antragEinreichen } from "@/app/antrag/aktionen";
import { KapselFeld } from "@/components/KapselFeld";
import { KnopfInhalt } from "@/components/KnopfInhalt";
import { Rueckmeldung } from "@/components/Rueckmeldung";

/** Eine Beitragsart zur Wahl (antrag_optionen, auch ohne Anmeldung lesbar). */
export type FormularOption = Database["public"]["Functions"]["antrag_optionen"]["Returns"][number];

/**
 * Aufnahmeantrag für eine Person (TCM-128).
 *
 * Dieselben Mindestdaten wie beim Anlegen durch den Vorstand, dazu die
 * gewünschte Beitragsart und eine Nachricht. Bei Minderjährigen gehören Name
 * und Zustimmung einer erziehungsberechtigten Person dazu; die E-Mail-Adresse
 * für Rückfragen darf dann die der Eltern sein, eine eigene ist freiwillig.
 * Notfallkontakt, Einwilligungen und das Lastschriftmandat kommen erst nach
 * der Aufnahme im Onboarding. Je länger das Formular, desto mehr Leute brechen
 * ab – und desto mehr Daten liegen bei uns, bevor überhaupt feststeht, ob
 * jemand Mitglied wird.
 */
/**
 * Die Pflichtfelder und was am Feld steht, wenn eines fehlt oder nicht passt.
 * Die Reihenfolge ist die im Formular: der Fokus springt aufs erste. Felder,
 * die das Formular gerade nicht zeigt (die erziehungsberechtigte Person bei
 * Erwachsenen), fallen weg.
 */
const PFLICHT: { name: string; leer: string }[] = [
  { name: "vorname", leer: "Bitte gib deinen Vornamen an." },
  { name: "nachname", leer: "Bitte gib deinen Nachnamen an." },
  { name: "geburtsdatum", leer: "Bitte gib deinen Geburtstag an." },
  { name: "geschlecht", leer: "Bitte wähle eine Angabe." },
  { name: "erziehungsberechtigt_name", leer: "Bitte gib den Namen einer erziehungsberechtigten Person an." },
  { name: "erziehungsberechtigt_zustimmung", leer: "Ohne diese Zustimmung können wir den Antrag nicht annehmen." },
  { name: "email", leer: "Ohne E-Mail-Adresse können wir dir nicht antworten." },
  { name: "mobil", leer: "Bitte gib eine Telefonnummer an." },
  { name: "strasse", leer: "Bitte gib Straße und Hausnummer an." },
  { name: "plz", leer: "Bitte gib deine Postleitzahl an." },
  { name: "ort", leer: "Bitte gib deinen Wohnort an." },
];

function pruefe(form: HTMLFormElement, minderjaehrig: boolean): Record<string, string> {
  const fehler: Record<string, string> = {};
  for (const f of PFLICHT) {
    if (!minderjaehrig && f.name.startsWith("erziehungsberechtigt_")) continue;
    // Bei der Geschlechtswahl ist es eine Gruppe von Radioknöpfen; auch sie hat `value`.
    const feld = form.elements.namedItem(f.name) as HTMLInputElement | HTMLSelectElement | null;
    if (!feld) continue;
    if (feld instanceof RadioNodeList) {
      if (!feld.value) fehler[f.name] = f.leer;
      continue;
    }
    if (feld instanceof HTMLInputElement && feld.type === "checkbox") {
      if (!feld.checked) fehler[f.name] = f.leer;
      continue;
    }
    if (!feld.value.trim()) fehler[f.name] = f.leer;
    else if (f.name === "email" && feld.validity.typeMismatch) {
      fehler[f.name] = "Diese E-Mail-Adresse stimmt nicht – bitte prüfen, etwa name@beispiel.de.";
    } else if (f.name === "geburtsdatum" && feld.validity.rangeOverflow) {
      fehler[f.name] = "Der Geburtstag liegt in der Zukunft – bitte prüfen.";
    }
    // Die eigene Adresse ist freiwillig, aber wenn, dann gültig. Sie steht
    // im Formular direkt unter der für Rückfragen.
    if (minderjaehrig && f.name === "email") {
      const eigene = form.elements.namedItem("eigene_email");
      if (eigene instanceof HTMLInputElement && eigene.value.trim() && eigene.validity.typeMismatch) {
        fehler.eigene_email = "Diese E-Mail-Adresse stimmt nicht – bitte prüfen, etwa name@beispiel.de.";
      }
    }
  }
  return fehler;
}

/** Minderjährig laut Feld Geburtstag, heute in Europe/Berlin. */
function minderjaehrigLaut(form: HTMLFormElement): boolean {
  const feld = form.elements.namedItem("geburtsdatum");
  return feld instanceof HTMLInputElement && istMinderjaehrig(feld.value, berlinDay(new Date()));
}

export function Antragsformular({ optionen }: { optionen: FormularOption[] }) {
  const router = useRouter();
  const [meldung, setMeldung] = useState<{ ok: boolean; text: string } | null>(null);
  const [fehler, setFehler] = useState<Record<string, string>>({});
  const [laeuft, starte] = useTransition();
  // Bei Minderjährigen erscheinen die Felder zur erziehungsberechtigten
  // Person; ob sie nötig sind, entscheidet am Ende die Datenbank.
  const [minderjaehrig, setMinderjaehrig] = useState(false);

  const beitragsarten = optionen;

  // Eigene Prüfung statt der Browserblase (U70): die verschwindet nach zwei
  // Sekunden und nennt nur das erste Feld. Der Fehler steht am Feld, das
  // Eingabefeld verweist per aria-describedby darauf, der Fokus springt hin.
  function absenden(e: FormEvent<HTMLFormElement>) {
    e.preventDefault();
    const form = e.currentTarget;
    // Ohne Eingabe gesetzte Werte (Autofill, Zurück im Browser) lösen kein
    // change aus: Fehlen die Felder zur erziehungsberechtigten Person noch,
    // erscheinen sie jetzt, und es geht nichts ab.
    const jetztMinderjaehrig = minderjaehrigLaut(form);
    if (jetztMinderjaehrig !== minderjaehrig) {
      setMinderjaehrig(jetztMinderjaehrig);
      if (jetztMinderjaehrig) {
        setMeldung({ ok: false, text: "Bitte noch die erziehungsberechtigte Person angeben." });
        return;
      }
    }
    const neu = pruefe(form, jetztMinderjaehrig);
    setFehler(neu);
    // Die Schlüssel stehen in der Reihenfolge des Formulars.
    const erstes = Object.keys(neu)[0];
    if (erstes) {
      const ziel = form.elements.namedItem(erstes);
      ((ziel instanceof RadioNodeList ? ziel[0] : ziel) as HTMLElement | null)?.focus();
      return;
    }
    const fd = new FormData(form);
    setMeldung(null);
    starte(async () => {
      const ergebnis = await antragEinreichen(fd);
      if (ergebnis.ok) {
        router.push("/antrag/danke");
        return;
      }
      setMeldung({ ok: false, text: ergebnis.meldung });
    });
  }

  // Ist ein Fehler einmal angezeigt, verschwindet er, sobald das Feld passt -
  // nicht erst beim nächsten Absenden.
  function nachpruefen(e: FormEvent<HTMLFormElement>) {
    const feld = e.target as HTMLInputElement;
    const name = feld.name;
    if (name === "geburtsdatum") setMinderjaehrig(minderjaehrigLaut(e.currentTarget));
    if (!fehler[name]) return;
    const neu = pruefe(e.currentTarget, minderjaehrig);
    setFehler((alt) => {
      const rest = { ...alt };
      if (neu[name]) rest[name] = neu[name];
      else delete rest[name];
      return rest;
    });
  }

  /** Was jedes Pflichtfeld braucht: Fehlerzustand und Verweis auf Hinweis und Fehler. */
  function pflicht(name: string, hinweis: string | false = false) {
    return {
      name,
      required: true,
      "aria-invalid": fehler[name] ? (true as const) : undefined,
      "aria-describedby": [hinweis, fehler[name] && `antrag-${name}-fehler`].filter(Boolean).join(" ") || undefined,
    };
  }

  function fehlerText(name: string) {
    if (!fehler[name]) return null;
    return (
      <span className="feldfehler" id={`antrag-${name}-fehler`}>
        {fehler[name]}
      </span>
    );
  }

  return (
    <form className="kasten-felder antrag-formular" onSubmit={absenden} onChange={nachpruefen} noValidate>
      {/* Honigtopf: für Menschen unsichtbar, für Programme verlockend. */}
      <div aria-hidden="true" style={{ position: "absolute", left: "-9999px" }}>
        <label>
          Website
          <input name="website" tabIndex={-1} autoComplete="off" />
        </label>
      </div>

      {/* Der Fehler steht neben dem label, nicht darin: sonst wäre er Teil
          des Feldnamens und würde zweimal vorgelesen. */}
      <h2 className="gruppen-kopf">Über dich</h2>
      <div className="formraster">
        <div className="feld halb">
          <label>
            <span>Vorname</span>
            <input placeholder=" " {...pflicht("vorname")} autoComplete="given-name" />
          </label>
          {fehlerText("vorname")}
        </div>
        <div className="feld halb">
          <label>
            <span>Nachname</span>
            <input placeholder=" " {...pflicht("nachname")} autoComplete="family-name" />
          </label>
          {fehlerText("nachname")}
        </div>
        <div className="feld halb">
          <label>
            <span>Geburtstag</span>
            <KapselFeld type="date" {...pflicht("geburtsdatum")} autoComplete="bday" max={berlinDay(new Date())} />
          </label>
          {fehlerText("geburtsdatum")}
        </div>
        {/* Drei Möglichkeiten sind Pillen, kein Auswahlfeld (Entwurf "Antrag") */}
        <div className="feld halb">
          <fieldset
            className="segmente geschlecht"
            aria-invalid={fehler.geschlecht ? true : undefined}
            aria-describedby={fehler.geschlecht ? "antrag-geschlecht-fehler" : undefined}
          >
            <legend>Geschlecht</legend>
            <div className="segment-leiste">
              {([["weiblich", "weiblich"], ["maennlich", "männlich"], ["divers", "divers"]] as const).map(([wert, text]) => (
                <label key={wert} className="segment">
                  <input type="radio" name="geschlecht" value={wert} required />
                  <span>{text}</span>
                </label>
              ))}
            </div>
          </fieldset>
          {fehlerText("geschlecht")}
        </div>
      </div>

      {minderjaehrig && (
        <>
          <h2 className="gruppen-kopf">Erziehungsberechtigte Person</h2>
          <div className="formraster">
            <div className="feld">
              <label>
                <span>Name</span>
                <input placeholder=" " {...pflicht("erziehungsberechtigt_name")} autoComplete="off" />
              </label>
              {fehlerText("erziehungsberechtigt_name")}
            </div>
            <div className="feld">
              <label className="schalter">
                <input
                  type="checkbox"
                  value="ja"
                  {...pflicht("erziehungsberechtigt_zustimmung")}
                />
                <span>Die erziehungsberechtigte Person ist mit dem Antrag einverstanden.</span>
              </label>
              {fehlerText("erziehungsberechtigt_zustimmung")}
            </div>
          </div>
        </>
      )}

      <h2 className="gruppen-kopf">So erreichen wir dich</h2>
      <div className="formraster">
        <div className="feld">
          <label>
            <span>{minderjaehrig ? "E-Mail für Rückfragen" : "E-Mail"}</span>
            <input placeholder=" " type="email" {...pflicht("email", minderjaehrig && "antrag-email-hinweis")} autoComplete="email" />
          </label>
          {minderjaehrig && (
            <span className="feldhinweis" id="antrag-email-hinweis">Gern die Adresse der Eltern. Dorthin geht der Bestätigungslink.</span>
          )}
          {fehlerText("email")}
        </div>
        {minderjaehrig && (
          <div className="feld">
            <label>
              <span>Eigene E-Mail (freiwillig)</span>
              <input
                placeholder=" "
                type="email"
                name="eigene_email"
                autoComplete="off"
                aria-invalid={fehler.eigene_email ? true : undefined}
                aria-describedby={`antrag-eigene_email-hinweis${fehler.eigene_email ? " antrag-eigene_email-fehler" : ""}`}
              />
            </label>
            <span className="feldhinweis" id="antrag-eigene_email-hinweis">Mit eigener Adresse bekommt die Person nach der Aufnahme einen eigenen Zugang zur App.</span>
            {fehlerText("eigene_email")}
          </div>
        )}
        <div className="feld">
          <label>
            <span>Telefon</span>
            <input placeholder=" " type="tel" {...pflicht("mobil")} autoComplete="tel" />
          </label>
          {fehlerText("mobil")}
        </div>
        <div className="feld">
          <label>
            <span>Straße und Hausnummer</span>
            <input placeholder=" " {...pflicht("strasse")} autoComplete="street-address" />
          </label>
          {fehlerText("strasse")}
        </div>
        {/* PLZ und Ort teilen sich eine Zeile, die PLZ schmal - sonst bliebe
            im dreispaltigen Raster eine leere Spalte daneben. */}
        <div className="plz-ort">
          <div className="feld">
            <label>
              <span>PLZ</span>
              <input placeholder=" " {...pflicht("plz")} autoComplete="postal-code" inputMode="numeric" />
            </label>
            {fehlerText("plz")}
          </div>
          <div className="feld">
            <label>
              <span>Ort</span>
              <input placeholder=" " {...pflicht("ort")} autoComplete="address-level2" />
            </label>
            {fehlerText("ort")}
          </div>
        </div>
      </div>

      {beitragsarten.length > 0 && (
        <>
          <h2 className="gruppen-kopf">Mitgliedschaft</h2>
          <div className="formraster">
            <div className="feld">
              <label>
                <span>Beitragsart (freiwillig)</span>
                <select name="gewuenschte_beitragsart_id" defaultValue="" aria-describedby="antrag-beitrag-hinweis">
                  <option value="">Der Vorstand entscheidet</option>
                  {beitragsarten.map((b) => (
                    <option key={b.id} value={b.id}>
                      {b.name}
                      {b.preis_cent !== null ? ` – ${formatCents(b.preis_cent)} im Jahr` : ""}
                    </option>
                  ))}
                </select>
              </label>
              <span className="feldhinweis" id="antrag-beitrag-hinweis">
                Unverbindlich. Was am Ende gilt, klärt der Vorstand mit dir.
              </span>
            </div>
          </div>
        </>
      )}

      <div className="formraster">
        <label>
          <span>Nachricht an den Vorstand (freiwillig)</span>
          <textarea placeholder=" " name="nachricht" rows={3} maxLength={2000} />
        </label>
      </div>

      <p className="beschreibung">
        Nach der Aufnahme richtest du in der App dein Konto und das Lastschriftmandat ein.
      </p>

      {/* Die Meldung steht am Knopf: wer unten absendet, sieht sie sofort. */}
      {meldung && (
        <Rueckmeldung meldung={meldung} rolle="alert" />
      )}

      <button className="knopf haupt gross block" disabled={laeuft}>
        <KnopfInhalt laedt={laeuft} ladetext="Wird gesendet…">Antrag absenden</KnopfInhalt>
      </button>

      <p className="beschreibung" style={{ marginTop: 12 }}>
        Deine Angaben gehen ausschließlich an den Vorstand des TC Muckensturm und dienen der
        Bearbeitung deines Aufnahmeantrags.
      </p>
    </form>
  );
}

/**
 * Antrag aus dem Konto (antrag_aus_konto): wer angemeldet ist, stellt ihn für
 * sich selbst und ohne Bestätigungsmail. Name, Anschrift und Geburtsdatum
 * kennt der Verein schon. Minderjährige nennen die erziehungsberechtigte
 * Person, die zustimmt.
 */
export function AntragAusKonto({ minderjaehrig }: { minderjaehrig: boolean }) {
  const router = useRouter();
  const [nachricht, setNachricht] = useState("");
  const [erziehungsberechtigt, setErziehungsberechtigt] = useState("");
  const [zustimmung, setZustimmung] = useState(false);
  const [meldung, setMeldung] = useState<{ ok: boolean; text: string } | null>(null);
  const [laeuft, starte] = useTransition();

  function absenden(e: FormEvent<HTMLFormElement>) {
    e.preventDefault();
    setMeldung(null);
    starte(async () => {
      const ergebnis = await antragAusKontoStellen({
        nachricht,
        erziehungsberechtigt: minderjaehrig ? { name: erziehungsberechtigt, zustimmung } : null,
      });
      setMeldung({ ok: ergebnis.ok, text: ergebnis.meldung });
      if (ergebnis.ok) router.refresh();
    });
  }

  return (
    <form className="kasten-felder antrag-formular" onSubmit={absenden}>
      {minderjaehrig && (
        <div className="formraster">
          <label>
            <span>Name der erziehungsberechtigten Person</span>
            <input placeholder=" " value={erziehungsberechtigt} onChange={(e) => setErziehungsberechtigt(e.target.value)} required />
          </label>
          <label className="schalter">
            <input type="checkbox" checked={zustimmung} onChange={(e) => setZustimmung(e.target.checked)} />
            <span>Die erziehungsberechtigte Person ist mit dem Antrag einverstanden.</span>
          </label>
        </div>
      )}
      <div className="formraster">
        <label>
          <span>Nachricht an den Vorstand (freiwillig)</span>
          <textarea placeholder=" " rows={3} maxLength={2000} value={nachricht} onChange={(e) => setNachricht(e.target.value)} />
        </label>
      </div>

      {meldung && <Rueckmeldung meldung={meldung} rolle={meldung.ok ? "status" : "alert"} />}

      <button className="knopf haupt gross block" disabled={laeuft}>
        <KnopfInhalt laedt={laeuft} ladetext="Wird gesendet…">Antrag stellen</KnopfInhalt>
      </button>
    </form>
  );
}
