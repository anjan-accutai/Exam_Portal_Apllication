import 'package:flutter/material.dart';
import '../theme/app_theme.dart';

class PortalCard extends StatelessWidget {
  final Widget child;
  final EdgeInsetsGeometry padding;

  const PortalCard({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(20),
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(bottom: 16),
      padding: padding,
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: AppColors.border),
        boxShadow: const [
          BoxShadow(
            color: Color(0x0F0F172A),
            blurRadius: 10,
            offset: Offset(0, 2),
          ),
        ],
      ),
      child: child,
    );
  }
}

enum BadgeVariant { success, warning, danger, neutral }

class StatusBadge extends StatelessWidget {
  final String label;
  final BadgeVariant variant;

  const StatusBadge(this.label, {super.key, this.variant = BadgeVariant.neutral});

  @override
  Widget build(BuildContext context) {
    final (bg, fg) = switch (variant) {
      BadgeVariant.success => (AppColors.successBg, AppColors.success),
      BadgeVariant.warning => (AppColors.warningBg, AppColors.warning),
      BadgeVariant.danger => (AppColors.dangerBg, AppColors.danger),
      BadgeVariant.neutral => (AppColors.surfaceAlt, AppColors.muted),
    };

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: fg.withValues(alpha: 0.22)),
      ),
      child: Text(
        label,
        style: TextStyle(
          color: fg,
          fontSize: 12,
          fontWeight: FontWeight.w700,
        ),
      ),
    );
  }
}

enum AlertVariant { success, warning, danger, info }

class AlertBanner extends StatelessWidget {
  final String message;
  final AlertVariant variant;

  const AlertBanner(this.message, {super.key, this.variant = AlertVariant.info});

  @override
  Widget build(BuildContext context) {
    final (bg, fg) = switch (variant) {
      AlertVariant.success => (AppColors.successBg, AppColors.success),
      AlertVariant.warning => (AppColors.warningBg, AppColors.warning),
      AlertVariant.danger => (AppColors.dangerBg, AppColors.danger),
      AlertVariant.info => (const Color(0xFFEFF6FF), AppColors.primary),
    };

    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: fg.withValues(alpha: 0.28)),
      ),
      child: Text(
        message,
        style: TextStyle(color: fg, fontSize: 13.5, fontWeight: FontWeight.w600),
      ),
    );
  }
}

class StatBox extends StatelessWidget {
  final String label;
  final String value;

  const StatBox({super.key, required this.label, required this.value});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(
        color: AppColors.surfaceAlt,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: AppColors.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            label.toUpperCase(),
            style: const TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w700,
              color: AppColors.muted,
              letterSpacing: 0.4,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            value,
            style: const TextStyle(
              fontSize: 18,
              fontWeight: FontWeight.w700,
              color: AppColors.primary,
            ),
          ),
        ],
      ),
    );
  }
}

class StatGrid extends StatelessWidget {
  final List<StatBox> items;

  const StatGrid({super.key, required this.items});

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final cols = constraints.maxWidth >= 820
            ? items.length.clamp(1, 5)
            : constraints.maxWidth >= 500
                ? 2
                : 1;
        final spacing = 10.0;
        final cardWidth = (constraints.maxWidth - spacing * (cols - 1)) / cols;
        return Wrap(
          spacing: spacing,
          runSpacing: spacing,
          children: items
              .map((item) => SizedBox(width: cardWidth, child: item))
              .toList(),
        );
      },
    );
  }
}

/// Full-width horizontally scrollable DataTable styled like the web `.table-wrap`.
class PortalDataTable extends StatelessWidget {
  final List<DataColumn> columns;
  final List<DataRow> rows;

  const PortalDataTable({
    super.key,
    required this.columns,
    required this.rows,
  });

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        return Container(
          width: double.infinity,
          decoration: BoxDecoration(
            border: Border.all(color: AppColors.border),
            borderRadius: BorderRadius.circular(8),
          ),
          clipBehavior: Clip.antiAlias,
          child: SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: ConstrainedBox(
              constraints: BoxConstraints(minWidth: constraints.maxWidth - 2),
              child: DataTable(
                headingRowColor: WidgetStateProperty.all(AppColors.surfaceAlt),
                headingTextStyle: const TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w700,
                  color: AppColors.primary,
                ),
                dataTextStyle: const TextStyle(
                  fontSize: 13.5,
                  color: AppColors.text,
                ),
                horizontalMargin: 14,
                columnSpacing: 18,
                dataRowMinHeight: 46,
                dataRowMaxHeight: 62,
                dividerThickness: 1,
                columns: columns,
                rows: rows,
              ),
            ),
          ),
        );
      },
    );
  }
}
