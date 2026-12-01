# Prompts

**Knowledge base:** `ACME_Travel_Expense_Policy_2026.pdf` (synthetic; `make_policy.py` regenerates it). In Open WebUI, upload it to **Workspace → Knowledge → "ACME Policies"**. Then attach the collection to the `assistant` model (Workspace → Models), or reference it with `#ACME Policies`. It is indexed **once**, with `embedding-model`. The swap never re-indexes it, because the embedding model doesn't change.

Before the swap, leave 2–3 chats in the sidebar. Their presence after the swap shows "same app, same history".

## 1. The app today (`assistant` → model-a, Qwen3-8B)

> What's the hotel limit in Munich during the Oktoberfest period, and who approves a EUR 4,000 trip?

Expected answer, with a citation: EUR 180 + 30% = **EUR 234 per night**, booked through the portal. A EUR 4,000 trip is approved by the **department head** (clauses 2.1, 2.2, 4.1).

## 2. Try before you switch (side by side: `model-a` | `model-b`)

In Open WebUI, click **+** next to the model picker to add a second model, pick `model-a` and `model-b`, then ask:

> Fasse die Hotelregeln für München und Mailand auf Deutsch zusammen, als kurze Liste.

(Summarise the hotel rules for Munich and Milan in German, as a short list.)

Both answer. EuroLLM is trained on all 24 official EU languages.

## 3. Same app, new model (`assistant` → model-b, EuroLLM-9B, after the swap)

Open the **same chat as step 1** from the sidebar. The history is there. Ask again:

> What's the hotel limit in Munich during the Oktoberfest period, and who approves a EUR 4,000 trip?

Same facts, with the citation, now answered by EuroLLM. Optional follow-up:

> Und jetzt dasselbe auf Polnisch, bitte.

(And now the same in Polish, please.)

## Tips

- The model chip in Open WebUI says `assistant` both before and after. That is the point: the app didn't change. `scripts/proof.sh` shows which model the gateway routes it to.
- Qwen3 streams a "Thinking" block; EuroLLM doesn't.
- EuroLLM-9B has a 4,096-token context: keep RAG at the default 5 chunks.
