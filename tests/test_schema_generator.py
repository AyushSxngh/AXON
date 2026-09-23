"""Tests for the Natural Language Schema Generator."""
import unittest
from mlx_engine.schema_generator import generate_schema, _fallback_generate, _validate_schema


class SchemaGeneratorTests(unittest.TestCase):
    def test_heuristic_fallback(self):
        prompt = "Check if they want a refund, rate urgency 1-3, and route between billing, tech, or sales."
        schema = _fallback_generate(prompt)
        self.assertIn("refund_requested", schema)
        self.assertEqual(schema["refund_requested"]["type"], "noul")
        self.assertIn("urgency", schema)
        self.assertEqual(schema["urgency"]["type"], "score")
        self.assertIn("department", schema)
        self.assertEqual(schema["department"]["type"], "choice")

    def test_validation(self):
        raw = {
            "is_spam": {"type": "noul", "instructions": "Is this email spam?"},
            "category": {"type": "choice", "instructions": "Which department?", "criteria": ["sales", "support"]},
            "severity": {"type": "score", "instructions": "Rate severity", "criteria": ["low", "high"]}
        }
        validated = _validate_schema(raw)
        self.assertEqual(validated["is_spam"]["type"], "noul")
        self.assertEqual(validated["category"]["type"], "choice")
        self.assertIsInstance(validated["category"]["criteria"], dict)
        self.assertEqual(validated["severity"]["type"], "score")
        self.assertIsInstance(validated["severity"]["criteria"], list)

    def test_empty_prompt_rejection(self):
        with self.assertRaises(ValueError):
            generate_schema("")

    def test_live_schema_generation(self):
        res = generate_schema("Check if they want a refund", use_llm=True)
        self.assertIn("questions", res)
        self.assertGreater(len(res["questions"]), 0)
        self.assertIn(res["source"], ["mlx-lm:mlx-community/Qwen2.5-1.5B-Instruct-4bit", "heuristic_fallback"])


if __name__ == "__main__":
    unittest.main()
