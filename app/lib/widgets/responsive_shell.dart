import 'package:flutter/material.dart';
import '../theme/app_theme.dart';

class NavActionItem {
  final String label;
  final VoidCallback onTap;
  final bool isSelected;
  final bool isDestructive;

  const NavActionItem({
    required this.label,
    required this.onTap,
    this.isSelected = false,
    this.isDestructive = false,
  });
}

class ResponsiveShell extends StatelessWidget {
  final String title;
  final String? userLabel;
  final List<NavActionItem> navItems;
  final bool narrow;
  final bool hideTopbar;
  final Widget? beforeBody;
  final Widget child;

  const ResponsiveShell({
    super.key,
    required this.title,
    this.userLabel,
    this.navItems = const [],
    this.narrow = false,
    this.hideTopbar = false,
    this.beforeBody,
    required this.child,
  });

  @override
  Widget build(BuildContext context) {
    final screenW = MediaQuery.sizeOf(context).width;
    final hPad = screenW < 600 ? 10.0 : 24.0;

    return Scaffold(
      backgroundColor: AppColors.bg,
      appBar: hideTopbar
          ? null
          : PreferredSize(
              preferredSize: const Size.fromHeight(62),
              child: Container(
                width: double.infinity,
                decoration: const BoxDecoration(
                  color: AppColors.surface,
                  border: Border(bottom: BorderSide(color: AppColors.border)),
                ),
                child: SafeArea(
                  bottom: false,
                  child: Padding(
                    padding: EdgeInsets.symmetric(horizontal: hPad, vertical: 8),
                    child: LayoutBuilder(
                          builder: (context, constraints) {
                            final isCompact = constraints.maxWidth < 740;
                            return Row(
                              children: [
                                Image.asset(
                                  'assets/accutai-logo.png',
                                  height: 34,
                                  fit: BoxFit.contain,
                                ),
                                Container(
                                  width: 1,
                                  height: 24,
                                  margin: const EdgeInsets.symmetric(horizontal: 12),
                                  color: AppColors.border,
                                ),
                                Expanded(
                                  child: Text(
                                    title,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                      fontSize: 15.5,
                                      fontWeight: FontWeight.w700,
                                      color: AppColors.primary,
                                    ),
                                  ),
                                ),
                                if (!isCompact) ...[
                                  if (userLabel != null && userLabel!.isNotEmpty)
                                    Padding(
                                      padding: const EdgeInsets.only(right: 12),
                                      child: Text(
                                        userLabel!,
                                        style: const TextStyle(
                                          fontSize: 13.5,
                                          color: AppColors.muted,
                                        ),
                                      ),
                                    ),
                                  ...navItems.map(
                                    (item) => Padding(
                                      padding: const EdgeInsets.only(left: 6),
                                      child: TextButton(
                                        onPressed: item.onTap,
                                        style: TextButton.styleFrom(
                                          backgroundColor: item.isSelected
                                              ? AppColors.primary.withValues(alpha: 0.08)
                                              : null,
                                          foregroundColor: item.isDestructive
                                              ? AppColors.danger
                                              : AppColors.primary,
                                          textStyle: TextStyle(
                                            fontWeight: item.isSelected
                                                ? FontWeight.w700
                                                : FontWeight.w600,
                                            fontSize: 13.5,
                                          ),
                                        ),
                                        child: Text(item.label),
                                      ),
                                    ),
                                  ),
                                ] else if (navItems.isNotEmpty) ...[
                                  PopupMenuButton<int>(
                                    icon: const Icon(Icons.menu, color: AppColors.primary),
                                    tooltip: 'Menu',
                                    onSelected: (idx) => navItems[idx].onTap(),
                                    itemBuilder: (context) => [
                                      if (userLabel != null && userLabel!.isNotEmpty)
                                        PopupMenuItem<int>(
                                          enabled: false,
                                          child: Text(
                                            userLabel!,
                                            style: const TextStyle(
                                              fontSize: 12.5,
                                              color: AppColors.muted,
                                              fontWeight: FontWeight.w600,
                                            ),
                                          ),
                                        ),
                                      ...navItems.asMap().entries.map(
                                        (e) => PopupMenuItem<int>(
                                          value: e.key,
                                          child: Text(
                                            e.value.label,
                                            style: TextStyle(
                                              fontWeight: e.value.isSelected
                                                  ? FontWeight.w700
                                                  : FontWeight.w500,
                                              color: e.value.isDestructive
                                                  ? AppColors.danger
                                                  : AppColors.primary,
                                            ),
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                ],
                              ],
                            );
                          },
                        ),
                      ),
                    ),
                  ),
                ),
      body: SafeArea(
        top: hideTopbar,
        child: Column(
          children: [
            if (beforeBody != null) beforeBody!,
            Expanded(
              child: SingleChildScrollView(
                padding: EdgeInsets.symmetric(horizontal: hPad, vertical: narrow ? 28 : 16),
                child: narrow
                    ? Center(
                        child: ConstrainedBox(
                          constraints: const BoxConstraints(maxWidth: 520),
                          child: child,
                        ),
                      )
                    : SizedBox(
                        width: double.infinity,
                        child: child,
                      ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
