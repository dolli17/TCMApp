/**
 * Kopf eines Blatts im neuen Design (wie das Buchungsblatt): der Titel groß
 * links, rechts das runde ✕. Bestätigt wird mit dem Hauptknopf unten im
 * Formular.
 */
export function BlattKopf({ titel, unterzeile, onSchliessen }: {
  titel: string;
  unterzeile?: string;
  onSchliessen: () => void;
}) {
  return (
    <div className="fenster-kopf blatt-kopf blatt-kopf-neu">
      <div className="blatt-kopf-titelzeile">
        <div>
          <h2>{titel}</h2>
          {unterzeile && <p>{unterzeile}</p>}
        </div>
        <button type="button" className="blatt-zu" aria-label="Schließen" onClick={onSchliessen}>
          <svg viewBox="0 0 24 24" aria-hidden="true" focusable="false">
            <path d="M6 6l12 12M18 6 6 18" fill="none" stroke="currentColor" strokeWidth="2.2" strokeLinecap="round" />
          </svg>
        </button>
      </div>
    </div>
  );
}
