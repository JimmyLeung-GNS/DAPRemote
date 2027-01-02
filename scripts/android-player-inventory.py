#!/usr/bin/env python3
"""Read Android player prerequisites or the current app's Bluetooth link count. No installation or control."""
import argparse
from datetime import datetime, timezone
import json
import os
from pathlib import Path
import re
import subprocess
import sys
from xml.etree import ElementTree as ET

MIN_API = 31
APPS = {'companion': 'org.dx340.remote.host', 'mango': 'com.ibasso.music',
        'appleMusic': 'com.apple.android.music'}
LINKS = {'player': (APPS['companion'], 'Server'), 'phone': ('org.dx340.remote.controller', 'Client')}
# Matches AssistedSource.checkVersion. Version is only one of the gates.
ASSISTED = {'mango': {('4.1.37', 240)}, 'appleMusic': {('6.5.3', 1599), ('7.1.0', 1635)}}
LIBRARY_ACTIONS = {'mediaBrowser': 'android.media.browse.MediaBrowserService',
                   'media3Library': 'androidx.media3.session.MediaLibraryService'}
# Public android.media.session.PlaybackState flags, not a list of proven commands.
SESSION_FLAGS = {'play': 4, 'pause': 2, 'toggle': 512, 'next': 32, 'previous': 16,
                 'seek': 256, 'skipToQueueItem': 4096, 'playFromMediaId': 1024,
                 'playFromUri': 8192, 'playFromSearch': 2048}


class InventoryError(RuntimeError):
    pass


def require(condition, reason):
    if not condition:
        raise InventoryError(reason)


def reader(adb):
    def run(*args):
        try:
            return subprocess.run([adb, *args], check=True, capture_output=True,
                                  encoding='utf-8', errors='replace', timeout=15).stdout.strip()
        except (OSError, subprocess.SubprocessError):
            raise InventoryError('ADB read failed. Check the cable and USB debugging, then list again.') from None
    return run


def transports(text):
    """Transient transport numbers select commands. Never return serials to the CLI."""
    result = {}
    for row in text.splitlines():
        cols = row.split()
        if len(cols) < 3 or cols[1] != 'device':
            continue
        serial = cols[0]
        if ':' in serial or serial.startswith('emulator-') or '_adb-' in serial:
            continue
        ids = [v.removeprefix('transport_id:') for v in cols[2:] if v.startswith('transport_id:')]
        models = [v.removeprefix('model:') for v in cols[2:] if v.startswith('model:')]
        if len(ids) != 1 or not re.fullmatch('[1-9][0-9]{0,15}', ids[0]) or len(models) != 1:
            continue
        key = int(ids[0])
        require(key not in result, 'More than one endpoint has the same transport number.')
        result[key] = (serial, models[0])
    return result


def adb_model(model):
    # Model labels in "devices -l" lose spaces and punctuation. Confirm the
    # original property before reading package or session information.
    return re.sub(r'[^a-zA-Z0-9]', '_', model)


def matching(text, expected_model):
    devices = transports(text)
    if expected_model is None:
        return devices
    require(0 < len(expected_model) <= 128 and expected_model.isprintable()
            and re.search(r'[a-zA-Z0-9]', expected_model), 'Use an exact player model.')
    label = adb_model(expected_model).lower()
    return {key: value for key, value in devices.items() if value[1].lower() == label}


def candidates(text, expected_model=None):
    return {key: model.replace('_', ' ') for key, (_, model) in matching(text, expected_model).items()}


def usb_hint(xml, model):
    """Inspect just the named USB node and its children. Never print PnP properties."""
    def values(node, key):
        return [v.text or '' for v in node.findall(
            f"./Properties/Property[@Key='DEVPKEY_Device_{key}']/Value")]

    devices = ET.fromstring(xml).findall('./Device')
    players = [d for d in devices if any(name.casefold() == model.casefold()
               for name in values(d, 'BusReportedDeviceDesc'))]
    # A composite DAP may repeat its product label on multiple children.
    # Collapse by direct parent identity only, never by a shared VID/PID.
    ids = {d.get('InstanceId', '').casefold() for d in players} - {''}
    players = [d for d in players if not any(v.casefold() in ids for v in values(d, 'Parent'))]
    if not players:
        return 'Windows reports no exact USB model match. Check the cable and the player’s USB mode.'
    if len(players) != 1:
        return 'Windows reports multiple matching USB devices. Isolate the intended player first.'
    parent = players[0].get('InstanceId')
    if not parent:
        return ''
    related = [d for d in devices if d is players[0] or
               any(v.casefold() == parent.casefold() for v in values(d, 'Parent'))]
    adb = [d for d in related if any(v.lower() == r'usb\class_ff&subclass_42&prot_01'
           for v in values(d, 'CompatibleIds'))]
    if not adb:
        return 'Windows sees the player but no matching ADB USB function. Check USB mode and debugging.'
    if len(adb) != 1:
        return 'Windows reports more than one ADB USB function for this model. Check the player in Device Manager.'
    node = adb[0]
    codes = values(node, 'ProblemCode')
    if len(codes) != 1 or not re.fullmatch(r'(0x[0-9a-fA-F]+|[0-9]+)', codes[0]):
        return ''
    code = int(codes[0], 16 if codes[0].startswith('0x') else 10)
    if code:
        return f'Windows reports USB device problem code {code} on the ADB function. Check Device Manager.'
    # Windows platform-tools enumerates this interface class. The presence
    # of the WinUSB service alone does not demonstrate that ADB can see it.
    if any((v.text or '').lower() == '{f72fe0d4-cbcb-407d-8814-9ed673d0dd6b}'
           for v in node.findall('./Interfaces/Interface/ClassGuid')):
        return 'Windows lists an Android ADB interface. Check the model label and USB authorization on the player.'
    if any(v.lower() == 'winusb' for v in values(node, 'Service')):
        return ('Windows sees the player on WinUSB but lists no Android ADB interface. '
                'Check USB mode and the signed OEM ADB driver. No player shell was opened.')
    return 'Windows sees the ADB USB function but lists no Android ADB interface. Check the OEM driver.'


def windows_usb_hint(model):
    if sys.platform != 'win32':
        return ''
    try:
        # Model names, serials and instance paths never enter a command. Keep
        # the XML in memory and discard it, including on older Windows builds.
        tool = Path(os.environ['SystemRoot']) / 'System32' / 'pnputil.exe'
        raw = subprocess.run([str(tool), '/enum-devices', '/connected', '/bus', 'USB',
                              '/interfaces', '/properties', '/format', 'xml'],
                             check=True, capture_output=True, timeout=10).stdout
        return usb_hint(raw, model)
    except (KeyError, OSError, subprocess.SubprocessError, ET.ParseError, ValueError):
        return ''


def field(value):
    value = value.strip()
    require(0 < len(value) <= 128 and value.isprintable() and '\ufffd' not in value and
            not value.lower().startswith(('error:', 'permission denied', 'exception:')),
            'A device property or version is missing or unreadable.')
    return value


def package_code(raw, package):
    codes = []
    for line in raw.splitlines():
        if not line.strip():
            continue
        match = re.fullmatch(r'package:([\w.]+)\s+versionCode:(\d+)', line.strip())
        require(match and package in match[1], 'Unexpected Android package listing.')
        # Package manager accepts a substring filter. Check the exact ID.
        if match[1] == package:
            codes.append(int(match[2]))
    require(len(codes) <= 1, 'Ambiguous application version.')
    return codes[0] if codes else None


def application(shell, user, name, package):
    def lookup(*flags):
        return package_code(shell('pm', 'list', 'packages', '--show-versioncode',
                                  *flags, '--user', user, package), package)
    code = lookup()
    if code is None:
        return {'state': 'absent'}
    enabled = lookup('-e')
    require(enabled in (None, code), 'Application changed while reading its version.')
    # Restrict to the active package section. System apps can have an older factory copy.
    raw = shell('dumpsys', 'package', package)
    active = re.search(r'(?m)^Packages:[ \t]*\r?$(.*?)(?=^\S|\Z)', raw, re.S)
    invalid = 'Could not verify the installed application version.'
    require(active, invalid)
    packages = re.findall(r'(?m)^\s*Package \[([^\]]+)\]', active[1])
    names = re.findall(r'(?m)^[ \t]*versionName=([^\r\n]+)', active[1])
    builds = re.findall(r'(?m)^[ \t]*versionCode=(\d+)\b', active[1])
    require(packages == [package] and len(names) == 1 and builds == [str(code)], invalid)
    version = field(names[0])
    result = {'state': 'enabled' if enabled is not None else 'disabled',
              'versionName': version, 'versionCode': code}
    if name in ASSISTED:
        result['assistedVersion'] = 'matches' if (version, code) in ASSISTED[name] else 'unverified'
    return result


def service_count(raw, package):
    """Count matching components, never include their names in a saved report."""
    if raw.strip() == 'No services found':
        return 0
    components = set()
    error = 'Could not verify package-specific service results.'
    for line in raw.splitlines():
        match = re.fullmatch(re.escape(package) + r'/(\.?[a-zA-Z_$][\w$]*(?:\.[\w$]+)*)',
                             line.strip(), re.ASCII)
        require(match, error)
        component = package + match[1] if match[1].startswith('.') else match[1]
        require(component not in components, error)
        components.add(component)
    require(components, error)
    return len(components)


def session_flags(raw, user, package):
    """Read one active framework session. Discard media, extras and custom actions."""
    # Never infer the owner from the last media button receiver, controller list,
    # tag or track data. Require adjacent framework identity lines for this user.
    lines = raw.splitlines()
    if not lines or not lines[0].startswith('MEDIA SESSION SERVICE'):
        return {'state': 'unclear'}
    sessions = []
    for i, line in enumerate(lines[:-1]):
        owner = re.fullmatch(r'(\s*)ownerPid=\d+, ownerUid=\d+, userId=(\d+)', line)
        if not owner or owner[2] != user or lines[i + 1] != owner[1] + 'package=' + package:
            continue
        active = None
        flags = None
        for row in lines[i + 2:i + 18]:
            if not row.startswith(owner[1]):
                break
            field = row[len(owner[1]):]
            if field.startswith(('package=', 'ownerPid=', 'audioAttrs=', 'metadata:', 'queueTitle=')):
                break
            if field.startswith('active='):
                if active is not None:
                    return {'state': 'unclear'}
                active = field
            if field.startswith('state='):
                # Only accept the public numeric actions field before any custom data.
                match = re.match(r'state=PlaybackState \{state=(?:-?\d+|[A-Z_]+\(-?\d+\)), '
                                 r'position=-?\d+, buffered position=-?\d+, '
                                 r'speed=-?\d+(?:\.\d+)?(?:[Ee][+-]?\d+)?, '
                                 r'updated=\d+, actions=(\d{1,19})(?:,|})', field)
                flags = int(match[1]) if match else None
                break
        if active != 'active=false':
            sessions.append(flags if active == 'active=true' else None)
    if not sessions:
        return {'state': 'not observed'}
    if len(sessions) != 1 or sessions[0] is None or sessions[0] >= 1 << 63:
        return {'state': 'unclear'}
    return {'state': 'observed', 'advertisedActions': [
        name for name, flag in SESSION_FLAGS.items() if sessions[0] & flag]}


def source_probe(shell, user, package, apps):
    name = next((key for key in APPS if APPS[key] == package), None)
    initial = apps[name] if name else application(shell, user, name, package)
    result = {'package': package, 'application': initial, 'knownSource': name in ASSISTED,
              'browsing': 'not tested', 'playback': 'not tested'}
    if initial['state'] == 'enabled':
        result['serviceMatches'] = {
            key: service_count(shell('cmd', 'package', 'query-services', '--components',
                                     '--user', user, '-a', action, '-p', package), package)
            for key, action in LIBRARY_ACTIONS.items()
        }
        result['session'] = session_flags(shell('dumpsys', 'media_session'), user, package)
    require(application(shell, user, name, package) == initial,
            'Source application changed during the inventory. Discarding the partial report.')
    return result


def gatt_links(text, role):
    """Read one current registration. Do not count history, other apps or unnamed channels."""
    package, side = LINKS[role]
    lines = [line.strip() for line in text.splitlines() if line.strip()]
    unknown = {'state': 'unknown'}
    if lines.count('Profile: GattService') != 1:
        return unknown
    start = lines.index('Profile: GattService') + 1
    end = next((i for i in range(start, len(lines)) if lines[i].startswith('Profile: ')), len(lines))
    lines = lines[start:end]
    headers = [i for i, line in enumerate(lines) if line in ('Registered App', 'Registered App:')]
    if len(headers) != 1:
        return unknown
    maps = [i for i, line in enumerate(lines) if re.fullmatch(r'GATT \w+ Map:?', line)]
    if not maps or maps[0] <= headers[0]:
        return unknown
    registration = lines[headers[0] + 1:maps[0]]
    if (registration.count('Client:') != 1 or registration.count('Server:') != 1
            or registration.index('Client:') >= registration.index('Server:')):
        return unknown
    section = registration[registration.index(side + ':') + 1:]
    if side == 'Client':
        section = section[:section.index('Server:')]
    match = re.compile(r'app_if: (\d{1,9}), appName: ' + re.escape(package) +
                       r'(?:, transport: (?:LE|AUTO))?')
    found = [(i, match.fullmatch(line)) for i, line in enumerate(section)
             if re.search(r'appName: ' + re.escape(package) + r'(?:,|$)', line)]
    if len(found) != 1 or not found[0][1]:
        return unknown
    index, target = found[0]
    app_id = target[1]
    # An ID identifies an app only within its role. Never attribute rows
    # to the selected package when another registration claims that ID.
    app_ids = [int(m[1]) for line in section if (m := re.match(r'app_if: ([0-9]{1,9}),', line))]
    if app_ids.count(int(app_id)) != 1:
        return unknown
    address = r'(?:[0-9a-fA-FxX]{2}:){5}[0-9a-fA-FxX]{2}'
    if lines[headers[0]] == 'Registered App:':
        # Android 17 groups current connections under app_if. The GATT
        # Client Map below it can contain *unregistered* historical records.
        if (not section[index].endswith((', transport: LE', ', transport: AUTO'))
                or lines.count('GATT ' + side + ' Map:') != 1):
            return unknown
        links = []
        for row in section[index + 1:]:
            if re.match(r'app_if: \d+, appName: \S+', row):
                break
            item = re.fullmatch(r'Connection\(connId=([0-9]{1,9}), ' + address + r', LE, appId=' + app_id + r'\)', row)
            if not item:
                return unknown
            links.append(int(item[1]))
        if len(set(links)) != len(links):
            return unknown
        return {'state': 'registered', 'connections': len(links)}

    # Android 13 and 15 list active apps and counters in separate tables.
    # The entry ends at the next app, never at its first Connections line.
    name = 'GATT ' + side + ' Map'
    following = 'GATT ' + ('Handle' if side == 'Server' else 'Server') + ' Map'
    if lines.count(name) != 1 or lines.count(following) != 1:
        return unknown
    table = lines[lines.index(name) + 1:lines.index(following)]
    entry = package + ' (Registered)'
    if table.count(entry) != 1:
        return unknown
    block = []
    for line in table[table.index(entry) + 1:]:
        if line.endswith((' (Registered)', ' (Unregistered)')):
            break
        block.append(line)
    ids = [row for row in block if re.match(r'Application ID\s*:', row)]
    counts = [i for i, row in enumerate(block) if re.match(r'Connections\s*:', row)]
    if len(ids) != 1 or not re.fullmatch(r'Application ID\s*: ' + app_id, ids[0]) or len(counts) != 1:
        return unknown
    index = counts[0]
    count = re.fullmatch(r'Connections: ([0-9]{1,4})', block[index])
    details = block[index + 1:]
    if not count or len(details) != int(count[1]):
        return unknown
    line_format = r'\d\d-\d\d \d\d:\d\d:\d\d - (\d{1,16})ms : ' + address + r' \(([0-9]{1,9})\)'
    ages = {}
    for row in details:
        entry = re.fullmatch(line_format, row)
        if not entry or int(entry[2]) in ages:
            return unknown
        ages[int(entry[2])] = int(entry[1])
    return {'state': 'registered', 'connections': len(ages), 'agesMs': sorted(ages.values(), reverse=True)}


def inspect(run, transport, source_package=None, expected_model=None, link=None):
    if link is not None:
        require(link in LINKS and expected_model and source_package is None,
                'For a link snapshot, give the exact model and omit the source package.')
    if source_package is not None:
        # adb shell passes arguments to a second shell. Allow exactly one application ID.
        require(len(source_package) <= 255 and re.fullmatch(
            r'[A-Za-z][A-Za-z0-9_]*(?:\.[A-Za-z][A-Za-z0-9_]*)+', source_package),
            'Specify one exact Android application ID.')

    def endpoint():
        devices = matching(run('devices', '-l'), expected_model)
        if expected_model is not None:
            require(len(devices) == 1 and transport in devices,
                    'Transport does not uniquely match the expected model. List again with --model.')
        selected = devices.get(transport)
        require(selected, 'Transport unavailable. Connect via USB, authorize ADB and list again.')
        return selected

    def shell(*args):
        return run('-t', str(transport), 'shell', *args)

    def prop(name):
        return field(shell('getprop', name))

    def check_usb():
        problem = 'USB debugging is not active or could not be verified.'
        state = shell('getprop', 'sys.usb.state').strip()
        if state:
            require('adb' in field(state).split(','), problem)
            return
        # Android 17 on the Pixel omits sys.usb.state. Configuration by itself
        # can persist after unplugging. Read only the live device-mode handler.
        require('adb' in prop('sys.usb.config').split(','), problem)
        raw = shell('dumpsys', 'usb').replace('\r', '')
        handlers = re.findall(r'(?m)^[ \t]*device_manager=\{\s*^([ \t]*)handler=\{\n'
                              r'(.*?)^\1\}[ \t]*$', raw, re.S)
        require(len(handlers) == 1, problem)
        fields = [line.strip() for line in handlers[0][1].splitlines()]
        for key, value in (('connected', 'true'), ('configured', 'true'),
                           ('current_functions_applied', 'true'), ('kernel_state', 'CONFIGURED')):
            require([line for line in fields if line.startswith(key + '=')] == [key + '=' + value], problem)

    def finish():
        check_usb()
        require(shell('am', 'get-current-user').strip() == user and endpoint() == initial,
                'Device or active Android user changed. Discarding the partial inventory.')

    initial = endpoint()
    check_usb()
    user = shell('am', 'get-current-user').strip()
    require(re.fullmatch('[0-9]{1,9}', user), 'Current Android user is unclear.')
    model = prop('ro.product.model')
    require(adb_model(model) == initial[1] and
            (expected_model is None or model.casefold() == expected_model.casefold()),
            'Player model changed or is ambiguous.')
    sdk = prop('ro.build.version.sdk')
    require(re.fullmatch('[1-9][0-9]{0,2}', sdk), 'Unsupported API level format.')
    if link is not None:
        package, _ = LINKS[link]
        app = application(shell, user, link, package)
        observation = {'state': 'unknown'}
        if app['state'] == 'enabled':
            observation = gatt_links(shell('dumpsys', 'bluetooth_manager'), link)
        require(application(shell, user, link, package) == app,
                'The app changed during the Bluetooth check. Discarding the snapshot.')
        finish()
        return {'schema': 1, 'collectedUtc': datetime.now(timezone.utc).isoformat(timespec='seconds'),
                'role': link, 'model': model, 'api': int(sdk), 'app': app, 'gatt': observation,
                'scope': 'Single app registration only. Peer identity, authorization and playback unverified.'}
    player = {'model': model, 'manufacturer': prop('ro.product.manufacturer'),
              'firmware': prop('ro.build.display.id'), 'android': prop('ro.build.version.release'),
              'api': int(sdk)}
    features = shell('pm', 'list', 'features').splitlines()
    require(features and all(re.fullmatch(r'feature:[\w.-]+(?:=[^\s]+)?', f.strip()) for f in features),
            'Cannot verify the Android feature inventory.')
    ble = any(re.fullmatch(r'feature:android\.hardware\.bluetooth_le(?:=\d+)?', f.strip()) for f in features)
    apps = {name: application(shell, user, name, package) for name, package in APPS.items()}
    probe = source_probe(shell, user, source_package, apps) if source_package else None
    finish()
    return {
        'schema': 1, 'collectedUtc': datetime.now(timezone.utc).isoformat(timespec='seconds'),
        'player': player, 'minimumApi': MIN_API, 'declaresBluetoothLE': ble,
        'minimumRequirements': 'met' if player['api'] >= MIN_API and ble else 'blocked',
        'applications': apps,
        **({'sourceProbe': probe} if probe else {}),
        'physicalChecks': dict.fromkeys(('installation', 'blePeripheral', 'encryptedControl',
                                        'sleepReconnect', 'headphoneChange', 'volume', 'musicFolders',
                                        'mangoPlayback', 'appleDownloads', 'applePlayback'), 'not tested'),
    }


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--adb', default='adb', help='Path to Android platform-tools adb')
    choice = parser.add_mutually_exclusive_group(required=True)
    choice.add_argument('--list', action='store_true', help='Show model and temporary transport number')
    choice.add_argument('--transport', type=int, help='Select one current USB transport by number')
    parser.add_argument('--model', help='Require the expected player model. On Windows, diagnose a missing --list match.')
    parser.add_argument('--source-package', help='Optionally inspect one music app by exact application ID')
    parser.add_argument('--link', choices=LINKS, help='Read only Companion or Remote GATT status. Requires --model.')
    parser.add_argument('--save', action='store_true', help='Save under artifacts/player-inventory')
    args = parser.parse_args()
    run = reader(args.adb)
    if args.list:
        if args.save or args.source_package is not None or args.link is not None:
            parser.error('Use --save, --link or --source-package with --transport.')
        devices = candidates(run('devices', '-l'), args.model)
        if not devices and args.model:
            hint = windows_usb_hint(args.model)
            raise InventoryError('No eligible ADB transport matches this model. ' +
                                 (hint or 'Check the USB connection, model and debugging access.'))
        require(devices, 'No eligible device found. Connect a player by USB and authorize debugging.')
        for key, model in sorted(devices.items()):
            print(f'{key:>4}  {model}')
        return
    report = inspect(run, args.transport, args.source_package, args.model, args.link)
    encoded = json.dumps(report, indent=2, ensure_ascii=True) + '\n'
    if args.save:
        destination = Path(__file__).resolve().parents[1] / 'artifacts' / 'player-inventory'
        destination.mkdir(parents=True, exist_ok=True)
        path = destination / datetime.now(timezone.utc).strftime('player-%Y%m%dT%H%M%S%fZ.json')
        with path.open('x', encoding='utf8') as file:
            file.write(encoded)
        print('Saved', path.relative_to(destination.parents[1]), file=sys.stderr)
    print(encoded, end='')


if __name__ == '__main__':
    try:
        main()
    except InventoryError as e:
        sys.exit(str(e))
    except OSError:
        sys.exit('Unable to write the local report.')
