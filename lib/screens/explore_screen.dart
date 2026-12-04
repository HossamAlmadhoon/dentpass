import 'package:flutter/material.dart';
import 'package:latlong2/latlong.dart';

import 'package:dentpass/data/areas.dart';
import 'package:dentpass/data/models.dart';
import 'package:dentpass/data/repo.dart';
import 'package:dentpass/l10n/app_localizations.dart';
import 'package:dentpass/screens/home_header.dart';
import 'package:dentpass/screens/hosts_screen.dart';
import 'package:dentpass/screens/notifications_screen.dart';
import 'package:dentpass/screens/slot_detail_screen.dart';
import 'package:dentpass/screens/verify_gate.dart';
import 'package:dentpass/services/location.dart';
import 'package:dentpass/theme.dart';
import 'package:dentpass/ui/feedback.dart';
import 'package:dentpass/ui/format.dart';
import 'package:dentpass/ui/maps.dart';
import 'package:dentpass/ui/widgets.dart';

enum _Filter { all, learn, rent, cover }

enum _When { any, week, weekend, day }

List<SlotKind>? _kindsFor(_Filter f) => switch (f) {
      _Filter.all => null,
      _Filter.learn => const [SlotKind.observe, SlotKind.course],
      _Filter.rent => const [SlotKind.rent],
      _Filter.cover => const [SlotKind.cover],
    };

/// The coming Friday and Saturday (the weekend in Egypt), or this one if it has started.
(DateTime, DateTime) _weekend(DateTime now) {
  final today = DateTime(now.year, now.month, now.day);
  final start = now.weekday == DateTime.saturday
      ? today.subtract(const Duration(days: 1))
      : today.add(Duration(days: (DateTime.friday - now.weekday) % 7));
  return (start, start.add(const Duration(days: 2)));
}

class ExploreScreen extends StatefulWidget {
  const ExploreScreen({super.key, required this.profile, this.onPostSlot, this.onProfileChanged});
  final Profile profile;

  /// Null for nurses and students, who don't post.
  final VoidCallback? onPostSlot;

  /// Reloads the member's profile, for example after sending papers.
  final VoidCallback? onProfileChanged;

  @override
  State<ExploreScreen> createState() => _ExploreScreenState();
}

class _ExploreScreenState extends State<ExploreScreen> {
  final _search = TextEditingController();
  _Filter _filter = _Filter.all;
  _When _when = _When.any;
  DateTime? _day;
  String? _area;

  /// Quick area pick from the chips over the list (on top of the filters sheet's area).
  String? _areaChip;
  bool _showMap = false;

  /// Showing hosts instead of slots.
  bool _hostsMode = false;
  Future<List<HostSummary>>? _hosts;
  MemberCounts? _counts;
  bool _nearMe = false;
  LatLng? _me;
  late Future<List<Slot>> _slots;
  int _unread = 0;
  int _refreshKey = 0;

  @override
  void initState() {
    super.initState();
    _fetch();
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  (DateTime?, DateTime?) _range() {
    final now = DateTime.now();
    return switch (_when) {
      _When.any => (null, null),
      _When.week => (now, now.add(const Duration(days: 7))),
      _When.weekend => _weekend(now),
      _When.day => _day == null ? (null, null) : (_day!, _day!.add(const Duration(days: 1))),
    };
  }

  void _fetch() {
    final (from, to) = _range();
    _slots = repo.feed(kinds: _kindsFor(_filter), area: _area, query: _search.text, from: from, to: to);
    // Hosts: the whole list in hosts mode, or the ones matching a search above the slots
    final searching = _search.text.trim().isNotEmpty;
    _hosts = _hostsMode || searching ? repo.hosts(area: _area, query: _search.text) : null;
    repo.unreadCount().then((n) {
      if (mounted) setState(() => _unread = n);
    }).catchError((_) {});
  }

  void _load() => setState(() {
        _refreshKey++;
        _fetch();
      });

  Future<void> _saveAlert() async {
    final t = AppLocalizations.of(context);
    try {
      await repo.addAlert(kinds: _kindsFor(_filter), area: _area);
      if (mounted) showMessage(context, t.alertSaved);
    } catch (e) {
      if (mounted) showMessage(context, errorText(context, e));
    }
  }

  Future<void> _chooseDay() async {
    final now = DateTime.now();
    final d = await showDatePicker(
      context: context,
      initialDate: _day ?? now,
      firstDate: DateTime(now.year, now.month, now.day),
      lastDate: now.add(const Duration(days: 365)),
    );
    if (d == null) return;
    _day = d;
    _when = _When.day;
    _load();
  }

  Future<void> _toggleNearMe() async {
    if (_nearMe) {
      setState(() => _nearMe = false);
      return;
    }
    final here = await currentLocation();
    if (!mounted) return;
    if (here == null) {
      showMessage(context, AppLocalizations.of(context).locationDenied);
      return;
    }
    setState(() {
      _me = here;
      _nearMe = true;
    });
  }

  double? _distance(Slot s) =>
      (_nearMe && _me != null && s.hasLocation) ? distanceKm(_me!, LatLng(s.lat!, s.lng!)) : null;

  List<Slot> _sorted(List<Slot> slots) {
    if (!_nearMe || _me == null) return slots;
    final list = [...slots];
    list.sort((a, b) => (_distance(a) ?? double.infinity).compareTo(_distance(b) ?? double.infinity));
    return list;
  }

  Future<void> _openSlot(Slot s) async {
    await Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => SlotDetailScreen(slotId: s.id, profile: widget.profile)),
    );
    if (mounted) _load();
  }

  Future<void> _openNotifications() async {
    await Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => NotificationsScreen(profile: widget.profile)),
    );
    if (mounted) _load();
  }

  void _showPinned(Slot s) {
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
          child: SlotCard(
            compact: true,
            slot: s,
            distanceKm: _distance(s),
            onTap: () {
              Navigator.pop(ctx);
              _openSlot(s);
            },
          ),
        ),
      ),
    );
  }

  /// How many filters are on besides the type: place, time, near me.
  int get _extraFilters => (_nearMe ? 1 : 0) + (_when != _When.any ? 1 : 0) + (_area != null ? 1 : 0);

  void _clearFilters() {
    _nearMe = false;
    _when = _When.any;
    _day = null;
    _area = null;
    _load();
  }

  /// Time, area and "near me" live in a sheet, so the slots stay on the first screen.
  Future<void> _openFilters() async {
    final t = AppLocalizations.of(context);
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheet) {
          void change(VoidCallback f) {
            f();
            setSheet(() {});
            _load();
          }

          Widget whenChip(String label, _When w, {VoidCallback? onTap, IconData? icon}) => ChoiceChip(
                avatar: icon == null ? null : Icon(icon, size: 18),
                label: Text(label),
                selected: _when == w,
                showCheckmark: false,
                onSelected: (_) => onTap != null ? onTap() : change(() => _when = w),
              );

          return SafeArea(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
              child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
                Row(children: [
                  Expanded(child: Text(t.filters, style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w800))),
                  if (_extraFilters > 0)
                    TextButton(onPressed: () => change(_clearFilters), child: Text(t.clearFilters)),
                ]),
                const SizedBox(height: 12),
                SectionTitle(t.when),
                Wrap(spacing: 8, runSpacing: 8, children: [
                  whenChip(t.anyTime, _When.any),
                  whenChip(t.thisWeek, _When.week),
                  whenChip(t.weekend, _When.weekend),
                  whenChip(
                    _when == _When.day && _day != null ? fullDate(context, _day!) : t.pickDate,
                    _When.day,
                    icon: Icons.calendar_today_outlined,
                    onTap: () async {
                      await _chooseDay();
                      setSheet(() {});
                    },
                  ),
                ]),
                const SizedBox(height: 18),
                DropdownButtonFormField<String?>(
                  initialValue: _area,
                  decoration: InputDecoration(prefixIcon: const Icon(Icons.place_outlined), labelText: t.area),
                  items: [
                    DropdownMenuItem<String?>(value: null, child: Text(t.allAreas)),
                    for (final a in areaKeys) DropdownMenuItem<String?>(value: a, child: Text(areaName(context, a))),
                  ],
                  onChanged: (v) => change(() => _area = v),
                ),
                const SizedBox(height: 8),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  secondary: const Icon(Icons.near_me_outlined),
                  title: Text(t.nearMe, style: const TextStyle(fontWeight: FontWeight.w700)),
                  subtitle: Text(t.nearMeHint),
                  value: _nearMe,
                  onChanged: (_) async {
                    await _toggleNearMe();
                    setSheet(() {});
                  },
                ),
                const SizedBox(height: 8),
                OutlinedButton.icon(
                  onPressed: () {
                    Navigator.pop(ctx);
                    _saveAlert();
                  },
                  icon: const Icon(Icons.notification_add_outlined),
                  label: Text(t.alertMeForThis),
                ),
                const SizedBox(height: 10),
                FilledButton(onPressed: () => Navigator.pop(ctx), child: Text(t.showResults)),
              ]),
            ),
          );
        },
      ),
    );
  }

  Widget _filters(AppLocalizations t) {
    final labels = {
      _Filter.all: t.filterAll,
      _Filter.learn: t.filterLearn,
      _Filter.rent: t.filterRent,
      _Filter.cover: t.filterCover,
    };
    Widget square({required IconData icon, required String tooltip, required VoidCallback onTap, int badge = 0, bool dark = false}) =>
        Padding(
          padding: const EdgeInsetsDirectional.only(start: 8),
          child: RoundButton(icon: icon, tooltip: tooltip, onTap: onTap, badge: badge, dark: dark),
        );

    if (_hostsMode) {
      return Row(children: [
        Expanded(
          child: TextField(
            controller: _search,
            textInputAction: TextInputAction.search,
            decoration: InputDecoration(prefixIcon: const Icon(Icons.search), hintText: t.searchHosts, isDense: true),
            onSubmitted: (_) => _load(),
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
              _load();
            },
          ),
        ),
      ]);
    }
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Row(children: [
        Expanded(
          child: TextField(
            controller: _search,
            textInputAction: TextInputAction.search,
            decoration: InputDecoration(
              prefixIcon: const Icon(Icons.search_rounded),
              hintText: t.searchShort,
              border: const OutlineInputBorder(borderSide: BorderSide.none, borderRadius: BorderRadius.all(Radius.circular(999))),
              enabledBorder: const OutlineInputBorder(borderSide: BorderSide.none, borderRadius: BorderRadius.all(Radius.circular(999))),
              focusedBorder: const OutlineInputBorder(borderSide: BorderSide(color: AppColors.ink, width: 2), borderRadius: BorderRadius.all(Radius.circular(999))),
              suffixIcon: _search.text.isEmpty
                  ? null
                  : IconButton(
                      tooltip: t.cancel,
                      icon: const Icon(Icons.close),
                      onPressed: () {
                        _search.clear();
                        _load();
                      },
                    ),
            ),
            onChanged: (_) => setState(() {}),
            onSubmitted: (_) => _load(),
          ),
        ),
        square(icon: Icons.tune_rounded, tooltip: t.filters, onTap: _openFilters, badge: _extraFilters, dark: true),
        square(
          icon: _showMap ? Icons.view_list_outlined : Icons.map_outlined,
          tooltip: _showMap ? t.showList : t.showMap,
          onTap: () => setState(() => _showMap = !_showMap),
        ),
      ]),
      const SizedBox(height: 14),
      SizedBox(
        height: 46,
        child: ListView(scrollDirection: Axis.horizontal, clipBehavior: Clip.none, children: [
          for (final f in _Filter.values)
            // Students don't rent chairs or cover shifts; nurses don't rent chairs
            if (!(f == _Filter.rent && widget.profile.role != MemberRole.dentist) &&
                !(f == _Filter.cover && widget.profile.role == MemberRole.student))
            Padding(
              padding: const EdgeInsetsDirectional.only(end: 8),
              child: ChoiceChip(
                label: Text(labels[f]!),
                selected: _filter == f,
                showCheckmark: false,
                elevation: _filter == f ? 0 : 1,
                shadowColor: const Color(0x220F1419),
                onSelected: (_) {
                  _filter = f;
                  _load();
                },
              ),
            ),
        ]),
      ),
    ]);
  }

  @override
  Widget build(BuildContext context) {
    final t = AppLocalizations.of(context);

    final top = Padding(
      padding: const EdgeInsets.only(top: 12),
      child: Row(children: [
        Avatar(name: widget.profile.fullName, photoUrl: widget.profile.avatarPath == null ? null : repo.avatarUrl(widget.profile.avatarPath!), radius: 24),
        const SizedBox(width: 12),
        Expanded(
          child: Text(t.hello(firstName(widget.profile.fullName)),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: AppColors.body)),
        ),
        RoundButton(
          icon: _showMap ? Icons.view_agenda_outlined : Icons.map_outlined,
          tooltip: _showMap ? t.showList : t.showMap,
          onTap: () => setState(() => _showMap = !_showMap),
        ),
        const SizedBox(width: 10),
        RoundButton(icon: Icons.notifications_none_rounded, tooltip: t.notifications, onTap: _openNotifications, dot: _unread > 0),
      ]),
    );

    return Scaffold(
      body: FutureBuilder<List<Slot>>(
        future: _slots,
        builder: (context, snap) {
          final all = snap.hasData ? _sorted(snap.data!) : const <Slot>[];
          // Area chips with counts, busiest first
          final areaCounts = <String, int>{};
          for (final x in all) {
            areaCounts[x.area] = (areaCounts[x.area] ?? 0) + 1;
          }
          final areaKeys = areaCounts.keys.toList()..sort((a, b) => areaCounts[b]!.compareTo(areaCounts[a]!));
          final chip = areaCounts.containsKey(_areaChip) ? _areaChip : null;
          final slots = chip == null ? all : all.where((x) => x.area == chip).toList();

          if (_showMap) {
            return SafeArea(child: Column(children: [
              Padding(padding: const EdgeInsets.symmetric(horizontal: 20), child: top),
              Padding(padding: const EdgeInsets.fromLTRB(20, 14, 20, 10), child: _filters(t)),
              Expanded(
                child: snap.hasError
                    ? ErrorView(error: snap.error!, onRetry: _load)
                    : !snap.hasData
                        ? const LoadingView()
                        : Stack(children: [
                            SlotsMap(slots: slots, me: _nearMe ? _me : null, onSelect: _showPinned),
                            if (!slots.any((s) => s.hasLocation))
                              Positioned(
                                left: 16,
                                right: 16,
                                top: 12,
                                child: Material(
                                  color: Colors.white,
                                  borderRadius: BorderRadius.circular(12),
                                  child: Padding(
                                    padding: const EdgeInsets.all(12),
                                    child: Text(t.noPinsHere, textAlign: TextAlign.center),
                                  ),
                                ),
                              ),
                          ]),
              ),
            ]));
          }

          return SafeArea(child: RefreshIndicator(
            onRefresh: () async => _load(),
            child: ListView(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 28),
              children: [
                top,
                const SizedBox(height: 18),
                Text(t.exploreHeadline,
                    style: const TextStyle(fontSize: 28, height: 1.4, fontWeight: FontWeight.w600)),
                const SizedBox(height: 18),
                _filters(t),
                const SizedBox(height: 18),
                HomeHeader(profile: widget.profile, refreshKey: _refreshKey),
                VerifyBanner(profile: widget.profile, onChanged: widget.onProfileChanged ?? () {}),
                const SizedBox(height: 8),
                // Slots or hosts: same place, one tap apart
                SegmentedButton<bool>(
                  style: SegmentedButton.styleFrom(visualDensity: VisualDensity.compact),
                  showSelectedIcon: false,
                  segments: [
                    ButtonSegment(value: false, icon: const Icon(Icons.event_seat_outlined), label: Text(t.slotsTitle)),
                    ButtonSegment(value: true, icon: const Icon(Icons.groups_outlined), label: Text(t.hostsTitle)),
                  ],
                  selected: {_hostsMode},
                  onSelectionChanged: (v) {
                    _hostsMode = v.first;
                    // The member count is only needed here, so it loads the first time Hosts opens
                    if (_hostsMode && _counts == null) {
                      repo.memberCounts().then((c) {
                        if (mounted) setState(() => _counts = c);
                      }).catchError((_) {});
                    }
                    _load();
                  },
                ),
                const SizedBox(height: 18),
                if (_hostsMode) ...[
                  if (_counts != null && _counts!.show)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(4, 0, 4, 12),
                      child: Text(
                        t.communityLine(_counts!.count('members'), _counts!.count('dentists'), _counts!.count('students')),
                        style: const TextStyle(color: AppColors.body, fontWeight: FontWeight.w600),
                      ),
                    ),
                  _HostResults(future: _hosts, viewer: widget.profile),
                ] else if (snap.hasError)
                  ErrorView(error: snap.error!, onRetry: _load)
                else if (!snap.hasData)
                  const SkeletonList()
                else if (slots.isEmpty)
                  EmptyView(
                    text: widget.onPostSlot == null ? t.emptyFeedBooker : t.emptyFeed,
                    actionLabel: widget.onPostSlot == null ? null : t.emptyFeedAction,
                    onAction: widget.onPostSlot,
                  )
                else ...[
                  if (_area == null && areaKeys.length > 1)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 14),
                      child: SizedBox(
                        height: 40,
                        child: ListView(scrollDirection: Axis.horizontal, clipBehavior: Clip.none, children: [
                          for (final a in [null, ...areaKeys])
                            Padding(
                              padding: const EdgeInsetsDirectional.only(end: 8),
                              child: ChoiceChip(
                                visualDensity: VisualDensity.compact,
                                label: Text(a == null ? '${t.allAreas}  ${all.length}' : '${areaName(context, a)}  ${areaCounts[a]}'),
                                selected: chip == a,
                                showCheckmark: false,
                                onSelected: (_) => setState(() => _areaChip = a),
                              ),
                            ),
                        ]),
                      ),
                    ),
                  // Searching a name: matching hosts first
                  if (_search.text.trim().isNotEmpty)
                    _HostResults(future: _hosts, viewer: widget.profile, limit: 3, heading: t.hostsTitle, quietWhenEmpty: true),
                  for (final (i, s) in slots.indexed)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 18),
                      child: Appear(index: i, child: SlotCard(slot: s, distanceKm: _distance(s), onTap: () => _openSlot(s))),
                    ),
                ],
              ],
            ),
          ));
        },
      ),
    );
  }
}

/// Hosts from a search or the hosts list. With [limit], shows only the first few under a heading.
class _HostResults extends StatelessWidget {
  const _HostResults({required this.future, required this.viewer, this.limit, this.heading, this.quietWhenEmpty = false});
  final Future<List<HostSummary>>? future;
  final Profile viewer;
  final int? limit;
  final String? heading;
  final bool quietWhenEmpty;

  @override
  Widget build(BuildContext context) {
    final t = AppLocalizations.of(context);
    if (future == null) return const SizedBox.shrink();
    return FutureBuilder<List<HostSummary>>(
      future: future,
      builder: (context, snap) {
        if (snap.hasError) return quietWhenEmpty ? const SizedBox.shrink() : ErrorView(error: snap.error!, onRetry: () {});
        if (!snap.hasData) return quietWhenEmpty ? const SizedBox.shrink() : const SkeletonList();
        final hosts = limit == null ? snap.data! : snap.data!.take(limit!).toList();
        if (hosts.isEmpty) return quietWhenEmpty ? const SizedBox.shrink() : EmptyView(text: t.noHosts);
        return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          if (heading != null) ListHeading(heading!),
          for (final h in hosts)
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: HostCard(host: h, onTap: () => openHost(context, viewer, h.id)),
            ),
          if (heading != null) ListHeading(t.slotsTitle),
        ]);
      },
    );
  }
}
