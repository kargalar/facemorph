import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:in_app_purchase/in_app_purchase.dart';

import '../../../config/app_constants.dart';
import '../../../core/l10n/app_strings.dart';
import '../../../core/utils/external_links.dart';
import '../../../data/services/face_alignment_service.dart';
import '../../../data/services/notification_service.dart';
import '../../../data/services/theme_service.dart';
import '../../app/app_view_model.dart';
import '../../core/app_shell.dart';
import '../../core/settings_tile.dart';
import '../../core/studio_widgets.dart';

class SettingsScreen extends StatefulWidget {
  const SettingsScreen({
    required this.viewModel,
    required this.themeService,
    required this.notificationService,
    this.alignmentService,
    super.key,
  });

  final AppViewModel viewModel;
  final ThemeService themeService;
  final NotificationService notificationService;
  final FaceAlignmentService? alignmentService;

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  late bool _remindersEnabled = widget.notificationService.enabled;
  late TimeOfDay _reminderTime = TimeOfDay(
    hour: widget.notificationService.reminderHour,
    minute: widget.notificationService.reminderMinute,
  );

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    return Scaffold(
      extendBodyBehindAppBar: true,
      appBar: AppBar(title: Text(AppStrings.of(context).settings)),
      body: AppStudioBackdrop(
        child: ListenableBuilder(
          listenable: Listenable.merge([widget.viewModel, widget.themeService]),
          builder: (context, _) {
            final strings = AppStrings.of(context);
            final user = widget.viewModel.user;
            final isDark = widget.themeService.mode == ThemeMode.dark;
            final reminderTime = MaterialLocalizations.of(
              context,
            ).formatTimeOfDay(_reminderTime);
            return ConstrainedPage(
              padding: const EdgeInsets.fromLTRB(20, 12, 20, 24),
              child: ListView(
                children: [
                  _SectionTitle(strings.appearance),
                  const SizedBox(height: 10),
                  SettingsTile(
                    icon: isDark
                        ? Icons.dark_mode_rounded
                        : Icons.light_mode_rounded,
                    title: strings.darkMode,
                    subtitle: isDark ? strings.dark : strings.light,
                    trailing: Switch(
                      value: isDark,
                      onChanged: (value) => widget.themeService.setMode(
                        value ? ThemeMode.dark : ThemeMode.light,
                      ),
                    ),
                  ),
                  const SizedBox(height: 24),
                  _SectionTitle(strings.privacy),
                  const SizedBox(height: 10),
                  SettingsTile(
                    icon: Icons.cloud_off_rounded,
                    title: strings.offlineMode,
                    subtitle: strings.offlineModeHint,
                    trailing: Switch(
                      value: widget.viewModel.offlineMode,
                      onChanged: widget.viewModel.busy
                          ? null
                          : widget.viewModel.setOfflineMode,
                    ),
                  ),
                  const SizedBox(height: 10),
                  SettingsTile(
                    icon: Icons.public_rounded,
                    title: strings.publicPhotos,
                    subtitle: strings.publicPhotosHint,
                    trailing: Switch(
                      value:
                          !widget.viewModel.offlineMode &&
                          (user?.isPublic ?? AppConstants.defaultPublicPhotos),
                      onChanged: user == null || widget.viewModel.offlineMode
                          ? null
                          : widget.viewModel.setPublic,
                    ),
                  ),
                  const SizedBox(height: 10),
                  SettingsTile(
                    icon: Icons.notifications_active_outlined,
                    title: strings.reminders,
                    subtitle: strings.reminderHint(reminderTime),
                    trailing: Switch(
                      value: _remindersEnabled,
                      onChanged: _setReminders,
                    ),
                  ),
                  const SizedBox(height: 10),
                  SettingsTile(
                    icon: Icons.import_export_rounded,
                    title: strings.photoTransfer,
                    subtitle: strings.photoTransferHint,
                    trailing: Icon(
                      Icons.chevron_right_rounded,
                      color: colors.textMuted,
                    ),
                    onTap: () => context.push('/transfer'),
                  ),
                  if (widget.alignmentService != null) ...[
                    const SizedBox(height: 10),
                    SettingsTile(
                      icon: Icons.center_focus_strong_rounded,
                      title: strings.realignAllPhotos,
                      subtitle: strings.realignAllPhotosHint,
                      trailing: Icon(
                        Icons.refresh_rounded,
                        color: widget.viewModel.photos.isEmpty
                            ? colors.textMuted
                            : colors.accent,
                      ),
                      onTap:
                          widget.viewModel.busy ||
                              widget.viewModel.photos.isEmpty
                          ? null
                          : _confirmRealignAllPhotos,
                    ),
                  ],
                  const SizedBox(height: 10),
                  SettingsTile(
                    icon: Icons.delete_sweep_rounded,
                    iconColor: colors.danger,
                    title: strings.deleteAllPhotos,
                    subtitle: strings.deleteAllPhotosHint,
                    trailing: Icon(
                      Icons.delete_outline_rounded,
                      color: widget.viewModel.photos.isEmpty
                          ? colors.textMuted
                          : colors.danger,
                    ),
                    onTap:
                        widget.viewModel.busy || widget.viewModel.photos.isEmpty
                        ? null
                        : _confirmDeleteAllPhotos,
                  ),
                  if (widget.viewModel.isPremiumTestAccount) ...[
                    const SizedBox(height: 24),
                    _SectionTitle(strings.developerTools),
                    const SizedBox(height: 10),
                    SettingsTile(
                      icon: Icons.science_outlined,
                      iconColor: colors.warning,
                      title: strings.premiumTestMode,
                      subtitle: strings.premiumTestModeHint,
                      trailing: Switch(
                        value: widget.viewModel.premiumTestEnabled,
                        onChanged: widget.viewModel.setPremiumTestEnabled,
                      ),
                    ),
                  ],
                  const SizedBox(height: 24),
                  _PremiumCard(
                    product: widget.viewModel.premiumProduct,
                    busy: widget.viewModel.purchaseBusy,
                    isPremium: widget.viewModel.entitlement?.isPremium ?? false,
                    onBuy: _buyPremium,
                    onRestore: _restorePurchases,
                  ),
                  const SizedBox(height: 24),
                  _SectionTitle(strings.legal),
                  const SizedBox(height: 10),
                  SettingsTile(
                    icon: Icons.privacy_tip_outlined,
                    title: strings.privacyPolicy,
                    subtitle: strings.privacyPolicy,
                    trailing: Icon(
                      Icons.open_in_new_rounded,
                      size: 18,
                      color: colors.textMuted,
                    ),
                    onTap: () => _openLink(AppConstants.privacyPolicyUrl),
                  ),
                  const SizedBox(height: 10),
                  SettingsTile(
                    icon: Icons.description_outlined,
                    title: strings.termsOfUse,
                    subtitle: strings.termsOfUse,
                    trailing: Icon(
                      Icons.open_in_new_rounded,
                      size: 18,
                      color: colors.textMuted,
                    ),
                    onTap: () => _openLink(AppConstants.termsOfUseUrl),
                  ),
                  const SizedBox(height: 10),
                  SettingsTile(
                    icon: Icons.manage_accounts_outlined,
                    title: strings.accountDeletion,
                    subtitle: strings.accountDeletionHint,
                    trailing: Icon(
                      Icons.open_in_new_rounded,
                      size: 18,
                      color: colors.textMuted,
                    ),
                    onTap: () => _openLink(AppConstants.accountDeletionUrl),
                  ),
                  const SizedBox(height: 28),
                  Row(
                    children: [
                      Expanded(
                        child: OutlinedButton.icon(
                          onPressed: widget.viewModel.busy
                              ? null
                              : widget.viewModel.signOut,
                          icon: const Icon(Icons.logout_rounded, size: 19),
                          label: Text(strings.signOut),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: FilledButton.tonalIcon(
                          style: FilledButton.styleFrom(
                            backgroundColor: colors.danger.withValues(
                              alpha: 0.14,
                            ),
                            foregroundColor: colors.danger,
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(16),
                              side: BorderSide(
                                color: colors.danger.withValues(alpha: 0.3),
                              ),
                            ),
                          ),
                          onPressed: widget.viewModel.busy
                              ? null
                              : _confirmDeleteAccount,
                          icon: const Icon(
                            Icons.delete_forever_rounded,
                            size: 19,
                          ),
                          label: Text(strings.deleteAccount),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 22),
                  Center(
                    child: Text(
                      'Version 1.0.0+1',
                      style: TextStyle(
                        fontSize: 12,
                        color: colors.textMuted,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ),
                ],
              ),
            );
          },
        ),
      ),
    );
  }

  Future<void> _setReminders(bool value) async {
    if (!value) {
      setState(() => _remindersEnabled = false);
      try {
        await widget.notificationService.cancelDaily();
      } catch (_) {
        if (mounted) setState(() => _remindersEnabled = true);
      }
      return;
    }

    final selectedTime = await showTimePicker(
      context: context,
      initialTime: _reminderTime,
    );
    if (!mounted || selectedTime == null) return;

    final previousTime = _reminderTime;
    setState(() {
      _remindersEnabled = true;
      _reminderTime = selectedTime;
    });
    final strings = AppStrings.of(context);
    try {
      await widget.notificationService.scheduleDaily(
        hour: selectedTime.hour,
        minute: selectedTime.minute,
        title: strings.appName,
        body: strings.reminderBody,
      );
    } catch (_) {
      if (mounted) {
        setState(() {
          _remindersEnabled = false;
          _reminderTime = previousTime;
        });
      }
    }
  }

  Future<void> _openLink(String url) async {
    if (await openExternalUrl(url) || !mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(AppStrings.of(context).linkOpenFailed)),
    );
  }

  Future<void> _confirmDeleteAccount() async {
    final strings = AppStrings.of(context);
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(strings.deleteAccount),
        content: Text(strings.deleteAccountWarning),
        actions: [
          TextButton(
            onPressed: () => context.pop(false),
            child: Text(strings.cancel),
          ),
          FilledButton(
            onPressed: () => context.pop(true),
            child: Text(strings.deleteAccount),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    String? password;
    if (widget.viewModel.currentUserUsesPassword) {
      password = await _requestPassword(strings);
      if (password == null || !mounted) return;
    }
    try {
      await widget.viewModel.deleteAccount(password: password);
    } on FirebaseException catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(strings.accountActionFailed(error.code))),
        );
      }
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(strings.accountActionFailed('unknown'))),
        );
      }
    }
  }

  Future<void> _confirmDeleteAllPhotos() async {
    final strings = AppStrings.of(context);
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(strings.deleteAllPhotos),
        content: Text(strings.deleteAllPhotosWarning),
        actions: [
          TextButton(
            onPressed: () => context.pop(false),
            child: Text(strings.cancel),
          ),
          FilledButton(
            onPressed: () => context.pop(true),
            child: Text(strings.deleteAllPhotos),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    try {
      await widget.viewModel.deleteAllPhotos();
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(strings.deleteAllPhotosFailed)));
      }
    }
  }

  Future<void> _confirmRealignAllPhotos() async {
    final alignmentService = widget.alignmentService;
    if (alignmentService == null ||
        widget.viewModel.busy ||
        widget.viewModel.photos.isEmpty) {
      return;
    }
    final strings = AppStrings.of(context);
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(strings.realignAllPhotos),
        content: Text(strings.realignAllPhotosWarning),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: Text(strings.cancel),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: Text(strings.realignAllPhotosAction),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;

    final totalCount = widget.viewModel.photos.length;
    final progress = ValueNotifier<({int completed, int total})>((
      completed: 0,
      total: totalCount,
    ));
    var cancelRequested = false;
    var shouldDismissImmediately = false;
    BuildContext? dialogContext;
    var dialogOpen = true;

    final dialogFuture = showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) {
        dialogContext = ctx;
        if (shouldDismissImmediately) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (dialogOpen && ctx.mounted) {
              Navigator.of(ctx).pop();
            }
          });
        }
        return PopScope(
          canPop: false,
          child: StatefulBuilder(
            builder: (ctx, setDialogState) => AlertDialog(
              title: Text(strings.realigningAllPhotos),
              content: ValueListenableBuilder<({int completed, int total})>(
                valueListenable: progress,
                builder: (context, value, _) {
                  final fraction = value.total > 0
                      ? (value.completed / value.total).clamp(0.0, 1.0)
                      : null;
                  return Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      ClipRRect(
                        borderRadius: BorderRadius.circular(999),
                        child: LinearProgressIndicator(
                          minHeight: 6,
                          value: fraction,
                        ),
                      ),
                      const SizedBox(height: 12),
                      Text(
                        strings.realigningPhotosProgress(
                          value.completed,
                          value.total,
                        ),
                      ),
                    ],
                  );
                },
              ),
              actions: [
                TextButton(
                  onPressed: cancelRequested
                      ? null
                      : () => setDialogState(() => cancelRequested = true),
                  child: Text(strings.cancel),
                ),
              ],
            ),
          ),
        );
      },
    ).whenComplete(() => dialogOpen = false);

    Future<void> closeProgressDialog() async {
      shouldDismissImmediately = true;
      final ctx = dialogContext;
      if (dialogOpen && ctx != null && ctx.mounted) {
        Navigator.of(ctx).pop();
      }
      await dialogFuture;
    }

    try {
      final result = await widget.viewModel.realignAllPhotos(
        alignmentService,
        onProgress: (completed, total) {
          progress.value = (completed: completed, total: total);
        },
        isCancelled: () => cancelRequested,
      );
      await closeProgressDialog();
      if (!mounted) return;
      final message = result.cancelled
          ? strings.realignAllPhotosCancelled(result.realigned, result.total)
          : strings.realignAllPhotosSummary(
              result.realigned,
              result.total,
              result.skippedNoFace,
              result.failed,
            );
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(message)));
    } catch (_) {
      await closeProgressDialog();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(strings.realignAllPhotosFailed)),
        );
      }
    } finally {
      progress.dispose();
    }
  }

  Future<String?> _requestPassword(AppStrings strings) async {
    final controller = TextEditingController();
    try {
      return await showDialog<String>(
        context: context,
        builder: (context) => AlertDialog(
          title: Text(strings.password),
          content: TextField(
            controller: controller,
            autofocus: true,
            obscureText: true,
            decoration: InputDecoration(labelText: strings.password),
            onSubmitted: (_) => context.pop(controller.text),
          ),
          actions: [
            TextButton(
              onPressed: () => context.pop(),
              child: Text(strings.cancel),
            ),
            FilledButton(
              onPressed: () => context.pop(controller.text),
              child: Text(strings.deleteAccount),
            ),
          ],
        ),
      );
    } finally {
      controller.dispose();
    }
  }

  Future<void> _buyPremium() async {
    if (widget.viewModel.premiumProduct == null ||
        widget.viewModel.purchaseBusy) {
      return;
    }
    try {
      final started = await widget.viewModel.buyPremium();
      if (!started && mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(AppStrings.of(context).purchaseFailed)),
        );
      }
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(AppStrings.of(context).purchaseFailed)),
        );
      }
    }
  }

  Future<void> _restorePurchases() async {
    if (widget.viewModel.purchaseBusy) return;
    try {
      await widget.viewModel.restorePurchases();
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(AppStrings.of(context).purchaseFailed)),
        );
      }
    }
  }
}

class _PremiumCard extends StatelessWidget {
  const _PremiumCard({
    required this.product,
    required this.busy,
    required this.isPremium,
    required this.onBuy,
    required this.onRestore,
  });

  final ProductDetails? product;
  final bool busy;
  final bool isPremium;
  final VoidCallback onBuy;
  final VoidCallback onRestore;

  @override
  Widget build(BuildContext context) {
    final strings = AppStrings.of(context);
    final colors = AppColors.of(context);
    return AppSurfaceCard(
      padding: const EdgeInsets.all(18),
      borderRadius: 24,
      borderColor: colors.accent.withValues(alpha: 0.35),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const AppIconBadge(icon: Icons.auto_awesome_rounded),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  strings.premium,
                  style: TextStyle(
                    color: colors.textPrimary,
                    fontSize: 16.5,
                    fontWeight: FontWeight.w800,
                    letterSpacing: -0.3,
                  ),
                ),
              ),
              if (isPremium)
                AppPillBadge(
                  icon: Icons.verified_rounded,
                  label: strings.premiumActive,
                  tint: colors.success,
                ),
            ],
          ),
          const SizedBox(height: 12),
          Text(
            strings.premiumBenefits,
            style: TextStyle(
              color: colors.textSecondary,
              fontSize: 13.5,
              height: 1.4,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            product?.price ?? strings.purchaseUnavailable,
            style: TextStyle(
              color: colors.textMuted,
              fontSize: 12.5,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 16),
          AppGradientButton(
            label: strings.subscribe,
            icon: Icons.workspace_premium_rounded,
            loading: busy,
            onPressed: product == null || busy ? null : onBuy,
          ),
          const SizedBox(height: 4),
          Center(
            child: TextButton(
              onPressed: busy ? null : onRestore,
              child: Text(strings.restorePurchases),
            ),
          ),
        ],
      ),
    );
  }
}

class _SectionTitle extends StatelessWidget {
  const _SectionTitle(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(left: 4),
    child: Text(
      text.toUpperCase(),
      style: TextStyle(
        color: AppColors.of(context).textSecondary,
        fontSize: 12,
        fontWeight: FontWeight.w700,
        letterSpacing: 0.8,
      ),
    ),
  );
}
