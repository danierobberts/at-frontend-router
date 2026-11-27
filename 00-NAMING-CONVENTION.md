# AT Project — Naming Convention & Tags

**Hostname pattern:** `at-{function}-{role}`
- `at` = AI Tools project prefix
- `function` = `llm` | `fnd` | `ocd` | `ocl` | `her` | `web`
- `role` = `srv` (server) | `clt` (client/tool)

**Proxmox LXC tags:** `ai-tools` plus one role tag per container.

## Inventory (all new containers — nothing reused)

| VMID | Hostname | IP | Role | Tags | Purpose |
|------|----------|-----|------|------|---------|
| 430 | `at-llm-srv` | 192.168.76.90 | LiteLLM Proxy / model gateway | ai-tools, llm-router | Single inference gateway; routes to local llama.cpp first, paid models last |
| 431 | `at-fnd-srv` | 192.168.76.91 | Task-frontend / intent router | ai-tools, frontend | Option B single chat entry; classifies intent, forwards to correct tool |
| 432 | `at-ocd-clt` | 192.168.76.92 | OpenCode coding agent | ai-tools, agent, coding | Software development, debugging, refactoring |
| 433 | `at-ocl-clt` | 192.168.76.93 | OpenClaw always-on agent | ai-tools, agent, monitoring | 24/7 tasks, Telegram bots, monitoring |
| 434 | `at-her-clt` | 192.168.76.94 | Hermes general agent | ai-tools, agent, general | General reasoning, writing, analysis |
| 435 | `at-web-srv` | 192.168.76.95 | Open WebUI chat interface | ai-tools, webui | Open WebUI frontend connecting to task-frontend |

**External host:**
- aidemo PC `192.168.76.104` — bare metal `llama-server` (CUDA, RTX 4000 Ada), systemd service `at-llama-server`

**Rule:** No existing configs are reused. Every container, service, and config file is created fresh under this convention.
