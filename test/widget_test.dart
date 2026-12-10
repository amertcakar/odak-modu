// Arayüz stres testleri. Gerçek Android tarafı yerine sahte bir "native" kullanılır.
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:odak_modu/main.dart';

class Fake {
  Map<String, dynamic> perms = {'acc': true, 'notif': true, 'post': true, 'battery': true, 'home': false};
  List<Map<String, dynamic>> apps = [
    {'pkg': 'p.ig', 'label': 'Instagram', 'icon': null, 'phone': false},
    {'pkg': 'p.yt', 'label': 'YouTube', 'icon': null, 'phone': false},
    {'pkg': 'p.wa', 'label': 'WhatsApp', 'icon': null, 'phone': false},
    {'pkg': 'p.ph', 'label': 'Telefon', 'icon': null, 'phone': true},
  ];
  Map<String, dynamic>? session;
  String? cfg;
  dynamic garbage;
  bool throwAll = false;
  final calls = <String>[];
  int starts = 0, breaks = 0;

  int count(String m) => calls.where((c) => c == m || c.startsWith('$m:')).length;

  static Map<String, dynamic> active({int credits = 0, bool inBreak = false, String mode = 'full'}) => {
        'active': true,
        'mode': mode,
        'totalMs': 3000000,
        'remainingMs': 1500000,
        'inBreak': inBreak,
        'breakLeftMs': inBreak ? 200000 : 0,
        'breaksEnabled': true,
        'breakLenMin': 5,
        'credits': credits,
        'nextCreditMs': 600000,
        'queued': 4,
        'mirrored': 0,
        'blocked': 2,
        'lastBlocked': '',
        'lastBlockedAgo': 999999,
        'allow': {'p.ig': 300000},
        'sel': ['p.ig', 'p.yt'],
      };

  Future<Object?> handle(MethodCall c) async {
    calls.add(c.method == 'open' ? 'open:${c.arguments}' : c.method);
    if (throwAll) throw PlatformException(code: 'X', message: 'çöktü');
    if (c.method == 'start' && session != null) return false;
    switch (c.method) {
      case 'loadCfg':
        return cfg;
      case 'saveCfg':
        cfg = c.arguments as String;
        return null;
      case 'apps':
        return apps;
      case 'perms':
        return perms;
      case 'state':
        if (garbage != null) return garbage;
        return session ?? {'active': false, 'statMin': 3, 'statN': 1, 'statBlk': 7};
      case 'start':
        starts++;
        session = active();
        return true;
      case 'end':
        session = null;
        return true;
      case 'useBreak':
        if (session == null || session!['inBreak'] == true || (session!['credits'] as int) < 1) return false;
        breaks++;
        session = active(inBreak: true);
        return true;
      case 'endBreak':
        session = active();
        return true;
      case 'open':
      case 'openPerm':
        return true;
    }
    return null;
  }
}

late Fake fake;

Future<void> boot(WidgetTester t, {Size size = const Size(400, 860), double text = 1.0}) async {
  t.view.physicalSize = size;
  t.view.devicePixelRatio = 1.0;
  t.platformDispatcher.textScaleFactorTestValue = text;
  addTearDown(t.view.reset);
  addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
  await t.pumpWidget(const OdakApp());
  for (var i = 0; i < 6; i++) {
    await t.pump(const Duration(milliseconds: 50));
  }
}

Future<void> shutdown(WidgetTester t) async {
  await t.pumpWidget(const SizedBox());
  await t.pump(const Duration(seconds: 5));
}

Finder btnWith(String text) => find.ancestor(of: find.textContaining(text), matching: find.byType(FilledButton));

void main() {
  setUp(() {
    fake = Fake();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(ch, fake.handle);
  });

  testWidgets('izin yoksa başlat düğmesi kapalı', (t) async {
    fake.perms['acc'] = false;
    await boot(t);
    expect(find.text('İzinler'), findsOneWidget);
    await t.scrollUntilVisible(find.textContaining('Önce gerekli izinleri ver'), 300);
    expect(t.widget<FilledButton>(btnWith('Önce gerekli izinleri ver')).onPressed, isNull);
    await shutdown(t);
  });

  testWidgets('uygulama seçilmeden başlatılamaz', (t) async {
    await boot(t);
    await t.scrollUntilVisible(find.textContaining('Önce uygulama seç'), 300);
    expect(t.widget<FilledButton>(btnWith('Önce uygulama seç')).onPressed, isNull);
    await shutdown(t);
  });

  testWidgets('başlat → sayaç, geri tuşu çıkarmaz, çift basış tek oturum', (t) async {
    fake.cfg = jsonEncode({'sel': ['p.ig']});
    await boot(t);
    final f = find.textContaining('Odak modunu başlat');
    await t.scrollUntilVisible(f, 300);
    await t.tap(f);
    await t.tap(f, warnIfMissed: false);
    await t.pump(const Duration(milliseconds: 100));
    await t.pump(const Duration(seconds: 1));
    expect(fake.starts, 1, reason: 'aynı anda iki oturum başlamamalı');
    expect(find.text('Odak'), findsOneWidget);
    expect(find.textContaining('Erken bitirmek'), findsOneWidget);
    final handled = await t.binding.handlePopRoute();
    await t.pump();
    expect(handled, isTrue, reason: 'oturumda geri tuşu uygulamayı kapatmamalı');
    expect(find.textContaining('Erken bitirmek'), findsOneWidget);
    await shutdown(t);
  });

  testWidgets('mola hakkı yokken pasif, varken tek basışta kullanılır', (t) async {
    fake.session = Fake.active(credits: 0);
    await boot(t);
    expect(t.widget<FilledButton>(btnWith('Mola hakkına')).onPressed, isNull);
    fake.session = Fake.active(credits: 2);
    await t.pump(const Duration(seconds: 1));
    await t.pump();
    final b = find.textContaining('Mola kullan · 5 dk (2 hak)');
    expect(b, findsOneWidget);
    await t.tap(b);
    await t.tap(b, warnIfMissed: false);
    await t.tap(b, warnIfMissed: false);
    await t.pump(const Duration(seconds: 1));
    await t.pump();
    expect(fake.breaks, 1, reason: 'tek mola kullanılmalı');
    expect(find.text('Mola, her şey açık'), findsOneWidget);
    expect(find.text('Molayı erken bitir'), findsOneWidget);
    await shutdown(t);
  });

  testWidgets('erken bitirme: 1 sn yetmez, 3 sn bitirir', (t) async {
    fake.session = Fake.active();
    await boot(t);
    final h = find.textContaining('Erken bitirmek');
    await t.scrollUntilVisible(h, 200);
    var g = await t.startGesture(t.getCenter(h));
    await t.pump(const Duration(seconds: 1));
    await g.up();
    await t.pump(const Duration(seconds: 2));
    expect(fake.count('end'), 0);
    g = await t.startGesture(t.getCenter(h));
    for (var i = 0; i < 16; i++) {
      await t.pump(const Duration(milliseconds: 200));
      final fb = find.byType(FractionallySizedBox).evaluate();
      // ignore: avoid_print
      print('BASILI ${i * 200}ms dolum=${fb.isEmpty ? '-' : (fb.first.widget as FractionallySizedBox).widthFactor} busy=$actionBusy calls=${fake.calls.where((c) => c != 'state').toList()}');
    }
    await g.up();
    await t.pump(const Duration(seconds: 1));
    await t.pump();
    expect(fake.count('end'), 1);
    expect(find.textContaining('Odak modunu başlat').evaluate().isNotEmpty || find.textContaining('Önce').evaluate().isNotEmpty,
        isTrue);
    await shutdown(t);
  });

  testWidgets('uygulamalar: kilitli açılmaz, izinli ve serbest açılır', (t) async {
    fake.session = Fake.active();
    await boot(t);
    await t.tap(find.text('İzin verilen uygulamalar'));
    for (var i = 0; i < 5; i++) {
      await t.pump(const Duration(milliseconds: 200));
    }
    final texts = find.byType(Text).evaluate().map((e) => (e.widget as Text).data).toList();
    // ignore: avoid_print
    print('APPS SAYFASI METİNLERİ: $texts');
    expect(find.text('İzin 5:00'), findsOneWidget);
    await t.tap(find.text('YouTube'));
    await t.pump(const Duration(milliseconds: 300));
    expect(find.textContaining('YouTube kilitli'), findsOneWidget);
    expect(fake.calls.contains('open:p.yt'), isFalse);
    await t.tap(find.text('WhatsApp'));
    await t.tap(find.text('Instagram'));
    await t.tap(find.text('Telefon'));
    await t.pump(const Duration(milliseconds: 300));
    expect(fake.calls.contains('open:p.wa'), isTrue);
    expect(fake.calls.contains('open:p.ig'), isTrue);
    expect(fake.calls.contains('open:p.ph'), isTrue);
    await shutdown(t);
  });

  testWidgets('bozuk durum verisi çökertmez', (t) async {
    fake.garbage = {
      'active': true,
      'totalMs': 'abc',
      'remainingMs': null,
      'credits': 'x',
      'sel': 'liste-değil',
      'allow': [1, 2],
      'lastBlocked': 123,
      'lastBlockedAgo': -5,
      'inBreak': 'evet',
      'breaksEnabled': true,
      'breakLenMin': 3.7,
      'nextCreditMs': -100,
      'queued': {'a': 1},
      'mode': null,
    };
    await boot(t);
    await t.pump(const Duration(seconds: 2));
    expect(t.takeException(), isNull);
    fake.garbage = [1, 2, 3];
    await t.pump(const Duration(seconds: 2));
    fake.garbage = 'metin';
    await t.pump(const Duration(seconds: 2));
    expect(t.takeException(), isNull);
    await shutdown(t);
  });

  testWidgets('native kanal tamamen çökse de açılır', (t) async {
    fake.throwAll = true;
    await boot(t);
    expect(find.text('Odak modu'), findsWidgets);
    expect(t.takeException(), isNull);
    await shutdown(t);
  });

  testWidgets('bozuk ayar dosyası varsayılana döner', (t) async {
    fake.cfg = '{bozuk json';
    await boot(t);
    expect(find.text('50 dk'), findsWidgets);
    await shutdown(t);
    fake.cfg = jsonEncode({'sel': 'x', 'dur': '999', 'every': -5, 'blen': 1000, 'mode': 5, 'breaks': 'evet', 'allow': 7});
    await boot(t);
    expect(find.text('4 sa'), findsWidgets);
    expect(t.takeException(), isNull);
    await shutdown(t);
  });

  testWidgets('3000 uygulama + arama + kaydırma', (t) async {
    fake.apps = List.generate(
        3000, (i) => {'pkg': 'p.$i', 'label': 'Uygulama $i ${'çok uzun isim ' * (i % 7)}', 'icon': null, 'phone': false});
    await boot(t);
    await t.scrollUntilVisible(find.text('Uygulama seç'), 300);
    await t.tap(find.text('Uygulama seç'));
    await t.pump(const Duration(milliseconds: 400));
    await t.fling(find.byType(ListView).last, const Offset(0, -20000), 8000);
    await t.pump(const Duration(seconds: 1));
    await t.enterText(find.byType(TextField), 'Uygulama 2999');
    await t.pump(const Duration(milliseconds: 300));
    expect(find.byWidgetPredicate((w) => w is Text && (w.data ?? '').contains('Uygulama 2999')), findsOneWidget);
    await t.tap(find.byType(Checkbox).first);
    await t.pump();
    await t.tap(find.text('15 dk'));
    await t.pump();
    final saved = jsonDecode(fake.cfg!) as Map;
    expect((saved['sel'] as List).contains('p.2999'), isTrue);
    expect((saved['allow'] as Map)['p.2999'], 15);
    await shutdown(t);
  });

  for (final sz in const [Size(320, 568), Size(360, 640), Size(800, 1280)]) {
    for (final ts in const [1.0, 1.3, 2.0, 3.0]) {
      testWidgets('taşma yok: ${sz.width.toInt()}x${sz.height.toInt()} yazı ${ts}x', (t) async {
        fake.perms = {'acc': false, 'notif': false, 'post': false, 'battery': false, 'home': false};
        fake.cfg = jsonEncode({'sel': ['p.ig', 'p.yt', 'p.wa'], 'dur': 235});
        await boot(t, size: sz, text: ts);
        await t.fling(find.byType(ListView).first, const Offset(0, -3000), 3000);
        await t.pump(const Duration(seconds: 1));
        fake.session = Fake.active(credits: 3)..['lastBlocked'] = 'Çok uzun isimli bir uygulama adı ' * 4;
        fake.session!['lastBlockedAgo'] = 100;
        await t.pump(const Duration(seconds: 1));
        await t.pump();
        await t.scrollUntilVisible(find.textContaining('İzin verilen'), 200);
        await t.tap(find.textContaining('İzin verilen'));
        await t.pump(const Duration(milliseconds: 400));
        fake.session = Fake.active(inBreak: true);
        await t.pump(const Duration(seconds: 1));
        expect(t.takeException(), isNull);
        await shutdown(t);
      });
    }
  }

  testWidgets('durum her saniye açılıp kapansa da sorunsuz', (t) async {
    await boot(t);
    for (var i = 0; i < 30; i++) {
      fake.session = i.isEven ? Fake.active(credits: i % 3, inBreak: i % 4 == 0) : null;
      await t.pump(const Duration(seconds: 1));
    }
    expect(t.takeException(), isNull);
    await shutdown(t);
  });

  testWidgets('varsayılan ana ekranken geri tuşu uygulamayı kapatmaz', (t) async {
    fake.perms['home'] = true;
    await boot(t);
    expect(await t.binding.handlePopRoute(), isTrue);
    await shutdown(t);
  });
}
