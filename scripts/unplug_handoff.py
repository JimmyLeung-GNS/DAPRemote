"""One-shot DAP Remote handoff steps. See docs/device-switch-handoff.md.

The assistant reviews and commits changes before publish and verifies delivery in
the Teams app after finish. This program never uses devices or sends messages.
"""
import argparse
import json
import os
import platform
import re
import subprocess
import sys
import urllib.error
import urllib.request
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
REPO = "JimmyLeung-GNS/DAPRemote"
URL = "https://github.com/" + REPO
CHECKPOINT = "codex/source-recovery-checkpoint"
MAIN = "main"
WORKFLOWS = {
    "apple-verification.yml": "simulator",
    "apple-preparation.yml": "simulator-preparation",
    "phone-verification.yml": "ios-simulator",
}
ENV = dict(os.environ, GIT_TERMINAL_PROMPT="0", GCM_INTERACTIVE="never",
           GIT_ASKPASS="", GH_PROMPT_DISABLED="1")


class Blocked(Exception):
    pass


def git(*args):
    result = subprocess.run(["git", *args], cwd=ROOT, env=ENV, capture_output=True,
                            encoding="utf-8", errors="replace", timeout=90)
    if result.returncode:
        raise Blocked(f"git {args[0]} failed. Inspect locally and preserve both histories.")
    return result.stdout.strip()


def preflight(sha):
    if not re.fullmatch("[a-f0-9]{40}", sha) or git("rev-parse", "HEAD") != sha:
        raise Blocked("Pin the full reviewed local HEAD.")
    if git("branch", "--show-current") != CHECKPOINT or git("status", "--porcelain", "-uall"):
        raise Blocked("Review local work and commit intended changes on the checkpoint first.")
    if any((ROOT / git("rev-parse", "--git-path", marker)).exists() for marker in
           ("MERGE_HEAD", "CHERRY_PICK_HEAD", "REVERT_HEAD", "rebase-apply", "rebase-merge")):
        raise Blocked("Resolve the unfinished Git operation before publishing.")
    expected = {prefix + REPO + suffix for suffix in ("", ".git")
                for prefix in ("https://github.com/", "git@github.com:", "ssh://git@github.com/")}
    for options in ([], ["--push"]):
        if git("remote", "get-url", *options, "--all", "origin") not in expected:
            raise Blocked("Expected one canonical DAPRemote origin for fetch and push.")


def heads():
    refs = ["refs/heads/" + branch for branch in (CHECKPOINT, MAIN)]
    lines = git("ls-remote", "--heads", "origin", *refs).splitlines()
    tips = {ref[len("refs/heads/"):]: value for value, ref in (line.split() for line in lines)}
    if tips.keys() != {CHECKPOINT, MAIN}:
        raise Blocked("Expected both existing branches on GitHub.")
    return tips


def push(sha, branch, tips):
    if branch == MAIN and tips[CHECKPOINT] != sha:
        raise Blocked("Checkpoint must already match the reviewed SHA.")
    if tips[branch] != sha:
        git("fetch", "--no-tags", "--no-recurse-submodules", "origin", "refs/heads/" + branch)
        git("merge-base", "--is-ancestor", tips[branch], sha)
        preflight(sha)
        if heads() != tips:
            raise Blocked("Remote changed during review. Reconcile and retry.")
        git("-c", "remote.origin.mirror=false", "push", "--no-follow-tags", "--recurse-submodules=no", "origin",
            f"{sha}:refs/heads/{branch}")
    after = heads()
    if after[branch] != sha or after[CHECKPOINT] != sha:
        raise Blocked("Branch moved. Recheck the remote before continuing.")
    print(f"Verified {branch} {sha}")


class NoRedirect(urllib.request.HTTPRedirectHandler):
    def redirect_request(self, *args, **kwargs):
        return None


def github():
    # Reuse the existing local HTTPS session or signed-in GitHub CLI (SSH clones).
    # Never put credentials on the command line, in receipts or in error output.
    result = subprocess.run(["git", "credential", "fill"], cwd=ROOT, env=ENV,
                            input=f"protocol=https\nhost=github.com\npath={REPO}.git\n\n",
                            capture_output=True, text=True, timeout=25)
    fields = dict(line.split("=", 1) for line in result.stdout.splitlines() if "=" in line)
    token = fields.get("password") if not result.returncode and fields.get("host") == "github.com" else None
    if not token:
        try:
            auth = subprocess.run(["gh", "auth", "token", "--hostname", "github.com"],
                                  cwd=ROOT, env=ENV, capture_output=True, text=True, timeout=25)
            token = auth.stdout.strip() if not auth.returncode else None
        except FileNotFoundError:
            pass
    if not token:
        raise Blocked("No existing GitHub Actions session available.")
    client = urllib.request.build_opener(NoRedirect())

    def request(endpoint, ref=None):
        data = json.dumps({"ref": ref}).encode() if ref else None
        req = urllib.request.Request(f"https://api.github.com/repos/{REPO}/actions/{endpoint}",
                                     data=data, headers={"Authorization": "Bearer " + token,
                                                        "Accept": "application/vnd.github+json",
                                                        "Content-Type": "application/json"})
        with client.open(req, timeout=45) as response:
            if data is None:
                return json.load(response)
    return request


def latest(api, sha, branches):
    result = {}
    listing = api(f"runs?head_sha={sha}&per_page=100")
    if listing["total_count"] > len(listing["workflow_runs"]):
        raise Blocked("Incomplete workflow history. Inspect the full set before releasing.")
    for run in sorted(listing["workflow_runs"], key=lambda r: r["id"], reverse=True):
        ref = run["head_branch"]
        filename = run["path"].split("/")[-1]
        if (ref not in branches or run["head_sha"] != sha or filename not in WORKFLOWS
                or run["event"] not in ("push", "workflow_dispatch")
                or run["path"] != ".github/workflows/" + filename
                or run["repository"]["full_name"] != REPO or (ref, filename) in result):
            continue
        status = run["status"]
        if status == "completed":
            status = run["conclusion"]
            if status == "success" or filename == "phone-verification.yml":
                attempt = f"runs/{run['id']}/attempts/{run['run_attempt']}"
                jobs = api(attempt + "/jobs?per_page=100")["jobs"]
                jobs = {j["name"]: j for j in jobs if j["run_id"] == run["id"]
                        and j["run_attempt"] == run["run_attempt"] and j["head_sha"] == sha}
                job = jobs.get(WORKFLOWS[filename])
                # A private signing-transfer run is not an ordinary simulator run.
                if ("ios-device" in jobs and jobs["ios-device"]["conclusion"] != "skipped"
                        and job and job["conclusion"] == "skipped"):
                    continue
                if status == "success" and (not job or job["conclusion"] != "success"
                        or job["status"] != "completed" or not job["steps"]
                        or any(other["conclusion"] != "skipped" or other["name"] != "ios-device"
                               for other in jobs.values() if other != job)
                        or any(step["conclusion"] != "success" for step in job["steps"])):
                    status = "unverified job"
        result[ref, filename] = (status, run["id"])
    return result


def checks(api, sha, branches, dispatch=False):
    before = heads()
    if any(before[b] != sha for b in branches):
        raise Blocked("Verify each requested branch points to the reviewed commit.")
    runs = latest(api, sha, branches)
    ready = True
    for branch in branches:
        for filename in WORKFLOWS:
            state, number = runs.get((branch, filename), ("missing", None))
            if not number and dispatch:
                if heads() != before:
                    raise Blocked("Branch changed before dispatch.")
                api(f"workflows/{filename}/dispatches", branch)
                state = "requested"
            ready &= state == "success"
            link = f"{URL}/actions/runs/{number}" if number else ""
            print(branch, filename, state, link, file=sys.stderr)
    current = heads()
    if before != current:
        raise Blocked("Branch changed during verification.")
    if not ready:
        raise Blocked("Required checks are incomplete. Wait for active runs or investigate failures.")
    return current


def prompt(sha, destination, changes, next_step):
    host = {"Mac": "Verify Xcode, signing and physical Apple devices locally.",
            "Windows": "Check Flutter, Java, Android SDK and ADB in the background.",
            "iPhone": "Use a Mac for signed Apple builds.",
            "Android": "Use a Windows or Mac build host and direct ADB."}[destination]
    return "\n".join([
        f"DAP Remote · Continue on {destination}",
        f"{URL} · {CHECKPOINT} · {sha}",
        "Checkpoint and main match. Three GitHub workflows passed on each branch.",
        f"Changes — {changes}",
        f"Next — {next_step}",
        f"{URL}/blob/{sha}/docs/development-handoff.md",
        "Inspect local edits before fetching. Preserve newer work. Read docs/continue-with-another-ai.md "
        "first, then AGENTS.md and the latest evidence. " + host,
        "Keep control offline over Bluetooth. Preserve device data, approvals, pairings, permissions, "
        "volume, Mango, SD downloads, lyrics and backups. Verify signers before any authorized update. "
        "Keep keys private. CI does not verify hardware. Follow current device test limits.",
    ])


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("sha", help="Reviewed 40-character checkpoint commit")
    steps = parser.add_subparsers(dest="action", required=True)
    steps.add_parser("publish", help="Fast-forward only the checkpoint to the reviewed commit")
    check = steps.add_parser("check", help="Inspect the exact branch and commit")
    check.add_argument("--both", action="store_true")
    check.add_argument("--dispatch-missing", action="store_true",
                       help="Request absent simulator runs once push events have settled")
    steps.add_parser("promote", help="Recheck the checkpoint before fast-forwarding main")
    finish = steps.add_parser("finish", help="Recheck all six and print a Teams draft")
    finish.add_argument("--to", choices=["Mac", "Windows", "Android", "iPhone"],
                        default={"Windows": "Mac", "Darwin": "Windows"}.get(platform.system()),
                        required=platform.system() not in ("Windows", "Darwin"))
    finish.add_argument("--changes", required=True, help="One reviewed, non-private summary")
    finish.add_argument("--next", required=True, help="Next test and any physical blockers")
    args = parser.parse_args()
    preflight(args.sha)
    if args.action == "publish":
        push(args.sha, CHECKPOINT, heads())
        return
    both = args.action == "finish" or getattr(args, "both", False)
    refs = (CHECKPOINT, MAIN) if both else (CHECKPOINT,)
    tips = checks(github(), args.sha, refs, getattr(args, "dispatch_missing", False))
    if args.action == "promote":
        push(args.sha, MAIN, tips)
    elif args.action == "finish":
        print(prompt(args.sha, args.to, args.changes, args.next))


if __name__ == "__main__":
    try:
        main()
    except Blocked as exc:
        sys.exit(str(exc))
    except urllib.error.HTTPError as exc:
        sys.exit(f"GitHub Actions returned HTTP {exc.code}. Recheck before retrying.")
    except (OSError, subprocess.SubprocessError, KeyError, ValueError):
        sys.exit("Handoff interrupted. Verify Git and GitHub state before retrying.")
