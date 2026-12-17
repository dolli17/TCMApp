import Link from "next/link";

export default function NichtGefunden() {
  return (
    <div className="neu fehlerzustand nicht-gefunden">
      <h1 className="pagetitle">Diese Seite gibt es nicht.</h1>
      <p>Vielleicht wurde der Eintrag gelöscht oder die Adresse ist veraltet.</p>
      <Link href="/" className="knopf haupt">
        Zur Startseite
      </Link>
    </div>
  );
}
