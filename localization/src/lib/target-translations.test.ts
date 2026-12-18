import { expect, test } from "bun:test";
import { buildXcstrings } from "../commands/generate";
import { renderSwiftAccessors } from "./swift-accessors";
import { renderWindowsResources } from "./windows-resources";
import type { StringsFile } from "../types";

const doc: StringsFile = {
  sourceLanguage: "en",
  supportedLanguages: ["en", "fr"],
  strings: {
    button_send_files: {
      context: "Send button",
      translations: { en: "Send files", fr: "Envoyer des fichiers" },
      targetTranslations: { apple: { en: "Send Files" } },
    },
  },
};

test("Apple shows its own wording while other targets keep the shared text", () => {
  const apple = buildXcstrings(doc).strings.button_send_files!.localizations!;
  expect(apple.en!.stringUnit!.value).toBe("Send Files");
  expect(apple.fr!.stringUnit!.value).toBe("Envoyer des fichiers");
  expect(renderSwiftAccessors(doc)).toContain("- en: Send Files");
  expect(renderWindowsResources(doc, "en")).toContain("Send files");
  expect(renderWindowsResources(doc, "en")).not.toContain("Send Files");
});
