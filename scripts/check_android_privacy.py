"""Check release APK manifests decoded by 'apkanalyzer manifest print' without a device."""

import argparse
from pathlib import Path
import xml.etree.ElementTree as ET

ANDROID = "{http://schemas.android.com/apk/res/android}"
HOST = "org.dx340.remote.host"
PHONE = "org.dx340.remote.controller"
COMMON = {"BLUETOOTH_CONNECT", "POST_NOTIFICATIONS", "FOREGROUND_SERVICE",
          "FOREGROUND_SERVICE_CONNECTED_DEVICE"}
ACCESS = "android.permission.BIND_ACCESSIBILITY_SERVICE"
LISTENER = "android.permission.BIND_NOTIFICATION_LISTENER_SERVICE"


def require(condition, reason):
    if not condition:
        raise ValueError(reason)


CALLBACK = "org.dx340.remote.dx340_phone.AccountCallbackActivity"


def check_callback(node, enabled):
    expected = "true" if enabled else "false"
    require(node.get(ANDROID + "enabled") == node.get(ANDROID + "exported") == expected and
            node.get(ANDROID + "noHistory") == "true" and node.get(ANDROID + "excludeFromRecents") == "true" and
            node.get(ANDROID + "taskAffinity") == "", "Unexpected browser callback exposure")
    filters = node.findall("intent-filter")
    require(len(filters) == 1, "Expected one browser callback filter")
    rule = filters[0]
    require([item.get(ANDROID + "name") for item in rule.findall("action")] == ["android.intent.action.VIEW"] and
            sorted(item.get(ANDROID + "name", "") for item in rule.findall("category")) ==
            ["android.intent.category.BROWSABLE", "android.intent.category.DEFAULT"] and
            [item.attrib for item in rule.findall("data")] == [{
                ANDROID + "scheme": "org.dx340.remote.account", ANDROID + "host": "signin",
                ANDROID + "path": "/complete"}] and len(rule) == 4, "Unexpected browser callback pattern")


def check(root, package, *, account_sign_in=False):
    require(root.get("package") == package, "Wrong package")
    app = root.find("application")
    require(app is not None and app.get(ANDROID + "debuggable", "false") == "false",
            "Expected a non-debuggable release")
    require(app.get(ANDROID + "allowBackup") == "false" and app.get(ANDROID + "dataExtractionRules"),
            "Backup protections missing")
    required = COMMON | ({"BLUETOOTH_ADVERTISE", "RECEIVE_BOOT_COMPLETED"} if package == HOST
                         else {"INTERNET", "BLUETOOTH_SCAN"})
    expected = {"android.permission." + name for name in required}
    local = package + ".DYNAMIC_RECEIVER_NOT_EXPORTED_PERMISSION"
    expected.add(local)
    require(any(item.get(ANDROID + "name") == local and
                item.get(ANDROID + "protectionLevel") in ("signature", "0x2")
                for item in root.findall("permission")), "Receiver permission must require the same signer")
    permissions = [node for node in root if node.tag.startswith("uses-permission")]
    require({node.get(ANDROID + "name") for node in permissions} == expected,
            "Permissions changed. Review all dependencies and merged permissions.")
    exports = {("receiver", "androidx.profileinstaller.ProfileInstallReceiver"): "android.permission.DUMP"}
    if package == HOST:
        exports.update({
            ("activity", HOST + ".MainActivity"): None,
            ("service", HOST + ".SessionListener"): LISTENER,
            ("service", HOST + ".AppleMusicAccessibilityService"): ACCESS,
            ("service", HOST + ".MangoAccessibilityService"): ACCESS,
        })
    else:
        exports["activity", "org.dx340.remote.dx340_phone.MainActivity"] = None
        callbacks = [node for node in app.findall("activity") if node.get(ANDROID + "name") == CALLBACK]
        require(len(callbacks) == 1 or (not callbacks and not account_sign_in),
                "Missing or duplicate browser callback")
        if callbacks:
            check_callback(callbacks[0], account_sign_in)
        if account_sign_in:
            exports["activity", CALLBACK] = None
        require(app.get(ANDROID + "usesCleartextTraffic") == "false", "Cleartext policy changed")
        for node in permissions:
            if node.get(ANDROID + "name") == "android.permission.BLUETOOTH_SCAN":
                require(node.get(ANDROID + "usesPermissionFlags") in ("0x10000", "neverForLocation"),
                        "Bluetooth scan lacks neverForLocation")
    for node in app:
        if node.tag not in ("service", "provider", "activity", "activity-alias", "receiver"):
            continue
        name = node.get(ANDROID + "name")
        require(not name or not name.endswith((".DebugUiProbeReceiver", ".ControllerManagementPreviewActivity")),
                "Debug component in release")
        exported = node.get(ANDROID + "exported")
        require(exported in ("true", "false"), f"Missing explicit export policy on {name}")
        if exported == "false":
            continue
        key = node.tag, name
        require(key in exports and exports.pop(key) == node.get(ANDROID + "permission"),
                f"Unexpected external access on {name}")
        if name == HOST + ".SessionListener":
            meta = {item.get(ANDROID + "name"): item.get(ANDROID + "value")
                    for item in node.findall("meta-data")}
            require(meta.get("android.service.notification.default_filter_types") == "" and
                    meta.get("android.service.notification.disabled_filter_types") == "1,2,4,8",
                    "Notification delivery filters changed")
    require(not exports, "Expected components missing from release")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("companion", type=Path)
    parser.add_argument("remote", type=Path)
    parser.add_argument("--account-sign-in", action="store_true",
                        help="Require the configured single-use browser callback in the phone build.")
    args = parser.parse_args()
    for path, package in ((args.companion, HOST), (args.remote, PHONE)):
        check(ET.parse(path).getroot(), package, account_sign_in=args.account_sign_in and package == PHONE)
        print(f"Verified release manifest for {package}")


if __name__ == "__main__":
    main()
