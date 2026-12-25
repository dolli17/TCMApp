import { useId, type ReactNode } from "react";

/** Was das Eingabefeld übernimmt: das Kennzeichen für den großen Namen und die Verweise zum Vorlesen. */
type Feldangaben = {
  placeholder: " ";
  "aria-labelledby": string;
  "aria-describedby"?: string;
  "aria-invalid"?: true;
};

/**
 * Textfeld im Kasten mit dauerhaftem Hinweis unter dem Wert. Fehler und
 * Prüfergebnis stehen unter dem Kasten, damit dieser gleich hoch bleibt.
 *
 * Der Hinweis steht im label, gehört aber nicht zum Namen: aria-labelledby
 * nennt nur den Feldnamen, aria-describedby den Rest. So liest die
 * Vorlesefunktion alles genau einmal. Der Fehler erscheint oft erst beim
 * Verlassen, deshalb meldet er sich selbst (role="alert"). Ohne Hinweis und
 * Fehler reicht ein einfaches label mit `placeholder=" "` am Feld
 * (docs/design/web.md, Abschnitt 3).
 */
export function HinweisFeld({ name, hinweis, fehler, ergebnis, className, children }: {
  name: ReactNode;
  hinweis?: ReactNode;
  fehler?: ReactNode;
  /** Was die Prüfung ergeben hat, wenn alles stimmt. */
  ergebnis?: ReactNode;
  className?: string;
  children: (angaben: Feldangaben) => ReactNode;
}) {
  const id = useId();
  const beschreibung = [hinweis && `${id}-hinweis`, fehler && `${id}-fehler`, ergebnis && `${id}-ergebnis`].filter(Boolean).join(" ");
  return (
    <>
      <label className={className}>
        <span id={`${id}-name`}>{name}</span>
        {children({
          placeholder: " ",
          "aria-labelledby": `${id}-name`,
          "aria-describedby": beschreibung || undefined,
          "aria-invalid": fehler ? true : undefined,
        })}
        {hinweis && <span id={`${id}-hinweis`} className="beschreibung">{hinweis}</span>}
      </label>
      {fehler && <span id={`${id}-fehler`} className="feldfehler" role="alert">{fehler}</span>}
      {ergebnis && <span id={`${id}-ergebnis`} className="feldhinweis">{ergebnis}</span>}
    </>
  );
}
