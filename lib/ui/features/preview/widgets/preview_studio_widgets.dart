import 'package:flutter/material.dart';

import '../../../../core/theme/app_theme.dart';

abstract final class PreviewStudioPalette {
  static const canvas = Color(0xFF07080B);
  static const surface = Color(0xFF14161B);
  static const surfaceElevated = Color(0xFF1C2029);
  static const inputFill = Color(0xFF0D0F14);
  static const border = Color(0x14FFFFFF);
  static const borderStrong = Color(0x24FFFFFF);
  static const accent = AppTheme.accent;
  static const accentDeep = Color(0xFF2563EB);
  static const accentSoft = Color(0x263B82F6);
  static const textPrimary = Color(0xFFF5F5F7);
  static const textSecondary = Color(0xFF9CA3AF);
  static const textMuted = Color(0xFF6B7280);
  static const success = Color(0xFF22C55E);
  static const warning = Color(0xFFF59E0B);
}

ThemeData buildPreviewStudioTheme() {
  final base = AppTheme.dark();
  return base.copyWith(
    scaffoldBackgroundColor: PreviewStudioPalette.canvas,
    colorScheme: base.colorScheme.copyWith(
      primary: PreviewStudioPalette.accent,
      surface: PreviewStudioPalette.surface,
      onSurface: PreviewStudioPalette.textPrimary,
      onSurfaceVariant: PreviewStudioPalette.textSecondary,
    ),
    sliderTheme: base.sliderTheme.copyWith(
      trackHeight: 4,
      activeTrackColor: PreviewStudioPalette.accent,
      inactiveTrackColor: Colors.white12,
      thumbColor: Colors.white,
      overlayColor: PreviewStudioPalette.accent.withValues(alpha: 0.2),
      thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 7),
      overlayShape: const RoundSliderOverlayShape(overlayRadius: 16),
    ),
    snackBarTheme: base.snackBarTheme.copyWith(
      behavior: SnackBarBehavior.floating,
      backgroundColor: PreviewStudioPalette.surfaceElevated,
      contentTextStyle: const TextStyle(
        color: PreviewStudioPalette.textPrimary,
        fontWeight: FontWeight.w500,
      ),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: const BorderSide(color: PreviewStudioPalette.borderStrong),
      ),
    ),
  );
}

class PreviewStudioBackdrop extends StatelessWidget {
  const PreviewStudioBackdrop({required this.child, super.key});

  final Widget child;

  @override
  Widget build(BuildContext context) => ColoredBox(
    color: PreviewStudioPalette.canvas,
    child: Stack(
      fit: StackFit.expand,
      children: [
        IgnorePointer(
          child: DecoratedBox(
            decoration: BoxDecoration(
              gradient: RadialGradient(
                center: const Alignment(0, -0.45),
                radius: 0.95,
                colors: [
                  PreviewStudioPalette.accent.withValues(alpha: 0.14),
                  const Color(0x0D6366F1),
                  Colors.transparent,
                ],
                stops: const [0.0, 0.48, 1.0],
              ),
            ),
          ),
        ),
        child,
      ],
    ),
  );
}

class StudioGlassButton extends StatelessWidget {
  const StudioGlassButton({
    required this.icon,
    required this.onPressed,
    this.tooltip,
    this.size = 42,
    this.iconSize = 20,
    this.active = false,
    super.key,
  });

  final IconData icon;
  final VoidCallback? onPressed;
  final String? tooltip;
  final double size;
  final double iconSize;
  final bool active;

  @override
  Widget build(BuildContext context) {
    final enabled = onPressed != null;
    final background = active
        ? PreviewStudioPalette.accentSoft
        : Colors.white.withValues(alpha: enabled ? 0.08 : 0.04);
    final borderColor = active
        ? PreviewStudioPalette.accent.withValues(alpha: 0.5)
        : PreviewStudioPalette.borderStrong;
    final iconColor = !enabled
        ? PreviewStudioPalette.textMuted
        : active
        ? PreviewStudioPalette.accent
        : PreviewStudioPalette.textPrimary;

    final button = Material(
      color: background,
      shape: CircleBorder(side: BorderSide(color: borderColor)),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        customBorder: const CircleBorder(),
        onTap: onPressed,
        child: SizedBox.square(
          dimension: size,
          child: Icon(icon, size: iconSize, color: iconColor),
        ),
      ),
    );

    if (tooltip == null) return button;
    return Tooltip(message: tooltip!, child: button);
  }
}

class StudioSurfaceCard extends StatelessWidget {
  const StudioSurfaceCard({
    required this.child,
    this.padding = const EdgeInsets.all(16),
    this.borderRadius = 22,
    this.color = PreviewStudioPalette.surface,
    super.key,
  });

  final Widget child;
  final EdgeInsetsGeometry padding;
  final double borderRadius;
  final Color color;

  @override
  Widget build(BuildContext context) => Material(
    color: color,
    shape: RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(borderRadius),
      side: const BorderSide(color: PreviewStudioPalette.border),
    ),
    clipBehavior: Clip.antiAlias,
    child: Padding(padding: padding, child: child),
  );
}

class StudioStatusPill extends StatelessWidget {
  const StudioStatusPill({
    required this.label,
    this.icon,
    this.tint = PreviewStudioPalette.accent,
    this.background,
    this.borderColor,
    this.textColor,
    super.key,
  });

  final String label;
  final IconData? icon;
  final Color tint;
  final Color? background;
  final Color? borderColor;
  final Color? textColor;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 6),
    decoration: BoxDecoration(
      color: background ?? tint.withValues(alpha: 0.14),
      borderRadius: BorderRadius.circular(999),
      border: Border.all(
        color: borderColor ?? tint.withValues(alpha: 0.35),
      ),
    ),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (icon != null) ...[
          Icon(icon, size: 14, color: textColor ?? tint),
          const SizedBox(width: 6),
        ],
        Flexible(
          child: Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: textColor ?? PreviewStudioPalette.textPrimary,
              fontSize: 12,
              fontWeight: FontWeight.w600,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
        ),
      ],
    ),
  );
}

class StudioPrimaryButton extends StatelessWidget {
  const StudioPrimaryButton({
    required this.label,
    required this.icon,
    required this.onPressed,
    this.loading = false,
    super.key,
  });

  final String label;
  final IconData icon;
  final VoidCallback? onPressed;
  final bool loading;

  @override
  Widget build(BuildContext context) {
    final enabled = onPressed != null && !loading;
    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(18),
        gradient: enabled
            ? const LinearGradient(
                colors: [
                  PreviewStudioPalette.accent,
                  PreviewStudioPalette.accentDeep,
                ],
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
              )
            : null,
        color: enabled ? null : PreviewStudioPalette.surfaceElevated,
        border: enabled
            ? null
            : Border.all(color: PreviewStudioPalette.border),
        boxShadow: enabled
            ? [
                BoxShadow(
                  color: PreviewStudioPalette.accent.withValues(alpha: 0.34),
                  blurRadius: 20,
                  offset: const Offset(0, 8),
                ),
              ]
            : null,
      ),
      child: Material(
        color: Colors.transparent,
        borderRadius: BorderRadius.circular(18),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: enabled ? onPressed : null,
          child: SizedBox(
            width: double.infinity,
            height: 54,
            child: Center(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 18),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (loading)
                      const SizedBox.square(
                        dimension: 18,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: Colors.white,
                        ),
                      )
                    else
                      Icon(
                        icon,
                        size: 20,
                        color: enabled
                            ? Colors.white
                            : PreviewStudioPalette.textMuted,
                      ),
                    const SizedBox(width: 10),
                    Flexible(
                      child: Text(
                        label,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: enabled || loading
                              ? Colors.white
                              : PreviewStudioPalette.textMuted,
                          fontSize: 15.5,
                          fontWeight: FontWeight.w700,
                          letterSpacing: -0.2,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

String formatTimestamp(Duration duration) {
  final totalSeconds = duration.inSeconds.clamp(0, 359999);
  final minutes = (totalSeconds ~/ 60).toString().padLeft(2, '0');
  final seconds = (totalSeconds % 60).toString().padLeft(2, '0');
  return '$minutes:$seconds';
}

String formatPreciseTimestamp(Duration duration) {
  final clampedMs = duration.inMilliseconds.clamp(0, 359999999);
  final minutes = clampedMs ~/ 60000;
  final seconds = ((clampedMs % 60000) ~/ 1000).toString().padLeft(2, '0');
  final tenths = (clampedMs % 1000) ~/ 100;
  return '$minutes:$seconds.$tenths';
}
