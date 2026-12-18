import 'dart:io';

class WindowsKdfHandoff {
  WindowsKdfHandoff(String executablePath, String config) {
    throw UnsupportedError('Windows KDF startup is unavailable');
  }

  String get path =>
      throw UnsupportedError('Windows KDF startup is unavailable');
  void trackChild(Process process) {}
  void serve() {}
  bool ownsRpcListener(int port) => false;
  void closeStartup() {}
}
