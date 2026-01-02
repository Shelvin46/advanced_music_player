import 'package:flutter/material.dart';
import 'advanced_music_player.dart';

class AdvancedPlayerSlider extends StatefulWidget {
  final TextStyle? timeLabelStyle;
  final Color? activeColor;
  final Color? inactiveColor;
  final Color? thumbColor;

  const AdvancedPlayerSlider({
    super.key,
    this.timeLabelStyle,
    this.activeColor,
    this.inactiveColor,
    this.thumbColor,
  });

  @override
  State<AdvancedPlayerSlider> createState() => _AdvancedPlayerSliderState();
}

class _AdvancedPlayerSliderState extends State<AdvancedPlayerSlider> {
  final _player = AdvancedMusicPlayer();
  double _dragValue = -1;
  Duration _currentPosition = Duration.zero;

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<Duration>(
      stream: _player.durationStream,
      initialData: Duration.zero,
      builder: (context, durationSnapshot) {
        final totalDuration = durationSnapshot.data ?? Duration.zero;
        final maxDuration = totalDuration.inMilliseconds.toDouble();

        return StreamBuilder<Duration>(
          stream: _player.positionStream,
          builder: (context, snapshot) {
            final position = snapshot.data ?? Duration.zero;
            if (_dragValue == -1) {
              _currentPosition = position;
            }

            final validValue =
                (_dragValue != -1
                        ? _dragValue
                        : _currentPosition.inMilliseconds.toDouble())
                    .clamp(0.0, maxDuration > 0 ? maxDuration : 0.0);

            // Avoid division by zero or invalid slider values
            final sliderMax = maxDuration > 0 ? maxDuration : 1.0;
            final sliderValue = validValue.clamp(0.0, sliderMax);

            return Column(
              children: [
                Slider(
                  activeColor: widget.activeColor,
                  inactiveColor: widget.inactiveColor,
                  thumbColor: widget.thumbColor,
                  min: 0,
                  max: sliderMax,
                  value: sliderValue,
                  onChanged: (val) {
                    setState(() {
                      _dragValue = val;
                    });
                  },
                  onChangeEnd: (val) {
                    _player.seek(Duration(milliseconds: val.toInt()));
                    setState(() {
                      _dragValue = -1;
                    });
                  },
                ),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(
                        _formatDuration(
                          Duration(milliseconds: validValue.toInt()),
                        ),
                        style: widget.timeLabelStyle,
                      ),
                      Text(
                        _formatDuration(totalDuration),
                        style: widget.timeLabelStyle,
                      ),
                    ],
                  ),
                ),
              ],
            );
          },
        );
      },
    );
  }

  String _formatDuration(Duration d) {
    final minutes = d.inMinutes;
    final seconds = d.inSeconds.remainder(60).toString().padLeft(2, '0');
    return "$minutes:$seconds";
  }
}

class PlayPauseButton extends StatelessWidget {
  final double size;
  final Color? color;
  final IconData playIcon;
  final IconData pauseIcon;
  final Widget? playWidget;
  final Widget? pauseWidget;
  final Duration animationDuration;
  final AnimatedSwitcherTransitionBuilder? transitionBuilder;

  const PlayPauseButton({
    super.key,
    this.size = 24.0,
    this.color,
    this.playIcon = Icons.play_arrow,
    this.pauseIcon = Icons.pause,
    this.playWidget,
    this.pauseWidget,
    this.animationDuration = const Duration(milliseconds: 300),
    this.transitionBuilder,
  });

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<PlayerState>(
      stream: AdvancedMusicPlayer().playerStateStream,
      builder: (context, snapshot) {
        final state = snapshot.data ?? PlayerState.stopped;

        if (state == PlayerState.buffering) {
          return SizedBox(
            width: size,
            height: size,
            child: Padding(
              padding: EdgeInsets.all(size * 0.2),
              child: CircularProgressIndicator(strokeWidth: 2, color: color),
            ),
          );
        }

        final isPlaying = state == PlayerState.playing;

        return GestureDetector(
          onTap: () {
            if (isPlaying) {
              AdvancedMusicPlayer().pause();
            } else {
              AdvancedMusicPlayer().play();
            }
          },
          child: AnimatedSwitcher(
            duration: animationDuration,
            transitionBuilder:
                transitionBuilder ??
                (Widget child, Animation<double> animation) {
                  return ScaleTransition(scale: animation, child: child);
                },
            child: isPlaying
                ? SizedBox(
                    key: const ValueKey('pause'),
                    width: size,
                    height: size,
                    child:
                        pauseWidget ??
                        Icon(pauseIcon, size: size, color: color),
                  )
                : SizedBox(
                    key: const ValueKey('play'),
                    width: size,
                    height: size,
                    child:
                        playWidget ?? Icon(playIcon, size: size, color: color),
                  ),
          ),
        );
      },
    );
  }
}
