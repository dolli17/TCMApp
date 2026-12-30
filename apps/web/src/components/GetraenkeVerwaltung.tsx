"use client";

import { useRef, useState, useTransition } from "react";
import { formatCents, GETRAENKEKATEGORIE, parseAmountToCents, type Database } from "@tcm/core";
import {
  geplantenPreisEntfernen, getraenkSpeichern, getraenkUmschalten, getraenkeSortieren,
  preisSetzen,
} from "@/app/admin/getraenke/aktionen";
import { FensterKnopf } from "@/components/FensterKnopf";
import { HinweisFeld } from "@/components/HinweisFeld";
import { Gruppenkopf, Listenzeile } from "@/components/Listenzeile";
import { SperrGrund } from "@/components/SperrGrund";
import { KapselFeld } from "./KapselFeld";
import { Rueckmeldung, toast, toastWeg, useMeldung, type Meldung } from "@/components/Rueckmeldung";
import { KnopfInhalt } from "@/components/KnopfInhalt";
import { weitergegangen } from "@/instrumentation-client";
import { useAbschluss } from "@/lib/abschluss";
import { istAlt, mitNeuemStand, neuLaden, useNachladen, useStand } from "@/lib/finanzen";

/**
 * Zeile von getraenke_uebersicht(). Ohne Preis (noch keiner gültig) sind
 * preis_cent und preis_ab leer, ohne geplante Änderung die naechster_*-Felder.
 */
type Uebersicht = Database["public"]["Functions"]["getraenke_uebersicht"]["Returns"][number];
export type GetraenkZeile = Omit<
  Uebersicht, "beschreibung" | "preis_cent" | "preis_ab" | "naechster_preis_cent" | "naechster_preis_ab"
> & {
  beschreibung: string | null;
  preis_cent: number | null;
  preis_ab: string | null;
  naechster_preis_cent: number | null;
  naechster_preis_ab: string | null;
};

type Kategorie = GetraenkZeile["kategorie"];

/** Die Wörter der Kategorien aus dem Kern (GETRAENKEKATEGORIE). */
const ART_TEXT: Record<Kategorie, string> = {
  getraenk: GETRAENKEKATEGORIE.getraenk.bezeichnung,
  speise: GETRAENKEKATEGORIE.speise.bezeichnung,
  sonstiges: GETRAENKEKATEGORIE.sonstiges.bezeichnung,
};

const DATUM = new Intl.DateTimeFormat("de-DE");

const LEER = {
  id: null as string | null,
  name: "",
  beschreibung: "",
  art: "getraenk" as Kategorie,
  preis: "",
};

/**
 * Eingetippter Eurobetrag in Cent.
 *
 * `parseAmountToCents` wirft bei allem, was kein Betrag ist – bei Geld wird
 * nicht stillschweigend gerundet. Hier wird der Wurf in eine Meldung
 * übersetzt, statt die Oberfläche mit einem Fehler stehen zu lassen.
 */
function inCents(eingabe: string): number | null {
  try {
    return parseAmountToCents(eingabe);
  } catch {
    return null;
  }
}

const KEIN_BETRAG = { ok: false, meldung: "Das ist kein gültiger Betrag, z. B. 2,50." };

/**
 * Die Karte an der Theke.
 *
 * Zwei Karten untereinander, wie bei den Plätzen: oben die Liste mit ihrem
 * Formular, darunter die Preisänderung. Getrennt, weil eine Preisänderung
 * etwas anderes ist als eine Namensänderung — sie legt eine neue Zeile in der
 * Historie an und lässt alle bisherigen Buchungen unberührt. Das soll man
 * sehen, nicht nebenbei in einem Feld erledigen.
 */
export function GetraenkeVerwaltung({ getraenke }: { getraenke: GetraenkZeile[] }) {
  const [meldung, setMeldung] = useState<{ ok: boolean; text: string } | null>(null);
  const [laeuft, starte] = useTransition();

  function melde(e: { ok: boolean; meldung: string }) {
    setMeldung({ ok: e.ok, text: e.meldung });
  }

  return (
    <>
      {meldung && (
        <Rueckmeldung bleibt meldung={meldung} />
      )}

      <Kartenliste getraenke={getraenke} laeuft={laeuft} starte={starte} melde={melde} />
    </>
  );
}

type Starter = (f: () => void | Promise<void>) => void;
type Melder = (e: { ok: boolean; meldung: string }) => void;

function Kartenliste({
  getraenke, laeuft, starte, melde,
}: { getraenke: GetraenkZeile[]; laeuft: boolean; starte: Starter; melde: Melder }) {
  const [gewaehlt, setGewaehlt] = useState<GetraenkZeile | null>(null);
  const abschluss = useAbschluss("Getränkekarte");
  useStand(getraenke);
  useNachladen().current = !!gewaehlt && !!abschluss.meldung; // wer mit offenem Blatt weggeht, schließt es nicht
  function schliessen() {
    setGewaehlt(null);
    // Auch nach einem Fehler kann es gespeichert sein. Bis der neue Stand da ist, geht kein Blatt mehr auf.
    if (abschluss.laeuft || abschluss.meldung) abschluss.starte(neuLaden);
    abschluss.setMeldung(null); // gelesen: Auf der nächsten Seite käme der Grund sonst noch einmal
  }

  function verschieben(index: number, richtung: -1 | 1) {
    const neu = [...getraenke];
    const ziel = index + richtung;
    if (ziel < 0 || ziel >= neu.length) return;
    [neu[index], neu[ziel]] = [neu[ziel]!, neu[index]!];
    starte(async () => melde(await getraenkeSortieren(neu.map((g) => g.id))));
  }

  const index = gewaehlt ? getraenke.findIndex((g) => g.id === gewaehlt.id) : -1;
  // Nach dem Speichern kommt die Karte neu vom Server: das Blatt zeigt den frischen Stand.
  const aktuell = gewaehlt ? (getraenke[index] ?? gewaehlt) : null;

  return (
    <section className="liste-abschnitt" aria-labelledby="h-getraenkekarte">
      <Gruppenkopf titel="Getränkekarte" id="h-getraenkekarte" />
      <p className="unterzeile">
        Was an der Theke angeboten wird, in der Reihenfolge, in der es dort erscheint. Ein
        stillgelegtes Getränk verschwindet aus der Karte; seine bisherigen Buchungen bleiben.
      </p>

      <ul className="liste-gruppe" aria-label="Getränke">
        {getraenke.map((g) => (
          <li key={g.id}>
            <Listenzeile
              titel={g.name}
              kontext={[
                g.beschreibung,
                ART_TEXT[g.kategorie],
                `${g.entnahmen} Entnahmen`,
                g.naechster_preis_cent !== null && g.naechster_preis_ab !== null
                  ? `${formatCents(g.naechster_preis_cent)} ab ${DATUM.format(new Date(g.naechster_preis_ab))}`
                  : null,
              ].filter(Boolean).join(" · ")}
              neben={
                <span className="neben">
                  <span className="betrag tnum">{g.preis_cent === null ? "—" : formatCents(g.preis_cent)}</span>
                  {!g.aktiv && <span className="statusmarke">stillgelegt</span>}
                </span>
              }
              onClick={() => { if (!istAlt()) setGewaehlt(g); }}
              gesperrt={abschluss.laeuft}
            />
          </li>
        ))}
      </ul>

      {/* Bearbeiten, Reihenfolge und Stilllegen stehen im Blatt (Regel 4) */}
      {gewaehlt && (
        <FensterKnopf titel={gewaehlt.name} unterzeile="Getränk bearbeiten" offen onSchliessen={schliessen}>
          <GetraenkFormular key={gewaehlt.id} vorhanden={gewaehlt} aendern={{ ...abschluss, onFertig: () => setGewaehlt(null) }} />
          {aktuell && <PreisImBlatt getraenk={aktuell} />}
          <div className="liste-gruppe">
            <Listenzeile
              titel="Weiter nach oben"
              pfeil={false}
              onClick={laeuft || index <= 0 ? undefined : () => verschieben(index, -1)}
            />
            <Listenzeile
              titel="Weiter nach unten"
              pfeil={false}
              onClick={laeuft || index >= getraenke.length - 1 ? undefined : () => verschieben(index, 1)}
            />
            <Listenzeile
              titel={gewaehlt.aktiv ? "Stilllegen" : "Wieder anbieten"}
              gefahr={gewaehlt.aktiv}
              pfeil={false}
              onClick={laeuft ? undefined : () =>
                starte(async () => {
                  melde(await getraenkUmschalten(gewaehlt.id, !gewaehlt.aktiv));
                  schliessen();
                })
              }
            />
          </div>
        </FensterKnopf>
      )}
    </section>
  );
}

/** Das Ergebnis als Toast, wenn das Blatt „Getränk anlegen“ schon zu war oder jemand weiterging. Er geht mit dem nächsten. */
let gezeigt = 0;

/**
 * Ein Getränk anlegen oder umbenennen - im Blatt, mit eigener Rückmeldung.
 * Ohne Preis taucht ein neues Getränk in der Karte gar nicht auf, deshalb
 * bleibt der Knopf bis dahin gesperrt.
 */
export function GetraenkFormular({
  vorhanden,
  aendern,
}: {
  vorhanden?: GetraenkZeile;
  /** Zu `vorhanden`: Nach dem Haken geht das Blatt zu. Beim Anlegen bleibt es offen, leer für das nächste Getränk. */
  aendern?: ReturnType<typeof useAbschluss> & { onFertig: () => void };
}) {
  const [form, setForm] = useState(
    vorhanden
      ? { id: vorhanden.id, name: vorhanden.name, beschreibung: vorhanden.beschreibung ?? "", art: vorhanden.kategorie, preis: "" }
      : LEER,
  );
  const [angelegt, setAngelegt] = useState<Meldung | null>(null);
  const [legtAn, starte] = useTransition();
  const knopf = useRef<HTMLButtonElement>(null);
  function melde(m: Meldung, weg = false) {
    toastWeg(gezeigt);
    if (!weg && knopf.current?.closest("dialog[open]")) setAngelegt(m); // zu ist es schon, bevor React es abbaut
    else gezeigt = toast(m);
  }
  const { meldung, laeuft } = aendern ?? { meldung: angelegt, laeuft: legtAn };
  const neu = form.id === null;
  // Auch nach einem Fehler kann es angelegt sein. Neu lädt die Karte erst, wenn das Blatt zu ist: Scheiterte das, wären die Eingaben weg.
  useNachladen().current = legtAn || angelegt?.ok === false;

  function speichern() {
    const preis = form.preis.trim() === "" ? null : inCents(form.preis);
    if (form.preis.trim() !== "" && preis === null) {
      melde({ ok: false, text: KEIN_BETRAG.meldung });
      return;
    }
    const senden = async () => {
      const e = await mitNeuemStand(
        getraenkSpeichern({ id: form.id, name: form.name, beschreibung: form.beschreibung, art: form.art, preisCents: preis }),
        neu ? "Sieh zuerst in der Getränkekarte nach, ob es schon angelegt ist." : "Deine Änderung ist vielleicht schon gespeichert. Ein zweiter Versuch schadet nicht.",
        false, async () => {}, // neu lädt es, wenn das Blatt zugeht
      );
      return { ...e, meldung: `${form.name.trim()}: ${e.meldung}` };
    };
    if (aendern) return aendern.abschicken(senden, aendern.onFertig);
    const vorher = weitergegangen;
    starte(async () => {
      const e = await senden();
      melde({ ok: e.ok, text: e.meldung, amKnopf: e.ok }, weitergegangen > vorher);
      if (e.ok) setForm((jetzt) => (jetzt === form ? LEER : jetzt)); // derweil getippt: schon das nächste
    });
  }

  return (
    <>
      {meldung && (
        <Rueckmeldung bleibt meldung={meldung} />
      )}
      <div className="formraster">
        <label>
          <span>Name</span>
          <input
            placeholder=" "
            type="text"
            value={form.name}
            onChange={(e) => setForm({ ...form, name: e.target.value })}
          />
        </label>
        <label>
          <span>Art</span>
          <select
            value={form.art}
            onChange={(e) =>
              setForm({ ...form, art: e.target.value as Kategorie })
            }
          >
            <option value="getraenk">{ART_TEXT.getraenk}</option>
            <option value="speise">{ART_TEXT.speise}</option>
            <option value="sonstiges">{ART_TEXT.sonstiges}</option>
          </select>
        </label>
        {neu && (
          <label>
            <span>Preis in €</span>
            <input
              type="text"
              inputMode="decimal"
              value={form.preis}
              placeholder=" "
              onChange={(e) => setForm({ ...form, preis: e.target.value })}
            />
          </label>
        )}
        <HinweisFeld className="breit" name="Beschreibung" hinweis="z. B. 0,5 Liter">
          {(angaben) => (
            <input
              {...angaben}
              type="text"
              value={form.beschreibung}
              onChange={(e) => setForm({ ...form, beschreibung: e.target.value })}
            />
          )}
        </HinweisFeld>
      </div>
      {neu && (
        <p className="mit">
          Ein neues Getränk braucht einen Preis – ohne ihn taucht es in der Karte gar nicht auf.
        </p>
      )}
      <button
        ref={knopf}
        type="button"
        className="knopf haupt block gross"
        disabled={laeuft || form.name.trim() === "" || (neu && form.preis.trim() === "")}
        onClick={speichern}
      >
        <KnopfInhalt laedt={laeuft} erfolg={meldung} verdeckt={melde} ladetext={neu ? "Wird angelegt…" : "Wird gespeichert…"}>
          {neu ? "Getränk anlegen" : "Änderungen speichern"}
        </KnopfInhalt>
      </button>
      {!laeuft && (
        <SperrGrund
          grund={form.name.trim() === "" ? "Erst einen Namen eingeben." : neu && form.preis.trim() === "" ? "Erst einen Preis eingeben." : null}
        />
      )}
    </>
  );
}

/**
 * Der Preis eines Getränks, im Blatt des Getränks: neuen Preis setzen und
 * eine geplante Änderung zurücknehmen.
 *
 * „Gültig ab" kann in der Zukunft liegen: die Preishistorie kennt kein
 * Enddatum, ein späterer Eintrag löst den früheren von selbst ab. Damit lässt
 * sich eine Erhöhung zum Monatsersten heute schon eintragen.
 */
function PreisImBlatt({ getraenk: g }: { getraenk: GetraenkZeile }) {
  const heute = new Intl.DateTimeFormat("sv-SE", { timeZone: "Europe/Berlin" }).format(new Date());
  const [preis, setPreis] = useState("");
  const [ab, setAb] = useState(heute);
  const [meldung, setMeldung] = useMeldung();
  const [laeuft, starte] = useTransition();
  const geplant = g.naechster_preis_cent !== null && g.naechster_preis_ab !== null;

  return (
    <section className="getraenk-preis" aria-labelledby={`h-preis-${g.id}`}>
      <h3 id={`h-preis-${g.id}`}>Preis</h3>
      <p className="getraenk-preis-jetzt">
        <span>Aktuell</span>
        <b className="tnum">{g.preis_cent === null ? "—" : formatCents(g.preis_cent)}</b>
      </p>
      <div className="formraster">
        <label className="halb">
          <span>Neuer Preis in €</span>
          <input type="text" inputMode="decimal" value={preis} placeholder=" " onChange={(e) => setPreis(e.target.value)} />
        </label>
        <label className="halb">
          <span>Gültig ab</span>
          <KapselFeld type="date" min={heute} value={ab} onChange={(e) => setAb(e.target.value)} />
        </label>
      </div>
      <p className="mit">
        Bereits gebuchte Getränke behalten ihren Preis – er wird beim Buchen festgehalten.
      </p>
      {geplant && (
        <div className="getraenk-preis-geplant">
          <span>
            Geplant: <b className="tnum">{formatCents(g.naechster_preis_cent!)}</b> ab {DATUM.format(new Date(g.naechster_preis_ab!))}
          </span>
          <button data-laden
            type="button"
            className="knopf leise klein"
            disabled={laeuft}
            onClick={() =>
              starte(async () => {
                const e = await geplantenPreisEntfernen(g.id, g.naechster_preis_ab!);
                setMeldung({ ok: e.ok, text: e.meldung });
              })
            }
          >
            Zurücknehmen
          </button>
        </div>
      )}
      {meldung && <Rueckmeldung bleibt meldung={meldung} />}
      <button
        type="button"
        className="knopf haupt block gross"
        disabled={laeuft || preis.trim() === ""}
        onClick={() => {
          const cents = inCents(preis);
          if (cents === null) {
            setMeldung({ ok: false, text: KEIN_BETRAG.meldung });
            return;
          }
          starte(async () => {
            const e = await preisSetzen({ itemId: g.id, preisCents: cents, gueltigAb: ab });
            setMeldung({ ok: e.ok, text: e.meldung, amKnopf: e.ok && !e.mehr });
            if (e.ok) setPreis((jetzt) => (jetzt === preis ? "" : jetzt)); // derweil getippt: schon der nächste
          });
        }}
      >
        <KnopfInhalt laedt={laeuft} ladetext="Wird gesetzt…" erfolg={meldung} verdeckt={setMeldung}>Preis setzen</KnopfInhalt>
      </button>
    </section>
  );
}
