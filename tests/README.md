# HEARTS tests

No installs needed, just Node 18 or newer. Run from the repo root.

| Command | What it checks |
|---|---|
| `node tests/risk.test.mjs` | 40 hand-worked boundary tests of the risk score, 10,000 random patients (same answer twice, score equals the sum of its reasons), 30,000 "worse day" checks (making things worse never lowers the score), and all 501 AQI values 0-500 map to the right EPA guideline. The functions are read straight out of `rag-agent/worker.js`. |
| `node tests/safety-filter.test.mjs [file]` | How the app's keyword safety filter handles labeled patient-style messages. Default file `tests/safety-messages.json` (70 messages: 20 emergencies, 20 call-your-care-team, 30 routine); `tests/safety-messages-v2.json` is a second set (24 emergencies, 25 routine) written before the Dec 4 keyword update. This is a measurement, not pass/fail: a keyword list misses paraphrases. The keyword lists are read straight out of `AgentChatView.swift`. |

The messages were written by hand before running the filter. If you add keywords to the filter, add new test messages too, so the numbers don't just reflect keywords tuned to the test set.

Safety-filter history (Dec 4, 2026): before the keyword update the filter gave the 911 message to 10 of 20 emergencies in the first set and 0 of 24 in the v2 set. The update added about 50 emergency phrases (chest tightness and squeezing, heart attack wording, gasping, collapsed, unresponsive, blue lips, pink foam and similar). After it, v2 gives 15 of 24 emergencies the 911 message and 3 of 25 routine questions a false alarm; the first set now reads 20 of 20, but that number is inflated because its misses were used to pick keywords, so do not quote it. Some of the added phrases were chosen in the same sitting as the v2 messages, so v2 is not fully independent either. Fresh messages written by other people would be the real test.
