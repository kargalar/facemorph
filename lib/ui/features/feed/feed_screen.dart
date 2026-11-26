import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../../config/app_constants.dart';
import '../../../core/l10n/app_strings.dart';
import '../../../core/widgets/photo_image.dart';
import '../../../domain/models/daily_photo.dart';
import '../../../domain/models/public_user.dart';
import '../../app/app_view_model.dart';
import '../../core/studio_widgets.dart';

class FeedScreen extends StatelessWidget {
  const FeedScreen({required this.viewModel, super.key});

  final AppViewModel viewModel;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final strings = AppStrings.of(context);
    return Scaffold(
      body: AppStudioBackdrop(
        child: SafeArea(
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(
                maxWidth: AppConstants.maxContentWidth,
              ),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(20, 16, 20, 0),
                child: DefaultTabController(
                  length: 2,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        strings.explore,
                        style: Theme.of(context).textTheme.headlineLarge
                            ?.copyWith(
                              fontSize: 32,
                              fontWeight: FontWeight.w800,
                              letterSpacing: -1.2,
                            ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        strings.feedSubtitle,
                        style: TextStyle(
                          color: colors.textSecondary,
                          fontSize: 13.5,
                        ),
                      ),
                      const SizedBox(height: 16),
                      AppSurfaceCard(
                        padding: const EdgeInsets.all(4),
                        borderRadius: 16,
                        child: TabBar(
                          dividerColor: Colors.transparent,
                          indicatorSize: TabBarIndicatorSize.tab,
                          indicator: BoxDecoration(
                            color: colors.accent,
                            borderRadius: BorderRadius.circular(12),
                          ),
                          labelColor: Colors.white,
                          unselectedLabelColor: colors.textSecondary,
                          labelStyle: const TextStyle(
                            fontSize: 13.5,
                            fontWeight: FontWeight.w700,
                          ),
                          unselectedLabelStyle: const TextStyle(
                            fontSize: 13.5,
                            fontWeight: FontWeight.w600,
                          ),
                          tabs: [
                            Tab(height: 38, text: strings.friends),
                            Tab(height: 38, text: strings.global),
                          ],
                        ),
                      ),
                      const SizedBox(height: 14),
                      Expanded(
                        child: ListenableBuilder(
                          listenable: viewModel,
                          builder: (context, _) => TabBarView(
                            children: [
                              _PostsView(
                                viewModel: viewModel,
                                posts: viewModel.friendsFeed,
                                users: viewModel.publicUsers,
                                emptyText: strings.noFriendsFeed,
                              ),
                              _PostsView(
                                viewModel: viewModel,
                                posts: viewModel.feed,
                                users: viewModel.publicUsers,
                                emptyText: strings.noFeed,
                              ),
                            ],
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
      ),
    );
  }
}

class _PostsView extends StatelessWidget {
  const _PostsView({
    required this.viewModel,
    required this.posts,
    required this.users,
    required this.emptyText,
  });

  final AppViewModel viewModel;
  final List<DailyPhoto> posts;
  final List<PublicUser> users;
  final String emptyText;

  @override
  Widget build(BuildContext context) {
    final strings = AppStrings.of(context);
    final colors = AppColors.of(context);
    final suggestedUsers = users
        .where((user) => user.id != viewModel.user?.id)
        .toList();
    return CustomScrollView(
      slivers: [
        if (suggestedUsers.isNotEmpty)
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.only(bottom: 18),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    strings.discoverPeople,
                    style: Theme.of(context).textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w800,
                      letterSpacing: -0.3,
                    ),
                  ),
                  const SizedBox(height: 10),
                  SizedBox(
                    height: 100,
                    child: ListView.separated(
                      scrollDirection: Axis.horizontal,
                      itemCount: suggestedUsers.length,
                      separatorBuilder: (_, _) => const SizedBox(width: 10),
                      itemBuilder: (context, index) => _UserCard(
                        user: suggestedUsers[index],
                        onFollow: () =>
                            _toggleFollow(context, suggestedUsers[index].id),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        if (posts.isEmpty)
          SliverFillRemaining(
            hasScrollBody: false,
            child: Center(
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 24),
                child: AppSurfaceCard(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 24,
                    vertical: 30,
                  ),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const AppIconBadge(
                        icon: Icons.public_rounded,
                        size: 46,
                        iconSize: 22,
                        borderRadius: 14,
                      ),
                      const SizedBox(height: 12),
                      Text(
                        emptyText,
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
              ),
            ),
          )
        else
          SliverList.separated(
            itemCount: posts.length,
            separatorBuilder: (_, _) => const SizedBox(height: 18),
            itemBuilder: (context, index) => _PhotoCard(
              photo: posts[index],
              isFollowing: viewModel.isFollowing(posts[index].ownerId),
              onFollow: posts[index].ownerId == viewModel.user?.id
                  ? null
                  : () => _toggleFollow(context, posts[index].ownerId),
              onLike: () => viewModel.toggleLike(posts[index].id),
            ),
          ),
        const SliverToBoxAdapter(child: SizedBox(height: 24)),
      ],
    );
  }

  Future<void> _toggleFollow(BuildContext context, String userId) async {
    try {
      await viewModel.toggleFollow(userId);
    } catch (_) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(AppStrings.of(context).followFailed)),
        );
      }
    }
  }
}

class _UserCard extends StatelessWidget {
  const _UserCard({required this.user, required this.onFollow});

  final PublicUser user;
  final VoidCallback onFollow;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final strings = AppStrings.of(context);
    return SizedBox(
      width: 174,
      child: AppSurfaceCard(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        borderRadius: 20,
        child: Row(
          children: [
            Container(
              padding: const EdgeInsets.all(2),
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                border: Border.all(
                  color: colors.accent.withValues(alpha: 0.45),
                  width: 1.5,
                ),
              ),
              child: CircleAvatar(
                radius: 19,
                backgroundColor: colors.surfaceElevated,
                backgroundImage: user.photoUrl == null
                    ? null
                    : NetworkImage(user.photoUrl!),
                child: user.photoUrl == null
                    ? Icon(
                        Icons.person_rounded,
                        size: 19,
                        color: colors.textSecondary,
                      )
                    : null,
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Text(
                    user.displayName,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: colors.textPrimary,
                      fontWeight: FontWeight.w700,
                      fontSize: 13.5,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Material(
                    color: user.isFollowing
                        ? colors.surfaceElevated
                        : colors.accentSoft,
                    borderRadius: BorderRadius.circular(999),
                    clipBehavior: Clip.antiAlias,
                    child: InkWell(
                      onTap: onFollow,
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 4,
                        ),
                        child: Text(
                          user.isFollowing ? strings.following : strings.follow,
                          style: TextStyle(
                            color: user.isFollowing
                                ? colors.textSecondary
                                : colors.accent,
                            fontSize: 11.5,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _PhotoCard extends StatelessWidget {
  const _PhotoCard({
    required this.photo,
    required this.isFollowing,
    required this.onFollow,
    required this.onLike,
  });

  final DailyPhoto photo;
  final bool isFollowing;
  final VoidCallback? onFollow;
  final VoidCallback onLike;

  @override
  Widget build(BuildContext context) {
    final strings = AppStrings.of(context);
    final colors = AppColors.of(context);
    return AppSurfaceCard(
      padding: EdgeInsets.zero,
      borderRadius: 24,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 12, 12, 10),
            child: Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(2),
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    border: Border.all(
                      color: colors.accent.withValues(alpha: 0.45),
                      width: 1.5,
                    ),
                  ),
                  child: CircleAvatar(
                    radius: 19,
                    backgroundColor: colors.surfaceElevated,
                    backgroundImage: photo.ownerAvatarUrl != null
                        ? NetworkImage(photo.ownerAvatarUrl!)
                        : null,
                    child: photo.ownerAvatarUrl == null
                        ? Icon(
                            Icons.person_rounded,
                            size: 19,
                            color: colors.textSecondary,
                          )
                        : null,
                  ),
                ),
                const SizedBox(width: 11),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        photo.ownerName,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: colors.textPrimary,
                          fontWeight: FontWeight.w700,
                          fontSize: 14.5,
                        ),
                      ),
                      Text(
                        DateFormat(
                          'd MMMM • HH:mm',
                          strings.locale.languageCode,
                        ).format(photo.capturedAt),
                        style: TextStyle(
                          color: colors.textSecondary,
                          fontSize: 12,
                        ),
                      ),
                    ],
                  ),
                ),
                if (onFollow != null)
                  Material(
                    color: isFollowing
                        ? colors.surfaceElevated
                        : colors.accentSoft,
                    borderRadius: BorderRadius.circular(999),
                    clipBehavior: Clip.antiAlias,
                    child: InkWell(
                      onTap: onFollow,
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 6,
                        ),
                        child: Text(
                          isFollowing ? strings.following : strings.follow,
                          style: TextStyle(
                            color: isFollowing
                                ? colors.textSecondary
                                : colors.accent,
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
          AspectRatio(
            aspectRatio: 4 / 5,
            child: PhotoImage(source: photo.source),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 10, 14, 12),
            child: Row(
              children: [
                Material(
                  color: photo.isLiked
                      ? const Color(0xFFFF375F).withValues(alpha: 0.14)
                      : colors.surfaceElevated,
                  borderRadius: BorderRadius.circular(999),
                  clipBehavior: Clip.antiAlias,
                  child: InkWell(
                    onTap: onLike,
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 7,
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            photo.isLiked
                                ? Icons.favorite_rounded
                                : Icons.favorite_border_rounded,
                            size: 18,
                            color: photo.isLiked
                                ? const Color(0xFFFF375F)
                                : colors.textSecondary,
                          ),
                          const SizedBox(width: 6),
                          Text(
                            '${photo.likeCount}',
                            style: TextStyle(
                              color: photo.isLiked
                                  ? const Color(0xFFFF375F)
                                  : colors.textPrimary,
                              fontWeight: FontWeight.w700,
                              fontSize: 13,
                              fontFeatures: const [
                                FontFeature.tabularFigures(),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
                const Spacer(),
                Icon(Icons.public_rounded, size: 17, color: colors.textMuted),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
