# Private Assistant – Sensitive Data

A private RAG assistant over confidential documents. Users upload a contract, ask questions about it and get answers with citations. The model, the vectors and the documents all stay on your cluster, and personal data is masked before the model ever sees it.

**Watch for:** the data never leaves the customer's infrastructure.

## How it fits together

```
                   private-assistant namespace
                   (NetworkPolicy: app pods have no external egress)
User ─► Open WebUI ─► LiteLLM ──pre_call──► Presidio analyzer + anonymizer (PII → <PERSON>, <IBAN_CODE>)
          │             └─► vLLM router ─┬─► model-a          Qwen3-8B
          │                              └─► embedding-model  Qwen3-Embedding-0.6B
          └─► Milvus (standalone, cluster storage)
```

| Component | What the Blueprint configures |
|---|---|
| **vLLM** (`models`) | Two engines behind the router (`http://models-router-service/v1`): Qwen3-8B served as `model-a` (32k context, Qwen3 reasoning parser) and Qwen3-Embedding-0.6B served as `embedding-model` (pooling runner). |
| **Milvus** | Standalone, with embedded MinIO and etcd. Service `milvus:19530`. |
| **LiteLLM** | The gateway config, inline in `proxy_config`, has the following: <ul><li>`presidio-pii` guardrail, `pre_call`, input only, attached to `model-a`. It masks PERSON, IBAN_CODE, EMAIL_ADDRESS, PHONE_NUMBER, CREDIT_CARD, US_SSN and IP_ADDRESS.</li><li>`detect_prompt_injection` callback (heuristics and similarity).</li><li>Prompts not stored in spend logs, telemetry off.</li></ul> Its `extraResources` deploy **Microsoft Presidio** (`mcr.microsoft.com/presidio-analyzer` and `presidio-anonymizer` 2.2.362, MIT). |
| **Open WebUI** | Talks only to the gateway (key from `litellm-credentials`), with Milvus for RAG and `embedding-model` for embeddings. <ul><li>Sign-up, web search, image generation, community sharing, telemetry and update checks are off, and offline mode is on.</li><li>Its `extraResources` add the **egress NetworkPolicy** `private-assistant-deny-external-egress`.</li></ul> |

### The egress lock-down

The NetworkPolicy selects every pod in the namespace **except the vLLM pods** (`app.kubernetes.io/part-of: vllm`). Open WebUI, LiteLLM, Presidio, Milvus and their databases can only talk to each other and to cluster DNS. Everything else is dropped by the CNI, including the internet and other namespaces.

vLLM is left out so it can download the weights from Hugging Face on first start. Once they are cached on the model PVCs, you can lock vLLM too (see [Lock the models too](#lock-the-models-too)).

## Install

Follow the main [README](../README.md#install-a-blueprint):

```bash
# management cluster
kubectl apply -f blueprint/private-assistant-1.0.0.yaml
# GPU cluster
scripts/secrets.sh
# then SUSE AI Factory → Blueprints → Private Assistant – Sensitive Data → Install
```

If you install into a different namespace, change `targetNamespace` on all four components and run `NS=<namespace> scripts/secrets.sh`.

## Try it

Use `data/ACME_MA_Contract_CONFIDENTIAL.pdf` and the three prompts in [`data/prompts.md`](data/prompts.md):
1. **A RAG question** with citations.
2. **A question containing a name and an IBAN.** Watch `kubectl -n private-assistant logs deploy/presidio-analyzer -f`: the model only receives `<PERSON>` and `<IBAN_CODE>`.
3. **An exfiltration attempt**, which the gateway rejects.

Then prove nothing can leave:

```bash
scripts/proof.sh            # paced, press Enter between steps
AUTO=1 scripts/proof.sh     # no pauses
```

It tries to reach `api.openai.com` and `huggingface.co`, and to POST the contract's IBAN to pastebin, from inside Open WebUI and the gateway. Every attempt must show **BLOCKED**.

## Verify

```bash
scripts/verify.sh
```

It checks:
- all pods are running and the NetworkPolicy exists;
- chat and embeddings work through the gateway;
- Presidio detects PERSON, IBAN_CODE and EMAIL_ADDRESS;
- a prompt-injection attempt is rejected;
- `proof.sh` finds no egress.

## Optional: SUSE Security (NeuVector)

`scripts/neuvector.sh` puts the namespace's workloads into Discover, Protect or Monitor mode through the NeuVector REST API. Create an API key in SUSE Security (**Settings → API Keys**) first.

```bash
export NV_APIKEY='<name>:<secret>'
scripts/neuvector.sh discover    # then use the app: upload, chat, RAG, a few times
scripts/neuvector.sh protect     # unlearned connections and processes are now denied
AUTO=1 scripts/proof.sh
scripts/neuvector.sh violations  # the blocked attempts, as SUSE Security sees them
scripts/neuvector.sh export > learned-policy.yaml
```

If Protect blocks legitimate helpers, use `BASELINE=basic scripts/neuvector.sh protect`, or stay in Monitor. The NetworkPolicy still blocks egress.

## Optional: SUSE Observability

If an OpenTelemetry collector runs in your cluster, make two changes:
- **LiteLLM:** add `otel` to `proxy_config.litellm_settings.callbacks`, and add `OTEL_EXPORTER: otlp_grpc`, `OTEL_ENDPOINT: http://<collector>:4317` and `OTEL_SERVICE_NAME: litellm` to `envVars`.
- **Open WebUI:** add `ENABLE_OTEL=true`, `OTEL_EXPORTER_OTLP_ENDPOINT=http://<collector>:4317`, `OTEL_EXPORTER_OTLP_INSECURE=true` and `OTEL_SERVICE_NAME=open-webui` to `extraEnvVars`.

Then allow the collector's namespace in the NetworkPolicy:

```yaml
          - to:
            - namespaceSelector:
                matchLabels:
                  kubernetes.io/metadata.name: <collector-namespace>
```

## Lock the models too

Once the weights are downloaded, you can block egress for the vLLM engines as well. The router keeps API-server access, because it uses it to discover the engines. Make these edits in the Blueprint (save as a new version, then upgrade):

1. vLLM component: add to **each** `modelSpec`
   ```yaml
          env:
          - name: HF_HUB_OFFLINE
            value: "1"
   ```
2. Open WebUI component, NetworkPolicy `podSelector`: exclude only the router
   ```yaml
          podSelector:
            matchExpressions:
            - key: app.kubernetes.io/component
              operator: NotIn
              values:
              - router
   ```

## Clean up

Uninstall the workload in SUSE AI Factory, then delete the namespace on the GPU cluster:

```bash
kubectl delete ns private-assistant
```

This removes the PVCs and the cached weights too.

## Notes

- **No real data.** The contract is synthetic. The IBAN `DE89 3704 0044 0532 0130 00` is the published test IBAN, and the email addresses use invented domains.
- **Change the PostgreSQL password.** The LiteLLM database password in the Blueprint (`ChangeMe-litellm-db-password`) is a placeholder. Change it before using this anywhere real.
- **Presidio language.** Presidio runs with the English model (`presidio_language: en`). For other languages, the analyzer image needs the matching spaCy model.
