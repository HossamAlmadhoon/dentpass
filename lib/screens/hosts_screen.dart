import 'package:flutter/material.dart';

import 'package:dentpass/data/areas.dart';
import 'package:dentpass/data/models.dart';
import 'package:dentpass/data/repo.dart';
import 'package:dentpass/l10n/app_localizations.dart';
import 'package:dentpass/screens/member_screen.dart';
import 'package:dentpass/theme.dart';
import 'package:dentpass/ui/widgets.dart';

void openHost(BuildContext context, Profile viewer, String id) =>
    Navigator.push(context, MaterialPageRoute(builder: (_) => MemberScreen(userId: id, viewer: viewer)));

/// A host in the list: photo, name, area, stars, how much they host, a line of bio.
class HostCard extends StatelessWidget {
  const HostCard({super.key, required this.host, required this.onTap});
  final HostSummary host;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final t = AppLocalizations.of(context);
    final h = host;
    return Material(
      color: Colors.white,
      borderRadius: BorderRadius.circular(16),
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Avatar(name: h.fullName, photoUrl: h.avatarPath == null ? null : repo.avatarUrl(h.avatarPath!), dark: false),
            const SizedBox(width: 12),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                NameWithMark(name: h.fullName, verified: true, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800)),
                const SizedBox(height: 2),
                Text(areaName(context, h.area), style: const TextStyle(fontSize: 13, color: AppColors.muted)),
                const SizedBox(height: 6),
                if (h.reviews > 0 && h.rating != null)
                  Row(children: [
                    Stars(rating: h.rating!, size: 15),
                    const SizedBox(width: 6),
                    Text('${h.rating!.toStringAsFixed(1)} (${h.reviews})',
                        style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700)),
                  ])
                else
                  Text(t.noRatingsYet, style: const TextStyle(fontSize: 13, color: AppColors.muted)),
                const SizedBox(height: 4),
                Text(t.hostStats(h.hosted, h.upcoming), style: const TextStyle(fontSize: 13, color: AppColors.body)),
                if (h.bio.isNotEmpty) ...[
                  const SizedBox(height: 6),
                  Text(h.bio, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 13.5, height: 1.4)),
                ],
              ]),
            ),
          ]),
        ),
      ),
    );
  }
}
