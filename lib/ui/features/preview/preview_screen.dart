import 'dart:async';
import 'dart:io';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';

import '../../../config/app_constants.dart';
import '../../../core/l10n/app_strings.dart';
import '../../../domain/models/video_settings.dart';
import 'video_preview_screen.dart';
import 'view_models/preview_view_model.dart';
import 'widgets/preview_studio_widgets.dart';

class PreviewScreen extends StatefulWidget {
  const PreviewScreen({
    required this.viewModel,
    this.initialPhotoSeconds,
    super.key,
  });

  final PreviewViewModel viewModel;
  final double? initialPhotoSeconds;

  @override
  State<PreviewScreen> createState() => _PreviewScreenState();
}

class _PreviewScreenState extends State<PreviewScreen>
    with SingleTickerProviderStateMixin {
  static const _speedPresets = [0.05, 0.1, 0.2, 0.5, 1.0];

  late final _frames = [...widget.viewModel.photos]
    ..sort((a, b) => a.capturedAt.compareTo(b.capturedAt));
  late final _images = [
    for (final frame in _frames)
      frame.source.startsWith('http')
          ? CachedNetworkImageProvider(frame.source) as ImageProvider
          : FileImage(File(frame.source)),
  ];
  late final AnimationController _playback;
  late final TextEditingController _seconds;
  final _form = GlobalKey<FormState>();
  late VideoSettings _settings;
  int _cachedIndex = -1;

  @override
  void initState() {
    super.initState();
    final initialSeconds =
        widget.initialPhotoSeconds ?? AppConstants.videoDefaultPhotoSeconds;
    _seconds = TextEditingController(text: '$initialSeconds');
    _settings = VideoSettings(photoSeconds: initialSeconds);
    _playback = AnimationController(
      vsync: this,
      duration: _settings.duration(_frames.isEmpty ? 1 : _frames.length),
    )..addListener(_warmNext);
    if (_frames.length > 1) _playback.repeat();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _warmNext();
  }

  int get _index =>
      (_playback.value * _frames.length).floor().clamp(0, _frames.length - 1);

  void _warmNext() {
    if (!mounted || _frames.isEmpty || _index == _cachedIndex) return;
    _cachedIndex = _index;
    for (var offset = 0; offset < 3; offset++) {
      unawaited(
        precacheImage(_images[(_index + offset) % _images.length], context),
      );
    }
  }

  void _togglePlayback() {
    if (_frames.length < 2 || widget.viewModel.exporting) return;
    setState(() {
      if (_playback.isAnimating) {
        _playback.stop();
      } else {
        _playback.repeat();
      }
    });
  }

  void _stepFrame(int delta) {
    if (_frames.length < 2 || widget.viewModel.exporting) return;
    final target =
        ((_index + delta) % _frames.length + _frames.length) % _frames.length;
    setState(() {
      _playback.stop();
      _playback.value = ((target + 0.001) / _frames.length).clamp(0.0, 1.0);
    });
  }

  void _applyPreset(double seconds) {
    if (widget.viewModel.exporting) return;
    final label = seconds == 1.0 ? '1.0' : '$seconds';
    _seconds.value = TextEditingValue(
      text: label,
      selection: TextSelection.collapsed(offset: label.length),
    );
    _applyPhotoSeconds(seconds);
  }

  void _updateSettings() {
    if (!(_form.currentState?.validate() ?? false)) return;
    final parsed = double.parse(_seconds.text.replaceAll(',', '.'));
    _applyPhotoSeconds(parsed);
  }

  void _applyPhotoSeconds(double seconds) {
    final playing = _playback.isAnimating;
    setState(() {
      _settings = VideoSettings(
        photoSeconds: seconds,
        smoothTransition: _settings.smoothTransition,
      );
      _playback.stop();
      _playback.duration = _settings.duration(_frames.isEmpty ? 1 : _frames.length);
      _playback.value = 0;
      if (playing && _frames.length > 1) _playback.repeat();
    });
  }

  @override
  void dispose() {
    _playback.dispose();
    _seconds.dispose();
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
              child: _frames.isEmpty
                  ? _buildEmptyState(strings)
                  : Column(
                      children: [
                        _buildHeader(strings),
                        Expanded(
                          child: LayoutBuilder(
                            builder: (context, constraints) {
                              if (constraints.maxWidth >=
                                  AppConstants.largeScreenBreakpoint) {
                                return _buildWideBody(strings);
                              }
                              return _buildNarrowBody(strings, constraints);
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

  Widget _buildEmptyState(AppStrings strings) => Column(
    children: [
      _buildHeader(strings),
      Expanded(
        child: Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 360),
              child: StudioSurfaceCard(
                padding: const EdgeInsets.symmetric(
                  horizontal: 24,
                  vertical: 32,
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      width: 56,
                      height: 56,
                      decoration: BoxDecoration(
                        color: PreviewStudioPalette.accentSoft,
                        borderRadius: BorderRadius.circular(18),
                      ),
                      child: const Icon(
                        Icons.movie_filter_rounded,
                        color: PreviewStudioPalette.accent,
                        size: 28,
                      ),
                    ),
                    const SizedBox(height: 16),
                    Text(
                      strings.noPhotos,
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        color: PreviewStudioPalette.textSecondary,
                        fontSize: 15,
                        height: 1.45,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    ],
  );

  Widget _buildHeader(AppStrings strings) {
    final subtitle = _frames.isEmpty ? null : _headerSubtitle(strings);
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
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                Text(
                  strings.preview,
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
                    ),
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(width: 12),
          if (_frames.isNotEmpty)
            StudioStatusPill(
              label: '${_settings.frameRate} fps',
              background: Colors.white.withValues(alpha: 0.06),
              borderColor: PreviewStudioPalette.borderStrong,
              textColor: PreviewStudioPalette.textSecondary,
            )
          else
            const SizedBox(width: 42),
        ],
      ),
    );
  }

  String _headerSubtitle(AppStrings strings) {
    final countText = '${_frames.length} ${strings.frames}';
    if (_frames.length < 2) return countText;
    final fmt = DateFormat('MMM yyyy', strings.locale.languageCode);
    final start = fmt.format(_frames.first.capturedAt);
    final end = fmt.format(_frames.last.capturedAt);
    return start == end ? '$countText · $start' : '$countText · $start – $end';
  }

  Widget _buildNarrowBody(AppStrings strings, BoxConstraints constraints) {
    final stageHeight = (constraints.maxHeight * 0.56).clamp(300.0, 560.0);
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(20, 4, 20, 24),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 520),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              SizedBox(
                height: stageHeight,
                child: Center(child: _buildHeroStage(strings)),
              ),
              const SizedBox(height: 14),
              _buildTransportDock(strings),
              const SizedBox(height: 14),
              _buildSettingsPanel(strings),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildWideBody(AppStrings strings) => Center(
    child: ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: AppConstants.maxContentWidth),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(24, 6, 24, 16),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(
              flex: 11,
              child: Column(
                children: [
                  Expanded(child: Center(child: _buildHeroStage(strings))),
                  const SizedBox(height: 12),
                  _buildTransportDock(strings),
                ],
              ),
            ),
            const SizedBox(width: 24),
            Expanded(
              flex: 9,
              child: SingleChildScrollView(
                padding: const EdgeInsets.only(bottom: 8),
                child: _buildSettingsPanel(strings),
              ),
            ),
          ],
        ),
      ),
    ),
  );

  Widget _buildHeroStage(AppStrings strings) => ListenableBuilder(
    listenable: widget.viewModel,
    builder: (context, _) {
      final exporting = widget.viewModel.exporting;
      return AspectRatio(
        aspectRatio: 4 / 5,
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
              onTap: _togglePlayback,
              child: AnimatedBuilder(
                animation: _playback,
                builder: (context, _) {
                  final index = _index;
                  final blend = _playback.value * _frames.length - index;
                  final isPaused = !_playback.isAnimating && _frames.length > 1;
                  final dateLabel = DateFormat(
                    'd MMMM yyyy',
                    strings.locale.languageCode,
                  ).format(_frames[index].capturedAt);

                  return Stack(
                    fit: StackFit.expand,
                    children: [
                      _photo(index),
                      if (_settings.smoothTransition &&
                          index + 1 < _frames.length)
                        Opacity(
                          opacity: blend.clamp(0.0, 1.0),
                          child: _photo(index + 1),
                        ),
                      IgnorePointer(
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            gradient: LinearGradient(
                              begin: Alignment.topCenter,
                              end: Alignment.bottomCenter,
                              colors: [
                                Colors.black.withValues(alpha: 0.32),
                                Colors.transparent,
                                Colors.transparent,
                                Colors.black.withValues(alpha: 0.72),
                              ],
                              stops: const [0.0, 0.22, 0.65, 1.0],
                            ),
                          ),
                        ),
                      ),
                      Positioned(
                        top: 12,
                        left: 12,
                        child: _StageHudChip(
                          label: '${index + 1} / ${_frames.length}',
                        ),
                      ),
                      Positioned(
                        top: 12,
                        right: 12,
                        child: _StageHudChip(
                          label: '${_settings.photoSeconds.toStringAsFixed(2)}s',
                        ),
                      ),
                      Positioned(
                        left: 14,
                        right: 14,
                        bottom: 14,
                        child: Row(
                          children: [
                            const Icon(
                              Icons.calendar_today_rounded,
                              size: 14,
                              color: Colors.white70,
                            ),
                            const SizedBox(width: 7),
                            Expanded(
                              child: Text(
                                dateLabel,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontSize: 13.5,
                                  fontWeight: FontWeight.w600,
                                  letterSpacing: -0.2,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                      IgnorePointer(
                        child: Center(
                          child: AnimatedOpacity(
                            opacity: isPaused && !exporting ? 1.0 : 0.0,
                            duration: const Duration(milliseconds: 180),
                            child: Container(
                              width: 58,
                              height: 58,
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
                                size: 32,
                              ),
                            ),
                          ),
                        ),
                      ),
                      if (exporting)
                        ColoredBox(
                          color: Colors.black.withValues(alpha: 0.68),
                          child: Center(
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                const CircularProgressIndicator(
                                  color: Colors.white,
                                  strokeWidth: 2.6,
                                ),
                                const SizedBox(height: 14),
                                Text(
                                  strings.exportingVideo,
                                  style: const TextStyle(
                                    color: Colors.white,
                                    fontSize: 14,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                    ],
                  );
                },
              ),
            ),
          ),
        ),
      );
    },
  );

  Widget _buildTransportDock(AppStrings strings) => StudioSurfaceCard(
    padding: const EdgeInsets.fromLTRB(16, 12, 16, 14),
    child: AnimatedBuilder(
      animation: _playback,
      builder: (context, _) {
        final totalDuration = _settings.duration(_frames.length);
        final elapsedDuration = Duration(
          milliseconds: (totalDuration.inMilliseconds * _playback.value).round(),
        );
        final canPlay = _frames.length > 1 && !widget.viewModel.exporting;

        return Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  formatPreciseTimestamp(elapsedDuration),
                  style: const TextStyle(
                    color: PreviewStudioPalette.textSecondary,
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    fontFeatures: [FontFeature.tabularFigures()],
                  ),
                ),
                Text(
                  formatPreciseTimestamp(totalDuration),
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
              value: _playback.value,
              onChanged: !canPlay
                  ? null
                  : (value) {
                      _playback.stop();
                      _playback.value = value;
                      setState(() {});
                    },
            ),
            const SizedBox(height: 2),
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                StudioGlassButton(
                  icon: Icons.skip_previous_rounded,
                  tooltip: strings.previousFrame,
                  onPressed: canPlay ? () => _stepFrame(-1) : null,
                ),
                const SizedBox(width: 18),
                IconButton.filled(
                  tooltip: _playback.isAnimating
                      ? strings.pausePreview
                      : strings.playJourney,
                  style: IconButton.styleFrom(
                    minimumSize: const Size(52, 52),
                    backgroundColor: canPlay
                        ? Colors.white
                        : PreviewStudioPalette.surfaceElevated,
                    foregroundColor: canPlay
                        ? PreviewStudioPalette.canvas
                        : PreviewStudioPalette.textMuted,
                    disabledBackgroundColor:
                        PreviewStudioPalette.surfaceElevated,
                    disabledForegroundColor: PreviewStudioPalette.textMuted,
                  ),
                  onPressed: canPlay ? _togglePlayback : null,
                  icon: Icon(
                    _playback.isAnimating
                        ? Icons.pause_rounded
                        : Icons.play_arrow_rounded,
                    size: 28,
                  ),
                ),
                const SizedBox(width: 18),
                StudioGlassButton(
                  icon: Icons.skip_next_rounded,
                  tooltip: strings.nextFrame,
                  onPressed: canPlay ? () => _stepFrame(1) : null,
                ),
              ],
            ),
          ],
        );
      },
    ),
  );

  Widget _buildSettingsPanel(AppStrings strings) => ListenableBuilder(
    listenable: widget.viewModel,
    builder: (context, _) {
      final exporting = widget.viewModel.exporting;
      final totalSeconds =
          _settings.duration(_frames.length).inMilliseconds / 1000;

      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          StudioSurfaceCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Container(
                      width: 34,
                      height: 34,
                      decoration: BoxDecoration(
                        color: PreviewStudioPalette.accentSoft,
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: const Icon(
                        Icons.speed_rounded,
                        size: 18,
                        color: PreviewStudioPalette.accent,
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        strings.photoDuration,
                        style: const TextStyle(
                          color: PreviewStudioPalette.textPrimary,
                          fontSize: 14.5,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Align(
                  alignment: Alignment.centerLeft,
                  child: StudioStatusPill(
                    icon: Icons.schedule_rounded,
                    label: strings.videoDuration(totalSeconds),
                  ),
                ),
                const SizedBox(height: 14),
                Text(
                  strings.speedPresets,
                  style: const TextStyle(
                    color: PreviewStudioPalette.textSecondary,
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final preset in _speedPresets)
                      _PresetChip(
                        label: '${preset}s',
                        selected:
                            (_settings.photoSeconds - preset).abs() < 0.001,
                        enabled: !exporting,
                        onTap: () => _applyPreset(preset),
                      ),
                  ],
                ),
                const SizedBox(height: 14),
                Form(
                  key: _form,
                  child: TextFormField(
                    controller: _seconds,
                    enabled: !exporting,
                    keyboardType: const TextInputType.numberWithOptions(
                      decimal: true,
                    ),
                    style: const TextStyle(
                      color: PreviewStudioPalette.textPrimary,
                      fontWeight: FontWeight.w600,
                      fontFeatures: [FontFeature.tabularFigures()],
                    ),
                    decoration: InputDecoration(
                      labelText: strings.photoDuration,
                      helperText: strings.photoDurationHint,
                      helperStyle: const TextStyle(
                        color: PreviewStudioPalette.textMuted,
                        fontSize: 11.5,
                      ),
                      suffixText: 's',
                      suffixStyle: const TextStyle(
                        color: PreviewStudioPalette.textSecondary,
                        fontWeight: FontWeight.w600,
                      ),
                      filled: true,
                      fillColor: PreviewStudioPalette.inputFill,
                      contentPadding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 14,
                      ),
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(14),
                        borderSide: const BorderSide(
                          color: PreviewStudioPalette.border,
                        ),
                      ),
                      enabledBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(14),
                        borderSide: const BorderSide(
                          color: PreviewStudioPalette.border,
                        ),
                      ),
                      focusedBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(14),
                        borderSide: const BorderSide(
                          color: PreviewStudioPalette.accent,
                          width: 1.5,
                        ),
                      ),
                      errorBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(14),
                        borderSide: const BorderSide(color: Colors.redAccent),
                      ),
                      focusedErrorBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(14),
                        borderSide: const BorderSide(
                          color: Colors.redAccent,
                          width: 1.5,
                        ),
                      ),
                    ),
                    autovalidateMode: AutovalidateMode.onUserInteraction,
                    validator: (value) {
                      final seconds = double.tryParse(
                        (value ?? '').replaceAll(',', '.'),
                      );
                      if (seconds == null ||
                          !seconds.isFinite ||
                          seconds < AppConstants.videoMinPhotoSeconds ||
                          seconds > AppConstants.videoMaxPhotoSeconds) {
                        return strings.invalidPhotoDuration;
                      }
                      return null;
                    },
                    onChanged: (_) => _updateSettings(),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          StudioSurfaceCard(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
            child: SwitchListTile(
              contentPadding: EdgeInsets.zero,
              secondary: Container(
                width: 34,
                height: 34,
                decoration: BoxDecoration(
                  color: PreviewStudioPalette.accentSoft,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: const Icon(
                  Icons.auto_awesome_motion_rounded,
                  size: 18,
                  color: PreviewStudioPalette.accent,
                ),
              ),
              title: Text(
                strings.smoothTransition,
                style: const TextStyle(
                  color: PreviewStudioPalette.textPrimary,
                  fontWeight: FontWeight.w700,
                  fontSize: 14.5,
                ),
              ),
              subtitle: Text(
                strings.smoothTransitionHint,
                style: const TextStyle(
                  color: PreviewStudioPalette.textSecondary,
                  fontSize: 12.5,
                ),
              ),
              value: _settings.smoothTransition,
              onChanged: exporting
                  ? null
                  : (value) => setState(() {
                      _settings = VideoSettings(
                        photoSeconds: _settings.photoSeconds,
                        smoothTransition: value,
                      );
                    }),
            ),
          ),
          const SizedBox(height: 12),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Padding(
                  padding: EdgeInsets.only(top: 1),
                  child: Icon(
                    Icons.info_outline_rounded,
                    size: 15,
                    color: PreviewStudioPalette.textMuted,
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    strings.livePreviewHint,
                    style: const TextStyle(
                      color: PreviewStudioPalette.textMuted,
                      fontSize: 12,
                      height: 1.4,
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 18),
          StudioPrimaryButton(
            label: exporting ? strings.exportingVideo : strings.exportVideo,
            icon: Icons.ios_share_rounded,
            loading: exporting,
            onPressed: exporting || _frames.length < 2 ? null : _export,
          ),
        ],
      );
    },
  );

  Widget _photo(int index) => ColoredBox(
    color: Colors.black,
    child: Image(
      image: _images[index],
      fit: BoxFit.contain,
      errorBuilder: (_, _, _) => const Center(
        child: Icon(
          Icons.broken_image_outlined,
          color: PreviewStudioPalette.textMuted,
          size: 32,
        ),
      ),
    ),
  );

  Future<void> _export() async {
    if (!_form.currentState!.validate()) return;
    FocusScope.of(context).unfocus();
    setState(() => _playback.stop());
    final file = await widget.viewModel.export(_settings);
    if (!mounted) return;
    final strings = AppStrings.of(context);
    try {
      if (file == null) throw StateError('Video export failed');
      var savedToDownloads = true;
      try {
        await widget.viewModel.saveToDownloads(file);
      } catch (_) {
        savedToDownloads = false;
      }
      if (!mounted) return;
      if (!savedToDownloads) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(strings.videoSaveToDownloadsFailed)),
        );
      }
      await Navigator.of(context).push(
        PageRouteBuilder<void>(
          pageBuilder: (_, _, _) => VideoPreviewScreen(
            file: file,
            savedToDownloads: savedToDownloads,
          ),
          transitionsBuilder: (_, animation, _, child) => FadeTransition(
            opacity: CurvedAnimation(
              parent: animation,
              curve: Curves.easeOutCubic,
            ),
            child: SlideTransition(
              position: Tween<Offset>(
                begin: const Offset(0, 0.04),
                end: Offset.zero,
              ).animate(
                CurvedAnimation(
                  parent: animation,
                  curve: Curves.easeOutCubic,
                ),
              ),
              child: child,
            ),
          ),
        ),
      );
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(strings.exportFailed)));
    }
  }
}

class _StageHudChip extends StatelessWidget {
  const _StageHudChip({required this.label});

  final String label;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
    decoration: BoxDecoration(
      color: Colors.black.withValues(alpha: 0.56),
      borderRadius: BorderRadius.circular(999),
      border: Border.all(color: Colors.white.withValues(alpha: 0.14)),
    ),
    child: Text(
      label,
      style: const TextStyle(
        color: Colors.white,
        fontSize: 11.5,
        fontWeight: FontWeight.w700,
        fontFeatures: [FontFeature.tabularFigures()],
      ),
    ),
  );
}

class _PresetChip extends StatelessWidget {
  const _PresetChip({
    required this.label,
    required this.selected,
    required this.enabled,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final bool enabled;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Material(
    color: selected
        ? PreviewStudioPalette.accent
        : PreviewStudioPalette.surfaceElevated,
    borderRadius: BorderRadius.circular(12),
    clipBehavior: Clip.antiAlias,
    child: InkWell(
      onTap: enabled ? onTap : null,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(12),
          border: Border.all(
            color: selected
                ? PreviewStudioPalette.accent
                : PreviewStudioPalette.borderStrong,
          ),
        ),
        child: Text(
          label,
          style: TextStyle(
            color: !enabled
                ? PreviewStudioPalette.textMuted
                : selected
                ? Colors.white
                : PreviewStudioPalette.textPrimary,
            fontSize: 12.5,
            fontWeight: FontWeight.w700,
            fontFeatures: const [FontFeature.tabularFigures()],
          ),
        ),
      ),
    ),
  );
}
