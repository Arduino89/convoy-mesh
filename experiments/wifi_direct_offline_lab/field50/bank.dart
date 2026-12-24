import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' show Random;

import 'package:convoy_mesh/services/location_fusion_service.dart'
    show TrackPoint;

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:convoy_mesh/wifi_direct_lab/wifi_direct_lab_transport.dart';
import 'package:convoy_mesh/ledger/shared_outing_controller.dart';

import 'package:convoy_mesh/ledger/ledger_foundation.dart';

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
  final blockedSources = <int>{};
  bool delayNext = false;
  bool cut = false;
  String? failNext;
  int injected = 0;
  Future<Map> advertising(Phone owner) async => codec.decodeEnvelope(
    await send(
      owner.i,
      'fixture',
      codec.encodeMethodCall(
        MethodCall('advertising', {'hint': owner.state['hint']}),
      ),
    ),
  ) as Map;

  Future<ByteData> inspect(int n, String kind, ByteData b) async {
    if (failNext != null) {
      final call = codec.decodeMethodCall(b);
      if (failNext == 'stall' && call.method == 'openSharedInvite') {
        failNext = null;
        final response = await send(n, kind, b);
        injected++;
        note('openResultDelayedMs=9000');
        await Future<void>.delayed(const Duration(seconds: 9));
        return response;
      }
      if ((scenario != 'b1Code' || n == 0) &&
          (failNext == call.method ||
              failNext == 'lostReply' && call.method == 'inviteControl')) {
        final lost = failNext == 'lostReply';
        failNext = null;
        if (lost) await send(n, kind, b);
        injected++;
        note('transportFailure=${call.method} afterDispatch=$lost');
        // Same error on both paths. Only native state can disambiguate.
        return codec.encodeErrorEnvelope(code: 'channel-error');
      }
    }
    if (kind != 'p9') return send(n, kind, b);
    final call = codec.decodeMethodCall(b);
    if (call.method == 'receive' && blockedSources.contains(n)) {
      final args = Map.of(call.arguments as Map)..remove('time');
      b = codec.encodeMethodCall(MethodCall(call.method, args));
    }
    if (call.method == 'receive' && delayNext) {
      delayNext = false;
      await Future<void>.delayed(const Duration(milliseconds: 620));
    }
    // Affect only the sample supplied to the authenticated guest's pulse on
    // slot 1. Do not edit any reply, authenticated frame, or received map.
    if ((cut || freeze != null) &&
        n == 0 &&
        call.method == 'receive' &&
        call.arguments['slot'] == 1) {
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
        final payload = codec.decodeEnvelope(res) as Map;
        if (call.method == 'cancelInviteControl') {
          // A cancellation receipt is not a new replica snapshot.
          note('cancelledBeforeSend=${payload['unsent'] == true}');
        } else {
          states[n] = payload;
        }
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
      // Reproduce two ordinary, unlucky draws (both owners, then both
      // scanners) if the authenticated successor roles are ever discarded.
      // Only retry jitter/role draws are seeded. Keys and SAS stay random.
      retry: scenario == 'collision'
          ? SharedOutingRetry(Random([3, 5, 9][i]))
          : null,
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
  String? previousIdentity;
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
