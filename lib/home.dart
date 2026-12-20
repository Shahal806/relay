import 'dart:async';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:cross_file/cross_file.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:record/record.dart';
import 'package:audioplayers/audioplayers.dart';
import 'package:url_launcher/url_launcher.dart';
import 'core.dart';
import 'session.dart';
import 'storage.dart';
part 'dialogs.dart';

const ink = Color(0xff102f30),
    green = Color(0xff086b58),
    lime = Color(0xffc6f784),
    muted = Color(0xff516b68),
    line = Color(0xffdce6df),
    paper = Color(0xfff5f8f4);
const gap = SizedBox(height: 16), space = SizedBox(width: 12);
Text text(
  String s, [
  double size = 14,
  Color color = ink,
  FontWeight weight = FontWeight.w500,
]) => Text(
  s,
  style: TextStyle(
    fontSize: size,
    color: color,
    fontWeight: weight,
    height: 1.3,
    letterSpacing: size > 24 ? -1.1 : 0,
  ),
);
Widget card(Widget child, {Color color = Colors.white, double padding = 24}) =>
    Container(
      width: double.infinity,
      padding: EdgeInsets.all(padding),
      decoration: BoxDecoration(
        color: color,
        borderRadius: BorderRadius.circular(24),
        border: Border.all(color: color == Colors.white ? line : color),
      ),
      child: child,
    );
Widget action(
  String name,
  IconData icon,
  VoidCallback? tap, {
  bool bright = false,
  bool outline = false,
}) {
  final child = Wrap(
    crossAxisAlignment: WrapCrossAlignment.center,
    spacing: 8,
    children: [Icon(icon, size: 19), Text(name)],
  );
  if (outline) return OutlinedButton(onPressed: tap, child: child);
  return FilledButton(
    style: bright
        ? FilledButton.styleFrom(backgroundColor: lime, foregroundColor: ink)
        : null,
    onPressed: tap,
    child: child,
  );
}

class Home extends StatefulWidget {
  final bool offline;
  const Home({super.key, required this.offline});
  @override
  State<Home> createState() => HomeState();
}

class HomeState extends State<Home> {
  final s = Session(), input = TextEditingController();
  int tab = 0;
  bool modal = false;
  List<Pick> queued = [];
  String kind = 'file';
  @override
  void initState() {
    super.initState();
    s.confirm = confirm;
    s.confirmEndpoint = confirmEndpoint;
    s.review = review;
    s.notice = notice;
    s.showText = receivedText;
    s.playVoice = playVoice;
    s.addListener(refresh);
    if (!widget.offline)
      s.load().catchError((Object e) {
        s.setStatus('Could not start. Check local storage and reload.');
      });
  }

  void refresh() {
    if (!mounted) return;
    setState(() {});
  }

  @override
  void dispose() {
    clearSelection();
    input.dispose();
    s.dispose();
    super.dispose();
  }

  void notice(String m) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(content: Text(m), behavior: SnackBarBehavior.floating),
      );
  }

  Future<void> guard(Future<void> Function() f) async {
    try {
      await f();
    } catch (e) {
      notice(
        e is FormatException
            ? e.message
            : 'This action is unavailable. Check permissions and try again.',
      );
    }
  }

  Future<void> copy(String value) async {
    await Clipboard.setData(ClipboardData(text: value));
    notice('Copied');
  }

  Future<void> stage(List<Pick> files, String type) async {
    if (files.isEmpty) return;
    if (!mounted) {
      for (final pick in files) {
        await releaseSource(pick.file.path);
      }
      return;
    }
    clearSelection();
    setState(() {
      queued = files;
      kind = type;
      tab = 0;
    });
  }

  void clearSelection() {
    for (final pick in queued) {
      releaseSource(pick.file.path);
    }
    queued = [];
  }

  Future<void> choose(int index) async {
    if (index < 2) {
      await stage(await chooseFiles(index == 1), 'file');
      return;
    }
    if (index == 5) {
      await voice();
      return;
    }
    final type = ['note', 'link', 'clipboard'][index - 2];
    final body = await compose(type);
    if (body == null || body.trim().isEmpty) return;
    final data = Uint8List.fromList(const Utf8Codec().encode(body));
    if (data.length > 65536) {
      notice('Choose up to 64 KB of text');
      return;
    }
    await stage([
      (file: XFile.fromData(data, name: '$type.txt'), path: '$type.txt'),
    ], type);
  }

  @override
  Widget build(BuildContext context) {
    final w = MediaQuery.sizeOf(context).width;
    final scale = MediaQuery.textScalerOf(context).scale(14) / 14;
    final small = w < 750 || scale > 1.3;
    final destinations = [
      (Icons.swap_horiz_rounded, 'Transfer'),
      (Icons.devices_rounded, 'Devices'),
      (Icons.folder_open_rounded, 'Storage'),
    ];
    return Scaffold(
      backgroundColor: paper,
      body: SafeArea(
        child: Column(
          children: [
            Container(
              decoration: const BoxDecoration(
                color: Colors.white,
                border: Border(bottom: BorderSide(color: line)),
              ),
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 1180),
                  child: Padding(
                    padding: EdgeInsets.symmetric(
                      horizontal: small ? 18 : 34,
                      vertical: 14,
                    ),
                    child: Row(
                      children: [
                        Container(
                          width: 40,
                          height: 40,
                          decoration: BoxDecoration(
                            color: ink,
                            borderRadius: BorderRadius.circular(13),
                          ),
                          child: const Icon(
                            Icons.swap_horiz_rounded,
                            color: lime,
                            size: 31,
                          ),
                        ),
                        space,
                        Flexible(
                          flex: small ? 8 : 2,
                          child: FittedBox(
                            fit: BoxFit.scaleDown,
                            child: text('Relay', 25, ink, FontWeight.w800),
                          ),
                        ),
                        const Spacer(),
                        if (!small)
                          for (int i = 0; i < 3; i++)
                            Padding(
                              padding: const EdgeInsets.only(right: 4),
                              child: TextButton.icon(
                                style: TextButton.styleFrom(
                                  backgroundColor: tab == i
                                      ? const Color(0xffe6f3eb)
                                      : null,
                                  foregroundColor: tab == i ? green : muted,
                                ),
                                onPressed: () => setState(() => tab = i),
                                icon: Icon(destinations[i].$1, size: 19),
                                label: Text(destinations[i].$2),
                              ),
                            ),
                        if (!small) const Spacer(),
                        if (w > 930) ...[
                          const Icon(
                            Icons.computer_rounded,
                            color: muted,
                            size: 18,
                          ),
                          space,
                          Flexible(
                            child: Text(
                              s.name,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                          space,
                        ],
                        IconButton(
                          tooltip: 'Settings',
                          onPressed: s.initialized
                              ? () => guard(settings)
                              : null,
                          icon: const Icon(Icons.settings_outlined, color: ink),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
            Expanded(
              child: SingleChildScrollView(
                key: ValueKey(tab),
                padding: EdgeInsets.fromLTRB(
                  small ? 16 : 34,
                  small ? 23 : 38,
                  small ? 16 : 34,
                  32,
                ),
                child: Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 1112),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        text(
                          ['Transfer', 'Your devices', 'Storage'][tab],
                          small ? 30 : 38,
                          ink,
                          FontWeight.w800,
                        ),
                        const SizedBox(height: 6),
                        text(
                          [
                            s.ready
                                ? 'Choose what to send to ${s.link!.peerName}.'
                                : 'Pair two devices to share files, links and more.',
                            'Manage who can send to this device.',
                            'Resume or clear incomplete transfers.',
                          ][tab],
                          16,
                          muted,
                        ),
                        const SizedBox(height: 24),
                        if (tab == 0) ...[
                          if (s.ready)
                            connected()
                          else if (s.link?.host == false)
                            card(
                              Column(
                                children: [
                                  const CircularProgressIndicator(),
                                  gap,
                                  text(s.status, 18),
                                  gap,
                                  action(
                                    'Cancel',
                                    Icons.close,
                                    s.disconnect,
                                    outline: true,
                                  ),
                                ],
                              ),
                            )
                          else if (w < 910 || scale > 1.3) ...[
                            invite(),
                            gap,
                            join(),
                          ] else
                            Padding(
                              padding: EdgeInsets.zero,
                              child: Row(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Expanded(flex: 55, child: invite()),
                                  const SizedBox(width: 20),
                                  Expanded(
                                    flex: 45,
                                    child: ConstrainedBox(
                                      constraints: const BoxConstraints(
                                        minHeight: 340,
                                      ),
                                      child: join(),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          if (queued.isNotEmpty) ...[
                            gap,
                            card(
                              Wrap(
                                spacing: 12,
                                runSpacing: 12,
                                crossAxisAlignment: WrapCrossAlignment.center,
                                children: [
                                  const Icon(
                                    Icons.insert_drive_file_outlined,
                                    color: green,
                                  ),
                                  text(
                                    queued.length == 1
                                        ? queued.first.path
                                        : '${queued.length} files',
                                    16,
                                  ),
                                  action(
                                    s.ready ? 'Send now' : 'Pair to send',
                                    Icons.arrow_upward_rounded,
                                    s.ready && !s.busy
                                        ? () async {
                                            final files = queued;
                                            setState(() => queued = []);
                                            await s.send(files, kind);
                                          }
                                        : null,
                                  ),
                                  IconButton(
                                    tooltip: 'Clear selection',
                                    onPressed: () => setState(clearSelection),
                                    icon: const Icon(Icons.close),
                                  ),
                                ],
                              ),
                              padding: 15,
                            ),
                          ],
                          const SizedBox(height: 30),
                          text('Quick send', 21, ink, FontWeight.w700),
                          gap,
                          LayoutBuilder(
                            builder: (context, box) {
                              final count = box.maxWidth / scale < 205
                                  ? 1
                                  : box.maxWidth / scale > 880
                                  ? 6
                                  : box.maxWidth / scale > 460
                                  ? 3
                                  : 2;
                              return Wrap(
                                spacing: 12,
                                runSpacing: 12,
                                children: [
                                  for (int i = 0; i < 6; i++)
                                    SizedBox(
                                      width:
                                          (box.maxWidth - 12 * (count - 1)) /
                                              count -
                                          0.1,
                                      child: tile(i),
                                    ),
                                ],
                              );
                            },
                          ),
                          const SizedBox(height: 26),
                          Row(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              const Icon(
                                Icons.lock_outline,
                                size: 16,
                                color: muted,
                              ),
                              const SizedBox(width: 7),
                              Flexible(
                                child: text(
                                  'Encrypted in transit  ·  No account required',
                                  13,
                                  muted,
                                ),
                              ),
                            ],
                          ),
                        ] else if (tab == 1)
                          devices()
                        else
                          storage(),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
      bottomNavigationBar: !small
          ? null
          : NavigationBar(
              height: 70,
              selectedIndex: tab,
              onDestinationSelected: (i) => setState(() => tab = i),
              destinations: [
                for (final d in destinations)
                  NavigationDestination(icon: Icon(d.$1), label: d.$2),
              ],
            ),
    );
  }

  Widget tile(int i) {
    final item = [
      ('Files', Icons.file_copy_outlined, 0xffd9f2e7),
      ('Folder', Icons.folder_open_rounded, 0xffffedc4),
      ('Note', Icons.edit_note_rounded, 0xffe8e4ff),
      ('Link', Icons.link_rounded, 0xffdcedff),
      ('Clipboard', Icons.content_paste_rounded, 0xffffe3d8),
      ('Voice', Icons.graphic_eq_rounded, 0xfff8dff0),
    ][i];
    return Material(
      color: Colors.white,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(19),
        side: const BorderSide(color: line),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(19),
        onTap: s.busy ? null : () => guard(() => choose(i)),
        child: Padding(
          padding: const EdgeInsets.all(17),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  CircleAvatar(
                    backgroundColor: Color(item.$3),
                    foregroundColor: ink,
                    child: Icon(item.$2, size: 22),
                  ),
                  const Spacer(),
                  const Icon(Icons.north_east_rounded, size: 16, color: muted),
                ],
              ),
              gap,
              text(item.$1, 16, ink, FontWeight.w700),
            ],
          ),
        ),
      ),
    );
  }

  Widget invite() {
    if (s.server.isEmpty && !s.local && !kIsWeb) {
      return card(
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Icon(Icons.wifi_rounded, color: lime),
                space,
                Expanded(child: text(s.status, 14, lime, FontWeight.w600)),
              ],
            ),
            const SizedBox(height: 28),
            text('Share on this network', 25, Colors.white, FontWeight.w700),
            gap,
            text(
              'Create a five-minute invitation for another Relay app on the same Wi-Fi or Ethernet network.',
              15,
              const Color(0xffd2e3db),
            ),
            const SizedBox(height: 24),
            action(
              'Create Wi-Fi invite',
              Icons.qr_code_rounded,
              s.initialized ? () => guard(localInvite) : null,
              bright: true,
            ),
            gap,
            text(
              'For worldwide sharing, paste a private Relay link or add a pairing server in Settings.',
              14,
              const Color(0xffd2e3db),
            ),
          ],
        ),
        color: ink,
      );
    }
    final live = s.status == 'Ready to pair';
    final num = s.number;
    return card(
      Builder(
        builder: (context) {
          final compact =
              MediaQuery.sizeOf(context).width < 505 ||
              MediaQuery.textScalerOf(context).scale(14) > 18;
          final qr = Container(
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(16),
            ),
            child: live
                ? QrImageView(
                    data: s.url,
                    size: compact ? 120 : 156,
                    padding: EdgeInsets.zero,
                  )
                : SizedBox.square(
                    dimension: compact ? 100 : 156,
                    child: const Icon(Icons.qr_code_2, size: 78, color: muted),
                  ),
          );
          final info = Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              text('Your pairing code', 15, const Color(0xffc3d8d3)),
              const SizedBox(height: 7),
              FittedBox(
                fit: BoxFit.scaleDown,
                child: SelectableText(
                  live
                      ? '${num.substring(0, 4)} ${num.substring(4)}'
                      : '•••• ••••',
                  style: const TextStyle(
                    fontSize: 40,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 2.2,
                    color: Colors.white,
                  ),
                ),
              ),
              const SizedBox(height: 8),
              text(
                s.local
                    ? 'On Wi-Fi, scan in Relay or enter ${s.link!.server.host}/$num'
                    : 'Scan or enter this code on the other device.',
                14,
                const Color(0xffd2e3db),
              ),
            ],
          );
          return Column(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(
                    Icons.circle,
                    size: 9,
                    color: live ? lime : Colors.amber,
                  ),
                  const SizedBox(width: 9),
                  Expanded(child: text(s.status, 14, lime, FontWeight.w600)),
                  IconButton(
                    tooltip: 'New invitation',
                    onPressed: s.initialized ? s.host : null,
                    icon: const Icon(
                      Icons.refresh_rounded,
                      color: Colors.white,
                      size: 21,
                    ),
                  ),
                ],
              ),
              gap,
              if (compact)
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    info,
                    gap,
                    Center(child: qr),
                  ],
                )
              else
                Row(
                  children: [
                    Expanded(child: info),
                    space,
                    qr,
                  ],
                ),
              const SizedBox(height: 22),
              if (live)
                Wrap(
                  spacing: 10,
                  runSpacing: 9,
                  children: [
                    action(
                      'Copy link',
                      Icons.link,
                      () => guard(() => copy(s.url)),
                      bright: true,
                    ),
                    TextButton.icon(
                      style: TextButton.styleFrom(
                        foregroundColor: Colors.white,
                      ),
                      onPressed: () => guard(() => copy(num)),
                      icon: const Icon(Icons.copy, size: 18),
                      label: const Text('Copy code'),
                    ),
                  ],
                )
              else
                action(
                  s.local
                      ? 'Stop Wi-Fi invite'
                      : s.server.isEmpty
                      ? 'Settings'
                      : 'Try again',
                  Icons.settings_outlined,
                  s.initialized
                      ? () => s.server.isEmpty && !s.local
                            ? guard(settings)
                            : s.host()
                      : null,
                  bright: true,
                ),
            ],
          );
        },
      ),
      color: ink,
      padding: 24,
    );
  }

  Widget join() => card(
    Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        text('Join a device', 22, ink, FontWeight.w700),
        const SizedBox(height: 7),
        text('Use the code or link from the other screen.', 14, muted),
        gap,
        TextField(
          controller: input,
          autocorrect: false,
          onSubmitted: (_) => joinCode(),
          decoration: const InputDecoration(
            hintText: '8-digit code or link',
            prefixIcon: Icon(Icons.tag_rounded),
            filled: true,
            fillColor: paper,
          ),
        ),
        gap,
        Row(
          children: [
            Expanded(
              child: action(
                'Connect',
                Icons.arrow_forward_rounded,
                s.initialized ? joinCode : null,
              ),
            ),
            if (android || kIsWeb) ...[
              space,
              IconButton.outlined(
                tooltip: 'Scan QR code',
                onPressed: () => guard(scan),
                icon: const Icon(Icons.qr_code_scanner),
              ),
            ],
          ],
        ),
        const Divider(height: 36, color: line),
        if (!kIsWeb && (s.server.isEmpty || s.local))
          TextButton.icon(
            icon: const Icon(Icons.radar_rounded),
            label: Text(s.looking ? 'Searching…' : 'Find devices on Wi-Fi'),
            onPressed: s.looking ? null : s.searchLocal,
          ),
        if (!kIsWeb && s.server.isNotEmpty && !s.local)
          TextButton.icon(
            icon: const Icon(Icons.wifi),
            label: const Text('Create Wi-Fi invite'),
            onPressed: () => guard(localInvite),
          ),
        if (!s.discover)
          TextButton.icon(
            onPressed: s.initialized ? () => guard(settings) : null,
            icon: const Icon(Icons.radar_rounded),
            label: const Text('Enable nearby discovery'),
          )
        else if (s.nearby.isEmpty && s.server.isNotEmpty && !s.local)
          text('Looking for nearby devices…', 14, muted),
        if (s.nearby.isNotEmpty)
          Wrap(
            spacing: 6,
            children: [
              for (final n in s.nearby)
                ActionChip(label: Text(n), onPressed: () => s.connect(n)),
            ],
          ),
      ],
    ),
  );
  void joinCode() {
    if (!s.initialized) return;
    s.connect(input.text);
    input.clear();
  }

  Widget connected() => card(
    Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Wrap(
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: 14,
          runSpacing: 10,
          children: [
            const CircleAvatar(
              backgroundColor: lime,
              foregroundColor: ink,
              child: Icon(Icons.devices_rounded),
            ),
            text(s.link!.peerName, 21, Colors.white, FontWeight.w700),
            text(s.status, 14, lime),
            TextButton(
              style: TextButton.styleFrom(foregroundColor: Colors.white),
              onPressed: () => manage(s.link!.peerId, s.link!.peerName),
              child: Text(s.trust == null ? 'Remember device' : 'Permissions'),
            ),
            TextButton(
              style: TextButton.styleFrom(foregroundColor: Colors.white),
              onPressed: s.disconnect,
              child: const Text('Disconnect'),
            ),
          ],
        ),
        if (s.working) ...[
          gap,
          text(s.label, 16, Colors.white),
          gap,
          LinearProgressIndicator(
            color: lime,
            value: s.total > 0 ? s.bytes / s.total : null,
          ),
          gap,
          Wrap(
            spacing: 12,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              text(
                '${sizeLabel(s.bytes)} / ${sizeLabel(s.total)}',
                14,
                Colors.white,
              ),
              if (s.total > 0)
                action(
                  s.paused ? 'Resume' : 'Pause',
                  s.paused ? Icons.play_arrow : Icons.pause,
                  () => guard(s.pause),
                  bright: true,
                ),
              TextButton(
                onPressed: s.disconnect,
                child: text('Cancel', 14, Colors.white),
              ),
            ],
          ),
        ],
        if (s.downloads.isNotEmpty)
          TextButton(
            onPressed: () => setState(() => tab = 2),
            child: text('Download again in Storage', 14, lime),
          ),
        if (s.lastResult.isNotEmpty) ...[
          gap,
          SelectableText(
            'Verified · ${s.lastResult}',
            style: const TextStyle(color: Colors.white),
          ),
        ],
      ],
    ),
    color: ink,
  );
  Widget devices() => Column(
    children: [
      if (!s.ready && s.trusted.isEmpty)
        card(
          Column(
            children: [
              const Icon(Icons.devices_other, size: 42, color: green),
              gap,
              text('No saved devices', 18),
              gap,
              text(
                'Pair a device and choose Remember device to manage its permissions here.',
                14,
                muted,
              ),
            ],
          ),
        ),
      if (s.ready && !s.trusted.containsKey(s.link!.peerId))
        ListTile(
          title: Text(s.link!.peerName),
          subtitle: const Text('Connected'),
          trailing: const Icon(Icons.chevron_right),
          onTap: () => manage(s.link!.peerId, s.link!.peerName),
        ),
      for (final e in s.trusted.entries)
        ListTile(
          leading: Icon(e.value.blocked ? Icons.block : Icons.devices),
          title: Text(e.value.name),
          subtitle: Text(
            e.value.blocked
                ? 'Blocked'
                : e.value.files
                ? 'Auto-accept files'
                : 'Ask before receiving',
          ),
          trailing: s.availablePeers.containsKey(e.key)
              ? TextButton(
                  onPressed: () {
                    s.connect(s.availablePeers[e.key]!, expected: e.key);
                    setState(() => tab = 0);
                  },
                  child: const Text('Reconnect'),
                )
              : const Icon(Icons.chevron_right),
          onTap: () => manage(e.key, e.value.name),
        ),
    ],
  );
  Widget storage() => Column(
    children: [
      card(
        Row(
          children: [
            const Icon(Icons.history, color: green),
            space,
            Expanded(
              child: text('Keep unfinished transfers for ${s.days} days'),
            ),
            IconButton(
              tooltip: 'Change retention',
              onPressed: () => guard(settings),
              icon: const Icon(Icons.tune),
            ),
          ],
        ),
      ),
      gap,
      if (s.downloads.isNotEmpty) ...[
        text('Verified downloads', 18, ink, FontWeight.bold),
        gap,
        text(
          'Save again before closing this tab. Dismiss removes only the temporary copy.',
          14,
          muted,
        ),
        for (final d in s.downloads.entries)
          ListTile(
            title: Text(d.value),
            trailing: Wrap(
              children: [
                IconButton(
                  tooltip: 'Download again',
                  icon: const Icon(Icons.download),
                  onPressed: () => guard(() => s.download(d.key, false)),
                ),
                IconButton(
                  tooltip: 'Dismiss',
                  icon: const Icon(Icons.close),
                  onPressed: () => guard(() => s.download(d.key, true)),
                ),
              ],
            ),
          ),
        gap,
      ],
      if (s.saved.isEmpty) text('No incomplete transfers', 16, muted),
      for (final e in s.saved.entries)
        ListTile(
          title: Text(e.value['path']),
          subtitle: Text(
            '${sizeLabel(e.value['bytes'])} of ${sizeLabel(e.value['size'])} · ${e.value['device']}\nExpires ${DateTime.fromMillisecondsSinceEpoch(e.value['changed']).add(Duration(days: s.days)).toString().split(".").first}',
          ),
          trailing: IconButton(
            tooltip: 'Delete partial file',
            onPressed: s.busy ? null : () => s.remove(e.key),
            icon: const Icon(Icons.delete_outline),
          ),
          onTap: () {
            setState(() => tab = 0);
            notice(
              'Reconnect to the same sender and offer the original file to resume.',
            );
          },
        ),
    ],
  );
}
