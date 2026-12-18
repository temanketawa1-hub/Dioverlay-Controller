import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:image_picker/image_picker.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:xml/xml.dart';

void main() => runApp(const DioRemoteApp());

const bg = Color(0xFF0D1015);
const panel = Color(0xFF171C25);
const blue = Color(0xFF268BFF);
const green = Color(0xFF25C77A);
const red = Color(0xFFFF4658);

class DioRemoteApp extends StatelessWidget {
  const DioRemoteApp({super.key});
  @override
  Widget build(BuildContext context) => MaterialApp(
        title: 'DioRemote',
        debugShowCheckedModeBanner: false,
        theme: ThemeData.dark().copyWith(
          scaffoldBackgroundColor: bg,
          colorScheme: ColorScheme.fromSeed(seedColor: blue, brightness: Brightness.dark),
          useMaterial3: true,
        ),
        home: const RemoteHome(),
      );
}

// ---------- Data ----------

/// Aksi vMix yang didukung tombol. [needsInput] = perlu nomor input.
class Act {
  final String fn, label, short, color;
  final bool needsInput;
  final IconData icon;
  const Act(this.fn, this.label, this.short, this.color, this.needsInput, this.icon);
}

const kActions = <Act>[
  Act('PreviewInput', 'Preview input (PVW)', 'PVW', '1E3A5F', true, Icons.videocam),
  Act('QuickPlay', 'Quick play input', 'QPLAY', '1E3A5F', true, Icons.play_arrow),
  Act('Cut', 'Cut', 'CUT', '0E4D3A', false, Icons.content_cut),
  Act('Fade', 'Fade', 'FADE', '263A5C', false, Icons.blur_on),
  Act('FadeToBlack', 'Fade to black', 'FTB', '37474F', false, Icons.nights_stay),
  Act('Merge', 'Merge', 'MERGE', '263A5C', false, Icons.merge_type),
  Act('PlayInput', 'Play input (video)', 'PLAY', '4A1F6B', true, Icons.play_arrow),
  Act('PauseInput', 'Pause input (video)', 'PAUSE', '4A1F6B', true, Icons.pause),
  Act('OverlayInput1In', 'Overlay 1 masuk', 'OVL1 IN', '6B4E00', true, Icons.layers),
  Act('OverlayInput1Out', 'Overlay 1 keluar', 'OVL1 OUT', '6B4E00', false, Icons.layers_clear),
  Act('StartRecording', 'Mulai rekam', 'REC', '5A1E1E', false, Icons.fiber_manual_record),
  Act('StopRecording', 'Stop rekam', 'STOP REC', '37474F', false, Icons.stop),
  Act('StartStreaming', 'Mulai stream', 'STREAM', '5A1E1E', false, Icons.cell_tower),
  Act('StopStreaming', 'Stop stream', 'STOP STREAM', '37474F', false, Icons.stop_circle),
];

/// Tombol fungsi yang otomatis dibuat saat app dibuka / connect.
const kAutoFns = [
  'Cut', 'Fade', 'FadeToBlack', 'Merge',
  'StartRecording', 'StopRecording', 'StartStreaming', 'StopStreaming',
];

const kColors = ['1E3A5F', '0E4D3A', '5A1E1E', '4A1F6B', '6B4E00', '37474F', '00595C', '7A2E00'];

Act actOf(String fn) => kActions.firstWhere(
      (a) => a.fn == fn,
      orElse: () => const Act('', '', '', '37474F', false, Icons.touch_app),
    );

String colorForType(String t) {
  final s = t.toLowerCase();
  if (s.contains('camera')) return '1E3A5F';
  if (s.contains('capture')) return '00595C';
  if (s.contains('video')) return '4A1F6B';
  if (s.contains('audio')) return '0E4D3A';
  if (s.contains('image') || s.contains('photo')) return '37474F';
  if (s.contains('title') || s.contains('gt') || s.contains('xaml')) return '6B4E00';
  return '263238';
}

String _newId() => DateTime.now().microsecondsSinceEpoch.toString();

class RemoteButton {
  String id, key, title, action, input, color, image;
  Uint8List? _bytes;
  String _bytesFor = '';

  RemoteButton({
    required this.id,
    this.key = '',
    required this.title,
    required this.action,
    this.input = '',
    required this.color,
    this.image = '',
  });

  /// Foto tombol (base64 JPEG) yang sudah di-decode, di-cache.
  Uint8List? get bytes {
    if (image.isEmpty) return null;
    if (_bytes == null || _bytesFor != image) {
      try {
        _bytes = base64Decode(image);
      } catch (_) {
        _bytes = null;
      }
      _bytesFor = image;
    }
    return _bytes;
  }

  RemoteButton copy() => RemoteButton.fromJson(toJson());

  Map<String, dynamic> toJson() => {
        'id': id,
        'key': key,
        'title': title,
        'action': action,
        'input': input,
        'color': color,
        'image': image,
      };

  factory RemoteButton.fromJson(Map<String, dynamic> j) => RemoteButton(
        id: (j['id'] ?? _newId()).toString(),
        key: (j['key'] ?? '').toString(),
        title: (j['title'] ?? 'TOMBOL').toString(),
        action: (j['action'] ?? 'Cut').toString(),
        input: (j['input'] ?? '').toString(),
        color: (j['color'] ?? '263238').toString(),
        image: (j['image'] ?? '').toString(),
      );
}

class VInput {
  final String number, title, type;
  const VInput(this.number, this.title, this.type);
}

class EditResult {
  final RemoteButton? button;
  final bool remove;
  const EditResult({this.button, this.remove = false});
}

Color parseColor(String s) {
  try {
    return Color(int.parse('FF$s', radix: 16));
  } catch (_) {
    return panel;
  }
}

String? _firstText(XmlDocument doc, String tag) {
  final elements = doc.findAllElements(tag);
  return elements.isEmpty ? null : elements.first.innerText.trim();
}

// ---------- Home ----------

class RemoteHome extends StatefulWidget {
  const RemoteHome({super.key});
  @override
  State<RemoteHome> createState() => _RemoteHomeState();
}

class _RemoteHomeState extends State<RemoteHome> {
  final ipCtrl = TextEditingController(text: '192.168.1.100');
  final portCtrl = TextEditingController(text: '8088');
  final client = http.Client();
  final buttons = <RemoteButton>[];
  final hidden = <String>{};
  List<VInput> vInputs = [];
  Timer? poller;
  bool connected = false, busy = false;
  String error = '';
  String preview = '', program = '';

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    poller?.cancel();
    client.close();
    ipCtrl.dispose();
    portCtrl.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final p = await SharedPreferences.getInstance();
    ipCtrl.text = p.getString('vmixIp') ?? ipCtrl.text;
    portCtrl.text = p.getString('vmixPort') ?? portCtrl.text;
    final raw = p.getString('buttons');
    if (raw != null) {
      try {
        buttons.addAll((jsonDecode(raw) as List)
            .map((e) => RemoteButton.fromJson(Map<String, dynamic>.from(e as Map))));
      } catch (_) {}
    }
    hidden.addAll(p.getStringList('hidden') ?? []);
    _ensureAuto(save: true);
    if (mounted) setState(() {});
    if (p.getString('vmixIp') != null) await connect();
  }

  Future<void> _save() async {
    final p = await SharedPreferences.getInstance();
    await p.setString('buttons', jsonEncode(buttons.map((b) => b.toJson()).toList()));
    await p.setStringList('hidden', hidden.toList());
  }

  /// Buat tombol otomatis: satu per input vMix + tombol fungsi standar.
  /// Tombol yang sudah pernah dihapus user tidak dibuat ulang.
  void _ensureAuto({bool save = false}) {
    var added = false;
    for (final v in vInputs) {
      final k = 'in:${v.number}';
      if (hidden.contains(k) || buttons.any((b) => b.key == k)) continue;
      buttons.add(RemoteButton(
        id: _newId(),
        key: k,
        title: v.title.isEmpty ? 'INPUT ${v.number}' : v.title,
        action: 'PreviewInput',
        input: v.number,
        color: colorForType(v.type),
      ));
      added = true;
    }
    for (final fn in kAutoFns) {
      final k = 'fn:$fn';
      if (hidden.contains(k) || buttons.any((b) => b.key == k)) continue;
      final a = actOf(fn);
      buttons.add(RemoteButton(id: _newId(), key: k, title: a.short, action: fn, color: a.color));
      added = true;
    }
    if (added || save) _save();
  }

  String get base => 'http://${ipCtrl.text.trim()}:${portCtrl.text.trim()}';

  Future<String> _get(String path) async {
    final r = await client.get(Uri.parse('$base$path')).timeout(const Duration(seconds: 5));
    if (r.statusCode != 200) throw Exception('HTTP ${r.statusCode}');
    return r.body;
  }

  /// Ambil status vMix (preview, program, daftar input) lalu sinkronkan tombol.
  Future<void> _poll() async {
    final doc = XmlDocument.parse(await _get('/api/'));
    final list = <VInput>[];
    for (final el in doc.findAllElements('input')) {
      final n = el.getAttribute('number') ?? '';
      if (n.isEmpty) continue;
      list.add(VInput(n, el.getAttribute('title') ?? '', el.getAttribute('type') ?? ''));
    }
    if (!mounted) return;
    setState(() {
      connected = true;
      error = '';
      vInputs = list;
      preview = _firstText(doc, 'preview') ?? '';
      program = _firstText(doc, 'active') ?? '';
      _ensureAuto();
    });
  }

  Future<void> connect() async {
    setState(() => busy = true);
    final sp = await SharedPreferences.getInstance();
    await sp.setString('vmixIp', ipCtrl.text.trim());
    await sp.setString('vmixPort', portCtrl.text.trim());
    try {
      await _poll();
      poller?.cancel();
      poller = Timer.periodic(const Duration(seconds: 2), (_) => _tick());
    } catch (e) {
      if (mounted) {
        setState(() {
          connected = false;
          error = 'Gagal menghubungi $base.\nCek IP PC, port, dan koneksi (Wi-Fi atau USB tethering).\n$e';
        });
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> _tick() async {
    try {
      await _poll();
    } catch (_) {
      if (mounted) setState(() => connected = false);
    }
  }

  Future<void> runAction(RemoteButton b) async {
    if (b.action.isEmpty) return;
    HapticFeedback.lightImpact();
    try {
      final q = <String, String>{'Function': b.action};
      if (b.input.isNotEmpty) q['Input'] = b.input;
      await _get('/api/?${Uri(queryParameters: q).query}');
      _tick();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text('Gagal kirim ${b.title}: $e')));
      }
    }
  }

  Future<void> editButton([RemoteButton? old]) async {
    final res = await showModalBottomSheet<EditResult>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: panel,
      shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
      builder: (_) => _EditorSheet(initial: old, inputs: vInputs),
    );
    if (res == null) return;
    if (res.remove && old != null) {
      setState(() => buttons.removeWhere((b) => b.id == old.id));
      if (old.key.isNotEmpty) hidden.add(old.key);
      _save();
      return;
    }
    final b = res.button;
    if (b == null) return;
    setState(() {
      final i = buttons.indexWhere((x) => x.id == b.id);
      if (i >= 0) {
        buttons[i] = b;
      } else {
        buttons.add(b);
      }
    });
    _save();
  }

  Future<void> resetButtons() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: panel,
        title: const Text('Atur ulang tombol?'),
        content: const Text(
            'Semua tombol dihapus, lalu dibuat ulang dari input vMix yang terhubung dan tombol fungsi standar.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Batal')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Atur ulang')),
        ],
      ),
    );
    if (ok != true) return;
    setState(() {
      buttons.clear();
      hidden.clear();
      _ensureAuto();
    });
    _save();
  }

  Future<void> connectionDialog() async {
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: panel,
        title: const Text('Koneksi vMix'),
        content: Column(mainAxisSize: MainAxisSize.min, children: [
          TextField(
              controller: ipCtrl,
              decoration: const InputDecoration(labelText: 'IP PC vMix')),
          TextField(
              controller: portCtrl,
              keyboardType: TextInputType.number,
              decoration: const InputDecoration(labelText: 'Port API', hintText: '8088')),
          const SizedBox(height: 8),
          const Text(
            'Wi-Fi/LAN atau USB tethering. Untuk USB tethering, pakai IP adapter tethering di ipconfig PC.',
            style: TextStyle(fontSize: 11, color: Colors.white60),
          ),
        ]),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Tutup')),
          FilledButton(
            onPressed: () {
              Navigator.pop(ctx);
              connect();
            },
            child: const Text('Hubungkan'),
          ),
        ],
      ),
    );
  }

  String _nameOf(String num) {
    if (num.isEmpty) return '—';
    for (final v in vInputs) {
      if (v.number == num && v.title.isNotEmpty) return v.title;
    }
    return 'Input $num';
  }

  Color? _tally(RemoteButton b) {
    if (!connected || b.action != 'PreviewInput' || b.input.isEmpty) return null;
    if (b.input == program) return red;
    if (b.input == preview) return green;
    return null;
  }

  Widget monitor(String label, String num, Color c) => Container(
        padding: const EdgeInsets.all(10),
        decoration: BoxDecoration(
          color: panel,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: c.withOpacity(0.7), width: 1.5),
        ),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(label,
              style: TextStyle(color: c, fontWeight: FontWeight.w800, fontSize: 11, letterSpacing: 1)),
          const SizedBox(height: 4),
          Text(_nameOf(num),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 16)),
          Text(num.isEmpty ? '' : '#$num',
              style: const TextStyle(fontSize: 11, color: Colors.white54)),
        ]),
      );

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(
          backgroundColor: bg,
          title: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              const Text('DioRemote', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 18)),
              Row(children: [
                Container(
                  width: 7,
                  height: 7,
                  decoration: BoxDecoration(
                      color: connected ? green : Colors.orange, shape: BoxShape.circle),
                ),
                const SizedBox(width: 6),
                Text(
                  connected ? 'Terhubung · ${ipCtrl.text.trim()}' : 'Tidak terhubung',
                  style: const TextStyle(fontSize: 11, color: Colors.white60),
                ),
              ]),
            ],
          ),
          actions: [
            IconButton(
                tooltip: 'Sinkron input vMix',
                onPressed: connect,
                icon: const Icon(Icons.sync)),
            IconButton(
                tooltip: 'Koneksi',
                onPressed: connectionDialog,
                icon: const Icon(Icons.settings_ethernet)),
            PopupMenuButton<String>(
              onSelected: (v) {
                if (v == 'reset') resetButtons();
              },
              itemBuilder: (_) => [
                PopupMenuItem<String>(value: 'reset', child: Text('Atur ulang tombol')),
              ],
            ),
          ],
        ),
        body: SafeArea(
          child: Column(children: [
            SizedBox(
                height: 3,
                child: busy ? const LinearProgressIndicator(minHeight: 3) : null),
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
              child: Row(children: [
                Expanded(child: monitor('PREVIEW', preview, green)),
                const SizedBox(width: 8),
                Expanded(child: monitor('PROGRAM', program, red)),
              ]),
            ),
            if (error.isNotEmpty && !connected)
              Container(
                margin: const EdgeInsets.fromLTRB(12, 0, 12, 8),
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                    color: const Color(0x33FF9800), borderRadius: BorderRadius.circular(10)),
                child: Text(error, style: const TextStyle(fontSize: 12)),
              ),
            Expanded(
              child: buttons.isEmpty
                  ? const Center(child: Text('Belum ada tombol'))
                  : GridView.builder(
                      padding: const EdgeInsets.fromLTRB(12, 4, 12, 96),
                      gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
                        maxCrossAxisExtent: 128,
                        mainAxisSpacing: 10,
                        crossAxisSpacing: 10,
                        childAspectRatio: 1,
                      ),
                      itemCount: buttons.length,
                      itemBuilder: (ctx, i) {
                        final b = buttons[i];
                        return ShortcutTile(
                          button: b,
                          tally: _tally(b),
                          onTap: () => runAction(b),
                          onLong: () => editButton(b),
                        );
                      },
                    ),
            ),
          ]),
        ),
        floatingActionButton: FloatingActionButton.extended(
          onPressed: () => editButton(),
          icon: const Icon(Icons.add),
          label: const Text('Tombol baru'),
        ),
      );
}

// ---------- Tile (gaya Stream Deck) ----------

class ShortcutTile extends StatelessWidget {
  final RemoteButton button;
  final Color? tally;
  final VoidCallback onTap, onLong;
  const ShortcutTile({
    super.key,
    required this.button,
    this.tally,
    required this.onTap,
    required this.onLong,
  });

  @override
  Widget build(BuildContext context) {
    final base = parseColor(button.color);
    final img = button.bytes;
    final act = actOf(button.action);
    final isInput = button.action == 'PreviewInput' && button.input.isNotEmpty;
    return Container(
      foregroundDecoration: BoxDecoration(
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: tally ?? Colors.white12,
          width: tally == null ? 1 : 3,
        ),
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(14),
        child: Material(
          color: base,
          child: InkWell(
            onTap: onTap,
            onLongPress: onLong,
            child: Stack(fit: StackFit.expand, children: [
              if (img != null)
                Image.memory(img, fit: BoxFit.cover, gaplessPlayback: true),
              if (img != null)
                const DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: [Colors.transparent, Color(0xCC000000)],
                      stops: [0.45, 1],
                    ),
                  ),
                ),
              if (img == null)
                Center(
                  child: isInput
                      ? Text(button.input,
                          style: TextStyle(
                              fontSize: 34,
                              fontWeight: FontWeight.w900,
                              color: Colors.white.withOpacity(0.35)))
                      : Icon(act.icon, size: 30, color: Colors.white70),
                ),
              Positioned(
                left: 8,
                right: 8,
                bottom: 6,
                child: Text(
                  button.title,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w800,
                    height: 1.1,
                    shadows: [Shadow(blurRadius: 4, color: Colors.black)],
                  ),
                ),
              ),
              if (tally != null)
                Positioned(
                  top: 6,
                  left: 6,
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 2),
                    decoration: BoxDecoration(
                        color: tally, borderRadius: BorderRadius.circular(4)),
                    child: Text(
                      tally == red ? 'PGM' : 'PVW',
                      style: const TextStyle(
                          fontSize: 9, fontWeight: FontWeight.w900, color: Colors.white),
                    ),
                  ),
                ),
            ]),
          ),
        ),
      ),
    );
  }
}

// ---------- Editor ----------

class _EditorSheet extends StatefulWidget {
  final RemoteButton? initial;
  final List<VInput> inputs;
  const _EditorSheet({required this.initial, required this.inputs});
  @override
  State<_EditorSheet> createState() => _EditorSheetState();
}

class _EditorSheetState extends State<_EditorSheet> {
  late RemoteButton d;
  late TextEditingController nameCtrl, inCtrl;

  @override
  void initState() {
    super.initState();
    d = widget.initial?.copy() ??
        RemoteButton(id: _newId(), title: '', action: 'Cut', color: '0E4D3A');
    nameCtrl = TextEditingController(text: d.title);
    inCtrl = TextEditingController(text: d.input);
  }

  @override
  void dispose() {
    nameCtrl.dispose();
    inCtrl.dispose();
    super.dispose();
  }

  Future<void> _pickPhoto() async {
    try {
      final x = await ImagePicker().pickImage(
        source: ImageSource.gallery,
        maxWidth: 320,
        maxHeight: 320,
        imageQuality: 85,
      );
      if (x == null) return;
      final bytes = await x.readAsBytes();
      if (!mounted) return;
      setState(() => d.image = base64Encode(bytes));
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('Gagal memilih foto: $e')));
      }
    }
  }

  void _save() {
    final act = actOf(d.action);
    final t = nameCtrl.text.trim();
    d.title = t.isNotEmpty ? t : (act.short.isNotEmpty ? act.short : 'TOMBOL');
    d.input = act.needsInput ? inCtrl.text.trim() : '';
    Navigator.pop(context, EditResult(button: d));
  }

  @override
  Widget build(BuildContext context) {
    final act = actOf(d.action);
    final isNew = widget.initial == null;
    final items = [...kActions];
    if (d.action.isNotEmpty && !kActions.any((a) => a.fn == d.action)) {
      items.add(Act(d.action, d.action, d.action, '263238', false, Icons.touch_app));
    }
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.of(context).viewInsets.bottom),
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Center(
              child: Container(
                width: 36,
                height: 4,
                decoration: BoxDecoration(
                    color: Colors.white24, borderRadius: BorderRadius.circular(2)),
              ),
            ),
            const SizedBox(height: 12),
            Center(
              child: SizedBox(
                width: 120,
                height: 120,
                child: ShortcutTile(
                    button: d, tally: null, onTap: () {}, onLong: () {}),
              ),
            ),
            const SizedBox(height: 14),
            TextField(
              controller: nameCtrl,
              decoration: const InputDecoration(labelText: 'Nama tombol'),
              onChanged: (v) => setState(() => d.title = v),
            ),
            const SizedBox(height: 10),
            DropdownButtonFormField<String>(
              value: d.action,
              isExpanded: true,
              decoration: const InputDecoration(labelText: 'Aksi vMix'),
              items: items
                  .map((a) => DropdownMenuItem<String>(
                        value: a.fn,
                        child: Text(a.label, overflow: TextOverflow.ellipsis),
                      ))
                  .toList(),
              onChanged: (v) {
                if (v == null) return;
                setState(() => d.action = v);
              },
            ),
            if (act.needsInput) ...[
              const SizedBox(height: 10),
              TextField(
                controller: inCtrl,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(labelText: 'Nomor input vMix'),
                onChanged: (v) => setState(() => d.input = v.trim()),
              ),
              if (widget.inputs.isNotEmpty) ...[
                const SizedBox(height: 8),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: widget.inputs
                      .map((v) => ActionChip(
                            label: Text('${v.number} ${v.title}',
                                overflow: TextOverflow.ellipsis),
                            onPressed: () => setState(() {
                              d.input = v.number;
                              inCtrl.text = v.number;
                            }),
                          ))
                      .toList(),
                ),
              ],
            ],
            const SizedBox(height: 14),
            const Text('Warna', style: TextStyle(fontSize: 12, color: Colors.white60)),
            const SizedBox(height: 6),
            Wrap(
              spacing: 10,
              runSpacing: 8,
              children: kColors
                  .map((c) => GestureDetector(
                        onTap: () => setState(() => d.color = c),
                        child: Container(
                          width: 34,
                          height: 34,
                          decoration: BoxDecoration(
                            color: parseColor(c),
                            shape: BoxShape.circle,
                            border: Border.all(
                              color: d.color == c ? Colors.white : Colors.white24,
                              width: d.color == c ? 3 : 1,
                            ),
                          ),
                        ),
                      ))
                  .toList(),
            ),
            const SizedBox(height: 14),
            const Text('Foto tombol', style: TextStyle(fontSize: 12, color: Colors.white60)),
            const SizedBox(height: 6),
            Row(children: [
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: _pickPhoto,
                  icon: const Icon(Icons.photo_library),
                  label: Text(d.image.isEmpty ? 'Pilih foto' : 'Ganti foto'),
                ),
              ),
              if (d.image.isNotEmpty) ...[
                const SizedBox(width: 8),
                IconButton(
                  tooltip: 'Hapus foto',
                  onPressed: () => setState(() => d.image = ''),
                  icon: const Icon(Icons.delete_outline),
                ),
              ],
            ]),
            const SizedBox(height: 18),
            Row(children: [
              if (!isNew)
                TextButton(
                  onPressed: () =>
                      Navigator.pop(context, const EditResult(remove: true)),
                  child: const Text('Hapus', style: TextStyle(color: red)),
                ),
              const Spacer(),
              TextButton(onPressed: () => Navigator.pop(context), child: const Text('Batal')),
              const SizedBox(width: 8),
              FilledButton(onPressed: _save, child: const Text('Simpan')),
            ]),
          ],
        ),
      ),
    );
  }
}
