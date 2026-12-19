import 'dart:async';

import 'package:audio_service/audio_service.dart';
import 'package:flutter/foundation.dart';
import 'package:just_audio/just_audio.dart';

class AudioPlayerHandler extends BaseAudioHandler with SeekHandler {
  final AudioPlayer _player = AudioPlayer();
  String? _currentStreamUrl;
  int _loadRequestId = 0;

  late final StreamSubscription<PlaybackEvent> _playbackEventSub;
  late final StreamSubscription<PlayerState> _playerStateSub;

  AudioPlayerHandler() {
    _playbackEventSub = _player.playbackEventStream.listen(
      _broadcastPlaybackEvent,
      onError: (Object error, StackTrace stackTrace) {
        if (kDebugMode) {
          debugPrint('[AudioPlayerHandler] Stream error: $error');
        }
        playbackState.add(
          playbackState.value.copyWith(
            processingState: AudioProcessingState.error,
            playing: false,
            errorMessage: error.toString(),
          ),
        );
      },
    );

    // Also listen to playerStateStream so play/pause changes reflect immediately
    _playerStateSub = _player.playerStateStream.listen((_) {
      _broadcastPlaybackEvent(_player.playbackEvent);
    });
  }

  /// Call this from RadioScreen to load and play a station
  Future<void> playStation(
    String url,
    String title,
    String artist,
    String imageUrl,
  ) async {
    final cleanUrl = url.trim();
    final Uri? streamUri = Uri.tryParse(cleanUrl);
    if (cleanUrl.isEmpty ||
        streamUri == null ||
        !(streamUri.isScheme('http') || streamUri.isScheme('https'))) {
      if (kDebugMode) {
        debugPrint('[AudioPlayerHandler] Invalid station URL: "$url"');
      }
      throw ArgumentError('Invalid radio stream URL');
    }

    final int requestId = ++_loadRequestId;
    _currentStreamUrl = cleanUrl;

    final Uri? artUri =
        imageUrl.trim().isNotEmpty ? Uri.tryParse(imageUrl.trim()) : null;

    mediaItem.add(
      MediaItem(
        id: Uri.encodeComponent(cleanUrl),
        title: title.trim().isNotEmpty ? title.trim() : 'Unknown Station',
        artist: artist.trim().isNotEmpty ? artist.trim() : 'Live Radio',
        album: 'ArinaCave Radio',
        artUri: artUri,
        duration: null,
        extras: <String, dynamic>{'streamUrl': cleanUrl, 'isLive': true},
      ),
    );

    // Show loading state immediately in notification & listeners
    playbackState.add(
      playbackState.value.copyWith(
        processingState: AudioProcessingState.loading,
        playing: false,
      ),
    );

    try {
      await _player.setAudioSource(AudioSource.uri(streamUri));

      // Abort if user switched stations while this one was loading
      if (requestId != _loadRequestId) return;

      // Do NOT await _player.play() because it only completes when stopped/paused
      unawaited(
        _player.play().catchError((Object e) {
          if (kDebugMode) {
            debugPrint('[AudioPlayerHandler] Async play error: $e');
          }
        }),
      );

      if (kDebugMode) {
        debugPrint('[AudioPlayerHandler] Now playing: $title — $cleanUrl');
      }
    } on PlayerInterruptedException catch (e) {
      // Expected when the user quickly switches to another station
      if (kDebugMode) {
        debugPrint(
          '[AudioPlayerHandler] Station load interrupted: ${e.message}',
        );
      }
    } on PlayerException catch (e) {
      if (requestId == _loadRequestId) {
        playbackState.add(
          playbackState.value.copyWith(
            processingState: AudioProcessingState.error,
            playing: false,
            errorMessage: e.message,
          ),
        );
      }
      rethrow;
    } catch (e) {
      if (requestId == _loadRequestId) {
        playbackState.add(
          playbackState.value.copyWith(
            processingState: AudioProcessingState.error,
            playing: false,
            errorMessage: e.toString(),
          ),
        );
      }
      rethrow;
    }
  }

  void _broadcastPlaybackEvent(PlaybackEvent event) {
    if (playbackState.isClosed) return;
    playbackState.add(_transformEvent(event));
  }

  PlaybackState _transformEvent(PlaybackEvent event) {
    final playing = _player.playing;
    return PlaybackState(
      controls: [
        if (playing) MediaControl.pause else MediaControl.play,
        MediaControl.stop,
      ],
      systemActions: const {
        MediaAction.play,
        MediaAction.pause,
        MediaAction.stop,
      },
      androidCompactActionIndices: const [0, 1],
      processingState: _mapProcessingState(_player.processingState),
      playing: playing,
      updatePosition: _player.position,
      bufferedPosition: _player.bufferedPosition,
      speed: _player.speed,
      queueIndex: event.currentIndex ?? 0,
    );
  }

  AudioProcessingState _mapProcessingState(ProcessingState state) {
    switch (state) {
      case ProcessingState.idle:
        return AudioProcessingState.idle;
      case ProcessingState.loading:
        return AudioProcessingState.loading;
      case ProcessingState.buffering:
        return AudioProcessingState.buffering;
      case ProcessingState.ready:
        return AudioProcessingState.ready;
      case ProcessingState.completed:
        return AudioProcessingState.completed;
    }
  }

  // ─── BaseAudioHandler overrides ─────────────────────────────────────────────

  @override
  Future<void> play() async {
    final url = _currentStreamUrl;
    if (url == null || url.isEmpty) {
      if (kDebugMode) {
        debugPrint('[AudioPlayerHandler] play() called with no stream URL.');
      }
      return;
    }

    if (_player.processingState == ProcessingState.idle) {
      final uri = Uri.tryParse(url);
      if (uri == null) return;
      await _player.setAudioSource(AudioSource.uri(uri));
    }

    unawaited(
      _player.play().catchError((Object e) {
        if (kDebugMode) {
          debugPrint('[AudioPlayerHandler] Error during play(): $e');
        }
      }),
    );
  }

  @override
  Future<void> pause() async {
    await _player.pause();
  }

  @override
  Future<void> stop() async {
    _loadRequestId++;
    await _player.stop();

    if (!playbackState.isClosed) {
      playbackState.add(
        playbackState.value.copyWith(
          processingState: AudioProcessingState.idle,
          playing: false,
        ),
      );
    }

    await super.stop();
  }

  @override
  Future<void> seek(Duration position) async {
    await _player.seek(position);
  }

  @override
  Future<void> setSpeed(double speed) async {
    await _player.setSpeed(speed);
  }

  @override
  Future<void> onTaskRemoved() async {
    await stop();
  }

  @override
  Future<void> onNotificationDeleted() async {
    await stop();
  }

  Future<void> dispose() async {
    await _playbackEventSub.cancel();
    await _playerStateSub.cancel();
    await _player.dispose();
  }
}