import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:audio_session/audio_session.dart';
import 'package:just_audio/just_audio.dart';
import 'package:just_audio_background/just_audio_background.dart';
import 'package:path_provider/path_provider.dart';
import 'package:proximity_screen_lock/proximity_screen_lock.dart';

import 'pip_service.dart';
import '../utils/identity_colors.dart';

class MusicTrack {
  final int messageId;
  final int conversationId;
  final String url;
  final String title;
  final int duration;
  final DateTime createdAt;
  final String? senderName;
  final String? senderAvatarUrl;

  const MusicTrack({
    required this.messageId,
    required this.conversationId,
    required this.url,
    required this.title,
    required this.duration,
    required this.createdAt,
    this.senderName,
    this.senderAvatarUrl,
  });
}

enum PlaylistPlaybackMode { normal, repeatTrack, stopAfterTrack, shuffle }

enum MusicQueueSource { none, chat, localLibrary }

class AudioPlaybackService extends ChangeNotifier {
  static final AudioPlaybackService instance = AudioPlaybackService._();
  AudioPlaybackService._();

  AudioPlayer? _player;
  final List<StreamSubscription<dynamic>> _subscriptions = [];

  String? audioUrl;
  String? title;
  int fallbackDuration = 0;
  bool visible = false;
  bool isMusic = false;
  int? messageId;
  int? conversationId;
  DateTime? messageCreatedAt;
  String? sourceName;
  String? sourceAvatarUrl;
  List<MusicTrack> _chatPlaylist = const [];
  List<MusicTrack> _localPlaylist = const [];
  MusicQueueSource activeMusicSource = MusicQueueSource.none;
  PlaylistPlaybackMode playlistPlaybackMode = PlaylistPlaybackMode.normal;
  final Map<String, Uri> _generatedArtwork = {};
  double speed = 1.0;
  double musicSpeed = 1.0;
  int musicPitchSemitones = 0;
  bool _resettingCompletedPlayback = false;
  bool _stoppingAfterTrack = false;
  bool _voiceProximityActive = false;
  bool _voiceRouteNear = false;
  bool _musicQueueLoaded = false;
  double? _fastForwardRestoreSpeed;
  Timer? _rewindTimer;

  bool get isPlaying => _player?.playing ?? false;
  Duration get position => _player?.position ?? Duration.zero;
  Duration get duration =>
      _player?.duration ?? Duration(seconds: fallbackDuration);
  bool get supportsMusicPitchAdjustment => Platform.isAndroid;
  double get musicPitchFactor =>
      math.pow(2, musicPitchSemitones / 12).toDouble();

  List<MusicTrack> get playlist => playlistFor(activeMusicSource);

  List<MusicTrack> playlistFor(MusicQueueSource source) => switch (source) {
    MusicQueueSource.chat => _chatPlaylist,
    MusicQueueSource.localLibrary => _localPlaylist,
    MusicQueueSource.none => const [],
  };

  MusicQueueSource _sourceForTracks(List<MusicTrack> tracks) {
    if (tracks.any((track) => track.conversationId > 0)) {
      return MusicQueueSource.chat;
    }
    return MusicQueueSource.localLibrary;
  }

  MusicQueueSource _sourceForTrack(MusicTrack track) => track.conversationId > 0
      ? MusicQueueSource.chat
      : MusicQueueSource.localLibrary;

  void _storePlaylist(MusicQueueSource source, List<MusicTrack> tracks) {
    final immutable = List<MusicTrack>.unmodifiable(tracks);
    switch (source) {
      case MusicQueueSource.chat:
        _chatPlaylist = immutable;
      case MusicQueueSource.localLibrary:
        _localPlaylist = immutable;
      case MusicQueueSource.none:
        break;
    }
  }

  int durationForTrack(MusicTrack track) => track.duration;

  int durationForUrl(String url) {
    for (final track in playlist) {
      if (track.url == url) return track.duration;
    }
    return 0;
  }

  Future<Uri?> _artworkUri({
    required String name,
    required String seed,
    required bool music,
    String? avatarUrl,
  }) async {
    // A sender avatar is appropriate for voice messages only. Music uses its
    // album artwork when available, otherwise the generated music cover.
    final remote = music ? null : avatarUrl?.trim();
    if (remote != null && remote.isNotEmpty) return Uri.tryParse(remote);

    final cacheKey = '$seed|$name|$music';
    final existing = _generatedArtwork[cacheKey];
    if (existing != null) return existing;

    try {
      const size = 512.0;
      final recorder = ui.PictureRecorder();
      final canvas = ui.Canvas(recorder);
      final color = music
          ? const ui.Color(0xff257bf5)
          : IdentityColors.avatarBackground(seed.isEmpty ? name : seed);
      canvas.drawRect(
        const ui.Rect.fromLTWH(0, 0, size, size),
        ui.Paint()..color = color,
      );
      final trimmedName = name.trim();
      final initial = music
          ? '♫'
          : trimmedName.isEmpty
          ? '?'
          : trimmedName.substring(0, 1).toUpperCase();
      final paragraph =
          (ui.ParagraphBuilder(
                  ui.ParagraphStyle(textAlign: ui.TextAlign.center),
                )
                ..pushStyle(
                  ui.TextStyle(
                    color: const ui.Color(0xffffffff),
                    fontSize: music ? 280 : 244,
                    fontWeight: ui.FontWeight.w700,
                  ),
                )
                ..addText(initial))
              .build()
            ..layout(const ui.ParagraphConstraints(width: size));
      canvas.drawParagraph(
        paragraph,
        ui.Offset(0, (size - paragraph.height) / 2),
      );
      final image = await recorder.endRecording().toImage(
        size.toInt(),
        size.toInt(),
      );
      final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
      image.dispose();
      if (bytes == null) return null;
      final directory = await getApplicationSupportDirectory();
      final safe = cacheKey.hashCode.abs();
      final file = File('${directory.path}/media_artwork_$safe.png');
      await file.writeAsBytes(bytes.buffer.asUint8List(), flush: true);
      final uri = file.uri;
      _generatedArtwork[cacheKey] = uri;
      return uri;
    } catch (_) {
      return null;
    }
  }

  Future<AudioSource> _mediaSource({
    required String url,
    required String label,
    required int fallbackSeconds,
    required bool music,
    String? senderName,
    String? senderAvatarUrl,
    String? id,
  }) async {
    final owner = senderName?.trim().isNotEmpty == true
        ? senderName!.trim()
        : (music ? 'Freedom' : 'Voice message');
    return AudioSource.uri(
      Uri.parse(url),
      tag: MediaItem(
        id: id ?? url,
        title: label,
        artist: owner,
        album: music ? 'Freedom music' : 'Voice message',
        duration: fallbackSeconds > 0
            ? Duration(seconds: fallbackSeconds)
            : null,
        artUri: await _artworkUri(
          name: owner,
          seed: senderName ?? label,
          music: music,
          avatarUrl: senderAvatarUrl,
        ),
      ),
    );
  }

  Future<AudioPlayer> _ensurePlayer() async {
    // just_audio_background owns a single platform player for the lifetime of
    // the app. Recreating it after a voice-route change leaves its native
    // singleton active and makes the next load fail.
    if (_player != null) return _player!;

    for (final subscription in _subscriptions) {
      await subscription.cancel();
    }
    _subscriptions.clear();
    final session = await AudioSession.instance;
    await session.configure(const AudioSessionConfiguration.music());
    await session.setActive(true);

    final nextPlayer = AudioPlayer();
    _player = nextPlayer;
    await nextPlayer.setLoopMode(LoopMode.off);
    _subscriptions.add(nextPlayer.playerStateStream.listen(_handlePlayerState));
    _subscriptions.add(
      nextPlayer.positionStream.listen((_) => notifyListeners()),
    );
    _subscriptions.add(
      nextPlayer.durationStream.listen((_) => notifyListeners()),
    );
    _subscriptions.add(
      nextPlayer.positionDiscontinuityStream.listen((discontinuity) {
        if (discontinuity.reason == PositionDiscontinuityReason.autoAdvance &&
            isMusic &&
            playlistPlaybackMode == PlaylistPlaybackMode.stopAfterTrack) {
          unawaited(_stopAtTrackBoundary(discontinuity));
        }
      }),
    );
    _subscriptions.add(
      nextPlayer.currentIndexStream.listen((index) {
        if (!isMusic ||
            !_musicQueueLoaded ||
            index == null ||
            index < 0 ||
            index >= playlist.length) {
          return;
        }
        final track = playlist[index];
        audioUrl = track.url;
        title = track.title;
        fallbackDuration = track.duration;
        sourceName = track.senderName;
        sourceAvatarUrl = track.senderAvatarUrl;
        visible = true;
        notifyListeners();
      }),
    );
    return nextPlayer;
  }

  void _handlePlayerState(PlayerState state) {
    if (state.processingState == ProcessingState.completed) {
      if (isMusic && playlist.length > 1) {
        final player = _player;
        if (player?.hasNext == true) {
          unawaited(playNext(fromCompletion: true));
          return;
        }
      }
      if (isMusic && playlistPlaybackMode == PlaylistPlaybackMode.repeatTrack) {
        // LoopMode.one normally prevents a completed state, but retain the
        // track if a platform implementation reports one anyway.
        unawaited(_player?.seek(Duration.zero));
        unawaited(_player?.play());
        return;
      }
      unawaited(_resetCompletedPlayback());
      return;
    }

    if (!isMusic && audioUrl != null) {
      if (state.playing) {
        unawaited(_startVoiceMessageProximity());
      } else {
        unawaited(_stopVoiceMessageProximity());
      }

      // Dismissing the system media player sends the player back to idle.
      // Mirror the in-app close action so no mini player or proximity route
      // survives outside the application.
      if (state.processingState == ProcessingState.idle) {
        visible = false;
        audioUrl = null;
        title = null;
        fallbackDuration = 0;
        messageId = null;
        conversationId = null;
        messageCreatedAt = null;
        sourceName = null;
        sourceAvatarUrl = null;
      }
    }

    notifyListeners();
  }

  Future<void> _resetCompletedPlayback() async {
    if (_resettingCompletedPlayback) return;
    _resettingCompletedPlayback = true;
    visible = false;
    speed = isMusic ? musicSpeed : 1.0;

    try {
      final player = _player;
      if (player != null) {
        await player.setLoopMode(LoopMode.off);
        await player.pause();
        await player.setSpeed(speed);
        if (supportsMusicPitchAdjustment) {
          await player.setPitch(isMusic ? musicPitchFactor : 1.0);
        }
        await player.seek(Duration.zero);
      }
      await _stopVoiceMessageProximity();
    } finally {
      _resettingCompletedPlayback = false;
      notifyListeners();
    }
  }

  Future<void> prepare({
    required String url,
    required String label,
    required int fallbackSeconds,
    bool music = false,
    int? sourceMessageId,
    int? sourceConversationId,
    DateTime? sourceCreatedAt,
    String? sourceName,
    String? sourceAvatarUrl,
  }) async {
    final player = await _ensurePlayer();
    final session = await AudioSession.instance;
    // A voice message played through the earpiece must use the communication
    // audio profile. Otherwise Android shows call volume near the ear while
    // the actual player still listens to the media-volume stream on lock
    // screen/background playback.
    await session.configure(
      music
          ? const AudioSessionConfiguration.music()
          : const AudioSessionConfiguration.speech(),
    );
    await session.setActive(true);
    if (music) {
      await _stopVoiceMessageProximity();
    } else {
      await _startVoiceMessageProximity();
    }
    isMusic = music;
    messageId = music ? null : sourceMessageId;
    conversationId = music ? null : sourceConversationId;
    messageCreatedAt = music ? null : sourceCreatedAt;
    this.sourceName = sourceName;
    this.sourceAvatarUrl = sourceAvatarUrl;
    if (audioUrl == url) return;
    await player.stop();
    audioUrl = url;
    title = label;
    fallbackDuration = fallbackSeconds;
    visible = false;
    speed = music ? musicSpeed : 1.0;
    await player.setLoopMode(LoopMode.off);
    await player.setShuffleModeEnabled(false);
    await player.setAudioSource(
      await _mediaSource(
        url: url,
        label: label,
        fallbackSeconds: fallbackSeconds,
        music: music,
        senderName: sourceName,
        senderAvatarUrl: sourceAvatarUrl,
        id: sourceMessageId?.toString(),
      ),
    );
    _musicQueueLoaded = false;
    await player.setSpeed(speed);
    if (supportsMusicPitchAdjustment) {
      await player.setPitch(music ? musicPitchFactor : 1.0);
    }
    notifyListeners();
  }

  Future<void> toggle({
    required String url,
    required String label,
    required int fallbackSeconds,
    bool music = false,
    int? sourceMessageId,
    int? sourceConversationId,
    DateTime? sourceCreatedAt,
    String? sourceName,
    String? sourceAvatarUrl,
  }) async {
    if (music) {
      final sources = <MusicQueueSource>[
        activeMusicSource,
        MusicQueueSource.chat,
        MusicQueueSource.localLibrary,
      ];
      for (final source in sources.toSet()) {
        final matching = playlistFor(
          source,
        ).where((track) => track.url == url).firstOrNull;
        if (matching != null) {
          await toggleTrack(matching, source: source);
          return;
        }
      }
      final source = (sourceConversationId ?? 0) > 0
          ? MusicQueueSource.chat
          : MusicQueueSource.localLibrary;
      await toggleTrack(
        MusicTrack(
          messageId: sourceMessageId ?? url.hashCode,
          conversationId: sourceConversationId ?? 0,
          url: url,
          title: label,
          duration: fallbackSeconds,
          createdAt: sourceCreatedAt ?? DateTime.now(),
          senderName: sourceName,
          senderAvatarUrl: sourceAvatarUrl,
        ),
        source: source,
      );
      return;
    }

    await prepare(
      url: url,
      label: label,
      fallbackSeconds: fallbackSeconds,
      music: music,
      sourceMessageId: sourceMessageId,
      sourceConversationId: sourceConversationId,
      sourceCreatedAt: sourceCreatedAt,
      sourceName: sourceName,
      sourceAvatarUrl: sourceAvatarUrl,
    );

    final player = _player;
    if (player == null) return;
    if (player.playing) {
      await player.pause();
      if (!music) await _stopVoiceMessageProximity();
    } else {
      visible = true;
      unawaited(
        player.play().catchError((_) {
          visible = false;
          unawaited(_stopVoiceMessageProximity());
          notifyListeners();
        }),
      );
    }
    notifyListeners();
  }

  Future<void> seek(Duration value) async {
    final player = _player;
    if (audioUrl == null || player == null) return;
    await player.seek(value);
  }

  Future<void> toggleCurrentPlayback() async {
    final player = _player;
    if (audioUrl == null || player == null) return;
    visible = true;
    if (player.playing) {
      await player.pause();
    } else {
      await player.play();
    }
    notifyListeners();
  }

  Future<void> seekTo({
    required String url,
    required String label,
    required int fallbackSeconds,
    required Duration position,
    bool music = false,
  }) async {
    await prepare(
      url: url,
      label: label,
      fallbackSeconds: fallbackSeconds,
      music: music,
    );
    await _player?.seek(position);
    notifyListeners();
  }

  Future<void> cycleSpeed() async {
    final nextSpeed = switch (speed) {
      1.0 => 1.5,
      1.5 => 2.0,
      _ => 1.0,
    };
    if (isMusic) {
      await setMusicSpeed(nextSpeed);
      return;
    }
    speed = nextSpeed;
    await _player?.setSpeed(speed);
    notifyListeners();
  }

  Future<void> setMusicSpeed(double value) async {
    final normalized = ((value * 10).round() / 10).clamp(0.5, 2.0).toDouble();
    musicSpeed = normalized;
    if (isMusic) {
      speed = normalized;
      notifyListeners();
      await _player?.setSpeed(normalized);
      return;
    }
    notifyListeners();
  }

  Future<void> setMusicPitchSemitones(int value) async {
    musicPitchSemitones = value.clamp(-12, 12).toInt();
    notifyListeners();
    if (!isMusic || !supportsMusicPitchAdjustment || _player == null) return;
    await _player!.setPitch(musicPitchFactor);
  }

  Future<void> resetMusicSpeed() => setMusicSpeed(1.0);

  Future<void> resetMusicPitch() => setMusicPitchSemitones(0);

  Future<void> startFastForward() async {
    final player = _player;
    if (!isMusic || player == null || !player.playing) return;
    _fastForwardRestoreSpeed ??= speed;
    await player.setSpeed(5.0);
    notifyListeners();
  }

  Future<void> stopFastForward() async {
    final player = _player;
    final restoreSpeed = _fastForwardRestoreSpeed;
    _fastForwardRestoreSpeed = null;
    if (player == null || restoreSpeed == null) return;
    await player.setSpeed(restoreSpeed);
    notifyListeners();
  }

  void startRewind() {
    final player = _player;
    if (!isMusic || player == null || !player.playing || _rewindTimer != null) {
      return;
    }
    _rewindTimer = Timer.periodic(const Duration(milliseconds: 100), (_) {
      final current = player.position;
      final next = current - const Duration(milliseconds: 600);
      unawaited(player.seek(next.isNegative ? Duration.zero : next));
    });
  }

  void stopRewind() {
    _rewindTimer?.cancel();
    _rewindTimer = null;
  }

  Future<void> close() async {
    stopRewind();
    await _player?.stop();
    await _stopVoiceMessageProximity();
    audioUrl = null;
    title = null;
    fallbackDuration = 0;
    visible = false;
    isMusic = false;
    messageId = null;
    conversationId = null;
    messageCreatedAt = null;
    sourceName = null;
    sourceAvatarUrl = null;
    speed = 1.0;
    musicSpeed = 1.0;
    musicPitchSemitones = 0;
    notifyListeners();
  }

  Future<void> _startVoiceMessageProximity() async {
    if (_voiceProximityActive) return;
    _voiceProximityActive = true;
    _voiceRouteNear = false;
    PipService.onVoiceMessageProximity = _handleVoiceMessageProximity;
    try {
      await ProximityScreenLock.setActive(true);
    } catch (_) {}
    await PipService.startVoiceMessageProximity();
  }

  Future<void> _stopVoiceMessageProximity() async {
    if (!_voiceProximityActive) return;
    _voiceProximityActive = false;
    _voiceRouteNear = false;
    PipService.onVoiceMessageProximity = null;
    try {
      await ProximityScreenLock.setActive(false);
    } catch (_) {}
    await PipService.stopVoiceMessageProximity();
  }

  Future<void> _handleVoiceMessageProximity(bool near) async {
    if (isMusic || audioUrl == null || !_voiceProximityActive) return;
    if (_voiceRouteNear == near) return;
    _voiceRouteNear = near;
    // Native Android routing moves this one media player between the earpiece
    // and loud speaker. Keeping the instance intact avoids an audible restart
    // and the just_audio_background single-player exception.
    notifyListeners();
  }

  void setPlaylist(List<MusicTrack> tracks, {MusicQueueSource? source}) {
    final resolvedSource = source ?? _sourceForTracks(tracks);
    _storePlaylist(resolvedSource, tracks);
    if (activeMusicSource == resolvedSource) _musicQueueLoaded = false;
    notifyListeners();
  }

  Future<void> toggleTrack(
    MusicTrack track, {
    required MusicQueueSource source,
  }) async {
    final sourceChanged = activeMusicSource != source;
    activeMusicSource = source;
    if (sourceChanged) _musicQueueLoaded = false;

    final currentPlayer = _player;
    if (!sourceChanged && audioUrl == track.url && currentPlayer != null) {
      visible = true;
      if (currentPlayer.playing) {
        await currentPlayer.pause();
      } else {
        await currentPlayer.play();
      }
      notifyListeners();
      return;
    }
    await playTrack(track, source: source);
  }

  Future<void> _loadMusicQueue({
    required int initialIndex,
    Duration initialPosition = Duration.zero,
  }) async {
    final player = _player;
    if (player == null || playlist.length < 2) {
      _musicQueueLoaded = false;
      return;
    }
    await player.setAudioSources(
      await Future.wait(
        playlist.map(
          (item) => _mediaSource(
            url: item.url,
            label: item.title,
            fallbackSeconds: item.duration,
            music: true,
            senderName: item.senderName,
            senderAvatarUrl: item.senderAvatarUrl,
            id: item.messageId.toString(),
          ),
        ),
      ),
      initialIndex: initialIndex,
      initialPosition: initialPosition,
    );
    _musicQueueLoaded = true;
    await _applyPlaylistPlaybackMode(player);
  }

  Future<void> _applyPlaylistPlaybackMode(AudioPlayer player) async {
    await player.setShuffleModeEnabled(
      playlistPlaybackMode == PlaylistPlaybackMode.shuffle,
    );
    await player.setLoopMode(switch (playlistPlaybackMode) {
      PlaylistPlaybackMode.repeatTrack => LoopMode.one,
      // Keeping the active queue intact avoids stopping/reloading the current
      // source when this mode is selected. The auto-advance discontinuity is
      // intercepted and paused by _stopAtTrackBoundary instead.
      PlaylistPlaybackMode.stopAfterTrack => LoopMode.one,
      _ => LoopMode.off,
    });
  }

  Future<void> _stopAtTrackBoundary(PositionDiscontinuity discontinuity) async {
    if (_stoppingAfterTrack ||
        playlistPlaybackMode != PlaylistPlaybackMode.stopAfterTrack) {
      return;
    }
    final player = _player;
    if (player == null) return;

    _stoppingAfterTrack = true;
    try {
      final completedIndex =
          discontinuity.previousEvent.currentIndex ?? player.currentIndex;
      await player.pause();
      await player.seek(Duration.zero, index: completedIndex);
      visible = true;
    } finally {
      _stoppingAfterTrack = false;
      notifyListeners();
    }
  }

  Future<void> setPlaylistPlaybackMode(PlaylistPlaybackMode mode) async {
    final player = await _ensurePlayer();
    playlistPlaybackMode = mode;
    await _applyPlaylistPlaybackMode(player);
    notifyListeners();
  }

  Future<void> playTrack(MusicTrack track, {MusicQueueSource? source}) async {
    final resolvedSource = source ?? _sourceForTrack(track);
    if (activeMusicSource != resolvedSource) {
      activeMusicSource = resolvedSource;
      _musicQueueLoaded = false;
    }
    if (playlist.every((item) => item.url != track.url)) {
      _storePlaylist(resolvedSource, [track]);
    }
    final playerBeforePrepare = _player;
    if (isMusic &&
        audioUrl == track.url &&
        playerBeforePrepare != null &&
        _musicQueueLoaded) {
      visible = true;
      await playerBeforePrepare.play();
      notifyListeners();
      return;
    }
    final savedPosition = audioUrl == track.url ? position : Duration.zero;
    await prepare(
      url: track.url,
      label: track.title,
      fallbackSeconds: track.duration,
      music: true,
      sourceMessageId: track.messageId,
      sourceConversationId: track.conversationId,
      sourceCreatedAt: track.createdAt,
      sourceName: track.senderName,
      sourceAvatarUrl: track.senderAvatarUrl,
    );
    visible = true;
    final player = _player;
    if (player == null) return;
    final currentIndex = playlist.indexWhere(
      (item) => item.messageId == track.messageId,
    );
    if (playlist.length > 1 && currentIndex >= 0) {
      await _loadMusicQueue(
        initialIndex: currentIndex,
        initialPosition: savedPosition,
      );
    }
    await player.play();
    notifyListeners();
  }

  Future<void> playNext({bool fromCompletion = false}) async {
    if (playlist.isEmpty || audioUrl == null) return;
    final player = _player;
    if (_musicQueueLoaded && player != null) {
      if (player.hasNext) {
        await player.seekToNext();
        await player.play();
        notifyListeners();
        return;
      }
      if (fromCompletion) {
        await _resetCompletedPlayback();
        return;
      }
      await player.seek(Duration.zero, index: 0);
      await player.play();
      notifyListeners();
      return;
    }
    final current = playlist.indexWhere((item) => item.url == audioUrl);
    final next = playlist[(current < 0 ? 0 : current + 1) % playlist.length];
    await playTrack(next);
  }

  Future<void> playPrevious() async {
    if (playlist.isEmpty || audioUrl == null) return;
    final player = _player;
    if (_musicQueueLoaded && player != null) {
      if (player.hasPrevious) {
        await player.seekToPrevious();
      } else {
        await player.seek(Duration.zero, index: playlist.length - 1);
      }
      await player.play();
      notifyListeners();
      return;
    }
    final current = playlist.indexWhere((item) => item.url == audioUrl);
    final index = current <= 0 ? playlist.length - 1 : current - 1;
    await playTrack(playlist[index]);
  }
}
