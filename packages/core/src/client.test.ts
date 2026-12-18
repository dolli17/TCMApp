import { describe, expect, it } from "vitest";
import { createTcmClient } from "./client";

const URL = "http://127.0.0.1:54321";
const ANON = "eyJhbGciOiJIUzI1NiJ9.eyJyb2xlIjoiYW5vbiJ9.x";

describe("createTcmClient", () => {
  it("weist fehlende Zugangsdaten ab", () => {
    expect(() => createTcmClient({ url: "", anonKey: ANON })).toThrow(/Zugangsdaten fehlen/);
    expect(() => createTcmClient({ url: URL, anonKey: "" })).toThrow(/Zugangsdaten fehlen/);
  });

  it("weist einen Dienstschlüssel ab", () => {
    expect(() => createTcmClient({ url: URL, anonKey: "service_role-x" })).toThrow(/service_role/);
  });
});
