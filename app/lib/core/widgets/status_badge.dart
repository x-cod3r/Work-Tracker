import 'package:material_ui/material_ui.dart';

import '../../domain/models/enums.dart';
import '../theme/app_theme.dart';

class StatusBadge extends StatelessWidget {
  const StatusBadge({
    super.key,
    required this.label,
    required this.color,
    this.icon,
  });

  final String label;
  final Color color;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: color.withValues(alpha: 0.28)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[
            Icon(icon, size: 13, color: color),
            const SizedBox(width: 4),
          ],
          Text(
            label,
            style: TextStyle(
              color: color,
              fontSize: 12,
              fontWeight: FontWeight.w700,
            ),
          ),
        ],
      ),
    );
  }

  static Color forShiftStatus(ShiftStatus status) => switch (status) {
        ShiftStatus.scheduled => const Color(0xFF475569),
        ShiftStatus.checkedIn => AppTheme.primaryTeal,
        ShiftStatus.onShift => AppTheme.infoBlue,
        ShiftStatus.completed => AppTheme.successGreen,
        ShiftStatus.absent => AppTheme.dangerRed,
        ShiftStatus.cancelled => const Color(0xFF64748B),
      };

  static Color forVisitStatus(VisitStatus status) => switch (status) {
        VisitStatus.assigned => const Color(0xFF475569),
        VisitStatus.enRoute => AppTheme.infoBlue,
        VisitStatus.arrived => AppTheme.accentAmber,
        VisitStatus.inVisit => AppTheme.primaryTeal,
        VisitStatus.completed => AppTheme.successGreen,
        VisitStatus.cancelled => AppTheme.dangerRed,
      };

  static Color forPriority(VisitPriority priority) => switch (priority) {
        VisitPriority.low => const Color(0xFF64748B),
        VisitPriority.normal => AppTheme.infoBlue,
        VisitPriority.high => AppTheme.accentAmber,
        VisitPriority.urgent => AppTheme.dangerRed,
      };
}
