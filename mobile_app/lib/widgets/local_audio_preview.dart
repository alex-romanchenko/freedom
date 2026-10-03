import 'package:flutter/material.dart';
import 'package:just_audio/just_audio.dart';

class LocalAudioPreview extends StatefulWidget {
  final String filePath;
  final int duration;
  final VoidCallback onDelete;
  final VoidCallback onSend;
  final bool sending;

  const LocalAudioPreview({
    super.key,
    required this.filePath,
    required this.duration,
    required this.onDelete,
    required this.onSend,
    required this.sending,
  });

  @override
  State<LocalAudioPreview> createState() => _LocalAudioPreviewState();
}

class _LocalAudioPreviewState extends State<LocalAudioPreview> {
  final player = AudioPlayer();
  bool isPlaying = false;
  double playbackSpeed = 1.0;
  Duration position = Duration.zero;

  @override
  void initState() {
    super.initState();

    player.setAudioSource(
      AudioSource.file(widget.filePath),
    );

    player.playerStateStream.listen((state) {
      if (!mounted) return;
      setState(() {
        isPlaying = state.playing;
      });
    });

    player.positionStream.listen((pos) {
      if (!mounted) return;
      setState(() {
        position = pos;
      });
    });
  }

  Future<void> togglePlay() async {
    if (isPlaying) {
      await player.pause();
    } else {
      await player.play();
    }
  }

  Future<void> cyclePlaybackSpeed() async {
    final nextSpeed = switch (playbackSpeed) {
      1.0 => 1.5,
      1.5 => 2.0,
      _ => 1.0,
    };

    await player.setSpeed(nextSpeed);

    if (!mounted) return;
    setState(() {
      playbackSpeed = nextSpeed;
    });
  }

  String get playbackSpeedLabel {
    return playbackSpeed == playbackSpeed.roundToDouble()
        ? 'x${playbackSpeed.toInt()}'
        : 'x$playbackSpeed';
  }

  String format(Duration d) {
    final min = d.inMinutes;
    final sec = d.inSeconds % 60;
    return '$min:${sec.toString().padLeft(2, '0')}';
  }

  @override
  void dispose() {
    player.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final total = Duration(seconds: widget.duration);
    final max = total.inSeconds > 0 ? total.inSeconds.toDouble() : 1.0;
    final current = position.inSeconds.clamp(0, max.toInt()).toDouble();

    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(14),
      ),
      child: Row(
        children: [
          SizedBox(
            width: 40,
            height: 40,
            child: IconButton(
              onPressed: togglePlay,
              padding: EdgeInsets.zero,
              icon: Icon(
                isPlaying ? Icons.pause_circle : Icons.play_circle,
                size: 32,
              ),
            ),
          ),
          Expanded(
            child: Slider(
              min: 0,
              max: max,
              value: current,
              onChanged: (value) {
                player.seek(Duration(seconds: value.toInt()));
              },
            ),
          ),
          Text(
            '${format(position)} / ${format(total)}',
            style: const TextStyle(fontSize: 11),
          ),
          SizedBox(
            width: 28,
            height: 28,
            child: TextButton(
              onPressed: cyclePlaybackSpeed,
              style: TextButton.styleFrom(
                padding: const EdgeInsets.all(2),
                backgroundColor: const Color(0x1A2563EB),
                foregroundColor: const Color(0xff2563eb),
                shape: const CircleBorder(),
              ),
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  playbackSpeedLabel,
                  style: const TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
            ),
          ),
          SizedBox(
            width: 40,
            height: 40,
            child: IconButton(
              onPressed: widget.onDelete,
              padding: EdgeInsets.zero,
              icon: const Icon(Icons.delete_outline, color: Colors.red),
            ),
          ),
          SizedBox(
            width: 40,
            height: 40,
            child: IconButton(
              onPressed: widget.sending ? null : widget.onSend,
              padding: EdgeInsets.zero,
              color: const Color(0xff2563eb),
              icon: widget.sending
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.send),
            ),
          ),
        ],
      ),
    );
  }
}
