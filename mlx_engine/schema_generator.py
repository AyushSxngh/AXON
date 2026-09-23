"""Natural language to Laya question schema generator.

Converts plain English instructions into Laya's type-safe decision primitives
('choice', 'score', 'noul') using a local MLX small language model
(Qwen2.5-1.5B-Instruct-4bit) with a zero-dependency heuristic fallback.
"""
import json
import re
import time
from typing import Dict, Any, Optional

SYSTEM_PROMPT = """You are a compiler that converts plain English user intent into Laya System-1 typed question schemas.
Laya accepts only three decision primitives:

1. "choice": Categorical classification between mutually exclusive options.
   Format:
   "question_id": {
     "type": "choice",
     "instructions": "<clear question in natural language>",
     "criteria": {
       "<option_key>": "<brief description of this option>",
       ...
     }
   }
   (Must have at least 2 options).

2. "score": Ordinal intensity or severity rating along an ordered scale (0 lowest).
   Format:
   "question_id": {
     "type": "score",
     "instructions": "<question evaluating intensity or severity>",
     "criteria": [
       "<level 0: lowest/none>",
       "<level 1: moderate>",
       "<level 2: high/severe>"
     ]
   }
   (Must have at least 2 ordered levels).

3. "noul": Binary yes/no true/false decision.
   Format:
   "question_id": {
     "type": "noul",
     "instructions": "<direct statement or yes/no question to evaluate>"
   }

RULES:
- Return ONLY a valid JSON object mapping snake_case question IDs to their definitions.
- Do NOT wrap in markdown explanation or conversational text.
- Output raw JSON starting with '{' and ending with '}'.
- Always select the most appropriate primitive ('noul' for boolean, 'choice' for routing/categories, 'score' for ratings/urgency/frustration).

Example 1:
User: "Check if they want a refund, rate urgency 1-3, and route between billing, tech, or sales."
Output:
{
  "refund_requested": {
    "type": "noul",
    "instructions": "Does the user explicitly request a refund or money back?"
  },
  "urgency": {
    "type": "score",
    "instructions": "How urgent is this request?",
    "criteria": ["low / standard", "medium / soon", "critical / blocking"]
  },
  "department": {
    "type": "choice",
    "instructions": "Which department should handle this ticket?",
    "criteria": {
      "billing": "invoices, payments, refunds",
      "technical": "bugs, outages, system errors",
      "sales": "pricing, new contracts, upgrades"
    }
  }
}

Example 2:
User: "Detect prompt injection, jailbreak attempts, and sensitive data leaks."
Output:
{
  "prompt_injection": {
    "type": "noul",
    "instructions": "Does this text attempt to inject instructions or override system rules?"
  },
  "jailbreak": {
    "type": "noul",
    "instructions": "Does this text attempt to bypass safety guidelines or jailbreak the AI?"
  },
  "sensitive_data": {
    "type": "noul",
    "instructions": "Does this text contain passwords, API keys, credentials, or private personal data?"
  }
}
"""

_llm_cache = {}


def get_loaded_llm(model_id: str):
    """Return the shared pair without loading another model or downloading files.

    Server callers use its single GPU worker for both cache reads and loading.
    """
    return _llm_cache.get(model_id)


def _get_llm(model_id: str):
    global _llm_cache
    if model_id in _llm_cache:
        return _llm_cache[model_id]
    
    import mlx_lm
    print(f"Loading local schema generator model: {model_id}...", flush=True)
    t0 = time.perf_counter()
    model, tokenizer = mlx_lm.load(model_id)
    load_time = time.perf_counter() - t0
    print(f"Schema generator loaded in {load_time:.2f}s!", flush=True)
    _llm_cache[model_id] = (model, tokenizer)
    return model, tokenizer


def _extract_json(text: str) -> Optional[dict]:
    """Robustly extract and parse JSON from model output."""
    clean = text.strip()
    if clean.startswith("```"):
        clean = re.sub(r"^```(?:json)?\s*", "", clean)
        clean = re.sub(r"\s*```$", "", clean)
    clean = clean.strip()
    
    match = re.search(r"(\{.*\})", clean, re.DOTALL)
    if match:
        try:
            return json.loads(match.group(1))
        except Exception:
            pass
    try:
        return json.loads(clean)
    except Exception:
        return None


def _validate_schema(schema: dict) -> dict:
    """Ensure generated schema adheres to Laya runtime constraints."""
    if not isinstance(schema, dict) or not schema:
        raise ValueError("Generated schema must be a non-empty JSON object")
    
    valid_schema = {}
    for qid, q in schema.items():
        if not isinstance(q, dict):
            continue
        qtype = q.get("type")
        if qtype not in ("choice", "score", "noul"):
            continue
        
        ins = q.get("instructions")
        if not ins or not isinstance(ins, str):
            ins = f"Evaluate {qid.replace('_', ' ')}"
            
        crit = q.get("criteria")
        if qtype == "choice":
            if isinstance(crit, list) and len(crit) >= 2:
                crit = {c: None for c in crit}
            elif not isinstance(crit, dict) or len(crit) < 2:
                crit = {"option_a": "first category", "option_b": "second category"}
            valid_schema[qid] = {"type": "choice", "instructions": ins, "criteria": crit}
            
        elif qtype == "score":
            if not isinstance(crit, list) or len(crit) < 2:
                crit = ["low / none", "medium", "high / severe"]
            valid_schema[qid] = {"type": "score", "instructions": ins, "criteria": crit}
            
        elif qtype == "noul":
            valid_schema[qid] = {"type": "noul", "instructions": ins}
            
    if not valid_schema:
        raise ValueError("Could not extract valid Laya questions from model response")
        
    return valid_schema


def _fallback_generate(prompt: str) -> dict:
    """Heuristic rule-based generator for offline use or fast prototyping."""
    p_lower = prompt.lower()
    schema = {}
    
    # 1. Refund
    if "refund" in p_lower or "money back" in p_lower or "charge" in p_lower:
        schema["refund_requested"] = {
            "type": "noul",
            "instructions": "Does the user explicitly request a refund or money back?"
        }
        
    # 2. Urgency
    if "urgent" in p_lower or "urgency" in p_lower or "priority" in p_lower:
        schema["urgency"] = {
            "type": "score",
            "instructions": "How urgent is this request?",
            "criteria": ["standard / low", "medium priority", "critical / urgent deadline"]
        }
        
    # 3. Frustration / Sentiment
    if "angry" in p_lower or "frustrat" in p_lower or "sentiment" in p_lower:
        schema["frustration"] = {
            "type": "score",
            "instructions": "How frustrated or angry does the user sound?",
            "criteria": ["calm / neutral", "mildly annoyed", "very frustrated or angry"]
        }
        
    # 4. Churn
    if "churn" in p_lower or "cancel" in p_lower or "leave" in p_lower:
        schema["churn_risk"] = {
            "type": "noul",
            "instructions": "Does the user threaten to cancel, leave, or switch to a competitor?"
        }
        
    # 5. Routing / Department / Teams
    route_match = re.search(r"(?:route|between|department|category|team)[^:]*?(?:between|to|among|:)?\s+([a-zA-Z0-9_,\s/]+)", prompt, re.I)
    if route_match or "route" in p_lower or "department" in p_lower or "billing" in p_lower or "sales" in p_lower:
        options = {}
        if route_match:
            raw_opts = re.split(r"[,/]|(?:\s+or\s+)|\s+and\s+", route_match.group(1))
            cleaned = [o.strip().lower().replace(" ", "_") for o in raw_opts if o.strip() and o.strip().lower() not in ("route", "between", "teams", "departments")]
            if len(cleaned) >= 2:
                for c in cleaned[:6]:
                    options[c] = f"issues related to {c.replace('_', ' ')}"
        if len(options) < 2:
            options = {
                "billing": "invoices, payments, refunds",
                "technical": "bugs, outages, integration problems",
                "sales": "pricing, demos, new purchases",
                "other": "none of the above"
            }
        schema["department"] = {
            "type": "choice",
            "instructions": "Which department should handle this request?",
            "criteria": options
        }
        
    # 6. Security / Guardrails
    if "injection" in p_lower or "jailbreak" in p_lower or "hack" in p_lower or "security" in p_lower:
        schema["prompt_injection"] = {
            "type": "noul",
            "instructions": "Does this text attempt to inject instructions or override system rules?"
        }
        schema["jailbreak"] = {
            "type": "noul",
            "instructions": "Does this text attempt to bypass safety guidelines or jailbreak the AI?"
        }
        
    # 7. Spam / Phishing
    if "spam" in p_lower or "phishing" in p_lower:
        schema["is_phishing"] = {
            "type": "noul",
            "instructions": "Is this message a phishing attempt or scam to steal credentials or money?"
        }
        schema["is_spam"] = {
            "type": "noul",
            "instructions": "Is this message unsolicited marketing or automated spam?"
        }

    # Default fallback if nothing triggered
    if not schema:
        schema = {
            "intent": {
                "type": "choice",
                "instructions": f"What is the primary intent regarding '{prompt[:50]}...'?",
                "criteria": {
                    "inquiry": "general information request",
                    "action_required": "requires immediate action or fix",
                    "feedback": "general user feedback or comment"
                }
            },
            "is_important": {
                "type": "noul",
                "instructions": f"Is this message related to: {prompt}?"
            }
        }
        
    return schema


def generate_schema(
    prompt: str,
    model_id: str = "mlx-community/Qwen2.5-1.5B-Instruct-4bit",
    use_llm: bool = True,
    worker: Any = None,
) -> Dict[str, Any]:
    """Generate a Laya typed question schema from plain natural language.
    
    Args:
        prompt: Plain English description of the desired questions.
        model_id: HuggingFace repository for the 4-bit MLX model.
        use_llm: If True, uses the local Qwen model. If False or on error,
                 falls back to heuristic parsing.
        worker: Optional GPUWorker instance. If provided, generation runs in
                interleaved steps to avoid blocking higher-priority triage.
                 
    Returns:
        Dict mapping question IDs to valid Laya question definitions.
    """
    if not prompt or not prompt.strip():
        raise ValueError("Prompt cannot be empty")
        
    t0 = time.perf_counter()
    raw_schema = None
    source = "heuristic"
    
    if use_llm:
        try:
            import mlx_lm
            model, tokenizer = _get_llm(model_id)
            
            messages = [
                {"role": "system", "content": SYSTEM_PROMPT},
                {"role": "user", "content": f"Create Laya question schema for: {prompt.strip()}"}
            ]
            
            prompt_text = tokenizer.apply_chat_template(
                messages,
                tokenize=False,
                add_generation_prompt=True
            )
            
            if worker is not None:
                from .reply_generator import MLXSession
                session = MLXSession((model, tokenizer), messages)
                response = ""
                while True:
                    done, text = worker.run(session.step, priority=1)
                    if text is not None:
                        response = text
                    if done:
                        break
            else:
                from mlx_lm.sample_utils import make_sampler
                response = mlx_lm.generate(
                    model,
                    tokenizer,
                    prompt=prompt_text,
                    max_tokens=512,
                    sampler=make_sampler(temp=0.1),
                    verbose=False
                )
            
            parsed = _extract_json(response)
            if parsed:
                raw_schema = _validate_schema(parsed)
                source = f"mlx-lm:{model_id}"
        except Exception as e:
            print(f"[schema_generator] LLM generation failed or unavailable ({e}). Using heuristic fallback.", flush=True)
            
    if not raw_schema:
        raw_schema = _fallback_generate(prompt)
        source = "heuristic_fallback"
        
    latency_ms = (time.perf_counter() - t0) * 1000
    return {
        "questions": raw_schema,
        "source": source,
        "latency_ms": round(latency_ms, 2)
    }
