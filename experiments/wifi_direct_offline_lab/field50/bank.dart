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

const aliases = ['Nord', 'Est', 'Sud', 'Ovest'];
final reentryCase = scenario.startsWith('b5') || scenario == 'b6Back';
final timed =
    reentryCase || scenario.startsWith('b3') || scenario.startsWith('b4');
final remoteSite = {'b3Cold', 'b3Open', 'b3Gps', 'b3Pan'}.contains(scenario);
final scenario = Platform.environment['CASE'] ?? 'host';
final order = Platform.environment['ORDER'] ?? '012';
final flags = int.parse(Platform.environment['FLAGS'] ?? '11');
void note(String s) => stdout.writeln('GATE $scenario $order $s');

const codec = StandardMethodCodec();

// Count fallback draws without choosing an authenticated role. The native
// inner link still elects the successor with fresh keys on each run.
class ObservedRetry extends SharedOutingRetry {
  ObservedRetry(int i)
    : super(
        Random(
          scenario == 'b6Back'
              ? int.parse(Platform.environment['B6_SEED']!)
              : scenario == 'b2Return' && i == int.parse(order[0])
              ? 8
              : scenario == 'b2BusyDial' && i != int.parse(order[0])
              ? 5
              : 1,
        ),
      );
  int draws = 0;
  bool? lastDraw;

  @override
  bool hostNext() {
    draws++;
    return lastDraw = super.hostNext();
  }
}

class JVM {
  late Process p;
  void Function(int, String)? phase;
  int deliveryMs = 0;
  void Function(int, MethodCall)? radioCall;
  void Function(int, Map<String, Object?>, void Function())? listDelivery;
  final radioAcks = <(int, String), int>{};
  int? holdCloseOf;
  String Function(int, String)? clientAddress;
  void Function(int, String, Map)? observed;
  int seq = 0;
  // Observe only. Cross-slot writes are transport evidence, not proof of
  // a direct. Only the authenticated recipient can identify the sample.
  final supplied = <(int, int), int>{};
  final cross = <(int, int), int>{};
  final states = <int, Map>{};
  DateTime? freeze;
  final blockedSources = <int>{};
  bool delayNext = false;
  bool cut = false;
  String? failNext;
  int injected = 0;
  RelayProbe? relay;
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
    phase?.call(n, codec.decodeMethodCall(b).method);
    final probe = relay;
    if (probe != null) {
      final error = await probe.before(n, kind, codec.decodeMethodCall(b));
      if (error != null) return error;
    }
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
    if (kind != 'p9') {
      final result = await send(n, kind, b);
      if (reentryCase || scenario == 'b2Four') {
        final method = codec.decodeMethodCall(b).method;
        if (const {'stopAll', 'closeSharedInvite'}.contains(method) &&
            codec.decodeEnvelope(result) == true) {
          final key = (n, method);
          radioAcks[key] = (radioAcks[key] ?? 0) + 1;
        }
      }
      probe?.after(n, codec.decodeMethodCall(b), result);
      return result;
    }
    final call = codec.decodeMethodCall(b);
    if (holdCloseOf == n && call.method == 'closeLink') {
      note('closeLinkDelayMs=250');
      await Future<void>.delayed(const Duration(milliseconds: 250));
    }
    if (call.method == 'receive' && deliveryMs > 0) {
      await Future<void>.delayed(Duration(milliseconds: deliveryMs));
    }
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
          if (timed && call.method == 'receive') {
            final slot = call.arguments['slot'] as int;
            final path = (n, slot);
            if (call.arguments['time'] != null) {
              supplied[path] = (supplied[path] ?? 0) + 1;
            }
            if ((payload['slots'] as List).contains(1 - slot)) {
              cross[path] = (cross[path] ?? 0) + 1;
            }
          }
          final prev = states[n]?['peers'] as List? ?? const [];
          states[n] = payload;
          observed?.call(n, call.method, payload);
          if (payload['sas'] != null) phase?.call(n, 'sas');
          if (payload['connected'] == true &&
              (payload['peers'] as List).length > prev.length) {
            phase?.call(n, 'auth');
          }
        }
      } on PlatformException catch (error) {
        if (error.code == 'SHARED_OUTING_RECEIVE_FAILED') {
          phase?.call(n, 'receiveFailed');
        }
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
            if (r.first.startsWith('m')) {
              phase?.call(int.parse(r.first.substring(1)), 'advertised');
              return;
            }
            if (r.first.startsWith('e')) {
              if (phase != null) {
                final event = codec.decodeEnvelope(env) as Map;
                if (event['type'] == 'group_formed' ||
                    event['type'] == 'peers_updated' &&
                        event['peer_count'] > 0) {
                  phase!(int.parse(r.first.substring(1)), event['type']);
                }
              }
              final evt = Map<String, Object?>.from(
                codec.decodeEnvelope(env) as Map,
              );
              final redirect = clientAddress;
              if (redirect != null &&
                  evt['type'] == 'group_formed' &&
                  evt['role'] == 'client') {
                evt['group_owner_host'] = redirect(
                  int.parse(r.first.substring(1)),
                  evt['group_owner_host'] as String,
                );
              }
              void deliver() => events[r.first]!.add(evt);
              final hook = listDelivery;
              if (hook != null &&
                  evt['type'] == 'peers_updated' &&
                  (evt['peer_count'] as int) > 0) {
                hook(int.parse(r.first.substring(1)), evt, deliver);
              } else {
                deliver();
              }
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
      final call = codec.decodeMethodCall(data);
      radioCall?.call(n, call);
      final method = call.method;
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
  late final retry = ObservedRetry(i);
  final age = Stopwatch()..start();
  int offset = 0;
  Phone(this.jvm, this.i) {
    for (final kind in ['p9', 'radio']) {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMessageHandler('$kind$i', (b) => jvm.inspect(i, kind, b!));
    }
    final rx = jvm.events['e$i'] =
        StreamController<Map<String, Object?>>.broadcast();
    o = SharedOutingController(
      channel: MethodChannel('p9$i'),
      elapsedMillis: scenario == 'b5Fast'
          ? () => age.elapsedMilliseconds + offset
          : null,
      // Reproduce two ordinary, unlucky draws (both owners, then both
      // scanners) if the authenticated successor roles are ever discarded.
      // Only retry jitter/role draws are seeded. Keys and SAS stay random.
      retry: scenario == 'collision'
          ? SharedOutingRetry(Random([3, 5, 9][i]))
          : scenario == 'b4Restart'
          ? SharedOutingRetry(Random(i + 1))
          : scenario.startsWith('b2') || scenario == 'b6Back'
          ? retry
          : null,
      platform: Radio(MethodChannel('radio$i'), rx),
      readLiveFix: () => scenario == "b3Gps"
          ? provider?.call()
          : timed &&
                (observation == null ||
                    DateTime.now().difference(observation!) >
                        const Duration(seconds: 15))
          ? null
          : TrackPoint(
              lat: lat / 1e7,
              lon: lon / 1e7,
              ts: observation ?? DateTime.now(),
              accuracyM: 4,
              segment: 1,
            ),
      runtimePulse: () async {
        pulses++;
      },
    );
  }
  // A read is not a GPS observation. In B3 only a new observation advances
  // support. A stationary update need not create a history vertex.
  TrackPoint? Function()? provider;
  DateTime? observation;
  void support() => observation = DateTime.now();
  int pulses = 0, step = 0;
  String? previousIdentity;
  String get label => 'ABCD'[i];
  int get lat =>
      (remoteSite ? 462500000 : 452500000) +
      (i - 1) * 2600 +
      (i + 1) * step * 126;
  int get lon => 107500000 + (i - 1) * 3200 - (i + 2) * step * 97;
  Map get state => jvm.states[i]!;
  void move() {
    step++;
    if (timed) support();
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
      observation ?? DateTime.now(),
    );
  }
}

// Observe the MethodChannel boundary. Only withhold a cleanup request or
// delay a receive. Never manufacture a successful result or a P9 frame.
class RelayProbe {
  RelayProbe(this.owner, this.client, this.back, this.fault);
  final Phone owner, client, back;
  final String fault;
  final opening = <int, int>{};
  bool privateOnly = true, overlap = false, held = false, bothSent = false;
  int dropped = 0, busy = 0, blocked = 0, confirmed = 0;
  Object? pending;
  int? fallback;
  bool same = true;
  Phone get target => fault == 'b2BusyDial' ? client : owner;
  Future<ByteData?> before(int n, String kind, MethodCall call) async {
    final m = call.method;
    if (kind == 'p9') {
      if (m == 'open') {
        privateOnly &= call.arguments['admission'] == false;
        if (n != owner.i) {
          final p = n == client.i ? client : back;
          opening[n] = p.o.framesOut;
        }
      }
      if (m == 'closeLink' && opening.containsKey(n)) {
        dropped++;
        note(
          'privateLinkClosed returning=${n == back.i} firstVerified=${owner.o.connected}',
        );
      }
      if (fault == 'b2Early' && n == owner.i && m == 'receive' && !held) {
        held = true;
        // The first commitment reached the new owner. Expose DNS-SD to
        // the old owner and wait for both actual TCP writes before P9.
        await owner.jvm.command(back.i, 'away', 0);
        final clock = Stopwatch()..start();
        while (clock.elapsedMilliseconds < 4500 &&
            ![back, client].every(
              (p) => opening.containsKey(p.i) && p.o.framesOut > opening[p.i]!,
            )) {
          await Future<void>.delayed(const Duration(milliseconds: 10));
        }
        await Future<void>.delayed(const Duration(milliseconds: 400));
        bothSent =
            !owner.o.connected &&
            [back, client].every(
              (p) => opening.containsKey(p.i) && p.o.framesOut > opening[p.i]!,
            );
        note('beforeFirstAuth bothSent=$bothSent dropped=$dropped');
      }
      return null;
    }
    if (m == 'openSharedInvite') privateOnly = false;
    if (n != target.i) return null;
    if (m == 'startSharedOutingRadio' && pending != null) overlap = true;
    if (m == 'stopAll') {
      final id = call.arguments['sessionId'];
      if (pending != null) same &= pending == id;
      final count = fault == 'b2Fence'
          ? 2
          : fault == 'b2Clean'
          ? 1
          : 0;
      if (blocked < count) {
        pending = id;
        blocked++;
        note('stopAll withheld=$blocked same=$same');
        return codec.encodeErrorEnvelope(code: 'channel-error');
      }
    }
    return null;
  }

  void after(int n, MethodCall call, ByteData result) {
    if (n != target.i) return;
    try {
      final ok = codec.decodeEnvelope(result);
      if (call.method == 'stopAll' && pending != null && ok == true) {
        confirmed++;
        pending = null;
      }
    } on PlatformException catch (e) {
      if (e.details == 2 &&
          [
            'P2P_CREATE_GROUP_FAILED',
            'CONNECT_PEER_FAILED_2',
          ].contains(e.code)) {
        busy++;
        pending = call.arguments['sessionId'];
        fallback = target.retry.draws;
        note('busy=${call.method} code=2');
      }
    }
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
