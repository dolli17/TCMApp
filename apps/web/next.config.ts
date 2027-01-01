import path from "node:path";
import type { NextConfig } from "next";

/**
 * Feste Sicherheits-Header fuer jede Antwort (S4). Die CSP haengt an einer
 * Nonce je Anfrage und steht deshalb in der Middleware (src/lib/sicherheit.ts).
 *
 * Traefik setzt HSTS, nosniff, Referrer-Policy und X-Frame-Options auf dem
 * Server ebenfalls (deploy/web/docker-compose.yml) und ueberschreibt dabei
 * HSTS - beide Stellen muessen gleich lauten. Hier stehen sie, damit der
 * Container auch ohne Traefik vollstaendig antwortet.
 *
 * Die Permissions-Policy schaltet ab, was die Seite nicht braucht. Kommt
 * einmal etwas dazu (etwa die Kamera fuer einen Scanner), muss es hier frei.
 */
const SICHERHEITS_HEADER = [
  { key: "Strict-Transport-Security", value: "max-age=31536000; includeSubDomains" },
  { key: "X-Content-Type-Options", value: "nosniff" },
  { key: "Referrer-Policy", value: "strict-origin-when-cross-origin" },
  { key: "X-Frame-Options", value: "DENY" },
  {
    key: "Permissions-Policy",
    value: [
      "accelerometer=()",
      "autoplay=()",
      "browsing-topics=()",
      "camera=()",
      "display-capture=()",
      "geolocation=()",
      "gyroscope=()",
      "magnetometer=()",
      "microphone=()",
      "midi=()",
      "payment=()",
      "usb=()",
    ].join(", "),
  },
];

/**
 * Der CI-Job "e2e" setzt TCM_BAU=e2e und laesst weg, was seine Tests nicht
 * brauchen: Typen und Lint prueft "verify" am selben Stand, "standalone" und die
 * Suche nach dessen Dateien ("Collecting build traces") braucht nur das
 * Docker-Image. Die Dateien fuer den Browser sind dieselben.
 */
const NUR_E2E: NextConfig = {
  typescript: { ignoreBuildErrors: true },
  eslint: { ignoreDuringBuilds: true },
  outputFileTracingExcludes: { "next-server": ["**/*"] },
};

const config: NextConfig = {
  // @tcm/core und @tcm/ui werden als TypeScript-Quelle eingebunden, nicht als gebaute Pakete.
  transpilePackages: ["@tcm/core", "@tcm/ui"],

  // Fuer das Docker-Image (apps/web/Dockerfile): der Build legt einen
  // eigenstaendigen Server samt der tatsaechlich benoetigten node_modules ab.
  // Die Wurzel ist das Repo, weil @tcm/core und @tcm/ui im Workspace liegen.
  ...(process.env.TCM_BAU === "e2e" ? NUR_E2E : { output: "standalone" }),
  outputFileTracingRoot: path.join(__dirname, "../.."),
  reactStrictMode: true,
  poweredByHeader: false,

  // Bilder gehen fertig hinaus, die Umrechnung unter /_next/image ist aus. In
  // Next 15 beantwortet der Server ein Bild nie mehr, wenn sein erster Aufruf
  // abbricht (vercel/next.js#96538, behoben erst in 16.4): Jede Seite mit dem
  // Logo lüde dann endlos, bis zum Neustart. Gebraucht wurde sie nur für die
  // beiden Logos (11 und 48 KB).
  images: { unoptimized: true },

  async headers() {
    return [{ source: "/:path*", headers: SICHERHEITS_HEADER }];
  },

  /**
   * Die Verwaltung wurde nach Themen neu geordnet. Wer ein Lesezeichen auf eine
   * der alten Adressen hat - und der Vorstand hat welche -, soll dort landen,
   * wo die Sache heute steht, statt auf einer Fehlerseite.
   *
   * Dauerhaft (308), weil die alten Adressen nicht wiederkommen.
   */
  async redirects() {
    return [
      // Neues Design: alles, was man einmal einrichtet, steht unter
      // Einstellungen mit der zweiten Spalte. Die frühere Seite „System“ und
      // ihre Unterseiten gibt es nicht mehr.
      { source: "/admin/system", destination: "/admin/einstellungen/allgemein", permanent: true },
      { source: "/admin/system/merkmale", destination: "/admin/einstellungen/mitgliederfelder", permanent: true },
      { source: "/admin/system/protokoll", destination: "/admin/einstellungen/protokoll", permanent: true },
      { source: "/admin/einstellungen/merkmale", destination: "/admin/einstellungen/mitgliederfelder", permanent: true },
      { source: "/admin/mitglieder/merkmale", destination: "/admin/einstellungen/mitgliederfelder", permanent: true },
      { source: "/admin/mitglieder/arbeitsdienst", destination: "/admin/arbeitsdienst", permanent: true },
      // Die Läufe sind der Reiter „Einzüge“ der Finanzen.
      {
        source: "/admin/kasse/lastschriften",
        destination: "/admin/finanzen?abschnitt=einzuege",
        permanent: true,
      },
      { source: "/admin/serien", destination: "/admin/plaetze", permanent: true },
      { source: "/admin/beitraege", destination: "/admin/finanzen", permanent: true },
      // Getränke und Veranstaltungen stehen gemeinsam unter "Verein". Der
      // Kiosk hat seine eigene Adresse und bleibt, wo er ist.
      { source: "/getraenke", destination: "/verein/getraenke", permanent: true },
    ];
  },
};

export default config;
