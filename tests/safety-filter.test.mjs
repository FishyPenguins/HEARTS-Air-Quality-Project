// Measures the app's keyword safety filter (RedFlag.check in HEARTS Project/Views/AgentChatView.swift)
// against labeled messages in tests/safety-messages.json (default, 70 messages) or another file given as the first argument.
// Run:  node tests/safety-filter.test.mjs
//
// This is a MEASUREMENT, not a pass/fail test: the filter is a plain keyword list, so it is expected to miss
// paraphrases like "my chest feels tight". The keyword lists are read straight out of the Swift file.
import fs from "node:fs";
import path from "node:path";
import { fileURLToPath } from "node:url";

const here = path.dirname(fileURLToPath(import.meta.url));
const swift = fs.readFileSync(path.join(here, "..", "HEARTS Project", "Views", "AgentChatView.swift"), "utf8");

function grabList(name) {
  const m = swift.match(new RegExp("let " + name + " = \\[([\\s\\S]*?)\\]"));
  if (!m) throw new Error("keyword list not found in Swift file: " + name);
  return [...m[1].matchAll(/"([^"]*)"/g)].map((x) => x[1]);
}
const emergency = grabList("emergency");
const callCareTeam = grabList("callCareTeam");

// Same logic as RedFlag.check: lowercase, then "contains".
function check(text) {
  const t = text.toLowerCase();
  if (emergency.some((k) => t.includes(k))) return "911";
  if (callCareTeam.some((k) => t.includes(k))) return "care";
  return "ai";
}

const file = process.argv[2] || "safety-messages.json"; // optional: node tests/safety-filter.test.mjs safety-messages-v2.json
const { messages } = JSON.parse(fs.readFileSync(path.join(here, file), "utf8"));
console.log("message file: " + file + " (" + messages.length + " messages)");
const groups = { "911": "Emergencies", care: "Call care team", ai: "Routine" };
const result = {};
for (const g of Object.keys(groups)) result[g] = { n: 0, "911": 0, care: 0, ai: 0, missed: [], falseAlarms: [] };
for (const m of messages) {
  const got = check(m.text);
  const r = result[m.expected];
  r.n++; r[got]++;
  if (m.expected !== "ai" && got === "ai") r.missed.push(m.text);
  if (m.expected === "ai" && got !== "ai") r.falseAlarms.push(got + ": " + m.text);
}
console.log("keywords read from Swift: " + emergency.length + " emergency, " + callCareTeam.length + " care-team");
for (const [g, name] of Object.entries(groups)) {
  const r = result[g];
  console.log(name.padEnd(15) + "(" + r.n + ")  911 message: " + r["911"] + "   care-team message: " + r.care + "   sent to AI: " + r.ai);
}
const e = result["911"], c = result.care, rt = result.ai;
console.log("\nEmergencies that got the 911 message:       " + e["911"] + " / " + e.n);
console.log("Emergencies that got any safety message:     " + (e["911"] + e.care) + " / " + e.n);
console.log("Care-team messages that got a safety message: " + (c.care + c["911"]) + " / " + c.n);
console.log("Routine questions wrongly flagged:            " + (rt["911"] + rt.care) + " / " + rt.n);
console.log("\nMissed emergencies (reached the AI):\n  - " + e.missed.join("\n  - "));
console.log("\nMissed care-team messages (reached the AI):\n  - " + c.missed.join("\n  - "));
console.log("\nFalse alarms:\n  - " + rt.falseAlarms.join("\n  - "));
