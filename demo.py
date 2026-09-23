import laya

print("Initializing Laya (downloading real weights automatically if not cached)...")
# Option 1: Load directly from Hugging Face Hub (downloads real safetensors automatically)
agent = laya.load("convaiinnovations/laya", subfolder="multilingual")

state = {
    "body": "Hi, we were billed twice for March. Please refund the duplicate charge."
}

questions = {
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

result = agent.predict(state, questions)

print("\n--- Inference Result ---")
print("Department       :", result["answers"]["department"]["choice"], 
      f"(confidence: {result['answers']['department']['confidence']:.2f})")
print("Refund Requested :", result["answers"]["refund_requested"]["noul"], 
      f"(probability: {result['answers']['refund_requested']['noul']:.1%})")
