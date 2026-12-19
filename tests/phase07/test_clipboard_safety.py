#!/usr/bin/env python3
"""Phase 07-R1 / R1-1 — negative controls & substitute-clipboard scenarios (JVM-free, no OS clipboard).

Run:  python tests/phase07/test_clipboard_safety.py -v
Nothing here touches the real Windows clipboard: the only "OS" backends are in-process spies.
"""
from __future__ import annotations

import json
import os
import sys
import unittest
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import clipboard_gateway as cg  # noqa: E402


class SpyBackend:
    def __init__(self):
        self.calls: list[tuple[str, object]] = []

    def __call__(self, op, payload=None):
        self.calls.append((op, payload))
        if op == "read":
            return "SPY-OS-CLIPBOARD-TEXT"
        return True


class DefaultGatewayTests(unittest.TestCase):
    def test_default_env_has_no_isolation(self):
        self.assertFalse(cg.isolated_session_attested({}))
        self.assertFalse(cg.isolated_session_attested({cg.ENV_ISOLATION: "independent-session"}))
        self.assertFalse(cg.isolated_session_attested({cg.ENV_VM: "1"}))
        self.assertTrue(cg.isolated_session_attested({cg.ENV_ISOLATION: "independent-session", cg.ENV_VM: "1"}))

    def test_negative_control_default_gateway_denies_read_write_restore_without_backend_call(self):
        spy = SpyBackend()
        gw = cg.SystemClipboardGateway(os_backend=spy, env={})
        for op, call in (("read", gw.read_text), ("write", lambda: gw.write_text("x")), ("restore", lambda: gw.restore("x"))):
            with self.subTest(op=op):
                with self.assertRaises(cg.ClipboardAccessDenied) as cm:
                    call()
                self.assertIn("CLIPBOARD_GUARD_DENIED", str(cm.exception))
        self.assertEqual(spy.calls, [], "default mode must never reach the OS backend")
        self.assertEqual(gw.counters.os_calls, 0)
        self.assertEqual(gw.counters.denied, 3)
        self.assertIn("safeMode=True", gw.line())
        self.assertIn("osClipboardCalls=0", gw.line())

    def test_negative_control_accidental_unguarded_call_is_caught_and_fails_the_case(self):
        """If a test forgets the guard and calls the gateway in default mode, the exception fails it."""
        gw = cg.SystemClipboardGateway(os_backend=SpyBackend(), env={})

        def a_test_that_forgot_the_guard():
            gw.read_text()
            return "would have passed if the guard were missing"

        with self.assertRaises(cg.ClipboardAccessDenied):
            a_test_that_forgot_the_guard()
        self.assertEqual(gw.counters.denied_reads, 1)
        self.assertEqual(gw.counters.os_reads, 0)

    def test_seam_env_alone_does_not_authorise_os_clipboard(self):
        spy = SpyBackend()
        env = {cg.ENV_SEAM: "1"}
        self.assertFalse(cg.isolated_session_attested(env))
        gw = cg.SystemClipboardGateway(os_backend=spy, env=env)
        with self.assertRaises(cg.ClipboardAccessDenied):
            gw.read_text()
        self.assertEqual(spy.calls, [])
        self.assertIn("seamRequested=True", gw.line())

    def test_only_full_isolated_session_attestation_allows_os_backend(self):
        spy = SpyBackend()
        gw = cg.SystemClipboardGateway(os_backend=spy, env={cg.ENV_ISOLATION: "independent-session", cg.ENV_VM: "1"})
        self.assertEqual(gw.read_text(), "SPY-OS-CLIPBOARD-TEXT")
        self.assertTrue(gw.write_text("synthetic"))
        self.assertEqual(spy.calls, [("read", None), ("write", "synthetic")])
        self.assertEqual(gw.counters.os_calls, 2)
        self.assertEqual(gw.counters.denied, 0)


class SubstituteClipboardTests(unittest.TestCase):
    def test_no_text(self):
        cb = cg.InMemoryClipboard()
        snap = cb.read()
        self.assertEqual(snap.kinds, frozenset())
        self.assertIsNone(snap.text)
        self.assertEqual(snap.evidence_view()["kinds"], [])

    def test_image_only(self):
        cb = cg.InMemoryClipboard(); cb.set_content("image", "<png-bytes>")
        snap = cb.read()
        self.assertEqual(snap.kinds, {"image"}); self.assertIsNone(snap.text)
        self.assertEqual(snap.evidence_view()["kinds"], ["image"])

    def test_file_list_only(self):
        cb = cg.InMemoryClipboard(); cb.set_content("files", ["C:/synthetic/a.txt", "C:/synthetic/b.bin"])
        snap = cb.read()
        self.assertEqual(snap.kinds, {"files"}); self.assertEqual(len(snap.files), 2); self.assertIsNone(snap.text)

    def test_multi_format(self):
        cb = cg.InMemoryClipboard(); cb.set_content("text", "hello"); cb.kinds.add("rich"); cb.rich = "<b>hello</b>"
        snap = cb.read()
        self.assertEqual(snap.kinds, {"text", "rich"})

    def test_read_exception_must_fail_not_silently_continue(self):
        cb = cg.InMemoryClipboard(); cb.fail_read = True
        with self.assertRaises(cg.ClipboardReadError):
            cb.read()

    def test_user_copies_new_content_during_test_restore_is_refused_and_user_content_kept(self):
        cb = cg.InMemoryClipboard(); cb.set_content("text", "synthetic-before")
        snap = cb.read()                      # start of test
        cb.user_copies("text", "USER-NEW-COPY")   # user copies something new during the test
        decision = cg.decide_restore(snap, cb, child_alive=True)
        self.assertEqual(decision["status"], "failed_content_changed")
        self.assertFalse(decision["wrote"])
        self.assertEqual(cb.text, "USER-NEW-COPY", "must not overwrite the user's newer content")
        self.assertEqual(cb.restore_writes, 0)

    def test_restore_failure_must_fail_and_leave_clipboard_unchanged(self):
        cb = cg.InMemoryClipboard(); cb.set_content("text", "synthetic-before")
        snap = cb.read(); cb.fail_restore = True
        decision = cg.decide_restore(snap, cb, child_alive=True)
        self.assertEqual(decision["status"], "failed_restore")
        self.assertFalse(decision["wrote"]); self.assertEqual(cb.text, "synthetic-before")
        self.assertEqual(cb.restore_writes, 0)

    def test_child_process_exited_means_no_write(self):
        cb = cg.InMemoryClipboard(); cb.set_content("text", "synthetic-before")
        snap = cb.read()
        decision = cg.decide_restore(snap, cb, child_alive=False)
        self.assertEqual(decision["status"], "failed_child_exited")
        self.assertFalse(decision["wrote"]); self.assertEqual(cb.restore_writes, 0)

    def test_unsupported_formats_are_never_blindly_restored(self):
        for kind, value in (("image", "<png>"), ("files", ["a.txt"])):
            with self.subTest(kind=kind):
                cb = cg.InMemoryClipboard(); cb.set_content(kind, value)
                snap = cb.read()
                decision = cg.decide_restore(snap, cb, child_alive=True)
                self.assertEqual(decision["status"], "failed_unsupported_formats")
                self.assertFalse(decision["wrote"]); self.assertEqual(cb.restore_writes, 0)

    def test_no_snapshot_means_no_write(self):
        cb = cg.InMemoryClipboard(); cb.set_content("text", "x")
        decision = cg.decide_restore(None, cb, child_alive=True)
        self.assertEqual(decision["status"], "failed_no_snapshot"); self.assertFalse(decision["wrote"])
        self.assertEqual(cb.restore_writes, 0)

    def test_positive_control_text_only_unchanged_restores(self):
        cb = cg.InMemoryClipboard(); cb.set_content("text", "synthetic-before")
        snap = cb.read()
        decision = cg.decide_restore(snap, cb, child_alive=True)
        self.assertEqual(decision["status"], "restored"); self.assertTrue(decision["wrote"])
        self.assertEqual(cb.text, "synthetic-before"); self.assertEqual(cb.restore_writes, 1)


class EvidenceWhitelistTests(unittest.TestCase):
    def test_evidence_view_has_no_raw_content_or_base64(self):
        secret = "QA-RAW-SECRET-TEXT-1234567890"
        snap = cg.ClipboardSnapshot(kinds=frozenset({"text"}), text=secret, generation=7)
        view = snap.evidence_view()
        blob = json.dumps(view)
        self.assertNotIn(secret, blob)
        self.assertNotIn("QA-RAW-SECRET", blob)
        self.assertTrue(cg.evidence_is_whitelisted(view))
        self.assertNotIn("text", view)
        self.assertEqual(view["kinds"], ["text"])
        self.assertEqual(view["lengths"]["text"], len(secret))

    def test_non_whitelisted_keys_rejected(self):
        self.assertFalse(cg.evidence_is_whitelisted({"raw_text": "x"}))
        self.assertFalse(cg.evidence_is_whitelisted({"token": "x"}))


if __name__ == "__main__":
    result = unittest.main(verbosity=2, exit=False).result
    print("\nCLIPBOARD_GATEWAY_SELFTEST: " + ("PASS" if result.wasSuccessful() else "FAIL"))
    sys.exit(0 if result.wasSuccessful() else 1)
