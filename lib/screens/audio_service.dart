import 'dart:async';

import 'package:audio_session/audio_session.dart';
import 'package:flutter/material.dart';
import 'package:just_audio/just_audio.dart';

class AudioService {
  static final AudioService _instance = AudioService._internal();
  factory AudioService() => _instance;
  AudioService._internal();

  final AudioPlayer _audioPlayer = AudioPlayer();
  RadioStation? _currentStation;
  bool _isPlaying = false;
  bool _isBuffering = false;
  Duration? _currentPosition;
  Duration? _totalDuration;

  bool _isInitialized = false;
  Future<void>? _initializingFuture;
  int _loadRequestId = 0;

  final List<StreamSubscription<dynamic>> _playerSubscriptions = [];

  final StreamController<bool> _playingStateController =
      StreamController<bool>.broadcast();
  final StreamController<bool> _bufferingStateController =
      StreamController<bool>.broadcast();
  final StreamController<Duration?> _positionController =
      StreamController<Duration?>.broadcast();
  final StreamController<Duration?> _durationController =
      StreamController<Duration?>.broadcast();
  final StreamController<RadioStation?> _stationController =
      StreamController<RadioStation?>.broadcast();

  // Public streams for UI to listen to
  Stream<bool> get playingStateStream => _playingStateController.stream;
  Stream<bool> get bufferingStateStream => _bufferingStateController.stream;
  Stream<Duration?> get positionStream => _positionController.stream;
  Stream<Duration?> get durationStream => _durationController.stream;
  Stream<RadioStation?> get stationStream => _stationController.stream;

  RadioStation? get currentStation => _currentStation;
  bool get isPlaying => _isPlaying;
  bool get isBuffering => _isBuffering;
  Duration? get currentPosition => _currentPosition;
  Duration? get totalDuration => _totalDuration;

  void _safeAdd<T>(StreamController<T> controller, T value) {
    if (!controller.isClosed) {
      controller.add(value);
    }
  }

  Future<void> initialize() async {
    if (_isInitialized) return;
    if (_initializingFuture != null) {
      await _initializingFuture;
      return;
    }

    _initializingFuture = _performInitialize();
    try {
      await _initializingFuture;
    } finally {
      _initializingFuture = null;
    }
  }

  Future<void> _performInitialize() async {
    // Cancel any leftover subscriptions before attaching fresh listeners
    for (final sub in _playerSubscriptions) {
      await sub.cancel();
    }
    _playerSubscriptions.clear();

    try {
      final session = await AudioSession.instance;
      await session.configure(
        AudioSessionConfiguration(
          avAudioSessionCategory: AVAudioSessionCategory.playback,
          avAudioSessionCategoryOptions:
              AVAudioSessionCategoryOptions.allowBluetooth |
                  AVAudioSessionCategoryOptions.allowBluetoothA2dp |
                  AVAudioSessionCategoryOptions.allowAirPlay,
          avAudioSessionMode: AVAudioSessionMode.defaultMode,
          avAudioSessionRouteSharingPolicy:
              AVAudioSessionRouteSharingPolicy.defaultPolicy,
          avAudioSessionSetActiveOptions: AVAudioSessionSetActiveOptions.none,
          androidAudioAttributes: const AndroidAudioAttributes(
            contentType: AndroidAudioContentType.music,
            usage: AndroidAudioUsage.media,
          ),
          androidAudioFocusGainType: AndroidAudioFocusGainType.gain,
          androidWillPauseWhenDucked: true,
        ),
      );

      // Pause cleanly if headphones unplug or another app takes audio focus
      _playerSubscriptions.add(
        session.becomingNoisyEventStream.listen((_) {
          if (_isPlaying) {
            unawaited(pause());
          }
        }),
      );

      _playerSubscriptions.add(
        session.interruptionEventStream.listen((event) {
          if (event.begin) {
            if (event.type == AudioInterruptionType.pause ||
                event.type == AudioInterruptionType.unknown) {
              if (_isPlaying) {
                unawaited(pause());
              }
            }
          }
        }),
      );
    } catch (_) {}

    _playerSubscriptions.add(
      _audioPlayer.playerStateStream.listen((playerState) {
        _isPlaying = playerState.playing;
        _isBuffering =
            playerState.processingState == ProcessingState.buffering ||
                playerState.processingState == ProcessingState.loading;
        _safeAdd(_playingStateController, _isPlaying);
        _safeAdd(_bufferingStateController, _isBuffering);
      }),
    );

    _playerSubscriptions.add(
      _audioPlayer.positionStream.listen((position) {
        _currentPosition = position;
        _safeAdd(_positionController, position);
      }),
    );

    _playerSubscriptions.add(
      _audioPlayer.durationStream.listen((duration) {
        _totalDuration = duration;
        _safeAdd(_durationController, duration);
      }),
    );

    _playerSubscriptions.add(
      _audioPlayer.playbackEventStream.listen(
        (_) {},
        onError: (_) {
          _isBuffering = false;
          _isPlaying = false;
          _safeAdd(_bufferingStateController, false);
          _safeAdd(_playingStateController, false);
        },
      ),
    );

    _isInitialized = true;
  }

  Future<void> playStation(RadioStation station) async {
    await initialize();

    if (_currentStation?.id == station.id && _isPlaying) {
      await pause();
      return;
    }

    final cleanUrl = station.streamUrl.trim();
    final uri = Uri.tryParse(cleanUrl);
    if (cleanUrl.isEmpty ||
        uri == null ||
        !(uri.isScheme('http') || uri.isScheme('https'))) {
      throw ArgumentError('Invalid stream URL for ${station.name}');
    }

    final int requestId = ++_loadRequestId;

    _currentStation = station;
    _safeAdd(_stationController, station);

    _isBuffering = true;
    _safeAdd(_bufferingStateController, true);

    try {
      await _audioPlayer.setAudioSource(AudioSource.uri(uri));

      // Abort silently if the user tapped another station while loading
      if (requestId != _loadRequestId) return;

      // Start playback without awaiting completion (live radio streams never end)
      unawaited(
        _audioPlayer.play().catchError((_) {
          if (requestId == _loadRequestId) {
            _isBuffering = false;
            _isPlaying = false;
            _safeAdd(_bufferingStateController, false);
            _safeAdd(_playingStateController, false);
          }
        }),
      );

      _isBuffering = false;
      _safeAdd(_bufferingStateController, false);
    } on PlayerInterruptedException {
      // Expected when switching stations rapidly
      if (requestId == _loadRequestId) {
        _isBuffering = false;
        _safeAdd(_bufferingStateController, false);
      }
    } catch (e) {
      if (requestId == _loadRequestId) {
        _isBuffering = false;
        _isPlaying = false;
        _safeAdd(_bufferingStateController, false);
        _safeAdd(_playingStateController, false);
      }
      rethrow;
    }
  }

  Future<void> togglePlayback() async {
    if (_currentStation == null) return;
    await initialize();

    if (_isPlaying) {
      await pause();
    } else {
      if (_audioPlayer.processingState == ProcessingState.idle) {
        await playStation(_currentStation!);
      } else {
        _isPlaying = true;
        _safeAdd(_playingStateController, true);
        unawaited(
          _audioPlayer.play().catchError((_) {
            _isPlaying = false;
            _safeAdd(_playingStateController, false);
          }),
        );
      }
    }
  }

  Future<void> pause() async {
    await _audioPlayer.pause();
    _isPlaying = false;
    _safeAdd(_playingStateController, false);
  }

  Future<void> stop() async {
    _loadRequestId++;
    await _audioPlayer.stop();
    _isPlaying = false;
    _isBuffering = false;
    _currentPosition = null;
    _safeAdd(_playingStateController, false);
    _safeAdd(_bufferingStateController, false);
    _safeAdd(_positionController, null);
  }

  Future<void> dispose() async {
    _loadRequestId++;
    for (final sub in _playerSubscriptions) {
      await sub.cancel();
    }
    _playerSubscriptions.clear();
    _isInitialized = false;
    await _audioPlayer.dispose();
    await _playingStateController.close();
    await _bufferingStateController.close();
    await _positionController.close();
    await _durationController.close();
    await _stationController.close();
  }

  String formatDuration(Duration? duration) {
    if (duration == null) return '--:--';
    final hours = duration.inHours;
    final minutes = duration.inMinutes.remainder(60).toString().padLeft(2, '0');
    final seconds = duration.inSeconds.remainder(60).toString().padLeft(2, '0');
    if (hours > 0) {
      return '${hours.toString().padLeft(2, '0')}:$minutes:$seconds';
    }
    return '$minutes:$seconds';
  }
}

class RadioStation {
  final String id;
  final String name;
  final String description;
  final String streamUrl;
  final String logoUrl;
  final String language;
  final String category;
  final String country;
  final Color color;
  final String bitrate;

  RadioStation({
    required this.id,
    required this.name,
    required this.description,
    required this.streamUrl,
    required this.logoUrl,
    required this.language,
    required this.category,
    required this.country,
    required this.color,
    required this.bitrate,
  });
}
