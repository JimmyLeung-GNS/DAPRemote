"""Synthetic device and parser checks. No ADB calls or Bluetooth results."""
import importlib.util
import io
import json
from pathlib import Path
import subprocess
import unittest
from unittest.mock import patch

ROOT = Path(__file__).resolve().parents[2]
spec = importlib.util.spec_from_file_location('inventory', ROOT / 'scripts/android-player-inventory.py')
m = importlib.util.module_from_spec(spec)
spec.loader.exec_module(m)

DEVICES = """List of devices attached
privateSerial       device product:player model:DX340 device:foo transport_id:12
other               device product:test model:Test_Fixture device:bar transport_id:1
emulator-5554       device model:Android transport_id:3
192.0.2.3:5555      device model:Network transport_id:4
adb-device._adb-tls-connect._tcp device model:Wireless transport_id:5
another             unauthorized transport_id:6
ignored             offline transport_id:7
"""
PROPS = {'ro.product.manufacturer': 'iBasso', 'ro.product.model': 'DX340',
         'ro.build.display.id': 'eng.iBasso.20260812.181952', 'ro.build.version.release': '13',
         'ro.build.version.sdk': '33', 'sys.usb.state': 'mtp,adb', 'sys.usb.config': 'adb'}
USB = """USB MANAGER STATE (dumpsys usb):
  device_manager={
    handler={
      current_functions_applied=true
      connected=true
      configured=true
      kernel_state=CONFIGURED
    }
  }
  USB Event Log=connected=true
"""
FEATURES = 'feature:reqGlEsVersion=0x30002\nfeature:android.hardware.bluetooth_le\n'
APPS = {'com.ibasso.music': ('4.1.37', 240), 'com.apple.android.music': ('7.1.0', 1635),
        'org.dx340.remote.host': ('0.1.0', 1)}
VENDOR = 'vendor.dap.music'
HEADER = 'MEDIA SESSION SERVICE (dumpsys media_session)\n'
SESSION = """    ownerPid=121, ownerUid=10231, userId=0
    package=vendor.dap.music
    launchIntent=privateIntent
    mediaButtonReceiver=privateReceiver
    active=true
    flags=7
    rating type=0
    controllers: 2
    state=PlaybackState {state=2, position=12345, buffered position=0, speed=1.0, updated=50, actions=1078, custom actions=[privateAction], error=privateTitle}
    audioAttrs=privateOutput
    metadata: privateAlbum
"""


class Fake:
    def __init__(self):
        self.props = dict(PROPS)
        self.apps = dict(APPS)
        self.features = FEATURES
        self.disabled = set()
        self.calls = []
        self.devices = DEVICES
        self.user = '0'
        self.usb = USB
        self.services = {}
        self.media = HEADER + SESSION

    def __call__(self, *args):
        self.calls.append(args)
        if args == ('devices', '-l'):
            return self.devices
        assert args[:3] == ('-t', '12', 'shell'), args
        command = args[3:]
        if command[0] == 'getprop':
            return self.props[command[1]]
        if command == ('dumpsys', 'usb'):
            return self.usb
        if command == ('dumpsys', 'bluetooth_manager'):
            return self.bluetooth
        if command == ('pm', 'list', 'features'):
            return self.features
        if command == ('am', 'get-current-user'):
            return self.user
        if command[:4] == ('pm', 'list', 'packages', '--show-versioncode'):
            flag, *rest = command[4:]
            if flag == '-e':
                enabled = True
            else:
                enabled = False
                rest.insert(0, flag)
            assert rest[:-1] == ['--user', self.user]
            package = rest[-1]
            assert package in APPS or package in (VENDOR, m.LINKS['phone'][0])
            if package not in self.apps or enabled and package in self.disabled:
                return 'package:' + package + '.extra versionCode:23'
            return f'package:{package} versionCode:{self.apps[package][1]}'
        if command[:2] == ('dumpsys', 'package'):
            package = command[2]
            name, code = self.apps[package]
            return (f'Packages:\n  Package [{package}] (abc):\n    versionCode={code} minSdk=28\n'
                    f'    versionName={name}\n    dataDir=/private/ignore\nHidden system packages:\n'
                    f'  Package [{package}] (old):\n    versionCode=12\n    versionName=0.0\n')
        if command[:3] == ('cmd', 'package', 'query-services'):
            assert command[3:7] == ('--components', '--user', self.user, '-a')
            assert command[7] in m.LIBRARY_ACTIONS.values()
            assert command[8] == '-p' and command[9] in self.apps and len(command) == 10
            return self.services.get(command[7], 'No services found')
        if command == ('dumpsys', 'media_session'):
            return self.media
        raise AssertionError(args)


class BluetoothSnapshot(unittest.TestCase):
    remote = 'org.dx340.remote.controller'
    host = 'org.dx340.remote.host'
    row = 'Connection(connId=76, xx:xx:xx:xx:AA:BC, LE, appId=8)'
    modern = f"""Profile: GattService
        Registered App:
          Client:
            app_if: 8, appName: {remote}, transport: LE
              {row}
            app_if: 9, appName: {remote}.other, transport: LE
              Connection(connId=89, xx:xx:xx:xx:AA:BD, LE, appId=9)
          Server:
            app_if: 3, appName: private.application, transport: AUTO
              Connection(connId=37, xx:xx:xx:xx:AA:BE, LE, appId=3)
        GATT Advertiser Map:
        GATT Client Map:
          AppRecord(id=8, appName={remote}, LE, reason=REASON_UNREGISTER_CLIENT)
        GATT Server Map:
        GATT Handle Map:
        stack::gatt 2027-01-02 01:32:04.023 xx:xx:xx:xx:AA:BC, GATT_CH_OPEN, {remote} (8)
    """
    legacy = f"""Profile: GattService
        Registered App
          Scanner:
          Client:
            app_if: 4, appName: {remote}
          Server:
            app_if: 6, appName: {host}
            app_if: 7, appName: private.application
        GATT Scanner Map
          {host}
        GATT Client Map
          Entries: 1
          {remote} (Registered)
          Application ID : 4
          Connections: 0
        GATT Server Map
          Entries: 2
          {host} (Registered)
          LE scans (started/stopped) : 0 / 0
          Application ID : 6
          UUID : private
          Connections: 2
            01-02 02:04:10 - 2016ms : 11:22:33:44:55:66 (1)
            01-02 02:03:20 - 52018ms : 00:11:22:33:44:55 (6)
          private.application (Registered)
          Application ID : 7
          Connections: 1
            01-02 01:50:10 - 560055ms : 22:33:44:55:66:77 (9)
        GATT Handle Map
    """

    def test_modern_only_counts_live_links_in_the_correct_role(self):
        self.assertEqual(m.gatt_links(self.modern, 'phone'), {'state': 'registered', 'connections': 1})
        without = self.modern.replace(self.row, '')
        self.assertEqual(m.gatt_links(without, 'phone'), {'state': 'registered', 'connections': 0})
        self.assertEqual(m.gatt_links(self.modern, 'player'), {'state': 'unknown'})
        server = self.modern.replace('private.application', self.host)
        self.assertEqual(m.gatt_links(server, 'player'), {'state': 'registered', 'connections': 1})

    def test_modern_rejects_wrong_or_incomplete_records_and_duplicate_links(self):
        for value in ('', 'Permission denied', self.modern.replace('appId=8', 'appId=9'),
                      self.modern.replace('GATT Client Map:', ''), self.modern.replace('Server:', ''),
                      self.modern.replace('appName: ' + self.remote + ',', 'appName: ' + self.remote + '.old,'),
                      self.modern.replace(self.row, self.row + '\n' + self.row),
                      self.modern.replace(self.row, 'app_if: 10, appName: ' + self.remote + ', transport: LE'),
                      self.modern.replace(self.row, 'NewConnectionFormat'), self.modern * 2):
            self.assertEqual(m.gatt_links(value, 'phone'), {'state': 'unknown'})

    def test_legacy_both_links_and_ages_belong_to_just_the_selected_registration(self):
        self.assertEqual(m.gatt_links(self.legacy.replace('\n', '\r\n'), 'player'),
                         {'state': 'registered', 'connections': 2, 'agesMs': [52018, 2016]})
        self.assertEqual(m.gatt_links(self.legacy, 'phone'),
                         {'state': 'registered', 'connections': 0, 'agesMs': []})

    def test_ambiguous_registration_id_in_the_same_role_is_not_a_link(self):
        for text, role, old, replacement in [
                (self.modern, 'phone', 'app_if: 9,', 'app_if: 8,'),
                (self.legacy, 'player', 'app_if: 7,', 'app_if: 6,')]:
            with self.subTest(role=role):
                self.assertEqual(m.gatt_links(text.replace(old, replacement), role), {'state': 'unknown'})
        # A client and server have separate registries.
        other_role = self.modern.replace('app_if: 3,', 'app_if: 8,').replace('appId=3', 'appId=8')
        self.assertEqual(m.gatt_links(other_role, 'phone'), {'state': 'registered', 'connections': 1})

    def test_legacy_duplicate_channel_or_counter_cannot_inflate_the_count(self):
        for old, replacement in [(' (6)', ' (1)'), (' (6)', ' (01)'),
                                 ('Connections: 2', 'Connections: unknown\nConnections: 2'),
                                 ('Application ID : 6', 'Application ID : ?\nApplication ID : 6')]:
            with self.subTest(replacement=replacement):
                self.assertEqual(m.gatt_links(self.legacy.replace(old, replacement), 'player'), {'state': 'unknown'})

    def test_modern_does_not_count_the_same_numeric_channel_twice(self):
        duplicate = self.modern.replace(self.row, self.row + '\n' + self.row.replace('=76,', '=076,'))
        self.assertEqual(m.gatt_links(duplicate, 'phone'), {'state': 'unknown'})

    def test_legacy_ambiguous_or_partial_counts_are_unknown(self):
        for old, new in [('Connections: 2', 'Connections: 1'), ('Connections: 2', ''),
                         ('Application ID : 6', 'Application ID : 7'), ('2016ms', 'no time'),
                         ('GATT Handle Map', ''), ('Client:', 'Previous Client:'),
                         (self.host + ' (Registered)', self.host + '.other (Registered)'),
                         ('private.application (Registered)', self.host + ' (Registered)')]:
            self.assertEqual(m.gatt_links(self.legacy.replace(old, new), 'player'), {'state': 'unknown'})

    def test_snapshot_guards_missing_or_wrong_model_and_forbids_source_reads(self):
        fake = Fake()
        for args in [dict(link='phone'), dict(link='phone', expected_model='DX340', source_package=VENDOR),
                     dict(link='other', expected_model='DX340')]:
            with self.assertRaises(m.InventoryError):
                m.inspect(fake, 12, **args)
        self.assertEqual(fake.calls, [])
        with self.assertRaises(m.InventoryError):
            m.inspect(fake, 12, expected_model='DX180', link='player')
        self.assertEqual(fake.calls, [('devices', '-l')])

    def test_snapshot_is_opt_in_rechecks_usb_and_contains_no_link_or_other_app_identifiers(self):
        fake = Fake()
        m.inspect(fake, 12)
        self.assertFalse(any('bluetooth_manager' in c for c in fake.calls))
        fake.calls.clear()
        fake.bluetooth = self.modern
        fake.apps[self.remote] = ('0.2.0', 45)
        data = m.inspect(fake, 12, expected_model='DX340', link='phone')
        self.assertEqual(data['role'], 'phone')
        self.assertEqual(data['gatt']['connections'], 1)
        self.assertEqual(data['app']['versionCode'], 45)
        self.assertEqual(fake.calls.count(('devices', '-l')), 2)
        self.assertEqual(fake.calls.count(('-t', '12', 'shell', 'dumpsys', 'bluetooth_manager')), 1)
        for raw in ['private', 'AA:BC', 'appName', 'connId', self.remote, '2027-01-02 01:32:04', 'GATT_CH']:
            self.assertNotIn(raw, json.dumps(data))
        self.assertFalse(any('media_session' in c or 'activity' in c or 'input' in c or
                             any(pkg in c for pkg in APPS) for c in fake.calls))

    def test_disabled_missing_or_replaced_app_never_yields_a_success(self):
        fake = Fake()
        fake.disabled.add(self.host)
        self.assertEqual(m.inspect(fake, 12, expected_model='DX340', link='player')['gatt'], {'state': 'unknown'})
        del fake.apps[self.host]
        self.assertEqual(m.inspect(fake, 12, expected_model='DX340', link='player')['app']['state'], 'absent')
        self.assertFalse(any('bluetooth_manager' in c for c in fake.calls))
        fake = Fake()
        fake.bluetooth = self.legacy
        def changed(*args):
            if 'bluetooth_manager' in args:
                fake.apps[self.host] = ('unknown', 100)
            return fake(*args)
        with self.assertRaises(m.InventoryError):
            m.inspect(changed, 12, expected_model='DX340', link='player')


class WindowsUsb(unittest.TestCase):
    parent = '''<Device InstanceId="USB-private-player"><Properties>
        <Property Key="DEVPKEY_Device_BusReportedDeviceDesc"><Value>DX180</Value></Property>
        </Properties></Device>'''
    function = r'''<Device InstanceId="secret-function">{interfaces}<Properties>
        <Property Key="DEVPKEY_Device_Parent"><Value>{parent}</Value></Property>
        <Property Key="DEVPKEY_Device_CompatibleIds"><Value>USB\Class_ff&amp;SubClass_42&amp;Prot_01</Value></Property>
        <Property Key="DEVPKEY_Device_ProblemCode"><Value>{code}</Value></Property>
        <Property Key="DEVPKEY_Device_Service"><Value>WINUSB</Value></Property>
        </Properties></Device>'''
    adb = '''<Interfaces><Interface Path="private-path">
        <ClassGuid>{F72FE0D4-CBCB-407D-8814-9ED673D0DD6B}</ClassGuid>
        </Interface></Interfaces>'''

    def hint(self, extra='', interfaces='', code='0x00000000', parent='usb-private-player'):
        child = self.function.format(interfaces=interfaces, parent=parent, code=code)
        report = m.usb_hint(f'<PnpUtil>{self.parent}{child}{extra}</PnpUtil>', 'dx180')
        for sensitive in ('private', 'secret-function', 'DX180', 'F72F'):
            self.assertNotIn(sensitive, report)
        return report

    def test_composite_names_and_connected_phone_are_not_another_player(self):
        sibling = self.parent.replace('USB-private-player', 'private-sibling').replace(
            '<Properties>', '<Properties><Property Key="DEVPKEY_Device_Parent">'
            '<Value>USB-private-player</Value></Property>')
        unrelated = self.function.format(interfaces=self.adb, parent='private-phone', code='0')
        self.assertIn('WinUSB', self.hint(extra=sibling + unrelated))

    def test_exact_usb_class_problem_and_ambiguous_player_diagnostics(self):
        self.assertIn('lists an Android ADB interface', self.hint(interfaces=self.adb))
        self.assertIn('problem code 28', self.hint(interfaces=self.adb, code='0x0000001c'))
        self.assertIn('multiple matching', self.hint(extra=self.parent.replace('player', 'other')))
        self.assertIn('no matching ADB USB function', self.hint(parent='a-different-device'))
        self.assertIn('no exact USB model', m.usb_hint(f'<PnpUtil>{self.parent}</PnpUtil>', 'DX18'))
        self.assertEqual(self.hint(code='private'), '')

    def test_non_windows_and_failed_tools_do_not_leak_raw_output(self):
        with patch.object(m.sys, 'platform', 'linux'), patch.object(m.subprocess, 'run') as run:
            self.assertEqual(m.windows_usb_hint('DX180'), '')
            run.assert_not_called()
        with patch.object(m.sys, 'platform', 'win32'), patch.dict(m.os.environ, {'SystemRoot': 'Windows'}), \
                patch.object(m.subprocess, 'run') as run:
            run.return_value.stdout = b'invalid private data'
            self.assertEqual(m.windows_usb_hint('DX180'), '')
            self.assertNotIn('DX180', str(run.call_args))
            run.side_effect = subprocess.TimeoutExpired('private', 10)
            self.assertEqual(m.windows_usb_hint('DX180'), '')


class Inventory(unittest.TestCase):
    def setUp(self):
        self.shell = Fake()

    def report(self):
        return m.inspect(self.shell, 12)

    def test_wrong_model_or_ambiguous_model_rejected_before_any_shell_call(self):
        for devices in (DEVICES, DEVICES.replace('Test_Fixture', 'DX340')):
            self.shell.devices = devices
            with self.assertRaises(m.InventoryError):
                m.inspect(self.shell, 12, expected_model='DX180' if devices == DEVICES else 'DX340')
        self.assertEqual(self.shell.calls, [('devices', '-l')] * 2)

    def test_model_filter_pins_the_transport_and_checks_the_unescaped_model(self):
        self.shell.devices = DEVICES.replace('DX340', 'Example_DAP')
        self.shell.props['ro.product.model'] = 'Example-DAP'
        with self.assertRaises(m.InventoryError):
            m.inspect(self.shell, 12, expected_model='Example DAP')
        self.assertFalse(any('pm' in call for call in self.shell.calls))
        report = m.inspect(self.shell, 12, expected_model='example-dap')
        self.assertEqual(report['player']['model'], 'Example-DAP')
        with self.assertRaises(m.InventoryError):
            m.inspect(self.shell, 1, expected_model='Example-DAP')

    def test_recheck_same_model_collision_at_end(self):
        def changed(*args):
            if args == ('devices', '-l') and self.shell.calls:
                return DEVICES.replace('Test_Fixture', 'DX340')
            return self.shell(*args)
        with self.assertRaises(m.InventoryError):
            m.inspect(changed, 12, expected_model='DX340')

    def test_filtered_listing_never_runs_a_shell_or_returns_other_devices(self):
        with patch.object(m, 'reader', return_value=self.shell), \
                patch.object(m.sys, 'argv', ['inventory', '--list', '--model', 'DX340']), \
                patch('sys.stdout', new_callable=io.StringIO) as output:
            m.main()
        self.assertEqual(output.getvalue().split(), ['12', 'DX340'])
        self.assertEqual(self.shell.calls, [('devices', '-l')])

    def test_missing_player_explains_usb_evidence_without_a_shell_or_serial(self):
        with patch.object(m, 'reader', return_value=self.shell), \
                patch.object(m.sys, 'argv', ['inventory', '--list', '--model', 'DX180']), \
                patch.object(m, 'windows_usb_hint', return_value='USB test result') as probe, \
                self.assertRaises(m.InventoryError) as problem:
            m.main()
        self.assertIn('USB test result', str(problem.exception))
        self.assertNotIn('privateSerial', str(problem.exception))
        self.assertNotIn('DX340', str(problem.exception))
        probe.assert_called_once_with('DX180')
        self.assertEqual(self.shell.calls, [('devices', '-l')])

    def test_lists_only_selectable_devices_without_serial_or_automatic_probe(self):
        items = m.candidates(DEVICES)
        self.assertEqual(items, {12: 'DX340', 1: 'Test Fixture'})
        for transport in (3, 4, 5, 6, 7, 8):
            with self.subTest(transport=transport), self.assertRaises(m.InventoryError):
                m.inspect(self.shell, transport)
        self.assertEqual(set(self.shell.calls), {('devices', '-l')})

    def test_duplicate_id_ambiguous_or_wrong_device_not_accepted(self):
        self.shell.devices += 'other device model:Other transport_id:12\n'
        with self.assertRaises(m.InventoryError):
            self.report()
        self.shell.devices = DEVICES
        self.shell.props['ro.product.model'] = 'Replacement'
        with self.assertRaises(m.InventoryError):
            self.report()

    def test_no_adb_usb_interface_or_transport_switch_during_read(self):
        self.shell.props['sys.usb.state'] = 'charging'
        with self.assertRaises(m.InventoryError):
            self.report()
        self.shell.props['sys.usb.state'] = 'adb'
        self.shell.calls.clear()
        def changed(*args):
            if args == ('devices', '-l') and self.shell.calls:
                return DEVICES.replace('privateSerial', 'differentSerial')
            return self.shell(*args)
        with self.assertRaises(m.InventoryError):
            m.inspect(changed, 12)

    def test_without_usb_state_use_current_handler_twice(self):
        self.shell.props['sys.usb.state'] = ''
        self.assertEqual(self.report()['minimumRequirements'], 'met')
        self.assertEqual(self.shell.calls.count(('-t', '12', 'shell', 'dumpsys', 'usb')), 2)

    def test_configuration_or_event_history_is_not_a_live_usb_link(self):
        self.shell.props['sys.usb.state'] = ''
        for text in ('', 'permission denied', USB.replace('configured=true', 'configured=false'),
                     USB.replace('current_functions_applied=true', 'current_functions_applied=false'),
                     USB.replace('connected=true', 'host_connected=true', 1),
                     USB.replace('kernel_state=CONFIGURED', 'kernel_state=DISCONNECTED'),
                     USB.replace('handler={', 'not_handler={'), USB.replace('device_manager={', 'log={'),
                     USB.replace('connected=true', 'connected=false', 1) + '  connected=true\n'):
            self.shell.usb = text
            with self.subTest(text=text), self.assertRaises(m.InventoryError):
                self.report()
        self.shell.usb = USB
        self.shell.props['sys.usb.config'] = 'mtp'
        with self.assertRaises(m.InventoryError):
            self.report()

    def test_report_is_prerequisites_only(self):
        report = self.report()
        self.assertNotIn('sourceProbe', report)
        self.assertFalse(any('query-services' in c or 'media_session' in c for c in self.shell.calls))
        self.assertEqual(report['minimumRequirements'], 'met')
        self.assertEqual(report['player']['api'], 33)
        self.assertEqual(report['player']['firmware'], PROPS['ro.build.display.id'])
        self.assertEqual(report['applications']['mango']['assistedVersion'], 'matches')
        self.assertEqual(report['applications']['appleMusic']['assistedVersion'], 'matches')
        self.assertEqual(report['applications']['companion']['state'], 'enabled')
        self.assertNotIn('assistedVersion', report['applications']['companion'])
        self.assertIn('blePeripheral', report['physicalChecks'])
        self.assertEqual(set(report['physicalChecks'].values()), {'not tested'})
        for private in ('privateSerial', 'extra', 'transport_id', 'dataDir', 'versionName=0.0', '/private/'):
            self.assertNotIn(private, json.dumps(report))

    def test_active_user_and_enabled_filter(self):
        self.shell.user = '10'
        self.shell.disabled.add('com.ibasso.music')
        self.shell.apps.pop('com.apple.android.music')
        self.shell.apps.pop('org.dx340.remote.host')
        apps = self.report()['applications']
        self.assertEqual(apps['mango']['state'], 'disabled')
        self.assertEqual(apps['mango']['assistedVersion'], 'matches')
        self.assertEqual(apps['appleMusic'], {'state': 'absent'})
        self.assertEqual(apps['companion'], {'state': 'absent'})

    def test_vendor_services_and_public_flags_are_candidates_only(self):
        self.shell.apps[VENDOR] = ('1.5', 7)
        self.shell.services[m.LIBRARY_ACTIONS['mediaBrowser']] = (
            VENDOR + '/.PrivateService\n' + VENDOR + '/other.Private$Nested')
        report = m.inspect(self.shell, 12, VENDOR)
        probe = report['sourceProbe']
        self.assertFalse(probe['knownSource'])
        self.assertEqual(probe['application']['versionName'], '1.5')
        self.assertEqual(probe['serviceMatches'], {'mediaBrowser': 2, 'media3Library': 0})
        self.assertEqual(probe['session'], {'state': 'observed', 'advertisedActions': [
            'play', 'pause', 'next', 'previous', 'playFromMediaId']})
        self.assertEqual(probe['playback'], 'not tested')
        self.assertEqual(probe['browsing'], 'not tested')
        self.assertEqual(set(report['physicalChecks'].values()), {'not tested'})
        for sensitive in ('private', '10231', '12345', 'media_session', 'transport_id', 'userId'):
            self.assertNotIn(sensitive, json.dumps(report).lower())

    def test_repeat_known_source_version_and_service_check_with_no_session(self):
        self.shell.user = '11'
        package = m.APPS['mango']
        self.shell.services[m.LIBRARY_ACTIONS['media3Library']] = package + '/.Library'
        self.shell.media = HEADER + SESSION.replace(VENDOR, package)
        report = m.inspect(self.shell, 12, package)
        probe = report['sourceProbe']
        self.assertTrue(probe['knownSource'])
        self.assertEqual(probe['application'], report['applications']['mango'])
        self.assertEqual(probe['serviceMatches'], {'mediaBrowser': 0, 'media3Library': 1})
        self.assertEqual(probe['session'], {'state': 'not observed'})

    def test_skip_session_and_service_reads_if_absent_or_disabled(self):
        for state in ('absent', 'disabled'):
            if state == 'disabled':
                self.shell.apps[VENDOR] = ('1.5', 7)
                self.shell.disabled.add(VENDOR)
            probe = m.inspect(self.shell, 12, VENDOR)['sourceProbe']
            self.assertEqual(probe['application']['state'], state)
            self.assertNotIn('session', probe)
            self.assertNotIn('serviceMatches', probe)
            self.assertFalse(any('query-services' in c or 'media_session' in c for c in self.shell.calls))

    def test_reject_partial_foreign_duplicate_and_unreadable_components(self):
        for line in ('', 'Permission denial', 'another.package/.Service', VENDOR + '.extra/.Service',
                     VENDOR + '/.One\n' + VENDOR + '/' + VENDOR + '.One',
                     'No services found\n' + VENDOR + '/.One', VENDOR + '/.Music\nUnknown'):
            with self.subTest(line=line), self.assertRaises(m.InventoryError):
                m.service_count(line, VENDOR)

    def test_unsafe_or_wildcard_package_fails_before_adb(self):
        for package in ('', '*', 'com', 'com.', '.player', 'com.1', 'vendor.player ',
                        'x.y\n', 'x.y;echo', 'a.b&&echo', 'a.b|echo', 'a.' + 'v' * 254):
            with self.subTest(package=package), self.assertRaises(m.InventoryError):
                m.inspect(self.shell, 12, package)
        self.assertEqual(self.shell.calls, [])

    def test_package_replaced_or_disabled_during_read_is_rejected(self):
        for change in ('disable', 'version', 'remove'):
            self.shell = Fake()
            self.shell.apps[VENDOR] = ('1.5', 7)
            def changed(*args):
                if args[-1] == 'media_session':
                    if change == 'disable':
                        self.shell.disabled.add(VENDOR)
                    elif change == 'version':
                        self.shell.apps[VENDOR] = ('1.6', 8)
                    else:
                        del self.shell.apps[VENDOR]
                return self.shell(*args)
            with self.subTest(change=change), self.assertRaises(m.InventoryError):
                m.inspect(changed, 12, VENDOR)

    def test_ambiguous_or_missing_state_never_exports_flags(self):
        for raw in ('', 'Permission Denial: private message', HEADER + SESSION * 2,
                    HEADER + SESSION.replace('actions=1078', 'actions=invalid, actions=1078'),
                    HEADER + SESSION.replace('active=true', 'active=unknown'),
                    HEADER + SESSION.replace('actions=1078', 'actions=9999999999999999999'),
                    HEADER + SESSION.replace('state=PlaybackState', 'state=null\n    state=PlaybackState'),
                    HEADER + SESSION.split('state=')[0] + SESSION.replace(VENDOR, 'different.app')):
            with self.subTest(raw=raw):
                self.assertEqual(m.session_flags(raw, '0', VENDOR), {'state': 'unclear'})

    def test_filter_other_profiles_inactive_sessions_and_unrelated_packages(self):
        ignored = (SESSION.replace('userId=0', 'userId=10') + SESSION.replace(VENDOR, VENDOR + '.extra')
                   + SESSION.replace('active=true', 'active=false'))
        raw = HEADER + 'Media button session is ' + VENDOR + '\n' + ignored
        self.assertEqual(m.session_flags(raw, '0', VENDOR), {'state': 'not observed'})
        valid = SESSION.replace('state=2', 'state=PAUSED(2)').replace('actions=1078', 'actions=15104')
        self.assertEqual(m.session_flags(raw + valid, '0', VENDOR), {
            'state': 'observed', 'advertisedActions': ['toggle', 'seek', 'skipToQueueItem',
                                                      'playFromUri', 'playFromSearch']})
        self.assertEqual(m.session_flags(HEADER + SESSION.replace('actions=1078', 'actions=1'),
                                         '0', VENDOR)['advertisedActions'], [])

    def test_package_and_code_have_to_match_together(self):
        for name, code, outcome in (('6.5.3', 1599, 'matches'), ('6.5.3', 1635, 'unverified'),
                                    ('7.1.0', 1599, 'unverified'), ('7.1.1', 1635, 'unverified')):
            with self.subTest(name=name, code=code):
                self.shell.apps['com.apple.android.music'] = (name, code)
                item = self.report()['applications']['appleMusic']
                self.assertEqual(item['assistedVersion'], outcome)
        self.shell.apps['com.ibasso.music'] = ('4.1.37', 241)
        self.assertEqual(self.report()['applications']['mango']['assistedVersion'], 'unverified')

    def test_api_and_ble_are_independent_of_sources(self):
        self.shell.apps.clear()
        self.assertEqual(self.report()['minimumRequirements'], 'met')
        self.shell.props['ro.build.version.sdk'] = '30'
        self.assertEqual(self.report()['minimumRequirements'], 'blocked')
        self.shell.props['ro.build.version.sdk'] = '31'
        self.shell.features = 'feature:android.hardware.bluetooth_le_audio\nfeature:android.hardware.bluetooth'
        self.assertEqual(self.report()['minimumRequirements'], 'blocked')
        self.shell.features += '\nfeature:android.hardware.bluetooth_le=1'
        self.assertEqual(self.report()['minimumRequirements'], 'met')

    def test_bad_feature_list_or_identity_is_never_success(self):
        for bad in ('', 'Permission denied', FEATURES + 'Error: unavailable'):
            with self.subTest(bad=bad), self.assertRaises(m.InventoryError):
                self.shell.features = bad
                self.report()
        self.shell.features = FEATURES
        for key, bad in (('ro.build.version.sdk', 'api33'), ('ro.product.model', 'DX340\nprivate'),
                         ('ro.build.display.id', 'x\nserial:no'), ('ro.build.version.sdk', '0')):
            self.shell.props = dict(PROPS, **{key: bad})
            with self.subTest(key=key), self.assertRaises(m.InventoryError):
                self.report()

    def test_inconsistent_package_or_incomplete_lookups_abort(self):
        for broken in ('Error: package not found', 'package:com.ibasso.music versionCode:240\n'
                       'package:com.ibasso.music versionCode:240', 'package:com.ibasso.music versionCode:244'):
            def partial(*args):
                if args[-1] == 'com.ibasso.music' and 'list' in args:
                    return broken
                return self.shell(*args)
            with self.subTest(broken=broken), self.assertRaises(m.InventoryError):
                m.inspect(partial, 12)

    def test_read_error_redacts_inputs_and_raw_adb_output(self):
        for issue in (subprocess.TimeoutExpired('sensitive', 1), OSError('sensitive'),
                      subprocess.CalledProcessError(1, 'sensitive', stderr='sensitive')):
            with patch.object(m.subprocess, 'run', side_effect=issue):
                with self.assertRaises(m.InventoryError) as caught:
                    m.reader('sensitive')('devices', '-l')
                self.assertNotIn('sensitive', str(caught.exception))

    def test_locked_to_repository_build_floor_and_known_assisted_versions(self):
        host = ROOT / 'android/host-app'
        build = (host / 'build.gradle.kts').read_text(encoding='utf8')
        self.assertIn(f'minSdk = {m.MIN_API};', build)
        config = (host / 'src/main/kotlin/org/dx340/remote/host/AssistedSource.kt').read_text(encoding='utf8')
        for app, pairs in m.ASSISTED.items():
            for name, code in pairs:
                self.assertIn(f'"{name}"', config, app)
                self.assertIn(f'{code}L', config, app)


if __name__ == '__main__':
    unittest.main()
