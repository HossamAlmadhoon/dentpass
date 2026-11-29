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
      bottomNavigationBar: NavigationBar(
        selectedIndex: visible.contains(_tab) ? visible.indexOf(_tab) : 0,
        onDestinationSelected: (i) => _go(visible[i]),
        destinations: [
          NavigationDestination(icon: const Icon(Icons.home_outlined), selectedIcon: const Icon(Icons.home), label: t.tabExplore),
          if (canPost)
            NavigationDestination(icon: const Icon(Icons.add_box_outlined), selectedIcon: const Icon(Icons.add_box), label: t.tabPost),
          NavigationDestination(icon: const Icon(Icons.event_note_outlined), selectedIcon: const Icon(Icons.event_note), label: t.tabBookings),
          NavigationDestination(icon: const Icon(Icons.person_outline), selectedIcon: const Icon(Icons.person), label: t.tabProfile),
        ],
      ),
    );
  }
}
