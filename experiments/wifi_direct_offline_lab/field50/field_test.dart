import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:convoy_mesh/services/location_fusion_service.dart'
    show TrackPoint;

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:convoy_mesh/wifi_direct_lab/wifi_direct_lab_transport.dart';
import 'package:convoy_mesh/ledger/shared_outing_controller.dart';

import 'package:convoy_mesh/pages/map_page.dart';
import 'package:convoy_mesh/ledger/ledger_foundation.dart';
import 'package:convoy_mesh/design/design_presets.dart';
import 'package:convoy_mesh/design/design_theme.dart';
import 'package:convoy_mesh/design/outdoor_config.dart';
import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart' show MarkerLayer;

const aliases = ['Nord', 'Est', 'Sud'];
final scenario = Platform.environment['CASE'] ?? 'host';
final order = Platform.environment['ORDER'] ?? '012';
final flags = int.parse(Platform.environment['FLAGS'] ?? '11');
void note(String s) => stdout.writeln('GATE $scenario $order $s');

const codec = StandardMethodCodec();

class JVM {
  late Process p;
  int seq = 0;
  final states = <int, Map>{};
  DateTime? freeze;
  bool cut = false;
  Future<ByteData> inspect(int n, String kind, ByteData b) async {
    if (kind != 'p9') return send(n, kind, b);
    final call = codec.decodeMethodCall(b);
    // Affect only the sample supplied to the authenticated guest's pulse on
    // slot 1. Do not edit any reply, authenticated frame, or received map.
    if (n == 0 && call.method == 'receive' && call.arguments['slot'] == 1) {
      final args = Map.of(call.arguments as Map);
      if (cut) args.remove('time');
      if (freeze != null && args.containsKey('time')) {
        args['time'] = freeze!.millisecondsSinceEpoch;
      }
      b = codec.encodeMethodCall(MethodCall(call.method, args));
    }
    final res = await send(n, kind, b);
    if (call.method != 'view') {
      try {
        states[n] = codec.decodeEnvelope(res) as Map;
      } on PlatformException {
        note('native error ${call.method}');
      }
    }
    return res;
  }

  final creates = <int, int>{};
  final calls = <int, int>{};
  int created(int n) => creates[n] ?? 0;
  int dialed(int n) => calls[n] ?? 0;
  final pending = <String, Completer<ByteData>>{};
  final events = <String, StreamController<Map<String, Object?>>>{};
  Future<void> start() async {
    p = await Process.start('java', [
      '-cp',
      Platform.environment['CONVOY_FIXTURE_CP']!,
      'com.example.convoy_mesh.TcpRig',
    ]);
    p.stderr.transform(utf8.decoder).transform(const LineSplitter()).listen((
      s,
    ) {
      if (s.startsWith('Exception in thread') ||
          s.startsWith('\tat com.example.convoy_mesh')) {
        stdout.writeln(s);
      }
    });
    p.stdout
        .transform(utf8.decoder)
        .transform(const LineSplitter())
        .listen(
          (line) {
            final r = line.split(' ');
            final env = ByteData.sublistView(base64Decode(r.last));
            if (r.first.startsWith('e')) {
              events[r.first]!.add(
                Map<String, Object?>.from(codec.decodeEnvelope(env) as Map),
              );
            } else {
              pending.remove(r.first)!.complete(env);
            }
          },
          onDone: () {
            for (final c in pending.values) {
              c.completeError(StateError('JVM ended early'));
            }
          },
        );
  }

  Future<ByteData> send(int n, String channel, ByteData data) {
    if (channel == 'radio') {
      final method = codec.decodeMethodCall(data).method;
      if (method == 'createOwnerGroup') creates[n] = created(n) + 1;
      if (method == 'connectPeer') calls[n] = dialed(n) + 1;
    }
    final id = (seq++).toString();
    final c = pending[id] = Completer<ByteData>();
    p.stdin.writeln(
      '$id $n $channel ${base64Encode(data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes))}',
    );
    if (channel == 'radio' &&
        codec.decodeMethodCall(data).method == 'connectPeer') {
      return c.future;
    }
    return c.future.timeout(const Duration(seconds: 5));
  }

  Future<void> command(int n, String method, [int? value]) async {
    codec.decodeEnvelope(
      await send(
        n,
        'fixture',
        codec.encodeMethodCall(MethodCall(method, value)),
      ),
    );
  }
}

class Radio extends MethodChannelWifiDirectPlatformBridge {
  Radio(MethodChannel m, this.rx) : super(methodChannel: m);
  final StreamController<Map<String, Object?>> rx;
  @override
  Stream<Map<String, Object?>> get events => rx.stream;
}

class Phone {
  final JVM jvm;
  final int i;
  late SharedOutingController o;
  Phone(this.jvm, this.i) {
    for (final kind in ['p9', 'radio']) {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMessageHandler('$kind$i', (b) => jvm.inspect(i, kind, b!));
    }
    final rx = jvm.events['e$i'] =
        StreamController<Map<String, Object?>>.broadcast();
    o = SharedOutingController(
      channel: MethodChannel('p9$i'),
      platform: Radio(MethodChannel('radio$i'), rx),
      readLiveFix: () => TrackPoint(
        lat: lat / 1e7,
        lon: lon / 1e7,
        ts: DateTime.now(),
        accuracyM: 4,
        segment: 1,
      ),
      runtimePulse: () async {
        pulses++;
      },
    );
  }
  int pulses = 0, step = 0;
  String get label => 'ABC'[i];
  int get lat => 452500000 + (i - 1) * 2600 + (i + 1) * step * 126;
  int get lon => 107500000 + (i - 1) * 3200 - (i + 2) * step * 97;
  Map get state => jvm.states[i]!;
  void move() {
    step++;
    o.capture(
      LedgerPoint(
        key: LedgerPointKey(
          stream: LedgerStreamId(
            originId: 'synthetic$i',
            incarnationId: 'bench',
          ),
          pointId: step,
        ),
        segmentId: 1,
        timeOffsetMs: step * 1000,
        latE7: lat,
        lonE7: lon,
        accuracyDm: 40,
        state: 1,
      ),
      DateTime.now(),
    );
  }

  Future<void> start(SharedOutingStart mode, [String? room]) =>
      o.start(mode, flags, room: room, displayName: aliases[i]);
}

Future<int> until(
  bool Function() check,
  String phase, {
  int limit = 12000,
}) async {
  final timer = Stopwatch()..start();
  while (!check()) {
    if (timer.elapsedMilliseconds >= limit) throw StateError('timeout $phase');
    await Future.delayed(const Duration(milliseconds: 20));
  }
  return timer.elapsedMilliseconds;
}

Future<void> join(Phone owner, Phone guest, {bool refuse = false}) async {
  final timer = Stopwatch()..start();
  final host = owner.o, client = guest.o;
  if (host.room == null) await host.invite();
  await until(() => host.room != null, 'owner code');
  await guest.start(SharedOutingStart.join, host.room);
  await until(() => host.sas != null && client.sas != null, 'SAS');
  expect(host.sas == client.sas, true);
  await Future.delayed(const Duration(milliseconds: 340));
  if (refuse) {
    await client.stop();
    await until(() => host.sas == null && !host.inviting, 'rejection');
    expect(client.canResume, false);
    return;
  }
  final before = host.present;
  await (guest.i.isEven ? host : client).approve();
  expect(
    !client.connected &&
        client.directs.isEmpty &&
        client.participantNames.isEmpty &&
        host.present == before,
    true,
  );
  await (guest.i.isEven ? client : host).approve();
  await until(() => host.present > before && client.connected, 'admission');
  note('join=${guest.label} ms=${timer.elapsedMilliseconds}');
}

String? defect(Phone from, Phone to) {
  final id = from.state['own'];
  if (id == null ||
      !from.o.owns(id) ||
      !(to.state['peers'] as List).contains(id))
    return 'peer';
  if (!(to.state['directs'] as List).any(
    (x) =>
        x['author'] == id &&
        x['latitude'] == from.lat &&
        x['longitude'] == from.lon,
  ))
    return 'sample';
  final fix = to.o.directs[id];
  if (fix == null ||
      fix['author'] != id ||
      fix['latitude'] != from.lat ||
      fix['longitude'] != from.lon)
    return 'projection';
  if ((fix['ageMs'] as int) ~/ 1000 > 15) return 'stale';
  if (to.o.participantNames[id] != aliases[from.i] ||
      to.o.participantLabel(id) != aliases[from.i])
    return 'label';
  return null;
}

Future<void> matrix(
  List<Phone> phones,
  String phase, {
  bool advance = true,
}) async {
  final rx = {for (final p in phones) p: p.o.framesIn};
  if (advance)
    for (final p in phones) {
      p.move();
    }
  Map<String, String> failures() {
    final errors = <String, String>{};
    for (final to in phones) {
      if (!to.o.connected ||
          to.o.present != phones.length - 1 ||
          to.o.directs.length != phones.length - 1) {
        errors[to.label] = 'count';
      }
      for (final from in phones.where((p) => p != to)) {
        final d = defect(from, to);
        if (d != null) errors[from.label + to.label] = d;
      }
    }
    return errors;
  }

  try {
    final ms = await until(() => failures().isEmpty, phase);
    note('$phase directed=${phones.length * (phones.length - 1)} ms=$ms');
  } on StateError {
    final errors = failures();
    note(
      'BLOCK $phase $errors rxDelta=${phones.map((p) => p.o.framesIn - rx[p]!).join("/")}',
    );
    rethrow;
  }
}

Future<void> markers(WidgetTester tester, List<Phone> phones) async {
  final tokens = DesignPresets.paletteOf(OutdoorPalettePreset.pinoECarta);
  for (final to in phones) {
    await tester.pumpWidget(
      MaterialApp(
        theme: buildConvoyTheme(tokens),
        home: MapPage(sharedOuting: to.o),
      ),
    );
    await tester.pump(const Duration(milliseconds: 250));
    final markers = tester
        .widgetList<MarkerLayer>(find.byType(MarkerLayer))
        .expand((layer) => layer.markers);
    for (final from in phones.where((p) => p != to)) {
      expect(defect(from, to), isNull);
      final label = aliases[from.i];
      final regex = RegExp('^$label · fix diretto fresco · [0-9]+ s');
      final found = find.bySemanticsLabel(regex);
      expect(found, findsOneWidget);
      expect(
        tester.getRect(found).overlaps(tester.getRect(find.byType(MapPage))),
        true,
      );
      final pin = markers.singleWhere(
        (m) =>
            m.child is Semantics &&
            regex.hasMatch((m.child as Semantics).properties.label ?? ''),
      );
      expect(
        (pin.point.latitude * 1e7).round() == from.lat &&
            (pin.point.longitude * 1e7).round() == from.lon,
        true,
      );
    }
    await tester.pumpWidget(const SizedBox.shrink());
  }
  note('visible=${phones.length * (phones.length - 1)}');
}

class PairGuard {
  final Phone a, b;
  bool kept = true;
  late final (int, int, int, int) start;
  (int, int, int, int) get attempts =>
      (a.o.attempts, b.o.attempts, a.o.scans, b.o.scans);
  PairGuard(this.a, this.b) {
    start = attempts;
    a.o.addListener(check);
    b.o.addListener(check);
    check();
  }
  void check() {
    kept &= a.o.connected && b.o.connected && attempts == start;
  }

  void finish(String reason) {
    a.o.removeListener(check);
    b.o.removeListener(check);
    check();
    if (!kept) {
      note('BLOCK $reason pairReleased');
      throw StateError('pairReleased');
    }
    note('$reason uninterrupted');
  }
}

Future<void> real(WidgetTester tester, Future<void> Function() task) async {
  final ok = await tester.runAsync(() async {
    await task();
    return true;
  });
  if (ok != true)
    throw tester.takeException() ?? StateError('real time stage failed');
}

void main() {
  testWidgets(
    'P9 three independent controllers, native channels, TCP and map',
    (tester) async {
      final j = JVM();
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final phones = (await tester.runAsync(
        () async => order.split('').map((i) => Phone(j, int.parse(i))).toList(),
      ))!;
      final [a, b, c] = phones;
      try {
        await real(tester, () async {
          await j.start();
          note('JVM');
          for (final p in phones) {
            await j.command(p.i, 'mode', 7);
          }
          await a.start(SharedOutingStart.create);
          note('created');
          await join(a, b);
          await matrix([a, b], 'before');
          final guard = PairGuard(a, b);
          await join(a, c);
          await until(() => phones.every((p) => p.o.present == 2), 'triangle');
          guard.finish('third');
          await matrix(phones, 'first');
        });
        await markers(tester, phones);
        await real(tester, () async {
          if (scenario == 'missing') j.cut = true;
          if (scenario == 'stale') {
            for (final p in phones) {
              p.move();
            }
            await Future.delayed(const Duration(milliseconds: 20));
            j.freeze = DateTime.now();
            await Future.delayed(const Duration(seconds: 18));
          }
          await matrix(phones, 'moved', advance: scenario != 'stale');
        });
        await markers(tester, phones);
        await real(tester, () async {
          await c.o.stop();
          await until(() => a.o.present == 1 && b.o.present == 1, 'third Stop');
          await matrix([a, b], 'survivors');
          final guard = PairGuard(a, b);
          final sender = scenario == 'client' ? b : a;
          await sender.o.invite();
          await until(
            () => sender.o.room != null || !a.o.connected || !b.o.connected,
            'new code',
          );
          guard.finish('reinvite');
          await matrix([a, b], 'during');
        });
      } finally {
        await real(tester, () async {
          for (final p in phones) {
            await p.o.stop();
            p.o.dispose();
          }
          await j.p.stdin.close();
          await j.p.exitCode.timeout(
            const Duration(seconds: 5),
            onTimeout: () {
              j.p.kill();
              return -1;
            },
          );
        });
      }
    },
    timeout: const Timeout(Duration(minutes: 4)),
  );
}
