#!/usr/bin/env python3
"""Offline unit tests for QuickBar's bundled Resources/translator.py."""

from __future__ import annotations

import importlib.util
import io
import json
import subprocess
import sys
import unittest
from pathlib import Path
from unittest import mock

REPO_ROOT = Path(__file__).resolve().parent.parent
TRANSLATOR_PATH = REPO_ROOT / "Resources" / "translator.py"

spec = importlib.util.spec_from_file_location("quickbar_translator", TRANSLATOR_PATH)
assert spec and spec.loader
translator = importlib.util.module_from_spec(spec)
spec.loader.exec_module(translator)


class TestTranslator(unittest.TestCase):
    def test_choose_target_detects_chinese_and_english(self) -> None:
        self.assertEqual(translator.choose_target("这是一段中文测试文本"), "en")
        self.assertEqual(translator.choose_target("Empirical evidence across regions."), "zh-Hans")
        self.assertEqual(translator.choose_target("使用 Python 和 Swift 构建原生应用"), "en")
        self.assertEqual(translator.choose_target("Hello world 12345"), "zh-Hans")

    def test_cli_empty_stdin_returns_json_error(self) -> None:
        proc = subprocess.run(
            [sys.executable, str(TRANSLATOR_PATH), "--json", "--no-clipboard"],
            input=b"   \n",
            capture_output=True,
            check=False,
        )
        self.assertEqual(proc.returncode, 2)
        payload = json.loads(proc.stdout.decode("utf-8"))
        self.assertFalse(payload["ok"])
        self.assertIn("没有收到", payload["error"])

    def test_cli_apple_engine_missing_binary_returns_json_error(self) -> None:
        proc = subprocess.run(
            [sys.executable, str(TRANSLATOR_PATH), "--json", "--no-clipboard", "--engine", "apple"],
            input="hello".encode("utf-8"),
            capture_output=True,
            check=False,
        )
        self.assertEqual(proc.returncode, 1)
        payload = json.loads(proc.stdout.decode("utf-8"))
        self.assertFalse(payload["ok"])
        self.assertIn("离线翻译", payload["error"])

    def test_main_json_success_with_mocked_bing(self) -> None:
        buf = io.StringIO()
        fake_stdin = mock.Mock()
        fake_stdin.buffer = io.BytesIO("Quick test".encode("utf-8"))

        with mock.patch.object(sys, "argv", ["translator.py", "--json", "--no-clipboard"]), \
             mock.patch.object(sys, "stdin", fake_stdin), \
             mock.patch.object(sys, "stdout", buf), \
             mock.patch.object(translator, "bing_translate_once", return_value=("快速测试", "en")):
            translator.main()

        payload = json.loads(buf.getvalue())
        self.assertTrue(payload["ok"])
        self.assertEqual(payload["text"], "快速测试")
        self.assertEqual(payload["engine"], "bing")
        self.assertEqual(payload["target"], "zh-Hans")
        self.assertEqual(payload["detected"], "en")

    def test_split_chunks_respects_limit_and_boundaries(self) -> None:
        long_text = ("第一句用于测试分段翻译能力。" * 40) + "\n" + ("Second sentence for chunking. " * 40)
        chunks = translator.split_chunks(long_text, max_chars=200)
        self.assertGreater(len(chunks), 2)
        for ch in chunks:
            self.assertLessEqual(len(ch), 200)
        self.assertIn("第一句", chunks[0])
        self.assertIn("Second sentence", chunks[-1])

    def test_parse_bing_token_malformed_html_raises_clean_runtime_error(self) -> None:
        with self.assertRaises(RuntimeError) as ctx:
            translator.parse_bing_token("<html><body>captcha page</body></html>")
        self.assertIn("令牌", str(ctx.exception))


if __name__ == "__main__":
    unittest.main()
