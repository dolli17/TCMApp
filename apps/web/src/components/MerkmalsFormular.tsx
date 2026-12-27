"use client";

import { useRouter } from "next/navigation";
import { useState, useTransition } from "react";
import type { Database } from "@tcm/core";
import { merkmalLoeschen, merkmalSpeichern } from "@/app/admin/einstellungen/mitgliederfelder/aktionen";
import { HinweisFeld } from "@/components/HinweisFeld";
import { KnopfInhalt } from "@/components/KnopfInhalt";
import { Rueckmeldung, type Meldung } from "@/components/Rueckmeldung";

/** Eine Zeile von merkmalsarten mit ihren aktiven Optionen und der Zahl der Werte. */
export type MerkmalsDefinition = Pick<
  Database["public"]["Tables"]["merkmalsarten"]["Row"],
  "id" | "code" | "name" | "beschreibung" | "wertart" | "mehrfach" | "selbst_aenderbar" | "einwilligung" | "aktiv" | "reihenfolge"
> & {
  optionen: { wert: string; bezeichnung: string }[];
  anzahl_werte: number;
};

const ARTEN = [
  { wert: "liste", label: "Auswahl aus einer Liste" },
  { wert: "ja_nein", label: "Ja oder nein" },
  { wert: "text", label: "Freitext" },
  { wert: "datum", label: "Datum" },
  { wert: "zahl", label: "Zahl" },
];

/**
 * Ein Merkmal anlegen oder ändern.
 *
 * Bewusst ein Formular je Merkmal statt einer Tabelle mit Inline-Bearbeitung:
 * ein Merkmal hat acht Eigenschaften und eine Werteliste, das passt in keine
 * Tabellenzeile. Vorbild ist das Serienformular.
 */
export function MerkmalsFormular({
  vorhanden,
  onFertig,
}: {
  vorhanden?: MerkmalsDefinition;
  onFertig?: () => void;
}) {
  const router = useRouter();
  const [meldung, setMeldung] = useState<Meldung | null>(null);
  const [laeuft, starte] = useTransition();
  const [art, setArt] = useState<string>(vorhanden?.wertart ?? "liste");
  const [loeschenOffen, setLoeschenOffen] = useState(false);

  function abschicken(fd: FormData) {
    starte(async () => {
      const e = await merkmalSpeichern(fd);
      setMeldung({ ok: e.ok, text: e.meldung, amKnopf: e.ok });
      if (e.ok && onFertig) onFertig();
    });
  }

  function loeschen() {
    if (!vorhanden) return;
    starte(async () => {
      const e = await merkmalLoeschen(vorhanden.code);
      if (e.ok) {
        router.push("/admin/einstellungen/mitgliederfelder");
        return;
      }
      setMeldung({ ok: false, text: e.meldung });
      setLoeschenOffen(false);
    });
  }

  const optionenText = (vorhanden?.optionen ?? [])
    .map((o) => (o.bezeichnung && o.bezeichnung !== o.wert ? `${o.wert} = ${o.bezeichnung}` : o.wert))
    .join("\n");

  return (
    <form action={abschicken} className="karte einstellungen">
      <h2 className="dpl">{vorhanden ? vorhanden.name : "Neues Merkmal"}</h2>

      {meldung && (
        <Rueckmeldung meldung={meldung} />
      )}

      <div className="formraster">
        <HinweisFeld
          className="halb" name="Schlüssel"
          hinweis="Kleinbuchstaben, Ziffern und Unterstriche. Bleibt unveränderlich."
        >
          {(angaben) => (
            <input
              {...angaben}
              name="code"
              defaultValue={vorhanden?.code}
              readOnly={Boolean(vorhanden)}
              pattern="[a-z0-9_]+"
              required
            />
          )}
        </HinweisFeld>

        <label className="halb">
          <span>Name</span>
          <input placeholder=" " name="name" defaultValue={vorhanden?.name} required />
        </label>

        <label className="halb">
          <span>Art</span>
          <select
            name="wertart"
            value={art}
            onChange={(e) => setArt(e.target.value)}
            disabled={Boolean(vorhanden && vorhanden.anzahl_werte > 0)}
          >
            {ARTEN.map((a) => (
              <option key={a.wert} value={a.wert}>
                {a.label}
              </option>
            ))}
          </select>
          {/* Ein gesperrtes Feld schickt nichts mit; die Art muss trotzdem dabei sein. */}
          {vorhanden && vorhanden.anzahl_werte > 0 && <input type="hidden" name="wertart" value={art} />}
          {vorhanden && vorhanden.anzahl_werte > 0 && (
            <span className="beschreibung">
              Nicht mehr änderbar: {vorhanden.anzahl_werte} Personen haben einen Wert dazu.
            </span>
          )}
        </label>

        <label className="halb">
          <span>Reihenfolge</span>
          <input placeholder=" " type="number" name="reihenfolge" defaultValue={vorhanden?.reihenfolge ?? 0} />
        </label>

        <HinweisFeld
          className="breit" name="Wofür wird das gebraucht?"
          hinweis="Pflichtangabe, ein Satz zum Zweck. Bitte keine Angaben zu Gesundheit, Herkunft, Religion oder politischer Haltung erfassen. Solche Daten dürfen nur unter engen Voraussetzungen verarbeitet werden."
        >
          {(angaben) => <input {...angaben} name="beschreibung" defaultValue={vorhanden?.beschreibung} required />}
        </HinweisFeld>

        {art === "liste" && (
          <HinweisFeld
            className="breit" name="Mögliche Werte"
            hinweis="Eine Zeile je Wert, auf Wunsch mit Anzeigetext nach dem Gleichheitszeichen, z. B. silberne_nadel = Silberne Ehrennadel. Werte, die bereits jemandem zugeordnet sind, werden beim Entfernen stillgelegt statt gelöscht."
          >
            {(angaben) => <textarea {...angaben} name="optionen" rows={5} defaultValue={optionenText} />}
          </HinweisFeld>
        )}
      </div>

      <div className="formraster" role="group" aria-label="Einstellungen">
        <label className="schalter halb">
          <input type="checkbox" role="switch" name="mehrfach" defaultChecked={vorhanden?.mehrfach} />
          <span>Mehrere Werte gleichzeitig</span>
        </label>
        <label className="schalter halb">
          <input type="checkbox" role="switch" name="selbst_aenderbar" defaultChecked={vorhanden?.selbst_aenderbar} />
          <span>Die Person darf es selbst setzen</span>
        </label>
        <label className="schalter halb">
          <input type="checkbox" role="switch" name="einwilligung" defaultChecked={vorhanden?.einwilligung} />
          <span>Ist eine Einwilligung</span>
        </label>
        <label className="schalter halb">
          <input type="checkbox" role="switch" name="stillgelegt" defaultChecked={vorhanden ? !vorhanden.aktiv : false} />
          <span>Stillgelegt</span>
        </label>
      </div>

      <div className="detailkopf aktionen">
        {/* Haupt-Knopf über die ganze Breite, Löschen leise darunter (ios-stil.md, Abschnitt 6) */}
        <button className="knopf haupt" disabled={laeuft}>
          <KnopfInhalt laedt={laeuft} ladetext="Wird gespeichert…" erfolg={meldung?.amKnopf} verdeckt={() => setMeldung({ ...meldung!, amKnopf: false })}>Speichern</KnopfInhalt>
        </button>

        {vorhanden &&
          (vorhanden.anzahl_werte > 0 ? (
            <span className="beschreibung">
              Löschen nicht möglich: {vorhanden.anzahl_werte} Personen haben einen Wert dazu.
              Stattdessen stilllegen.
            </span>
          ) : loeschenOffen ? (
            <>
              <button
                type="button"
                className="knopf leise"
                disabled={laeuft}
                onClick={() => setLoeschenOffen(false)}
              >
                Abbrechen
              </button>
              <button data-laden type="button" className="knopf gefahr" disabled={laeuft} onClick={loeschen}>
                Wirklich löschen
              </button>
            </>
          ) : (
            <button data-laden
              type="button"
              className="knopf leise"
              disabled={laeuft}
              onClick={() => setLoeschenOffen(true)}
            >
              Merkmal löschen
            </button>
          ))}
      </div>
    </form>
  );
}
