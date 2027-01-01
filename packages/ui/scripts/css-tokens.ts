/**
 * Die Design-Tokens als CSS-Variablen für das Web.
 *
 * tokensCss liefert den Dateiinhalt, build-css.ts schreibt ihn nach
 * src/tokens.css. Der Test tokens.test.ts vergleicht die eingecheckte Datei
 * mit dem, was hier herauskommt - wer tokens.ts ändert und das Skript
 * vergisst oder die CSS von Hand ändert, fällt dort auf.
 */

import { abstand, alsCssName, avatarToene, farben, groesse, radius, schatten, schrift } from "../src/tokens";

function block(werte: Record<string, string>, einzug = "  "): string {
  return Object.entries(werte)
    .map(([k, v]) => `${einzug}${alsCssName(k)}: ${v};`)
    .join("\n");
}

function schattenBlock(werte: (typeof schatten)["hell" | "dunkel"], einzug = "  "): string {
  return [
    `${einzug}--shadow: ${werte.normal};`,
    `${einzug}--shadow-sm: ${werte.klein};`,
    `${einzug}--shadow-float: ${werte.schwebend};`,
  ].join("\n");
}

export const tokensCss = `/* ===========================================================================
   Design-Tokens des TC Muckensturm

   ERZEUGT AUS tokens.ts - NICHT VON HAND AENDERN.
   Neu erzeugen mit: pnpm --filter @tcm/ui build:css

   Das Theme haengt am data-theme-Attribut des html-Elements. Ohne Attribut
   gilt die Systemeinstellung.
   =========================================================================== */

:root {
${block(farben.hell)}
${schattenBlock(schatten.hell)}

${avatarToene.map((v, i) => `  --avatar-${i}: ${v};`).join("\n")}

  --font-text: ${schrift.text};
  --font-display: ${schrift.display};
  --font-system: ${schrift.system};
  --line-height: ${schrift.zeilenhoehe};
  --tracking: ${schrift.laufweite}px;
  --tracking-kicker: ${schrift.laufweiteKicker}em;
  --tracking-title: ${schrift.laufweiteTitel}px;

${Object.entries(schrift.groesse)
  .map(([k, v]) => `  --font-size-${k}: ${v}px;`)
  .join("\n")}

${Object.entries(schrift.rolle)
  .map(([k, r]) => {
    const name = alsCssName(k).slice(2);
    return `  --font-size-rolle-${name}: ${r.groesse}px;\n  --font-weight-rolle-${name}: ${r.gewicht};`;
  })
  .join("\n")}

${Object.entries(abstand)
  .map(([k, v]) => `  --space-${alsCssName(k).slice(2)}: ${v}px;`)
  .join("\n")}

${Object.entries(groesse)
  .map(([k, v]) => `  --size-${alsCssName(k).slice(2)}: ${v}px;`)
  .join("\n")}

${Object.entries(radius)
  .map(([k, v]) => `  --radius-${k.toLowerCase()}: ${v}px;`)
  .join("\n")}
}

/* Systemeinstellung, solange niemand von Hand umgeschaltet hat */
@media (prefers-color-scheme: dark) {
  :root:not([data-theme="hell"]) {
${block(farben.dunkel, "    ")}
${schattenBlock(schatten.dunkel, "    ")}
  }
}

/* Ausdrueckliche Wahl des Mitglieds - schlaegt die Systemeinstellung */
:root[data-theme="dunkel"] {
${block(farben.dunkel)}
${schattenBlock(schatten.dunkel)}
}

:root[data-theme="hell"] {
${block(farben.hell)}
${schattenBlock(schatten.hell)}
}
`;
