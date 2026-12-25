import { useId, type ReactNode } from "react";

/** Was das Eingabefeld übernimmt: das Kennzeichen für den großen Namen und die Verweise zum Vorlesen. */
type Feldangaben = {
  placeholder: " ";
  "aria-labelledby": string;
  "aria-describedby"?: string;
  "aria-invalid"?: true;
};

/**
 * Textfeld im Kasten mit dauerhaftem Hinweis oder Fehler unter dem Wert.
 *
 * Der Hinweis steht im label, gehört aber nicht zum Namen: aria-labelledby
 * nennt nur den Feldnamen, aria-describedby Hinweis und Fehler. So liest die
 * Vorlesefunktion alles genau einmal. Ohne Hinweis reicht ein einfaches
 * label mit `placeholder=" "` am Feld (docs/design/web.md, Abschnitt 3).
 */
export function HinweisFeld({ name, hinweis, fehler, className, children }: {
  name: ReactNode;
  hinweis?: ReactNode;
  /** Ersetzt den Hinweis, solange die Eingabe nicht stimmt. */
  fehler?: ReactNode;
  className?: string;
  children: (angaben: Feldangaben) => ReactNode;
}) {
  const id = useId();
  const text = fehler || hinweis;
  return (
    <label className={className}>
      <span id={`${id}-name`}>{name}</span>
      {children({
        placeholder: " ",
        "aria-labelledby": `${id}-name`,
        "aria-describedby": text ? `${id}-text` : undefined,
        "aria-invalid": fehler ? true : undefined,
      })}
      {text && <span id={`${id}-text`} className={fehler ? "beschreibung fehlertext" : "beschreibung"}>{text}</span>}
    </label>
  );
}
