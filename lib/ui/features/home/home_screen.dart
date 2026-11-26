import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';

import '../../../core/l10n/app_strings.dart';
import '../../../core/widgets/photo_image.dart';
import '../../app/app_view_model.dart';
import '../../core/app_shell.dart';
import '../../core/studio_widgets.dart';
import '../photo/photo_actions.dart';

class HomeScreen extends StatelessWidget {
  const HomeScreen({required this.viewModel, super.key});

  final AppViewModel viewModel;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    return Scaffold(
      floatingActionButtonLocation: FloatingActionButtonLocation.centerFloat,
      floatingActionButton: ListenableBuilder(
        listenable: viewModel,
        builder: (context, _) {
          final strings = AppStrings.of(context);
          final canCapture = viewModel.entitlement?.canCapture ?? false;
          return FloatingActionButton(
            heroTag: 'capture-today',
            tooltip: strings.captureToday,
            elevation: 6,
            backgroundColor: canCapture ? colors.accent : colors.success,
            foregroundColor: Colors.white,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(20),
            ),
            onPressed: () {
              if (canCapture) {
                context.push('/capture');
              } else if (viewModel.entitlement?.isPremium == false) {
                _showPremiumOffer(context);
              } else {
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(content: Text(strings.captureUnavailable)),
                );
              }
            },
            child: Icon(
              canCapture ? Icons.camera_alt_rounded : Icons.check_rounded,
              size: 26,
            ),
          );
        },
      ),
      body: AppStudioBackdrop(
        child: ListenableBuilder(
          listenable: viewModel,
          builder: (context, _) {
            final strings = AppStrings.of(context);
            final canCapture = viewModel.entitlement?.canCapture ?? true;
            return ConstrainedPage(
              child: CustomScrollView(
                slivers: [
                  SliverToBoxAdapter(
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                DateFormat(
                                  'EEEE, d MMMM',
                                  strings.locale.languageCode,
                                ).format(DateTime.now()),
                                style: TextStyle(
                                  color: colors.textSecondary,
                                  fontSize: 13.5,
                                  fontWeight: FontWeight.w500,
                                ),
                              ),
                              const SizedBox(height: 4),
                              Text(
                                strings.today,
                                style: Theme.of(context).textTheme.headlineLarge
                                    ?.copyWith(
                                      fontSize: 32,
                                      fontWeight: FontWeight.w800,
                                      letterSpacing: -1.2,
                                    ),
                              ),
                            ],
                          ),
                        ),
                        if (!canCapture)
                          Padding(
                            padding: const EdgeInsets.only(bottom: 4),
                            child: AppPillBadge(
                              icon: Icons.check_circle_rounded,
                              label: strings.capturedToday,
                              tint: colors.success,
                            ),
                          )
                        else if (viewModel.streak > 0)
                          Padding(
                            padding: const EdgeInsets.only(bottom: 4),
                            child: AppPillBadge(
                              icon: Icons.local_fire_department_rounded,
                              label: '${viewModel.streak} ${strings.streak}',
                              tint: colors.warning,
                            ),
                          ),
                      ],
                    ),
                  ),
                  const SliverToBoxAdapter(child: SizedBox(height: 22)),
                  SliverToBoxAdapter(
                    child: Row(
                      children: [
                        Expanded(
                          child: _MetricCard(
                            icon: Icons.photo_library_rounded,
                            tint: colors.accent,
                            value: '${viewModel.photos.length}',
                            label: strings.frames,
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: _MetricCard(
                            icon: Icons.local_fire_department_rounded,
                            tint: colors.warning,
                            value: '${viewModel.streak}',
                            label: strings.streak,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SliverToBoxAdapter(child: SizedBox(height: 28)),
                  SliverToBoxAdapter(
                    child: AppSectionHeader(
                      title: strings.yourJourney,
                      trailing: viewModel.photos.length > 1
                          ? Material(
                              color: colors.accentSoft,
                              borderRadius: BorderRadius.circular(999),
                              clipBehavior: Clip.antiAlias,
                              child: InkWell(
                                onTap: () async {
                                  await viewModel.ensureOwnPhotosLocal();
                                  if (context.mounted) context.push('/preview');
                                },
                                child: Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 14,
                                    vertical: 8,
                                  ),
                                  decoration: BoxDecoration(
                                    borderRadius: BorderRadius.circular(999),
                                    border: Border.all(
                                      color: colors.accent.withValues(
                                        alpha: 0.36,
                                      ),
                                    ),
                                  ),
                                  child: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Icon(
                                        Icons.play_arrow_rounded,
                                        size: 18,
                                        color: colors.accent,
                                      ),
                                      const SizedBox(width: 5),
                                      Text(
                                        strings.preview,
                                        style: TextStyle(
                                          color: colors.accent,
                                          fontSize: 13,
                                          fontWeight: FontWeight.w700,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            )
                          : null,
                    ),
                  ),
                  const SliverToBoxAdapter(child: SizedBox(height: 14)),
                  if (viewModel.photos.isEmpty)
                    SliverToBoxAdapter(
                      child: AppSurfaceCard(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 24,
                          vertical: 34,
                        ),
                        child: Column(
                          children: [
                            const AppIconBadge(
                              icon: Icons.auto_awesome_rounded,
                              size: 48,
                              iconSize: 24,
                              borderRadius: 16,
                            ),
                            const SizedBox(height: 14),
                            Text(
                              strings.noPhotos,
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                color: colors.textSecondary,
                                fontSize: 14.5,
                                height: 1.4,
                              ),
                            ),
                          ],
                        ),
                      ),
                    )
                  else
                    SliverToBoxAdapter(
                      child: SizedBox(
                        height: 216,
                        child: ListView.separated(
                          scrollDirection: Axis.horizontal,
                          itemCount: viewModel.photos.length.clamp(0, 12),
                          separatorBuilder: (_, _) => const SizedBox(width: 12),
                          itemBuilder: (context, index) {
                            final photo = viewModel.photos[index];
                            return SizedBox(
                              width: 154,
                              child: Container(
                                decoration: BoxDecoration(
                                  borderRadius: BorderRadius.circular(24),
                                  border: Border.all(color: colors.borderStrong),
                                ),
                                child: ClipRRect(
                                  borderRadius: BorderRadius.circular(23),
                                  clipBehavior: Clip.antiAlias,
                                  child: Material(
                                    color: colors.surface,
                                    child: InkWell(
                                      onTap: () =>
                                          context.push('/photo', extra: photo),
                                      onLongPress: () => confirmAndDeletePhoto(
                                        context: context,
                                        viewModel: viewModel,
                                        photo: photo,
                                      ),
                                      child: Stack(
                                        fit: StackFit.expand,
                                        children: [
                                          PhotoImage(source: photo.source),
                                          IgnorePointer(
                                            child: DecoratedBox(
                                              decoration: BoxDecoration(
                                                gradient: LinearGradient(
                                                  begin: Alignment.topCenter,
                                                  end: Alignment.bottomCenter,
                                                  colors: [
                                                    Colors.transparent,
                                                    Colors.black.withValues(
                                                      alpha: 0.65,
                                                    ),
                                                  ],
                                                  stops: const [0.55, 1.0],
                                                ),
                                              ),
                                            ),
                                          ),
                                          Positioned(
                                            left: 10,
                                            bottom: 10,
                                            child: Container(
                                              padding:
                                                  const EdgeInsets.symmetric(
                                                    horizontal: 10,
                                                    vertical: 5,
                                                  ),
                                              decoration: BoxDecoration(
                                                color: Colors.black.withValues(
                                                  alpha: 0.56,
                                                ),
                                                borderRadius:
                                                    BorderRadius.circular(999),
                                                border: Border.all(
                                                  color: Colors.white
                                                      .withValues(alpha: 0.16),
                                                ),
                                              ),
                                              child: Text(
                                                DateFormat(
                                                  'd MMM',
                                                  strings.locale.languageCode,
                                                ).format(photo.capturedAt),
                                                style: const TextStyle(
                                                  color: Colors.white,
                                                  fontSize: 11.5,
                                                  fontWeight: FontWeight.w700,
                                                  fontFeatures: [
                                                    FontFeature.tabularFigures(),
                                                  ],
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
                          },
                        ),
                      ),
                    ),
                  const SliverToBoxAdapter(child: SizedBox(height: 96)),
                ],
              ),
            );
          },
        ),
      ),
    );
  }

  Future<void> _showPremiumOffer(BuildContext context) =>
      showModalBottomSheet<void>(
        context: context,
        showDragHandle: true,
        builder: (_) => _PremiumOfferSheet(viewModel: viewModel),
      );
}

class _PremiumOfferSheet extends StatelessWidget {
  const _PremiumOfferSheet({required this.viewModel});

  final AppViewModel viewModel;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    return SafeArea(
      child: ListenableBuilder(
        listenable: viewModel,
        builder: (context, _) {
          final strings = AppStrings.of(context);
          final product = viewModel.premiumProduct;
          final busy = viewModel.purchaseBusy;
          return SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(24, 4, 24, 24),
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
                        style: Theme.of(context).textTheme.titleLarge?.copyWith(
                          fontWeight: FontWeight.w800,
                          letterSpacing: -0.4,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 14),
                Text(
                  strings.premiumBenefits,
                  style: TextStyle(
                    color: colors.textSecondary,
                    fontSize: 14.5,
                    height: 1.4,
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  product?.price ?? strings.purchaseUnavailable,
                  style: TextStyle(
                    color: colors.textMuted,
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 20),
                AppGradientButton(
                  label: strings.subscribe,
                  icon: Icons.workspace_premium_rounded,
                  loading: busy,
                  onPressed: product == null || busy
                      ? null
                      : () => _buy(context),
                ),
                const SizedBox(height: 6),
                Center(
                  child: TextButton(
                    onPressed: busy ? null : () => _restore(context),
                    child: Text(strings.restorePurchases),
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }

  Future<void> _buy(BuildContext context) async {
    try {
      final started = await viewModel.buyPremium();
      if (!context.mounted) return;
      if (started) {
        Navigator.of(context).pop();
      } else {
        _showPurchaseError(context);
      }
    } catch (_) {
      if (context.mounted) _showPurchaseError(context);
    }
  }

  Future<void> _restore(BuildContext context) async {
    try {
      await viewModel.restorePurchases();
    } catch (_) {
      if (context.mounted) _showPurchaseError(context);
    }
  }

  void _showPurchaseError(BuildContext context) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(AppStrings.of(context).purchaseFailed)),
    );
  }
}

class _MetricCard extends StatelessWidget {
  const _MetricCard({
    required this.icon,
    required this.tint,
    required this.value,
    required this.label,
  });

  final IconData icon;
  final Color tint;
  final String value;
  final String label;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    return AppSurfaceCard(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 16),
      child: Row(
        children: [
          AppIconBadge(icon: icon, tint: tint, size: 42, iconSize: 21),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  value,
                  style: TextStyle(
                    color: colors.textPrimary,
                    fontSize: 26,
                    fontWeight: FontWeight.w800,
                    letterSpacing: -0.6,
                    height: 1.05,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: colors.textSecondary,
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
