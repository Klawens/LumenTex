"""Run with python -B -m unittest discover -s windows."""
import shutil
import unittest
from unittest.mock import Mock, patch

import equations
import services


class RequestTests(unittest.TestCase):
    def test_platform_counts_and_legacy_response(self):
        data = dict(total=7, versions={"3.0.1": 5, "3.0.2": 2})
        with patch.object(services, "_pinned_json", return_value=data) as call:
            self.assertEqual(services.pulse("abc"), data)
            call.assert_called_once_with("/v1/online", dict(
                session="abc", version=services.VERSION, platform="windows"))
            data["platforms"] = dict(mac=2, windows=4, unknown=1)
            self.assertEqual(services.pulse("abc"), data)
            for bad in (dict(mac=7), dict(mac=3, windows=3), dict(mac=8, windows=-1),
                        dict(mac=2, windows=4, other=1), dict(mac=True, windows=6)):
                data["platforms"] = bad
                with self.assertRaises(ValueError):
                    services.pulse("abc")

    def test_invalid_feedback_choices_not_sent(self):
        with patch.object(services, "_pinned_json") as call:
            for platform, kind in [(None, "bug"), ("unknown", "feature"), ("mac", "other")]:
                with self.assertRaises(ValueError):
                    services.submit_feature("test", "a"*32, platform, kind)
            call.assert_not_called()

    def test_only_message_nonce_and_feedback_choices_sent(self):
        with patch.object(services, "_pinned_json", return_value={"id": 19}) as call:
            self.assertEqual(services.submit_feature("请求", "a"*32, "windows", "bug"), 19)
            call.assert_called_once_with("/v1/requests", {
                "message": "请求", "nonce": "a"*32, "platform": "windows", "kind": "bug",
            })

    def test_paging_and_history(self):
        result = {"items": [{"id": 8, "version": "v2.4.1", "message": "<example>"}], "more": False}
        with patch.object(services, "_pinned_json", return_value=result) as call:
            self.assertEqual(services.feature_page(True, 12), result)
            self.assertEqual(call.call_args.args[0], "/v1/requests/history/12")
            services.feature_page(False)
            self.assertEqual(call.call_args.args[0], "/v1/requests/open/0")


class PDFLinkTests(unittest.TestCase):
    def test_reference_fragments_stay_in_one_column(self):
        from pdflinks import _entry
        parts = [
            ((72, 590, 81, 600), "[2]"), ((88, 590, 300, 600), "Title"),
            ((88, 578, 300, 587), "Journal"), ((72, 566, 300, 575), "[3] Next"),
            ((311, 590, 538, 600), "Author"), ((326, 578, 538, 587), "Year"),
            ((311, 566, 538, 575), "Other author"),
        ]
        self.assertEqual(_entry(parts, 72, 607), [(72, 590, 300, 600), parts[2][0]])
        self.assertEqual(_entry(parts, 311, 607), [parts[4][0], parts[5][0]])
        self.assertFalse(_entry(parts, 72, 770))


class EquationTests(unittest.TestCase):
    def test_hover_range_after_surrogate_pair(self):
        line = "😀 $x$ then $x$"
        self.assertEqual(equations.locate(line, 4), (("x", False), 2, 5))
        self.assertEqual(equations.locate(line, 13), (("x", False), 11, 14))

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

class FormattingTests(unittest.TestCase):
    def test_shared_sentence_cases(self):
        import json
        from pathlib import Path
        import formatting
        fixture = Path(__file__).resolve().parents[1] / "Tests/Fixtures/sentences.json"
        for label, text, expected, *selection in json.loads(fixture.read_text(encoding="utf-8")):
            with self.subTest(label=label):
                start = text.index(selection[0]) if selection else 0
                end = start + len(selection[0]) if selection else len(text)
                for a,b,replacement in reversed(formatting.edits(text, start, end)):
                    text = text[:a] + replacement + text[b:]
                self.assertEqual(text, expected)
                if not selection:
                    self.assertFalse(formatting.edits(text))

class RefPreviewTests(unittest.TestCase):
    def test_hover_identity_includes_occurrence_and_key(self):
        import references
        line = r"\ref{a} and \cref{a,b}"
        self.assertEqual(references.locate(line, 2), references.locate(line, 5))
        self.assertEqual(references.locate(line, 5), ("a", 0, 7))
        self.assertEqual(references.locate(line, 18), ("a", 12, len(line)))
        self.assertEqual(references.locate(line, 20), ("b", 12, len(line)))

    def test_key_and_scope(self):
        import references
        self.assertEqual(references.hit(r"\cref{one, two}", 12), "two")
        self.assertIsNone(references.hit(r"% \ref{skip}", 9))
        self.assertIsNone(references.hit(r"\verb|\ref{skip}|", 10))

    def test_crossfile(self):
        import tempfile, references
        from pathlib import Path
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp).resolve()
            main, part = root/"paper.tex", root/"section.tex"
            (root/"figures").mkdir()
            image = root/"figures"/"sample.pdf"
            image.write_bytes(b"%PDF")
            main.write_text(r"\graphicspath{{figures/}}\input{section} % \label{img}")
            part.write_text("old")
            text = r"""
            \begin{figure}\includegraphics[width=\linewidth]{sample}\label{img}\end{figure}
            \begin{equation}x=2\label{formula}\end{equation}
            \begin{table*}\label{value}\begin{tabular}{cc}A&B\\\end{tabular}\end{table*}
            \begin{figure}\includegraphics{missing}\label{bad}\end{figure}
            \input{paper}
            """
            def find(key,extra=""):
                return references.resolve(key,root,main,main,{part:text+extra})
            self.assertEqual(find("img")[:2], ("figure",image))
            self.assertEqual(find("img",r"\label{img}")[0],"message")
            self.assertEqual(find("formula")[0],"equation")
            self.assertEqual(find("value")[0],"table")
            self.assertEqual(find("bad")[0],"message")
            self.assertEqual(find("unknown")[0],"message")
            if shutil.which("pdflatex"):
                snippet = equations.document((find("value")[1], False),[],True,table=True)
                self.assertTrue(equations.render(snippet).startswith(b"%PDF"))
