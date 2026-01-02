package com.example.advanced_music_player

import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.os.Bundle
import androidx.media3.common.MediaItem
import androidx.media3.common.MediaMetadata
import androidx.media3.common.Player
import androidx.media3.common.PlaybackException
import androidx.media3.session.MediaController
import androidx.media3.session.SessionToken
import io.flutter.embedding.engine.plugins.FlutterPlugin
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import io.flutter.plugin.common.MethodChannel.MethodCallHandler
import io.flutter.plugin.common.MethodChannel.Result
import com.example.advanced_music_player.MusicService
import com.google.common.util.concurrent.ListenableFuture
import com.google.common.util.concurrent.MoreExecutors
import java.util.concurrent.ExecutionException

/** AdvancedMusicPlayerPlugin */
class AdvancedMusicPlayerPlugin : FlutterPlugin, MethodCallHandler {
    private lateinit var channel: MethodChannel
    private lateinit var context: Context
    private var mediaControllerFuture: ListenableFuture<MediaController>? = null
    private var mediaController: MediaController? = null

    private val receiver = object : android.content.BroadcastReceiver() {
        override fun onReceive(context: Context, intent: Intent) {
            when (intent.action) {
                "TRACK_NEXT" -> channel.invokeMethod("onNextTrack", null)
                "TRACK_PREVIOUS" -> channel.invokeMethod("onPreviousTrack", null)
            }
        }
    }

    override fun onAttachedToEngine(flutterPluginBinding: FlutterPlugin.FlutterPluginBinding) {
        context = flutterPluginBinding.applicationContext
        channel = MethodChannel(flutterPluginBinding.binaryMessenger, "advanced_music_player")
        channel.setMethodCallHandler(this)
        
        val filter = android.content.IntentFilter().apply {
            addAction("TRACK_NEXT")
            addAction("TRACK_PREVIOUS")
        }
        if (android.os.Build.VERSION.SDK_INT >= android.os.Build.VERSION_CODES.TIRAMISU) {
            context.registerReceiver(receiver, filter, Context.RECEIVER_EXPORTED)
        } else {
            context.registerReceiver(receiver, filter)
        }
    }

    override fun onDetachedFromEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        context.unregisterReceiver(receiver)
        channel.setMethodCallHandler(null)
        mediaController?.release()
        mediaController = null
    }

    private fun ensureController(result: Result, action: (MediaController) -> Unit) {
        if (mediaController != null) {
            action(mediaController!!)
            return
        }

        val sessionToken = SessionToken(context, ComponentName(context, MusicService::class.java))
        val future = MediaController.Builder(context, sessionToken).buildAsync()
        future.addListener({
             try {
                 val controller = future.get()
                 mediaController = controller
                 setupPlayerListener(controller)
                 action(controller)
             } catch (e: Exception) {
                 result.error("INIT_ERROR", "Failed to connect to service", e.message)
             }
        }, MoreExecutors.directExecutor())
    }

    private fun setupPlayerListener(player: Player) {
         player.addListener(object : Player.Listener {
            override fun onPlaybackStateChanged(playbackState: Int) {
                // We rely on this for major state transitions
                when (playbackState) {
                    Player.STATE_BUFFERING -> {
                        channel.invokeMethod("onPlayerStateChanged", "buffering")
                    }
                    Player.STATE_READY -> {
                         if (player.isPlaying) {
                            channel.invokeMethod("onPlayerStateChanged", "playing")
                        } else {
                            channel.invokeMethod("onPlayerStateChanged", "paused")
                        }
                    }
                    Player.STATE_ENDED -> {
                        channel.invokeMethod("onPlayerStateChanged", "completed")
                        channel.invokeMethod("onPlaybackComplete", null)
                    }
                    Player.STATE_IDLE -> {
                         channel.invokeMethod("onPlayerStateChanged", "stopped")
                    }
                }
            }

            override fun onIsPlayingChanged(isPlaying: Boolean) {
                 if (isPlaying) {
                     channel.invokeMethod("onPlayerStateChanged", "playing")
                 } else {
                     // Check if we are paused or ended
                     if (player.playbackState == Player.STATE_READY) {
                         channel.invokeMethod("onPlayerStateChanged", "paused")
                     } else if (player.playbackState == Player.STATE_ENDED) {
                         // Redundant check to ensure completion is caught
                         channel.invokeMethod("onPlayerStateChanged", "completed")
                         channel.invokeMethod("onPlaybackComplete", null)
                     }
                 }
            }
            
            override fun onPlayerError(error: PlaybackException) {
                 channel.invokeMethod("onPlayerError", error.message)
            }
        })
    }

    override fun onMethodCall(call: MethodCall, result: Result) {
        if (call.method == "getSystemAudioFiles") {
            getSystemAudioFiles(result)
            return
        }
        if (call.method == "getPlatformVersion") {
             result.success("Android ${android.os.Build.VERSION.RELEASE}")
             return
        }

        ensureController(result) { player ->
            when (call.method) {
                "playUrl" -> {
                    val url = call.argument<String>("url")
                    val title = call.argument<String>("title") ?: "Unknown Title"
                    val artist = call.argument<String>("artist") ?: "Unknown Artist"
                    val artworkUrl = call.argument<String>("artworkUrl")
    
                    if (url != null) {
                        val metadataBuilder = MediaMetadata.Builder()
                            .setTitle(title)
                            .setArtist(artist)
                        
                        val mediaItem = MediaItem.Builder()
                            .setMediaId(url) 
                            .setUri(url)
                            .setMediaMetadata(metadataBuilder.build())
                            .build()
    
                        player.stop()
                        player.clearMediaItems()
                        player.setMediaItem(mediaItem)
                        player.prepare()
                        player.play()
                        result.success(null)
                    } else {
                        result.error("INVALID_ARGUMENT", "URL is null", null)
                    }
                }
                "play" -> {
                    player.play()
                    result.success(null)
                }
                "pause" -> {
                    player.pause()
                    result.success(null)
                }
                "stop" -> {
                    player.stop()
                    player.clearMediaItems()
                    result.success(null)
                }
                "seek" -> {
                    val position = call.argument<Int>("position")
                    if (position != null) {
                        player.seekTo(position.toLong())
                        result.success(null)
                    } else {
                        result.error("INVALID_ARGUMENT", "Position is null", null)
                    }
                }
                "getPosition" -> {
                    result.success(player.currentPosition)
                }
                "getDuration" -> {
                    val duration = player.duration
                    result.success(if (duration == androidx.media3.common.C.TIME_UNSET) 0 else duration)
                }
                else -> {
                    result.notImplemented()
                }
            }
        }
    }

    private fun getSystemAudioFiles(result: Result) {
        val audioList = mutableListOf<Map<String, Any>>()
        val uri = android.provider.MediaStore.Audio.Media.EXTERNAL_CONTENT_URI
        val projection = arrayOf(
            android.provider.MediaStore.Audio.Media._ID,
            android.provider.MediaStore.Audio.Media.TITLE,
            android.provider.MediaStore.Audio.Media.ARTIST,
            android.provider.MediaStore.Audio.Media.DATA,
            android.provider.MediaStore.Audio.Media.DURATION
        )
        val selection = "${android.provider.MediaStore.Audio.Media.IS_MUSIC} != 0"

        try {
            val cursor = context.contentResolver.query(uri, projection, selection, null, null)
            cursor?.use {
                val titleCol = it.getColumnIndexOrThrow(android.provider.MediaStore.Audio.Media.TITLE)
                val artistCol = it.getColumnIndexOrThrow(android.provider.MediaStore.Audio.Media.ARTIST)
                val dataCol = it.getColumnIndexOrThrow(android.provider.MediaStore.Audio.Media.DATA)
                val durationCol = it.getColumnIndexOrThrow(android.provider.MediaStore.Audio.Media.DURATION)

                while (it.moveToNext()) {
                    val title = it.getString(titleCol)
                    val artist = it.getString(artistCol)
                    val path = it.getString(dataCol)
                    val duration = it.getLong(durationCol)
                    
                    audioList.add(mapOf(
                        "title" to title,
                        "artist" to artist,
                        "path" to path,
                        "duration" to duration
                    ))
                }
            }
            result.success(audioList)
        } catch (e: Exception) {
            result.error("SCAN_ERROR", "Error scanning audio files: ${e.message}", null)
        }
    }
}
