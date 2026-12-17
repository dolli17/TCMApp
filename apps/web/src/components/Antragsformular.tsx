"use client";

import { useRouter } from "next/navigation";
import { useEffect, useRef, useState, useTransition, type FormEvent } from "react";
import { berlinDay, formatCents, type Database } from "@tcm/core";
import { antragAusKontoStellen, antragEinreichen } from "@/app/antrag/aktionen";
import { KapselFeld } from "@/components/KapselFeld";
import { KnopfInhalt } from "@/components/KnopfInhalt";
import { Leerzustand } from "@/components/Leerzustand";
import { Rueckmeldung } from "@/components/Rueckmeldung";

/** Eine Beitragsart zur Wahl (antrag_optionen, auch ohne Anmeldung lesbar). */
export type FormularOption = Database["public"]["Functions"]["antrag_optionen"]["Returns"][number];

/**
 * Aufnahmeantrag.
 *
 * Dieselben Mindestdaten wie beim Anlegen durch den Vorstand, dazu die
 * gewünschte Beitragsart und eine Nachricht. Erziehungsberechtigte,
 * Notfallkontakt, Einwilligungen und das Lastschriftmandat kommen erst nach
 * der Aufnahme im Onboarding. Je länger das Formular, desto mehr Leute brechen
 * ab – und desto mehr Daten liegen bei uns, bevor überhaupt feststeht, ob
 * jemand Mitglied wird.
 */
/**
 * Die Pflichtfelder und was am Feld steht, wenn eines fehlt oder nicht passt.
 * Die Reihenfolge ist die im Formular: der Fokus springt aufs erste.
 */
const PFLICHT: { name: string; leer: string }[] = [
  { name: "vorname", leer: "Bitte gib deinen Vornamen an." },
  { name: "nachname", leer: "Bitte gib deinen Nachnamen an." },
  { name: "geburtsdatum", leer: "Bitte gib deinen Geburtstag an." },
  { name: "geschlecht", leer: "Bitte wähle eine Angabe." },
  { name: "email", leer: "Ohne E-Mail-Adresse können wir dir nicht antworten." },
  { name: "mobil", leer: "Bitte gib eine Telefonnummer an." },
  { name: "strasse", leer: "Bitte gib Straße und Hausnummer an." },
  { name: "plz", leer: "Bitte gib deine Postleitzahl an." },
  { name: "ort", leer: "Bitte gib deinen Wohnort an." },
];

function pruefe(form: HTMLFormElement): Record<string, string> {
  const fehler: Record<string, string> = {};
  for (const f of PFLICHT) {
    // Bei der Geschlechtswahl ist es eine Gruppe von Radioknöpfen; auch sie hat `value`.
    const feld = form.elements.namedItem(f.name) as HTMLInputElement | HTMLSelectElement | null;
    if (!feld) continue;
    if (feld instanceof RadioNodeList) {
      if (!feld.value) fehler[f.name] = f.leer;
      continue;
    }
    if (!feld.value.trim()) fehler[f.name] = f.leer;
    else if (f.name === "email" && feld.validity.typeMismatch) {
      fehler[f.name] = "Diese E-Mail-Adresse stimmt nicht – bitte prüfen, etwa name@beispiel.de.";
    } else if (f.name === "geburtsdatum" && feld.validity.rangeOverflow) {
      fehler[f.name] = "Der Geburtstag liegt in der Zukunft – bitte prüfen.";
    }
  }
  return fehler;
}

export function Antragsformular({ optionen }: { optionen: FormularOption[] }) {
  const router = useRouter();
  const [meldung, setMeldung] = useState<{ ok: boolean; text: string } | null>(null);
  const [fehler, setFehler] = useState<Record<string, string>>({});
  const [laeuft, starte] = useTransition();

  const beitragsarten = optionen;

  // Eigene Prüfung statt der Browserblase (U70): die verschwindet nach zwei
  // Sekunden und nennt nur das erste Feld. Der Fehler steht am Feld, das
  // Eingabefeld verweist per aria-describedby darauf, der Fokus springt hin.
  function absenden(e: FormEvent<HTMLFormElement>) {
    e.preventDefault();
    const form = e.currentTarget;
    const neu = pruefe(form);
    setFehler(neu);
    const erstes = PFLICHT.find((f) => neu[f.name]);
    if (erstes) {
      const ziel = form.elements.namedItem(erstes.name);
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
    const name = (e.target as HTMLInputElement).name;
    if (!fehler[name]) return;
    const neu = pruefe(e.currentTarget);
    setFehler((alt) => {
      const rest = { ...alt };
      if (neu[name]) rest[name] = neu[name];
      else delete rest[name];
      return rest;
    });
  }

  /** Was jedes Pflichtfeld braucht: Fehlerzustand und Verweis auf den Text. */
  function pflicht(name: string) {
    return {
      name,
      required: true,
      "aria-invalid": fehler[name] ? (true as const) : undefined,
      "aria-describedby": fehler[name] ? `antrag-${name}-fehler` : undefined,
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
            <input {...pflicht("vorname")} autoComplete="given-name" />
          </label>
          {fehlerText("vorname")}
        </div>
        <div className="feld halb">
          <label>
            <span>Nachname</span>
            <input {...pflicht("nachname")} autoComplete="family-name" />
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

      <h2 className="gruppen-kopf">So erreichen wir dich</h2>
      <div className="formraster">
        <div className="feld">
          <label>
            <span>E-Mail</span>
            <input type="email" {...pflicht("email")} autoComplete="email" />
          </label>
          {fehlerText("email")}
        </div>
        <div className="feld">
          <label>
            <span>Telefon</span>
            <input type="tel" {...pflicht("mobil")} autoComplete="tel" />
          </label>
          {fehlerText("mobil")}
        </div>
        <div className="feld">
          <label>
            <span>Straße und Hausnummer</span>
            <input {...pflicht("strasse")} autoComplete="street-address" />
          </label>
          {fehlerText("strasse")}
        </div>
        {/* PLZ und Ort teilen sich eine Zeile, die PLZ schmal - sonst bliebe
            im dreispaltigen Raster eine leere Spalte daneben. */}
        <div className="plz-ort">
          <div className="feld">
            <label>
              <span>PLZ</span>
              <input {...pflicht("plz")} autoComplete="postal-code" inputMode="numeric" />
            </label>
            {fehlerText("plz")}
          </div>
          <div className="feld">
            <label>
              <span>Ort</span>
              <input {...pflicht("ort")} autoComplete="address-level2" />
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
          <textarea name="nachricht" rows={3} maxLength={2000} />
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

/** Ein vertretenes Kind, das noch kein Mitglied ist (aus ich().personen). */
export interface AntragKind {
  id: string;
  vorname: string;
  nachname: string;
}

type NeuesKind = { vorname: string; nachname: string; geburtsdatum: string; geschlecht: string };

const LEERES_KIND: NeuesKind = { vorname: "", nachname: "", geburtsdatum: "", geschlecht: "" };

/**
 * Antrag aus dem Konto (antrag_aus_konto): wer angemeldet ist, stellt ihn
 * ohne Bestätigungsmail. Name, Anschrift und Geburtsdatum kennt der Verein
 * schon; gewählt wird nur, wer Mitglied werden soll. „Ich werde Mitglied“
 * steht nur da, solange man es nicht schon ist; dazu die vertretenen Kinder
 * und weitere Kinder, die noch nicht in der App sind.
 */
export function AntragAusKonto({ selbstWaehlbar, kinder }: { selbstWaehlbar: boolean; kinder: AntragKind[] }) {
  const router = useRouter();
  const [ich, setIch] = useState(selbstWaehlbar);
  const [gewaehlt, setGewaehlt] = useState<string[]>([]);
  const [neue, setNeue] = useState<NeuesKind[]>([]);
  const [nachricht, setNachricht] = useState("");
  const [meldung, setMeldung] = useState<{ ok: boolean; text: string } | null>(null);
  const [laeuft, starte] = useTransition();

  function absenden(e: FormEvent<HTMLFormElement>) {
    e.preventDefault();
    setMeldung(null);
    starte(async () => {
      const ergebnis = await antragAusKontoStellen({ ich, kinder: gewaehlt, neue, nachricht });
      setMeldung({ ok: ergebnis.ok, text: ergebnis.meldung });
      if (ergebnis.ok) router.refresh();
    });
  }

  function kindAendern(i: number, feld: keyof NeuesKind, wert: string) {
    setNeue(neue.map((k, j) => (j === i ? { ...k, [feld]: wert } : k)));
  }

  const vorher = useRef(neue.length);
  const vorname = useRef<HTMLInputElement>(null);
  const hinzufuegen = useRef<HTMLButtonElement>(null);
  useEffect(() => {
    if (neue.length > vorher.current) vorname.current?.focus();
    if (neue.length < vorher.current) hinzufuegen.current?.focus();
    vorher.current = neue.length;
  }, [neue.length]);

  const auswahl = selbstWaehlbar || kinder.length > 0;
  function kindHinzufuegen() {
    setMeldung(null);
    setNeue([...neue, LEERES_KIND]);
  }

  if (!auswahl && neue.length === 0) {
    return (
      <Leerzustand
        text="Du bist bereits Mitglied. Hier kannst du die Mitgliedschaft für dein Kind beantragen."
        knopf={<button type="button" className="knopf haupt" ref={hinzufuegen} onClick={kindHinzufuegen}>Kind hinzufügen</button>}
      />
    );
  }

  return (
    <form className="kasten-felder antrag-formular" onSubmit={absenden}>
      {auswahl && (
        <>
          <h2 className="gruppen-kopf">Wer wird Mitglied?</h2>
          <div className="formraster">
            {selbstWaehlbar && (
              <label className="schalter">
                <input type="checkbox" role="switch" className="schalter-feld" checked={ich} onChange={(e) => setIch(e.target.checked)} />
                <span>Ich werde Mitglied</span>
              </label>
            )}
            {kinder.map((k) => (
              <label key={k.id} className="schalter">
                <input
                  type="checkbox"
                  role="switch"
                  className="schalter-feld"
                  checked={gewaehlt.includes(k.id)}
                  onChange={(e) => setGewaehlt(e.target.checked ? [...gewaehlt, k.id] : gewaehlt.filter((g) => g !== k.id))}
                />
                <span>{`${k.vorname} ${k.nachname}`.trim()}</span>
              </label>
            ))}
          </div>
        </>
      )}

      {neue.map((k, i) => (
        <fieldset key={i} className="formraster">
          <legend className="gruppen-kopf">Kind {i + 1}</legend>
          <label className="halb">
            <span>Vorname</span>
            <input ref={i === neue.length - 1 ? vorname : undefined} required value={k.vorname} onChange={(e) => kindAendern(i, "vorname", e.target.value)} />
          </label>
          <label className="halb">
            <span>Nachname</span>
            <input required value={k.nachname} onChange={(e) => kindAendern(i, "nachname", e.target.value)} />
          </label>
          <label className="halb">
            <span>Geburtstag</span>
            <KapselFeld type="date" required max={berlinDay(new Date())} value={k.geburtsdatum} onChange={(e) => kindAendern(i, "geburtsdatum", e.target.value)} />
          </label>
          <fieldset className="segmente geschlecht halb">
            <legend>Geschlecht</legend>
            <div className="segment-leiste">
              {([["weiblich", "weiblich"], ["maennlich", "männlich"], ["divers", "divers"]] as const).map(([wert, text]) => (
                <label key={wert} className="segment">
                  <input type="radio" name={`geschlecht-${i}`} value={wert} checked={k.geschlecht === wert} onChange={() => kindAendern(i, "geschlecht", wert)} />
                  <span>{text}</span>
                </label>
              ))}
            </div>
          </fieldset>
          <button type="button" className="knopf leise" onClick={() => setNeue(neue.filter((_, j) => j !== i))}>
            Entfernen
          </button>
        </fieldset>
      ))}

      <button type="button" className="knopf leise" ref={hinzufuegen} onClick={kindHinzufuegen}>
        {kinder.length + neue.length > 0 ? "Weiteres Kind hinzufügen" : "Kind hinzufügen"}
      </button>

      <div className="formraster">
        <label>
          <span>Nachricht an den Vorstand (freiwillig)</span>
          <textarea rows={3} maxLength={2000} value={nachricht} onChange={(e) => setNachricht(e.target.value)} />
        </label>
      </div>

      {meldung && <Rueckmeldung meldung={meldung} rolle={meldung.ok ? "status" : "alert"} />}

      <button className="knopf haupt gross block" disabled={laeuft}>
        <KnopfInhalt laedt={laeuft} ladetext="Wird gesendet…">Antrag stellen</KnopfInhalt>
      </button>
    </form>
  );
}
