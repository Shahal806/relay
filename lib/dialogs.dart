part of 'home.dart';

extension Dialogs on HomeState {
  Future<T?> dialog<T>(
    String title,
    Widget Function(StateSetter, void Function(T?)) content, {
    bool dismiss = true,
  }) {
    return showDialog<T>(
      context: context,
      barrierDismissible: dismiss,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, update) => AlertDialog(
          backgroundColor: Colors.white,
          title: text(title, 22, ink, FontWeight.w700),
          scrollable: true,
          content: SizedBox(
            width: 430,
            child: content(update, (v) => Navigator.pop(ctx, v)),
          ),
        ),
      ),
    );
  }

  Future<void> localInvite() async {
    final addresses = await s.networks();
    if (!mounted || s.ready) return;
    if (addresses.isEmpty) {
      notice('Connect to a private Wi-Fi or Ethernet network first.');
      return;
    }
    final chosen = addresses.length == 1
        ? addresses.first
        : await dialog<String>(
            'Choose a network',
            (_, close) => Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                text(
                  'Pick the address on the network shared by the other device.',
                  15,
                  muted,
                ),
                gap,
                for (final address in addresses)
                  ListTile(
                    leading: const Icon(Icons.wifi),
                    title: Text(address),
                    onTap: () => close(address),
                  ),
                TextButton(
                  onPressed: () => close(null),
                  child: const Text('Cancel'),
                ),
              ],
            ),
          );
    if (chosen != null && mounted) await s.hostLocal(chosen);
  }

  Future<bool> confirmEndpoint(String origin) async {
    return await dialog<bool>(
          'Join through this server?',
          (_, close) => Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SelectableText(origin),
              gap,
              text(
                'This server will see your network address and introduction details for this invitation. Continue only if you trust it. Your default server stays the same.',
                14,
                muted,
              ),
              gap,
              Wrap(
                spacing: 8,
                children: [
                  TextButton(
                    onPressed: () => close(false),
                    child: const Text('Cancel'),
                  ),
                  action('Join once', Icons.arrow_forward, () => close(true)),
                ],
              ),
            ],
          ),
        ) ??
        false;
  }

  Future<bool> confirm(String title, String pin, bool secure) async {
    return await dialog<bool>(
          'Pair with $title?',
          (_, close) => Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              text(
                'Check that both devices show the same security code. Decline if they differ.',
                15,
                muted,
              ),
              gap,
              card(
                Center(child: text(pin, 28, ink, FontWeight.bold)),
                color: paper,
                padding: 14,
              ),
              gap,
              if (secure) ...[text('Invitation link verified', 14, green), gap],
              Wrap(
                spacing: 10,
                runSpacing: 8,
                children: [
                  action(
                    'Decline',
                    Icons.close,
                    () => close(false),
                    outline: true,
                  ),
                  action('Codes match', Icons.check, () => close(true)),
                ],
              ),
            ],
          ),
          dismiss: false,
        ) ??
        false;
  }

  Future<Set<int>> review(List<Item> items) async {
    final selected = items.map((i) => i.id).toSet();
    final peer = s.link!;
    var free = await available(s.folder);
    if (!mounted || s.link != peer) return {};
    return await dialog<Set<int>>('From ${peer.peerName}', (update, close) {
          final sum = items
              .where((i) => selected.contains(i.id))
              .fold<int>(0, (a, b) => a + b.size);
          final limited = free != null && sum > free!;
          return Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              text(
                s.trust == null
                    ? 'New device · Review before accepting'
                    : 'Remembered device',
                14,
                muted,
              ),
              gap,
              Row(
                children: [
                  Expanded(
                    child: text(
                      '${selected.length} selected · ${sizeLabel(sum)}',
                      15,
                      green,
                      FontWeight.bold,
                    ),
                  ),
                  TextButton(
                    onPressed: () => update(() {
                      if (selected.length == items.length) {
                        selected.clear();
                      } else {
                        selected.addAll(items.map((i) => i.id));
                      }
                    }),
                    child: Text(
                      selected.length == items.length
                          ? 'Clear all'
                          : 'Select all',
                    ),
                  ),
                ],
              ),
              SizedBox(
                height: (items.length * 82.0).clamp(88, 280),
                width: 420,
                child: ListView.builder(
                  itemCount: items.length,
                  itemBuilder: (_, i) {
                    final f = items[i];
                    return CheckboxListTile(
                      contentPadding: EdgeInsets.zero,
                      controlAffinity: ListTileControlAffinity.leading,
                      title: Text(
                        f.path,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                      ),
                      subtitle: Text(
                        '${f.kind == 'file' ? f.path.split('.').last.toUpperCase() : f.kind} · ${sizeLabel(f.size)}',
                      ),
                      value: selected.contains(f.id),
                      onChanged: (v) => update(() {
                        if (v == true) {
                          selected.add(f.id);
                        } else {
                          selected.remove(f.id);
                        }
                      }),
                    );
                  },
                ),
              ),
              if (free != null)
                text(
                  '${sizeLabel(free!)} available for staging',
                  13,
                  limited ? Colors.red : muted,
                ),
              if (items.any((i) => i.kind == 'file' || i.kind == 'voice'))
                TextButton.icon(
                  icon: const Icon(Icons.folder_open),
                  label: Text(
                    (android && s.folder != null
                            ? 'Selected folder · Change'
                            : s.folder) ??
                        (kIsWeb
                            ? 'Browser downloads · Change'
                            : 'Downloads / Relay · Change'),
                  ),
                  onPressed: () => guard(() async {
                    final folder = await destination();
                    if (folder == null) {
                      notice('Using default downloads');
                      return;
                    }
                    s.folder = folder;
                    free = await available(folder);
                    if (mounted) update(() {});
                  }),
                ),
              gap,
              Wrap(
                spacing: 10,
                runSpacing: 8,
                children: [
                  action(
                    'Decline',
                    Icons.close,
                    () => close({}),
                    outline: true,
                  ),
                  action(
                    'Accept',
                    Icons.check,
                    selected.isEmpty || limited ? null : () => close(selected),
                  ),
                  TextButton(
                    onPressed: () {
                      close({});
                      s.saveTrust(
                        peer.peerId,
                        Trust(name: peer.peerName, blocked: true),
                      );
                    },
                    child: const Text('Block device'),
                  ),
                ],
              ),
            ],
          );
        }, dismiss: false) ??
        {};
  }

  Future<void> manage(String id, String title) async {
    var t = s.trusted[id] ?? Trust(name: title);
    bool files = t.files, clip = t.clipboard;
    await dialog<bool>(
      title,
      (update, close) => Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          text('Device ID · ${id.substring(0, 12)}', 14, muted),
          gap,
          if (!t.blocked) ...[
            SwitchListTile(
              title: const Text('Automatically accept files'),
              subtitle: const Text(
                'Save files from this device without asking.',
              ),
              value: files,
              onChanged: (v) => update(() => files = v),
            ),
            SwitchListTile(
              title: const Text('Sync clipboard text'),
              subtitle: Text(
                s.canSync
                    ? 'Copied passwords and sensitive text could also be shared. Enable on both desktops.'
                    : 'Manual sharing is available on this device.',
              ),
              value: clip,
              onChanged: s.canSync ? (v) => update(() => clip = v) : null,
            ),
            gap,
            action('Save permissions', Icons.check, () {
              close(true);
              s.saveTrust(
                id,
                Trust(name: title, files: files, clipboard: clip),
              );
            }),
          ],
          if (s.trusted.containsKey(id))
            TextButton(
              onPressed: () {
                close(false);
                s.saveTrust(id, null);
              },
              child: Text(t.blocked ? 'Unblock' : 'Forget device'),
            ),
        ],
      ),
    );
  }

  Future<void> settings() async {
    final device = TextEditingController(text: s.name),
        url = TextEditingController(text: s.server),
        days = TextEditingController(text: s.days.toString());
    bool local = s.discover;
    await dialog<bool>(
      'Settings',
      (update, close) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          TextField(
            controller: device,
            maxLength: 40,
            decoration: const InputDecoration(labelText: 'Device name'),
          ),
          gap,
          if (!kIsWeb) ...[
            TextField(
              controller: url,
              enabled: !s.ready,
              decoration: const InputDecoration(
                labelText: 'Pairing server (optional)',
                hintText: 'https://your-worker.workers.dev',
              ),
            ),
            gap,
          ],
          TextField(
            controller: days,
            keyboardType: TextInputType.number,
            decoration: const InputDecoration(
              labelText: 'Keep incomplete files for (days)',
            ),
          ),
          gap,
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            value: local,
            title: const Text('Nearby discovery'),
            subtitle: Text(
              !kIsWeb && (s.local || s.server.isEmpty)
                  ? 'Let other Relay apps on Wi-Fi find your active local invitation. Always compare security codes.'
                  : 'Share this code with others on the same public network. Always compare security codes.',
            ),
            onChanged: (v) => update(() => local = v),
          ),
          if (!s.identity.persistent)
            text(
              'Private device storage unavailable. Pair again after restarting.',
              13,
              muted,
            ),
          gap,
          Wrap(
            spacing: 10,
            children: [
              TextButton(
                onPressed: () => close(false),
                child: const Text('Cancel'),
              ),
              action('Save', Icons.check, () {
                final n = int.tryParse(days.text);
                if (n == null || n < 1 || n > 365) {
                  notice('Choose 1 to 365 days');
                  return;
                }
                close(true);
                guard(
                  () => s.configure(
                    device.text.trim(),
                    url.text.trim(),
                    n,
                    local,
                  ),
                );
              }),
            ],
          ),
        ],
      ),
    );
  }

  Future<void> scan() async {
    bool done = false;
    final result = await dialog<String>(
      'Scan invitation',
      (_, close) => Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          SizedBox(
            width: 320,
            height: 320,
            child: MobileScanner(
              errorBuilder: (_, e) => Center(
                child: text('Camera unavailable. Enter the code instead.'),
              ),
              onDetect: (capture) {
                final value = capture.barcodes.firstOrNull?.rawValue;
                if (value != null && !done) {
                  done = true;
                  close(value);
                }
              },
            ),
          ),
          TextButton(
            onPressed: () => close(null),
            child: const Text('Use code instead'),
          ),
        ],
      ),
    );
    if (result != null) s.connect(result);
  }

  Future<String?> compose(String kind) async {
    final c = TextEditingController();
    return dialog<String>(
      kind == 'link'
          ? 'Share a link'
          : kind == 'note'
          ? 'Quick note'
          : 'Share clipboard',
      (update, close) => Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          TextField(
            controller: c,
            autofocus: true,
            maxLines: kind == 'link' ? 2 : 6,
            decoration: InputDecoration(
              hintText: kind == 'link' ? 'https://…' : 'Type or paste text',
            ),
          ),
          if (kind == 'clipboard')
            TextButton.icon(
              onPressed: () => guard(() async {
                c.text = (await Clipboard.getData('text/plain'))?.text ?? '';
              }),
              icon: const Icon(Icons.paste),
              label: const Text('Paste clipboard'),
            ),
          gap,
          Wrap(
            spacing: 8,
            children: [
              TextButton(
                onPressed: () => close(null),
                child: const Text('Cancel'),
              ),
              action('Add to transfer', Icons.add, () {
                if (kind == 'link' && !validUrl(c.text.trim())) {
                  notice('Use a complete HTTP or HTTPS link');
                  return;
                }
                close(c.text);
              }),
            ],
          ),
        ],
      ),
    );
  }

  bool validUrl(String v) {
    final u = Uri.tryParse(v);
    return u != null &&
        u.host.isNotEmpty &&
        ['https', 'http'].contains(u.scheme);
  }

  Future<void> receivedText(String value, String kind) async {
    await dialog<bool>(
      'Received $kind',
      (_, close) => Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          SelectableText(value),
          gap,
          Wrap(
            spacing: 8,
            children: [
              if (kind == 'link' && validUrl(value.trim()))
                action(
                  'Open link',
                  Icons.open_in_new,
                  () => launchUrl(Uri.parse(value.trim())),
                ),
              action('Copy', Icons.copy, () => guard(() => copy(value))),
              TextButton(
                onPressed: () => close(true),
                child: const Text('Done'),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Future<void> voice() async {
    final recorder = AudioRecorder();
    bool recording = false, keep = false;
    String? path, temporary;
    final player = AudioPlayer();
    try {
      final result = await dialog<bool>(
        'Voice message',
        (update, close) => Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.graphic_eq,
              size: 72,
              color: recording ? Colors.red : green,
            ),
            gap,
            Wrap(
              spacing: 10,
              runSpacing: 10,
              children: [
                if (path == null)
                  action(
                    recording ? 'Stop' : 'Record',
                    recording ? Icons.stop : Icons.mic,
                    () => guard(() async {
                      if (recording) {
                        path = await recorder.stop();
                        recording = false;
                      } else {
                        if (!await recorder.hasPermission()) {
                          notice('Microphone unavailable. Try a note instead.');
                          return;
                        }
                        await recorder.start(
                          RecordConfig(
                            encoder: kIsWeb
                                ? AudioEncoder.opus
                                : AudioEncoder.aacLc,
                          ),
                          path: temporary = await tempAudio(),
                        );
                        recording = true;
                      }
                      if (mounted) update(() {});
                    }),
                  ),
                if (path != null) ...[
                  action(
                    'Play',
                    Icons.play_arrow,
                    () => guard(
                      () => player.play(
                        kIsWeb ? UrlSource(path!) : DeviceFileSource(path!),
                      ),
                    ),
                    outline: true,
                  ),
                  action('Add', Icons.add, () => close(true)),
                ],
                TextButton(
                  onPressed: () => close(false),
                  child: const Text('Cancel'),
                ),
              ],
            ),
          ],
        ),
        dismiss: false,
      );
      if (result == true && path != null) {
        final name = kIsWeb ? 'Voice.webm' : 'Voice.m4a';
        await stage([(file: XFile(path!, name: name), path: name)], 'voice');
        keep = true;
      }
    } finally {
      if (recording) await recorder.cancel();
      await recorder.dispose();
      await player.dispose();
      if (!keep && path != null) await releaseSource(path!);
      if (temporary != null && (!keep || temporary != path))
        await releaseSource(temporary!);
    }
  }

  Future<void> playVoice(XFile file) async {
    final player = AudioPlayer();
    try {
      await dialog<bool>(
        'Voice message',
        (_, close) => Wrap(
          spacing: 8,
          children: [
            action(
              'Play',
              Icons.play_arrow,
              () => guard(
                () => player.play(
                  kIsWeb ? UrlSource(file.path) : DeviceFileSource(file.path),
                ),
              ),
            ),
            TextButton(onPressed: () => close(true), child: const Text('Done')),
          ],
        ),
      );
    } finally {
      await player.dispose();
    }
  }
}
