import 'package:audio_session/audio_session.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:just_audio/just_audio.dart';
import 'package:just_audio_background/just_audio_background.dart';

class CallSoundService {
  static final CallSoundService instance = CallSoundService._internal();

  CallSoundService._internal();

  final AndroidLoudnessEnhancer _ringEnhancer = AndroidLoudnessEnhancer();
  late final AudioPlayer _loopPlayer = AudioPlayer(
    audioPipeline: AudioPipeline(androidAudioEffects: [_ringEnhancer]),
  );
  final AudioPlayer _effectPlayer = AudioPlayer();
  int _loopGeneration = 0;

  static const MethodChannel _nativeCallSounds = MethodChannel(
    'freedom/call_sounds',
  );

  static const String incomingCall = 'assets/sounds/incoming_call.mp3';
  static const String callConnecting = 'assets/sounds/call_connecting.mp3';
  static const String outgoingRing = 'assets/sounds/outgoing_ring.mp3';
  static const String callEnded = 'assets/sounds/call_ended.mp3';

  bool get _useNativeCallSounds =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  MediaItem _mediaItem(String assetPath) {
    final title = switch (assetPath) {
      incomingCall => 'Incoming call',
      callConnecting => 'Connecting call',
      outgoingRing => 'Outgoing call',
      callEnded => 'Call ended',
      _ => 'Call sound',
    };

    return MediaItem(
      id: 'freedom-call-sound:$assetPath',
      title: title,
      album: 'Freedom calls',
    );
  }

  static const AudioSessionConfiguration _callAudioConfiguration =
      AudioSessionConfiguration(
        avAudioSessionCategory: AVAudioSessionCategory.playAndRecord,
        avAudioSessionCategoryOptions:
            AVAudioSessionCategoryOptions.allowBluetooth,
        avAudioSessionMode: AVAudioSessionMode.spokenAudio,
        avAudioSessionRouteSharingPolicy:
            AVAudioSessionRouteSharingPolicy.defaultPolicy,
        avAudioSessionSetActiveOptions: AVAudioSessionSetActiveOptions.none,
        androidAudioAttributes: AndroidAudioAttributes(
          contentType: AndroidAudioContentType.speech,
          flags: AndroidAudioFlags.none,
          usage: AndroidAudioUsage.voiceCommunication,
        ),
        androidAudioFocusGainType: AndroidAudioFocusGainType.gain,
        androidWillPauseWhenDucked: true,
      );

  Future<void> playIncomingCall() {
    return _playLoop(incomingCall);
  }

  Future<void> playOutgoingRing() {
    return _playLoop(outgoingRing);
  }

  Future<void> playConnecting() {
    return _playLoop(callConnecting);
  }

  Future<void> playEnded() async {
    await stopLoop();
    await _playEffect(callEnded);
  }

  Future<void> stopAll() async {
    if (_useNativeCallSounds) {
      _loopGeneration++;
      try {
        await _nativeCallSounds.invokeMethod<void>('stopAll');
      } catch (error) {
        debugPrint('CALL SOUND NATIVE STOP ALL ERROR: $error');
      }
      return;
    }

    await stopLoop();
    await _effectPlayer.stop();
  }

  Future<void> resetAudioSession() async {
    try {
      final session = await AudioSession.instance;
      await session.configure(const AudioSessionConfiguration.music());
    } catch (error) {
      debugPrint('CALL SOUND RESET AUDIO SESSION ERROR: $error');
    }
  }

  Future<void> stopLoop() async {
    _loopGeneration++;
    if (_useNativeCallSounds) {
      try {
        await _nativeCallSounds.invokeMethod<void>('stopLoop');
      } catch (error) {
        debugPrint('CALL SOUND NATIVE STOP LOOP ERROR: $error');
      }
      return;
    }

    try {
      await _loopPlayer.stop();
    } catch (error) {
      debugPrint('CALL SOUND STOP LOOP ERROR: $error');
    }
  }

  Future<void> _playLoop(String assetPath) async {
    final generation = ++_loopGeneration;
    if (_useNativeCallSounds) {
      try {
        await _nativeCallSounds.invokeMethod<void>('playLoop', {
          'asset': assetPath,
        });
        debugPrint('CALL SOUND NATIVE LOOP START: $assetPath');
      } catch (error) {
        debugPrint('CALL SOUND NATIVE LOOP ERROR: $assetPath $error');
      }
      return;
    }

    try {
      final session = await AudioSession.instance;
      await session.configure(_callAudioConfiguration);
      await session.setActive(true);
      await _effectPlayer.stop();
      await _loopPlayer.stop();
      await _loopPlayer.setVolume(1.0);
      await _ringEnhancer.setEnabled(true);
      await _ringEnhancer.setTargetGain(8.0);
      await _loopPlayer.setLoopMode(LoopMode.one);
      await _loopPlayer.setAudioSource(
        AudioSource.asset(assetPath, tag: _mediaItem(assetPath)),
      );
      if (generation != _loopGeneration) {
        await _loopPlayer.stop();
        return;
      }
      debugPrint('CALL SOUND LOOP START: $assetPath');
      await _loopPlayer.play();
    } catch (error) {
      debugPrint('CALL SOUND LOOP ERROR: $assetPath $error');
    }
  }

  Future<void> _playEffect(String assetPath) async {
    if (_useNativeCallSounds) {
      try {
        await _nativeCallSounds.invokeMethod<void>('playEffect', {
          'asset': assetPath,
        });
        debugPrint('CALL SOUND NATIVE EFFECT START: $assetPath');
      } catch (error) {
        debugPrint('CALL SOUND NATIVE EFFECT ERROR: $assetPath $error');
      }
      return;
    }

    try {
      final session = await AudioSession.instance;
      await session.configure(_callAudioConfiguration);
      await session.setActive(true);
      await _effectPlayer.stop();
      await _effectPlayer.setVolume(1.0);
      await _effectPlayer.setLoopMode(LoopMode.off);
      await _effectPlayer.setAudioSource(
        AudioSource.asset(assetPath, tag: _mediaItem(assetPath)),
      );
      debugPrint('CALL SOUND EFFECT START: $assetPath');
      await _effectPlayer.play();
    } catch (error) {
      debugPrint('CALL SOUND EFFECT ERROR: $assetPath $error');
    }
  }
}
