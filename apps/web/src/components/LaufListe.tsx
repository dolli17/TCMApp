import { einzugStand, formatCents, isoDateLabel, type EinzugZeile } from "@tcm/core";
import { Listenzeile } from "@/components/Listenzeile";

/**
 * Die Einzüge als Listenzeilen (einzuege_uebersicht): je Einzug die Marke des
 * Stands und vier kleine Balken für die Schritte, dieselbe Rechnung wie auf
 * der Seite des Einzugs (einzugStand aus dem Kern).
 */
export function LaufListe({
  einzuege, heute, eingezogenNachTagen, leer,
}: {
  einzuege: EinzugZeile[];
  heute: string;
  /** Einstellung einzug.eingezogen_nach_tagen */
  eingezogenNachTagen: number;
  leer: string;
}) {
  if (einzuege.length === 0) return <p className="leer-klein">{leer}</p>;

  return (
    <ul className="liste-gruppe" aria-label="Einzüge">
      {einzuege.map((e) => {
        const stand = einzugStand({
          stand: e.stand,
          einzugstag: e.einzugstag,
          anzahl: e.anzahl,
          rueckgaben: e.rueckgaben,
          heute,
          eingezogen_nach_tagen: eingezogenNachTagen,
        });
        const nr = stand.schritte.findIndex((s) => s.state === "aktuell") + 1;
        const fertig = e.stand === "abgeschlossen" || e.stand === "abgebrochen";
        return (
          <li key={e.id}>
            <Listenzeile
              href={`/admin/finanzen/einzuege/${e.id}`}
              titel={e.bezeichnung}
              kontext={
                <>
                  <span className="tnum">
                    {e.stand === "abgeschlossen" ? "Abgebucht" : "Abbuchung"} {isoDateLabel(e.einzugstag)} ·{" "}
                    {e.anzahl} {e.anzahl === 1 ? "Lastschrift" : "Lastschriften"}
                    {e.rueckgaben > 0 ? ` · ${e.rueckgaben} zurück` : ""}
                    {e.automatisch ? " · automatisch" : ""}
                  </span>
                  {!fertig && (
                    <ol className="mini-geldweg" aria-label={nr > 0 ? `Schritt ${nr} von 4` : "abgeschlossen"}>
                      {stand.schritte.map((s) => (
                        <li key={s.key} className={s.state} title={`${s.name}: ${s.info}`} />
                      ))}
                    </ol>
                  )}
                </>
              }
              neben={
                <span className="neben">
                  <span className="betrag tnum">{formatCents(e.summe_cent)}</span>
                  <span className={`statusmarke ${stand.ton}`}>{stand.label}</span>
                </span>
              }
            />
          </li>
        );
      })}
    </ul>
  );
}
