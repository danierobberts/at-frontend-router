#!/usr/bin/env bash
# 12-VERIFY-ALL.sh
# Run from any machine on the LAN
# Verifies every AT service is reachable and routing works.
set -euo pipefail

LLAMA="http://192.168.76.104:8080"   # aidemo llama-server
LLM="http://192.168.76.90:4000"        # at-llm-srv LiteLLM proxy
FND="http://192.168.76.91:3000"        # at-fnd-srv task-frontend (OpenAI-compatible)
OCD="http://192.168.76.92:4096"        # at-ocd-clt OpenCode
OCL="http://192.168.76.93:18789"       # at-ocl-clt OpenClaw
HER="http://192.168.76.94:8642"        # at-her-clt Hermes API
WEB="http://192.168.76.95:8080"        # at-web-srv Open WebUI

pass=0
fail=0

check() {
  local name="$1" url="$2" header="${3:-}"
  if [[ -n "$header" ]]; then
    if curl -sf -H "$header" "$url" >/dev/null 2>&1; then
      echo "  [OK] $name -> $url"
      pass=$((pass+1))
    else
      echo "  [FAIL] $name -> $url (unreachable)"
      fail=$((fail+1))
    fi
  elif curl -sf "$url" >/dev/null 2>&1; then
    echo "  [OK] $name -> $url"
    pass=$((pass+1))
  else
    echo "  [FAIL] $name -> $url (unreachable)"
    fail=$((fail+1))
  fi
}

echo "=== Service reachability ==="
check "aidemo llama-server"   "$LLAMA/v1/models"
check "LiteLLM proxy"         "$LLM/v1/models"
check "Task-frontend"         "$FND/health"
check "Task-frontend (OpenAI) " "$FND/v1/models"
check "OpenCode"              "$OCD/"
check "OpenClaw"              "$OCL/"
check "Hermes"                "$HER/v1/models" "Authorization: Bearer at-hermes-api-key"
check "Open WebUI"            "$WEB/"

echo ""
echo "=== Task routing tests via OpenAI-compatible frontend ==="

echo "--- Coding task (expect router_tool: opencode) ---"
resp=$(curl -s -X POST "$FND/v1/chat/completions" -H "Content-Type: application/json" \
  -d '{"model":"at-local-llama","messages":[{"role":"user","content":"Write a Python function to parse a CSV"}],"max_tokens":50}' \
  --max-time 60 2>&1)
echo "$resp" | python3 -c "import sys,json; d=json.load(sys.stdin); print('  router_tool:', d.get('router_tool')); print('  result:', d.get('choices',[{}])[0].get('message',{}).get('content','')[:100])" 2>/dev/null || echo "  $resp"

echo ""
echo "--- Monitoring task (expect router_tool: openclaw) ---"
resp=$(curl -s -X POST "$FND/v1/chat/completions" -H "Content-Type: application/json" \
  -d '{"model":"at-local-llama","messages":[{"role":"user","content":"24/7 disk space monitor with Telegram alerts"}],"max_tokens":50}' \
  --max-time 60 2>&1)
echo "$resp" | python3 -c "import sys,json; d=json.load(sys.stdin); print('  router_tool:', d.get('router_tool')); print('  result:', d.get('choices',[{}])[0].get('message',{}).get('content','')[:100])" 2>/dev/null || echo "  $resp"

echo ""
echo "--- General task (expect router_tool: hermes) ---"
resp=$(curl -s -X POST "$FND/v1/chat/completions" -H "Content-Type: application/json" \
  -d '{"model":"at-local-llama","messages":[{"role":"user","content":"Explain LXC vs Docker"}],"max_tokens":50}' \
  --max-time 60 2>&1)
echo "$resp" | python3 -c "import sys,json; d=json.load(sys.stdin); print('  router_tool:', d.get('router_tool')); print('  result:', d.get('choices',[{}])[0].get('message',{}).get('content','')[:100])" 2>/dev/null || echo "  $resp"

echo ""
echo "--- Direct Gemini Flash call (via proxy) ---"
resp=$(curl -s -X POST "$LLM/v1/chat/completions" -H "Content-Type: application/json" \
  -d '{"model":"at-paid-gemini-flash","messages":[{"role":"user","content":"Say hello in one word"}],"max_tokens":10}' \
  --max-time 60 2>&1)
echo "$resp" | python3 -c "import sys,json; d=json.load(sys.stdin); print('  result:', d.get('choices',[{}])[0].get('message',{}).get('content','')[:100])" 2>/dev/null || echo "  $resp"

echo ""
echo "=== Summary: $pass passed, $fail failed ==="
[[ $fail -eq 0 ]] && echo "ALL CHECKS PASSED" || echo "SOME CHECKS FAILED — review above"
