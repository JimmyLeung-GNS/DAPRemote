# Unplug and switch development hosts

During development the assistant runs this handoff when the owner says they need to unplug, are unplugging, already unplugged or are stopping to switch computers, devices or AI assistants. No second request for GitHub or Teams is needed. Default to Windows → Mac or Mac → Windows. Respect an explicit destination or exception. “I'll plug it in later”, discussing this rule, a cable step during a test and an unexpected disconnect do not trigger publication. No USB listener or scheduled task is involved.

## Release hardware first

1. Stop feature work. Check active installs, transfers and tests. Finish a critical write safely. Stop any active artwork pass with **Stop** if available and let the pending page settle. If already disconnected, record the last known point and interrupted checks. Do not ask for reconnection just to publish.
2. Tell the owner promptly when the devices can be unplugged. If a write is still active, identify it and report as soon as it finishes. GitHub and Teams can finish afterwards without hardware.
3. Update `docs/status.md`, `docs/development-handoff.md` and affected evidence with dated results, commands, versions, built versus installed packages, unknowns, restrictions and next actions. Keep hardware, hearing, builds, simulation and CI distinct. Preserve private reports and local logs.

## When chats share a checkout

Use one handoff for each unplug. The chat receiving the unplug request coordinates publication. If the owner asks to update another project chat, confirm the project and checkout before sending that chat the stop notice and the link to this workflow. Include the last safe device state. Check for an existing handoff before committing. Other chats should finish their own reports and leave the index, branch updates and Teams delivery to the coordinating chat. Review the combined changes and keep private evidence local. Leave unrelated or unreviewed work untouched. Share the verified commit and remaining checks with the requested chat. Do not start a second deployment or repeat the Teams message.

## Publish and verify

The assistant runs these steps. Use Python 3.9+ (`python` on Windows or `python3` on Mac), Git and the existing HTTPS credential manager or signed-in GitHub CLI. Do not request or share credentials. Work in the checkout root.

1. Inspect `git status --short --branch`, staged and unstaged diffs and untracked files before `git fetch --no-tags origin codex/source-recovery-checkpoint main`. Verify the canonical fetch and push destination. Preserve newer work on both hosts. Reconcile differences without overwriting edits. Leave unrelated edits safe in their original checkout and use a clean worktree if needed.
2. On `codex/source-recovery-checkpoint`, review local commits ahead of GitHub and stage intended source, tests and documentation by explicit path. Exclude secrets, signing files, personal data, raw audits, binaries and screenshots. Run `git diff --cached --check`, review the staged diff and commit with a meaningful message. If nothing changed, reuse the existing commit. Pin the full reviewed SHA with `$sha = git rev-parse HEAD` in PowerShell or `sha=$(git rev-parse HEAD)` on Mac.
3. Run each command below separately. Stop on a nonzero exit and resolve or wait before continuing. Start with a read-only check. After the push settles, if path filters left missing workflows, repeat that check **once** with `--dispatch-missing`. It requests missing simulator runs and exits incomplete. Never supply signing-transfer inputs. Recheck without the flag until all three succeed on that branch and SHA. Apply the same rule to `check --both`.

```sh
python scripts/unplug_handoff.py "$sha" publish
python scripts/unplug_handoff.py "$sha" check
python scripts/unplug_handoff.py "$sha" promote
python scripts/unplug_handoff.py "$sha" check --both
python scripts/unplug_handoff.py "$sha" finish --changes "Reviewed changes and installed versions" --next "First check and remaining blockers"
```

Replace both summaries with facts. To override the destination add `--to Windows`, `--to Mac`, `--to Android` or `--to iPhone` to `finish`. The helper verifies full branch heads via `git ls-remote`, the latest run and its required job on the exact attempt. Promotion uses a normal fast-forward push. Never force-push. A moved tip, skipped required job or failed run blocks promotion. Inspect failure evidence, fix relevant failures, commit and restart with the new SHA. GitHub deployment covers both branches and six results. It grants no permission to install on devices, release to stores or change permissions. Refresh any local source bundle/manifest in use separately without requiring devices.

## Complete the Teams handoff

- `finish` prints the destination prompt on stdout and run links on stderr. Check against the evidence and include constraints and any separate transfer requirements. If publication is genuinely blocked, prepare a partial handoff giving the last verified remote SHA, what remains local and the blocker. Never claim success prematurely.
- **Send it yourself once** through the Teams desktop app to the owner's pinned self-chat only. Verify the signed-in owner's name and self-chat marker in the header. Use the existing signed-in app without a connector, account linking, new chat, channel or email. Follow host desktop rules. On Windows use accessible background controls first. Warn and wait for readiness if foreground input is needed unless already authorized for that interaction. Preserve the owner's draft, clipboard and input.
- Before sending or retrying, look for this handoff in the self-chat. Verify the outgoing message, cleared composer and sent indicator. A draft, a pending send or ambiguous recipient is not delivery. If blocked, keep a private copy under ignored `artifacts/handoff/`, report delivery as unconfirmed and retry when access returns. Avoid duplicate messages on recovery.
- Return the verified GitHub link, full SHA, CI and delivery status, next-host prompt and outstanding checks in the current conversation too. Honor a pause until the owner resumes.

Retain this procedure across host changes. Retire the trigger, helper, tests and corresponding CI references together when the owner confirms development is finished. Preserve historical evidence.

## Destination preparation

| Destination | Resume checks |
|---|---|
| Windows | Reuse or clone the latest handoff branch; inspect local changes, JDK/Android SDK/pinned Flutter, private signing material and connected devices. Read device-continuation.md for this Windows transfer and windows-continuation.md for the previous build recipe, adapting its paths. |
| Mac | Inspect the checkout, pinned Flutter, actual macOS/Xcode, signing/team and simulator/physical iPhone availability. Use mac-continuation.md and mac-iphone-quickstart.md. Do not treat hosted CI as a physical iPhone pass. |
| iPhone or Android | Inspect which repository/execution environment is actually available. A controller phone or chat device is not proof of a desktop build environment. Use an available Windows/Mac build host or existing CI where authorized, and perform only supported device tests. Keep unavailable builds/signing/hardware checks explicitly unverified. |

Do not assume `main` is current. On an existing checkout, inspect uncommitted changes before fetching/switching/updating; preserve newer work. No absolute Windows path is required on other devices. Re-inventory device/OS/app versions and authorization state when testing resumes; saved listening reports are historical evidence, not fresh confirmations.

## Continuation prompt

Use the generated prompt above for normal handoffs. If the helper is unavailable, use this template with the verified remote SHA, actual deployment and delivery status, current evidence and destination-specific next steps.

```text
Continue development of DAP Remote from repository
https://github.com/JimmyLeung-GNS/DAPRemote
Branch: codex/source-recovery-checkpoint
Checkpoint: <verified pushed commit>

Read docs/continue-with-another-ai.md first, then AGENTS.md, CODEX_GOAL_PROMPT.txt,
docs/development-handoff.md, docs/device-switch-handoff.md,
docs/implementation-plan.md, docs/status.md and docs/ui-branding-plan.md
in the current checkout. Follow the latest dated evidence and preserve the
older verified trials and failed or interrupted runs separately.
Inspect the branch, local changes, remote checkpoint, host OS/toolchain,
signing access and connected hardware. Preserve any newer work and adapt
the platform continuation guide to this environment; do not assume the old
Windows paths or that a phone can perform desktop/Xcode builds.
Use background commands, APIs and direct ADB. Leave Windows tabs, focus,
cursor and clipboard alone. Check the devices without routine listening
questions. Preserve approval, volume and Apple Music’s SD Card destination.
Only install for a specific change with a matching signer.

Resume the unfinished implementation and appropriate testing. Preserve the
shared Flutter phone UI with native Kotlin/Swift Bluetooth, Bluetooth-only
control, existing Mango playback, Apple Music-managed downloads and the
accepted optional screen-on/unlocked browsing modes. Keep source-local audio,
simulations, builds and physical phone Bluetooth evidence separate. Do not
claim unverified hardware features work. Read the current handoff test report
and physical runbook before installing or testing controller handoff.

Complete independent work when hardware or signing is unavailable and record
precise next steps. Never request or upload keys or credentials. On an unplug or device/AI switch request, follow docs/device-switch-handoff.md
through both GitHub branches, the Teams desktop self-chat and the new prompt.
```
