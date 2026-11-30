import 'package:flutter/material.dart';

import 'package:dentpass/data/models.dart';
import 'package:dentpass/data/repo.dart';
import 'package:dentpass/l10n/app_localizations.dart';
import 'package:dentpass/screens/bookings_screen.dart';
import 'package:dentpass/screens/explore_screen.dart';
import 'package:dentpass/screens/info_screens.dart';
import 'package:dentpass/screens/post_slot_screen.dart';
import 'package:dentpass/screens/profile_screen.dart';
import 'package:dentpass/screens/slot_detail_screen.dart';
import 'package:dentpass/screens/verify_gate.dart';
import 'package:dentpass/services/notifications.dart';
import 'package:dentpass/services/shared_link.dart';
import 'package:dentpass/theme.dart';
import 'package:dentpass/ui/feedback.dart';

/// The four tabs every member sees. Posting needs the verified mark.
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
    // Only dentists post, so nurses and students get three tabs
    final canPost = widget.profile.role == MemberRole.dentist;
    final visible = canPost ? const [0, 1, 2, 3] : const [0, 2, 3];
    // Explore stays in memory, so coming back to it is instant; the other tabs load fresh each time
    final explore = ExploreScreen(
      profile: widget.profile,
      onPostSlot: canPost ? () => _go(1) : null,
      onProfileChanged: widget.onProfileChanged,
    );
    final other = switch (_tab) {
      0 => const SizedBox.shrink(),
      1 => widget.profile.isVerified
          ? PostSlotScreen(key: ValueKey(_postKey), onPosted: _posted)
          : GetVerifiedScreen(profile: widget.profile, onChanged: widget.onProfileChanged),
      2 => BookingsScreen(profile: widget.profile),
      _ => ProfileScreen(profile: widget.profile, onChanged: widget.onProfileChanged),
    };

    return Scaffold(
      body: IndexedStack(index: _tab == 0 ? 0 : 1, children: [explore, other]),
      bottomNavigationBar: FloatingNav(
        selected: visible.contains(_tab) ? visible.indexOf(_tab) : 0,
        onSelect: (i) => _go(visible[i]),
        items: [
          (Icons.explore_outlined, Icons.explore, t.tabExplore),
          if (canPost) (Icons.add_circle_outline, Icons.add_circle, t.tabPost),
          (Icons.event_note_outlined, Icons.event_note, t.tabBookings),
          (Icons.person_outline, Icons.person, t.tabProfile),
        ],
      ),
    );
  }
}

/// The tab bar: a white pill floating over the page. Every tab keeps its name, and the
/// open one sits on a mint circle, so it is always clear where you are.
class FloatingNav extends StatelessWidget {
  const FloatingNav({super.key, required this.items, required this.selected, required this.onSelect});
  final List<(IconData, IconData, String)> items;
  final int selected;
  final ValueChanged<int> onSelect;

  @override
  Widget build(BuildContext context) {
    return ColoredBox(
      color: AppColors.ground,
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
          child: Container(
            height: 70,
            padding: const EdgeInsets.symmetric(horizontal: 6),
            decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(999), boxShadow: softShadow),
            child: Row(children: [
              for (var i = 0; i < items.length; i++)
                Expanded(
                  child: Semantics(
                    selected: i == selected,
                    button: true,
                    label: items[i].$3,
                    child: InkWell(
                      borderRadius: BorderRadius.circular(999),
                      onTap: () => onSelect(i),
                      child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                        AnimatedContainer(
                          duration: const Duration(milliseconds: 260),
                          curve: Curves.easeOutCubic,
                          width: i == selected ? 52 : 36,
                          height: 32,
                          decoration: BoxDecoration(
                            color: i == selected ? AppColors.glove : Colors.transparent,
                            borderRadius: BorderRadius.circular(999),
                          ),
                          child: Icon(i == selected ? items[i].$2 : items[i].$1,
                              size: 22, color: i == selected ? Colors.white : AppColors.body),
                        ),
                        const SizedBox(height: 3),
                        ExcludeSemantics(
                          child: Text(items[i].$3,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 11.5,
                                fontWeight: i == selected ? FontWeight.w800 : FontWeight.w600,
                                color: i == selected ? AppColors.glove : AppColors.body,
                              )),
                        ),
                      ]),
                    ),
                  ),
                ),
            ]),
          ),
        ),
      ),
    );
  }
}
