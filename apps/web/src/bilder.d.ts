/**
 * Statische Bildimporte aus @tcm/ui. In der CI läuft der Typecheck vor
 * dem ersten Build, wenn Next noch keine next-env.d.ts erzeugt hat.
 */
declare module "@tcm/ui/logo.png" {
  import type { StaticImageData } from "next/image";
  const wert: StaticImageData;
  export default wert;
}

declare module "@tcm/ui/logo-weiss.png" {
  import type { StaticImageData } from "next/image";
  const wert: StaticImageData;
  export default wert;
}

declare module "@tcm/ui/*.svg" {
  import type { StaticImageData } from "next/image";
  const wert: StaticImageData;
  export default wert;
}

declare module "@tcm/ui/panoramen/*.jpg" {
  import type { StaticImageData } from "next/image";
  const wert: StaticImageData;
  export default wert;
}
