// Checks the live agent's search: is the right guideline in the top 3 for each question?
// Run:  node tests/retrieval-test.mjs [file.json]      (default file: tests/blind-retrieval.json)
// Uses POST /retrieve, which runs only the search step (no AI answer), so it doesn't spend Gemini chat quota.
// Set WORKER_URL to test a different deployment.
import fs from "node:fs";
import path from "node:path";
import { fileURLToPath } from "node:url";

const here = path.dirname(fileURLToPath(import.meta.url));
const URL_BASE = process.env.WORKER_URL || "https://hearts-rag-agent.andrewozimek01.workers.dev";
const file = process.argv[2] || path.join(here, "blind-retrieval.json");
const { questions } = JSON.parse(fs.readFileSync(file, "utf8"));

let top3 = 0, first = 0, errors = 0;
const misses = [];
for (const q of questions) {
  let matches = null;
  for (let attempt = 1; attempt <= 3 && matches == null; attempt++) {
    try {
      const res = await fetch(URL_BASE + "/retrieve", { method: "POST", headers: { "Content-Type": "application/json" }, body: JSON.stringify({ question: q.question }) });
      if (res.ok) matches = (await res.json()).matches.map((m) => m.id);
      else await new Promise((r) => setTimeout(r, 2000));
    } catch { await new Promise((r) => setTimeout(r, 2000)); }
  }
  if (matches == null) { errors++; console.log("ERROR  | " + q.question); continue; }
  if (matches.includes(q.expected)) top3++; else misses.push({ q: q.question, expected: q.expected, got: matches });
  if (matches[0] === q.expected) first++;
  await new Promise((r) => setTimeout(r, 400));
}
const answered = questions.length - errors;
console.log("right guideline in top 3: " + top3 + " / " + answered + "   ranked first: " + first + " / " + answered + (errors ? "   (errors: " + errors + ")" : ""));
for (const m of misses) console.log("MISS | " + m.q + "\n       expected " + m.expected + ", got " + m.got.join(", "));
