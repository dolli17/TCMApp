// Web nutzt die SVGs direkt. SwiftUI und Compose teilen sich denselben Export.
import { mkdir, readdir } from "node:fs/promises";
import { fileURLToPath, URL } from "node:url";
import sharp from "sharp";

const quelle = fileURLToPath(new URL("../assets/motive/", import.meta.url));
const ziel = fileURLToPath(new URL("../generated/res/drawable-nodpi/", import.meta.url));
await mkdir(ziel, { recursive: true });

for (const datei of await readdir(quelle)) {
  if (!datei.endsWith(".svg")) continue;
  const faktor = datei === "tcm_zeichen.svg" ? 2 : 3;
  await sharp(quelle + datei, { density: 72 * faktor })
    .png({ palette: true, dither: 0 })
    .toFile(ziel + datei.replace(".svg", ".png"));
}
