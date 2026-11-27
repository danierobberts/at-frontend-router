# Multi-Tool AI Frontend — Containerized Architecture

**Assessment date:** Mon Nov 23 2026  
**Proxmox host:** `192.168.76.10` (Debian 13, vmbr0 bridge)  
**aidemo PC:** `192.168.76.104` (i9-14900, 123Gi RAM, RTX 4000 Ada CUDA 13.2)  
**GB10:** Removed  
**OpenClaw LXC 420:** Does not exist (192.168.76.80 unreachable)

---

## 1. Current State Assessment

| Component | Location | State | Notes |
|-----------|----------|-------|-------|
| Proxmox host | 192.168.76.10 | Running | Debian 13, vmbr0 bridge, 10 LXCs + 1 VM |
| aidemo PC | 192.168.76.104 | Running | Bare metal Ubuntu, RTX 4000 Ada, no Docker |
| OpenCode | Proxmox VM 200 | Running | 2 cores / 4GB RAM / 32GB disk, guest agent not responding |
| OpenClaw | — | Not deployed | LXC 420 was planned, never created |
| Hermes | Local (`~/.hermes`) | Installed | Source in `~/development/hermes-agent` |
| llama.cpp | — | Not running | No llama-server on aidemo yet |
| Ollama | aidemo:11434 | Running | Proxied by `ollama_proxy.py` on :4000 |
| ai-demo | aidemo:8000 | Running | The Room Reads You FastAPI app |

**Key constraint:** The RTX 4000 Ada GPU is on aidemo, a **separate physical machine** from Proxmox. GPU passthrough into a Proxmox container is not practical across hosts.  
**Decision:** Run `llama-server` (llama.cpp CUDA) **bare metal on aidemo**, expose `http://192.168.76.104:8080/v1` to Proxmox containers over LAN.

---

## 2. Recommended Architecture

```
┌─────────────────────────────────────────────────────────────────────────┐
│                         USER (single chat frontend)                     │
│                    ┌─────────────────────────────┐                     │
│                    │   Task Router / Frontend    │  (LXC on Proxmox)   │
│                    │   classifies intent → tool  │                     │
│                    └───────────┬─────────────────┘                     │
└───────────────────────────────┼───────────────────────────────────────┘
                                │ API calls (task-specific)
        ┌───────────────────────┼───────────────────────┐
        ▼                       ▼                       ▼
┌─────────────┐       ┌─────────────┐       ┌─────────────┐
│   OpenCode  │       │   OpenClaw  │       │    Hermes   │
│  (coding)   │       │ (24/7 agent)│       │ (general)   │
│   LXC       │       │    LXC      │       │    LXC      │
└──────┬──────┘       └──────┬──────┘       └──────┬──────┘
       │                     │                     │
       └─────────────────────┼─────────────────────┘
                             ▼
                    ┌─────────────────┐
                    │  LiteLLM Proxy  │  (LXC on Proxmox :4000)
                    │  model router   │
                    └──────┬──────────┘
                           │
        ┌──────────────────┼──────────────────┐
        ▼                  ▼                  ▼
 ┌──────────┐      ┌──────────┐      ┌────────────────┐
 │ llama.cpp│      │OpenRouter│      │ OpenAI/Anthrop │
 │ (aidemo) │      │ (fallback│      │  (cost-capped) │
 │ :8080    │      │  external)│      │                │
 └──────────┘      └──────────┘      └────────────────┘
```

### Layer responsibilities

| Layer | Component | Responsibility |
|-------|-----------|----------------|
| **Frontend / Task Router** | Custom FastAPI or Hermes | Single chat entry; classifies task intent (code vs. monitor vs. general); dispatches to correct tool |
| **Inference Gateway** | LiteLLM Proxy | Single OpenAI-compatible endpoint; local-first routing; external fallback with cost caps |
| **Local Inference** | llama-server on aidemo | CUDA-accelerated llama.cpp on RTX 4000 Ada; `$0` local model serving |
| **Tools** | OpenCode / OpenClaw / Hermes | Each in its own LXC container; all point to LiteLLM for model inference |

---

## 3. Container Specification (LXC on Proxmox)

All containers: Debian 13 template, unprivileged, on `vmbr0`, static IPs from `192.168.76.11+`.

| VMID | Name | IP | Role | CPU | RAM | Disk | Ports |
|------|------|-----|------|-----|-----|------|-------|
| 420 | openclaw | 192.168.76.80 | OpenClaw agent (Telegram + Web UI) | 2 | 4GB | 20GB | 18789 |
| 421 | opencode | 192.168.76.81 | OpenCode coding agent | 2 | 4GB | 32GB | 4096 |
| 422 | hermes | 192.168.76.82 | Hermes general agent | 2 | 4GB | 32GB | — |
| 423 | litellm-router | 192.168.76.83 | LiteLLM Proxy (model gateway) | 2 | 2GB | 16GB | 4000 |
| 424 | task-frontend | 192.168.76.84 | Single chat frontend / task router | 1 | 2GB | 16GB | 3000 |

**Why LXC over VM:** LXC containers share the Proxmox host kernel, are lighter on RAM (important with 4 agents + router), and Proxmox manages them natively. The existing OpenCode VM (200) can be decommissioned once the LXC replacement is validated.

---

## 4. LiteLLM Proxy Configuration

File: `/etc/litellm/config.yaml` on the `litellm-router` container (192.168.76.83:4000).

```yaml
model_list:
  # ── PRIMARY: local llama.cpp on aidemo (RTX 4000 Ada, $0) ──
  - model_name: local-llama
    litellm_params:
      model: openai/llama-3.1-8b-instruct   # alias; actual model is whatever llama-server loads
      api_base: http://192.168.76.104:8080/v1
      api_key: "not-needed"
    model_info:
      id: local-llama
      cost_per_input_token: 0
      cost_per_output_token: 0

  # ── FALLBACK: OpenRouter (external models) ──
  - model_name: openrouter-auto
    litellm_params:
      model: openrouter/auto
      api_key: ${OPENROUTER_API_KEY}
    model_info:
      id: openrouter-auto
      cost_per_input_token: 0.0000015
      cost_per_output_token: 0.000006

  # ── FALLBACK: NVIDIA NIM (free tier, already used by OpenClaw) ──
  - model_name: nvidia-nemotron
    litellm_params:
      model: nvidia/nemotron-3-ultra-550b-a55b
      api_key: ${NVIDIA_API_KEY}
      api_base: https://integrate.api.nvidia.com/v1
    model_info:
      id: nvidia-nemotron
      cost_per_input_token: 0
      cost_per_output_token: 0

router:
  route_type: load-balance
  fallback_models:
    - local-llama           # try local first
    - openrouter-auto       # fall back to external
  model_settings:
    local-llama:
      tpm: 1000000
      rpm: 600
    openrouter-auto:
      max_budget: 10.00     # daily budget cap to prevent surprise spend
```

Each tool (OpenCode, OpenClaw, Hermes) is repointed to `http://192.168.76.83:4000` as its `base_url` with any API key.

---

## 5. Task Router / Frontend Design

The "single frontend that selects the correct tool" is the hardest piece. Two practical options:

### Option A: Hermes as the frontend (recommended, uses what's already installed)

Hermes already has subagent delegation, multiple chat interfaces (CLI, TUI, Web, Telegram), and a learning loop. Configure Hermes as the primary chat interface:

- User chats with Hermes
- Hermes has tool definitions for `delegate_to_opencode`, `delegate_to_openclaw`
- System prompt classifies intent: code tasks → OpenCode, monitoring/always-on → OpenClaw, general → Hermes handles directly
- All three share LiteLLM as the model backend

### Option B: Dedicated task-frontend container

A small FastAPI service (LXC 424) that:
1. Receives a natural-language task
2. Calls a lightweight classifier model (local llama.cpp) to determine intent
3. Forwards the task to the appropriate tool's API
4. Returns the result to the user

Intent categories:
- **coding** → OpenCode (`192.168.76.81:4096`)
- **monitoring/telegram/always-on** → OpenClaw (`192.168.76.80:18789`)
- **general/reasoning/learning** → Hermes (`192.168.76.82`)

I recommend starting with **Option A** (Hermes frontend) since Hermes is already built and running, then adding Option B if a lightweight dedicated router is desired.

---

## 6. llama-server on aidemo (bare metal)

Install on aidemo (`192.168.76.104`):

```bash
# On aidemo PC
wget https://github.com/ggerganov/llama.cpp/releases/download/bXXXX/llama-bXXXX-bin-ubuntu-x64-cuda.tar.gz
tar xzf llama-bXXXX-bin-ubuntu-x64-cuda.tar.gz
cd llama-bXXXX-bin-ubuntu-x64-cuda

# Download a model (example: Qwen2.5-Coder 14B, good for code + general)
wget https://huggingface.co/Qwen/Qwen2.5-Coder-14B-Instruct-GGUF/resolve/main/Qwen2.5-Coder-14B-Instruct-Q4_K_M.gguf

# Start server with CUDA offload, OpenAI-compatible endpoint
./llama-server -m Qwen2.5-Coder-14B-Instruct-Q4_K_M.gguf \
  -c 8192 \
  --host 0.0.0.0 \
  --port 8080 \
  --ctx-size 8192 \
  --gpu-layers 33 \
  --parallel 4
```

Verify: `curl http://192.168.76.104:8080/v1/models`

Create a systemd service so it survives reboots.

---

## 7. Implementation Roadmap

### Phase 1: Local inference on aidemo
1. Install llama-server on aidemo (bare metal, CUDA)
2. Download model(s) (Qwen2.5-Coder-14B is a good all-rounder)
3. Create systemd service for auto-start
4. Verify `http://192.168.76.104:8080/v1/models` from Proxmox

### Phase 2: LiteLLM Proxy on Proxmox
1. Create LXC 423 (`litellm-router`) on Proxmox
2. Install LiteLLM (`pip install litellm` or Docker)
3. Deploy `config.yaml` with local-llama primary, OpenRouter/NVIDIA fallback
4. Verify completions flow through to aidemo

### Phase 3: Repoint existing tools to LiteLLM
1. **OpenCode** (VM 200 → LXC 421): Set model base_url to `http://192.168.76.83:4000`
2. **OpenClaw** (new LXC 420): Deploy on Proxmox, point to LiteLLM (or keep NVIDIA NIM as secondary)
3. **Hermes** (new LXC 422): `hermes model` → custom provider pointing to LiteLLM

### Phase 4: Single frontend / task router
1. Deploy Hermes as primary chat frontend (Option A), OR
2. Build task-frontend LXC 424 with intent classification (Option B)
3. Test end-to-end: user asks a coding task → router → OpenCode → LiteLLM → llama.cpp on aidemo

---

## 8. Proxmox LXC Creation Template

```bash
# Run on Proxmox host (192.168.76.10)

# Example: litellm-router
pct create 423 local:vztmpl/debian-13-standard_13.6-1_amd64.tar.zst \
  --hostname litellm-router \
  --storage Disk2 \
  --rootfs Disk2:8 \
  --memory 2048 \
  --cores 2 \
  --net0 name=eth0,bridge=vmbr0,ip=192.168.76.83/24,gw=192.168.76.1 \
  --nameserver 192.168.76.1 \
  --searchdomain home.local \
  --onboot 1 \
  --unprivileged 1 \
  --start 1

# Repeat for 420 (openclaw), 421 (opencode), 422 (hermes), 424 (task-frontend)
# with appropriate IPs and resources from the table above.
```

---

## 9. Cost Control Summary

| Model | Source | Cost | When used |
|-------|--------|------|-----------|
| Local llama.cpp (Qwen2.5-Coder-14B) | aidemo RTX 4000 Ada | $0 | Primary — all tasks that fit |
| OpenRouter auto | External | ~$0.0015/1k tokens in | Fallback when local unavailable or task needs frontier model |
| NVIDIA NIM Nemotron | Free tier | $0 | OpenClaw's existing free option |

The `max_budget: 10.00` on OpenRouter prevents surprise spend. Local-first routing keeps daily cost near zero for routine tasks.

---

## Next Step

Would you like me to:
1. **Generate the Proxmox LXC deployment scripts** for all 5 containers?
2. **Draft the LiteLLM config + systemd service for llama-server on aidemo**?
3. **Design the Hermes-as-frontend delegation setup** (subagent routing to OpenCode/OpenClaw)?

Or do you want to adjust the architecture (e.g., install Docker on Proxmox instead of LXC, or run llama-server in a container on aidemo)?
