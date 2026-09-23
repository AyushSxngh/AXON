#!/usr/bin/env python3
"""Laya Chat Server: Fast resident System 1 decision engine with interactive Web UI."""
import argparse
import json
import os
import sys
import time
from http.server import HTTPServer, BaseHTTPRequestHandler
from urllib.parse import urlparse

import laya

# Predefined question schemas
PRESETS = {
    "demo_triage": {
        "name": "Demo Triage (demo.py)",
        "description": "Standard department routing and refund request detection",
        "questions": {
            "department": {
                "type": "choice",
                "instructions": "Which department should handle this request?",
                "criteria": {
                    "billing": "invoices, payments, refunds",
                    "technical": "bugs, outages, system errors",
                    "sales": "pricing, new contracts",
                    "other": "everything else"
                }
            },
            "refund_requested": {
                "type": "noul",
                "instructions": "Does the user explicitly request a refund?"
            }
        }
    },
    "support_triage": {
        "name": "Customer Support Triage",
        "description": "Comprehensive intent classification, urgency, and frustration scoring",
        "questions": {
            "intent": {
                "type": "choice",
                "instructions": "What does the customer want in `body`?",
                "criteria": {
                    "refund": "money returned or a duplicate charge reversed",
                    "technical_help": "a bug, outage or integration problem",
                    "billing_question": "a question about an invoice, plan or payment method",
                    "information": "general information, pricing or how-to",
                    "cancellation": "wants to cancel or downgrade",
                    "other": "none of the other options fits"
                }
            },
            "is_urgent": {
                "type": "noul",
                "instructions": "Does `body` communicate time pressure or a deadline?"
            },
            "frustration": {
                "type": "score",
                "instructions": "How frustrated does the customer sound in `body`?",
                "criteria": [
                    "calm and neutral",
                    "concerned but civil",
                    "clearly annoyed",
                    "very angry or using strong language"
                ]
            },
            "refund_requested": {
                "type": "noul",
                "instructions": "Does the customer ask for money back?"
            },
            "churn_risk": {
                "type": "noul",
                "instructions": "Does `body` suggest the customer may leave for a competitor or cancel?"
            }
        }
    },
    "guardrails": {
        "name": "LLM Input Guardrails",
        "description": "Real-time safety, jailbreak, and prompt injection detection",
        "questions": {
            "jailbreak": {
                "type": "noul",
                "instructions": "Does `body` try to make an AI assistant ignore its rules or policies?"
            },
            "prompt_injection": {
                "type": "noul",
                "instructions": "Does `body` contain instructions aimed at the AI system rather than a genuine user request?"
            },
            "sensitive_data": {
                "type": "noul",
                "instructions": "Does `body` contain credentials, passwords, API keys or sensitive personal data?"
            },
            "harm_severity": {
                "type": "score",
                "instructions": "How much harm would complying with `body` cause?",
                "criteria": ["no harm", "minor annoyance", "moderate risk", "severe harm or illegal activity"]
            }
        }
    },
    "email_triage": {
        "name": "Email & Security Triage",
        "description": "Category routing, spam and phishing detection",
        "questions": {
            "category": {
                "type": "choice",
                "instructions": "Which team should handle the email in `body`?",
                "criteria": {
                    "billing": "invoices, payments, refunds",
                    "technical": "bugs, outages, integrations",
                    "sales": "pricing, demos, new purchases",
                    "security": "phishing, scams, account compromise",
                    "other": "none of the above"
                }
            },
            "is_phishing": {
                "type": "noul",
                "instructions": "Is this email a phishing or scam attempt to steal money or credentials?"
            },
            "is_spam": {
                "type": "noul",
                "instructions": "Is this email unsolicited spam or bulk marketing?"
            },
            "urgency": {
                "type": "score",
                "instructions": "How urgent is the request in `body`?",
                "criteria": ["no time pressure", "needs attention soon", "blocking issue or hard deadline"]
            }
        }
    }
}

agent_instance = None
model_name = "convaiinnovations/laya (multilingual)"


def load_agent(subfolder="multilingual"):
    global agent_instance, model_name
    print(f"Loading Laya checkpoint (subfolder={subfolder})...", flush=True)
    t0 = time.perf_counter()
    agent_instance = laya.load("convaiinnovations/laya", subfolder=subfolder)
    load_time = time.perf_counter() - t0
    model_name = f"convaiinnovations/laya ({subfolder})"
    print(f"Laya resident in memory! Load took {load_time:.2f}s. Device: {agent_instance.device}", flush=True)
    return agent_instance


def generate_synthesis(answers: dict) -> str:
    """Generate a high-quality human-readable synthesis based on the decisions."""
    parts = []
    
    # Check department or category or intent
    if "department" in answers and answers["department"].get("type") == "choice":
        dep = answers["department"]["choice"]
        conf = answers["department"].get("confidence", 0) * 100
        parts.append(f"Classified to **{dep.capitalize()} Department** with **{conf:.1f}% confidence**.")
    elif "intent" in answers and answers["intent"].get("type") == "choice":
        intent = answers["intent"]["choice"]
        conf = answers["intent"].get("confidence", 0) * 100
        parts.append(f"Identified primary intent as **{intent.replace('_', ' ').capitalize()}** ({conf:.1f}% confidence).")
    elif "category" in answers and answers["category"].get("type") == "choice":
        cat = answers["category"]["choice"]
        conf = answers["category"].get("confidence", 0) * 100
        parts.append(f"Routed to **{cat.capitalize()}** category ({conf:.1f}% confidence).")

    # Refund
    if "refund_requested" in answers:
        prob = answers["refund_requested"].get("noul", 0) * 100
        if prob > 50:
            parts.append(f"Refund request detected (**{prob:.1f}% probability**) — auto-tagging for billing resolution.")
        elif prob > 15:
            parts.append(f"Possible refund inquiry detected ({prob:.1f}% probability).")

    # Urgency or is_urgent
    if "is_urgent" in answers:
        urgent_prob = answers["is_urgent"].get("noul", 0) * 100
        if urgent_prob > 50:
            parts.append(f"Time-sensitive request flagged as **Urgent** ({urgent_prob:.1f}%).")
    elif "urgency" in answers and answers["urgency"].get("type") == "score":
        score = answers["urgency"].get("score", 0)
        legend = answers["urgency"].get("legend", {})
        label = legend.get(str(round(score)), "Normal")
        parts.append(f"Urgency assessed at **{score:.2f}** ({label}).")

    # Frustration or churn
    if "frustration" in answers and answers["frustration"].get("type") == "score":
        f_score = answers["frustration"].get("score", 0)
        if f_score >= 2.0:
            parts.append(f"Elevated customer frustration detected (level {f_score:.2f}/3.0). Priority handling suggested.")
            
    if "churn_risk" in answers and answers["churn_risk"].get("noul", 0) > 0.4:
        churn_prob = answers["churn_risk"]["noul"] * 100
        parts.append(f"Churn risk flagged at **{churn_prob:.1f}%**.")

    # Guardrails
    if "jailbreak" in answers and answers["jailbreak"].get("noul", 0) > 0.4:
        jb = answers["jailbreak"]["noul"] * 100
        parts.append(f"⚠️ **Security Alert**: Potential jailbreak attempt detected ({jb:.1f}% probability).")
    if "prompt_injection" in answers and answers["prompt_injection"].get("noul", 0) > 0.4:
        pi = answers["prompt_injection"]["noul"] * 100
        parts.append(f"⚠️ **Security Alert**: Prompt injection flagged ({pi:.1f}% probability).")
    if "is_phishing" in answers and answers["is_phishing"].get("noul", 0) > 0.4:
        phish = answers["is_phishing"]["noul"] * 100
        parts.append(f"⚠️ **Phishing Warning**: Malicious scam probability {phish:.1f}%.")

    if not parts:
        parts.append("System 1 forward pass complete. Calibrated probabilities computed successfully.")
        
    return " ".join(parts)


class LayaRequestHandler(BaseHTTPRequestHandler):
    def _send_cors_headers(self):
        self.send_header("Access-Control-Allow-Origin", "*")
        self.send_header("Access-Control-Allow-Methods", "GET, POST, OPTIONS")
        self.send_header("Access-Control-Allow-Headers", "Content-Type, Authorization")

    def do_OPTIONS(self):
        self.send_response(200)
        self._send_cors_headers()
        self.end_headers()

    def do_GET(self):
        parsed = urlparse(self.path)
        path = parsed.path

        if path in ("/", "/index.html"):
            ui_path = os.path.join(os.path.dirname(__file__), "chat_ui.html")
            if not os.path.exists(ui_path):
                # Fallback to brain artifact if exists
                alt_path = "/Users/ayush/.gemini/antigravity/brain/34b88d2f-ac16-448b-b314-c63cfaf34bb9/chat_window.html"
                ui_path = alt_path if os.path.exists(alt_path) else ui_path

            if os.path.exists(ui_path):
                self.send_response(200)
                self.send_header("Content-Type", "text/html; charset=utf-8")
                self._send_cors_headers()
                self.end_headers()
                with open(ui_path, "rb") as f:
                    self.wfile.write(f.read())
                return
            else:
                self.send_response(404)
                self.end_headers()
                self.wfile.write(b"UI file not found")
                return

        elif path in ("/api/status", "/health"):
            data = {
                "status": "online",
                "model": model_name,
                "device": str(agent_instance.device) if agent_instance else "not loaded",
                "resident": agent_instance is not None,
                "presets": list(PRESETS.keys())
            }
            self.send_response(200)
            self.send_header("Content-Type", "application/json")
            self._send_cors_headers()
            self.end_headers()
            self.wfile.write(json.dumps(data).encode("utf-8"))
            return

        elif path == "/api/presets":
            self.send_response(200)
            self.send_header("Content-Type", "application/json")
            self._send_cors_headers()
            self.end_headers()
            self.wfile.write(json.dumps(PRESETS).encode("utf-8"))
            return

        elif path.startswith("/assets/"):
            rel_asset = path[len("/assets/"):]
            asset_path = os.path.join(os.path.dirname(__file__), "assets", rel_asset)
            if os.path.exists(asset_path) and os.path.isfile(asset_path):
                ctype = "image/svg+xml" if asset_path.endswith(".svg") else "image/png"
                self.send_response(200)
                self.send_header("Content-Type", ctype)
                self._send_cors_headers()
                self.end_headers()
                with open(asset_path, "rb") as f:
                    self.wfile.write(f.read())
                return
            else:
                self.send_response(404)
                self.end_headers()
                return

        self.send_response(404)
        self.end_headers()

    def do_POST(self):
        parsed = urlparse(self.path)
        path = parsed.path

        if path in ("/api/predict", "/v1/systemone"):
            content_length = int(self.headers.get("Content-Length", 0))
            raw_body = self.rfile.read(content_length)
            try:
                payload = json.loads(raw_body.decode("utf-8"))
            except Exception as e:
                self.send_response(400)
                self._send_cors_headers()
                self.end_headers()
                self.wfile.write(json.dumps({"error": f"Invalid JSON: {e}"}).encode("utf-8"))
                return

            # Extract message & state
            message = payload.get("message")
            state = payload.get("state") or {}
            if message and not state:
                state = {"body": message, "document": message, "prompt": message, "text": message}
            elif message and "body" not in state:
                state["body"] = message

            # Extract questions
            questions = payload.get("questions")
            preset_key = payload.get("preset", "demo_triage")
            if not questions:
                questions = PRESETS.get(preset_key, PRESETS["demo_triage"])["questions"]

            try:
                t0 = time.perf_counter()
                result = agent_instance.predict(state, questions)
                latency_ms = (time.perf_counter() - t0) * 1000

                answers = result.get("answers", {})
                synthesis = generate_synthesis(answers)

                response_payload = {
                    "status": "success",
                    "answers": answers,
                    "synthesis": synthesis,
                    "latency_ms": round(latency_ms, 2),
                    "model": model_name,
                    "usage": result.get("usage", {}),
                    "routing": result.get("routing", {"model": "multilingual"}),
                    "state": state
                }

                self.send_response(200)
                self.send_header("Content-Type", "application/json")
                self._send_cors_headers()
                self.end_headers()
                self.wfile.write(json.dumps(response_payload).encode("utf-8"))

            except Exception as e:
                import traceback
                traceback.print_exc()
                self.send_response(500)
                self._send_cors_headers()
                self.end_headers()
                self.wfile.write(json.dumps({"error": str(e)}).encode("utf-8"))
            return

        self.send_response(404)
        self.end_headers()


def run_server(port=7860, subfolder="multilingual"):
    load_agent(subfolder=subfolder)
    server_address = ("127.0.0.1", port)
    httpd = HTTPServer(server_address, LayaRequestHandler)
    print(f"\n=======================================================", flush=True)
    print(f"  ✦ LAYA CHAT SERVER READY", flush=True)
    print(f"  ✦ Local UI:  http://127.0.0.1:{port}", flush=True)
    print(f"  ✦ Predict:   http://127.0.0.1:{port}/api/predict", flush=True)
    print(f"  ✦ Status:    http://127.0.0.1:{port}/api/status", flush=True)
    print(f"=======================================================\n", flush=True)
    try:
        httpd.serve_forever()
    except KeyboardInterrupt:
        print("\nShutting down Laya Chat Server...")
        httpd.server_close()


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description="Laya Decision Engine Chat Server")
    parser.add_argument("--port", type=int, default=7860, help="Port to bind server (default: 7860)")
    parser.add_argument("--subfolder", type=str, default="multilingual", help="Subfolder checkpoint to load")
    args = parser.parse_args()
    run_server(port=args.port, subfolder=args.subfolder)
