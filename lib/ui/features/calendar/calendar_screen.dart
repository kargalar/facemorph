import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:table_calendar/table_calendar.dart';

import '../../../core/l10n/app_strings.dart';
import '../../../core/widgets/photo_image.dart';
import '../../../domain/models/daily_photo.dart';
import '../../app/app_view_model.dart';
import '../../core/studio_widgets.dart';
import '../photo/photo_actions.dart';

class CalendarSection extends StatefulWidget {
  const CalendarSection({required this.viewModel, super.key});

  final AppViewModel viewModel;

  @override
  State<CalendarSection> createState() => _CalendarSectionState();
}

class _CalendarSectionState extends State<CalendarSection> {
  DateTime _focusedDay = DateTime.now();

  @override
  Widget build(BuildContext context) {
    final strings = AppStrings.of(context);
    final colors = AppColors.of(context);
    final photos = widget.viewModel.photos;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        AppSurfaceCard(
          padding: const EdgeInsets.fromLTRB(12, 10, 12, 16),
          borderRadius: 24,
          child: TableCalendar<DailyPhoto>(
            locale: strings.locale.languageCode,
            firstDay: DateTime.utc(2020),
            lastDay: DateTime.now().add(const Duration(days: 365)),
            focusedDay: _focusedDay,
            availableCalendarFormats: const {CalendarFormat.month: 'Month'},
            headerStyle: HeaderStyle(
              titleCentered: true,
              formatButtonVisible: false,
              titleTextStyle: TextStyle(
                color: colors.textPrimary,
                fontSize: 16,
                fontWeight: FontWeight.w700,
                letterSpacing: -0.3,
              ),
              leftChevronIcon: Icon(
                Icons.chevron_left_rounded,
                color: colors.textSecondary,
              ),
              rightChevronIcon: Icon(
                Icons.chevron_right_rounded,
                color: colors.textSecondary,
              ),
            ),
            daysOfWeekStyle: DaysOfWeekStyle(
              weekdayStyle: TextStyle(
                color: colors.textMuted,
                fontSize: 12,
                fontWeight: FontWeight.w600,
              ),
              weekendStyle: TextStyle(
                color: colors.textMuted,
                fontSize: 12,
                fontWeight: FontWeight.w600,
              ),
            ),
            calendarStyle: CalendarStyle(
              outsideDaysVisible: false,
              defaultTextStyle: TextStyle(
                color: colors.textPrimary,
                fontWeight: FontWeight.w500,
              ),
              weekendTextStyle: TextStyle(
                color: colors.textSecondary,
                fontWeight: FontWeight.w500,
              ),
              todayDecoration: BoxDecoration(
                color: colors.accentSoft,
                border: Border.all(color: colors.accent, width: 1.5),
                shape: BoxShape.circle,
              ),
              todayTextStyle: TextStyle(
                color: colors.accent,
                fontWeight: FontWeight.w800,
              ),
              markerDecoration: BoxDecoration(
                color: colors.accent,
                shape: BoxShape.circle,
              ),
            ),
            eventLoader: (day) =>
                photos.where((photo) => isSameDay(photo.capturedAt, day)).toList(),
            onPageChanged: (day) => _focusedDay = day,
            calendarBuilders: CalendarBuilders(
              markerBuilder: (context, day, dayPhotos) {
                if (dayPhotos.isEmpty) return null;
                return Positioned.fill(
                  child: Padding(
                    padding: const EdgeInsets.all(3),
                    child: Container(
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        border: Border.all(
                          color: colors.accent.withValues(alpha: 0.8),
                          width: 1.5,
                        ),
                      ),
                      child: PhotoImage(
                        source: dayPhotos.first.source,
                        borderRadius: BorderRadius.circular(99),
                      ),
                    ),
                  ),
                );
              },
            ),
          ),
        ),
        const SizedBox(height: 24),
        AppSectionHeader(title: strings.thisMonth),
        const SizedBox(height: 12),
        if (photos.isEmpty)
          AppSurfaceCard(
            padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 30),
            child: Column(
              children: [
                const AppIconBadge(
                  icon: Icons.calendar_today_rounded,
                  size: 46,
                  iconSize: 22,
                  borderRadius: 14,
                ),
                const SizedBox(height: 12),
                Text(
                  strings.noPhotos,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    color: colors.textSecondary,
                    fontSize: 14,
                    height: 1.4,
                  ),
                ),
              ],
            ),
          )
        else
          GridView.builder(
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            itemCount: photos.length,
            gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
              maxCrossAxisExtent: 180,
              mainAxisSpacing: 12,
              crossAxisSpacing: 12,
              childAspectRatio: 0.8,
            ),
            itemBuilder: (context, index) {
              final photo = photos[index];
              return Container(
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(22),
                  border: Border.all(color: colors.borderStrong),
                ),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(21),
                  clipBehavior: Clip.antiAlias,
                  child: Material(
                    color: colors.surface,
                    child: InkWell(
                      onTap: () => context.push('/photo', extra: photo),
                      onLongPress: () => confirmAndDeletePhoto(
                        context: context,
                        viewModel: widget.viewModel,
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
                                    Colors.black.withValues(alpha: 0.65),
                                  ],
                                  stops: const [0.55, 1.0],
                                ),
                              ),
                            ),
                          ),
                          Positioned(
                            left: 9,
                            bottom: 9,
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 9,
                                vertical: 4,
                              ),
                              decoration: BoxDecoration(
                                color: Colors.black.withValues(alpha: 0.56),
                                borderRadius: BorderRadius.circular(999),
                                border: Border.all(
                                  color: Colors.white.withValues(alpha: 0.16),
                                ),
                              ),
                              child: Text(
                                DateFormat(
                                  'd MMM',
                                  strings.locale.languageCode,
                                ).format(photo.capturedAt),
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontSize: 11,
                                  fontWeight: FontWeight.w700,
                                  fontFeatures: [FontFeature.tabularFigures()],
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
            },
          ),
      ],
    );
  }
}
