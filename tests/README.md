# HEARTS tests

No installs needed, just Node 18 or newer. Run from the repo root.

| Command | What it checks |
|---|---|
| `node tests/risk.test.mjs` | 40 hand-worked boundary tests of the risk score, 10,000 random patients (same answer twice, score equals the sum of its reasons), 30,000 "worse day" checks (making things worse never lowers the score), and all 501 AQI values 0-500 map to the right EPA guideline. The functions are read straight out of `rag-agent/worker.js`. |
| `node tests/safety-filter.test.mjs` | How the app's keyword safety filter handles 70 labeled patient-style messages in `tests/safety-messages.json` (20 emergencies, 20 call-your-care-team, 30 routine). This is a measurement, not pass/fail: a keyword list misses paraphrases like "my chest feels tight". The keyword lists are read straight out of `AgentChatView.swift`. |

The messages were written by hand before running the filter. If you add keywords to the filter, add new test messages too, so the numbers don't just reflect keywords tuned to the test set.
