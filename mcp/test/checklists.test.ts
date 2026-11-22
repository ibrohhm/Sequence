import { test } from "node:test";
import assert from "node:assert/strict";
import { readdirSync, readFileSync } from "node:fs";
import { join } from "node:path";
import { VaultError } from "../src/errors.ts";
import { applyOp, createChecklistText, isChecklist, parseChecklist } from "../src/checklists.ts";

const folder = join(import.meta.dirname, "..", "..", "Tests", "Fixtures", "checklists");

test("parses every Swift fixture", () => {
  const stems = readdirSync(folder).filter((f) => f.endsWith(".md")).map((f) => f.slice(0, -3));
  assert.ok(stems.length > 0);
  for (const stem of stems) {
    const text = readFileSync(join(folder, `${stem}.md`), "utf8");
    const want = JSON.parse(readFileSync(join(folder, `${stem}.json`), "utf8"));
    const got = parseChecklist(text, stem);
    assert.equal(got.title, want.title, `${stem} title`);
    assert.deepEqual(got.sections.map(({ title, items }) => ({ title, items })), want.sections, stem);
  }
});

test("isChecklist matches the fixtures", () => {
  for (const [stem, want] of [["basic", true], ["crlf", true], ["not-checklist", false]] as const) {
    assert.equal(isChecklist(readFileSync(join(folder, `${stem}.md`), "utf8")), want, stem);
  }
});

test("applies every edits.json case", () => {
  const cases = JSON.parse(readFileSync(join(folder, "edits.json"), "utf8")) as { name: string; input: string; op: any; expected?: string; error?: string }[];
  assert.ok(cases.length > 0);
  for (const c of cases) {
    if (c.error !== undefined) {
      assert.throws(() => applyOp(c.op, c.input), (e) => e instanceof VaultError && e.message === c.error, c.name);
    } else {
      assert.equal(applyOp(c.op, c.input), c.expected, c.name);
    }
  }
});

test("createChecklistText equals Swift Checklist.create", () => {
  const text = createChecklistText("Trip", ["Pack", "Book"]);
  assert.equal(text, "---\nchecklist: true\n---\n# Trip\n\n## Pack\n\n## Book\n\n");
  assert.equal(createChecklistText("  a\nb ", []), "---\nchecklist: true\n---\n# a b\n\n");
  const list = parseChecklist(text, "x");
  assert.equal(list.title, "Trip");
  assert.deepEqual(list.sections.map((s) => s.title), ["Pack", "Book"]);
});
