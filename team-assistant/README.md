# Team Assistant: swap the model, keep the app

ACME's internal assistant offers chat and company knowledge (RAG) for every team. Version **1.0.0** answers with **Qwen3-8B**. Version **1.1.0** answers with **EuroLLM-9B-Instruct**, a European open-weight model trained on all 24 official EU languages. The two versions differ by **one line**. The app, its users, its chats and its knowledge base are untouched, and SUSE AI Factory gives you upgrade and roll-back between the versions.

**Watch for:** one change, no rework, no lock-in.

## How the "one change" works

```
Open WebUI ──(model: "assistant", always)──► LiteLLM ──► assistant ┬─► model-a  Qwen3-8B              (1.0.0)
   │                                            │                  └─► model-b  EuroLLM-9B-Instruct   (1.1.0)
   └─► Milvus (knowledge base)                  └─► embedding-model  Qwen3-Embedding-0.6B (never swapped → no re-indexing)
                                                        all served by SUSE vLLM in the same namespace
```

- **The alias.** The app knows one model name, `assistant`. It is set in Open WebUI (`DEFAULT_MODELS`) and never changes.
- **The active model.** It is the `model` of the `assistant` entry in LiteLLM's `proxy_config.model_list`. That is the one line that changes:
  ```diff
           - model_name: assistant
             litellm_params:
  -            model: openai/model-a
  +            model: openai/model-b
  ```
  The LiteLLM chart hashes its config into a `checksum/config` pod annotation, so a swap restarts **only the gateway**.
- **Side by side.** Both models are always running and published by their own names (`model-a`, `model-b`). Users can compare them in one Open WebUI chat before you switch.
- **Embeddings.** `embedding-model` is the same in both versions, so the knowledge base is never re-indexed.
- **Versions.** The swap is a Blueprint version (1.0.0 → 1.1.0). Upgrade and roll-back are SUSE AI Factory operations.

## Install 1.0.0

Follow the main [README](../README.md#install-a-blueprint). This Blueprint runs **three** models: one GPU each, or GPU sharing on one 80 GB-class GPU.

```bash
# management cluster
kubectl apply -f blueprint/team-assistant-1.0.0.yaml
# GPU cluster
scripts/secrets.sh
# then SUSE AI Factory → Blueprints → Team Assistant 1.0.0 → Install
```

Upload `data/ACME_Travel_Expense_Policy_2026.pdf` to a Knowledge collection and try the prompts in [`data/prompts.md`](data/prompts.md).

## Swap to 1.1.0

**In the UI:**
1. Open **Blueprints → Team Assistant → Edit**.
2. In the LiteLLM component's values, change the `assistant` entry's `model` from `openai/model-a` to `openai/model-b`.
3. **Save as New Version** 1.1.0.
4. Upgrade the workload to 1.1.0.

**Or from the command line**, which applies `blueprint/team-assistant-1.1.0.yaml` if it isn't there yet:

```bash
scripts/swap.sh status       # versions, workload phase, active model, pod ages
scripts/swap.sh to 1.1.0     # upgrade the workload
scripts/swap.sh rollback     # back to the last certified version
scripts/swap.sh reset        # back to 1.0.0 and delete blueprint 1.1.0
```

Set `MGMT_CONTEXT` (the management cluster) and `WL_CONTEXT` (the GPU cluster) if they aren't your current kubectl context.

Show that only one thing changed, and who answers now:

```bash
scripts/show-diff.sh         # exits non-zero if more than one line changed
scripts/proof.sh             # who answers "assistant", what restarted, what the app calls
```

## Verify

```bash
scripts/verify.sh files      # both versions parse and differ by exactly one line
scripts/verify.sh cluster    # pods running, alias + both models + embeddings answer
scripts/verify.sh rehearsal  # swap and roll back on the cluster, with assertions
```

`rehearsal` checks three things:
- the alias moves to `model-b` and back;
- Open WebUI isn't restarted;
- the cluster's two Blueprint versions differ by one line.

## Add another model

1. Add a `modelSpec` to the vLLM component, with its own `--served-model-name`, for example `model-c`.
2. Add a matching `model_list` entry in LiteLLM.

Any OpenAI-compatible endpoint works as an `api_base`, including one outside this namespace. If you use one, allow it in the NetworkPolicy.

## Egress

This Blueprint has the same lock-down as the Private Assistant. The NetworkPolicy `team-assistant-deny-external-egress` blocks external egress for every pod except vLLM, which needs Hugging Face on first start. To lock vLLM too once the weights are cached, see the Private Assistant's [Lock the models too](../private-assistant/README.md#lock-the-models-too).

## Clean up

Uninstall the workload in SUSE AI Factory. Then delete the namespace on the GPU cluster, and the Blueprints on the management cluster if you want:

```bash
kubectl delete ns team-assistant
kubectl delete blueprints.ai-factory.suse.com -l ai-factory.suse.com/blueprint-name=team-assistant
```

## Notes

- **No real data.** The policy document is synthetic.
- **Change the PostgreSQL password.** The LiteLLM database password in the Blueprint (`ChangeMe-litellm-db-password`) is a placeholder. Change it before using this anywhere real.
- **EuroLLM-9B context.** EuroLLM-9B has a 4,096-token context window. RAG with the default 5 chunks fits; long chats may not.
