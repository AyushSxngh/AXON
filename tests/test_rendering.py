"""Tokenizer sequence parity with the original renderer, including truncation."""
from pathlib import Path
import json
import unittest
from unittest.mock import patch
import warnings
from mlx_engine import load, internal
from mlx_engine.rendering import build_sequence as mlx_sequence, clamp_temperature, render_options
from rl_common import build_sequence as reference_sequence
from laya.common import build_sequence as current_reference_sequence
from transformers import AutoTokenizer

class RenderingParity(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.agent=load()
        cls.reference=AutoTokenizer.from_pretrained(str(cls.agent.path/'tokenizer'))
    def test_sequences(self):
        presets=json.loads((Path(__file__).resolve().parents[1]/'presets.json').read_text())
        for state in ({'body':'Hello, refund please.'},{'body':'मेरे पैसे वापस करें।'}, {'body':'Long context '*1500}):
            for preset in presets.values():
                for question in preset['questions'].values():
                    q=internal(question)
                    self.assertEqual(reference_sequence(self.reference,state,q,1024,256),mlx_sequence(self.agent.tok,state,q,1024,256))
    def test_structured_criteria(self):
        cases=[
            {'t':'choice','ins':'Route','crit':{'billing':{'includes':['refund','invoice']},'other':False}},
            {'t':'score','ins':'Severity','crit':[{'label':'low','level':0},['urgent','outage']]},
            {'t':'noul','ins':'Refund?','crit':{'false':{'examples':['no refund']},'true':['refund','money back']}},
        ]
        for q in cases:
            self.assertEqual(current_reference_sequence(self.reference,{'body':'Hello'},q,1024,256),
                             mlx_sequence(self.agent.tok,{'body':'Hello'},q,1024,256))
        self.assertEqual(json.loads(render_options(cases[0])[0].split(': ',1)[1]),{'includes':['refund','invoice']})

    def test_temperature_fallbacks(self):
        for value in (None,'invalid',float('nan'),float('inf'),-float('inf')):
            with self.subTest(value=value): self.assertEqual(clamp_temperature(value),1.0)
        for value,expected in ((0.10058,0.5),(100,5.0),(1.75,1.75),('2.5',2.5)):
            self.assertEqual(clamp_temperature(value),expected)

    def test_twelve_option_output_uses_clamped_temperature(self):
        import mlx.core as mx
        import numpy as np
        questions={'route':{'type':'choice','instructions':'Pick one','criteria':{f'option{i}':None for i in range(12)}}}
        config=dict(self.agent.cfg,temperature_by_options={'choice:11+':0.10058})
        def model(**batch): return mx.array([[0.6]+[0.0]*11]),mx.array([[0.0,0.0]])
        try:
            with patch.object(self.agent,'cfg',config), patch.object(self.agent,'model',model):
                with warnings.catch_warnings(record=True) as captured:
                    warnings.simplefilter('always'); self.agent.configure_temperatures()
                self.assertTrue(any('choice:11+' in str(w.message) for w in captured))
                answer=self.agent.predict({'body':'Test'},questions)['answers']['route']
                expected=np.exp(1.2)/(np.exp(1.2)+11)
                self.assertAlmostEqual(answer['probabilities']['option0'],expected,places=4)
                self.assertEqual(self.agent.temperature_by_options_raw['choice:11+'],0.10058)
        finally: self.agent.configure_temperatures()

    def test_binary_confidence_includes_negative_and_uncertain_answers(self):
        import mlx.core as mx
        import math
        questions={'refund':{'type':'noul','instructions':'Refund requested?'}}
        for probability in (0.03,0.5,0.97):
            def model(**batch): return mx.array([[math.log(1-probability),math.log(probability)]]),mx.array([[0.0,0.0]])
            with patch.object(self.agent,'model',model):
                answer=self.agent.predict({'body':'Test'},questions)['answers']['refund']
            self.assertEqual(answer['noul'],probability)
            self.assertEqual(answer['confidence'],max(probability,1-probability))
            self.assertEqual(answer['action'],answer['rl_agent'])

    def test_single_marker_model_forward(self):
        import mlx.core as mx
        from mlx_engine.model import DecisionModel
        config={'hidden_size':64,'num_attention_heads':1,'num_hidden_layers':1,'intermediate_size':96,'vocab_size':16}
        model=DecisionModel(config,{'head_layers':1,'act_costs':{'escalate':0.5}})
        logits,actions=model(mx.array([[1,2,3]]),mx.array([[True,True,True]]),mx.array([[1]]),mx.array([[True]]),mx.array([0]))
        mx.eval(logits,actions)
        self.assertEqual(logits.shape,(1,1)); self.assertEqual(actions.shape,(1,2))
        self.assertTrue(mx.all(mx.isfinite(actions)).item())
    def test_reject_invalid_schema(self):
        for q in ({'type':'unknown'},{'type':'choice','criteria':[]},{'type':'score','criteria':{}}):
            with self.assertRaises(ValueError): internal(q)
    def test_padding_invariance(self):
        questions=json.loads((Path(__file__).resolve().parents[1]/'presets.json').read_text())['support_triage']['questions']
        state={'body':'Please refund a duplicate charge.'}
        batch=self.agent.predict(state,questions)['answers']
        for key,q in questions.items():
            single=self.agent.predict(state,{key:q})['answers'][key]
            for field in ('noul','score','confidence'):
                if field in single: self.assertAlmostEqual(single[field],batch[key][field],places=3)

if __name__=='__main__': unittest.main()
