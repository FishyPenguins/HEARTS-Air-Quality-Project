// Tests for the risk score (the "digital twin brain") and the AQI -> guideline picker.
// Run:  node tests/risk.test.mjs
//
// The functions are read straight out of rag-agent/worker.js, so this always tests the code that is deployed.
// Expected values for the 40 boundary tests were worked out by hand from the written scoring rules.
import fs from "node:fs";
import path from "node:path";
import { fileURLToPath } from "node:url";

const here = path.dirname(fileURLToPath(import.meta.url));
const src = fs.readFileSync(path.join(here, "..", "rag-agent", "worker.js"), "utf8");

function grabFunction(name) {
  const start = src.indexOf("function " + name + "(");
  if (start < 0) throw new Error("function not found in worker.js: " + name);
  let i = src.indexOf("{", start);
  let depth = 0;
  for (; i < src.length; i++) {
    if (src[i] === "{") depth++;
    else if (src[i] === "}") { depth--; if (depth === 0) return src.slice(start, i + 1); }
  }
  throw new Error("unbalanced braces in " + name);
}
const consts = ["HISTORY_DAYS", "COLD_LOW_F", "HOT_HEAT_INDEX_F", "DANGER_HEAT_INDEX_F", "CLEAN_AIR_PM25"]
  .map((n) => { const m = src.match(new RegExp("^const " + n + " = [^;]+;", "m")); if (!m) throw new Error("const not found: " + n); return m[0]; })
  .join("\n");
const code = consts + "\n" + ["biggest", "smallest", "aqiCategory", "aqiGuidelineFor", "figureOutRisk"].map(grabFunction).join("\n") +
  "\nreturn { figureOutRisk, aqiGuidelineFor, aqiCategory };";
const { figureOutRisk, aqiGuidelineFor, aqiCategory } = new Function(code)();

const TODAY = "2026-12-03";
let failures = 0;
function check(ok, label) { if (!ok) { failures++; console.log("FAIL | " + label); } }

// ---------------------------------------------------------------- 1. forty boundary tests
const d = (o) => Object.assign({ day: "x" }, o);
const calm = (n) => Array.from({ length: n }, () => d({ aqi: 30, heatIndex: 60, tempLow: 50, pm25: 5 }));
const cases = [];
const add = (name, patient, past, today, weights, points, level) => cases.push({ name, patient, past, today, weights, points, level });
const P = (o) => Object.assign({ nyhaClass: 1, age: 50 }, o);

add("healthy, clean air", P(), calm(6), d({ aqi: 30, pm25: 5 }), null, 0, "low");
add("NYHA II = 1", P({ nyhaClass: 2 }), calm(6), d({ aqi: 30 }), null, 1, "low");
add("NYHA III = 2", P({ nyhaClass: 3 }), calm(6), d({ aqi: 30 }), null, 2, "low");
add("NYHA IV = 3 (medium)", P({ nyhaClass: 4 }), calm(6), d({ aqi: 30 }), null, 3, "medium");
add("age 75 gets a point", P({ age: 75 }), calm(6), d({ aqi: 30 }), null, 1, "low");
add("age 74 gets none", P({ age: 74 }), calm(6), d({ aqi: 30 }), null, 0, "low");
add("recent hospital stay", P({ recentHospitalStay: true }), calm(6), d({ aqi: 30 }), null, 1, "low");
add("EF 39 gets a point", P({ ef: 39 }), calm(6), d({ aqi: 30 }), null, 1, "low");
add("EF 40 gets none", P({ ef: 40 }), calm(6), d({ aqi: 30 }), null, 0, "low");
add("AQI 100 gets none", P(), calm(6), d({ aqi: 100 }), null, 0, "low");
add("app has not reported today yet = 0", P(), calm(6), d({}), null, 0, "low");
add("AQI 101 = 1", P(), calm(6), d({ aqi: 101 }), null, 1, "low");
add("AQI 150 = 1", P(), calm(6), d({ aqi: 150 }), null, 1, "low");
add("AQI 151 = 2", P(), calm(6), d({ aqi: 151 }), null, 2, "low");
add("AQI 200 = 2", P(), calm(6), d({ aqi: 200 }), null, 2, "low");
add("AQI 201 = 3 (medium)", P(), calm(6), d({ aqi: 201 }), null, 3, "medium");
add("AQI 300 = 3", P(), calm(6), d({ aqi: 300 }), null, 3, "medium");
add("2 bad-air days = 1", P(), [...calm(4), d({ aqi: 120 }), d({ aqi: 120 })], d({ aqi: 30 }), null, 1, "low");
add("1 bad-air day = 0", P(), [...calm(5), d({ aqi: 120 })], d({ aqi: 30 }), null, 0, "low");
add("3 bad-air days = 1", P(), [...calm(3), ...Array(3).fill(0).map(() => d({ aqi: 120 }))], d({ aqi: 30 }), null, 1, "low");
add("4 bad-air days = 2", P(), [...calm(2), ...Array(4).fill(0).map(() => d({ aqi: 120 }))], d({ aqi: 30 }), null, 2, "low");
add("heat index 89 gets none", P(), [...calm(5), d({ heatIndex: 89 })], d({ aqi: 30 }), null, 0, "low");
add("heat index 90 = 1", P(), [...calm(5), d({ heatIndex: 90 })], d({ aqi: 30 }), null, 1, "low");
add("heat index 102 = 1", P(), [...calm(5), d({ heatIndex: 102 })], d({ aqi: 30 }), null, 1, "low");
add("heat index 103 = 2", P(), [...calm(5), d({ heatIndex: 103 })], d({ aqi: 30 }), null, 2, "low");
add("heat 103 + water pills = 3 (medium)", P({ takesWaterPills: true }), [...calm(5), d({ heatIndex: 103 })], d({ aqi: 30 }), null, 3, "medium");
add("water pills without heat = 0", P({ takesWaterPills: true }), calm(6), d({ aqi: 30 }), null, 0, "low");
add("heat 4 days ago is outside the 3-day window", P(), [...calm(2), d({ heatIndex: 100 }), ...calm(3)], d({ aqi: 30 }), null, 0, "low");
add("cold (32F) 4 days ago = 1", P(), [...calm(2), d({ aqi: 30, tempLow: 32 }), ...calm(3)], d({ aqi: 30 }), null, 1, "low");
add("cold 33F gets none", P(), [...calm(2), d({ aqi: 30, tempLow: 33 }), ...calm(3)], d({ aqi: 30 }), null, 0, "low");
add("cold 5 days ago = 1", P(), [calm(1)[0], d({ aqi: 30, tempLow: 20 }), ...calm(4)], d({ aqi: 30 }), null, 1, "low");
add("cold 6 days ago is outside the window", P(), [d({ aqi: 30, tempLow: 20 }), ...calm(5)], d({ aqi: 30 }), null, 0, "low");
add("cold yesterday is outside the 3-5 day window", P(), [...calm(5), d({ aqi: 30, tempLow: 10 })], d({ aqi: 30 }), null, 0, "low");
add("weight +3 in a day = 2", P(), calm(6), d({ aqi: 30 }), [{ pounds: 180 }, { pounds: 183 }], 2, "low");
add("weight +2 in a day gets none", P(), calm(6), d({ aqi: 30 }), [{ pounds: 180 }, { pounds: 182 }], 0, "low");
add("weight +5 over the week = 2", P(), calm(6), d({ aqi: 30 }), [{ pounds: 180 }, { pounds: 182 }, { pounds: 184 }, { pounds: 185 }], 2, "low");
add("one weight reading gets none", P(), calm(6), d({ aqi: 30 }), [{ pounds: 200 }], 0, "low");
add("5 points stays medium", P({ nyhaClass: 3, age: 80, recentHospitalStay: true }), calm(6), d({ aqi: 101 }), null, 5, "medium");
add("6 points is high", P({ nyhaClass: 3, age: 80, recentHospitalStay: true }), calm(6), d({ aqi: 160 }), null, 6, "high");
add("everything at once = 17 (high)", P({ nyhaClass: 4, age: 80, recentHospitalStay: true, ef: 30, takesWaterPills: true }),
  [d({ aqi: 120, tempLow: 20, heatIndex: 70 }), d({ aqi: 120, tempLow: 20 }), d({ aqi: 120, tempLow: 20 }), d({ aqi: 120 }), d({ aqi: 30 }), d({ heatIndex: 105, aqi: 30 })],
  d({ aqi: 210 }), [{ pounds: 150 }, { pounds: 154 }], 17, "high");

let boundaryPass = 0;
for (const c of cases) {
  const days = c.past.map((x, i) => ({ ...x, day: "p" + i }));
  days.push({ ...c.today, day: TODAY });
  const r = figureOutRisk(c.patient, days, TODAY, c.weights);
  const ok = r.points === c.points && r.level === c.level;
  if (ok) boundaryPass++; else { failures++; console.log("FAIL | " + c.name + " | expected " + c.points + "/" + c.level + ", got " + r.points + "/" + r.level); }
}
console.log("boundary tests:        " + boundaryPass + " / " + cases.length);

// ---------------------------------------------------------------- random scenarios (seeded, so results repeat)
function rng(seed) { let a = seed >>> 0; return () => { a = (a + 0x6D2B79F5) >>> 0; let t = a; t = Math.imul(t ^ (t >>> 15), t | 1); t ^= t + Math.imul(t ^ (t >>> 7), t | 61); return ((t ^ (t >>> 14)) >>> 0) / 4294967296; }; }
function scenario(r) {
  const pick = (lo, hi) => lo + r() * (hi - lo);
  const maybe = (v) => (r() < 0.15 ? undefined : v);
  const patient = { nyhaClass: 1 + Math.floor(r() * 4), age: Math.floor(pick(20, 96)), ef: r() < 0.2 ? null : Math.floor(pick(15, 66)),
    recentHospitalStay: r() < 0.3, takesWaterPills: r() < 0.5 };
  const days = [];
  for (let i = 0; i < 7; i++) {
    days.push({ day: i === 6 ? TODAY : "p" + i, aqi: maybe(Math.floor(pick(0, 351))), pm25: maybe(pick(0, 150)),
      tempLow: maybe(Math.floor(pick(-10, 80))), heatIndex: maybe(Math.floor(pick(50, 121))) });
  }
  let weights = null;
  if (r() < 0.6) { weights = []; let w = pick(140, 220); const n = 2 + Math.floor(r() * 6); for (let i = 0; i < n; i++) { weights.push({ pounds: Math.round(w * 10) / 10 }); w += pick(-2, 3); } }
  return { patient, days, weights };
}
const clone = (x) => JSON.parse(JSON.stringify(x));

// ---------------------------------------------------------------- 2. ten thousand random patients
let randomOk = 0;
const RANDOM_N = 10000;
for (let s = 1; s <= RANDOM_N; s++) {
  const sc = scenario(rng(s));
  const a = figureOutRisk(clone(sc.patient), clone(sc.days), TODAY, clone(sc.weights));
  const b = figureOutRisk(clone(sc.patient), clone(sc.days), TODAY, clone(sc.weights));
  const sum = a.reasons.reduce((t, x) => t + x.points, 0);
  const levelOk = a.level === (a.points >= 6 ? "high" : a.points >= 3 ? "medium" : "low");
  const ok = JSON.stringify(a) === JSON.stringify(b) && sum === a.points && levelOk && a.reasons.every((x) => x.points > 0 && x.text);
  if (ok) randomOk++; else { failures++; if (failures < 6) console.log("FAIL | random patient seed " + s); }
}
console.log("random patients:       " + randomOk + " / " + RANDOM_N + "  (same answer twice, score = sum of listed reasons, level matches score)");

// ---------------------------------------------------------------- 3. thirty thousand "worse day" checks
// Make one thing worse on the same patient and week: the score must never go down.
const worsen = [
  (sc, r) => { const t = sc.days[6]; t.aqi = (t.aqi ?? 0) + Math.floor(r() * 150) + 1; },
  (sc, r) => { const i = Math.floor(r() * 6); sc.days[i].aqi = Math.max(sc.days[i].aqi ?? 0, 101) + Math.floor(r() * 100); },
  (sc, r) => { const i = 4 + Math.floor(r() * 3); sc.days[i].heatIndex = Math.max(sc.days[i].heatIndex ?? 0, 90) + Math.floor(r() * 20); },
  (sc, r) => { const i = 1 + Math.floor(r() * 3); sc.days[i].tempLow = Math.min(sc.days[i].tempLow ?? 99, 32) - Math.floor(r() * 25); },
  (sc, r) => { if (sc.weights && sc.weights.length >= 2) sc.weights[sc.weights.length - 1].pounds += 3 + Math.floor(r() * 5); },
  (sc) => { sc.patient.nyhaClass = Math.min(4, sc.patient.nyhaClass + 1); },
  (sc) => { sc.patient.recentHospitalStay = true; },
  (sc) => { sc.patient.age = Math.max(sc.patient.age, 75); },
];
let worseOk = 0;
const WORSE_N = 30000;
for (let s = 1; s <= WORSE_N; s++) {
  const r = rng(1000000 + s);
  const sc = scenario(r);
  const before = figureOutRisk(clone(sc.patient), clone(sc.days), TODAY, clone(sc.weights));
  const w = clone(sc);
  worsen[Math.floor(r() * worsen.length)](w, r);
  const after = figureOutRisk(w.patient, w.days, TODAY, w.weights);
  if (after.points >= before.points) worseOk++; else { failures++; if (failures < 6) console.log("FAIL | worse-day seed " + s + ": " + before.points + " -> " + after.points); }
}
console.log("worse-day checks:      " + worseOk + " / " + WORSE_N + "  (score never went down)");

// ---------------------------------------------------------------- 4. every AQI value 0-500 -> the right EPA guideline
const guidelineIds = new Set([...src.matchAll(/id:\s*"(aqi-[0-9a-z-]+)"/g)].map((m) => m[1]));
const epaGuideline = (a) => (a >= 301 ? "aqi-301-plus" : a >= 201 ? "aqi-201-300" : a >= 151 ? "aqi-151-200" : a >= 101 ? "aqi-101-150" : null);
const epaCategory = (a) => (a >= 301 ? "hazardous" : a >= 201 ? "very unhealthy" : a >= 151 ? "unhealthy" : a >= 101 ? "unhealthy for sensitive groups" : a >= 51 ? "moderate" : "good");
let aqiOk = 0;
for (let a = 0; a <= 500; a++) {
  const g = aqiGuidelineFor(a);
  const ok = g === epaGuideline(a) && (g === null || guidelineIds.has(g)) && aqiCategory(a) === epaCategory(a);
  if (ok) aqiOk++; else { failures++; console.log("FAIL | AQI " + a + " -> " + g + " / " + aqiCategory(a)); }
}
console.log("AQI values 0-500:      " + aqiOk + " / 501  (right guideline id exists in worker.js, right EPA category)");

console.log(failures === 0 ? "ALL PASSED" : failures + " FAILURE(S)");
process.exit(failures === 0 ? 0 : 1);
