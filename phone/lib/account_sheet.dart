import 'dart:async';
import 'dart:math';

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

import 'account_backup.dart';
import 'account_recovery.dart';
import 'ios_style.dart';

/// The sheet is intentionally non-restorable. Leaving it drops the sign-in,
/// passphrase fields and unlocked owner key. Only Connect hands the session on.
Future<OwnerSession?> openRecovery(
  BuildContext context,
  RecoveryClient client, {
  required bool fromFile,
  bool manage = false,
}) async {
  try {
    return await showModalBottomSheet<OwnerSession>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Theme.of(context).platform == TargetPlatform.iOS
          ? PhoneInk(context).canvas
          : null,
      builder: (_) =>
          _RecoverySheet(client: client, fromFile: fromFile, manage: manage),
    );
  } finally {
    client.close();
  }
}

class _RecoverySheet extends StatefulWidget {
  const _RecoverySheet({
    required this.client,
    required this.fromFile,
    required this.manage,
  });
  final RecoveryClient client;
  final bool fromFile;
  final bool manage;

  @override
  State<_RecoverySheet> createState() => _RecoverySheetState();
}

class _RecoverySheetState extends State<_RecoverySheet> {
  final _phrase = TextEditingController();
  final _again = TextEditingController();
  SignInResult? _login;
  AccountBackup? _file;
  OwnerSession? _owner;
  Timer? _expiry;
  String _working = '', _message = '';
  bool _remove = false;
  bool get _busy => _working.isNotEmpty;
  bool get _creating =>
      _login != null && _file == null && _login!.existing == null;
  bool get _linking =>
      _file != null && _login != null && _login!.existing == null;
  bool get _apple => Theme.of(context).platform == TargetPlatform.iOS;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _start();
    });
  }

  void _start() {
    if (widget.fromFile) {
      _selectFile();
    } else {
      _run('Opening sign-in…', () async {
        final login = await widget.client.signIn();
        if (!mounted) {
          login.close();
          return;
        }
        _login?.close();
        _login = login;
        _file = null;
        _arm();
      });
    }
  }

  void _arm() {
    _expiry?.cancel();
    _expiry = Timer(const Duration(minutes: 5), () {
      if (mounted && ModalRoute.of(context)?.isCurrent == true) {
        Navigator.pop(context);
      }
    });
  }

  void _selectFile() => _run('Opening Files…', () async {
    final file = await widget.client.openFile();
    if (!mounted) return;
    _file = file;
    _phrase.clear();
    _again.clear();
    _arm();
  });

  void _run(String label, Future<void> Function() work) {
    if (_busy) return;
    setState(() {
      _working = label;
      _message = '';
    });
    unawaited(_complete(work));
  }

  Future<void> _complete(Future<void> Function() work) async {
    try {
      await work();
    } catch (error) {
      if (!mounted) return;
      _message = switch (error) {
        RecoveryIssue.expired =>
          'Check the date. If the file has expired, sign in for a fresh copy.',
        RecoveryIssue.passphrase =>
          'Couldn’t unlock this backup. Check your recovery passphrase.',
        RecoveryIssue.invalidBackup || RecoveryIssue.file =>
          'Choose an intact .dapbackup file from DAP Remote.',
        RecoveryIssue.conflict =>
          'This account’s backup changed. Close this sheet and sign in again.',
        RecoveryIssue.signIn =>
          'Sign-in expired or couldn’t be verified. Close this sheet and sign in again.',
        RecoveryIssue.cancelled => 'Cancelled. Nothing changed on your player.',
        RecoveryIssue.configuration =>
          'Account setup is unavailable in this build.',
        _ => 'Couldn’t finish. Check your connection and try again.',
      };
    } finally {
      if (mounted) {
        setState(() {
          _working = '';
        });
      }
    }
  }

  void _unlock() {
    final phrase = _phrase.text;
    if (!validPassphrase(phrase)) {
      setState(
        () => _message = 'Use at least 16 characters and at most 512 bytes.',
      );
      return;
    }
    if (_creating && _again.text != phrase) {
      setState(() => _message = 'The passphrases don’t match.');
      return;
    }
    final creating = _creating;
    final linking = _linking;
    final login = _login;
    final source = _file ?? login?.existing;
    _phrase.clear();
    _again.clear();
    FocusScope.of(context).unfocus();
    _run(
      creating ? 'Protecting your backup…' : 'Unlocking on this phone…',
      () async {
        final owner = creating
            ? await OwnerSession.create(phrase)
            : await source!.unlock(phrase);
        try {
          if (!mounted) return;
          if (creating || linking) await login!.save(owner);
          if (!mounted) return;
          _owner = owner;
          _arm();
          _message = creating || linking
              ? 'Encrypted backup saved to your account.'
              : '';
        } finally {
          if (_owner != owner) owner.close();
        }
      },
    );
  }

  void _export() => _run('Opening Files…', () async {
    await widget.client.saveFile(_owner!);
    _message = 'Encrypted backup saved.';
  });

  void _delete() => _run('Removing account backup…', () async {
    await _login!.remove(_owner!);
    if (!mounted) return;
    _owner?.close();
    _owner = null;
    _login = null;
    _file = null;
    _remove = false;
    _message =
        'Account backup removed. Files and player approvals are unchanged.';
  });

  void _connect() {
    final owner = _owner;
    if (owner == null || _busy) return;
    _owner = null;
    Navigator.pop(context, owner);
  }

  @override
  void dispose() {
    _expiry?.cancel();
    _login?.close();
    _owner?.close();
    _phrase.dispose();
    _again.dispose();
    super.dispose();
  }

  Widget _input(
    String label,
    TextEditingController controller, {
    bool last = false,
  }) {
    final field = TextField(
      controller: controller,
      obscureText: true,
      autocorrect: false,
      enableSuggestions: false,
      enableIMEPersonalizedLearning: false,
      keyboardType: TextInputType.visiblePassword,
      textInputAction: last ? TextInputAction.done : TextInputAction.next,
      onSubmitted: last ? (_) => _unlock() : null,
      decoration: InputDecoration(
        labelText: label,
        border: const OutlineInputBorder(),
      ),
    );
    return Padding(padding: const EdgeInsets.only(top: 14), child: field);
  }

  Widget _button(
    String label,
    VoidCallback onTap, {
    bool primary = false,
    bool danger = false,
  }) {
    final action = _busy ? null : onTap;
    final text = Text(label, textAlign: TextAlign.center);
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 48),
        child: _apple
            ? primary
                  ? CupertinoButton.filled(onPressed: action, child: text)
                  : CupertinoButton(
                      onPressed: action,
                      foregroundColor: danger
                          ? CupertinoColors.systemRed
                          : null,
                      child: text,
                    )
            : primary
            ? FilledButton(onPressed: action, child: text)
            : TextButton(
                onPressed: action,
                style: danger
                    ? TextButton.styleFrom(
                        foregroundColor: Theme.of(context).colorScheme.error,
                      )
                    : null,
                child: text,
              ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final ready = _owner != null;
    final loaded = _login != null || _file != null;
    final title = _remove
        ? 'Remove account backup?'
        : ready
        ? (widget.manage ? 'Your backup' : 'Approve this phone')
        : _creating
        ? 'Protect your backup'
        : loaded
        ? 'Unlock your backup'
        : widget.fromFile
        ? 'Restore from backup'
        : 'Sign in';
    final inset = MediaQuery.viewInsetsOf(context).bottom;
    return SafeArea(
      top: false,
      child: Padding(
        padding: EdgeInsets.only(bottom: inset),
        child: Align(
          alignment: Alignment.bottomCenter,
          heightFactor: 1,
          child: ConstrainedBox(
            constraints: BoxConstraints(
              maxWidth: min(514, MediaQuery.sizeOf(context).width),
            ),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 12, 20, 0),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Semantics(
                          header: true,
                          child: Text(
                            title,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: Theme.of(context).textTheme.headlineSmall
                                ?.copyWith(fontWeight: FontWeight.w600),
                          ),
                        ),
                      ),
                      IconButton(
                        tooltip: 'Close',
                        onPressed: () => Navigator.pop(context),
                        icon: const Icon(Icons.close),
                      ),
                    ],
                  ),
                  Flexible(
                    child: SingleChildScrollView(
                      padding: const EdgeInsets.only(bottom: 20),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const SizedBox(height: 10),
                          if (_busy || _message.isNotEmpty)
                            Semantics(
                              liveRegion: true,
                              child: Padding(
                                padding: const EdgeInsets.only(bottom: 12),
                                child: Text(_busy ? _working : _message),
                              ),
                            ),
                          if (!_busy && !loaded)
                            _button(
                              widget.fromFile
                                  ? 'Choose backup file'
                                  : 'Sign in',
                              _start,
                              primary: true,
                            ),
                          if (!_busy && loaded && !ready) ...[
                            Text(
                              _creating
                                  ? 'Choose a recovery passphrase. Save it in your password manager. You’ll need it on a new phone.'
                                  : _linking
                                  ? 'Unlock this file to save the same encrypted backup to the account you just chose.'
                                  : 'Enter your recovery passphrase. It stays on this phone.',
                            ),
                            _input(
                              'Recovery passphrase',
                              _phrase,
                              last: !_creating,
                            ),
                            if (_creating) ...[
                              _input('Repeat passphrase', _again, last: true),
                              const SizedBox(height: 10),
                              const Text(
                                'Use 16 or more characters. Only an encrypted copy goes to your account.',
                              ),
                            ],
                            _button(
                              _creating
                                  ? 'Save encrypted backup'
                                  : _linking
                                  ? 'Unlock and save to account'
                                  : 'Unlock',
                              _unlock,
                              primary: true,
                            ),
                            if (_creating)
                              _button(
                                'Use an existing backup file',
                                _selectFile,
                              ),
                          ],
                          if (ready && !_remove) ...[
                            if (!widget.manage) ...[
                              const Text(
                                'On your player, choose More options → Add a signed-in phone and enter your owner PIN. Then tap Connect here.',
                              ),
                              _button('Connect', _connect, primary: true),
                            ],
                            _button('Save backup file', _export),
                            if (widget.manage && _login != null)
                              _button(
                                'Remove account backup',
                                () => setState(() {
                                  _remove = true;
                                  _message = '';
                                }),
                                danger: true,
                              ),
                          ],
                          if (ready && _remove) ...[
                            const Text(
                              'You’ll need a saved backup file and its passphrase to restore this key. Existing phones keep access.',
                            ),
                            _button(
                              'Keep backup',
                              () => setState(() => _remove = false),
                              primary: true,
                            ),
                            _button('Remove backup', _delete, danger: true),
                          ],
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
