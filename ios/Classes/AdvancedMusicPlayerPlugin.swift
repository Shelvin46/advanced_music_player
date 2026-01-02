import Flutter
import UIKit
import AVFoundation
import MediaPlayer

public class AdvancedMusicPlayerPlugin: NSObject, FlutterPlugin {
  var channel: FlutterMethodChannel?
  var player: AVPlayer?
  var playerItem: AVPlayerItem?
  var timeObserver: Any?
  
  // Track metadata for NowPlayingInfo
  var currentTitle: String = ""
  var currentArtist: String = ""
  var currentArtworkUrl: String?

  public static func register(with registrar: FlutterPluginRegistrar) {
    let channel = FlutterMethodChannel(name: "advanced_music_player", binaryMessenger: registrar.messenger())
    let instance = AdvancedMusicPlayerPlugin()
    instance.channel = channel
    registrar.addMethodCallDelegate(instance, channel: channel)
  }
    
  public override init() {
      super.init()
      setupRemoteTransportControls()
      try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .default)
      try? AVAudioSession.sharedInstance().setActive(true)
  }

  public func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    switch call.method {
    case "playUrl":
        guard let args = call.arguments as? [String: Any],
              let urlString = args["url"] as? String,
              let url = URL(string: urlString) else {
            result(FlutterError(code: "INVALID_ARGUMENT", message: "URL is null or invalid", details: nil))
            return
        }
        let title = args["title"] as? String ?? "Unknown Title"
        let artist = args["artist"] as? String ?? "Unknown Artist"
        let artworkUrl = args["artworkUrl"] as? String
        
        playUrl(url: url, title: title, artist: artist, artworkUrl: artworkUrl)
        result(nil)
    case "play":
        player?.play()
        result(nil)
    case "pause":
        player?.pause()
        result(nil)
    case "stop":
        stop()
        result(nil)
    case "seek":
        guard let args = call.arguments as? [String: Any],
              let position = args["position"] as? Int else {
             result(FlutterError(code: "INVALID_ARGUMENT", message: "Position is null", details: nil))
             return
        }
        let time = CMTime(value: CMTimeValue(position), timescale: 1000)
        player?.seek(to: time)
        result(nil)
    case "getPosition":
        if let player = player {
            let time = player.currentTime()
            let milliseconds = Int(CMTimeGetSeconds(time) * 1000)
            result(milliseconds)
        } else {
            result(0)
        }
    case "getSystemAudioFiles":
        getSystemAudioFiles(result: result)
    case "getPlatformVersion":
      result("iOS " + UIDevice.current.systemVersion)
    default:
      result(FlutterMethodNotImplemented)
    }
  }

  private fun getSystemAudioFiles(result: @escaping FlutterResult) {
      MPMediaLibrary.requestAuthorization { status in
          if status == .authorized {
              let query = MPMediaQuery.songs()
              var audioList = [[String: Any]]()
              if let items = query.items {
                  for item in items {
                      if let url = item.assetURL {
                           let song: [String: Any] = [
                               "title": item.title ?? "Unknown Title",
                               "artist": item.artist ?? "Unknown Artist",
                               "path": url.absoluteString,
                               "duration": Int(item.playbackDuration * 1000)
                           ]
                           audioList.append(song)
                      }
                  }
              }
              result(audioList)
          } else {
              result(FlutterError(code: "PERMISSION_DENIED", message: "Media Library permission denied", details: nil))
          }
      }
  }

  private func playUrl(url: URL, title: String, artist: String, artworkUrl: String?) {
      // Remove observers from old item
      if let playerItem = playerItem {
          playerItem.removeObserver(self, forKeyPath: "status")
          NotificationCenter.default.removeObserver(self, name: .AVPlayerItemDidPlayToEndTime, object: playerItem)
      }
      if let player = player {
           player.removeObserver(self, forKeyPath: "timeControlStatus")
      }

      currentTitle = title
      currentArtist = artist
      currentArtworkUrl = artworkUrl

      playerItem = AVPlayerItem(url: url)
      playerItem?.addObserver(self, forKeyPath: "status", options: [.new, .initial], context: nil)
      
      if player == nil {
          player = AVPlayer(playerItem: playerItem)
      } else {
          player?.replaceCurrentItem(with: playerItem)
      }
      
      player?.addObserver(self, forKeyPath: "timeControlStatus", options: [.new], context: nil)
      
      NotificationCenter.default.addObserver(self, selector: #selector(playerDidFinishPlaying), name: .AVPlayerItemDidPlayToEndTime, object: playerItem)
      
      player?.play()
      setupNowPlaying()
  }
    
  private func stop() {
      player?.pause()
      player?.seek(to: CMTime.zero)
      MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
      channel?.invokeMethod("onPlayerStateChanged", arguments: "stopped")
  }
    
  private func setupRemoteTransportControls() {
      let commandCenter = MPRemoteCommandCenter.shared()

      commandCenter.playCommand.addTarget { [weak self] event in
          self?.player?.play()
          return .success
      }

      commandCenter.pauseCommand.addTarget { [weak self] event in
          self?.player?.pause()
          return .success
      }
      
      commandCenter.stopCommand.addTarget { [weak self] event in
          self?.stop()
          return .success
      }
      
      // These would ideally control the queue via MethodChannel callback, 
      // but simpler to just implement next/prev as "success" and let calls bubble up or implement logic here.
      // Since queue logic is in Dart, we can invoke method channel or just rely on the UI updating?
      // Actually command center commands work best if we perform the action.
      // We'll signal Dart to change tracks.
      
      commandCenter.nextTrackCommand.addTarget { [weak self] event in
           self?.channel?.invokeMethod("onNextTrack", arguments: nil)
           return .success
      }
      
      commandCenter.previousTrackCommand.addTarget { [weak self] event in
           self?.channel?.invokeMethod("onPreviousTrack", arguments: nil)
           return .success
      }
      
       commandCenter.changePlaybackPositionCommand.addTarget { [weak self] event in
           if let event = event as? MPChangePlaybackPositionCommandEvent {
               let time = CMTime(seconds: event.positionTime, preferredTimescale: 1000)
               self?.player?.seek(to: time)
               return .success
           }
           return .commandFailed
       }
  }
    
  private func setupNowPlaying() {
      var nowPlayingInfo = [String: Any]()
      nowPlayingInfo[MPMediaItemPropertyTitle] = currentTitle
      nowPlayingInfo[MPMediaItemPropertyArtist] = currentArtist
      
      if let item = player?.currentItem {
          nowPlayingInfo[MPMediaItemPropertyPlaybackDuration] = CMTimeGetSeconds(item.duration)
          nowPlayingInfo[MPNowPlayingInfoPropertyElapsedPlaybackTime] = CMTimeGetSeconds(item.currentTime())
      }
      
      if let artworkUrl = currentArtworkUrl, let url = URL(string: artworkUrl) {
           // Asynchronously load image
           DispatchQueue.global().async {
               if let data = try? Data(contentsOf: url), let image = UIImage(data: data) {
                   let artwork = MPMediaItemArtwork(boundsSize: image.size) { _ in image }
                   DispatchQueue.main.async {
                       var currentInfo = MPNowPlayingInfoCenter.default().nowPlayingInfo ?? [String: Any]()
                       currentInfo[MPMediaItemPropertyArtwork] = artwork
                       MPNowPlayingInfoCenter.default().nowPlayingInfo = currentInfo
                   }
               }
           }
      }
      
      MPNowPlayingInfoCenter.default().nowPlayingInfo = nowPlayingInfo
  }
    
  public override func observeValue(forKeyPath keyPath: String?, of object: Any?, change: [NSKeyValueChangeKey : Any]?, context: UnsafeMutableRawPointer?) {
      if keyPath == "status" {
             if let item = playerItem {
                 if item.status == .readyToPlay {
                      channel?.invokeMethod("onPlayerStateChanged", arguments: "playing") // or ready
                 } else if item.status == .failed {
                      channel?.invokeMethod("onPlayerError", arguments: item.error?.localizedDescription)
                 }
             }
      } else if keyPath == "timeControlStatus" {
          if let player = player {
              if player.timeControlStatus == .playing {
                   channel?.invokeMethod("onPlayerStateChanged", arguments: "playing")
                   // Update elapsed time for lock screen
                   var info = MPNowPlayingInfoCenter.default().nowPlayingInfo ?? [String: Any]()
                   info[MPNowPlayingInfoPropertyElapsedPlaybackTime] = CMTimeGetSeconds(player.currentTime())
                   MPNowPlayingInfoCenter.default().nowPlayingInfo = info
              } else if player.timeControlStatus == .paused {
                   channel?.invokeMethod("onPlayerStateChanged", arguments: "paused")
              } else if player.timeControlStatus == .waitingToPlayAtSpecifiedRate {
                   channel?.invokeMethod("onPlayerStateChanged", arguments: "buffering")
              }
          }
      }
  }

  @objc func playerDidFinishPlaying(note: NSNotification) {
      channel?.invokeMethod("onPlayerStateChanged", arguments: "completed")
      channel?.invokeMethod("onPlaybackComplete", arguments: nil)
  }
}

