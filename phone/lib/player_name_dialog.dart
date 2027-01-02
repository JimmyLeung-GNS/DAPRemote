import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'ios_style.dart';
import 'local_media_dialog.dart';
import 'player_names.dart';
import 'remote.dart';

Future<void> editPlayerName(
  BuildContext context,
  Remote remote,
  PlayerNameTarget target,
) => showLocalMediaDialog<void>(
  context: context,
  changes: remote,
  current: () => context.mounted && remote.nameTarget == target,
  builder: (dialog) {
    final editor = _PlayerNameEditor(remote, target);
    if (Theme.of(dialog).platform != TargetPlatform.iOS) return editor;
    return CupertinoTheme(
      data: CupertinoThemeData(
        brightness: Theme.of(dialog).brightness,
        primaryColor: PhoneInk.blue,
      ),
      child: editor,
    );
  },
);

class _PlayerNameEditor extends StatefulWidget {
  const _PlayerNameEditor(this.remote, this.target);
  final Remote remote;
  final PlayerNameTarget target;

  @override
  State<_PlayerNameEditor> createState() => _PlayerNameEditorState();
}

class _PlayerNameEditorState extends State<_PlayerNameEditor> {
  late final String original = widget.remote.playerNickname ?? '';
  late final controller = TextEditingController(text: original);
  bool saving = false;
  bool failed = false;

  @override
  void dispose() {
    controller.dispose();
    super.dispose();
  }

  Future<void> save(String value) async {
    if (saving ||
        value == original ||
        (value.isNotEmpty && !PlayerNames.valid(value))) {
      return;
    }
    setState(() => saving = true);
    final saved = await widget.remote.namePlayer(widget.target, value);
    if (!mounted || ModalRoute.of(context)?.isCurrent != true) return;
    if (saved) {
      Navigator.pop(context);
    } else {
      setState(() {
        saving = false;
        failed = true;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final apple = Theme.of(context).platform == TargetPlatform.iOS;
    final title = Text(
      original.isEmpty ? 'Name this player' : 'Edit player name',
    );
    final label = controller.text.trim();
    final enabled = !saving && PlayerNames.valid(label) && label != original;
    final bluetooth = widget.remote.bluetoothName;
    void changed(String _) => setState(() => failed = false);
    void submit(String value) {
      final trimmed = value.trim();
      if (PlayerNames.valid(trimmed)) save(trimmed);
    }

    const hint = 'e.g. Pocket player';
    final content = Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text('Only on this phone. The Bluetooth name stays “$bluetooth”.'),
        if (original.isNotEmpty)
          apple
              ? CupertinoButton(
                  padding: const EdgeInsets.symmetric(vertical: 6),
                  onPressed: saving ? null : () => save(''),
                  child: const Text(
                    'Use Bluetooth name',
                    textAlign: TextAlign.center,
                  ),
                )
              : TextButton(
                  onPressed: saving ? null : () => save(''),
                  child: const Text('Use Bluetooth name'),
                )
        else
          const SizedBox(height: 12),
        if (apple)
          Semantics(
            label: 'Player name',
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 44),
              child: CupertinoTextField(
                controller: controller,
                placeholder: hint,
                onChanged: changed,
                onSubmitted: submit,
                readOnly: saving,
                maxLength: PlayerNames.limit,
                textInputAction: TextInputAction.done,
                autocorrect: false,
                enableSuggestions: false,
                enableIMEPersonalizedLearning: false,
              ),
            ),
          )
        else
          TextField(
            controller: controller,
            decoration: const InputDecoration(
              labelText: 'Player name',
              hintText: hint,
            ),
            onChanged: changed,
            onSubmitted: submit,
            readOnly: saving,
            maxLength: PlayerNames.limit,
            textInputAction: TextInputAction.done,
            autocorrect: false,
            enableSuggestions: false,
            enableIMEPersonalizedLearning: false,
          ),
        if (failed || (label.isNotEmpty && !PlayerNames.valid(label)))
          Semantics(
            liveRegion: true,
            child: Text(
              failed
                  ? 'Couldn’t save on this phone. Try again.'
                  : 'Choose a shorter name without hidden characters.',
            ),
          ),
      ],
    );
    final cancel = saving ? null : () => Navigator.pop(context);
    final commit = enabled ? () => save(label) : null;
    if (apple) {
      // CupertinoAlertDialog puts longer actions in a separate scrolling
      // list. Keep Cancel and Save together above even a tall keyboard.
      return Dialog(
        elevation: 0,
        backgroundColor: Colors.transparent,
        insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 310),
          child: CupertinoPopupSurface(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Flexible(
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.all(18),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Semantics(
                          header: true,
                          child: DefaultTextStyle(
                            style: CupertinoTheme.of(
                              context,
                            ).textTheme.navTitleTextStyle,
                            textAlign: TextAlign.center,
                            child: title,
                          ),
                        ),
                        const SizedBox(height: 6),
                        DefaultTextStyle(
                          style: CupertinoTheme.of(
                            context,
                          ).textTheme.textStyle.copyWith(fontSize: 14),
                          textAlign: TextAlign.center,
                          child: content,
                        ),
                      ],
                    ),
                  ),
                ),
                const Divider(height: 1),
                Row(
                  children: [
                    Expanded(
                      child: CupertinoButton(
                        padding: const EdgeInsets.symmetric(vertical: 10),
                        onPressed: cancel,
                        child: const Text('Cancel'),
                      ),
                    ),
                    Expanded(
                      child: CupertinoButton(
                        padding: const EdgeInsets.symmetric(vertical: 10),
                        onPressed: commit,
                        child: const Text(
                          'Save',
                          style: TextStyle(fontWeight: FontWeight.w600),
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      );
    }
    return AlertDialog(
      scrollable: true,
      insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      title: title,
      content: content,
      actions: [
        TextButton(onPressed: cancel, child: const Text('Cancel')),
        TextButton(onPressed: commit, child: const Text('Save')),
      ],
    );
  }
}
