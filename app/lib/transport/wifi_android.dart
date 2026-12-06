import 'package:flutter/services.dart';
import 'package:obd_transport/obd_transport.dart';

const _net = MethodChannel('rogue/network');

/// Wi-Fi adapter on Android. Before connecting, binds the app to the Wi-Fi
/// network (which has no internet) so Android does not send the connection
/// over mobile data. Releases the binding on close. See WifiBindChannel.kt.
class AndroidWifiTransport extends TcpTransport {
  AndroidWifiTransport(super.endpoint);

  @override
  Future<void> open({Duration timeout = const Duration(seconds: 10)}) async {
    try {
      await _net.invokeMethod<bool>('bindWifi');
    } catch (_) {
      // Not fatal: phones that already route to the adapter still work.
    }
    await super.open(timeout: timeout);
  }

  @override
  Future<void> close() async {
    await super.close();
    try {
      await _net.invokeMethod<void>('unbind');
    } catch (_) {}
  }
}
