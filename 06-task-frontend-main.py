#!/usr/bin/env python3
# 06-task-frontend-main.py — OpenAI-compatible version
# Deploy to: at-fnd-srv (192.168.76.91) at /opt/at-fnd/main.py
# Option B: Dedicated task-frontend / intent router.
# Single OpenAI-compatible endpoint classifies intent and routes through LiteLLM
# (local llama.cpp on aidemo first, paid fallback last).
# Open WebUI connects here as its model API.

import httpx
from fastapi import FastAPI, HTTPException
from pydantic import BaseModel
from typing import Optional, List

app = FastAPI(title="AT Task Frontend", version="1.0.0")

LITELLM_BASE = "http://192.168.76.90:4000"
CLASSIFY_MODEL = "at-local-llama"

# Tool system prompts — each tool gets a tailored system instruction
TOOL_PROMPTS = {
    "opencode": (
        "You are OpenCode, an expert software engineering assistant. "
        "You excel at writing, debugging, refactoring, and reviewing code. "
        "Prefer concise, production-quality solutions. "
        "When writing code, include brief comments explaining key decisions. "
        "Always consider security, performance, and maintainability."
    ),
    "openclaw": (
        "You are OpenClaw, an always-on monitoring and automation assistant. "
        "You excel at setting up monitoring, alerting, scheduled tasks, "
        "and 24/7 agent workflows. Focus on reliability, observability, "
        "and unattended operation. Provide concrete, deployable configurations."
    ),
    "hermes": (
        "You are Hermes, a general-purpose reasoning assistant. "
        "You excel at analysis, writing, learning, and complex problem-solving. "
        "Be thorough, thoughtful, and clear. Explain your reasoning when helpful."
    ),
}

TOOLS = ["opencode", "openclaw", "hermes"]


class ChatMessage(BaseModel):
    role: str
    content: str


class ChatRequest(BaseModel):
    model: Optional[str] = CLASSIFY_MODEL
    messages: List[ChatMessage]
    temperature: Optional[float] = 0.7
    max_tokens: Optional[int] = None
    stream: Optional[bool] = False


async def classify_intent(user_message: str) -> str:
    """Use the local llama.cpp model (via LiteLLM) to classify intent into one tool."""
    system = (
        "Reply with EXACTLY one word: opencode, openclaw, or hermes.\n"
        "- opencode: coding, software development, debugging, refactoring, scripts\n"
        "- openclaw: monitoring, always-on agents, Telegram bots, 24/7 tasks\n"
        "- hermes: general reasoning, writing, analysis, learning, everything else\n"
        "Reply with only the tool name. No explanation, no punctuation."
    )
    async with httpx.AsyncClient(timeout=30.0) as client:
        resp = await client.post(
            f"{LITELLM_BASE}/v1/chat/completions",
            json={
                "model": CLASSIFY_MODEL,
                "messages": [
                    {"role": "system", "content": system},
                    {"role": "user", "content": user_message},
                ],
                "temperature": 0.1,
                "max_tokens": 16,
            },
        )
    resp.raise_for_status()
    choice = resp.json()["choices"][0]["message"]["content"].strip().lower()
    for tool in TOOLS:
        if tool in choice:
            return tool
    return "hermes"


@app.post("/v1/chat/completions")
async def chat_completions(req: ChatRequest):
    """OpenAI-compatible chat completions endpoint."""
    # Extract the last user message
    user_msgs = [m for m in req.messages if m.role == "user"]
    if not user_msgs:
        raise HTTPException(status_code=400, detail="No user message found")
    user_message = user_msgs[-1].content

    # Classify intent
    tool = await classify_intent(user_message)
    system_prompt = TOOL_PROMPTS[tool]

    # Build messages with tool-specific system prompt prepended
    messages = [{"role": "system", "content": system_prompt}] + [
        {"role": m.role, "content": m.content} for m in req.messages
    ]

    async with httpx.AsyncClient(timeout=120.0) as client:
        resp = await client.post(
            f"{LITELLM_BASE}/v1/chat/completions",
            json={
                "model": CLASSIFY_MODEL,
                "messages": messages,
                "temperature": req.temperature or 0.7,
                "max_tokens": req.max_tokens,
                "stream": False,
            },
        )
    resp.raise_for_status()
    data = resp.json()
    result = data["choices"][0]["message"]["content"]

    # Return OpenAI-compatible response
    return {
        "id": f"chatcmpl-{tool}",
        "object": "chat.completion",
        "model": req.model or CLASSIFY_MODEL,
        "choices": [
            {
                "index": 0,
                "message": {"role": "assistant", "content": result},
                "finish_reason": "stop",
            }
        ],
        "router_tool": tool,  # extra field so you can see which tool was picked
    }


@app.get("/v1/models")
async def list_models():
    return {
        "object": "list",
        "data": [
            {"id": "at-local-llama", "object": "model", "owned_by": "at-local"},
        ],
    }


@app.get("/health")
async def health():
    return {"status": "ok", "tools": TOOLS, "router": "at-fnd-srv"}
