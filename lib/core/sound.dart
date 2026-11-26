import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../data/emote.dart';

enum Sfx { card, deal, bid, turn, tick, win, lose, trick, click }

class SoundService {
  SoundService._();
  static final SoundService instance = SoundService._();

  final ValueNotifier<bool> enabled = ValueNotifier<bool>(true);
  final ValueNotifier<bool> voices = ValueNotifier<bool>(true);
  final ValueNotifier<bool> voiceAssetsAvailable = ValueNotifier<bool>(false);
  final Set<String> _voiceAssets = {};
  AudioPlayer? _voicePlayer;
  bool _startingVoice = false;

  final ValueNotifier<bool> haptics = ValueNotifier<bool>(true);
  final ValueNotifier<double> volume = ValueNotifier<double>(0.85);
  final ValueNotifier<bool> turnAlert = ValueNotifier<bool>(true);

  final List<AudioPlayer> _pool = [];
  final Map<Sfx, DateTime> _lastPlayed = {};
  final Map<Sfx, AssetSource> _sources = {
    for (final sfx in Sfx.values) sfx: AssetSource('sounds/${sfx.name}.wav'),
  };
  int _nextIdx = 0;
  bool _initialized = false;
  bool _inBackground = false;
  static const int _poolSize = 6;

  /// يُستدعى عند تغير حالة التطبيق (مثل قفل الشاشة أو الخروج للخلفية).
  void onAppLifecycleChanged(AppLifecycleState state) {
    _inBackground =
        state == AppLifecycleState.paused ||
        state == AppLifecycleState.inactive ||
        state == AppLifecycleState.hidden;
    if (_inBackground) {
      stopAll();
    }
  }

  /// إيقاف فوري لكل الأصوات التي تعمل حالياً.
  Future<void> stopAll() async {
    await Future.wait([stopVoices(), _stopEffects()]);
  }

  Future<void> _stopEffects() async {
    for (final p in _pool) {
      try {
        await p.stop();
      } catch (_) {}
    }
  }

  Future<void> init() async {
    final prefs = await SharedPreferences.getInstance();
    try {
      final manifest = await AssetManifest.loadFromAssetBundle(rootBundle);
      const prefix = 'assets/';
      _voiceAssets.addAll(
        manifest
            .listAssets()
            .where(
              (path) =>
                  path.startsWith('${prefix}sounds/player_') &&
                  path.endsWith('.mp3'),
            )
            .map((path) => path.substring(prefix.length)),
      );
      voiceAssetsAvailable.value = _voiceAssets.isNotEmpty;
    } catch (error) {
      debugPrint('Could not read character audio assets: $error');
    }
    voices.value = prefs.getBool('table_voice_enabled') ?? true;
    enabled.value = prefs.getBool('sound_enabled') ?? true;
    haptics.value = prefs.getBool('haptics_enabled') ?? true;
    volume.value = prefs.getDouble('sound_volume') ?? 0.85;
    turnAlert.value = prefs.getBool('sound_turn_alert') ?? true;

    try {
      await AudioPlayer.global.setAudioContext(
        AudioContext(
          android: const AudioContextAndroid(
            isSpeakerphoneOn: false,
            stayAwake: false,
            contentType: AndroidContentType.sonification,
            usageType: AndroidUsageType.game,
            audioFocus: AndroidAudioFocus.none,
          ),
          iOS: AudioContextIOS(category: AVAudioSessionCategory.ambient),
        ),
      );
      await _ensurePool();
      _initialized = true;
    } catch (_) {}
  }

  Future<AudioPlayer> _createPlayer() async {
    final p = AudioPlayer();
    await p.setReleaseMode(ReleaseMode.stop);
    try {
      // lowLatency (SoundPool على أندرويد) يمنع تقطيع الفريمات أثناء توزيع ولعب الورق
      await p.setPlayerMode(PlayerMode.lowLatency);
    } catch (_) {
      await p.setPlayerMode(PlayerMode.mediaPlayer);
    }
    return p;
  }

  Future<void> _ensurePool() async {
    if (_pool.isNotEmpty) return;
    for (var i = 0; i < _poolSize; i++) {
      _pool.add(await _createPlayer());
    }
  }

  Future<void> setEnabled(bool value) async {
    enabled.value = value;
    if (!value) await _stopEffects();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool('sound_enabled', value);
  }

  bool hasPhrase(int seat, String phrase) =>
      _voiceAssets.contains(tableVoiceAsset(seat, phrase));

  Future<void> setVoices(bool value) async {
    voices.value = value;
    if (!value) await stopVoices();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool('table_voice_enabled', value);
  }

  Future<void> playPhrase(
    int seat,
    String phrase, {
    bool interrupt = false,
  }) async {
    final asset = tableVoiceAsset(seat, phrase);
    if (_inBackground ||
        !voices.value ||
        _startingVoice ||
        asset == null ||
        !_voiceAssets.contains(asset)) {
      return;
    }
    final player = _voicePlayer ??= AudioPlayer();
    if (player.state == PlayerState.playing && !interrupt) return;
    _startingVoice = true;
    try {
      await player.play(AssetSource(asset), volume: volume.value);
      if (_inBackground || !voices.value) await player.stop();
    } catch (error) {
      debugPrint('Could not play character audio: $error');
    } finally {
      _startingVoice = false;
    }
  }

  Future<void> stopVoices() async {
    try {
      await _voicePlayer?.stop();
    } catch (error) {
      debugPrint('Could not stop character audio: $error');
    }
  }

  Future<void> setHaptics(bool value) async {
    haptics.value = value;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool('haptics_enabled', value);
  }

  Future<void> setVolume(double value) async {
    volume.value = value;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setDouble('sound_volume', value);
  }

  Future<void> setTurnAlert(bool value) async {
    turnAlert.value = value;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool('sound_turn_alert', value);
  }

  void tap() {
    if (_inBackground) return;
    if (haptics.value) HapticFeedback.selectionClick();
  }

  void impact() {
    if (_inBackground) return;
    if (haptics.value) HapticFeedback.mediumImpact();
  }

  Future<void> play(Sfx sfx) async {
    if (_inBackground || !enabled.value) return;
    if (sfx == Sfx.turn && !turnAlert.value) return;

    final now = DateTime.now();
    final prev = _lastPlayed[sfx];
    if (prev != null && now.difference(prev).inMilliseconds < 35) return;
    _lastPlayed[sfx] = now;

    try {
      if (!_initialized) {
        await _ensurePool();
        _initialized = true;
      }
      if (_pool.isEmpty) return;

      var idx = _nextIdx;
      for (var i = 0; i < _pool.length; i++) {
        final candidate = (_nextIdx + i) % _pool.length;
        if (_pool[candidate].state != PlayerState.playing) {
          idx = candidate;
          break;
        }
      }
      _nextIdx = (idx + 1) % _pool.length;

      final source = _sources[sfx]!;
      final player = _pool[idx];
      try {
        await player.play(source, volume: volume.value);
      } catch (_) {
        // استبدال المشغل تلقائياً إذا تعطل لضمان عدم توقف الصوت أبداً.
        try {
          await player.dispose();
        } catch (_) {}
        final fresh = await _createPlayer();
        _pool[idx] = fresh;
        await fresh.play(source, volume: volume.value);
      }
    } catch (_) {}
  }
}
