"use client";

import { useRouter } from "next/navigation";
import { useState, useTransition } from "react";
import type { Database } from "@tcm/core";
import { merkmalLoeschen, merkmalSpeichern } from "@/app/admin/einstellungen/mitgliederfelder/aktionen";
import { KnopfInhalt } from "@/components/KnopfInhalt";
import { Rueckmeldung } from "@/components/Rueckmeldung";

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
  const [meldung, setMeldung] = useState<{ ok: boolean; text: string } | null>(null);
  const [laeuft, starte] = useTransition();
  const [art, setArt] = useState<string>(vorhanden?.wertart ?? "liste");
  const [loeschenOffen, setLoeschenOffen] = useState(false);

  function abschicken(fd: FormData) {
    starte(async () => {
      const e = await merkmalSpeichern(fd);
      setMeldung({ ok: e.ok, text: e.meldung });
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
        <label>
          <span>Schlüssel</span>
          <input
            name="code"
            defaultValue={vorhanden?.code}
            readOnly={Boolean(vorhanden)}
            placeholder="z. B. fotoeinwilligung"
            pattern="[a-z0-9_]+"
            required
          />
          <span className="beschreibung">
            Kleinbuchstaben, Ziffern und Unterstriche. Bleibt unveränderlich.
          </span>
        </label>

        <label>
          <span>Name</span>
          <input name="name" defaultValue={vorhanden?.name} required />
        </label>

        <label>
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

        <label>
          <span>Reihenfolge</span>
          <input type="number" name="reihenfolge" defaultValue={vorhanden?.reihenfolge ?? 0} />
        </label>

        <label className="breit">
          <span>Wofür wird das gebraucht?</span>
          <input
            name="beschreibung"
            defaultValue={vorhanden?.beschreibung}
            required
            placeholder="Ein Satz zum Zweck – Pflichtangabe"
          />
          <span className="beschreibung">
            Bitte keine Angaben zu Gesundheit, Herkunft, Religion oder politischer Haltung
            erfassen. Solche Daten dürfen nur unter engen Voraussetzungen verarbeitet werden.
          </span>
        </label>

        {art === "liste" && (
          <label className="breit">
            <span>Mögliche Werte</span>
            <textarea
              name="optionen"
              rows={5}
              defaultValue={optionenText}
              placeholder={"silberne_nadel = Silberne Ehrennadel\ngoldene_nadel = Goldene Ehrennadel"}
            />
            <span className="beschreibung">
              Eine Zeile je Wert. Optional mit Anzeigetext nach dem Gleichheitszeichen. Werte, die
              bereits jemandem zugeordnet sind, werden beim Entfernen stillgelegt statt gelöscht.
            </span>
          </label>
        )}
      </div>

      <label>
        <span>Einstellungen</span>
        <span className="beschreibung">
          <label style={{ display: "inline-flex", gap: 6, marginRight: 16, marginBottom: 0 }}>
            <input
              type="checkbox"
              name="mehrfach"
              defaultChecked={vorhanden?.mehrfach}
              style={{ width: "auto" }}
            />
            Mehrere Werte gleichzeitig
          </label>
          <label style={{ display: "inline-flex", gap: 6, marginRight: 16, marginBottom: 0 }}>
            <input
              type="checkbox"
              name="selbst_aenderbar"
              defaultChecked={vorhanden?.selbst_aenderbar}
              style={{ width: "auto" }}
            />
            Die Person darf es selbst setzen
          </label>
          <label style={{ display: "inline-flex", gap: 6, marginRight: 16, marginBottom: 0 }}>
            <input
              type="checkbox"
              name="einwilligung"
              defaultChecked={vorhanden?.einwilligung}
              style={{ width: "auto" }}
            />
            Ist eine Einwilligung
          </label>
          <label style={{ display: "inline-flex", gap: 6, marginBottom: 0 }}>
            <input
              type="checkbox"
              name="stillgelegt"
              defaultChecked={vorhanden ? !vorhanden.aktiv : false}
              style={{ width: "auto" }}
            />
            Stillgelegt
          </label>
        </span>
      </label>

      <div className="detailkopf aktionen">
        {/* Haupt-Knopf über die ganze Breite, Löschen leise darunter (ios-stil.md, Abschnitt 6) */}
        <button className="knopf haupt" disabled={laeuft}>
          <KnopfInhalt laedt={laeuft} ladetext="Wird gespeichert…" erfolg={meldung?.ok}>Speichern</KnopfInhalt>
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
