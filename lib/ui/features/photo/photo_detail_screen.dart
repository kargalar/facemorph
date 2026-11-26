import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';

import '../../../core/l10n/app_strings.dart';
import '../../../core/widgets/photo_image.dart';
import '../../../domain/models/daily_photo.dart';
import '../../app/app_view_model.dart';
import '../../core/studio_widgets.dart';
import 'photo_actions.dart';

class PhotoDetailScreen extends StatefulWidget {
  const PhotoDetailScreen({
    required this.photo,
    required this.viewModel,
    super.key,
  });

  final DailyPhoto photo;
  final AppViewModel viewModel;

  @override
  State<PhotoDetailScreen> createState() => _PhotoDetailScreenState();
}

class _PhotoDetailScreenState extends State<PhotoDetailScreen> {
  bool _deleting = false;

  @override
  Widget build(BuildContext context) {
    final strings = AppStrings.of(context);
    final colors = AppColors.of(context, forceDark: true);
    final isOwner =
        widget.photo.isOwned ||
        widget.photo.ownerId == widget.viewModel.user?.id;
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.light,
      child: Scaffold(
        backgroundColor: colors.canvas,
        body: AppStudioBackdrop(
          forceDark: true,
          child: SafeArea(
            child: Column(
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 6, 16, 6),
                  child: Row(
                    children: [
                      AppGlassIconButton(
                        icon: Icons.arrow_back_ios_new_rounded,
                        iconSize: 18,
                        forceDark: true,
                        onPressed: () => Navigator.of(context).maybePop(),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Text(
                          DateFormat(
                            'd MMMM yyyy',
                            strings.locale.languageCode,
                          ).format(widget.photo.capturedAt),
                          textAlign: TextAlign.center,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: colors.textPrimary,
                            fontSize: 17.5,
                            fontWeight: FontWeight.w700,
                            letterSpacing: -0.3,
                          ),
                        ),
                      ),
                      const SizedBox(width: 12),
                      if (isOwner)
                        _deleting
                            ? const SizedBox.square(
                                dimension: 42,
                                child: Center(
                                  child: SizedBox.square(
                                    dimension: 20,
                                    child: CircularProgressIndicator(
                                      strokeWidth: 2,
                                      color: Colors.white,
                                    ),
                                  ),
                                ),
                              )
                            : AppGlassIconButton(
                                icon: Icons.delete_outline_rounded,
                                tooltip: strings.deletePhoto,
                                forceDark: true,
                                onPressed: _confirmDelete,
                              )
                      else
                        const SizedBox(width: 42),
                    ],
                  ),
                ),
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(16, 8, 16, 20),
                    child: InteractiveViewer(
                      minScale: 1,
                      maxScale: 4,
                      child: Center(
                        child: AspectRatio(
                          aspectRatio: 4 / 5,
                          child: Container(
                            decoration: BoxDecoration(
                              borderRadius: BorderRadius.circular(26),
                              border: Border.all(
                                color: colors.borderStrong,
                                width: 1.5,
                              ),
                              boxShadow: [
                                BoxShadow(
                                  color: colors.accent.withValues(alpha: 0.14),
                                  blurRadius: 34,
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
                              child: ColoredBox(
                                color: Colors.black,
                                child: PhotoImage(
                                  source: widget.photo.source,
                                  fit: BoxFit.contain,
                                ),
                              ),
                            ),
                          ),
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
    );
  }

  Future<void> _confirmDelete() async {
    final strings = AppStrings.of(context);
    if (!await confirmPhotoDeletion(context) || !mounted) return;

    setState(() => _deleting = true);
    try {
      await widget.viewModel.deletePhoto(widget.photo);
      if (mounted) Navigator.of(context, rootNavigator: true).pop();
    } catch (_) {
      if (!mounted) return;
      setState(() => _deleting = false);
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(strings.deletePhotoFailed)));
    }
  }
}
