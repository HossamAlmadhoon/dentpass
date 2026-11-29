import 'package:flutter/material.dart';

import 'package:dentpass/data/areas.dart';
import 'package:dentpass/data/models.dart';
import 'package:dentpass/data/repo.dart';
import 'package:dentpass/l10n/app_localizations.dart';
import 'package:dentpass/screens/member_screen.dart';
import 'package:dentpass/theme.dart';
import 'package:dentpass/ui/widgets.dart';

void _openHost(BuildContext context, Profile viewer, String id) =>
    Navigator.push(context, MaterialPageRoute(builder: (_) => MemberScreen(userId: id, viewer: viewer)));

/// On Home: a row of hosts to browse, and how many people are on DentPass when an admin has switched that on.
class HostsStrip extends StatefulWidget {
  const HostsStrip({super.key, required this.profile, required this.refreshKey});
  final Profile profile;
  final int refreshKey;

  @override
  State<HostsStrip> createState() => _HostsStripState();
}

class _HostsStripState extends State<HostsStrip> {
  late Future<(List<HostSummary>, MemberCounts?)> _data = _fetch();

  Future<(List<HostSummary>, MemberCounts?)> _fetch() async {
    final hosts = await repo.hosts();
    MemberCounts? counts;
    try {
      counts = await repo.memberCounts();
    } catch (_) {}
    return (hosts, counts);
  }

  @override
  void didUpdateWidget(HostsStrip old) {
    super.didUpdateWidget(old);
    if (old.refreshKey != widget.refreshKey) _data = _fetch();
  }

  @override
  Widget build(BuildContext context) {
    final t = AppLocalizations.of(context);
    return FutureBuilder<(List<HostSummary>, MemberCounts?)>(
      future: _data,
      builder: (context, snap) {
        if (!snap.hasData) return const SizedBox.shrink();
        final (hosts, counts) = snap.data!;
        if (hosts.isEmpty) return const SizedBox.shrink();
        final shown = counts != null && counts.show;
        return Padding(
          padding: const EdgeInsets.only(bottom: 18),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 4),
              child: Row(children: [
                Expanded(child: Text(t.hostsTitle, style: const TextStyle(fontSize: 19, fontWeight: FontWeight.w800))),
                TextButton(
                  onPressed: () => Navigator.push(
                    context,
                    MaterialPageRoute(builder: (_) => HostsScreen(viewer: widget.profile)),
                  ),
                  child: Text(t.seeAll),
                ),
              ]),
            ),
            if (shown)
              Padding(
                padding: const EdgeInsets.fromLTRB(4, 0, 4, 10),
                child: Text(
                  t.communityLine(counts!.count('members'), counts.count('dentists'), counts.count('students')),
                  style: const TextStyle(color: AppColors.body),
                ),
              ),
            SizedBox(
              height: 128,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                itemCount: hosts.length.clamp(0, 10),
                separatorBuilder: (_, i) => const SizedBox(width: 10),
                itemBuilder: (context, i) {
                  final h = hosts[i];
                  return SizedBox(
                    width: 112,
                    child: Material(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(16),
                      child: InkWell(
                        borderRadius: BorderRadius.circular(16),
                        onTap: () => _openHost(context, widget.profile, h.id),
                        child: Padding(
                          padding: const EdgeInsets.all(10),
                          child: Column(children: [
                            Avatar(
                              name: h.fullName,
                              photoUrl: h.avatarPath == null ? null : repo.avatarUrl(h.avatarPath!),
                              dark: false,
                            ),
                            const SizedBox(height: 6),
                            Text(h.fullName,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                textAlign: TextAlign.center,
                                style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700)),
                            const SizedBox(height: 2),
                            if (h.reviews > 0 && h.rating != null)
                              Row(mainAxisSize: MainAxisSize.min, children: [
                                const Icon(Icons.star_rounded, size: 15, color: Stars.gold),
                                Text(' ${h.rating!.toStringAsFixed(1)}',
                                    style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700)),
                              ])
                            else
                              Text(t.newHost, style: const TextStyle(fontSize: 12.5, color: AppColors.muted)),
                          ]),
                        ),
                      ),
                    ),
                  );
                },
              ),
            ),
          ]),
        );
      },
    );
  }
}

/// All hosts: search by name or what they do, filter by area.
class HostsScreen extends StatefulWidget {
  const HostsScreen({super.key, required this.viewer});
  final Profile viewer;

  @override
  State<HostsScreen> createState() => _HostsScreenState();
}

class _HostsScreenState extends State<HostsScreen> {
  final _search = TextEditingController();
  String? _area;
  late Future<List<HostSummary>> _items = _fetch();

  Future<List<HostSummary>> _fetch() => repo.hosts(area: _area, query: _search.text);

  void _reload() => setState(() => _items = _fetch());

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final t = AppLocalizations.of(context);
    return Scaffold(
      appBar: AppBar(title: Text(t.hostsTitle, style: const TextStyle(fontWeight: FontWeight.w800))),
      body: Column(children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
          child: Row(children: [
            Expanded(
              child: TextField(
                controller: _search,
                textInputAction: TextInputAction.search,
                decoration: InputDecoration(prefixIcon: const Icon(Icons.search), hintText: t.searchHosts, isDense: true),
                onSubmitted: (_) => _reload(),
              ),
            ),
            const SizedBox(width: 8),
            SizedBox(
              width: 140,
              child: DropdownButtonFormField<String?>(
                initialValue: _area,
                isExpanded: true,
                decoration: const InputDecoration(isDense: true),
                items: [
                  DropdownMenuItem<String?>(value: null, child: Text(t.allAreas, overflow: TextOverflow.ellipsis)),
                  for (final a in areaKeys)
                    DropdownMenuItem<String?>(value: a, child: Text(areaName(context, a), overflow: TextOverflow.ellipsis)),
                ],
                onChanged: (v) {
                  _area = v;
                  _reload();
                },
              ),
            ),
          ]),
        ),
        Expanded(
          child: FutureBuilder<List<HostSummary>>(
            future: _items,
            builder: (context, snap) {
              if (snap.hasError) return ErrorView(error: snap.error!, onRetry: _reload);
              if (!snap.hasData) return const LoadingView();
              final items = snap.data!;
              if (items.isEmpty) return EmptyView(text: t.noHosts);
              return RefreshIndicator(
                onRefresh: () async => _reload(),
                child: ListView.separated(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
                  itemCount: items.length,
                  separatorBuilder: (_, i) => const SizedBox(height: 10),
                  itemBuilder: (context, i) => _HostCard(host: items[i], onTap: () => _openHost(context, widget.viewer, items[i].id)),
                ),
              );
            },
          ),
        ),
      ]),
    );
  }
}

class _HostCard extends StatelessWidget {
  const _HostCard({required this.host, required this.onTap});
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
