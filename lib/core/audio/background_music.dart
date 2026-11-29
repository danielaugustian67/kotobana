import 'dart:async';
import 'dart:io' show Platform;

import 'package:audio_session/audio_session.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:just_audio/just_audio.dart';

/// Tells pages when another page is pushed over them, so menu music can stop during lessons.
final routeObserver = RouteObserver<ModalRoute<void>>();

/// Quiet looping music for the menu screens. It never interrupts the user's own music: it doesn't start
/// while other audio plays, mixes instead of taking audio focus, and follows the iOS silent switch.
class BackgroundMusic {
  BackgroundMusic({FlutterSecureStorage? storage}) : _store = storage ?? const FlutterSecureStorage();

  static const _asset = 'assets/music/home.mp3';
  static const _volume = 0.3;
  static const _mutedKey = 'music_muted';

  final FlutterSecureStorage _store;
  final muted = ValueNotifier(false);
  AudioPlayer? _player;
  Future<void>? _ready;
  var _wanted = false;
  Timer? _fade;

  Future<void> _init() async {
    muted.value = await _store.read(key: _mutedKey) == 'true';
    final session = await AudioSession.instance;
    await session.configure(const AudioSessionConfiguration(avAudioSessionCategory: AVAudioSessionCategory.ambient));
    final player = AudioPlayer(handleAudioSessionActivation: false, handleInterruptions: false);
    await player.setAsset(_asset);
    await player.setLoopMode(LoopMode.one);
    _player = player;
  }

  /// Whether a menu is showing with the app in front. Music plays when this is true and it isn't muted.
  Future<void> setWanted(bool wanted) async {
    _wanted = wanted;
    try {
      await (_ready ??= _init());
      await _apply();
    } catch (e) {
      // No music is better than a crash (missing codec, plugin unavailable).
      debugPrint('Background music unavailable: $e');
    }
  }

  Future<void> toggleMute() async {
    muted.value = !muted.value;
    await _store.write(key: _mutedKey, value: '${muted.value}');
    await setWanted(_wanted);
  }

  Future<void> _apply() async {
    final player = _player;
    if (player == null) return;
    _fade?.cancel();
    if (!_wanted || muted.value) return player.pause();
    if (player.playing || await _otherAudioPlaying()) return;
    // Fade in over ~1.5 s.
    await player.setVolume(0);
    unawaited(player.play());
    var step = 0;
    _fade = Timer.periodic(const Duration(milliseconds: 100), (t) {
      player.setVolume(_volume * ++step / 15);
      if (step == 15) t.cancel();
    });
  }

  Future<bool> _otherAudioPlaying() async {
    if (Platform.isIOS) return AVAudioSession().isOtherAudioPlaying;
    if (Platform.isAndroid) return AndroidAudioManager().isMusicActive();
    return false;
  }

  Future<void> dispose() async {
    _fade?.cancel();
    muted.dispose();
    await _player?.dispose();
  }
}
