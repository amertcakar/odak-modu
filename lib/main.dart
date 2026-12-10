import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' show FontFeature;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

const ch = MethodChannel('odak/native');

const kBg = Color(0xFF0E1012);
const kP1 = Color(0xFF16181C);
const kP2 = Color(0xFF262A30);
const kTx = Color(0xFFF1EFE9);
const kMu = Color(0xFF9AA0A8);
const kAcc = Color(0xFFFF5A36);
const kTl = Color(0xFF0F9D8A);
const kTlLight = Color(0xFF86E8DA);

Future<T?> nat<T>(String m, [dynamic a]) async {
  try {
    return await ch.invokeMethod<T>(m, a);
  } catch (_) {
    return null;
  }
}

String fmt(dynamic ms) {
  final num v = (ms is num) ? ms : 0;
  final int s = math.max(0, (v / 1000).ceil());
  final h = s ~/ 3600, m = s % 3600 ~/ 60, x = s % 60;
  String p(int n) => n.toString().padLeft(2, '0');
  return h > 0 ? '$h:${p(m)}:${p(x)}' : '$m:${p(x)}';
}

String hm(int m) => m >= 60 ? '${m ~/ 60} sa${m % 60 > 0 ? ' ${m % 60} dk' : ''}' : '$m dk';

int asInt(dynamic v, [int d = 0]) {
  if (v is int) return v;
  if (v is num && v.isFinite) return v.toInt();
  if (v is String) return int.tryParse(v) ?? d;
  return d;
}

List<String> strList(dynamic v) => v is List ? v.where((e) => e != null).map((e) => '$e').toList() : <String>[];
Map<String, dynamic> strMap(dynamic v) =>
    v is Map ? v.map((k, val) => MapEntry('$k', val)) : <String, dynamic>{};
String str(dynamic v) => v == null ? '' : '$v';

void main() => runApp(const OdakApp());

class OdakApp extends StatelessWidget {
  const OdakApp({super.key});
  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      title: 'Odak modu',
      theme: ThemeData(
        useMaterial3: true,
        brightness: Brightness.dark,
        scaffoldBackgroundColor: kP1,
        colorScheme: const ColorScheme.dark(primary: kAcc, secondary: kTl, surface: kP1),
        appBarTheme: const AppBarTheme(backgroundColor: kP1, foregroundColor: kTx, elevation: 0),
        chipTheme: const ChipThemeData(backgroundColor: kBg, selectedColor: kTx, side: BorderSide(color: kP2)),
      ),
      // Çok büyük yazı boyunda ekranlar taşmasın: en fazla 1.3x
      builder: (context, child) => MediaQuery.withClampedTextScaling(maxScaleFactor: 1.3, child: child ?? const SizedBox()),
      home: const Root(),
    );
  }
}

class AppInfo {
  final String pkg, label;
  final Uint8List? icon;
  final bool phone;
  AppInfo(this.pkg, this.label, this.icon, this.phone);
}

class Root extends StatefulWidget {
  const Root({super.key});
  @override
  State<Root> createState() => _RootState();
}

class _RootState extends State<Root> with WidgetsBindingObserver {
  final st = ValueNotifier<Map>({});
  final apps = ValueNotifier<List<AppInfo>>([]);
  Map perms = {};
  Timer? timer;
  Map<String, dynamic> cfg = {
    'mode': 'full',
    'dur': 50,
    'breaks': true,
    'every': 25,
    'blen': 5,
    'calls': true,
    'lockHome': true,
    'sel': <String>[],
    'allow': <String, dynamic>{},
  };

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _load();
    timer = Timer.periodic(const Duration(seconds: 1), (_) => _poll());
  }

  @override
  void dispose() {
    timer?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState s) {
    if (s == AppLifecycleState.resumed) {
      _poll();
      _perms();
    }
  }

  Future<void> _load() async {
    final raw = await nat<dynamic>('loadCfg');
    if (raw is String) {
      try {
        cfg.addAll(Map<String, dynamic>.from(jsonDecode(raw) as Map));
      } catch (_) {}
    }
    cfg['sel'] = strList(cfg['sel']).toSet().toList();
    cfg['allow'] = strMap(cfg['allow']);
    cfg['dur'] = asInt(cfg['dur'], 50).clamp(10, 240);
    cfg['every'] = asInt(cfg['every'], 25).clamp(5, 120);
    cfg['blen'] = asInt(cfg['blen'], 5).clamp(1, 30);
    if (cfg['mode'] != 'notif') cfg['mode'] = 'full';
    for (final k in ['breaks', 'calls', 'lockHome']) {
      if (cfg[k] is! bool) cfg[k] = true;
    }
    await _perms();
    await _poll();
    final lr = await nat<dynamic>('apps');
    final l = lr is List ? lr : const [];
    final out = <AppInfo>[];
    for (final e in l) {
      if (e is! Map) continue;
      final pkg = str(e['pkg']);
      if (pkg.isEmpty) continue;
      final icon = e['icon'];
      out.add(AppInfo(pkg, str(e['label']).isEmpty ? pkg : str(e['label']), icon is Uint8List ? icon : null, e['phone'] == true));
    }
    apps.value = out;
    if (mounted) setState(() {});
  }

  Future<void> _perms() async {
    final p = await nat<dynamic>('perms');
    if (p is Map && mounted) {
      final Map m = p;
      setState(() => perms = m);
    }
  }

  Future<void> _poll() async {
    final raw = await nat<dynamic>('state');
    if (raw is! Map) return;
    final Map s = raw;
    final was = st.value['active'] == true;
    st.value = s;
    if (mounted && was != (s['active'] == true)) setState(() {});
  }

  void _save() {
    nat('saveCfg', jsonEncode(cfg));
    setState(() {});
  }

  String _label(String pkg) {
    for (final a in apps.value) {
      if (a.pkg == pkg) return a.label;
    }
    return pkg;
  }

  void _push(Widget w) => Navigator.of(context).push(MaterialPageRoute(builder: (_) => w));

  bool busy = false;
  Future<void> _start() async {
    if (busy) return;
    busy = true;
    try {
      await nat('start', jsonEncode(cfg));
      await _poll();
    } finally {
      busy = false;
    }
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final active = st.value['active'] == true;
    return PopScope(
      canPop: !active && perms['home'] != true,
      child: active ? ActivePage(st: st, apps: apps, onPoll: _poll) : _setup(),
    );
  }

  // ---------------- kurulum ekranı ----------------
  Widget _setup() {
    final sel = cfg['sel'] as List<String>;
    final ready = perms['acc'] == true && perms['notif'] == true;
    final needPerm = perms.isNotEmpty && (!ready || perms['post'] != true || perms['battery'] != true);
    final dur = asInt(cfg['dur'], 50);
    return Scaffold(
      body: SafeArea(
        child: ValueListenableBuilder<Map>(
          valueListenable: st,
          builder: (_, s, __) => ListView(
            padding: const EdgeInsets.fromLTRB(20, 12, 20, 32),
            children: [
              Row(children: [
                const Expanded(
                    child: Text('Odak modu', style: TextStyle(fontSize: 26, fontWeight: FontWeight.w700))),
                IconButton(
                  tooltip: 'Uygulamalar',
                  onPressed: () => _push(AppsPage(st: st, apps: apps)),
                  icon: const Icon(Icons.apps_rounded),
                ),
              ]),
              if (needPerm) _permCard(),
              _h('Mod'),
              _modeCard('full', 'Tam engel', 'Seçili uygulamalar kilitli, bildirimleri bile düşmez. Molada hepsi gelir.'),
              const SizedBox(height: 8),
              _modeCard('notif', 'Sadece bildirim', 'Bildirimler düşer ama molaya kadar yanıtlayamazsın.'),
              _h('Süre', trailing: hm(dur)),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [25, 50, 90, 120, 180]
                    .map((m) => _chip(hm(m), dur == m, () {
                          cfg['dur'] = m;
                          _save();
                        }))
                    .toList(),
              ),
              Slider(
                value: dur.toDouble(),
                min: 10,
                max: 240,
                divisions: 46,
                activeColor: kAcc,
                onChanged: (v) {
                  cfg['dur'] = v.round();
                  _save();
                },
              ),
              _switchRow(
                'Mola hakkı',
                cfg['breaks'] == true
                    ? 'Her ${cfg['every']} dk odakta ${cfg['blen']} dk mola hakkı. Ne zaman kullanacağını sen seçersin.'
                    : 'Mola yok, oturum bitene kadar kilit',
                cfg['breaks'] == true,
                (v) {
                  cfg['breaks'] = v;
                  _save();
                },
              ),
              if (cfg['breaks'] == true)
                Padding(
                  padding: const EdgeInsets.only(top: 10),
                  child: Wrap(
                    crossAxisAlignment: WrapCrossAlignment.center,
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      const Text('Her', style: TextStyle(color: kMu)),
                      _stepper('every', 5, 5, 120),
                      const Text('odakta', style: TextStyle(color: kMu)),
                      _stepper('blen', 1, 1, 30),
                      const Text('mola', style: TextStyle(color: kMu)),
                    ],
                  ),
                ),
              _h('Kilitlenecek uygulamalar', trailing: '${sel.length}'),
              _tile(
                title: sel.isEmpty
                    ? 'Uygulama seç'
                    : sel.map(_label).take(4).join(', ') + (sel.length > 4 ? ' +${sel.length - 4}' : ''),
                sub: 'Seç, istersen oturum içinde kullanma süresi ver',
                onTap: () => _push(SelectPage(apps: apps, cfg: cfg, onChange: _save)),
                trailing: const Icon(Icons.chevron_right, color: kMu),
              ),
              _h('Ekran'),
              _switchRow('Ana ekranı da kilitle', 'Oturumda ana ekran açılmaz, her seferinde sayaç gelir',
                  cfg['lockHome'] == true, (v) {
                cfg['lockHome'] = v;
                _save();
              }),
              _h('Aramalar'),
              _tile(
                title: 'Telefon aramaları',
                sub: 'Her modda açık',
                trailing: const Text('Her zaman', style: TextStyle(color: kTlLight, fontSize: 12)),
              ),
              const SizedBox(height: 8),
              _switchRow('Uygulama aramaları', 'WhatsApp, Telegram sesli arama', cfg['calls'] == true, (v) {
                cfg['calls'] = v;
                _save();
              }),
              const SizedBox(height: 22),
              btn(
                ready
                    ? (sel.isEmpty ? 'Önce uygulama seç' : 'Odak modunu başlat · ${hm(dur)}')
                    : 'Önce gerekli izinleri ver',
                ready && sel.isNotEmpty ? _start : null,
              ),
              const SizedBox(height: 18),
              Text(
                'Toplam ${asInt(s['statMin'])} dk odak · ${asInt(s['statN'])} oturum · ${asInt(s['statBlk'])} engellenen açılış',
                textAlign: TextAlign.center,
                style: const TextStyle(color: kMu, fontSize: 13),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _permCard() {
    Widget row(String k, String t, String sub, {bool req = false}) {
      final ok = perms[k] == true;
      return ListTile(
        contentPadding: EdgeInsets.zero,
        onTap: ok ? null : () => nat('openPerm', k),
        title: Text(t),
        subtitle: Text(sub, style: const TextStyle(color: kMu, fontSize: 12)),
        trailing: ok
            ? const Icon(Icons.check_circle, color: kTl)
            : Text(req ? 'Gerekli' : 'Önerilir',
                style: TextStyle(color: req ? kAcc : kMu, fontWeight: FontWeight.w600)),
      );
    }

    return Padding(
      padding: const EdgeInsets.only(top: 12),
      child: Material(
      color: kBg,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16), side: const BorderSide(color: kP2)),
      clipBehavior: Clip.antiAlias,
      child: Padding(
      padding: const EdgeInsets.fromLTRB(14, 8, 14, 4),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        const Padding(
          padding: EdgeInsets.only(top: 6, bottom: 2),
          child: Text('İzinler', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 16)),
        ),
        row('acc', 'Erişilebilirlik', 'Kilitli uygulama açılınca sayaca döndürür', req: true),
        row('notif', 'Bildirim erişimi', 'Bildirimleri saklar ya da yanıtsız gösterir', req: true),
        row('post', 'Bildirim gönderme', 'Molada saklanan bildirimleri geri verir'),
        row('battery', 'Pil kısıtlamasını kaldır', 'Telefon arka planda kapatmasın'),
        row('home', 'Varsayılan ana ekran yap', 'İsteğe bağlı: ana ekran tuşu da sayaca götürür'),
        TextButton(
          onPressed: () => nat('openPerm', 'appinfo'),
          child: const Text('Erişilebilirlik açılmıyorsa: Uygulama bilgisi › ⋮ › Kısıtlı ayarlara izin ver',
              style: TextStyle(color: kMu, fontSize: 12)),
        ),
      ]),
      ),
      ),
    );
  }

  Widget _h(String t, {String? trailing}) => Padding(
        padding: const EdgeInsets.only(top: 22, bottom: 8),
        child: Row(children: [
          Expanded(child: Text(t, style: const TextStyle(color: kMu, fontSize: 13, fontWeight: FontWeight.w600))),
          if (trailing != null) Text(trailing, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 15)),
        ]),
      );

  Widget _modeCard(String k, String t, String d) {
    final on = cfg['mode'] == k;
    return InkWell(
      borderRadius: BorderRadius.circular(16),
      onTap: () {
        cfg['mode'] = k;
        _save();
      },
      child: Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: on ? const Color(0x1AFF5A36) : kBg,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: on ? kAcc : kP2, width: 1.5),
        ),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(t, style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 15)),
          const SizedBox(height: 2),
          Text(d, style: const TextStyle(color: kMu, fontSize: 12.5)),
        ]),
      ),
    );
  }

  Widget _chip(String l, bool on, VoidCallback tap) => ChoiceChip(
        label: Text(l),
        selected: on,
        showCheckmark: false,
        labelStyle: TextStyle(color: on ? kBg : kTx),
        onSelected: (_) => tap(),
      );

  Widget _switchRow(String t, String sub, bool v, ValueChanged<bool> onC) => Container(
        padding: const EdgeInsets.fromLTRB(14, 8, 8, 8),
        decoration: BoxDecoration(color: kBg, borderRadius: BorderRadius.circular(14), border: Border.all(color: kP2)),
        child: Row(children: [
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(t, style: const TextStyle(fontWeight: FontWeight.w600)),
              Text(sub, style: const TextStyle(color: kMu, fontSize: 12)),
            ]),
          ),
          Switch(value: v, onChanged: onC, activeTrackColor: kAcc),
        ]),
      );

  Widget _stepper(String key, int step, int min, int max) {
    final v = asInt(cfg[key]);
    return Container(
      decoration: BoxDecoration(color: kBg, borderRadius: BorderRadius.circular(12), border: Border.all(color: kP2)),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        IconButton(
          icon: const Icon(Icons.remove, size: 18),
          onPressed: () {
            cfg[key] = (v - step).clamp(min, max);
            _save();
          },
        ),
        Text('$v dk', style: const TextStyle(fontWeight: FontWeight.w600)),
        IconButton(
          icon: const Icon(Icons.add, size: 18),
          onPressed: () {
            cfg[key] = (v + step).clamp(min, max);
            _save();
          },
        ),
      ]),
    );
  }

  Widget _tile({required String title, required String sub, VoidCallback? onTap, Widget? trailing}) => InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.fromLTRB(14, 12, 12, 12),
          decoration:
              BoxDecoration(color: kBg, borderRadius: BorderRadius.circular(14), border: Border.all(color: kP2)),
          child: Row(children: [
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(title, style: const TextStyle(fontWeight: FontWeight.w600), maxLines: 2, overflow: TextOverflow.ellipsis),
                Text(sub, style: const TextStyle(color: kMu, fontSize: 12)),
              ]),
            ),
            if (trailing != null) trailing,
          ]),
        ),
      );
}

Widget btn(String t, VoidCallback? onTap, {bool outline = false, Color color = kAcc}) {
  final shape = RoundedRectangleBorder(borderRadius: BorderRadius.circular(16));
  return SizedBox(
    height: 54,
    width: double.infinity,
    child: outline
        ? OutlinedButton(
            onPressed: onTap,
            style: OutlinedButton.styleFrom(foregroundColor: kTx, side: const BorderSide(color: kP2), shape: shape),
            child: Text(t, style: const TextStyle(fontSize: 15)),
          )
        : FilledButton(
            onPressed: onTap,
            style: FilledButton.styleFrom(
              backgroundColor: color,
              foregroundColor: Colors.white,
              disabledBackgroundColor: kP2,
              disabledForegroundColor: kMu,
              shape: shape,
            ),
            child: Text(t, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600)),
          ),
  );
}

class AppIcon extends StatelessWidget {
  final AppInfo a;
  final double size;
  const AppIcon(this.a, {super.key, this.size = 48});
  @override
  Widget build(BuildContext context) {
    if (a.icon != null) {
      return Image.memory(a.icon!, width: size, height: size, gaplessPlayback: true);
    }
    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(color: kP2, borderRadius: BorderRadius.circular(size * .3)),
      child: Text(a.label.isEmpty ? '?' : a.label[0], style: TextStyle(fontSize: size * .42, fontWeight: FontWeight.w700)),
    );
  }
}

// ---------------- kilitlenecek uygulamaları seçme ----------------
class SelectPage extends StatefulWidget {
  final ValueNotifier<List<AppInfo>> apps;
  final Map<String, dynamic> cfg;
  final VoidCallback onChange;
  const SelectPage({super.key, required this.apps, required this.cfg, required this.onChange});
  @override
  State<SelectPage> createState() => _SelectPageState();
}

class _SelectPageState extends State<SelectPage> {
  String q = '';

  @override
  Widget build(BuildContext context) {
    final sel = widget.cfg['sel'] as List<String>;
    final allow = widget.cfg['allow'] as Map<String, dynamic>;
    return Scaffold(
      appBar: AppBar(title: Text('Kilitlenecekler (${sel.length})')),
      body: Column(children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
          child: TextField(
            onChanged: (v) => setState(() => q = v),
            style: const TextStyle(fontSize: 16),
            decoration: InputDecoration(
              hintText: 'Uygulama ara',
              prefixIcon: const Icon(Icons.search),
              filled: true,
              fillColor: kBg,
              border: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide.none),
            ),
          ),
        ),
        Expanded(
          child: ValueListenableBuilder<List<AppInfo>>(
            valueListenable: widget.apps,
            builder: (_, all, __) {
              if (all.isEmpty) return const Center(child: CircularProgressIndicator());
              final list = all.where((a) => !a.phone && a.label.toLowerCase().contains(q.toLowerCase())).toList();
              return ListView.builder(
                itemCount: list.length,
                itemBuilder: (_, i) {
                  final a = list[i];
                  final on = sel.contains(a.pkg);
                  final al = asInt(allow[a.pkg]);
                  return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    CheckboxListTile(
                      value: on,
                      activeColor: kAcc,
                      secondary: AppIcon(a, size: 36),
                      title: Text(a.label),
                      onChanged: (v) {
                        setState(() {
                          if (v == true) {
                            sel.add(a.pkg);
                          } else {
                            sel.remove(a.pkg);
                            allow.remove(a.pkg);
                          }
                        });
                        widget.onChange();
                      },
                    ),
                    if (on)
                      Padding(
                        padding: const EdgeInsets.fromLTRB(72, 0, 16, 10),
                        child: Wrap(
                          spacing: 6,
                          runSpacing: 6,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            const Text('Oturumda izin:', style: TextStyle(color: kMu, fontSize: 12)),
                            ...[0, 5, 10, 15].map((m) => ChoiceChip(
                                  label: Text(m == 0 ? 'Yok' : '$m dk'),
                                  selected: al == m,
                                  showCheckmark: false,
                                  labelStyle: TextStyle(color: al == m ? kBg : kTx, fontSize: 12),
                                  onSelected: (_) {
                                    setState(() => allow[a.pkg] = m);
                                    widget.onChange();
                                  },
                                )),
                          ],
                        ),
                      ),
                  ]);
                },
              );
            },
          ),
        ),
      ]),
    );
  }
}

// ---------------- uygulamalar (izin verilenler / başlatıcı) ----------------
class AppsPage extends StatelessWidget {
  final ValueNotifier<Map> st;
  final ValueNotifier<List<AppInfo>> apps;
  const AppsPage({super.key, required this.st, required this.apps});

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<Map>(
      valueListenable: st,
      builder: (ctx, s, _) {
        final active = s['active'] == true, br = s['inBreak'] == true;
        final sel = strList(s['sel']);
        final allow = strMap(s['allow']);
        String stat(AppInfo a) {
          if (!active || br || a.phone || !sel.contains(a.pkg)) return 'open';
          return asInt(allow[a.pkg]) > 0 ? 'allow' : 'lock';
        }

        int ord(String x) => x == 'open' ? 0 : (x == 'allow' ? 1 : 2);
        return Scaffold(
          appBar: AppBar(
            title: Text(!active ? 'Uygulamalar' : (br ? 'Molada her şey açık' : 'İzin verilen uygulamalar')),
          ),
          body: ValueListenableBuilder<List<AppInfo>>(
            valueListenable: apps,
            builder: (_, all, __) {
              if (all.isEmpty) return const Center(child: CircularProgressIndicator());
              final list = [...all];
              if (active) list.sort((a, b) => ord(stat(a)) - ord(stat(b)));
              return GridView.builder(
                padding: const EdgeInsets.all(16),
                gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                    crossAxisCount: 4, childAspectRatio: .62, mainAxisSpacing: 10, crossAxisSpacing: 6),
                itemCount: list.length,
                itemBuilder: (_, i) {
                  final a = list[i];
                  final k = stat(a);
                  Widget icon = AppIcon(a, size: 52);
                  if (k == 'lock') {
                    icon = Opacity(
                      opacity: .35,
                      child: ColorFiltered(
                        colorFilter: const ColorFilter.matrix(<double>[
                          .33, .33, .33, 0, 0, //
                          .33, .33, .33, 0, 0, //
                          .33, .33, .33, 0, 0, //
                          0, 0, 0, 1, 0,
                        ]),
                        child: icon,
                      ),
                    );
                  }
                  return InkWell(
                    borderRadius: BorderRadius.circular(14),
                    onTap: () async {
                      if (k == 'lock') {
                        final be = s['breaksEnabled'] == true && asInt(s['nextCreditMs']) < asInt(s['remainingMs']);
                        ScaffoldMessenger.of(ctx).showSnackBar(SnackBar(
                          content: Text('${a.label} kilitli · ${be ? 'mola hakkına ${fmt(s['nextCreditMs'])}' : 'bitişe ${fmt(s['remainingMs'])}'}'),
                        ));
                        return;
                      }
                      await nat('open', a.pkg);
                    },
                    child: Column(children: [
                      const SizedBox(height: 6),
                      Stack(clipBehavior: Clip.none, children: [
                        icon,
                        if (k == 'lock')
                          const Positioned(
                            right: -4,
                            bottom: -4,
                            child: CircleAvatar(radius: 11, backgroundColor: kAcc, child: Icon(Icons.lock, size: 12, color: Colors.white)),
                          ),
                      ]),
                      const SizedBox(height: 6),
                      Text(a.label,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(fontSize: 12, color: k == 'lock' ? kMu : kTx)),
                      if (k == 'allow')
                        Text('İzin ${fmt(allow[a.pkg])}', style: const TextStyle(fontSize: 11, color: kTlLight)),
                    ]),
                  );
                },
              );
            },
          ),
        );
      },
    );
  }
}

// ---------------- oturum ekranı (sayaç) ----------------
bool _busy = false;

@visibleForTesting
bool get actionBusy => _busy;

class ActivePage extends StatelessWidget {
  final ValueNotifier<Map> st;
  final ValueNotifier<List<AppInfo>> apps;
  final Future<void> Function() onPoll;
  const ActivePage({super.key, required this.st, required this.apps, required this.onPoll});

  Widget _stat(String v, String l) => Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(color: kBg, borderRadius: BorderRadius.circular(14)),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(v, style: const TextStyle(fontSize: 24, fontWeight: FontWeight.w700)),
          Text(l, style: const TextStyle(color: kMu, fontSize: 12)),
        ]),
      );

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<Map>(
      valueListenable: st,
      builder: (ctx, s, _) {
        final br = s['inBreak'] == true;
        final total = math.max(1, asInt(s['totalMs'], 1));
        final rem = asInt(s['remainingMs']);
        final be = s['breaksEnabled'] == true;
        final cr = asInt(s['credits']);
        final nc = asInt(s['nextCreditMs']);
        final full = s['mode'] == 'full';
        final col = br ? kTl : kAcc;
        final String sub;
        if (br) {
          sub = 'Mola bitimine ${fmt(s['breakLeftMs'])}';
        } else if (be && nc < rem) {
          sub = 'Mola hakkına ${fmt(nc)}';
        } else {
          sub = 'Bitişe ${fmt(rem)}';
        }
        final lb = str(s['lastBlocked']);
        final ago = asInt(s['lastBlockedAgo'], 999999);
        return Scaffold(
          body: SafeArea(
            child: ListView(
              padding: const EdgeInsets.fromLTRB(20, 12, 20, 28),
              children: [
                Row(children: [
                  const Expanded(child: Text('Odak modu', style: TextStyle(fontSize: 22, fontWeight: FontWeight.w700))),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                    decoration: BoxDecoration(color: kP2, borderRadius: BorderRadius.circular(999)),
                    child: Text(full ? 'Tam engel' : 'Sadece bildirim', style: const TextStyle(color: kMu, fontSize: 12)),
                  ),
                ]),
                if (lb.isNotEmpty && ago < 6000)
                  Container(
                    margin: const EdgeInsets.only(top: 12),
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(color: const Color(0x33FF5A36), borderRadius: BorderRadius.circular(14)),
                    child: Text('$lb kilitli. $sub', style: const TextStyle(fontWeight: FontWeight.w600)),
                  ),
                const SizedBox(height: 18),
                Center(
                  child: SizedBox(
                    width: 250,
                    height: 250,
                    child: CustomPaint(
                      painter: Ring(rem / total, col),
                      child: Padding(
                        padding: const EdgeInsets.all(30),
                        child: FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Column(mainAxisSize: MainAxisSize.min, children: [
                          Text(br ? 'Mola, her şey açık' : 'Odak', style: const TextStyle(color: kMu)),
                          Text(fmt(rem),
                              style: const TextStyle(
                                  fontSize: 46, fontWeight: FontWeight.w500, fontFeatures: [FontFeature.tabularFigures()])),
                          Text(sub, style: const TextStyle(color: kMu, fontSize: 12)),
                        ]),
                      ),
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 20),
                if (br)
                  btn('Molayı erken bitir', () async {
                    if (_busy) return;
                    _busy = true;
                    try {
                      await nat('endBreak');
                      await onPoll();
                    } finally {
                      _busy = false;
                    }
                  }, outline: true)
                else if (be)
                  (cr > 0
                      ? btn('Mola kullan · ${asInt(s['breakLenMin'])} dk${cr > 1 ? ' ($cr hak)' : ''}', () async {
                          if (_busy) return;
                          _busy = true;
                          try {
                            await nat('useBreak');
                            await onPoll();
                          } finally {
                            _busy = false;
                          }
                        }, color: kTl)
                      : btn('Mola hakkına ${fmt(nc)}', null)),
                const SizedBox(height: 10),
                btn(br ? 'Uygulamalar' : 'İzin verilen uygulamalar',
                    () => Navigator.of(ctx).push(MaterialPageRoute(builder: (_) => AppsPage(st: st, apps: apps))),
                    outline: true),
                const SizedBox(height: 16),
                Row(children: [
                  Expanded(
                      child: _stat(full ? '${asInt(s['queued'])}' : '${asInt(s['mirrored'])}',
                          full ? 'saklanan bildirim' : 'yanıtsız gösterilen')),
                  const SizedBox(width: 8),
                  Expanded(child: _stat('${asInt(s['blocked'])}', 'engellenen açılış')),
                ]),
                const SizedBox(height: 22),
                HoldButton(onDone: () async {
                  if (_busy) return;
                  _busy = true;
                  try {
                    await nat('end');
                    await onPoll();
                  } finally {
                    _busy = false;
                  }
                }),
              ],
            ),
          ),
        );
      },
    );
  }
}

class Ring extends CustomPainter {
  final double left;
  final Color color;
  Ring(this.left, this.color);

  @override
  void paint(Canvas canvas, Size size) {
    final r = size.width / 2 - 8;
    final c = size.center(Offset.zero);
    canvas.drawCircle(
        c,
        r,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 10
          ..color = kP2);
    final f = left.clamp(0.0, 1.0).toDouble();
    if (f <= 0) return;
    canvas.drawArc(
      Rect.fromCircle(center: c, radius: r),
      -math.pi / 2,
      2 * math.pi * f,
      false,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 10
        ..strokeCap = StrokeCap.round
        ..color = color,
    );
  }

  @override
  bool shouldRepaint(Ring old) => old.left != left || old.color != color;
}

class HoldButton extends StatefulWidget {
  final VoidCallback onDone;
  const HoldButton({super.key, required this.onDone});
  @override
  State<HoldButton> createState() => _HoldButtonState();
}

class _HoldButtonState extends State<HoldButton> with SingleTickerProviderStateMixin {
  Offset? down;
  Timer? timer;
  late final AnimationController a = AnimationController(vsync: this, duration: const Duration(seconds: 3));

  void _press(Offset p) {
    if (!mounted) return;
    down = p;
    timer?.cancel();
    final left = (3000 * (1 - a.value)).round();
    timer = Timer(Duration(milliseconds: math.max(1, left)), _fire);
    a.forward();
  }

  void _release() {
    if (!mounted) return;
    down = null;
    timer?.cancel();
    timer = null;
    a.reverse();
  }

  void _fire() {
    if (!mounted) return;
    timer = null;
    down = null;
    HapticFeedback.heavyImpact();
    a.value = 0;
    widget.onDone();
  }

  @override
  void dispose() {
    timer?.cancel();
    a.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Listener(
      behavior: HitTestBehavior.opaque,
      onPointerDown: (e) => _press(e.position),
      onPointerMove: (e) {
        if (down != null && (e.position - down!).distance > 24) _release();
      },
      onPointerUp: (_) => _release(),
      onPointerCancel: (_) => _release(),
      child: AnimatedBuilder(
        animation: a,
        builder: (_, __) => Container(
          height: 54,
          clipBehavior: Clip.antiAlias,
          decoration: BoxDecoration(color: kBg, borderRadius: BorderRadius.circular(16), border: Border.all(color: kP2)),
          child: Stack(children: [
            Positioned.fill(
              child: FractionallySizedBox(
                alignment: Alignment.centerLeft,
                widthFactor: a.value,
                child: const ColoredBox(color: Color(0x66FF5A36)),
              ),
            ),
            const Center(child: Text('Erken bitirmek için 3 sn basılı tut', style: TextStyle(color: kMu))),
          ]),
        ),
      ),
    );
  }
}
