import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../../core/l10n/app_strings.dart';
import '../../app/app_view_model.dart';
import '../../core/app_shell.dart';
import '../../core/studio_widgets.dart';
import '../calendar/calendar_screen.dart';

class ProfileScreen extends StatelessWidget {
  const ProfileScreen({required this.viewModel, super.key});

  final AppViewModel viewModel;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    return Scaffold(
      body: AppStudioBackdrop(
        child: ListenableBuilder(
          listenable: viewModel,
          builder: (context, _) {
            final strings = AppStrings.of(context);
            final user = viewModel.user;
            final avatarUrl = viewModel.offlineMode ? null : user?.photoUrl;
            final email = user?.email;
            return ConstrainedPage(
              child: ListView(
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          strings.profile,
                          style: Theme.of(context).textTheme.headlineLarge
                              ?.copyWith(
                                fontSize: 32,
                                fontWeight: FontWeight.w800,
                                letterSpacing: -1.2,
                              ),
                        ),
                      ),
                      AppGlassIconButton(
                        icon: Icons.settings_rounded,
                        tooltip: strings.settings,
                        onPressed: () => context.push('/settings'),
                      ),
                    ],
                  ),
                  const SizedBox(height: 20),
                  AppSurfaceCard(
                    padding: const EdgeInsets.all(18),
                    borderRadius: 24,
                    child: Row(
                      children: [
                        Container(
                          padding: const EdgeInsets.all(2.5),
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            border: Border.all(
                              color: colors.accent.withValues(alpha: 0.65),
                              width: 2,
                            ),
                          ),
                          child: CircleAvatar(
                            radius: 32,
                            backgroundColor: colors.surfaceElevated,
                            backgroundImage: avatarUrl != null
                                ? NetworkImage(avatarUrl)
                                : null,
                            child: avatarUrl == null
                                ? Icon(
                                    Icons.person_rounded,
                                    size: 32,
                                    color: colors.textSecondary,
                                  )
                                : null,
                          ),
                        ),
                        const SizedBox(width: 16),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                user?.displayName ?? '',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  color: colors.textPrimary,
                                  fontSize: 19,
                                  fontWeight: FontWeight.w800,
                                  letterSpacing: -0.4,
                                ),
                              ),
                              if (email != null && email.isNotEmpty) ...[
                                const SizedBox(height: 2),
                                Text(
                                  email,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    color: colors.textSecondary,
                                    fontSize: 12.5,
                                  ),
                                ),
                              ],
                              const SizedBox(height: 10),
                              Wrap(
                                spacing: 8,
                                runSpacing: 6,
                                children: [
                                  AppPillBadge(
                                    icon: Icons.photo_library_rounded,
                                    label:
                                        '${viewModel.photos.length} ${strings.frames}',
                                  ),
                                  AppPillBadge(
                                    icon: Icons.local_fire_department_rounded,
                                    label:
                                        '${viewModel.streak} ${strings.streak}',
                                    tint: colors.warning,
                                  ),
                                ],
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 26),
                  AppSectionHeader(title: strings.calendar),
                  const SizedBox(height: 12),
                  CalendarSection(viewModel: viewModel),
                  const SizedBox(height: 20),
                ],
              ),
            );
          },
        ),
      ),
    );
  }
}
