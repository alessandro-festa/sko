# SUSE AI Factory Blueprints: Private Assistant and Team Assistant

These are two ready-to-install [SUSE AI Factory](https://www.suse.com/products/ai/) Blueprints, built for SUSE SKO. Each one is a complete AI application, and each serves its own models on your GPU cluster. Nothing depends on shared models, private mirrors or patched charts.

| Blueprint | What it shows | Folder |
|---|---|---|
| **Private Assistant – Sensitive Data** | A RAG assistant over confidential documents. Personal data is masked before the model sees it, prompt injection is blocked, and the app can't send anything outside the cluster. | [`private-assistant/`](private-assistant/) |
| **Team Assistant** (1.0.0 → 1.1.0) | Swap the model, keep the app. One line, saved as a new Blueprint version, moves every user from one model to another. Chats, knowledge base and users are untouched, and you can roll back. | [`team-assistant/`](team-assistant/) |

Both are built only from **unmodified SUSE catalog charts**:

| Component | Chart (ClusterRepo / chart / version) | Role |
|---|---|---|
| SUSE vLLM | `application-collection` / `vllm` / 0.1.10 | Serves the chat and embedding models, behind the vLLM router |
| Milvus | `application-collection` / `milvus` / 5.0.25 | Vector store for the documents |
| LiteLLM | `suse-ai-registry` / `litellm` / 1.106.4 | AI gateway: one OpenAI-compatible endpoint, guardrails, model aliases |
| Open WebUI | `application-collection` / `open-webui` / 18.3.0 | Chat UI and document upload |

Each Blueprint uses these open-weight models from Hugging Face. None is gated, so no token is needed:

| Name in the gateway | Model | Licence | Used by |
|---|---|---|---|
| `model-a` | [Qwen/Qwen3-8B](https://huggingface.co/Qwen/Qwen3-8B) | Apache-2.0 | both |
| `model-b` | [utter-project/EuroLLM-9B-Instruct](https://huggingface.co/utter-project/EuroLLM-9B-Instruct) | Apache-2.0 | Team Assistant |
| `embedding-model` | [Qwen/Qwen3-Embedding-0.6B](https://huggingface.co/Qwen/Qwen3-Embedding-0.6B) | Apache-2.0 | both |

## Prerequisites

- **SUSE AI Factory** on your Rancher management cluster, with the **Application Collection** (`application-collection`) and **SUSE AI registry** (`suse-ai-registry`) repositories configured and authenticated.
- **A GPU cluster** managed by that Rancher, with the NVIDIA GPU Operator. It provides the `nvidia` RuntimeClass and `nvidia.com/gpu` resources.
  - Every model asks for `nvidia.com/gpu: 1`. Give it **one GPU per model**: 2 for the Private Assistant, 3 for the Team Assistant. Or enable **GPU sharing (time-slicing)** so all models fit on one GPU.
  - `gpuMemoryUtilization` is set so all the models share one **80 GB-class GPU**: 0.45 + 0.1 for the Private Assistant, 0.4 + 0.4 + 0.1 for the Team Assistant. For smaller GPUs, lower these values (and `maxModelLen`) in the vLLM component's values.
- **A default StorageClass.** Model caches (40 Gi per chat model), Milvus, MinIO, etcd, PostgreSQL and Open WebUI all use PVCs.
- **An ingress controller** for the Open WebUI host, and a **CNI that enforces NetworkPolicy** (RKE2's Canal or Calico do; flannel alone doesn't).
- **Outbound access on the first install.** vLLM needs `huggingface.co` to download the weights. The nodes need `dp.apps.rancher.io`, `registry.suse.com` and `mcr.microsoft.com` (Presidio) to pull images.
- `kubectl`, `jq`, `yq` and `openssl` on your workstation, for the helper scripts.

## Install a Blueprint

1. **Add the Blueprint to SUSE AI Factory.** Either apply it on the **management cluster**:
   ```bash
   kubectl apply -f private-assistant/blueprint/private-assistant-1.0.0.yaml
   ```
   or import the YAML file in the SUSE AI Factory UI (**Blueprints**).
2. **Create the gateway credentials** on the **GPU cluster**, in the Blueprint's namespace, before installing:
   ```bash
   private-assistant/scripts/secrets.sh      # or team-assistant/scripts/secrets.sh
   ```
   This creates the namespace and the `litellm-credentials` Secret (`PROXY_MASTER_KEY`, `LITELLM_SALT_KEY`, `UI_USERNAME`, `UI_PASSWORD`). A copy is kept in `.credentials/`, which is git-ignored.
3. **Review the values.** In SUSE AI Factory, open the Blueprint and check the component values. Set the Open WebUI ingress `host` (`private-assistant.local` / `team-assistant.local` by default) and the vLLM GPU settings for your hardware.
4. **Install it on your GPU cluster** from SUSE AI Factory (**Blueprints → Install**). The first start takes a few minutes while vLLM downloads the weights. The other pods retry until the models are up, because the components start in any order.
5. **Open `https://<host>`.** The first account you create becomes the admin. After that, public sign-up is off.
6. **Try it** with the sample document and the prompts in each folder's `data/prompts.md`, then run `scripts/verify.sh`.

Each folder's README has the details: architecture, what to show, verification and clean-up.

## Repository layout

```
private-assistant/
  blueprint/private-assistant-1.0.0.yaml
  data/        synthetic M&A contract (PDF + generator) and prompts
  scripts/     secrets.sh, verify.sh, proof.sh (egress proof), neuvector.sh (SUSE Security)
team-assistant/
  blueprint/team-assistant-1.0.0.yaml, team-assistant-1.1.0.yaml
  data/        synthetic travel & expense policy (PDF + generator) and prompts
  scripts/     secrets.sh, swap.sh, show-diff.sh, verify.sh, proof.sh
```

## Status

All three Blueprint files have been checked as follows:
- each component renders with `helm template` against the exact catalog chart versions, using the Blueprint's values;
- each passes SUSE AI Factory's Blueprint schema rules (required fields, unique charts and releases, namespaces, vendors).

The original SKO versions ran on a GPU workstation with shared models. These self-contained versions haven't been installed on a live cluster yet. Please open an issue if something doesn't come up.

## Licence

Apache-2.0, see [LICENSE](LICENSE). The sample documents are synthetic: every name, company and number is invented.
