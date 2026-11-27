#!/usr/bin/env python3
# 04-simple-proxy-main.py
# Deploy to: at-llm-srv (192.168.76.90) at /opt/at-proxy/main.py
# Simple OpenAI-compatible proxy.
# Routing order for default model (at-local-llama):
#   1. NVIDIA NIM free tier
#   2. Gemini free tier (rate-limited, no credits needed)
#   3. Local llama.cpp on aidemo (RTX 4000 Ada, $0)
#   4. Paid Gemini (last resort, capped at $6.00/day)
# Explicit model requests are honored directly.

import os
import httpx
from fastapi import FastAPI, HTTPException
from pydantic import BaseModel
from typing import Optional, List
from datetime import datetime

app = FastAPI(title="AT Simple Proxy", version="1.0.0")

# ── Configuration ──
LOCAL_BASE = "http://192.168.76.104:8080/v1"   # llama-server on aidemo

DAILY_BUDGET = 6.00  # $6/day hard cap on paid usage

# ── Free external tiers (tried first, in order) ──
FREE_MODELS = [
    # ── 1. NVIDIA NIM (free tier) ──
    {
        "name": "at-free-nvidia",
        "provider": "openai-compat",
        "api_base": "https://integrate.api.nvidia.com/v1",
        "api_key": os.getenv("NVIDIA_API_KEY", ""),
        "model": "nvidia/nemotron-3-ultra-550b-a55b",
    },
    # ── 2. Gemini free tier (rate-limited, no credits needed) ──
    {
        "name": "at-free-gemini-flash",
        "provider": "gemini",
        "api_base": "https://generativelanguage.googleapis.com/v1beta",
        "api_key": os.getenv("GEMINI_API_KEY", ""),
        "model": "gemini-flash-latest",
    },
]

# ── Paid models (last resort, capped at $6/day) ──
PAID_MODELS = {
    "at-paid-gemini-flash": {
        "provider": "gemini",
        "api_base": "https://generativelanguage.googleapis.com/v1beta",
        "api_key": os.getenv("GEMINI_API_KEY", ""),
        "model": "gemini-flash-latest",
    },
    # ── OpenRouter (external, paid) ──
    "at-paid-openrouter": {
        "provider": "openai-compat",
        "api_base": "https://openrouter.ai/api/v1",
        "api_key": os.getenv("OPENROUTER_API_KEY", ""),
        "model": "openrouter/auto",
    },
}

# ── Cost tracking (in-memory, resets daily) ──
_spend_today = 0.0
_spend_date = None

def _reset_daily_if_needed():
    global _spend_today, _spend_date
    today = datetime.utcnow().date()
    if _spend_date != today:
        _spend_today = 0.0
        _spend_date = today

def _estimate_cost(model: str, prompt_tokens: int, completion_tokens: int) -> float:
    """Rough cost estimate per 1k tokens."""
    rates = {
        "at-paid-gemini-flash": (0.000075, 0.000300),
        "at-paid-gemini-flash": (0.000075, 0.000300),
        "at-paid-openrouter":   (0.0000015, 0.000006),
    }
    in_rate, out_rate = rates.get(model, (0, 0))
    return (prompt_tokens / 1000) * in_rate + (completion_tokens / 1000) * out_rate


class ChatMessage(BaseModel):
    role: str
    content: str


class ChatRequest(BaseModel):
    model: str
    messages: List[ChatMessage]
    temperature: Optional[float] = 0.7
    max_tokens: Optional[int] = None
    stream: Optional[bool] = False


def _openai_to_gemini(messages: List[dict]) -> dict:
    """Convert OpenAI-format messages to Gemini generateContent format."""
    contents = []
    system_instruction = None
    for msg in messages:
        if msg["role"] == "system":
            system_instruction = msg["content"]
        elif msg["role"] == "user":
            contents.append({"role": "user", "parts": [{"text": msg["content"]}]})
        elif msg["role"] == "assistant":
            contents.append({"role": "model", "parts": [{"text": msg["content"]}]})
    body = {"contents": contents}
    if system_instruction:
        body["systemInstruction"] = {"parts": [{"text": system_instruction}]}
    return body


def _gemini_to_openai(resp_json: dict, model: str) -> dict:
    """Convert Gemini generateContent response to OpenAI chat.completions format."""
    candidates = resp_json.get("candidates", [])
    content = ""
    if candidates:
        parts = candidates[0].get("content", {}).get("parts", [])
        content = "".join(p.get("text", "") for p in parts)
    return {
        "id": f"chatcmpl-gemini-{abs(hash(content)) % 1000000}",
        "object": "chat.completion",
        "model": model,
        "choices": [
            {
                "index": 0,
                "message": {"role": "assistant", "content": content},
                "finish_reason": "stop",
            }
        ],
        "usage": {
            "prompt_tokens": 0,
            "completion_tokens": 0,
            "total_tokens": 0,
        },
    }


def _extract_content(resp_json: dict) -> str:
    """Extract text content from various provider response formats."""
    choices = resp_json.get("choices", [])
    if choices:
        msg = choices[0].get("message", {})
        content = msg.get("content")
        if content:
            return content
        # NVIDIA puts content in reasoning_content
        rc = msg.get("reasoning_content")
        if rc:
            return rc
        # OpenRouter puts reasoning in 'reasoning' field
        reasoning = msg.get("reasoning")
        if reasoning:
            return reasoning
    return ""


async def _call_provider(fm: dict, body: dict, req: ChatRequest) -> dict:
    """Call a single provider and return OpenAI-formatted response, or raise on error."""
    provider_name = fm.get("name", fm.get("model", "unknown"))
    async with httpx.AsyncClient(timeout=120.0) as client:
        if fm["provider"] == "gemini":
            gemini_body = _openai_to_gemini(body.get("messages", []))
            generation_config = {}
            if req.temperature is not None:
                generation_config["temperature"] = req.temperature
            if req.max_tokens is not None:
                generation_config["maxOutputTokens"] = req.max_tokens
            # Disable thinking mode to save tokens for actual response
            generation_config["thinking_config"] = {"thinking_budget": 0}
            if generation_config:
                gemini_body["generationConfig"] = generation_config
            resp = await client.post(
                f"{fm['api_base']}/models/{fm['model']}:generateContent",
                json=gemini_body,
                headers={"x-goog-api-key": fm["api_key"]},
            )
        else:
            # OpenAI-compatible (NVIDIA, OpenRouter)
            resp = await client.post(
                f"{fm['api_base']}/chat/completions",
                json={**body, "model": fm["model"]},
                headers={"Authorization": f"Bearer {fm['api_key']}"},
            )
        if resp.status_code == 200:
            data = resp.json()
            if fm["provider"] == "gemini":
                return _gemini_to_openai(data, provider_name)
            # Normalize OpenAI-compatible responses: NVIDIA uses reasoning_content
            content = _extract_content(data)
            if content:
                data["choices"][0]["message"]["content"] = content
            return data
        else:
            error_detail = f"Provider {provider_name} returned HTTP {resp.status_code}"
            try:
                err = resp.json()
                if "error" in err:
                    error_detail += f": {err['error'].get('message', '')}"
            except Exception:
                pass
            raise HTTPException(status_code=resp.status_code, detail=error_detail)


@app.get("/v1/models")
async def list_models():
    models = [
        {"id": "at-local-llama", "object": "model", "owned_by": "at-local"},
    ]
    for fm in FREE_MODELS:
        models.append({"id": fm["name"], "object": "model", "owned_by": "at-free"})
    for name in PAID_MODELS:
        models.append({"id": name, "object": "model", "owned_by": "at-paid"})
    return {"object": "list", "data": models}


@app.post("/v1/chat/completions")
async def chat_completions(req: ChatRequest):
    global _spend_today
    _reset_daily_if_needed()

    model = req.model
    body = req.model_dump(exclude_unset=True)

    # ── Explicit model request ──
    if model in PAID_MODELS:
        # Paid model explicitly requested — check budget, then call
        if _spend_today >= DAILY_BUDGET:
            raise HTTPException(
                status_code=429,
                detail=f"Daily paid budget of ${DAILY_BUDGET} exceeded.",
            )
        pm = PAID_MODELS[model]
        if not pm["api_key"]:
            raise HTTPException(
                status_code=400,
                detail=f"No API key configured for {model}.",
            )
        try:
            return await _call_provider(pm, body, req)
        except HTTPException:
            raise
        except Exception as e:
            raise HTTPException(status_code=502, detail=f"Paid model error: {str(e)}")

    if model in [fm["name"] for fm in FREE_MODELS]:
        # Free model explicitly requested — call directly
        fm = next(m for m in FREE_MODELS if m["name"] == model)
        if not fm["api_key"]:
            raise HTTPException(
                status_code=400,
                detail=f"No API key configured for {model}.",
            )
        try:
            return await _call_provider(fm, body, req)
        except HTTPException:
            raise
        except Exception as e:
            raise HTTPException(status_code=502, detail=f"Free model error: {str(e)}")

    # ── Default route (at-local-llama or any unknown model) ──
    # Priority: free external tiers → local llama.cpp → paid Gemini (last resort)

    # 1. Try free external tiers in order
    for fm in FREE_MODELS:
        if not fm["api_key"]:
            continue
        try:
            return await _call_provider(fm, body, req)
        except HTTPException as e:
            # If it's a config error (no key), skip; otherwise surface the error
            if e.status_code == 400:
                continue
            raise
        except Exception:
            continue  # try next free tier

    # 2. Try local llama.cpp
    try:
        async with httpx.AsyncClient(timeout=120.0) as client:
            resp = await client.post(
                f"{LOCAL_BASE}/chat/completions",
                json=body,
            )
        if resp.status_code == 200:
            return resp.json()
    except Exception:
        pass  # fall through to paid

    # 3. Paid Gemini as last resort (capped at $6/day)
    if _spend_today >= DAILY_BUDGET:
        raise HTTPException(
            status_code=429,
            detail=f"Daily paid budget of ${DAILY_BUDGET} exceeded. All free tiers and local model unavailable.",
        )
    # Try paid Gemini flash as last resort (capped at $6/day)
    for paid_name in ["at-paid-gemini-flash"]:
        pm = PAID_MODELS[paid_name]
        if not pm["api_key"]:
            continue
        try:
            data = await _call_provider(pm, body, req)
            usage = data.get("usage", {})
            cost = _estimate_cost(
                paid_name,
                usage.get("prompt_tokens", 0),
                usage.get("completion_tokens", 0),
            )
            _spend_today += cost
            return data
        except HTTPException:
            continue  # try next paid model
        except Exception:
            continue

    raise HTTPException(status_code=400, detail="All models unavailable")


@app.get("/health")
async def health():
    return {
        "status": "ok",
        "spend_today": round(_spend_today, 4),
        "budget": DAILY_BUDGET,
        "routing": "free-tiers → local → paid-gemini",
    }
