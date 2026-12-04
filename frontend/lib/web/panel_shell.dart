import 'package:flutter/material.dart';

import '../models/app_user.dart';
import '../models/user_role.dart';
import '../theme/app_theme.dart';
import 'panel_login_screen.dart';
import 'panel_sections.dart';

/// The signed-in web panel: side menu on the left, the chosen page on the
/// right. On a narrow window the menu moves into a drawer.
class PanelShell extends StatefulWidget {
  const PanelShell({
    super.key,
    required this.user,
    required this.onSignOut,
    this.sections,
  });

  final AppUser user;
  final Future<void> Function() onSignOut;

  /// Defaults to [panelSectionsFor] the user's role; tests pass their own.
  final List<PanelSection>? sections;

  @override
  State<PanelShell> createState() => _PanelShellState();
}

class _PanelShellState extends State<PanelShell> {
  static const double wideLayoutWidth = 900;

  int selected = 0;

  /// One key per section: when the window crosses [wideLayoutWidth] the page
  /// moves from beside the menu into the drawer layout (or back), and the
  /// global key carries its state along (an open patient, a typed note)
  /// instead of starting the page again.
  final _pageKeys = <String, GlobalKey>{};

  List<PanelSection> get sections =>
      widget.sections ?? panelSectionsFor(widget.user.role);

  void select(int index) => setState(() => selected = index);

  @override
  Widget build(BuildContext context) {
    final section = sections[selected];

    return LayoutBuilder(
      builder: (context, constraints) {
        final wide = constraints.maxWidth >= wideLayoutWidth;
        final menu = _SideMenu(
          user: widget.user,
          sections: sections,
          selected: selected,
          onSelect: (index) {
            select(index);
            if (!wide) Navigator.of(context).maybePop(); // close the drawer
          },
          onSignOut: widget.onSignOut,
        );
        final page = _SectionPage(
          key: _pageKeys.putIfAbsent(section.title, GlobalKey.new),
          section: section,
        );

        if (wide) {
          return Scaffold(
            body: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [menu, Expanded(child: page)],
            ),
          );
        }
        return Scaffold(
          appBar: AppBar(
            centerTitle: false,
            title: Text(section.title),
          ),
          drawer: Drawer(child: menu),
          body: page,
        );
      },
    );
  }
}

class _SideMenu extends StatelessWidget {
  const _SideMenu({
    required this.user,
    required this.sections,
    required this.selected,
    required this.onSelect,
    required this.onSignOut,
  });

  final AppUser user;
  final List<PanelSection> sections;
  final int selected;
  final ValueChanged<int> onSelect;
  final Future<void> Function() onSignOut;

  @override
  Widget build(BuildContext context) {
    final isAdmin = user.role == UserRole.admin;

    return Container(
      width: 256,
      decoration: const BoxDecoration(
        color: Colors.white,
        border: Border(right: BorderSide(color: Color(0xFFE4ECF5))),
      ),
      child: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 24, 20, 24),
              child: PanelLogo(
                subtitle: isAdmin ? 'Admin panel' : 'Doctor panel',
              ),
            ),
            Expanded(
              child: ListView(
                padding: const EdgeInsets.symmetric(horizontal: 12),
                children: [
                  for (var i = 0; i < sections.length; i++)
                    _MenuItem(
                      section: sections[i],
                      selected: i == selected,
                      onTap: () => onSelect(i),
                    ),
                ],
              ),
            ),
            const Divider(height: 1, color: Color(0xFFE4ECF5)),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 14, 8, 14),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          isAdmin ? user.fullName : 'Dr. ${user.fullName}',
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontWeight: FontWeight.w600,
                            color: DiaMateTheme.textPrimary,
                          ),
                        ),
                        Text(
                          user.email,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 12,
                            color: DiaMateTheme.textSecondary,
                          ),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    tooltip: 'Sign out',
                    icon: const Icon(Icons.logout_rounded),
                    color: DiaMateTheme.textSecondary,
                    onPressed: onSignOut,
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

class _MenuItem extends StatelessWidget {
  const _MenuItem({
    required this.section,
    required this.selected,
    required this.onTap,
  });

  final PanelSection section;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final color = selected ? DiaMateTheme.primary : DiaMateTheme.textSecondary;

    return Padding(
      padding: const EdgeInsets.only(bottom: 4),
      child: Material(
        color: selected ? const Color(0xFFEAF5FF) : Colors.transparent,
        borderRadius: BorderRadius.circular(12),
        child: InkWell(
          borderRadius: BorderRadius.circular(12),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            child: Row(
              children: [
                Icon(section.icon, size: 20, color: color),
                const SizedBox(width: 12),
                Text(
                  section.title,
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
                    color: selected ? DiaMateTheme.primary : DiaMateTheme.textPrimary,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _SectionPage extends StatelessWidget {
  const _SectionPage({super.key, required this.section});

  final PanelSection section;

  @override
  Widget build(BuildContext context) {
    return SingleChildScrollView(
      padding: const EdgeInsets.all(32),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            section.title,
            style: const TextStyle(
              fontSize: 26,
              fontWeight: FontWeight.w700,
              color: DiaMateTheme.textPrimary,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            section.description,
            style: const TextStyle(
              fontSize: 14,
              color: DiaMateTheme.textSecondary,
            ),
          ),
          const SizedBox(height: 24),
          // A new page for each section, so one page's state does not leak
          // into the next.
          KeyedSubtree(
            key: ValueKey(section.title),
            child: section.builder(context),
          ),
        ],
      ),
    );
  }
}
