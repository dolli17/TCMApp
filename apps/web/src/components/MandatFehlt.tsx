import Link from "next/link";
import { MANDAT_HINZUFUEGEN, type MandatHinweis } from "@tcm/core";

/**
 * Auf der roten Karte „Offen“ (TCM-123): warum nichts eingezogen wird, und der
 * Knopf zum Mandat.
 */
export function MandatFehlt({ hinweis }: { hinweis: MandatHinweis }) {
  return (
    <>
      <p className="geld-ohne-mandat">{hinweis.text}</p>
      {hinweis.knopf && <Link href="/konto/bank?mandat=neu" className="geld-knopf voll">{MANDAT_HINZUFUEGEN}</Link>}
    </>
  );
}
