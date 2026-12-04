# HEARTS RAG agent (Cloudflare Worker)

This is the code for our RAG agent. It runs on Cloudflare Workers at:

https://hearts-rag-agent.andrewozimek01.workers.dev

## How it works

1. **Search:** the patient's question gets turned into an embedding with Gemini and compared to every guideline. The top 3 matches are kept. Today's conditions (AQI, heat) are not mixed into the search, because they pulled unrelated questions toward the air guidelines. They go to the answer prompt instead, and the guideline for the current AQI level (or an NWS heat alert) is always included when it applies.
2. **Attach:** those guidelines, the patient profile, and the live environment data go into the prompt.
3. **Write:** Gemini writes a short, plain-language answer and returns which guidelines it used.

## How the app uses it

The iOS app (`HEARTS Project/Services/HeartsAgentClient.swift`) sends:

```
POST /ask
{
  "question": "Is it safe to go for a walk today?",
  "patient": { "condition": "heart failure", "takesWaterPills": true },
  "environment": { "aqi": 162, "pm25": 70.1, "temperatureF": 88, "heatIndexF": 95 }
}
```

and gets back:

```
{ "answer": "...", "model": "...", "sources": [ { "id": "aqi-151-200", "title": "...", "source": "...", "score": 0.81 } ] }
```

## Guidelines

The `GUIDELINES` list at the top of `worker.js` is the knowledge base. They come from our "HEARTS Guidelines" spreadsheet (EPA, CDC, NIH MedlinePlus, and the State of Maine). Each guideline has the link to the page it came from, and the app shows that link under each answer.

## Digital twin

The agent also keeps a **digital twin** of each patient: who they are plus their last week of air and weather. It's saved in a Cloudflare D1 database connected to the worker as `DB`. The worker makes its own tables the first time (`patients` and `daily_readings`) and loads 3 demo patients with a pretend week.

From that week the twin adds up risk points (heart failure class, age, recent hospital stay, today's AQI, bad-air days this week, heat in the last 3 days, cold 3 to 5 days ago) and gives a level: low (0-2), medium (3-5), or high (6+), with the reasons. It's an estimate built from published research, not a medical prediction.

| Route | What it's for |
| --- | --- |
| `GET /twin/patients` | List of demo patients |
| `GET /twin?patientId=demo-a` | One patient's twin: profile, past week, risk |
| `POST /twin/reading` | Save today's air/weather: `{ "patientId": "demo-a", "environment": {...} }` |
| `POST /twin/whatif` | Risk if tomorrow had certain conditions: `{ "patientId": "demo-a", "tomorrow": { "aqi": 180, "temperatureF": 95, "heatIndexF": 105, "lowF": 70 } }` |
| `POST /twin/delete` | Delete a profile made in the app: `{ "patientId": "me-abc123" }`. Only `me-` profiles can be deleted, never the demo patients |
| `POST /retrieve` | Search only, no AI answer: `{ "question": "..." }` returns the 3 best-matching guideline ids. Used by `tests/retrieval-test.mjs` |
| `POST /twin/reset` | Put the demo patients' pretend weeks back |

`POST /ask` also takes `patientId`. When it's there, the agent adds the twin to the prompt and sends back `"twin": { "level", "reasons" }`. If the database is missing or down, chat still works without the twin.

### Setting up the database (one time)

1. Cloudflare dashboard > Storage & databases > D1 > Create database, name it `hearts-twin`.
2. Workers & Pages > `hearts-rag-agent` > Settings > Bindings > Add > D1 database. Variable name: `DB`, database: `hearts-twin`.
3. Deploy. Open `/` and check it says `"twinDatabase": true`.

## Deploying

Cloudflare dashboard > Workers & Pages > `hearts-rag-agent` > Edit code > paste `worker.js` > Deploy.
The `GEMINI_API_KEY` secret is set under Settings > Variables and secrets. Use fake patients only (free Gemini tier).
