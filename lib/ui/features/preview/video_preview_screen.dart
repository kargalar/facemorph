import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:share_plus/share_plus.dart';
import 'package:video_player/video_player.dart';

import '../../../core/l10n/app_strings.dart';
import 'widgets/preview_studio_widgets.dart';

class VideoPreviewScreen extends StatefulWidget {
  const VideoPreviewScreen({
    required this.file,
    required this.savedToDownloads,
    this.onShare,
    super.key,
  });

  final File file;
  final bool savedToDownloads;
  final Future<void> Function(File file)? onShare;

  @override
  State<VideoPreviewScreen> createState() => _VideoPreviewScreenState();
}

class _VideoPreviewScreenState extends State<VideoPreviewScreen> {
  static const _speeds = [0.5, 1.0, 1.5, 2.0];

  late VideoPlayerController _controller;
  late Future<void> _initialization;
  bool _looping = true;
  double _playbackSpeed = 1.0;
  bool _isScrubbing = false;
  double _scrubMillis = 0;
  bool _sharing = false;
  String? _fileSizeLabel;

  @override
  void initState() {
    super.initState();
    _setupController();
    unawaited(_loadFileSize());
  }

  void _setupController() {
    _controller = VideoPlayerController.file(widget.file);
    _initialization = _initialize(_controller)..ignore();
  }

  Future<void> _initialize(VideoPlayerController controller) async {
    await controller.initialize();
    await controller.setLooping(_looping);
    await controller.setPlaybackSpeed(_playbackSpeed);
    await controller.play();
  }

  Future<void> _retryInitialization() async {
    final previous = _controller;
    setState(_setupController);
    await previous.dispose();
  }

  Future<void> _loadFileSize() async {
    try {
      if (!await widget.file.exists()) return;
      final bytes = await widget.file.length();
      if (!mounted || bytes <= 0) return;
      final label = bytes >= 1024 * 1024
          ? '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB'
          : '${(bytes / 1024).round()} KB';
      setState(() => _fileSizeLabel = label);
    } catch (_) {
      // File metadata is purely decorative.
    }
  }

  Future<void> _togglePlayPause() async {
    if (!_controller.value.isInitialized) return;
    if (_controller.value.isPlaying) {
      await _controller.pause();
    } else {
      await _controller.play();
    }
  }

  Future<void> _replay() async {
    if (!_controller.value.isInitialized) return;
    await _controller.seekTo(Duration.zero);
    await _controller.play();
  }

  Future<void> _toggleLooping() async {
    final next = !_looping;
    setState(() => _looping = next);
    if (_controller.value.isInitialized) {
      await _controller.setLooping(next);
    }
  }

  Future<void> _cycleSpeed() async {
    final nextIndex = (_speeds.indexOf(_playbackSpeed) + 1) % _speeds.length;
    final nextSpeed = _speeds[nextIndex];
    setState(() => _playbackSpeed = nextSpeed);
    if (_controller.value.isInitialized) {
      await _controller.setPlaybackSpeed(nextSpeed);
    }
  }

  Future<void> _shareVideo() async {
    if (_sharing) return;
    final strings = AppStrings.of(context);
    setState(() => _sharing = true);
    try {
      if (widget.onShare != null) {
        await widget.onShare!(widget.file);
      } else {
        await SharePlus.instance.share(
          ShareParams(
            files: [XFile(widget.file.path)],
            title: strings.appName,
          ),
        );
      }
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(strings.shareFailed)));
    } finally {
      if (mounted) setState(() => _sharing = false);
    }
  }

  @override
  void dispose() {
    unawaited(_controller.dispose());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final strings = AppStrings.of(context);
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.light,
      child: Theme(
        data: buildPreviewStudioTheme(),
        child: Scaffold(
          backgroundColor: PreviewStudioPalette.canvas,
          body: PreviewStudioBackdrop(
            child: SafeArea(
              child: Column(
                children: [
                  _buildHeader(strings),
                  Expanded(
                    child: FutureBuilder<void>(
                      future: _initialization,
                      builder: (context, snapshot) {
                        if (snapshot.hasError) {
                          return _buildErrorState(strings);
                        }
                        if (snapshot.connectionState != ConnectionState.done) {
                          return _buildLoadingState();
                        }
                        return _buildReadyBody(strings);
                      },
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildHeader(AppStrings strings) => ValueListenableBuilder<VideoPlayerValue>(
    valueListenable: _controller,
    builder: (context, value, _) {
      final subtitle = _metadataSubtitle(value);
      return Padding(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 4),
        child: Row(
          children: [
            StudioGlassButton(
              icon: Icons.arrow_back_ios_new_rounded,
              iconSize: 18,
              onPressed: () => Navigator.of(context).maybePop(),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                children: [
                  Text(
                    strings.videoPreviewTitle,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: PreviewStudioPalette.textPrimary,
                      fontSize: 18,
                      fontWeight: FontWeight.w700,
                      letterSpacing: -0.4,
                    ),
                  ),
                  if (subtitle != null) ...[
                    const SizedBox(height: 2),
                    Text(
                      subtitle,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: PreviewStudioPalette.textSecondary,
                        fontSize: 12,
                        fontWeight: FontWeight.w500,
                        fontFeatures: [FontFeature.tabularFigures()],
                      ),
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(width: 12),
            StudioGlassButton(
              icon: Icons.ios_share_rounded,
              tooltip: strings.shareVideo,
              onPressed: _sharing ? null : _shareVideo,
            ),
          ],
        ),
      );
    },
  );

  String? _metadataSubtitle(VideoPlayerValue value) {
    final parts = <String>[];
    if (value.isInitialized) {
      final size = value.size;
      if (size.width > 0 && size.height > 0) {
        parts.add('${size.width.round()}×${size.height.round()}');
      }
      if (value.duration > Duration.zero) {
        parts.add(formatTimestamp(value.duration));
      }
    }
    if (_fileSizeLabel != null) {
      parts.add(_fileSizeLabel!);
    }
    if (parts.isEmpty) return null;
    return parts.join(' · ');
  }

  Widget _buildLoadingState() => Center(
    child: Padding(
      padding: const EdgeInsets.all(24),
      child: AspectRatio(
        aspectRatio: 4 / 5,
        child: Container(
          decoration: BoxDecoration(
            color: PreviewStudioPalette.surface,
            borderRadius: BorderRadius.circular(26),
            border: Border.all(color: PreviewStudioPalette.borderStrong),
          ),
          child: const Center(
            child: CircularProgressIndicator(
              color: PreviewStudioPalette.accent,
              strokeWidth: 2.6,
            ),
          ),
        ),
      ),
    ),
  );

  Widget _buildErrorState(AppStrings strings) => Center(
    child: Padding(
      padding: const EdgeInsets.all(24),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 360),
        child: StudioSurfaceCard(
          padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 28),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 54,
                height: 54,
                decoration: BoxDecoration(
                  color: Colors.redAccent.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(18),
                ),
                child: const Icon(
                  Icons.videocam_off_rounded,
                  color: Colors.redAccent,
                  size: 28,
                ),
              ),
              const SizedBox(height: 16),
              Text(
                strings.exportFailed,
                textAlign: TextAlign.center,
                style: const TextStyle(
                  color: PreviewStudioPalette.textPrimary,
                  fontSize: 15.5,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 18),
              FilledButton.tonalIcon(
                onPressed: _retryInitialization,
                icon: const Icon(Icons.refresh_rounded),
                label: Text(strings.retry),
              ),
            ],
          ),
        ),
      ),
    ),
  );

  Widget _buildReadyBody(AppStrings strings) => Padding(
    padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
    child: Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 560),
        child: Column(
          children: [
            Expanded(child: Center(child: _buildVideoStage())),
            const SizedBox(height: 10),
            StudioStatusPill(
              icon: widget.savedToDownloads
                  ? Icons.check_circle_rounded
                  : Icons.info_outline_rounded,
              label: widget.savedToDownloads
                  ? strings.videoSavedToDownloads
                  : strings.videoNotSavedToDownloads,
              tint: widget.savedToDownloads
                  ? PreviewStudioPalette.success
                  : PreviewStudioPalette.warning,
            ),
            const SizedBox(height: 10),
            _buildPlaybackDock(strings),
          ],
        ),
      ),
    ),
  );

  Widget _buildVideoStage() {
    final rawRatio = _controller.value.aspectRatio;
    final aspectRatio = rawRatio.isFinite && rawRatio > 0 ? rawRatio : 4 / 5;

    return AspectRatio(
      aspectRatio: aspectRatio,
      child: Container(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(26),
          border: Border.all(
            color: PreviewStudioPalette.borderStrong,
            width: 1.5,
          ),
          boxShadow: [
            BoxShadow(
              color: PreviewStudioPalette.accent.withValues(alpha: 0.14),
              blurRadius: 36,
              spreadRadius: -8,
              offset: const Offset(0, 14),
            ),
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.65),
              blurRadius: 28,
              offset: const Offset(0, 16),
            ),
          ],
        ),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(24.5),
          clipBehavior: Clip.antiAlias,
          child: GestureDetector(
            onTap: _togglePlayPause,
            child: ValueListenableBuilder<VideoPlayerValue>(
              valueListenable: _controller,
              builder: (context, value, _) => Stack(
                fit: StackFit.expand,
                children: [
                  ColoredBox(
                    color: Colors.black,
                    child: VideoPlayer(_controller),
                  ),
                  if (_playbackSpeed != 1.0)
                    Positioned(
                      top: 12,
                      left: 12,
                      child: StudioStatusPill(
                        label: '${_formatSpeed(_playbackSpeed)}×',
                        background: Colors.black.withValues(alpha: 0.58),
                        borderColor: Colors.white.withValues(alpha: 0.16),
                        textColor: Colors.white,
                      ),
                    ),
                  IgnorePointer(
                    child: Center(
                      child: AnimatedOpacity(
                        opacity: value.isPlaying ? 0.0 : 1.0,
                        duration: const Duration(milliseconds: 180),
                        child: Container(
                          width: 60,
                          height: 60,
                          decoration: BoxDecoration(
                            color: Colors.black.withValues(alpha: 0.56),
                            shape: BoxShape.circle,
                            border: Border.all(
                              color: Colors.white.withValues(alpha: 0.28),
                            ),
                          ),
                          child: const Icon(
                            Icons.play_arrow_rounded,
                            color: Colors.white,
                            size: 34,
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildPlaybackDock(AppStrings strings) => StudioSurfaceCard(
    padding: const EdgeInsets.fromLTRB(14, 8, 14, 12),
    child: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        ValueListenableBuilder<VideoPlayerValue>(
          valueListenable: _controller,
          builder: (context, value, _) {
            final totalMs = value.duration.inMilliseconds;
            final maxMs = totalMs > 0 ? totalMs.toDouble() : 1.0;
            final positionMs = _isScrubbing
                ? _scrubMillis.clamp(0.0, maxMs)
                : value.position.inMilliseconds.toDouble().clamp(0.0, maxMs);
            final displayPosition = Duration(milliseconds: positionMs.round());

            return Column(
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(
                      formatTimestamp(displayPosition),
                      style: const TextStyle(
                        color: PreviewStudioPalette.textSecondary,
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        fontFeatures: [FontFeature.tabularFigures()],
                      ),
                    ),
                    Text(
                      formatTimestamp(value.duration),
                      style: const TextStyle(
                        color: PreviewStudioPalette.textMuted,
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        fontFeatures: [FontFeature.tabularFigures()],
                      ),
                    ),
                  ],
                ),
                Slider(
                  value: positionMs,
                  min: 0,
                  max: maxMs,
                  onChangeStart: totalMs <= 0
                      ? null
                      : (_) => setState(() {
                          _isScrubbing = true;
                          _scrubMillis = positionMs;
                        }),
                  onChanged: totalMs <= 0
                      ? null
                      : (next) => setState(() => _scrubMillis = next),
                  onChangeEnd: totalMs <= 0
                      ? null
                      : (next) async {
                          await _controller.seekTo(
                            Duration(milliseconds: next.round()),
                          );
                          if (mounted) {
                            setState(() => _isScrubbing = false);
                          }
                        },
                ),
                const SizedBox(height: 2),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                  children: [
                    StudioGlassButton(
                      icon: Icons.repeat_rounded,
                      tooltip: strings.loopVideo,
                      active: _looping,
                      onPressed: _toggleLooping,
                    ),
                    StudioGlassButton(
                      icon: Icons.replay_rounded,
                      tooltip: strings.replayVideo,
                      onPressed: _replay,
                    ),
                    IconButton.filled(
                      tooltip: value.isPlaying
                          ? strings.pausePreview
                          : strings.playJourney,
                      style: IconButton.styleFrom(
                        minimumSize: const Size(54, 54),
                        backgroundColor: Colors.white,
                        foregroundColor: PreviewStudioPalette.canvas,
                      ),
                      onPressed: _togglePlayPause,
                      icon: Icon(
                        value.isPlaying
                            ? Icons.pause_rounded
                            : Icons.play_arrow_rounded,
                        size: 30,
                      ),
                    ),
                    Tooltip(
                      message: strings.playbackSpeed,
                      child: Material(
                        color: _playbackSpeed == 1.0
                            ? Colors.white.withValues(alpha: 0.08)
                            : PreviewStudioPalette.accentSoft,
                        borderRadius: BorderRadius.circular(999),
                        clipBehavior: Clip.antiAlias,
                        child: InkWell(
                          onTap: _cycleSpeed,
                          child: Container(
                            height: 42,
                            constraints: const BoxConstraints(minWidth: 54),
                            padding: const EdgeInsets.symmetric(horizontal: 12),
                            decoration: BoxDecoration(
                              borderRadius: BorderRadius.circular(999),
                              border: Border.all(
                                color: _playbackSpeed == 1.0
                                    ? PreviewStudioPalette.borderStrong
                                    : PreviewStudioPalette.accent.withValues(
                                        alpha: 0.5,
                                      ),
                              ),
                            ),
                            alignment: Alignment.center,
                            child: Text(
                              '${_formatSpeed(_playbackSpeed)}×',
                              style: TextStyle(
                                color: _playbackSpeed == 1.0
                                    ? PreviewStudioPalette.textPrimary
                                    : PreviewStudioPalette.accent,
                                fontSize: 13,
                                fontWeight: FontWeight.w700,
                                fontFeatures: const [
                                  FontFeature.tabularFigures(),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            );
          },
        ),
        const SizedBox(height: 10),
        StudioPrimaryButton(
          label: strings.shareVideo,
          icon: Icons.ios_share_rounded,
          loading: _sharing,
          onPressed: _sharing ? null : _shareVideo,
        ),
      ],
    ),
  );

  String _formatSpeed(double speed) =>
      speed == speed.roundToDouble() ? speed.toInt().toString() : '$speed';
}
