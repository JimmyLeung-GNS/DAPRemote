"""Offline fixture tests. No personal GitHub, Teams session or device is used."""
import contextlib
import io
import sys
import tempfile
import unittest
from pathlib import Path
from unittest.mock import patch

if __package__:
    from . import unplug_handoff as h
else:
    import unplug_handoff as h


SHA = "a" * 40
TIPS = {h.CHECKPOINT: SHA, h.MAIN: SHA}
PHONE = "phone-verification.yml"


class Actions:
    def __init__(self):
        self.entries = []
        self.jobs = {}
        self.requests = []
        for ref in TIPS:
            for name in h.WORKFLOWS:
                self.add(ref, name)

    def add(self, ref=h.CHECKPOINT, name=PHONE, **values):
        run_id = len(self.entries) + 1
        run = dict(id=run_id, repository=dict(full_name=h.REPO), status="completed",
                   conclusion="success", event="push", run_attempt=1, head_sha=SHA,
                   head_branch=ref, path=".github/workflows/" + name)
        run.update(values)
        self.entries.append(run)
        job = dict(name=h.WORKFLOWS[name], run_id=run_id, run_attempt=1, head_sha=SHA,
                   status="completed", conclusion="success", steps=[dict(conclusion="success")])
        self.jobs[run_id] = [job]
        return job

    def __call__(self, endpoint, ref=None):
        if ref:
            self.requests.append((endpoint, ref))
        elif endpoint.startswith("runs?"):
            return dict(workflow_runs=self.entries, total_count=len(self.entries))
        else:
            return dict(jobs=self.jobs[int(endpoint.split("/")[1])])


class BranchChecks(unittest.TestCase):
    def setUp(self):
        self.api = Actions()
        self.output = io.StringIO()
        for cm in (patch.object(h, "heads", return_value=TIPS),
                   patch.object(h, "github", return_value=self.api),
                   patch.object(h, "preflight"), patch.object(h, "push"),
                   contextlib.redirect_stdout(self.output), contextlib.redirect_stderr(io.StringIO())):
            cm.__enter__()
            self.addCleanup(cm.__exit__, None, None, None)

    def run_step(self, *args):
        with patch.object(sys, "argv", ["handoff", SHA, *args]):
            h.main()

    def finish(self, host):
        self.run_step("finish", "--to", host, "--changes", "Saved progress", "--next", "Check Stop")

    def test_exact_six_generate_destination_specific_prompt(self):
        for host, keyword in [("Windows", "ADB"), ("Mac", "Xcode")]:
            self.output.seek(0)
            self.output.truncate()
            self.finish(host)
            text = self.output.getvalue()
            for item in (host, keyword, SHA, h.CHECKPOINT, h.URL, "Saved progress", "Check Stop"):
                self.assertIn(item, text)
        self.assertFalse(self.api.requests)
        h.push.assert_not_called()

    def test_promote_does_not_require_main_ci_before_main_is_pushed(self):
        self.api.entries = self.api.entries[:3]
        self.run_step("promote")
        h.push.assert_called_once_with(SHA, h.MAIN, TIPS)
        with self.assertRaises(h.Blocked):
            self.finish("Mac")
        self.assertEqual("", self.output.getvalue())

    def test_foreign_or_stale_runs_cannot_replace_missing_workflow(self):
        self.api.entries[2]["event"] = "pull_request"
        self.api.add(head_sha="b" * 40)
        self.api.add(repository={"full_name": "another/repo"})
        self.api.add(path="unrelated/" + PHONE)
        with self.assertRaises(h.Blocked):
            self.run_step("promote")
        h.push.assert_not_called()

    def test_dispatch_only_missing_current_branch_simulators(self):
        self.api.entries[2]["event"] = "pull_request"
        self.api.entries[0]["status"] = "queued"
        self.api.entries[1]["conclusion"] = "failure"
        with self.assertRaises(h.Blocked):
            self.run_step("check", "--dispatch-missing")
        self.assertEqual([(f"workflows/{PHONE}/dispatches", h.CHECKPOINT)], self.api.requests)
        self.api.add(status="in_progress", conclusion=None)
        with self.assertRaises(h.Blocked):
            self.run_step("check", "--dispatch-missing")
        self.assertEqual(1, len(self.api.requests))

    def test_failed_or_pending_newer_attempt_blocks_previous_success(self):
        for state in ("failure", "cancelled", "skipped", "timed_out", None):
            self.api.add(status="completed" if state else "in_progress", conclusion=state)
            with self.assertRaises(h.Blocked):
                self.run_step("promote")
        h.push.assert_not_called()

    def test_skipped_job_step_or_previous_attempt_never_counts(self):
        for fields in [dict(conclusion="skipped"), dict(steps=[]), dict(run_attempt=9),
                       dict(head_sha="b" * 40), dict(steps=[dict(conclusion="skipped")])]:
            self.api.add().update(fields)
            with self.assertRaises(h.Blocked):
                self.run_step("promote")
        h.push.assert_not_called()

    def test_private_transfer_does_not_count_as_simulator_evidence(self):
        self.api.entries[2]["event"] = "pull_request"
        job = self.api.add(event="workflow_dispatch")
        self.api.jobs[job["run_id"]].append(dict(job, name="ios-device"))
        job["conclusion"] = "skipped"
        with self.assertRaises(h.Blocked):
            self.run_step("promote")
        h.push.assert_not_called()

    def test_moved_tip_stops_promotion_and_message(self):
        for action in [lambda: self.run_step("promote"), lambda: self.finish("Mac")]:
            h.heads.side_effect = [TIPS, {**TIPS, h.CHECKPOINT: "b" * 40}]
            with self.assertRaises(h.Blocked):
                action()
        h.push.assert_not_called()
        self.assertEqual("", self.output.getvalue())


class LocalGit(unittest.TestCase):
    """Exercise real fast-forwards between isolated local repos, never GitHub."""
    def setUp(self):
        folder = tempfile.TemporaryDirectory()
        self.addCleanup(folder.cleanup)
        base = Path(folder.name)
        clone, server = base / "development", base / "remote.git"
        clone.mkdir()
        self.root = clone
        env = dict(h.ENV, GIT_CONFIG_NOSYSTEM="1", GIT_CONFIG_GLOBAL=str(base / "empty"),
                   GIT_ALLOW_PROTOCOL="file", GIT_AUTHOR_NAME="Fixture", GIT_COMMITTER_NAME="Fixture",
                   GIT_AUTHOR_EMAIL="test@example.invalid", GIT_COMMITTER_EMAIL="test@example.invalid")
        for cm in (patch.object(h, "ROOT", clone), patch.object(h, "ENV", env),
                   contextlib.redirect_stdout(io.StringIO())):
            cm.__enter__()
            self.addCleanup(cm.__exit__, None, None, None)
        h.git("init", "--bare", str(server))
        h.git("init", "-b", h.CHECKPOINT)
        h.git("remote", "add", "origin", str(server))
        h.git("commit", "--allow-empty", "-m", "initial")
        self.before = h.git("rev-parse", "HEAD")
        h.git("push", "origin", "HEAD:refs/heads/main", "HEAD:refs/heads/" + h.CHECKPOINT)
        h.git("commit", "--allow-empty", "-m", "handoff")
        self.after = h.git("rev-parse", "HEAD")

    def test_wrong_destination_dirty_tree_wrong_branch_or_sha(self):
        with self.assertRaises(h.Blocked):
            h.preflight(self.after)
        h.git("remote", "set-url", "origin", h.URL + ".git")
        h.preflight(self.after)
        with self.assertRaises(h.Blocked):
            h.preflight(self.before)
        h.git("remote", "set-url", "--push", "origin", h.URL + "-fork.git")
        with self.assertRaises(h.Blocked):
            h.preflight(self.after)
        h.git("remote", "set-url", "--push", "origin", h.URL + ".git")
        h.git("switch", "-c", "other")
        with self.assertRaises(h.Blocked):
            h.preflight(self.after)
        h.git("switch", h.CHECKPOINT)
        (self.root / "unsaved.txt").write_text("work in progress")
        with self.assertRaises(h.Blocked):
            h.preflight(self.after)

    def test_checkpoint_then_main_idempotent_and_no_rewind(self):
        with patch.object(h, "preflight"):
            with self.assertRaises(h.Blocked):
                h.push(self.after, h.MAIN, h.heads())
            self.assertEqual(self.before, h.heads()[h.MAIN])
            h.push(self.after, h.CHECKPOINT, h.heads())
            self.assertEqual({h.CHECKPOINT: self.after, h.MAIN: self.before}, h.heads())
            for _ in range(2):
                h.push(self.after, h.MAIN, h.heads())
            with self.assertRaises(h.Blocked):
                h.push(self.before, h.CHECKPOINT, h.heads())
            self.assertEqual({h.CHECKPOINT: self.after, h.MAIN: self.after}, h.heads())
