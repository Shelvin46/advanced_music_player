import 'package:plugin_platform_interface/plugin_platform_interface.dart';

import 'advanced_music_player_method_channel.dart';

abstract class AdvancedMusicPlayerPlatform extends PlatformInterface {
  /// Constructs a AdvancedMusicPlayerPlatform.
  AdvancedMusicPlayerPlatform() : super(token: _token);

  static final Object _token = Object();

  static AdvancedMusicPlayerPlatform _instance =
      MethodChannelAdvancedMusicPlayer();

  /// The default instance of [AdvancedMusicPlayerPlatform] to use.
  ///
  /// Defaults to [MethodChannelAdvancedMusicPlayer].
  static AdvancedMusicPlayerPlatform get instance => _instance;

  /// Platform-specific implementations should set this with their own
  /// platform-specific class that extends [AdvancedMusicPlayerPlatform] when
  /// they register themselves.
  static set instance(AdvancedMusicPlayerPlatform instance) {
    PlatformInterface.verifyToken(instance, _token);
    _instance = instance;
  }

  Future<String?> getPlatformVersion() {
    throw UnimplementedError('platformVersion() has not been implemented.');
  }
}
