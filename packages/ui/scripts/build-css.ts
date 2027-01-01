/** Erzeugt src/tokens.css aus tokens.ts (Inhalt: css-tokens.ts). */

import { writeFileSync } from "node:fs";
import { fileURLToPath } from "node:url";
import { dirname, join } from "node:path";
import { tokensCss } from "./css-tokens";

const ziel = join(dirname(fileURLToPath(import.meta.url)), "..", "src", "tokens.css");
writeFileSync(ziel, tokensCss, "utf-8");
console.warn(`tokens.css erzeugt (${tokensCss.length} Zeichen)`);
