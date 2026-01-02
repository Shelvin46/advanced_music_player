import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import 'advanced_music_player_platform_interface.dart';

/// An implementation of [AdvancedMusicPlayerPlatform] that uses method channels.
class MethodChannelAdvancedMusicPlayer extends AdvancedMusicPlayerPlatform {
  /// The method channel used to interact with the native platform.
  @visibleForTesting
  final methodChannel = const MethodChannel('advanced_music_player');

  @override
  Future<String?> getPlatformVersion() async {
    final version = await methodChannel.invokeMethod<String>(
      'getPlatformVersion',
    );
    return version;
  }
}
