import 'package:flutter/material.dart';

import 'package:dentpass/data/models.dart';
import 'package:dentpass/data/repo.dart';
import 'package:dentpass/l10n/app_localizations.dart';
import 'package:dentpass/screens/bookings_screen.dart';
import 'package:dentpass/screens/explore_screen.dart';
import 'package:dentpass/screens/info_screens.dart';
import 'package:dentpass/screens/notifications_screen.dart';
import 'package:dentpass/screens/post_slot_screen.dart';
import 'package:dentpass/screens/profile_screen.dart';
import 'package:dentpass/screens/slot_detail_screen.dart';
import 'package:dentpass/screens/verify_gate.dart';
import 'package:dentpass/services/notifications.dart';
import 'package:dentpass/services/shared_link.dart';
import 'package:dentpass/theme.dart';
import 'package:dentpass/ui/feedback.dart';

/// The tabs every member sees, with a + in the middle for dentists to post. Posting needs the verified mark.
class HomeShell extends StatefulWidget {
  const HomeShell({super.key, required this.profile, required this.onProfileChanged});
  final Profile profile;
  final VoidCallback onProfileChanged;

  @override
  State<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends State<HomeShell> {
  int _tab = 0;
  int _postKey = 0;

  @override
  void initState() {
    super.initState();
    PhoneNotifications.instance.prepare();
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      // Opened from a shared link: show that slot first
      final shared = SharedLink.slotId;
      if (shared != null) {
        await SharedLink.clear();
        if (mounted) {
          await Navigator.push(context, MaterialPageRoute(builder: (_) => SlotDetailScreen(slotId: shared, profile: widget.profile)));
        }
        return;
      }
      if (!await tourSeen() && mounted) {
        await Navigator.push(context, MaterialPageRoute(fullscreenDialog: true, builder: (_) => const WelcomeTour()));
      }
    });
  }

  void _go(int i) => setState(() => _tab = i);

  /// The + in the middle: pick what to post, then the short steps. Unverified members get
  /// the papers screen first.
  Future<void> _create() async {
    if (!widget.profile.isVerified) {
      await Navigator.push(
        context,
        MaterialPageRoute(
          builder: (_) => Scaffold(
            appBar: AppBar(),
            body: GetVerifiedScreen(profile: widget.profile, onChanged: widget.onProfileChanged),
          ),
        ),
      );
      return;
    }
    final kind = await pickPostKind(context);
    if (kind == null || !mounted) return;
    await Navigator.push(
      context,
      MaterialPageRoute(
        builder: (ctx) => PostSlotScreen(
          initialKind: kind,
          onPosted: (id) {
            Navigator.pop(ctx);
            _posted(id);
          },
        ),
      ),
    );
  }

  Future<void> _posted(String slotId) async {
    final t = AppLocalizations.of(context);
    setState(() {
      _tab = 0;
      _postKey++; // a fresh, empty form next time
    });
    await Navigator.push(
      context,
      MaterialPageRoute(
        builder: (ctx) => DoneScreen(
          title: t.postedTitle,
          body: t.postedBody,
          // Sharing right away is how a new slot reaches dentists' WhatsApp groups
          primaryLabel: t.shareWhatsApp,
          onPrimary: () async {
            final slot = await repo.slot(slotId);
            if (slot != null && ctx.mounted) await shareSlot(ctx, slot);
          },
          secondaryLabel: t.viewSlot,
          onSecondary: () => Navigator.pushReplacement(
            ctx,
            MaterialPageRoute(builder: (_) => SlotDetailScreen(slotId: slotId, profile: widget.profile)),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final t = AppLocalizations.of(context);
    // Only dentists post, so only they get the + in the middle
    final canPost = widget.profile.role == MemberRole.dentist;
    const visible = [0, 2, 4, 3];
    // Explore stays in memory, so coming back to it is instant; the other tabs load fresh each time
    final explore = ExploreScreen(
      profile: widget.profile,
      onPostSlot: canPost ? _create : null,
      onProfileChanged: widget.onProfileChanged,
    );
    final other = switch (_tab) {
      0 => const SizedBox.shrink(),
      1 => widget.profile.isVerified
          ? PostSlotScreen(key: ValueKey(_postKey), onPosted: _posted)
          : GetVerifiedScreen(profile: widget.profile, onChanged: widget.onProfileChanged),
      2 => BookingsScreen(profile: widget.profile),
      4 => NotificationsScreen(profile: widget.profile),
      _ => ProfileScreen(profile: widget.profile, onChanged: widget.onProfileChanged),
    };

    return Scaffold(
      body: IndexedStack(index: _tab == 0 ? 0 : 1, children: [explore, other]),
      bottomNavigationBar: FloatingNav(
        selected: visible.contains(_tab) ? visible.indexOf(_tab) : 0,
        onSelect: (i) => _go(visible[i]),
        onCreate: canPost ? _create : null,
        createLabel: t.tabPost,
        items: [
          (Icons.home_outlined, Icons.home_rounded, t.tabExplore),
          (Icons.event_note_outlined, Icons.event_note, t.tabBookings),
          (Icons.notifications_none_rounded, Icons.notifications_rounded, t.tabAlerts),
          (Icons.person_outline, Icons.person, t.tabProfile),
        ],
      ),
    );
  }
}

/// The tab bar: white across the bottom. The open tab shows its icon and name together on a
/// soft teal pill; the others show a quiet icon and name. Dentists get a raised + in the middle.
class FloatingNav extends StatelessWidget {
  const FloatingNav({
    super.key,
    required this.items,
    required this.selected,
    required this.onSelect,
    this.onCreate,
    this.createLabel = '',
  });
  final List<(IconData, IconData, String)> items;
  final int selected;
  final ValueChanged<int> onSelect;
  final VoidCallback? onCreate;
  final String createLabel;

  @override
  Widget build(BuildContext context) {
    Widget tab(int i) => Expanded(
          child: Semantics(
            selected: i == selected,
            button: true,
            label: items[i].$3,
            child: InkWell(
              borderRadius: BorderRadius.circular(18),
              onTap: () => onSelect(i),
              child: Center(
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 240),
                  curve: Curves.easeOutCubic,
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                  decoration: BoxDecoration(
                    color: i == selected ? AppColors.gloveTint : Colors.transparent,
                    borderRadius: BorderRadius.circular(16),
                  ),
                  child: Column(mainAxisSize: MainAxisSize.min, children: [
                    Icon(i == selected ? items[i].$2 : items[i].$1, size: 23, color: i == selected ? AppColors.glove : AppColors.muted),
                    const SizedBox(height: 3),
                    ExcludeSemantics(
                      child: Text(items[i].$3,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 11.5,
                            fontWeight: i == selected ? FontWeight.w700 : FontWeight.w500,
                            color: i == selected ? AppColors.glove : AppColors.muted,
                          )),
                    ),
                  ]),
                ),
              ),
            ),
          ),
        );
    final half = items.length ~/ 2;
    return DecoratedBox(
      decoration: const BoxDecoration(
        color: Colors.white,
        border: Border(top: BorderSide(color: AppColors.line)),
      ),
      child: SafeArea(
        top: false,
        child: SizedBox(
          height: 70,
          child: Row(children: [
            for (var i = 0; i < (onCreate == null ? items.length : half); i++) tab(i),
            if (onCreate != null) ...[
              // Not an InkWell, so the tabs keep their order for tests and screen readers
              Semantics(
                button: true,
                label: createLabel,
                child: Tooltip(
                  message: createLabel,
                  child: GestureDetector(
                    onTap: onCreate,
                    child: Container(
                      width: 56,
                      height: 56,
                      margin: const EdgeInsets.symmetric(horizontal: 6),
                      decoration: const BoxDecoration(color: AppColors.glove, shape: BoxShape.circle, boxShadow: softShadow),
                      child: const Icon(Icons.add_rounded, color: Colors.white, size: 30),
                    ),
                  ),
                ),
              ),
              for (var i = half; i < items.length; i++) tab(i),
            ],
          ]),
        ),
      ),
    );
  }
}
