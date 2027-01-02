part of 'map_page.dart';

// A fresh provider owns a single native lease and cannot reuse image keys
// from an earlier grant. Android owns HTTP caching and aborts active calls.
class _WifiBasemapProvider extends TileProvider {
  _WifiBasemapProvider(this.stillVisible);

  static const _channel = MethodChannel('convoy_mesh/wifi_basemap');
  static const _controlTimeout = Duration(seconds: 2);
  static int _nextLease = 0;
  final int _lease = ++_nextLease;
  final bool Function() stillVisible;
  bool _closed = false;

  static Future<T?> _invoke<T>(String method, [Object? arguments]) async {
    try {
      final timeout = method == 'tile'
          ? const Duration(seconds: 12)
          : _controlTimeout;
      return await _channel.invokeMethod<T>(method, arguments).timeout(timeout);
    } on PlatformException {
      return null;
    } on MissingPluginException {
      return null;
    } on TimeoutException {
      return null;
    }
  }

  static Future<bool> available() async =>
      await _invoke<bool>('available') == true;
  Future<bool> open() async => await _invoke<bool>('open', _lease) == true;
  Future<void> openAttribution() => _invoke<void>('attribution');

  @override
  ImageProvider getImage(coordinates, TileLayer options) =>
      _WifiTileImage(() async {
        if (_closed || !stillVisible()) return null;
        final bytes = await _invoke<Uint8List>('tile', {
          'lease': _lease,
          'z': coordinates.z,
          'x': coordinates.x,
          'y': coordinates.y,
        });
        return _closed || !stillVisible() ? null : bytes;
      });

  @override
  void dispose() {
    if (_closed) return;
    _closed = true;
    unawaited(_invoke<void>('close', _lease));
    super.dispose();
  }
}

class _WifiTileImage extends ImageProvider<_WifiTileImage> {
  const _WifiTileImage(this.load);

  final Future<Uint8List?> Function() load;

  @override
  Future<_WifiTileImage> obtainKey(ImageConfiguration configuration) =>
      SynchronousFuture(this);

  @override
  ImageStreamCompleter loadImage(
    _WifiTileImage key,
    ImageDecoderCallback decode,
  ) => MultiFrameImageStreamCompleter(codec: key._decode(decode), scale: 1);

  Future<ui.Codec> _decode(ImageDecoderCallback decode) async {
    final bytes = await load();
    if (bytes != null) {
      try {
        return await decode(await ui.ImmutableBuffer.fromUint8List(bytes));
      } catch (_) {
        // Missing or malformed tiles leave the local map layers usable.
      }
    }
    return decode(
      await ui.ImmutableBuffer.fromUint8List(TileProvider.transparentImage),
    );
  }
}
