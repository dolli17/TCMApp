/** Eine Zeile aus meine_buchungen, so weit die Namen gebraucht werden. */
type TerminNamen = { spieler: string[]; bucher_name: string | null; bin_bucher: boolean };

/**
 * Mit wem man spielt, ohne einen selbst.
 *
 * meine_buchungen nennt in `spieler` alle Mitspieler, auch einen selbst; wer
 * gebucht hat, steht nur in `bucher_name`. Als Mitspieler gehört der also dazu.
 */
export function mitspielerNamen(t: TerminNamen, ich: string | null): string[] {
  if (t.bin_bucher) return t.spieler;
  // Nur einmal entfernen: im Doppel kann noch jemand genauso heißen.
  const selbst = t.spieler.indexOf(ich ?? "");
  return [...(t.bucher_name ? [t.bucher_name] : []), ...t.spieler.filter((_, i) => i !== selbst)];
}

/** Der Satz auf der Karte des nächsten Termins. */
export function mitText(t: TerminNamen, ich: string | null): string {
  const mit = mitspielerNamen(t, ich);
  if (mit.length > 0) return `mit ${mit.join(", ")}`;
  return t.bin_bucher ? "Du hast gebucht" : "Du spielst mit";
}
