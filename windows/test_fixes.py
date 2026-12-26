"""Run with python -B -m unittest discover -s windows."""
import shutil
import unittest
from unittest.mock import Mock

import equations
import services


class EquationTests(unittest.TestCase):
    def test_cursor_and_selection(self):
        line = r"😀 At $\pm1$ digital number, then $x$."
        pos = len(line[:line.index("1")].encode("utf-16-le")) // 2
        self.assertEqual(equations.equation_at(line, pos), (r"\pm1", False))
        self.assertIsNone(equations.equation_at(line, pos + 6))
        self.assertEqual(equations.equation_at(line, selection=r"\pm1"), (r"\pm1", False))
        self.assertEqual(equations.equation_at(r"\[\alpha\]", 4), (r"\alpha", True))
        self.assertIsNone(equations.equation_at("% $x$", 3))
        self.assertEqual(equations.equation_at(r"\$10 and $y$", 10), ("y", False))

    def test_macro_dependencies(self):
        text = r"""
\newcommand{\myVec}[1]{\mathbf{#1}}
\newcommand{\unrelated}{bad}
\newcommand{\pair}[1]{%
\left\{\myVec{#1}\right\}}
\begin{document}
"""
        snippet = equations.declarations([text, text], r"\pair{x}")
        self.assertNotIn("unrelated", snippet)
        self.assertEqual(snippet.count(r"\newcommand{\myVec}"), 1)
        self.assertIn(r"\right\}", snippet)
        self.assertEqual(equations.declarations([text], r"\pm1"), "")

    @unittest.skipUnless(shutil.which("pdflatex"), "TeX is optional")
    def test_real_tex(self):
        for expr in (r"$\pm1$", r"\[\alpha\]", r"\begin{align}x&=2\\y&=3\end{align}"):
            span = equations.equation_at(expr, 2)
            pdf = equations.render(equations.document(span, [], True))
            self.assertTrue(pdf.startswith(b"%PDF"))


class ContinueTests(unittest.TestCase):
    def setUp(self):
        self.stop = Mock()
        self.stop.wait.return_value = False
        self.options = {"threadId": "a"}
        self.meta = {"thread": {"id": "a", "status": {"type": "idle"}}}

    def test_busy_writer_does_not_fork_or_send(self):
        rpc = Mock(side_effect=[self.meta] + [services.WriterConflict()] * 3)
        with self.assertRaises(services.WriterConflict):
            services.open_codex_thread(rpc, self.options, "a", False, self.stop)
        self.assertEqual([c.args[0] for c in rpc.call_args_list], ["thread/read"] + ["thread/resume"] * 3)

    def test_transient_conflict_resumes_original(self):
        rpc = Mock(side_effect=[self.meta, services.WriterConflict(), self.meta])
        self.assertEqual(services.open_codex_thread(rpc, self.options, "a", False, self.stop), self.meta)
        self.assertEqual(rpc.call_count, 3)

    def test_explicit_branch_is_not_retried(self):
        rpc = Mock(side_effect=RuntimeError("fork failed"))
        with self.assertRaises(RuntimeError):
            services.open_codex_thread(rpc, self.options, "a", True, self.stop)
        rpc.assert_called_once_with("thread/fork", self.options)

    def test_stop_and_busy(self):
        self.stop.wait.return_value = True
        rpc = Mock(return_value=self.meta)
        with self.assertRaises(InterruptedError):
            services.open_codex_thread(rpc, self.options, "a", False, self.stop)
        self.meta["thread"]["status"]["type"] = "active"
        with self.assertRaises(services.WriterConflict):
            services.open_codex_thread(rpc, self.options, "a", False, self.stop)
        self.assertEqual([c.args[0] for c in rpc.call_args_list], ["thread/read", "thread/read"])

class EffortTests(unittest.TestCase):
    def test_model_efforts_do_not_mix(self):
        models = [{"model": key, "isDefault": key == "first",
                   "supportedReasoningEfforts": [{"reasoningEffort": level}]}
                  for key, level in [("first", "high"), ("second", "medium")]]
        self.assertEqual(services.effort_options(models), ["high"])
        self.assertEqual(services.effort_options(models, "second"), ["medium"])
        self.assertEqual(services.effort_options(models, "unknown"), [])
