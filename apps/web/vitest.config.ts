import path from "node:path";
import { defineConfig } from "vitest/config";

/** Dieselbe Abkürzung "@/" wie in tsconfig.json, damit Tests echte Module laden. */
export default defineConfig({ resolve: { alias: { "@": path.join(__dirname, "src") } } });
