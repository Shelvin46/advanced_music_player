import 'package:flutter/services.dart';
import 'package:flutter/foundation.dart';
import 'package:file_picker/file_picker.dart';
import 'dart:async';
import 'package:permission_handler/permission_handler.dart';
import 'dart:io';

export 'player_widgets.dart';

class AdvancedMusicPlayer {
  // Singleton instance
  static final AdvancedMusicPlayer _instance = AdvancedMusicPlayer._internal();
  factory AdvancedMusicPlayer() => _instance;
  AdvancedMusicPlayer._internal();

  final MethodChannel _channel = const MethodChannel('advanced_music_player');

  List<AudioTrack> _queue = [];
  int _currentIndex = -1;
  bool _isShuffleEnabled = false;
  RepeatMode _repeatMode = RepeatMode.none;

  // State Management
  final ValueNotifier<AudioTrack?> currentTrackNotifier = ValueNotifier(null);

  final _positionController = StreamController<Duration>.broadcast();
  Stream<Duration> get positionStream => _positionController.stream;

  final _playerStateController = StreamController<PlayerState>.broadcast();
  Stream<PlayerState> get playerStateStream => _playerStateController.stream;

  final _durationController = StreamController<Duration>.broadcast();
  Stream<Duration> get durationStream => _durationController.stream;

  Timer? _pollingTimer;
  bool _isPlaying = false;

  // Public getter for current state
  bool get isPlaying => _isPlaying;

  /// Initialize the music player service.
  /// Must be called before using any other methods.
  Future<void> initialize() async {
    _channel.setMethodCallHandler((call) async {
      switch (call.method) {
        case 'onPlaybackComplete':
          await _handlePlaybackComplete();
          break;
        case 'onPlayerStateChanged':
          final state = call.arguments as String?;
          _handlePlayerStateChange(state);
          break;
        case 'onNextTrack':
          await next();
          break;
        case 'onPreviousTrack':
          await previous();
          break;
        case 'onPlayerError':
          if (kDebugMode) {
            print("Player Error: ${call.arguments}");
          }
          _playerStateController.add(PlayerState.stopped);
          _isPlaying = false;
          _stopPolling();
          break;
      }
    });
  }

  void _handlePlayerStateChange(String? state) {
    if (state == null) return;
    switch (state) {
      case 'buffering':
        _playerStateController.add(PlayerState.buffering);
        break;
      case 'playing':
        _isPlaying = true;
        _playerStateController.add(PlayerState.playing);
        _refreshDuration();
        _startPolling();
        break;
      case 'paused':
        _isPlaying = false;
        _playerStateController.add(PlayerState.paused);
        _stopPolling();
        break;
      case 'stopped':
      case 'completed':
        _isPlaying = false;
        _playerStateController.add(PlayerState.stopped);
        _stopPolling();
        break;
    }
  }

  Future<void> _handlePlaybackComplete() async {
    if (_repeatMode == RepeatMode.one) {
      await play(); // Replay current
    } else {
      await next();
    }
  }

  void _startPolling() {
    _pollingTimer?.cancel();
    _pollingTimer = Timer.periodic(const Duration(milliseconds: 200), (
      _,
    ) async {
      // Only poll if we think we are playing to save resources
      // but native might have paused. The state listener handles that sync.
      if (_isPlaying) {
        final posMs = await getPosition();
        _positionController.add(Duration(milliseconds: posMs));
      }
    });
  }

  void _stopPolling() {
    _pollingTimer?.cancel();
  }

  Future<void> _refreshDuration() async {
    final durationMs = await getDuration();
    if (durationMs > 0) {
      _durationController.add(Duration(milliseconds: durationMs));
    }
  }

  /// Play a list of tracks.
  Future<void> setQueue(List<AudioTrack> tracks, {int initialIndex = 0}) async {
    _queue = List.from(tracks);
    _currentIndex = initialIndex;
    if (_queue.isNotEmpty &&
        _currentIndex >= 0 &&
        _currentIndex < _queue.length) {
      await _playTrack(_queue[_currentIndex]);
    }
  }

  /// Add tracks to queue
  void addToQueue(List<AudioTrack> tracks) {
    _queue.addAll(tracks);
  }

  Future<void> _playTrack(AudioTrack track) async {
    currentTrackNotifier.value = track;
    // Reset duration on new track
    _durationController.add(Duration.zero);
    await playUrl(
      track.source,
      title: track.title,
      artist: track.artist,
      artworkUrl: track.artworkUrl,
    );
  }

  /// Play a single URL or Local File path directly (clears queue).
  Future<void> playUrl(
    String url, {
    String? title,
    String? artist,
    String? artworkUrl,
  }) async {
    _isPlaying = true; // Optimistic
    _playerStateController.add(PlayerState.buffering); // Indicate loading
    // _stopPolling(); // Don't poll while loading
    // Actually we can keep polling or wait for 'playing' event.
    // Native will send 'buffering' then 'playing'.

    await _channel.invokeMethod('playUrl', {
      'url': url,
      'title': title,
      'artist': artist,
      'artworkUrl': artworkUrl,
    });

    // We don't manually set playing here anymore, we wait for native event.
  }

  Future<void> play() async {
    await _channel.invokeMethod('play');
    // Optimistic updates are fine, but relying on events is safer for 'buffering' checks.
  }

  Future<void> pause() async {
    await _channel.invokeMethod('pause');
  }

  Future<void> stop() async {
    await _channel.invokeMethod('stop');
    _positionController.add(Duration.zero);
  }

  Future<void> seek(Duration position) async {
    // When seeking, we might buffer slightly.
    _positionController.add(position);
    await _channel.invokeMethod('seek', {'position': position.inMilliseconds});
  }

  Future<void> next() async {
    if (_queue.isEmpty) return;

    if (_isShuffleEnabled) {
      // Pick random index
      _currentIndex =
          (_currentIndex + 1 + DateTime.now().millisecond) % _queue.length;
    } else {
      if (_currentIndex < _queue.length - 1) {
        _currentIndex++;
      } else if (_repeatMode == RepeatMode.all) {
        _currentIndex = 0;
      } else {
        // End of queue -> Stop
        await stop();
        return;
      }
    }
    await _playTrack(_queue[_currentIndex]);
  }

  Future<void> previous() async {
    if (_queue.isEmpty) return;

    // Logic: if current position > 3 sec, replay current.
    // Since we don't have instant access to position here synchronously, we simplify.
    // Ideally we check last known position.

    if (_currentIndex > 0) {
      _currentIndex--;
    } else if (_repeatMode == RepeatMode.all) {
      _currentIndex = _queue.length - 1;
    } else {
      await stop();
      return;
    }
    await _playTrack(_queue[_currentIndex]);
  }

  void setShuffleMode(bool enabled) {
    _isShuffleEnabled = enabled;
  }

  void setRepeatMode(RepeatMode mode) {
    _repeatMode = mode;
  }

  Future<void> seekForward(Duration interval) async {
    final currentPositionMs = await getPosition();
    await seek(Duration(milliseconds: currentPositionMs) + interval);
  }

  Future<void> seekBackward(Duration interval) async {
    final currentPositionMs = await getPosition();
    final newPos = Duration(milliseconds: currentPositionMs) - interval;
    await seek(newPos < Duration.zero ? Duration.zero : newPos);
  }

  Future<int> getPosition() async {
    try {
      final position = await _channel.invokeMethod<int>('getPosition');
      return position ?? 0;
    } catch (e) {
      return 0;
    }
  }

  Future<int> getDuration() async {
    try {
      final duration = await _channel.invokeMethod<int>('getDuration');
      return duration ?? 0;
    } catch (e) {
      return 0;
    }
  }

  /// Get all audio files from device (MediaStore/MPMediaLibrary)
  Future<List<AudioTrack>> getSystemAudioFiles() async {
    try {
      final List<dynamic>? result = await _channel.invokeListMethod(
        'getSystemAudioFiles',
      );
      if (result != null) {
        return result.map((item) {
          final map = Map<String, dynamic>.from(item);
          return AudioTrack(
            source: map['path'] ?? '',
            title: map['title'] ?? 'Unknown',
            artist: map['artist'] ?? 'Unknown',
          );
        }).toList();
      }
    } catch (e) {
      if (kDebugMode) {
        print("Error getting system audio files: $e");
      }
    }
    return [];
  }

  /// Request storage/audio permission logic for Android.
  /// Returns true if permission is granted.
  Future<bool> requestStoragePermission() async {
    if (!Platform.isAndroid) return true;

    // Check for Android 13+ (Audio)
    final audioStatus = await Permission.audio.status;
    if (audioStatus.isGranted) return true;

    // Request Audio (Android 13+)
    final audioResult = await Permission.audio.request();
    if (audioResult.isGranted) return true;

    // Fallback for older Android versions (Storage)
    final storageStatus = await Permission.storage.request();
    return storageStatus.isGranted;
  }

  /// Pick audio files from the device.
  Future<List<AudioTrack>> pickAudioFiles() async {
    try {
      FilePickerResult? result = await FilePicker.platform.pickFiles(
        type: FileType.custom,
        allowedExtensions: ['mp3', 'm4a', 'wav', 'aac', 'flac', 'ogg'],
        allowMultiple: true,
      );

      if (result != null) {
        return result.paths
            .where((path) => path != null)
            .map(
              (path) => AudioTrack(
                source: path!,
                title: path.split('/').last,
                artist: 'Local File',
              ),
            )
            .toList();
      }
    } catch (e) {
      if (kDebugMode) {
        print("Error picking files: $e");
      }
      // Fallback or rethrow if needed, but for now just return empty list to avoid crash
    }
    return [];
  }

  void dispose() {
    _pollingTimer?.cancel();
    _positionController.close();
    _playerStateController.close();
    _durationController.close();
  }
}

class AudioTrack {
  final String source; // URL or File path
  final String title;
  final String artist;
  final String artworkUrl;

  AudioTrack({
    required this.source,
    required this.title,
    required this.artist,
    this.artworkUrl = '',
  });
}

enum RepeatMode { none, all, one }

enum PlayerState { stopped, playing, paused, buffering }
