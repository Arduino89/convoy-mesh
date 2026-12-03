import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  final adapter = File(
    'android/app/src/main/kotlin/com/example/convoy_mesh/'
    'ConvoyWifiDirectLabAdapter.kt',
  ).readAsStringSync();

  // The Flutter bridge fakes cannot observe calls inside WifiP2pManager.
  // Guard the native call sequence here without requiring a Wi-Fi P2P radio.
  test('native connect leaves discovery teardown to Android', () {
    final connect = _method(adapter, 'handleConnectPeer');

    expect(connect, contains(RegExp(r'\bmanager\.connect\s*\(')));
    expect(connect, isNot(contains(RegExp(r'\.stopPeerDiscovery\s*\('))));
  });

  test(
    'native autonomous group uses the existing LAB lease and advertised code',
    () {
      final create = _method(adapter, 'handleCreateOwnerGroup');
      expect(
        create,
        stringContainsInOrder([
          'id != backgroundSessionId',
          'checkP2pPreflight()',
          'session.hostCode = room',
          'updateNameAdvertisement(',
          'session.advertisedCode != room',
          'manager.createGroup(channel, it)',
          'requestCurrentConnectionInfo(session)',
        ]),
      );
      expect(create, isNot(contains('stopAllInternal()')));
    },
  );

  test('cached-engine Activity keeps one LAB channel registration', () {
    final main = File(
      'android/app/src/main/kotlin/com/example/convoy_mesh/MainActivity.kt',
    ).readAsStringSync();
    expect(
      main,
      stringContainsInOrder([
        'val newEngine = registeredEngine !== flutterEngine',
        'val wifiAdapter = if (newEngine)',
        'it.registerChannels(flutterEngine.dartExecutor.binaryMessenger)',
        'else checkNotNull(engineWifiAdapter)',
        'wifiAdapter.attachHost(this)',
      ]),
    );
    expect(main, contains('wifiDirectLabAdapter?.detachHost(this)'));
    final detach = adapter.substring(
      adapter.indexOf('    fun detachHost('),
      adapter.indexOf('    override fun onListen('),
    );
    expect(
      detach,
      stringContainsInOrder([
        'if (activity !== host) return',
        'activity = null',
        'stopAllInternal(id)',
        '"session_ended" to true',
      ]),
    );
    expect(detach, isNot(contains('eventSink = null')));
  });

  test('native Stop cancels the pending reply and requests P2P cleanup', () {
    final stop = _method(adapter, 'stopAllInternal');

    expect(
      stop,
      stringContainsInOrder([
        'p2pSession?.invalidate()',
        'cancelPendingP2pActions()',
        'app.unregisterReceiver(receiver)',
        'WifiDirectLabService.stop(app, sessionId)',
        'releaseP2p(manager, channel',
        'pendingCleanup = cleanup',
        'cleanup.run(::reply)',
      ]),
    );
    expect(stop, contains('radioReleased && leaseReleased'));
    expect(stop, contains('P2P_CLEANUP_INCOMPLETE'));
    expect(stop, contains('if (!cleared) finish(false)'));
    expect(
      stop,
      contains('val hadP2pSession = p2pSession != null || p2pChannel != null'),
    );
    final release = _method(adapter, 'releaseP2p');
    expect(
      release,
      stringContainsInOrder([
        'manager.stopPeerDiscovery(channel, null)',
        'manager.cancelConnect(channel, null)',
        'onBusyRetry = {}',
        'manager.removeGroup(channel, it)',
        'manager.requestGroupInfo(channel)',
      ]),
    );
    expect(release, contains('if (group == null) "absent"'));
    expect(
      _method(adapter, 'cancelPendingP2pActions'),
      stringContainsInOrder([
        'pendingDiscoverResult?.error("DISCOVERY_CANCELLED"',
        'pendingDiscoverResult = null',
        'pendingConnectResult?.error("CONNECT_CANCELLED"',
        'pendingConnectResult = null',
      ]),
    );
  });

  test(
    'native transport recovery cancels old actions while keeping the LAB lease',
    () {
      final reset = _method(adapter, 'resetP2pTransport');
      expect(
        reset,
        stringContainsInOrder([
          'session.resetTransport()',
          'cancelPendingP2pActions()',
        ]),
      );
      expect(reset, isNot(contains('stopBackgroundLab()')));
      expect(reset, isNot(contains('stopAllInternal()')));
    },
  );

  test('native discovery sets up the name before selecting one scan path', () {
    final discover = _method(adapter, 'handleDiscoverPeers');
    expect(
      discover,
      stringContainsInOrder([
        'pendingDiscoverResult = result',
        'updateNameAdvertisement(',
        'discoverConvoyNames(',
        'if (outcome == "timed_out")',
        'endSession(session, "dns_sd_callback_timed_out")',
        'else if (outcome == "accepted" || !current())',
        'manager.discoverPeers(channel, it)',
      ]),
    );
    final advertise = _method(adapter, 'updateNameAdvertisement');
    expect(advertise, isNot(contains('clearLocalServices(')));
    expect(advertise, contains('manager.removeLocalService('));
    final peers = _method(adapter, 'requestCurrentPeers');
    expect(peers, isNot(contains('discoverConvoyNames(')));
  });
}

String _method(String source, String name) {
  final start = source.indexOf('    private fun $name(');
  return source.substring(start, source.indexOf('\n    }', start));
}
