import 'package:flutter/material.dart';

import '../../core/theme/app_theme.dart';

class AppColors {
  const AppColors._({
    required this.isDark,
    required this.canvas,
    required this.surface,
    required this.surfaceElevated,
    required this.inputFill,
    required this.border,
    required this.borderStrong,
    required this.accent,
    required this.accentDeep,
    required this.accentSoft,
    required this.textPrimary,
    required this.textSecondary,
    required this.textMuted,
    required this.success,
    required this.warning,
    required this.danger,
  });

  final bool isDark;
  final Color canvas;
  final Color surface;
  final Color surfaceElevated;
  final Color inputFill;
  final Color border;
  final Color borderStrong;
  final Color accent;
  final Color accentDeep;
  final Color accentSoft;
  final Color textPrimary;
  final Color textSecondary;
  final Color textMuted;
  final Color success;
  final Color warning;
  final Color danger;

  static AppColors of(BuildContext context, {bool forceDark = false}) {
    final isDark =
        forceDark || Theme.of(context).brightness == Brightness.dark;
    return isDark ? _dark : _light;
  }

  static const _dark = AppColors._(
    isDark: true,
    canvas: Color(0xFF07080B),
    surface: Color(0xFF14161B),
    surfaceElevated: Color(0xFF1C2029),
    inputFill: Color(0xFF0D0F14),
    border: Color(0x14FFFFFF),
    borderStrong: Color(0x24FFFFFF),
    accent: AppTheme.accent,
    accentDeep: AppTheme.accentDeep,
    accentSoft: Color(0x263B82F6),
    textPrimary: Color(0xFFF5F5F7),
    textSecondary: Color(0xFF9CA3AF),
    textMuted: Color(0xFF6B7280),
    success: Color(0xFF22C55E),
    warning: Color(0xFFF59E0B),
    danger: Color(0xFFEF4444),
  );

  static const _light = AppColors._(
    isDark: false,
    canvas: Color(0xFFF4F6FA),
    surface: Colors.white,
    surfaceElevated: Color(0xFFEDF1F7),
    inputFill: Color(0xFFF8FAFC),
    border: Color(0x12000000),
    borderStrong: Color(0x1F000000),
    accent: AppTheme.accent,
    accentDeep: AppTheme.accentDeep,
    accentSoft: Color(0x1A3B82F6),
    textPrimary: Color(0xFF0F1117),
    textSecondary: Color(0xFF5A6270),
    textMuted: Color(0xFF8A93A2),
    success: Color(0xFF16A34A),
    warning: Color(0xFFD97706),
    danger: Color(0xFFDC2626),
  );
}

class AppStudioBackdrop extends StatelessWidget {
  const AppStudioBackdrop({
    required this.child,
    this.forceDark = false,
    super.key,
  });

  final Widget child;
  final bool forceDark;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context, forceDark: forceDark);
    return ColoredBox(
      color: colors.canvas,
      child: Stack(
        fit: StackFit.expand,
        children: [
          IgnorePointer(
            child: DecoratedBox(
              decoration: BoxDecoration(
                gradient: RadialGradient(
                  center: const Alignment(0, -0.55),
                  radius: 1.0,
                  colors: [
                    colors.accent.withValues(alpha: colors.isDark ? 0.11 : 0.06),
                    const Color(0xFF6366F1).withValues(
                      alpha: colors.isDark ? 0.05 : 0.025,
                    ),
                    Colors.transparent,
                  ],
                  stops: const [0.0, 0.5, 1.0],
                ),
              ),
            ),
          ),
          child,
        ],
      ),
    );
  }
}

class AppSurfaceCard extends StatelessWidget {
  const AppSurfaceCard({
    required this.child,
    this.padding = const EdgeInsets.all(16),
    this.borderRadius = 22,
    this.color,
    this.borderColor,
    this.onTap,
    this.onLongPress,
    super.key,
  });

  final Widget child;
  final EdgeInsetsGeometry padding;
  final double borderRadius;
  final Color? color;
  final Color? borderColor;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final resolvedColor = color ?? colors.surface;
    final resolvedBorder = borderColor ?? colors.border;

    Widget content = Padding(padding: padding, child: child);
    if (onTap != null || onLongPress != null) {
      content = InkWell(
        borderRadius: BorderRadius.circular(borderRadius),
        onTap: onTap,
        onLongPress: onLongPress,
        child: content,
      );
    }

    final material = Material(
      color: resolvedColor,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(borderRadius),
        side: BorderSide(color: resolvedBorder),
      ),
      clipBehavior: Clip.antiAlias,
      child: content,
    );

    if (colors.isDark) return material;

    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(borderRadius),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.045),
            blurRadius: 18,
            offset: const Offset(0, 6),
          ),
        ],
      ),
      child: material,
    );
  }
}

class AppIconBadge extends StatelessWidget {
  const AppIconBadge({
    required this.icon,
    this.tint,
    this.size = 38,
    this.iconSize = 19,
    this.borderRadius = 12,
    super.key,
  });

  final IconData icon;
  final Color? tint;
  final double size;
  final double iconSize;
  final double borderRadius;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final resolvedTint = tint ?? colors.accent;
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: resolvedTint.withValues(alpha: colors.isDark ? 0.16 : 0.11),
        borderRadius: BorderRadius.circular(borderRadius),
      ),
      child: Icon(icon, size: iconSize, color: resolvedTint),
    );
  }
}

class AppGlassIconButton extends StatelessWidget {
  const AppGlassIconButton({
    required this.icon,
    required this.onPressed,
    this.tooltip,
    this.size = 42,
    this.iconSize = 20,
    this.active = false,
    this.forceDark = false,
    super.key,
  });

  final IconData icon;
  final VoidCallback? onPressed;
  final String? tooltip;
  final double size;
  final double iconSize;
  final bool active;
  final bool forceDark;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context, forceDark: forceDark);
    final enabled = onPressed != null;
    final background = active
        ? colors.accentSoft
        : colors.isDark
        ? Colors.white.withValues(alpha: enabled ? 0.08 : 0.04)
        : colors.surface;
    final borderColor = active
        ? colors.accent.withValues(alpha: 0.5)
        : colors.borderStrong;
    final iconColor = !enabled
        ? colors.textMuted
        : active
        ? colors.accent
        : colors.textPrimary;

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

class AppPillBadge extends StatelessWidget {
  const AppPillBadge({
    required this.label,
    this.icon,
    this.tint,
    this.background,
    this.borderColor,
    this.textColor,
    this.forceDark = false,
    super.key,
  });

  final String label;
  final IconData? icon;
  final Color? tint;
  final Color? background;
  final Color? borderColor;
  final Color? textColor;
  final bool forceDark;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context, forceDark: forceDark);
    final resolvedTint = tint ?? colors.accent;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 6),
      decoration: BoxDecoration(
        color:
            background ??
            resolvedTint.withValues(alpha: colors.isDark ? 0.15 : 0.10),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(
          color: borderColor ?? resolvedTint.withValues(alpha: 0.34),
        ),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[
            Icon(icon, size: 14, color: textColor ?? resolvedTint),
            const SizedBox(width: 6),
          ],
          Flexible(
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: textColor ?? colors.textPrimary,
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
}

class AppGradientButton extends StatelessWidget {
  const AppGradientButton({
    required this.label,
    required this.onPressed,
    this.icon,
    this.loading = false,
    this.height = 54,
    super.key,
  });

  final String label;
  final VoidCallback? onPressed;
  final IconData? icon;
  final bool loading;
  final double height;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final enabled = onPressed != null && !loading;
    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(18),
        gradient: enabled
            ? LinearGradient(
                colors: [colors.accent, colors.accentDeep],
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
              )
            : null,
        color: enabled ? null : colors.surfaceElevated,
        border: enabled ? null : Border.all(color: colors.border),
        boxShadow: enabled
            ? [
                BoxShadow(
                  color: colors.accent.withValues(
                    alpha: colors.isDark ? 0.34 : 0.24,
                  ),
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
            height: height,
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
                    else if (icon != null)
                      Icon(
                        icon,
                        size: 20,
                        color: enabled ? Colors.white : colors.textMuted,
                      ),
                    if (loading || icon != null) const SizedBox(width: 10),
                    Flexible(
                      child: Text(
                        label,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: enabled || loading
                              ? Colors.white
                              : colors.textMuted,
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

class AppSectionHeader extends StatelessWidget {
  const AppSectionHeader({
    required this.title,
    this.trailing,
    super.key,
  });

  final String title;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) => Row(
    children: [
      Expanded(
        child: Text(
          title,
          style: Theme.of(context).textTheme.titleLarge?.copyWith(
            fontWeight: FontWeight.w800,
            letterSpacing: -0.4,
          ),
        ),
      ),
      ?trailing,
    ],
  );
}
