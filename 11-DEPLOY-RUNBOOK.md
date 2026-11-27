# AT Project — Deployment Runbook (all new, nothing reused)

## Order of execution

| Step | File | Run on | What it does |
|------|------|--------|--------------|
| 1 | `01-create-proxmox-containers.sh` | Proxmox host `192.168.76.10` | Creates 6 LXC containers (VMID 430-435) |
| 2 | `02-bootstrap-common.sh` | Inside each LXC (430-435) | Base OS + `atuser` |
| 3 | `03-aidemo-llama-server.sh` | aidemo PC `192.168.76.104` | llama-server CUDA + Qwen2.5-Coder-14B GGUF |
| 4 | `04-litellm-config.yaml` → `/opt/at-llm/config.yaml` | at-llm-srv (430) | LiteLLM routing config (local-first, $6/day paid cap) |
| 5 | `05-litellm-service.sh` | at-llm-srv (430) | Install + start LiteLLM on :4000 |
| 6 | `06-task-frontend-main.py` → `/opt/at-fnd/main.py` | at-fnd-srv (431) | Option B OpenAI-compatible task-frontend router |
| 7 | `07-task-frontend-service.sh` | at-fnd-srv (431) | Start FastAPI frontend on :3000 |
| 8 | `08-opencode-config.sh` | at-ocd-clt (432) | OpenCode → LiteLLM, server on :4096 |
| 9 | `09-openclaw-config.sh` | at-ocl-clt (433) | OpenClaw → LiteLLM, gateway on :18789 |
| 10 | `10-hermes-config.sh` | at-her-clt (434) | Hermes → LiteLLM, API on :8642 |
| 11 | `13-openwebui-docker.sh` | at-web-srv (435) | Docker + Open WebUI on :8080 |

## Prerequisites before starting

- Proxmox host `192.168.76.10` accessible via SSH as root
- aidemo PC `192.168.76.104` accessible via SSH as `danier`
- `sudo` works without password on both
- Debian 13 template available on Proxmox (`local:vztmpl/debian-13-standard_13.6-1_amd64.tar.zst`)
- Storage `Disk2` exists on Proxmox

## Step 1 — Create containers (Proxmox host)

```bash
ssh root@192.168.76.10
# upload 01-create-proxmox-containers.sh, then:
bash 01-create-proxmox-containers.sh
```

Note: VMID 435 (`at-web-srv`) is created separately — the script creates 430-434; 435 is created manually with nesting enabled.

## Step 2 — Bootstrap each container (inside each LXC)

```bash
# On each container as root:
bash 02-bootstrap-common.sh
```

Repeat for VMID 430, 431, 432, 433, 434, 435.

## Step 3 — llama-server on aidemo (aidemo PC)

```bash
ssh danier@192.168.76.104
# upload 03-aidemo-llama-server.sh, then:
bash 03-aidemo-llama-server.sh
```

Verify: `curl -s http://192.168.76.104:8080/v1/models`

## Step 4-5 — LiteLLM Proxy (at-llm-srv)

```bash
# Inside at-llm-srv as atuser:
# Inside at-llm-srv as atuser:
# Copy 04-simple-proxy-main.py to /opt/at-proxy/main.py
# Edit /opt/at-proxy/.env with your GEMINI_API_KEY, OPENROUTER_API_KEY and NVIDIA_API_KEY
bash 05-litellm-service.sh
```

Verify: `curl -s http://192.168.76.90:4000/v1/models`

## Step 6-7 — Task-frontend (at-fnd-srv)

```bash
# Inside at-fnd-srv as atuser:
# Copy 06-task-frontend-main.py to /opt/at-fnd/main.py
bash 07-task-frontend-service.sh
```

Verify: `curl -s http://192.168.76.91:3000/health`

Test OpenAI-compatible endpoint:
```bash
curl -s -X POST http://192.168.76.91:3000/v1/chat/completions \
  -H "Content-Type: application/json" \
  -d '{"model":"at-local-llama","messages":[{"role":"user","content":"hi"}]}'
```

## Step 8-10 — Tool containers

Run each config script inside its respective container:
- `08-opencode-config.sh` → at-ocd-clt (432)
- `09-openclaw-config.sh` → at-ocl-clt (433)
- `10-hermes-config.sh` → at-her-clt (434)

## Step 11 — Open WebUI (at-web-srv)

Container 435 is created manually on Proxmox with nesting enabled:

```bash
# On Proxmox host:
pct create 435 local:vztmpl/debian-13-standard_13.6-1_amd64.tar.zst \
  --hostname at-web-srv --storage Disk2 --rootfs Disk2:16 \
  --memory 2048 --cores 2 \
  --net0 name=eth0,bridge=vmbr0,ip=192.168.76.95/24,gw=192.168.76.1 \
  --nameserver 192.168.76.1 --searchdomain home.local \
  --onboot 1 --unprivileged 1 --start 1
pct set 435 --features nesting=1
pct stop 435 && pct start 435
```

Then inside at-web-srv:
```bash
bash 02-bootstrap-common.sh   # base OS + atuser
bash 13-openwebui-docker.sh   # Docker + Open WebUI
```

Verify: `curl -sf http://192.168.76.95:8080/`

## Open WebUI configuration

1. Open `http://192.168.76.95:8080` in your browser
2. Create an account (signup is enabled)
3. Go to **Settings → Connections**
4. Set **OpenAI API Base URL** to: `http://192.168.76.91:3000/v1`
5. Leave **API Key** blank (no auth required)
6. Set **Model** to: `at-local-llama`
7. Start chatting — the task-frontend will classify your intent and route to OpenCode / OpenClaw / Hermes automatically

## End-to-end test

```bash
# Coding task → routes to OpenCode via task-frontend
curl -s -X POST http://192.168.76.91:3000/v1/chat/completions \
  -H "Content-Type: application/json" \
  -d '{"model":"at-local-llama","messages":[{"role":"user","content":"Write a Python CSV parser"}],"max_tokens":100}' \
  --max-time 60 | python3 -c "import sys,json; d=json.load(sys.stdin); print('TOOL:', d.get('router_tool'))"

# Monitoring task → routes to OpenClaw
curl -s -X POST http://192.168.76.91:3000/v1/chat/completions \
  -H "Content-Type: application/json" \
  -d '{"model":"at-local-llama","messages":[{"role":"user","content":"24/7 disk space monitor with Telegram alerts"}],"max_tokens":100}' \
  --max-time 60 | python3 -c "import sys,json; d=json.load(sys.stdin); print('TOOL:', d.get('router_tool'))"

# General task → routes to Hermes
curl -s -X POST http://192.168.76.91:3000/v1/chat/completions \
  -H "Content-Type: application/json" \
  -d '{"model":"at-local-llama","messages":[{"role":"user","content":"Explain LXC vs Docker"}],"max_tokens":100}' \
  --max-time 60 | python3 -c "import sys,json; d=json.load(sys.stdin); print('TOOL:', d.get('router_tool'))"
```

Each response includes `"router_tool": "opencode" | "openclaw" | "hermes"` to confirm routing.

## Cost control (enforced by LiteLLM)

Routing order for the default model (`at-local-llama`):

1. **NVIDIA NIM free tier** — first, $0 (Nemotron 3 Ultra via integrate.api.nvidia.com)
2. **Gemini free tier** — second, rate-limited, no credits needed (`gemini-flash-latest` via generativelanguage.googleapis.com)
   - Your GBP 4.79/month subscription does NOT include API credits
   - To use Gemini API, you need separate Google Cloud billing with prepayment credits
3. **Local llama.cpp** (aidemo RTX 4000 Ada) — third, $0, truly unlimited
4. **Paid Gemini Flash** — last resort, capped at **$6.00/day** combined spend
5. **OpenRouter auto** — final fallback, capped at **$6.00/day** combined spend (needs API key)

Available models:
- `at-local-llama` — routes through the priority chain above
- `at-free-nvidia` — NVIDIA NIM Nemotron 3 Ultra (free tier)
- `at-free-gemini-flash` — Gemini Flash (free tier, rate-limited)
- `at-paid-gemini-flash` — Gemini Flash (paid, capped at $6/day)
- `at-paid-openrouter` — OpenRouter auto (paid, capped at $6/day, needs API key)

If all free tiers and local model are unavailable, paid models are used as a last resort and spending is hard-capped at $6/day combined across all paid models. Once the cap is reached, paid models stop until the budget resets; free tiers and local model continue working.
