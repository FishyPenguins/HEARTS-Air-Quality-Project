// HEARTS RAG Agent (Cloudflare Worker)
//
// The iOS app sends a question plus the live air quality / weather data.
// This worker:
//   1. RETRIEVE - finds the guidelines that best match the question
//   2. AUGMENT  - adds those guidelines + the patient's data to the prompt
//   3. GENERATE - asks Gemini to write a short, simple answer
//
// It also keeps a "digital twin" of each patient (see the DIGITAL TWIN section),
// so the answer knows about the patient's whole week, not just today.
// Clinicians can review patients and their questions live at /clinician (see the CLINICIAN VIEW section).
//
// Request:  POST /ask  { "question": "...", "patientId": "demo-a", "environment": {...} }
// Response: { "answer": "...", "model": "...", "sources": [...], "twin": {...} }
//
// The Gemini key is stored as a secret in Cloudflare (Settings > Variables): GEMINI_API_KEY
// The twin database is a D1 database connected as "DB" (Settings > Bindings).


// ===================== GUIDELINES (our knowledge base) =====================
// These come straight from our "HEARTS Guidelines" spreadsheet (the one we sent to Yale).
// "text" is exactly what the sheet says the app should tell the patient.
// Updated Dec 1 with the Yale doctor's comments (new links, his wording, and the heat alert one).
// "link" is the government page (EPA, CDC, NIH) the guideline came from.
// If the sheet changes, update this list and redeploy.

const GUIDELINES = [
  {
    id: "aqi-daily",
    title: "Check the air quality every day",
    when: "Every day",
    text: "People with heart failure count as a 'sensitive group' for air pollution. Check the air quality (AQI) every day, using an app like AirNow. Don't wait to feel sick, because for heart patients the first sign can be serious.",
    source: "EPA Air Quality Guide for Particle Pollution (2023)",
    link: "https://www.airnow.gov/publications/activity-guides/air-quality-activity-guide-for-particle-pollution/",
  },
  {
    id: "aqi-101-150",
    title: "AQI 101-150 (orange)",
    when: "AQI 101-150",
    text: "The air is unhealthy for sensitive groups today, and that includes people with heart failure. Make outdoor activities shorter and easier, and take more breaks. Watch for symptoms like shortness of breath, coughing, or chest pain. If you notice any of them, contact your care team.",
    source: "EPA Air Quality Guide for Particle Pollution (2023)",
    link: "https://www.airnow.gov/publications/activity-guides/air-quality-activity-guide-for-particle-pollution/",
  },
  {
    id: "aqi-151-200",
    title: "AQI 151-200 (red)",
    when: "AQI 151-200",
    text: "The air is unhealthy today. Avoid long or hard activity outside. Think about moving it indoors or doing it another day.",
    source: "EPA Air Quality Guide for Particle Pollution (2023)",
    link: "https://www.airnow.gov/publications/activity-guides/air-quality-activity-guide-for-particle-pollution/",
  },
  {
    id: "aqi-201-300",
    title: "AQI 201-300 (purple)",
    when: "AQI 201-300",
    text: "The air is very unhealthy today. Avoid all physical activity outside. Move it indoors or wait until the air is better.",
    source: "EPA Air Quality Guide for Particle Pollution (2023)",
    link: "https://www.airnow.gov/publications/activity-guides/air-quality-activity-guide-for-particle-pollution/",
  },
  {
    id: "aqi-301-plus",
    title: "AQI 301 or higher (maroon)",
    when: "AQI 301 or higher",
    text: "The air is hazardous today. Avoid all physical activity outside. Stay indoors, keep activity low, and keep the air inside your home as clean as you can.",
    source: "EPA Air Quality Guide for Particle Pollution (2023)",
    link: "https://www.airnow.gov/publications/activity-guides/air-quality-activity-guide-for-particle-pollution/",
  },
  {
    id: "aqi-symptoms",
    title: "Symptoms on a bad air day",
    when: "AQI over 100 and the patient has symptoms",
    text: "On a bad air day, a racing or pounding heartbeat, shortness of breath, chest pain, coughing, or unusual tiredness can suggest a serious health problem. Contact your care team.",
    source: "EPA Air Quality Guide for Particle Pollution (2023)",
    link: "https://www.airnow.gov/publications/activity-guides/air-quality-activity-guide-for-particle-pollution/",
  },
  {
    id: "heat-daily",
    title: "Check the heat forecast",
    when: "Warm months; HeatRisk orange or higher; heat alert",
    text: "During warm months, check the heat forecast every day. Take steps to stay cool when the heat risk is orange or higher, or when the National Weather Service has a heat alert for your area.",
    source: "CDC - Clinical Overview of Heat and Cardiovascular Disease",
    link: "https://www.cdc.gov/heat-health/hcp/clinical-overview/heat-and-people-with-cardiovascular-disease.html",
  },
  {
    id: "heat-and-air",
    title: "Hot days with bad air",
    when: "Hot day and AQI over 100",
    text: "Hot days can make the air quality worse too. On hot days, check both the heat forecast and the air quality index (AQI).",
    source: "CDC - Clinical Overview of Heat and Cardiovascular Disease",
    link: "https://www.cdc.gov/heat-health/hcp/clinical-overview/heat-and-people-with-cardiovascular-disease.html",
  },
  {
    id: "heat-cooling",
    title: "How to stay cool",
    when: "Hot days",
    text: "Spend time in air conditioning. Even a few hours a day helps. If you do not have an air conditioner in your home, consider relocating, as fans lose their effectiveness at preventing heat illnesses once the temperature reaches the high 90s.",
    source: "CDC - Heat and People without Air Conditioning",
    link: "https://www.cdc.gov/heat-health/risk-factors/heat-and-low-income.html",
  },
  {
    id: "heat-meds",
    title: "Heart medicines on hot days",
    when: "Hot days; patient takes water pills or blood pressure medicine",
    text: "Some heart medicines, like water pills, can make heat harder on your body. Don't stop or change any medicine on your own. Ask your doctor for advice on whether to change medication doses on hot days.",
    source: "CDC - Heat and Medications: Guidance for Clinicians",
    link: "https://www.cdc.gov/heat-health/hcp/clinical-guidance/heat-and-medications-guidance-for-clinicians.html",
  },
  {
    id: "cold-weather",
    title: "Cold weather",
    when: "Cold days",
    text: "Cold weather puts extra strain on the heart. Avoid hard work in the cold, like shoveling snow, unless your doctor says it's OK.",
    source: "American Heart Association - Cold Weather and Cardiovascular Disease",
    link: "https://www.heart.org/en/health-topics/consumer-healthcare/what-is-cardiovascular-disease/cold-weather-and-cardiovascular-disease",
  },
  {
    id: "warning-signs",
    title: "Heart failure warning signs",
    when: "Any time",
    text: "Call your care team if you feel tired or weak, are short of breath when active or at rest, get short of breath lying down, are wheezing, have a cough that won't go away, have swelling in your feet, ankles, or legs, or have gained or lost weight.",
    source: "NIH MedlinePlus - Heart failure: home monitoring",
    link: "https://medlineplus.gov/ency/patientinstructions/000113.htm",
  },
  {
    id: "weight-gain",
    title: "Daily weight check",
    when: "Daily weigh-in",
    text: "Weigh yourself every morning on the same scale, before you eat and after you use the bathroom. Call your care team if your weight goes up more than 2 to 3 pounds in a day or 5 pounds in a week.",
    source: "NIH MedlinePlus - Heart failure: home monitoring",
    link: "https://medlineplus.gov/ency/patientinstructions/000113.htm",
  },
  {
    id: "call-911",
    title: "When to call 911",
    when: "Any time",
    text: "Call 911 or go to the emergency room if you faint, have a fast and irregular heartbeat (especially with other symptoms), have severe shortness of breath, or have severe crushing chest pain.",
    source: "NIH MedlinePlus - Heart failure",
    link: "https://medlineplus.gov/ency/article/000158.htm",
  },
  {
    id: "heat-alert",
    title: "Heat alert from the National Weather Service",
    when: "NWS Heat Advisory, Extreme Heat Watch, or Extreme Heat Warning for the patient's area",
    text: "There is a heat alert for your area. Avoid being outside, especially in the middle of the day, and stay in air conditioning as much as you can. If you don't have air conditioning, find a cooling center near you.",
    source: "National Weather Service - Heat Watches, Warnings, and Advisories",
    link: "https://www.weather.gov/safety/heat-ww",
  },
];


// ===================== SETTINGS =====================

const GEMINI_URL = "https://generativelanguage.googleapis.com/v1beta/models/";
const EMBEDDING_MODEL = "gemini-embedding-001";
const CHAT_MODELS = ["gemini-flash-latest", "gemini-2.5-flash", "gemini-flash-lite-latest"]; // tried in order
const NUMBER_OF_GUIDELINES_TO_USE = 3;
const TIMEOUT_MS = 12000; // give up on a Gemini call after 12 seconds

const INSTRUCTIONS = `You are the HEARTS assistant in an app for people with heart failure.
Rules:
- Use plain, simple language. Keep the answer under 120 words.
- Only give health advice that comes from the guidelines you are given.
- If the guidelines don't cover the question, say so and tell them to ask their care team.
- Use today's air quality and weather when it matters.
- If you get the patient's digital twin, use their last week to explain why today matters for them.
  Talk about the risk level as an estimate, never as a medical fact.
- Never tell someone to change or stop a medicine. Never diagnose.
- If they mention chest pain, fainting, or severe trouble breathing, tell them to call 911 right away.`;

const HEADERS = {
  "Content-Type": "application/json",
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "Content-Type",
};


// ===================== HELPERS =====================

// Sends a request to Gemini. Tries twice in case Google is busy.
async function callGemini(env, model, action, body, timeoutMs = TIMEOUT_MS) {
  let lastError = "";

  for (let attempt = 1; attempt <= 2; attempt++) {
    try {
      const response = await fetch(GEMINI_URL + model + ":" + action, {
        method: "POST",
        headers: { "Content-Type": "application/json", "x-goog-api-key": env.GEMINI_API_KEY },
        body: JSON.stringify(body),
        signal: AbortSignal.timeout(timeoutMs),
      });
      if (response.ok) {
        return await response.json();
      }
      lastError = "Gemini error " + response.status;
    } catch (error) {
      lastError = "Gemini did not respond: " + error.message;
    }
  }

  throw new Error(lastError);
}

// Turns a list of texts into embeddings (lists of numbers that capture meaning).
async function getEmbeddings(env, texts) {
  const requests = texts.map((text) => ({
    model: "models/" + EMBEDDING_MODEL,
    content: { parts: [{ text: text }] },
  }));
  const result = await callGemini(env, EMBEDDING_MODEL, "batchEmbedContents", { requests: requests });
  return result.embeddings.map((e) => e.values);
}

// Cosine similarity: how close two embeddings are (1 = same meaning, 0 = unrelated).
function similarity(a, b) {
  let dot = 0;
  let lengthA = 0;
  let lengthB = 0;
  for (let i = 0; i < a.length; i++) {
    dot += a[i] * b[i];
    lengthA += a[i] * a[i];
    lengthB += b[i] * b[i];
  }
  return dot / (Math.sqrt(lengthA) * Math.sqrt(lengthB));
}

// Picks the AQI guideline that matches today's number.
function aqiGuidelineFor(aqi) {
  if (aqi > 300) return "aqi-301-plus";
  if (aqi > 200) return "aqi-201-300";
  if (aqi > 150) return "aqi-151-200";
  if (aqi > 100) return "aqi-101-150";
  return null;
}

// Describes today's conditions in words so the search can match them.
function describeConditions(environment) {
  let text = "";
  if (environment.aqi != null) text += "The air quality index (AQI) is " + Math.round(environment.aqi) + ". ";
  if (environment.temperatureF != null) text += "The temperature is " + Math.round(environment.temperatureF) + "F. ";
  if (environment.heatIndexF != null) text += "It feels like " + Math.round(environment.heatIndexF) + "F. ";
  if (environment.heatAlert == 1) text += "The National Weather Service has a heat alert for this area. ";
  if (environment.coldAlert == 1) text += "The National Weather Service has a cold or winter weather alert for this area. ";
  if (environment.airAlert == 1) text += "There is an air quality alert for this area. ";
  return text;
}


// ===================== DIGITAL TWIN =====================
// The "digital twin" is a virtual copy of one patient. It remembers:
//   - who they are (age, heart failure class, water pills, recent hospital stay)
//   - what the air and weather were like for them each day (last 7 days)
// From that it figures out a risk level (low / medium / high) and the reasons why.
//
// Everything is saved in a Cloudflare D1 database (connected to this worker as "DB").
// Right now we only use DEMO patients (fake people), not real patient data.
//
// The risk points below are a simple scoring system we made from published research:
//   - EPA: people with heart disease should act when the AQI is over 100
//   - Chen et al. 2023 (51 studies, 7.5M patients): +10 ug/m3 of PM2.5 means about
//     1.3% more heart failure hospital visits/deaths within 7 days
//   - Ni et al. 2026 (JACC): heat raises risk within 0-3 days, cold raises it 3-5 days later
// It is an estimate to help patients understand their week, NOT a medical prediction.

const HISTORY_DAYS = 7;
const COLD_LOW_F = 32;      // placeholder until Yale tells us what counts as "cold"
const HOT_HEAT_INDEX_F = 90; // NWS: "extreme caution" starts around here
const DANGER_HEAT_INDEX_F = 103; // NWS: "danger"
const CLEAN_AIR_PM25 = 5;   // WHO yearly guideline, used as our "clean air" baseline

// Fake patients so we can demo the twin (made-up names, not real people).
// Each one has a pretend week of weather that shows a different situation.
const DEMO_PATIENTS = [
  {
    id: "demo-a", name: "Margaret Lewis (Bridgeport)", age: 72, nyhaClass: 3, zip: "06608",
    takesWaterPills: true, recentHospitalStay: true,
    notes: "Lives near I-95. Had a bad air week.",
    week: { // oldest day first (7 days ago ... yesterday)
      aqi:      [45, 60, 118, 135, 162, 155, 98],
      pm25:     [10, 15, 42, 48, 70, 66, 33],
      tempHigh: [58, 60, 63, 61, 64, 62, 59],
      tempLow:  [41, 43, 45, 44, 47, 45, 42],
      heatIndex:[58, 60, 63, 61, 64, 62, 59],
    },
  },
  {
    id: "demo-b", name: "Robert Chen (Waterbury)", age: 58, nyhaClass: 2, zip: "06704",
    takesWaterPills: true, recentHospitalStay: false,
    notes: "Had a heat wave this week.",
    week: {
      aqi:      [40, 52, 70, 85, 95, 108, 90],
      pm25:     [9, 12, 20, 25, 30, 38, 28],
      tempHigh: [86, 90, 94, 97, 99, 96, 92],
      tempLow:  [70, 72, 75, 78, 79, 77, 74],
      heatIndex:[88, 94, 101, 106, 108, 103, 96],
    },
  },
  {
    id: "demo-c", name: "Elena Ruiz (Madison)", age: 41, nyhaClass: 1, zip: "06443",
    takesWaterPills: false, recentHospitalStay: false,
    notes: "Clean air, but a cold snap a few days ago.",
    week: {
      aqi:      [25, 30, 28, 35, 32, 22, 30],
      pm25:     [5, 6, 6, 8, 7, 4, 6],
      tempHigh: [40, 34, 28, 25, 31, 38, 44],
      tempLow:  [28, 22, 15, 12, 19, 27, 33],
      heatIndex:[40, 34, 28, 25, 31, 38, 44],
    },
  },
  {
    id: "demo-d", name: "Walter Brooks (New Haven)", age: 81, nyhaClass: 4, zip: "06511",
    takesWaterPills: true, recentHospitalStay: true,
    notes: "Wildfire smoke blew in this week.",
    week: {
      aqi:      [60, 95, 140, 178, 210, 165, 120],
      pm25:     [14, 30, 52, 95, 130, 80, 45],
      tempHigh: [66, 68, 70, 69, 67, 68, 65],
      tempLow:  [50, 52, 54, 53, 51, 52, 49],
      heatIndex:[66, 68, 70, 69, 67, 68, 65],
    },
  },
  {
    id: "demo-e", name: "Dorothy Kim (Hartford)", age: 77, nyhaClass: 3, zip: "06106",
    takesWaterPills: true, recentHospitalStay: false,
    notes: "Hot summer week with smog.",
    week: {
      aqi:      [70, 88, 105, 122, 130, 112, 96],
      pm25:     [18, 24, 35, 41, 44, 37, 29],
      tempHigh: [84, 88, 91, 94, 95, 92, 89],
      tempLow:  [66, 68, 71, 73, 74, 72, 69],
      heatIndex:[86, 91, 95, 99, 101, 97, 93],
    },
  },
  {
    id: "demo-f", name: "James O'Neil (Stamford)", age: 66, nyhaClass: 2, zip: "06902",
    takesWaterPills: false, recentHospitalStay: false,
    notes: "Mild, clean week.",
    week: {
      aqi:      [30, 35, 42, 38, 45, 40, 33],
      pm25:     [6, 7, 9, 8, 10, 9, 7],
      tempHigh: [60, 62, 58, 61, 63, 59, 57],
      tempLow:  [45, 47, 44, 46, 48, 44, 42],
      heatIndex:[60, 62, 58, 61, 63, 59, 57],
    },
  },
  {
    id: "demo-g", name: "Linda Patel (Norwalk)", age: 69, nyhaClass: 2, zip: "06854",
    takesWaterPills: false, recentHospitalStay: true,
    notes: "Lives by a busy road. Air stayed borderline all week.",
    week: {
      aqi:      [85, 92, 99, 104, 101, 97, 90],
      pm25:     [22, 26, 30, 34, 32, 29, 25],
      tempHigh: [62, 64, 65, 63, 66, 64, 61],
      tempLow:  [48, 50, 51, 49, 52, 50, 47],
      heatIndex:[62, 64, 65, 63, 66, 64, 61],
    },
  },
  {
    id: "demo-h", name: "Frank Russo (Danbury)", age: 74, nyhaClass: 3, zip: "06810",
    takesWaterPills: true, recentHospitalStay: false,
    notes: "Very cold week. Has been shoveling snow.",
    week: {
      aqi:      [35, 40, 38, 45, 42, 36, 39],
      pm25:     [8, 9, 9, 11, 10, 8, 9],
      tempHigh: [30, 25, 20, 18, 24, 29, 33],
      tempLow:  [20, 14, 8, 5, 11, 18, 24],
      heatIndex:[30, 25, 20, 18, 24, 29, 33],
    },
  },
  {
    id: "demo-i", name: "Grace Thompson (New London)", age: 63, nyhaClass: 1, zip: "06320",
    takesWaterPills: true, recentHospitalStay: false,
    notes: "Humid week by the water.",
    week: {
      aqi:      [45, 50, 55, 60, 52, 48, 46],
      pm25:     [10, 11, 13, 15, 12, 11, 10],
      tempHigh: [80, 83, 86, 87, 84, 82, 81],
      tempLow:  [68, 70, 72, 73, 71, 70, 69],
      heatIndex:[84, 88, 92, 94, 90, 87, 85],
    },
  },
  {
    id: "demo-j", name: "Samuel Ortiz (Meriden)", age: 79, nyhaClass: 2, zip: "06450",
    takesWaterPills: false, recentHospitalStay: false,
    notes: "Bad air early in the week, getting better now.",
    week: {
      aqi:      [155, 140, 120, 95, 70, 55, 40],
      pm25:     [66, 55, 42, 30, 20, 14, 9],
      tempHigh: [70, 71, 69, 68, 66, 65, 64],
      tempLow:  [55, 56, 54, 53, 51, 50, 49],
      heatIndex:[70, 71, 69, 68, 66, 65, 64],
    },
  },
  {
    id: "demo-k", name: "Helen Novak (Torrington)", age: 85, nyhaClass: 3, zip: "06790",
    takesWaterPills: true, recentHospitalStay: true,
    notes: "Just got home from the hospital. Cold nights.",
    week: {
      aqi:      [55, 62, 70, 66, 58, 64, 72],
      pm25:     [12, 15, 18, 16, 13, 15, 19],
      tempHigh: [42, 38, 35, 33, 36, 40, 43],
      tempLow:  [30, 27, 24, 22, 25, 29, 31],
      heatIndex:[42, 38, 35, 33, 36, 40, 43],
    },
  },
  {
    id: "demo-l", name: "Marcus Bell (Norwich)", age: 52, nyhaClass: 1, zip: "06360",
    takesWaterPills: false, recentHospitalStay: false,
    notes: "Doing well. Clean air all week.",
    week: {
      aqi:      [28, 32, 30, 26, 34, 29, 31],
      pm25:     [5, 6, 6, 5, 7, 6, 6],
      tempHigh: [55, 57, 54, 56, 58, 55, 53],
      tempLow:  [40, 42, 39, 41, 43, 40, 38],
      heatIndex:[55, 57, 54, 56, 58, 55, 53],
    },
  },
];

// Dates are saved as "YYYY-MM-DD" in Connecticut time
function dayString(daysAgo) {
  const date = new Date(Date.now() - daysAgo * 24 * 60 * 60 * 1000);
  return date.toLocaleDateString("en-CA", { timeZone: "America/New_York" });
}

// Makes the tables the first time (does nothing if they already exist)
let tablesReady = false;

async function setUpDatabase(env) {
  if (tablesReady) return;

  await env.DB.batch([
    env.DB.prepare(`CREATE TABLE IF NOT EXISTS patients (
      id TEXT PRIMARY KEY, name TEXT, age INTEGER, nyha_class INTEGER, zip TEXT,
      takes_water_pills INTEGER, recent_hospital_stay INTEGER, notes TEXT)`),
    env.DB.prepare(`CREATE TABLE IF NOT EXISTS daily_readings (
      patient_id TEXT, day TEXT, aqi REAL, pm25 REAL, temp_high REAL, temp_low REAL,
      heat_index REAL, humidity REAL, PRIMARY KEY (patient_id, day))`),
    env.DB.prepare(`CREATE TABLE IF NOT EXISTS questions (
      id INTEGER PRIMARY KEY AUTOINCREMENT, patient_id TEXT, asked_at TEXT, question TEXT,
      answer TEXT, risk_level TEXT, aqi REAL, sources TEXT)`),
    env.DB.prepare(`CREATE TABLE IF NOT EXISTS weights (
      patient_id TEXT, day TEXT, pounds REAL, PRIMARY KEY (patient_id, day))`),
  ]);

  // Newer columns for profiles made in the app (EF, weight, medicines, town).
  // ALTER TABLE fails if the column is already there, so we just ignore that error.
  for (const column of ["ef INTEGER", "weight REAL", "meds TEXT", "town TEXT"]) {
    try {
      await env.DB.prepare("ALTER TABLE patients ADD COLUMN " + column).run();
    } catch (error) {
      // already added
    }
  }

  // Add the demo patients (updates them if they are already there)
  for (const p of DEMO_PATIENTS) {
    await env.DB.prepare("INSERT OR REPLACE INTO patients (id, name, age, nyha_class, zip, takes_water_pills, recent_hospital_stay, notes) VALUES (?, ?, ?, ?, ?, ?, ?, ?)")
      .bind(p.id, p.name, p.age, p.nyhaClass, p.zip, p.takesWaterPills ? 1 : 0, p.recentHospitalStay ? 1 : 0, p.notes)
      .run();
  }

  await fillDemoWeeks(env, false);
  tablesReady = true;
}

// Gives each demo patient a pretend week so the twin has something to show.
// If "reset" is true it wipes their old readings first.
async function fillDemoWeeks(env, reset) {
  for (const p of DEMO_PATIENTS) {
    if (reset) {
      await env.DB.prepare("DELETE FROM daily_readings WHERE patient_id = ?").bind(p.id).run();
    }

    // Only fill in if they don't already have most of a week saved
    const row = await env.DB.prepare("SELECT COUNT(*) AS count FROM daily_readings WHERE patient_id = ? AND day >= ?")
      .bind(p.id, dayString(HISTORY_DAYS)).first();
    if (row.count >= 4) continue;

    for (let i = 0; i < 7; i++) {
      const daysAgo = 7 - i;
      // INSERT OR IGNORE so we never overwrite a real reading from the app
      await env.DB.prepare("INSERT OR IGNORE INTO daily_readings VALUES (?, ?, ?, ?, ?, ?, ?, ?)")
        .bind(p.id, dayString(daysAgo), p.week.aqi[i], p.week.pm25[i], p.week.tempHigh[i],
              p.week.tempLow[i], p.week.heatIndex[i], null)
        .run();
    }
  }
}

async function getPatient(env, patientId) {
  const row = await env.DB.prepare("SELECT * FROM patients WHERE id = ?").bind(patientId).first();
  if (row == null) return null;
  return {
    id: row.id,
    name: row.name,
    age: row.age,
    nyhaClass: row.nyha_class,
    zip: row.zip,
    takesWaterPills: row.takes_water_pills == 1,
    recentHospitalStay: row.recent_hospital_stay == 1,
    notes: row.notes,
    ef: row.ef,
    weight: row.weight,
    meds: row.meds,
    town: row.town,
    madeInApp: row.id.startsWith("me-"),
  };
}

// Makes or updates a profile that a patient typed in on the iPad
async function saveProfile(env, data) {
  let id = data.id;
  if (!id || !id.startsWith("me-")) {
    id = "me-" + Math.random().toString(36).slice(2, 8);
  }
  const nyha = Math.max(1, Math.min(4, parseInt(data.nyhaClass) || 2));
  await env.DB.prepare(`INSERT OR REPLACE INTO patients
      (id, name, age, nyha_class, zip, takes_water_pills, recent_hospital_stay, notes, ef, weight, meds, town)
      VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)`)
    .bind(id, (data.name || "New patient").slice(0, 60), parseInt(data.age) || 65, nyha, data.zip || "",
          data.takesWaterPills ? 1 : 0, data.recentHospitalStay ? 1 : 0, (data.notes || "").slice(0, 300),
          data.ef ? parseInt(data.ef) : null, data.weight ? parseFloat(data.weight) : null,
          (data.meds || "").slice(0, 300), (data.town || "").slice(0, 60))
    .run();
  if (data.weight) await saveWeight(env, id, data.weight);
  return id;
}

// Saves today's weight (one per day, the newest one wins)
async function saveWeight(env, patientId, pounds) {
  const value = parseFloat(pounds);
  if (!(value > 50 && value < 700)) return;
  await env.DB.prepare("INSERT OR REPLACE INTO weights VALUES (?, ?, ?)").bind(patientId, dayString(0), value).run();
  await env.DB.prepare("UPDATE patients SET weight = ? WHERE id = ?").bind(value, patientId).run();
}

// Weights from the last week, oldest first
async function getWeights(env, patientId) {
  const result = await env.DB.prepare("SELECT day, pounds FROM weights WHERE patient_id = ? AND day >= ? ORDER BY day ASC")
    .bind(patientId, dayString(HISTORY_DAYS)).all();
  return result.results;
}

// The past week + today (up to 8 days), oldest first
async function getHistory(env, patientId) {
  const result = await env.DB.prepare(
    "SELECT * FROM daily_readings WHERE patient_id = ? AND day >= ? ORDER BY day ASC")
    .bind(patientId, dayString(HISTORY_DAYS)).all();

  return result.results.map((row) => ({
    day: row.day,
    aqi: row.aqi,
    pm25: row.pm25,
    tempHigh: row.temp_high,
    tempLow: row.temp_low,
    heatIndex: row.heat_index,
  }));
}

// Saves what the app saw today. Keeps the WORST of the day
// (highest AQI, highest heat, lowest temperature) since that's what matters for risk.
async function saveTodaysReading(env, patientId, environment) {
  const today = dayString(0);
  const old = await env.DB.prepare("SELECT * FROM daily_readings WHERE patient_id = ? AND day = ?")
    .bind(patientId, today).first();

  const temp = environment.temperatureF;
  const heat = environment.heatIndexF != null ? environment.heatIndexF : temp;

  const reading = {
    aqi: biggest(old ? old.aqi : null, environment.aqi),
    pm25: biggest(old ? old.pm25 : null, environment.pm25),
    tempHigh: biggest(old ? old.temp_high : null, temp),
    tempLow: smallest(old ? old.temp_low : null, temp),
    heatIndex: biggest(old ? old.heat_index : null, heat),
    humidity: environment.humidityPercent != null ? environment.humidityPercent : (old ? old.humidity : null),
  };

  await env.DB.prepare("INSERT OR REPLACE INTO daily_readings VALUES (?, ?, ?, ?, ?, ?, ?, ?)")
    .bind(patientId, today, reading.aqi, reading.pm25, reading.tempHigh, reading.tempLow, reading.heatIndex, reading.humidity)
    .run();
}

// Like Math.max / Math.min but ignores missing values
function biggest(a, b) {
  if (a == null) return b == null ? null : b;
  if (b == null) return a;
  return Math.max(a, b);
}
function smallest(a, b) {
  if (a == null) return b == null ? null : b;
  if (b == null) return a;
  return Math.min(a, b);
}

// AQI number -> EPA category name
function aqiCategory(aqi) {
  if (aqi > 300) return "hazardous";
  if (aqi > 200) return "very unhealthy";
  if (aqi > 150) return "unhealthy";
  if (aqi > 100) return "unhealthy for sensitive groups";
  if (aqi > 50) return "moderate";
  return "good";
}

// THE TWIN'S BRAIN: adds up risk points from the patient and their last week.
// "days" is oldest -> newest. "todayDate" tells us which day counts as today.
function figureOutRisk(patient, days, todayDate, weights) {
  let points = 0;
  const reasons = [];

  // If the app hasn't sent anything today yet, add an empty "today" so the day windows line up
  if (days.length == 0 || days[days.length - 1].day != todayDate) {
    days = days.concat([{ day: todayDate }]);
  }
  const today = days[days.length - 1];
  const pastDays = days.slice(0, -1);

  // --- Who the patient is ---
  if (patient.nyhaClass >= 2) {
    const classPoints = patient.nyhaClass - 1; // class II = 1, III = 2, IV = 3
    points += classPoints;
    reasons.push({ text: "Heart failure class " + ["I", "II", "III", "IV"][patient.nyhaClass - 1] + " makes the heart more sensitive to air and weather.", points: classPoints });
  }
  if (patient.age >= 75) {
    points += 1;
    reasons.push({ text: "Being 75 or older raises risk.", points: 1 });
  }
  if (patient.recentHospitalStay) {
    points += 1;
    reasons.push({ text: "A recent hospital stay means extra care is needed for about 90 days.", points: 1 });
  }

  if (patient.ef != null && patient.ef < 40) {
    points += 1;
    reasons.push({ text: "Your heart pumps weaker than normal (EF " + patient.ef + "%), so air and heat hit harder.", points: 1 });
  }

  // --- Weight gain (MedlinePlus: call if up 2-3 pounds in a day or 5 pounds in a week) ---
  if (weights && weights.length >= 2) {
    const newest = weights[weights.length - 1].pounds;
    const dayBefore = weights[weights.length - 2].pounds;
    const weekGain = newest - Math.min(...weights.map((w) => w.pounds));
    if (newest - dayBefore >= 3 || weekGain >= 5) {
      points += 2;
      reasons.push({ text: "Your weight went up " + Math.round(Math.max(newest - dayBefore, weekGain)) + " pounds. Fast weight gain can mean fluid buildup - call your care team.", points: 2 });
    }
  }

  // --- Today's air ---
  if (today.aqi > 100) {
    const airPoints = today.aqi > 200 ? 3 : today.aqi > 150 ? 2 : 1;
    points += airPoints;
    reasons.push({ text: "Today's AQI is " + Math.round(today.aqi) + " (" + aqiCategory(today.aqi) + ").", points: airPoints });
  }

  // --- Bad air earlier this week (effects can last several days) ---
  const badAirDays = pastDays.filter((d) => d.aqi > 100).length;
  if (badAirDays >= 2) {
    const weekPoints = badAirDays >= 4 ? 2 : 1;
    points += weekPoints;
    reasons.push({ text: badAirDays + " bad-air days in the last week. Air pollution can affect the heart for days after.", points: weekPoints });
  }

  // --- Heat in the last 3 days (heat risk shows up within 0-3 days) ---
  const recentHeat = Math.max(...days.slice(-3).map((d) => d.heatIndex || 0));
  if (recentHeat >= HOT_HEAT_INDEX_F) {
    const heatPoints = recentHeat >= DANGER_HEAT_INDEX_F ? 2 : 1;
    points += heatPoints;
    reasons.push({ text: "It has felt as hot as " + Math.round(recentHeat) + "F in the last 3 days.", points: heatPoints });

    if (patient.takesWaterPills) {
      points += 1;
      reasons.push({ text: "Water pills make heat harder on the body.", points: 1 });
    }
  }

  // --- Cold 3 to 5 days ago (cold risk shows up a few days later) ---
  const coldWindow = days.slice(-6, -3).filter((d) => d.tempLow != null);
  if (coldWindow.length > 0) {
    const coldest = Math.min(...coldWindow.map((d) => d.tempLow));
    if (coldest <= COLD_LOW_F) {
      points += 1;
      reasons.push({ text: "It got down to " + Math.round(coldest) + "F a few days ago. Cold can strain the heart 3 to 5 days later.", points: 1 });
    }
  }

  // --- Turn points into a level ---
  let level = "low";
  if (points >= 6) level = "high";
  else if (points >= 3) level = "medium";

  // --- Rough estimate from the research (Chen et al. 2023) ---
  const pm25Values = days.map((d) => d.pm25).filter((v) => v != null);
  let airEstimate = null;
  if (pm25Values.length > 0) {
    const averagePm25 = pm25Values.reduce((sum, v) => sum + v, 0) / pm25Values.length;
    const extraPercent = Math.max(0, (averagePm25 - CLEAN_AIR_PM25) / 10 * 1.3);
    airEstimate = {
      averagePm25: Math.round(averagePm25 * 10) / 10,
      extraRiskPercent: Math.round(extraPercent * 10) / 10,
      explanation: "Based on a 2023 review of 51 studies, this week's air is linked to about " +
        (Math.round(extraPercent * 10) / 10) + "% more heart failure hospital visits than clean air.",
    };
  }

  return { level: level, points: points, reasons: reasons, airEstimate: airEstimate };
}

// Puts it all together for one patient
async function buildTwin(env, patientId) {
  const patient = await getPatient(env, patientId);
  if (patient == null) return null;
  const days = await getHistory(env, patientId);
  const weights = await getWeights(env, patientId);
  return { patient: patient, days: days, weights: weights, risk: figureOutRisk(patient, days, dayString(0), weights) };
}

// "What if tomorrow looks like this?" -> uses the last 6 days + a pretend tomorrow
async function whatIf(env, patientId, tomorrow) {
  const patient = await getPatient(env, patientId);
  if (patient == null) return null;
  const days = (await getHistory(env, patientId)).slice(-6);

  days.push({
    day: dayString(-1),
    aqi: tomorrow.aqi,
    pm25: tomorrow.pm25,
    tempHigh: tomorrow.temperatureF,
    tempLow: tomorrow.lowF != null ? tomorrow.lowF : tomorrow.temperatureF,
    heatIndex: tomorrow.heatIndexF != null ? tomorrow.heatIndexF : tomorrow.temperatureF,
  });
  return figureOutRisk(patient, days, dayString(-1));
}

// Short summary of the twin that gets added to the Gemini prompt
function describeTwin(twin) {
  let text = "Risk level this week: " + twin.risk.level.toUpperCase() + ".\n";
  for (const reason of twin.risk.reasons) {
    text += "- " + reason.text + "\n";
  }
  text += "Last 7 days (AQI / high temp): ";
  text += twin.days.map((d) => d.day.slice(5) + " " + (d.aqi ?? "?") + "/" + (d.tempHigh ?? "?") + "F").join(", ");
  return text;
}


// ===================== STEP 1: RETRIEVE =====================

let guidelineEmbeddings = null; // saved so we only make them once

async function findGuidelines(env, question, environment, twin) {
  // Make embeddings for every guideline (only the first time)
  if (guidelineEmbeddings == null) {
    guidelineEmbeddings = await getEmbeddings(env, GUIDELINES.map((g) => g.title + ". " + g.when + ". " + g.text));
  }

  // Make an embedding for the question + today's conditions (+ the twin's reasons if we have them)
  let searchText = question + " " + describeConditions(environment);
  if (twin != null) {
    searchText += " " + twin.risk.reasons.map((r) => r.text).join(" ");
  }
  const questionEmbedding = (await getEmbeddings(env, [searchText]))[0];

  // Score every guideline and sort best match first
  let results = GUIDELINES.map((guideline, i) => ({
    guideline: guideline,
    score: similarity(questionEmbedding, guidelineEmbeddings[i]),
  }));
  results.sort((a, b) => b.score - a.score);

  // Always put these first when they apply:
  //   - a heat alert from the National Weather Service (the Yale doctor asked for this)
  //   - the guideline for today's AQI level when the air is unhealthy
  const mustUse = [];
  if (environment.heatAlert == 1) mustUse.push("heat-alert");
  const aqiId = aqiGuidelineFor(environment.aqi);
  if (aqiId != null) mustUse.push(aqiId);
  for (const id of mustUse.reverse()) {
    const found = results.find((r) => r.guideline.id == id);
    results = [found].concat(results.filter((r) => r != found));
  }

  return results.slice(0, NUMBER_OF_GUIDELINES_TO_USE);
}


// ===================== STEP 2 + 3: AUGMENT AND GENERATE =====================

async function writeAnswer(env, question, patient, environment, matches, twin) {
  // Build the prompt: guidelines + patient + conditions + twin + question
  let prompt = "Guidelines:\n";
  for (const match of matches) {
    prompt += "- " + match.guideline.title + ": " + match.guideline.text + "\n";
  }
  prompt += "\nPatient: " + JSON.stringify(twin != null ? twin.patient : patient);
  prompt += "\nToday's conditions: " + JSON.stringify(environment);
  if (twin != null) {
    prompt += "\n\nPatient's digital twin (their last week):\n" + describeTwin(twin);
  }
  prompt += "\n\nQuestion: " + question;

  const body = {
    system_instruction: { parts: [{ text: INSTRUCTIONS }] },
    contents: [{ role: "user", parts: [{ text: prompt }] }],
  };

  // Try each model until one works
  for (const model of CHAT_MODELS) {
    try {
      const result = await callGemini(env, model, "generateContent", body);
      const answer = result.candidates[0].content.parts[0].text;
      return { answer: answer.trim(), model: model };
    } catch (error) {
      console.log(model + " failed: " + error.message);
    }
  }
  throw new Error("All Gemini models failed. Try again in a minute.");
}


// ===================== VOICE =====================
// Voice mode in the app: Gemini reads the answer out loud in a calm, older woman's voice.
// Gemini sends back raw audio (24 kHz, 16-bit, mono), so we add a WAV header the iPad can play.

const VOICE_MODELS = ["gemini-3.1-flash-tts-preview", "gemini-2.5-flash-preview-tts"];
const VOICE_NAME = "Sulafat"; // one of Gemini's warm voices

async function speak(env, text) {
  const body = {
    contents: [{ parts: [{ text:
      "Read this out loud in a calm, warm, gentle voice, like a kind older woman talking slowly to a friend she cares about:\n\n" + text }] }],
    generationConfig: {
      responseModalities: ["AUDIO"],
      speechConfig: { voiceConfig: { prebuiltVoiceConfig: { voiceName: VOICE_NAME } } },
    },
  };

  let lastError = "";
  for (const model of VOICE_MODELS) {
    try {
      const result = await callGemini(env, model, "generateContent", body, 30000); // audio takes longer
      const base64 = result.candidates[0].content.parts[0].inlineData.data;
      const pcm = Uint8Array.from(atob(base64), (c) => c.charCodeAt(0));
      return new Response(makeWav(pcm, 24000), {
        headers: { "Content-Type": "audio/wav", "Access-Control-Allow-Origin": "*" },
      });
    } catch (error) {
      lastError = model + ": " + error.message;
    }
  }
  throw new Error("Voice failed (" + lastError + ")");
}

// Puts a 44-byte WAV header in front of raw 16-bit mono audio
function makeWav(pcm, sampleRate) {
  const header = new ArrayBuffer(44);
  const view = new DataView(header);
  const writeText = (offset, text) => { for (let i = 0; i < text.length; i++) view.setUint8(offset + i, text.charCodeAt(i)); };
  writeText(0, "RIFF");
  view.setUint32(4, 36 + pcm.length, true);
  writeText(8, "WAVE");
  writeText(12, "fmt ");
  view.setUint32(16, 16, true);         // size of this part
  view.setUint16(20, 1, true);          // PCM
  view.setUint16(22, 1, true);          // mono
  view.setUint32(24, sampleRate, true);
  view.setUint32(28, sampleRate * 2, true); // bytes per second
  view.setUint16(32, 2, true);          // bytes per sample
  view.setUint16(34, 16, true);         // bits per sample
  writeText(36, "data");
  view.setUint32(40, pcm.length, true);

  const wav = new Uint8Array(44 + pcm.length);
  wav.set(new Uint8Array(header), 0);
  wav.set(pcm, 44);
  return wav;
}


// ===================== CLINICIAN VIEW =====================
// Clinicians (nurses, the Yale doctors) can open /clinician in a browser to review patients.
// It shows each demo patient's twin and, live, every question they ask the agent.

// Saves one question + answer so clinicians can review it
async function saveQuestion(env, patientId, question, answer, twin, environment, matches) {
  await env.DB.prepare("INSERT INTO questions (patient_id, asked_at, question, answer, risk_level, aqi, sources) VALUES (?, ?, ?, ?, ?, ?, ?)")
    .bind(patientId, new Date().toISOString(), question, answer, twin.risk.level,
          environment.aqi != null ? environment.aqi : null,
          matches.map((m) => m.guideline.title).join(" | "))
    .run();
}

// Every patient with their risk, their week, and their last question
async function careOverview(env) {
  const rows = await env.DB.prepare("SELECT id FROM patients ORDER BY id").all();
  const list = [];
  for (const row of rows.results) {
    const twin = await buildTwin(env, row.id);
    const last = await env.DB.prepare("SELECT asked_at, question FROM questions WHERE patient_id = ? ORDER BY id DESC LIMIT 1")
      .bind(row.id).first();
    const count = await env.DB.prepare("SELECT COUNT(*) AS count FROM questions WHERE patient_id = ?").bind(row.id).first();
    list.push({ patient: twin.patient, risk: twin.risk, days: twin.days, lastQuestion: last, questionCount: count.count });
  }
  list.sort((a, b) => b.risk.points - a.risk.points); // highest risk first
  return list;
}

// Newest questions first. "after" means only send questions newer than that id (for live updates).
async function careFeed(env, after) {
  const result = await env.DB.prepare(
    "SELECT q.*, p.name FROM questions q LEFT JOIN patients p ON p.id = q.patient_id WHERE q.id > ? ORDER BY q.id DESC LIMIT 50")
    .bind(after).all();
  return result.results;
}

// The clinician website. It checks for new questions every 4 seconds.
const CARE_PAGE = `<!DOCTYPE html>
<html lang="en">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<title>HEARTS Clinician View</title>
<style>
  body { margin: 0; font-family: -apple-system, system-ui, sans-serif; background: #f3f4f6; color: #111827; font-size: 17px; }
  header { background: #fff; border-bottom: 1px solid #e5e7eb; padding: 16px 24px; display: flex; align-items: center; gap: 12px; }
  header h1 { font-size: 22px; margin: 0; }
  .live { margin-left: auto; font-size: 14px; color: #6b7280; display: flex; align-items: center; gap: 8px; }
  .dot { width: 10px; height: 10px; border-radius: 50%; background: #16a34a; animation: pulse 2s infinite; }
  @keyframes pulse { 50% { opacity: 0.3; } }
  main { display: grid; grid-template-columns: 400px 1fr; gap: 24px; padding: 20px 24px; max-width: 1300px; margin: 0 auto; }
  @media (max-width: 900px) { main { grid-template-columns: 1fr; } }
  h2 { font-size: 14px; text-transform: uppercase; letter-spacing: 0.05em; color: #6b7280; margin: 4px 0 12px; }
  .card { background: #fff; border-radius: 14px; padding: 16px; margin-bottom: 12px; border: 2px solid transparent; box-shadow: 0 1px 3px rgba(0,0,0,0.08); }
  .patient { cursor: pointer; }
  .patient.selected { border-color: #2563eb; }
  .row { display: flex; align-items: center; gap: 10px; }
  .name { font-weight: 700; font-size: 18px; }
  .muted { color: #6b7280; font-size: 14px; }
  .badge { padding: 4px 10px; border-radius: 999px; font-size: 13px; font-weight: 700; color: #fff; margin-left: auto; text-transform: uppercase; }
  .low { background: #16a34a; } .medium { background: #ea580c; } .high { background: #dc2626; }
  ul { margin: 8px 0 0; padding-left: 20px; font-size: 15px; }
  .week { display: flex; gap: 6px; margin-top: 10px; }
  .day { flex: 1; text-align: center; font-size: 12px; color: #6b7280; }
  .day span { display: block; height: 22px; border-radius: 6px; margin-bottom: 3px; }
  .q { font-weight: 700; font-size: 19px; margin: 8px 0; }
  .a { white-space: pre-wrap; font-size: 15px; color: #374151; border-left: 3px solid #e5e7eb; padding-left: 12px; }
  .new { animation: flash 4s; }
  @keyframes flash { from { background: #dbeafe; } to { background: #fff; } }
  .clear { font-size: 14px; color: #2563eb; cursor: pointer; text-transform: none; letter-spacing: 0; margin-left: 6px; }
  .empty { text-align: center; color: #6b7280; padding: 40px; }
</style>
</head>
<body>
<header>
  <img src="data:image/png;base64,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" alt="HEARTS logo" style="height:36px">
  <h1 style="color:#004aad">HEARTS Clinician View</h1>
  <div class="live"><span class="dot"></span><span id="status">Connecting...</span></div>
</header>
<main>
  <section>
    <h2>Patients <span id="counts"></span></h2>
    <div id="patients"></div>
    <p class="muted">Demo patients only. Risk is an estimate from the digital twin, not a diagnosis. Colored boxes = air quality each day.</p>
  </section>
  <section>
    <h2>Questions asked <span id="showing"></span></h2>
    <div id="feed"></div>
  </section>
</main>
<script>
var questions = [];
var lastId = 0;
var selected = null;
var names = {};

function esc(text) {
  var div = document.createElement('div');
  div.textContent = text == null ? '' : String(text);
  return div.innerHTML;
}

function timeAgo(iso) {
  var seconds = Math.round((Date.now() - new Date(iso)) / 1000);
  if (seconds < 60) return 'just now';
  if (seconds < 3600) return Math.round(seconds / 60) + ' min ago';
  if (seconds < 86400) return Math.round(seconds / 3600) + ' hr ago';
  return new Date(iso).toLocaleString();
}

function aqiColor(aqi) {
  if (aqi == null) return '#e5e7eb';
  if (aqi <= 50) return '#22c55e';
  if (aqi <= 100) return '#facc15';
  if (aqi <= 150) return '#f97316';
  if (aqi <= 200) return '#ef4444';
  if (aqi <= 300) return '#a855f7';
  return '#7f1d1d';
}

async function loadPatients() {
  var data = await (await fetch('/care/overview')).json();
  var html = '';
  data.patients.forEach(function (p) {
    names[p.patient.id] = p.patient.name;
    var week = p.days.map(function (d) {
      var day = new Date(d.day + 'T12:00:00').toLocaleDateString('en-US', { weekday: 'short' });
      return '<div class="day" title="AQI ' + (d.aqi == null ? '?' : Math.round(d.aqi)) + '"><span style="background:' + aqiColor(d.aqi) + '"></span>' + day + '</div>';
    }).join('');
    var reasons = p.risk.reasons.map(function (r) { return '<li>' + esc(r.text) + '</li>'; }).join('');
    var last = p.lastQuestion ? 'Last question ' + timeAgo(p.lastQuestion.asked_at) : 'No questions yet';
    html += '<div class="card patient' + (selected == p.patient.id ? ' selected' : '') + '" data-id="' + p.patient.id + '">' +
      '<div class="row"><div><div class="name">' + esc(p.patient.name) + '</div>' +
      '<div class="muted">Age ' + p.patient.age + ' &middot; NYHA class ' + p.patient.nyhaClass +
      (p.patient.takesWaterPills ? ' &middot; water pills' : '') +
      (p.patient.recentHospitalStay ? ' &middot; recent hospital stay' : '') +
      (p.patient.ef ? ' &middot; EF ' + p.patient.ef + '%' : '') +
      (p.patient.weight ? ' &middot; ' + Math.round(p.patient.weight) + ' lb' : '') +
      (p.patient.madeInApp ? ' &middot; <b>made in app</b>' : '') + '</div>' +
      (p.patient.meds ? '<div class="muted">Medicines: ' + esc(p.patient.meds) + '</div>' : '') + '</div>' +
      '<span class="badge ' + p.risk.level + '">' + p.risk.level + '</span></div>' +
      (reasons ? '<ul>' + reasons + '</ul>' : '<p class="muted">Nothing is raising risk right now.</p>') +
      '<div class="week">' + week + '</div>' +
      '<div class="muted" style="margin-top:8px">' + last + ' &middot; ' + p.questionCount + ' total</div></div>';
  });
  document.getElementById('patients').innerHTML = html;
  var high = data.patients.filter(function (p) { return p.risk.level == 'high'; }).length;
  var medium = data.patients.filter(function (p) { return p.risk.level == 'medium'; }).length;
  document.getElementById('counts').innerHTML = '&middot; ' + data.patients.length + ' total, ' + high + ' high, ' + medium + ' medium';
}

async function loadFeed() {
  var data = await (await fetch('/care/feed?after=' + lastId)).json();
  var fresh = data.questions;
  if (fresh.length > 0) {
    var isLive = lastId > 0;
    fresh.forEach(function (q) { q.isNew = isLive; });
    questions = fresh.concat(questions).slice(0, 200);
    lastId = questions[0].id;
    if (isLive) loadPatients();
  }
  drawFeed();
}

function drawFeed() {
  var list = questions.filter(function (q) { return selected == null || q.patient_id == selected; });
  document.getElementById('showing').innerHTML = selected ? '&middot; ' + esc(names[selected]) + ' <span class="clear">(show everyone)</span>' : '';
  if (list.length == 0) {
    document.getElementById('feed').innerHTML = '<div class="card empty">No questions yet. Ask one in the HEARTS app and it shows up here.</div>';
    return;
  }
  document.getElementById('feed').innerHTML = list.map(function (q) {
    var answer = (q.answer || '').split('**').join('');
    return '<div class="card' + (q.isNew ? ' new' : '') + '">' +
      '<div class="row"><span class="name">' + esc(q.name || q.patient_id) + '</span>' +
      '<span class="muted">' + timeAgo(q.asked_at) + (q.aqi != null ? ' &middot; AQI ' + Math.round(q.aqi) : '') + '</span>' +
      '<span class="badge ' + q.risk_level + '">' + q.risk_level + '</span></div>' +
      '<div class="q">' + esc(q.question) + '</div>' +
      '<div class="a">' + esc(answer) + '</div>' +
      '<div class="muted" style="margin-top:8px">Guidelines used: ' + esc(q.sources) + '</div></div>';
  }).join('');
  questions.forEach(function (q) { q.isNew = false; });
}

document.getElementById('patients').addEventListener('click', function (e) {
  var card = e.target.closest('.patient');
  if (!card) return;
  selected = selected == card.dataset.id ? null : card.dataset.id;
  loadPatients();
  drawFeed();
});

document.getElementById('showing').addEventListener('click', function (e) {
  if (!e.target.classList.contains('clear')) return;
  selected = null;
  loadPatients();
  drawFeed();
});

async function tick() {
  try {
    await loadFeed();
    document.getElementById('status').textContent = 'Live - updated ' + new Date().toLocaleTimeString();
  } catch (error) {
    document.getElementById('status').textContent = 'Reconnecting...';
  }
}

loadPatients();
tick();
setInterval(tick, 4000);
setInterval(loadPatients, 30000);
</script>
</body>
</html>`;


// ===================== MAIN: handles requests from the app =====================
//
//   GET  /                  -> is the agent running?
//   POST /ask               -> chat with the agent (send patientId to use the twin)
//   GET  /twin/patients     -> list of demo patients
//   GET  /twin?patientId=   -> the patient's twin (profile, last 7 days, risk)
//   POST /twin/reading      -> save today's air/weather for a patient
//   POST /twin/whatif       -> risk if tomorrow had certain air/weather
//   POST /twin/reset        -> put the demo patients' pretend weeks back
//   POST /twin/profile      -> make or update a profile typed in the app
//   POST /twin/weight       -> save today's weight
//   POST /speak             -> { text } -> WAV audio of a calm voice reading it (Gemini TTS)
//   GET  /clinician         -> clinician website (live questions + patient risk). /care still works too.
//   GET  /care/overview     -> every patient's twin + last question (used by /care)
//   GET  /care/feed?after=  -> newest questions (used by /care)

function reply(data, status = 200) {
  return Response.json(data, { status: status, headers: HEADERS });
}

export default {
  async fetch(request, env) {
    const url = new URL(request.url);
    const path = url.pathname;

    if (request.method == "OPTIONS") {
      return new Response(null, { headers: HEADERS });
    }

    // Quick check that the agent is running
    if (request.method == "GET" && path == "/") {
      return reply({ status: "ok", guidelines: GUIDELINES.length, twinDatabase: env.DB != null });
    }

    // ---------- Digital twin routes ----------
    if (path.startsWith("/twin")) {
      if (env.DB == null) {
        return reply({ error: "The twin database isn't connected yet." }, 503);
      }
      try {
        await setUpDatabase(env);

        if (request.method == "GET" && path == "/twin/patients") {
          const result = await env.DB.prepare("SELECT id FROM patients ORDER BY id").all();
          const patients = [];
          for (const row of result.results) patients.push(await getPatient(env, row.id));
          return reply({ patients: patients });
        }

        if (request.method == "GET" && path == "/twin") {
          const twin = await buildTwin(env, url.searchParams.get("patientId"));
          return twin ? reply(twin) : reply({ error: "No patient with that ID" }, 404);
        }

        const data = await request.json().catch(() => ({}));

        if (request.method == "POST" && path == "/twin/reading") {
          if ((await getPatient(env, data.patientId)) == null) return reply({ error: "No patient with that ID" }, 404);
          await saveTodaysReading(env, data.patientId, data.environment || {});
          return reply(await buildTwin(env, data.patientId));
        }

        if (request.method == "POST" && path == "/twin/whatif") {
          const risk = await whatIf(env, data.patientId, data.tomorrow || {});
          return risk ? reply({ risk: risk }) : reply({ error: "No patient with that ID" }, 404);
        }

        if (request.method == "POST" && path == "/twin/profile") {
          const id = await saveProfile(env, data);
          return reply(await buildTwin(env, id));
        }

        if (request.method == "POST" && path == "/twin/weight") {
          if ((await getPatient(env, data.patientId)) == null) return reply({ error: "No patient with that ID" }, 404);
          await saveWeight(env, data.patientId, data.pounds);
          return reply(await buildTwin(env, data.patientId));
        }

        if (request.method == "POST" && path == "/twin/reset") {
          await fillDemoWeeks(env, true);
          return reply({ ok: true });
        }

        return reply({ error: "Unknown twin route" }, 404);
      } catch (error) {
        return reply({ error: "Twin problem: " + error.message }, 500);
      }
    }

    // ---------- Clinician website ----------
    if (path == "/clinician" || path == "/care") {
      return new Response(CARE_PAGE, { headers: { "Content-Type": "text/html; charset=utf-8" } });
    }
    if (path.startsWith("/care/")) {
      if (env.DB == null) {
        return reply({ error: "The twin database isn't connected yet." }, 503);
      }
      try {
        await setUpDatabase(env);
        if (path == "/care/overview") {
          return reply({ patients: await careOverview(env) });
        }
        if (path == "/care/feed") {
          return reply({ questions: await careFeed(env, Number(url.searchParams.get("after") || 0)) });
        }
        return reply({ error: "Unknown care route" }, 404);
      } catch (error) {
        return reply({ error: "Care problem: " + error.message }, 500);
      }
    }

    // ---------- Voice (Gemini text-to-speech) ----------
    if (request.method == "POST" && path == "/speak") {
      const data = await request.json().catch(() => ({}));
      const text = (data.text || "").trim().slice(0, 1500);
      if (text == "") return reply({ error: "Missing text" }, 400);
      try {
        return await speak(env, text);
      } catch (error) {
        return reply({ error: error.message }, 502);
      }
    }

    // ---------- Chat route ----------
    if (request.method != "POST" || path != "/ask") {
      return reply({ error: "Use POST /ask" }, 404);
    }

    const data = await request.json().catch(() => ({}));
    const question = (data.question || "").trim();
    const patient = data.patient || {};
    const environment = data.environment || {};

    if (question == "") {
      return reply({ error: "Missing question" }, 400);
    }

    // Load the patient's twin if we can. If anything goes wrong, just answer without it.
    let twin = null;
    if (data.patientId && env.DB != null) {
      try {
        await setUpDatabase(env);
        twin = await buildTwin(env, data.patientId);
      } catch (error) {
        console.log("Couldn't load twin: " + error.message);
      }
    }

    try {
      const matches = await findGuidelines(env, question, environment, twin);
      const result = await writeAnswer(env, question, patient, environment, matches, twin);

      // Save the question so clinicians see it on the /clinician page
      if (twin != null) {
        try {
          await saveQuestion(env, data.patientId, question, result.answer, twin, environment, matches);
        } catch (error) {
          console.log("Couldn't save question: " + error.message);
        }
      }

      return reply({
        answer: result.answer,
        model: result.model,
        sources: matches.map((m) => ({
          id: m.guideline.id,
          title: m.guideline.title,
          source: m.guideline.source,
          link: m.guideline.link,
          score: Math.round(m.score * 100) / 100,
        })),
        twin: twin ? { level: twin.risk.level, reasons: twin.risk.reasons.map((r) => r.text) } : null,
      });
    } catch (error) {
      return reply({ error: error.message }, 502);
    }
  },
};
