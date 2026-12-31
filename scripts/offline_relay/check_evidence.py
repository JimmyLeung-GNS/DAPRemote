"""Check the local relay evidence in sequence without contacting a device."""
from __future__ import annotations

import argparse
import json
import re
from datetime import datetime
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
LAB = ROOT / "artifacts" / "relay"
RADIO = LAB.parent / "bt-radio"
REMOTE = "c15dcd6bd6b4d9d46118ce638011e558344f1095ce20f6d936ad58e1d4b0befd"
REMOTE_42 = "497f07ee45ee09fa35b14ae3ab5deebfff6750ac94c3ef40c7f78a499ab6bee2"
HELPER = "cc240e4384e9547f5f4c426c76ec1a3db01f6c03538cfc4ab04a2008b85357b1"


def require(ok, message):
    if not ok:
        raise ValueError(message)


def parse_time(text):
    return datetime.fromisoformat(text.replace("Z", "+00:00"))


def read(name):
    return json.loads((LAB / name).read_text(encoding="utf-8-sig"))


def events():
    text = (LAB / "checks.jsonl").read_text(encoding="utf-8-sig")
    require(not re.search(r"\b(?:[a-f0-9]{2}:){5}[a-f0-9]{2}\b|\b[0-9]{6,8}\b", text, re.I),
            "Review the redacted log")
    rows = [json.loads(s) for s in text.splitlines()]
    require(all(parse_time(a["at"]) <= parse_time(b["at"]) for a, b in zip(rows, rows[1:])),
            "Observation order changed")
    return rows


def index(rows, label, after=-1, **checks):
    for i in range(after + 1, len(rows)):
        row = rows[i]
        if row.get("event") == label and all(row.get(k) == v for k, v in checks.items()):
            return i
    raise ValueError(f"Missing observation for {label}")


def simulated(rows):
    for machine in ("windows", "wsl"):
        text = (LAB / f"boundary-{machine}-16.txt").read_text(encoding="utf-8-sig")
        require("Ran 16 tests" in text and text.strip().endswith("OK"), "Boundary tests")
    check = index(rows, "Rehearsal completed", storedBondOnly=True, protectedInfo=True,
                  onePhysicalSideBond=1, applicationWrites=0)
    arm = index(rows, "Virtual accessory paired locally", check, avd="DAPBondRehearsal",
                comparisonTwice=True, sharingOff=True, realRadio=False)
    screen = index(rows, "Virtual Remote displayed Verify this app", arm, tapped=False)
    auth = index(rows, "Isolated relay rehearsal passed", screen, direct=True,
                 challengeMatched=True, approvalStoreSame=True, upstreamClosedBeforeReply=True)
    auth = index(rows, "Disposable public test issuer installed in isolated virtual player", auth,
                 realIssuerUsed=False)
    for _ in range(2):
        auth = index(rows, "Isolated relay rehearsal passed", auth, direct=False,
                     challengeMatched=True, approvalStoreSame=True, upstreamClosedBeforeReply=True,
                     followupBlocked=True)
    for avd in ("DAPBondRehearsal", "DAPBondClient"):
        initial = index(rows, "APK checked in emulator", avd=avd, sha=REMOTE,
                        package="org.dx340.remote.controller")
        index(rows, "APK checked in emulator", avd=avd, sha=HELPER,
              package="org.dx340.lab.bond", upgrade=True)
        updated = index(rows, "APK checked in emulator", initial, avd=avd, sha=REMOTE_42,
                        package="org.dx340.remote.controller", upgrade=True)
        index(rows, "Guest Remote updated", updated, avd=avd, release=42, retainedBond=True,
              unchangedHelper=True, appIdAndDataMarkersSame=True, permissionsSame=True)
    request = index(rows, "Regular Remote Connect", auth, avd="DAPBondRehearsal",
                    installedRelease=42)
    final = index(rows, "Isolated relay rehearsal passed", request, installedRelease=42,
                  direct=False, savedBond=True, challengeMatched=True, approvalStoreSame=True,
                  upstreamClosedBeforeReply=True, followupBlocked=True)
    index(rows, "Simulated stop screen verified", final, release=42, localStatus=3)
    index(rows, "Virtual accessory paired locally", avd="DAPBondClient",
          comparisonTwice=True, sharingOff=True, realRadio=False, systemBonds=1)
    index(rows, "Lab source consistency", packagedModulesChecked=8, androidSourcesIdentical=True,
          pythonSyntaxTreesMatched=True, guardModulesChecked=3)
    print("PASS   Isolated Android rehearsals, matching APKs and Windows/Linux boundary checks")


def handoff(session):
    require(re.fullmatch(r"run4|relay[1-9]", session), "Unrecognized session")
    lines = (RADIO / ("admin-" + session + ".txt")).read_text().splitlines()
    sequence = ("UAC-approved lab started", "Signed usbipd-win 5.3.0 MSI result 0",
                "New USB/IP firewall rule limited to one WSL address", "READY ",
                "Returning the adapter to Windows", "AX210 no longer shared",
                "Remove temporary usbipd-win MSI result 0", "Administrator task finished")
    require(len(lines) == len(sequence) and all(text in line for text, line in zip(sequence, lines)),
            "Review administrator log")
    times = [parse_time(line.split()[0]) for line in lines]
    require(times == sorted(times) and (times[4] - times[3]).total_seconds() <= 422,
            "Review handoff timing")
    return times[3], times[4], times[-1]


def transport(row, role):
    run = row["run"]
    require(re.fullmatch(role + "[1-9]", run), "Bad session tag")
    lines = (LAB / (run + "-transport.txt")).read_text().splitlines()
    require(lines[0] == "Verified exclusive radio" and lines[-1] == "Radio closed, one link ended",
            "Missing USB guard or link shutdown")
    require(lines.count("Encryption restored") == 1 and not any(x.startswith("Blocked") for x in lines),
            "USB encryption check failed")
    commands = set(row["commands"])
    require({"2005", "2019", "0406"} <= commands and bool(commands & {"200d", "2043"}),
            "Static identity, connect, encryption and disconnect needed")
    require(not commands.intersection({"201a", "201b", "200a", "2039", "0405"}),
            "Unexpected pairing, advertising or Classic command")
    require(row["transportExit"] == row["denied"] == 0 and
            all(row[k] for k in ("matchingController", "ownRandomStatic", "central",
                                 "encryptionVerified", "singleLinkClosed")), "Link state")
    require(lines.count("One HELLO validated") == int(role == "route"),
            "Unexpected count of application greetings")


def physical(rows, sessions):
    intervals = [handoff(s) for s in sessions]
    require(intervals == sorted(intervals), "Specify handoffs in chronological order")
    baseline = read("baseline.json")
    restored = read("restore.json")
    for record in (baseline, restored):
        require(record["status"] == "OK" and record["pairedGuestRetained"] and
                not any(record[k] for k in ("wslLabRunning", "avdRunning", "usbipdInstalled",
                    "forwardingService", "temporarySystemDriver", "firewallRules",
                    "labListeners", "adbForwards")), "Check Windows restoration")
    require(baseline["driver"] == restored["driver"], "Original driver missing")
    require(parse_time(baseline["utc"]) < intervals[0][0] < intervals[-1][2] < parse_time(restored["utc"]),
            "Restoration timestamp")
    window = [r for r in rows if parse_time(baseline["utc"]) <= parse_time(r["at"]) <= parse_time(restored["utc"])]
    def radio(role, after):
        n = index(window, "Physical radio session closed", after, encryptionVerified=True,
                  singleLinkClosed=True, denied=0, transportExit=0)
        while not window[n]["run"].startswith(role):
            n = index(window, "Physical radio session closed", n, encryptionVerified=True,
                      singleLinkClosed=True, denied=0, transportExit=0)
        item = window[n]
        require(any(a <= parse_time(item["at"]) <= b for a,b,_ in intervals), "Outside handoff")
        transport(item, role)
        return n
    win = dict(classic=5, lowEnergy=3, allRegistrationsMatchThisBaseline=True,
               bothDX340EndpointsAndProtectionMatchEarlierTests=True, active=0)
    offline = index(window, "Both hardware devices offline", bluetooth=True,
                    noDefaultNetwork=True, wifiOff=True, cellularOff=True)
    start = index(window, "Windows inventory", offline, phase="before", **win)
    verified = index(window, "Two installed builds and original link checked", start,
                     pixelBuild=42, playerBuild=1, originalPixelLink=True, networkOff=True)
    setup = index(window, "Pixel ready in Setup", verified, approved=True, release=42)
    opened = index(window, "Player setup open", setup, viaComputerCertificate=True, usedPIN=False)
    p = radio("probe", opened)
    require(window[p]["attributeWrites"] == 0, "Probe must never write")
    proof = index(window, "Saved DX340 bond reconnected", p, encrypted=True, applicationWrites=0)
    remote = index(window, "Regular Remote Connect", proof, avd="DAPBondClient", installedRelease=42)
    r = radio("route", remote)
    done = index(window, "Physical HELLO round trip", r, installedRelease=42, challengeMatched=True,
                 linkClosedFirst=True, signedFollowupBlocked=True, openingMessages=1,
                 enrollmentMessages=0, controlMessages=0, physicalPairingsAdded=0)
    require(window[r]["attributeWrites"] == window[done]["upstreamFrames"] + 1, "Subscription and HELLO only")
    index(window, "DX340 approval state", done, pendingInstallations=0, trustedComputerRetained=True)
    back = index(window, "Pixel reconnected", done, previews=window[setup]["previews"],
                 unchanged=True, disconnectVisible=True)
    index(window, "DX340 inventory after test", back, playerBonds=9, approvalFileMatch=True,
          originalInventoryAndApprovalsMatch=True, knownConnectionSame=True, knownConnections=1)
    index(window, "After physical test", back, originalPixelConnection=True,
          playerStoreUnchanged=True, deviceInstallsUnchanged=True, savedLabBondVerified=True,
          localChannelsRemoved=True)
    index(window, "Windows inventory", r, phase="after", **win)
    index(window, "Device network flags", back, phase="restore", sameAsArrival=True)
    print("PASS   Physical encrypted read, single Remote HELLO, local stop and restoration")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    select = parser.add_mutually_exclusive_group(required=True)
    select.add_argument("--simulated", action="store_true")
    select.add_argument("--physical", nargs="+", metavar="SESSION")
    args = parser.parse_args()
    data = events()
    simulated(data)
    if args.physical:
        physical(data, args.physical)
