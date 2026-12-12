import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:convoy_mesh/services/beta_diagnostics.dart';
import 'package:convoy_mesh/services/detailed_diagnostic_upload.dart';
import 'package:flutter_test/flutter_test.dart';

const _token = 'phc_synthetic_local_only_do_not_use_remotely';

void main() {
  test(
    'actual beta sender classifies bounded replies and aborts before the body',
    () async {
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => server.close(force: true));
      final endpoint = Uri.parse('http://127.0.0.1:${server.port}/batch/');
      var status = 200;
      var response = '{"status":"Ok"}';
      var count = 0;
      server.listen((request) async {
        count++;
        expect(request.uri.path, '/batch/');
        final data = jsonDecode(await utf8.decoder.bind(request).join()) as Map;
        expect(data['token'], _token);
        expect(data['batch'], [
          {'event': 'cm_diag_synthetic'},
        ]);
        request.response.headers.contentType = response.startsWith('{')
            ? ContentType.json
            : ContentType.html;
        request.response
          ..statusCode = status
          ..write(response);
        await request.response.close();
      });
      Future<BetaBatchResult> send({
        bool Function()? allowed,
        Future<bool> Function()? validated,
      }) => DetailedDiagnosticUploadSender.sendBetaBatch(
        [
          {'event': 'cm_diag_synthetic'},
        ],
        _token,
        allowed ?? () => true,
        validated ?? () async => true,
        loopback: endpoint,
      );

      for (final (code, body, expected) in [
        (200, '{"status":"Ok"}', BetaBatchResult.accepted),
        (200, '{"status":1,"quota_limited":[]}', BetaBatchResult.accepted),
        (200, '{"status":1,"quota_limited":["events"]}', BetaBatchResult.quota),
        (200, '{"status":1,"quota_limited":"events"}', BetaBatchResult.quota),
        (200, '{"status":1,"quota_limited":true}', BetaBatchResult.quota),
        (200, '{"status":0}', BetaBatchResult.retry),
        (200, '{"status":1', BetaBatchResult.retry),
        (200, 'x' * 8193, BetaBatchResult.retry),
        (400, '{"error":"invalid event"}', BetaBatchResult.rejected),
        (422, '{"error":"invalid event"}', BetaBatchResult.rejected),
        (400, '<html>proxy error</html>', BetaBatchResult.retry),
        (404, '', BetaBatchResult.retry),
        (405, '', BetaBatchResult.retry),
        (407, '', BetaBatchResult.retry),
        (401, '', BetaBatchResult.credentials),
        (403, '', BetaBatchResult.credentials),
        (413, '', BetaBatchResult.tooLarge),
        (429, '', BetaBatchResult.retry),
        (503, '', BetaBatchResult.retry),
      ]) {
        status = code;
        response = body;
        expect(await send(), expected, reason: 'response code $code');
      }
      final before = count;
      final checking = Completer<void>();
      final resume = Completer<void>();
      var permitted = true;
      final inFlight = send(
        allowed: () => permitted,
        validated: () async {
          checking.complete();
          await resume.future;
          return true;
        },
      );
      await checking.future;
      permitted = false;
      resume.complete();
      expect(await inFlight, BetaBatchResult.retry);
      expect(count, before);
      expect(await send(allowed: () => false), BetaBatchResult.retry);
      expect(count, before);
    },
  );

  test(
    'loopback drain freezes retries, quarantines only the bad row and resumes past it',
    () async {
      final directory = await Directory.systemTemp.createTemp('diag-http-');
      addTearDown(() => directory.delete(recursive: true));
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => server.close(force: true));
      final endpoint = Uri.parse('http://127.0.0.1:${server.port}/batch/');
      var respond = 'quota';
      var requests = 0;
      final accepted = <String>{};
      final initial = <String>[];
      server.listen((request) async {
        final encoded = await utf8.decoder.bind(request).join();
        final rows = (jsonDecode(encoded)['batch'] as List).cast<Map>();
        requests++;
        if (respond == 'quota') {
          initial.add(encoded);
          request.response.write('{"status":1,"quota_limited":["events"]}');
        } else if (respond == 'auth') {
          request.response.statusCode = 401;
        } else if (rows.any((row) => row['properties']['seq_no'] == 7)) {
          request.response.statusCode = 400;
          request.response.headers.contentType = ContentType.json;
          request.response.write('{"error":"invalid event"}');
        } else {
          for (final row in rows) {
            accepted.add(row['uuid'] as String);
          }
          request.response.write('{"status":1}');
        }
        await request.response.close();
      });
      var online = false;
      Future<BetaDiagnostics> open() async {
        final recorder = BetaDiagnostics(
          validatedInternet: () async => online,
          send: (rows, permitted) =>
              DetailedDiagnosticUploadSender.sendBetaBatch(
                rows,
                _token,
                permitted,
                () async => online,
                loopback: endpoint,
              ),
        );
        await recorder.initialize(directory: directory);
        return recorder;
      }

      var recorder = await open();
      expect(recorder.enable('demo-http', upload: true), isTrue);
      for (var index = 0; index < 249; index++) {
        recorder.record(BetaDiagnosticEvent.lifecycle, {'state': 'paused'});
      }
      online = true;
      await recorder.sync();
      expect(recorder.pending, 250);
      expect(recorder.sendPaused, BetaBatchResult.quota);
      expect(requests, 1);
      await recorder.sync();
      expect(requests, 1);
      await recorder.sync(retryPaused: true);
      expect(initial, hasLength(2));
      expect(initial.first, initial.last);
      respond = 'auth';
      await recorder.sync(retryPaused: true);
      expect(recorder.sendPaused, BetaBatchResult.credentials);
      expect(recorder.pending, 250);
      recorder.dispose();

      online = false;
      recorder = await open();
      online = true;
      expect(recorder.sendPaused, BetaBatchResult.credentials);
      respond = 'accept-valid';
      final before = requests;
      await recorder.sync(retryPaused: true);
      expect(requests - before, lessThanOrEqualTo(12));
      await recorder.sync();
      expect(recorder.sendPaused, isNull);
      expect(recorder.pending, 0);
      expect(recorder.rejected, 1);
      expect(accepted, hasLength(249));
      final export = await recorder.exportJsonl();
      expect(export.split('\n'), hasLength(251));
      expect(await recorder.revoke(), isTrue);
      recorder.dispose();
    },
  );

  test(
    'private configuration is opt-in and resumes the LAB journal on reopening',
    () async {
      final directory = await Directory.systemTemp.createTemp('diag-reopen-');
      addTearDown(() => directory.delete(recursive: true));
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => server.close(force: true));
      final endpoint = Uri.parse('http://127.0.0.1:${server.port}/batch/');
      final received = <Map>[];
      server.listen((request) async {
        final body = jsonDecode(await utf8.decoder.bind(request).join()) as Map;
        expect(body['token'], _token);
        received.addAll((body['batch'] as List).cast<Map>());
        request.response.write('{"status":1}');
        await request.response.close();
      });
      var online = false;
      Future<bool> validated() async => online;
      expect(
        BetaDiagnostics.configuredSender(
          enabled: false,
          paused: false,
          token: _token,
          validatedInternet: validated,
          loopback: endpoint,
        ),
        isNull,
      );
      expect(
        BetaDiagnostics.configuredSender(
          enabled: true,
          paused: true,
          token: _token,
          validatedInternet: validated,
          loopback: endpoint,
        ),
        isNull,
      );
      expect(
        BetaDiagnostics.configuredSender(
          enabled: true,
          paused: false,
          token: '',
          validatedInternet: validated,
          loopback: endpoint,
        ),
        isNull,
      );
      expect(
        BetaDiagnostics.configuredSender(
          enabled: true,
          paused: false,
          token: _token,
          validatedInternet: validated,
        ),
        isNull,
      );
      Future<BetaDiagnostics> open(bool enabled) async {
        final recorder = BetaDiagnostics(
          validatedInternet: validated,
          send: BetaDiagnostics.configuredSender(
            enabled: enabled,
            paused: false,
            token: _token,
            validatedInternet: validated,
            loopback: endpoint,
          ),
        );
        await recorder.initialize(directory: directory);
        return recorder;
      }

      var recorder = await open(false);
      expect(recorder.enable('local-tester', upload: false), isTrue);
      recorder.startSession(transport: 'wifi_direct', role: 'client');
      recorder.record(BetaDiagnosticEvent.lifecycle, {'state': 'group_formed'});
      recorder.endSession();
      await recorder.flush();
      recorder.dispose();
      online = true;
      recorder = await open(true);
      expect(recorder.uploadAllowed, isFalse);
      await recorder.sync();
      expect(received, isEmpty);
      expect(await recorder.revoke(), isTrue);

      online = false;
      expect(recorder.enable('cloud-tester', upload: true), isTrue);
      recorder.startSession(transport: 'wifi_direct', role: 'client');
      recorder.record(BetaDiagnosticEvent.lifecycle, {'state': 'group_formed'});
      recorder.endSession();
      final expected = (await recorder.exportJsonl())
          .split('\n')
          .skip(1)
          .map((row) => jsonDecode(row))
          .toList();
      expect(received, isEmpty);
      recorder.dispose();
      online = true;
      recorder = await open(true);
      final deadline = Stopwatch()..start();
      while (recorder.pending != 0 &&
          deadline.elapsed < const Duration(seconds: 3)) {
        await Future<void>.delayed(const Duration(milliseconds: 10));
      }
      await recorder.flush();
      expect(recorder.pending, 0);
      expect(received, expected);
      await recorder.revoke();
      recorder.dispose();
    },
  );
}
