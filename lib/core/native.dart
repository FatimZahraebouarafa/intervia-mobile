import 'package:flutter/services.dart';

class NativeFile {
  final String name, mime;
  final Uint8List bytes;
  const NativeFile(this.name, this.mime, this.bytes);
}

class NativeBridge {
  static const channel = MethodChannel('intervia/native');
  static Future<NativeFile?> pick({required bool photo}) async {
    final result = await channel.invokeMapMethod<String, dynamic>('pick', {
      'photo': photo,
    });
    if (result == null) return null;
    return NativeFile(
      result['name'] as String,
      result['mime'] as String,
      result['bytes'] as Uint8List,
    );
  }

  static Future<void> permissions(bool camera) async {
    if (await channel.invokeMethod<bool>('permissions', {'camera': camera}) !=
        true) {
      throw PlatformException(
        code: 'PERMISSION',
        message: 'Autorisation microphone/caméra refusée.',
      );
    }
  }

  static Future<int?> camera(bool share) =>
      channel.invokeMethod<int>('camera', {'share': share});
  static Future<void> startAudio() => channel.invokeMethod<void>('startAudio');
  static Future<void> play(Uint8List data) =>
      channel.invokeMethod<void>('play', data);
  static Future<void> flush() => channel.invokeMethod<void>('flush');
  static Future<void> stop() => channel.invokeMethod<void>('stop');
  static Future<void> mute(bool mute) =>
      channel.invokeMethod<void>('mute', mute);
}
