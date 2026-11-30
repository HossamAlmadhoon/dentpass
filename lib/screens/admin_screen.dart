import 'package:flutter/material.dart';

import 'package:dentpass/data/areas.dart';
import 'package:dentpass/data/models.dart';
import 'package:dentpass/data/repo.dart';
import 'package:dentpass/screens/fees_screen.dart';
import 'package:dentpass/screens/info_screens.dart';
import 'package:dentpass/screens/member_screen.dart';
import 'package:dentpass/l10n/app_localizations.dart';
import 'package:dentpass/theme.dart';
import 'package:dentpass/ui/format.dart';
import 'package:dentpass/ui/kinds.dart';
import 'package:dentpass/ui/widgets.dart';

/// Admin area: new members to check, all members, all upcoming slots, and the numbers.
class AdminScreen extends StatelessWidget {
  const AdminScreen({super.key, this.initialTab = 0});

  /// 0 waiting, 1 members, 2 slots, 3 overview, 4 reports, 5 settings
  final int initialTab;

  @override
  Widget build(BuildContext context) {
    final t = AppLocalizations.of(context);
    return DefaultTabController(
      length: 8,
      initialIndex: initialTab,
      child: Scaffold(
        appBar: AppBar(
          title: Text(t.reviewMembers, style: const TextStyle(fontWeight: FontWeight.w800)),
          bottom: TabBar(
            isScrollable: true,
            tabAlignment: TabAlignment.start,
            tabs: [
              Tab(text: t.adminWaiting),
              Tab(text: t.adminMembers),
              Tab(text: t.adminSlots),
              Tab(text: t.adminOverview),
              Tab(text: t.adminReports),
              Tab(text: t.adminSettings),
              Tab(text: t.adminFees),
              Tab(text: t.adminMoney),
            ],
          ),
        ),
        body: const TabBarView(children: [_Waiting(), _Members(), _Slots(), _Overview(), _Reports(), _Settings(), _Fees(), _Money()]),
      ),
    );
  }
}

/// Owns its text field, so the field is cleaned up only after the dialog has closed.
class _ReasonDialog extends StatefulWidget {
  const _ReasonDialog({required this.title});
  final String title;

  @override
  State<_ReasonDialog> createState() => _ReasonDialogState();
}

class _ReasonDialogState extends State<_ReasonDialog> {
  final _controller = TextEditingController();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final t = AppLocalizations.of(context);
    return AlertDialog(
      title: Text(widget.title),
      content: TextField(controller: _controller, autofocus: true, maxLength: 300, maxLines: 3),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: Text(t.cancel)),
        FilledButton(
          style: FilledButton.styleFrom(minimumSize: const Size(0, 44)),
          onPressed: () => Navigator.pop(context, _controller.text.trim()),
          child: Text(t.send),
        ),
      ],
    );
  }
}

Future<String?> _askReason(BuildContext context, String title) =>
    showDialog<String>(context: context, builder: (_) => _ReasonDialog(title: title));

String _memberLine(BuildContext context, Profile p) {
  final t = AppLocalizations.of(context);
  return [roleName(t, p.role), areaName(context, p.area)].where((s) => s.isNotEmpty).join(' · ');
}

// ------------------------------------------------------------------ waiting
class _Waiting extends StatefulWidget {
  const _Waiting();

  @override
  State<_Waiting> createState() => _WaitingState();
}

class _WaitingState extends State<_Waiting> {
  late Future<List<Profile>> _items = repo.pendingMembers();

  void _reload() => setState(() => _items = repo.pendingMembers());

  Future<void> _decide(Profile p, bool approve) async {
    String? reason;
    if (!approve) {
      reason = await _askReason(context, AppLocalizations.of(context).rejectReason);
      if (reason == null) return;
    }
    try {
      await repo.setVerification(p.id, approve, reason: reason);
      _reload();
    } catch (e) {
      if (mounted) showMessage(context, errorText(context, e));
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = AppLocalizations.of(context);
    return FutureBuilder<List<Profile>>(
      future: _items,
      builder: (context, snap) {
        if (snap.hasError) return ErrorView(error: snap.error!, onRetry: _reload);
        if (!snap.hasData) return const LoadingView();
        final items = snap.data!;
        return RefreshIndicator(
          onRefresh: () async => _reload(),
          child: ListView(
            padding: const EdgeInsets.all(16),
            children: [
              if (items.isEmpty) EmptyView(text: t.noPending),
              for (final p in items)
                Card(
                  color: Colors.white,
                  elevation: 0,
                  margin: const EdgeInsets.only(bottom: 14),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(p.fullName, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
                      const SizedBox(height: 4),
                      Text(_memberLine(context, p), style: const TextStyle(color: AppColors.muted)),
                      if (p.syndicateNo != null) Text('${p.role == MemberRole.student ? t.university : t.syndicateNo}: ${p.syndicateNo}'),
                      if (p.phone != null) Text('${t.phone}: ${p.phone}', textDirection: TextDirection.ltr),
                      const SizedBox(height: 12),
                      Row(children: [
                        if (p.cardPath != null) Expanded(child: _DocImage(label: p.role == MemberRole.student ? t.studentCard : t.syndicateCard, path: p.cardPath!)),
                        if (p.cardPath != null) const SizedBox(width: 10),
                        if (p.idPath != null) Expanded(child: _DocImage(label: t.nationalId, path: p.idPath!)),
                      ]),
                      const SizedBox(height: 14),
                      Row(children: [
                        Expanded(child: FilledButton(onPressed: () => _decide(p, true), child: Text(t.approve))),
                        const SizedBox(width: 10),
                        Expanded(child: OutlinedButton(onPressed: () => _decide(p, false), child: Text(t.reject))),
                      ]),
                    ]),
                  ),
                ),
            ],
          ),
        );
      },
    );
  }
}

class _DocImage extends StatelessWidget {
  const _DocImage({required this.label, required this.path});
  final String label;
  final String path;

  @override
  Widget build(BuildContext context) {
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text(label, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
      const SizedBox(height: 6),
      ClipRRect(
        borderRadius: BorderRadius.circular(10),
        child: AspectRatio(
          aspectRatio: 1.5,
          child: FutureBuilder<String>(
            future: repo.verificationFileUrl(path),
            builder: (context, snap) {
              if (!snap.hasData) return Container(color: AppColors.track);
              return InkWell(
                onTap: () => showDialog(
                  context: context,
                  builder: (_) => Dialog(child: InteractiveViewer(child: Image.network(snap.data!))),
                ),
                child: Image.network(snap.data!, fit: BoxFit.cover),
              );
            },
          ),
        ),
      ),
    ]);
  }
}

// ------------------------------------------------------------------ members
class _Members extends StatefulWidget {
  const _Members();

  @override
  State<_Members> createState() => _MembersState();
}

class _MembersState extends State<_Members> {
  final _search = TextEditingController();
  VerificationStatus? _status;
  MemberRole? _role;
  late Future<List<AdminMember>> _items = _fetch();

  Future<List<AdminMember>> _fetch() => repo.adminMembers(status: _status, role: _role, query: _search.text);

  void _reload() => setState(() => _items = _fetch());

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  Future<void> _toggle(Profile p) async {
    final t = AppLocalizations.of(context);
    final suspend = p.status != VerificationStatus.suspended;
    String? reason;
    if (suspend) {
      reason = await _askReason(context, t.suspendReason);
      if (reason == null) return;
    }
    try {
      await repo.setMemberStatus(p.id, suspend: suspend, reason: reason);
      _reload();
    } catch (e) {
      if (mounted) showMessage(context, errorText(context, e));
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = AppLocalizations.of(context);
    final filters = <VerificationStatus?, String>{
      null: t.allStatuses,
      VerificationStatus.approved: t.statusApproved,
      VerificationStatus.unverified: t.statusNotVerified,
      VerificationStatus.suspended: t.statusSuspended,
      VerificationStatus.rejected: t.statusRejected,
    };
    return Column(children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
        child: TextField(
          controller: _search,
          textInputAction: TextInputAction.search,
          decoration: InputDecoration(prefixIcon: const Icon(Icons.search), hintText: t.searchMembers, isDense: true),
          onSubmitted: (_) => _reload(),
        ),
      ),
      SizedBox(
        height: 44,
        child: ListView(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.symmetric(horizontal: 16),
          children: [
            for (final e in filters.entries)
              Padding(
                padding: const EdgeInsetsDirectional.only(end: 8),
                child: ChoiceChip(
                  label: Text(e.value),
                  selected: _status == e.key,
                  onSelected: (_) {
                    _status = e.key;
                    _reload();
                  },
                ),
              ),
          ],
        ),
      ),
      SizedBox(
        height: 44,
        child: ListView(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.symmetric(horizontal: 16),
          children: [
            for (final r in <MemberRole?>[null, ...MemberRole.values])
              Padding(
                padding: const EdgeInsetsDirectional.only(end: 8),
                child: ChoiceChip(
                  label: Text(r == null ? t.allGroups : rolePlural(t, r)),
                  selected: _role == r,
                  onSelected: (_) {
                    _role = r;
                    _reload();
                  },
                ),
              ),
          ],
        ),
      ),
      Expanded(
        child: FutureBuilder<List<AdminMember>>(
          future: _items,
          builder: (context, snap) {
            if (snap.hasError) return ErrorView(error: snap.error!, onRetry: _reload);
            if (!snap.hasData) return const LoadingView();
            final items = snap.data!;
            if (items.isEmpty) return EmptyView(text: t.noMembers);
            final header = Padding(
              padding: const EdgeInsets.fromLTRB(4, 4, 4, 0),
              child: Text(t.membersShown(items.length), style: const TextStyle(color: AppColors.muted, fontWeight: FontWeight.w600)),
            );
            return RefreshIndicator(
              onRefresh: () async => _reload(),
              child: ListView.separated(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
                itemCount: items.length + 1,
                separatorBuilder: (_, i) => i == 0 ? const SizedBox.shrink() : const Divider(),
                itemBuilder: (context, i) {
                  if (i == 0) return header;
                  final m = items[i - 1];
                  final p = m.profile;
                  final canToggle = !p.isAdmin;
                  return InkWell(
                    onTap: () async {
                      final me = await repo.myProfile();
                      if (context.mounted) {
                        await Navigator.push(
                          context,
                          MaterialPageRoute(builder: (_) => MemberScreen(userId: p.id, viewer: me)),
                        );
                      }
                    },
                    child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 10),
                    child: Row(children: [
                      Avatar(name: p.fullName, photoUrl: p.avatarPath == null ? null : repo.avatarUrl(p.avatarPath!), dark: false),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          NameWithMark(name: p.fullName, verified: p.isVerified, style: const TextStyle(fontWeight: FontWeight.w700)),
                          Text(_memberLine(context, p), style: const TextStyle(fontSize: 13, color: AppColors.muted)),
                          if (p.phone != null)
                            Text(p.phone!, textDirection: TextDirection.ltr, style: const TextStyle(fontSize: 13, color: AppColors.muted)),
                          if ((p.rejectionReason ?? '').isNotEmpty)
                            Text(p.rejectionReason!, style: const TextStyle(fontSize: 13, color: AppColors.danger)),
                          const SizedBox(height: 4),
                          Text(
                            t.memberActivity(fullDate(context, m.joined), m.posts, m.bookings),
                            style: const TextStyle(fontSize: 12.5, color: AppColors.body),
                          ),
                          Row(children: [
                            if (m.reviews > 0 && m.rating != null) ...[
                              const Icon(Icons.star_rounded, size: 15, color: Stars.gold),
                              Text(' ${m.rating!.toStringAsFixed(1)} (${m.reviews})',
                                  style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700)),
                              const SizedBox(width: 10),
                            ],
                            if (m.paused) ...[
                              Text(t.pausedLabel, style: const TextStyle(fontSize: 12.5, color: AppColors.danger, fontWeight: FontWeight.w800)),
                              TextButton(
                                onPressed: () async {
                                  if (!await confirmAction(context, title: t.liftPauseQuestion(p.fullName), action: t.liftPause)) return;
                                  try {
                                    await repo.adminClearStrikes(p.id);
                                    _reload();
                                  } catch (e) {
                                    if (context.mounted) showMessage(context, errorText(context, e));
                                  }
                                },
                                child: Text(t.liftPause),
                              ),
                            ] else if (m.strikes > 0)
                              Text('${t.lateCancelsLine(m.strikes)}  ', style: const TextStyle(fontSize: 12.5, color: AppColors.amber, fontWeight: FontWeight.w700)),
                            TextButton(
                              style: TextButton.styleFrom(
                                  minimumSize: const Size(0, 32), padding: const EdgeInsets.symmetric(horizontal: 8)),
                              onPressed: () async {
                                if (!await confirmAction(context,
                                    title: m.isTester ? t.testerOffQuestion(p.fullName) : t.testerOnQuestion(p.fullName),
                                    body: m.isTester ? null : t.testerOnBody,
                                    action: m.isTester ? t.testerOff : t.testerOn)) {
                                  return;
                                }
                                try {
                                  await repo.adminSetTester(p.id, !m.isTester);
                                  _reload();
                                } catch (e) {
                                  if (context.mounted) showMessage(context, errorText(context, e));
                                }
                              },
                              child: Text(m.isTester ? t.testerBadge : t.testerOn,
                                  style: TextStyle(fontSize: 12.5, color: m.isTester ? AppColors.blue : AppColors.muted)),
                            ),
                            if (m.reports > 0)
                              Text(t.reportsCount(m.reports),
                                  style: const TextStyle(fontSize: 12.5, color: AppColors.danger, fontWeight: FontWeight.w700)),
                          ]),
                        ]),
                      ),
                      if (canToggle)
                        OutlinedButton(
                          style: OutlinedButton.styleFrom(minimumSize: const Size(0, 40)),
                          onPressed: () => _toggle(p),
                          child: Text(p.status == VerificationStatus.suspended ? t.reinstate : t.suspend),
                        ),
                    ]),
                  ),
                  );
                },
              ),
            );
          },
        ),
      ),
    ]);
  }
}

// ------------------------------------------------------------------ slots
class _Slots extends StatefulWidget {
  const _Slots();

  @override
  State<_Slots> createState() => _SlotsState();
}

class _SlotsState extends State<_Slots> {
  late Future<List<Slot>> _items = repo.adminSlots();

  void _reload() => setState(() => _items = repo.adminSlots());

  Future<void> _remove(Slot s) async {
    final t = AppLocalizations.of(context);
    if (!await confirmAction(context, title: t.removeSlot, body: t.deleteSlotConfirm, action: t.delete, danger: true)) {
      return;
    }
    try {
      await repo.deleteSlot(s.id);
      _reload();
    } catch (e) {
      if (mounted) showMessage(context, errorText(context, e));
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = AppLocalizations.of(context);
    return FutureBuilder<List<Slot>>(
      future: _items,
      builder: (context, snap) {
        if (snap.hasError) return ErrorView(error: snap.error!, onRetry: _reload);
        if (!snap.hasData) return const LoadingView();
        final items = snap.data!;
        return RefreshIndicator(
          onRefresh: () async => _reload(),
          child: ListView(
            padding: const EdgeInsets.all(16),
            children: [
              if (items.isEmpty) EmptyView(text: t.noOpenSlots),
              for (final s in items)
                Padding(
                  padding: const EdgeInsets.only(bottom: 12),
                  child: SlotCard(
                    compact: true,
                    slot: s,
                    onTap: () {},
                    trailing: Align(
                      alignment: AlignmentDirectional.centerStart,
                      child: TextButton.icon(
                        style: TextButton.styleFrom(
                          foregroundColor: AppColors.danger,
                          padding: EdgeInsets.zero,
                          minimumSize: const Size(0, 36),
                        ),
                        onPressed: () => _remove(s),
                        icon: const Icon(Icons.delete_outline, size: 18),
                        label: Text(t.removeSlot),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        );
      },
    );
  }
}

// ------------------------------------------------------------------ overview
class _Overview extends StatefulWidget {
  const _Overview();

  @override
  State<_Overview> createState() => _OverviewState();
}

class _OverviewState extends State<_Overview> {
  late Future<AdminOverview> _data = repo.adminOverview();

  void _reload() => setState(() => _data = repo.adminOverview());

  @override
  Widget build(BuildContext context) {
    final t = AppLocalizations.of(context);
    return FutureBuilder<AdminOverview>(
      future: _data,
      builder: (context, snap) {
        if (snap.hasError) return ErrorView(error: snap.error!, onRetry: _reload);
        if (!snap.hasData) return const LoadingView();
        final o = snap.data!;
        final rows = [
          (t.ovAllMembers, o.count('all_members')),
          (t.groupDentists, o.count('dentists')),
          (t.groupNurses, o.count('nurses')),
          (t.groupStudents, o.count('students')),
          (t.ovNewThisWeek, o.count('new_7d')),
          (t.ovHosts, o.count('hosts')),
          (t.ovMembers, o.count('members')),
          (t.statusNotVerified, o.count('unverified')),
          (t.ovWaiting, o.count('waiting')),
          (t.statusSuspended, o.count('suspended')),
          (t.ovOpenSlots, o.count('open_slots')),
          (t.ovBookings, o.count('bookings_30d')),
          (t.ovAccepted, o.count('accepted_30d')),
          (t.ovFees, o.count('fees_30d')),
        ];
        return RefreshIndicator(
          onRefresh: () async => _reload(),
          child: ListView(
            padding: const EdgeInsets.all(16),
            children: [
              Container(
                decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(16)),
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: Column(children: [
                  for (final (label, value) in rows)
                    Container(
                      padding: const EdgeInsets.symmetric(vertical: 16),
                      decoration: BoxDecoration(
                        border: label == rows.last.$1 ? null : const Border(bottom: BorderSide(color: AppColors.line)),
                      ),
                      child: Row(children: [
                        Expanded(child: Text(label, style: const TextStyle(fontSize: 15))),
                        Text(money(context, value), style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w800)),
                      ]),
                    ),
                ]),
              ),
            ],
          ),
        );
      },
    );
  }
}

// ------------------------------------------------------------------ reports
class _Reports extends StatefulWidget {
  const _Reports();

  @override
  State<_Reports> createState() => _ReportsState();
}

class _ReportsState extends State<_Reports> {
  bool _open = true;
  late Future<List<ReportItem>> _items = repo.adminReports(open: _open);

  void _reload() => setState(() => _items = repo.adminReports(open: _open));

  Future<void> _close(ReportItem r) async {
    try {
      await repo.closeReport(r.id);
      _reload();
    } catch (e) {
      if (mounted) showMessage(context, errorText(context, e));
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = AppLocalizations.of(context);
    return Column(children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
        child: Row(children: [
          ChoiceChip(label: Text(t.openReports), selected: _open, onSelected: (_) {
            _open = true;
            _reload();
          }),
          const SizedBox(width: 8),
          ChoiceChip(label: Text(t.closedReports), selected: !_open, onSelected: (_) {
            _open = false;
            _reload();
          }),
        ]),
      ),
      Expanded(
        child: FutureBuilder<List<ReportItem>>(
          future: _items,
          builder: (context, snap) {
            if (snap.hasError) return ErrorView(error: snap.error!, onRetry: _reload);
            if (!snap.hasData) return const LoadingView();
            final items = snap.data!;
            if (items.isEmpty) return EmptyView(text: t.noReports);
            return RefreshIndicator(
              onRefresh: () async => _reload(),
              child: ListView(
                padding: const EdgeInsets.all(16),
                children: [
                  for (final r in items)
                    Container(
                      margin: const EdgeInsets.only(bottom: 12),
                      padding: const EdgeInsets.all(16),
                      decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(16)),
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Row(children: [
                          const Icon(Icons.flag_outlined, color: AppColors.danger, size: 20),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(reasonLabel(t, r.reason), style: const TextStyle(fontWeight: FontWeight.w800)),
                          ),
                          Text(fullDate(context, r.createdAt), style: const TextStyle(fontSize: 12, color: AppColors.muted)),
                        ]),
                        const SizedBox(height: 6),
                        if (r.memberName.isNotEmpty) Text(t.reportAbout(r.memberName)),
                        if (r.slotTitle.isNotEmpty) Text(r.slotTitle, style: const TextStyle(color: AppColors.muted)),
                        Text(t.reportFrom(r.reporterName), style: const TextStyle(color: AppColors.muted)),
                        if (r.details.isNotEmpty) ...[
                          const SizedBox(height: 8),
                          Text(r.details, style: const TextStyle(height: 1.5)),
                        ],
                        if (r.status == 'open') ...[
                          const SizedBox(height: 10),
                          OutlinedButton(
                            style: OutlinedButton.styleFrom(minimumSize: const Size(0, 40)),
                            onPressed: () => _close(r),
                            child: Text(t.closeReport),
                          ),
                        ],
                      ]),
                    ),
                ],
              ),
            );
          },
        ),
      ),
    ]);
  }
}

// ------------------------------------------------------------------ settings
class _Settings extends StatefulWidget {
  const _Settings();

  @override
  State<_Settings> createState() => _SettingsState();
}

class _SettingsState extends State<_Settings> {
  final _fee = TextEditingController();
  final _whatsapp = TextEditingController();
  final _instapay = TextEditingController();
  bool _showCount = false;
  late final Future<AppSettings> _loaded = repo.settings().then((s) {
    _fee.text = '${s.feePercent}';
    _whatsapp.text = s.supportWhatsapp ?? '';
    _instapay.text = s.dentpassInstapay ?? '';
    _showCount = s.showMemberCount;
    return s;
  });
  bool _busy = false;

  @override
  void dispose() {
    _fee.dispose();
    _whatsapp.dispose();
    _instapay.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final t = AppLocalizations.of(context);
    final fee = int.tryParse(_fee.text.trim());
    if (fee == null || fee < 0 || fee > 50) {
      showMessage(context, t.required);
      return;
    }
    setState(() => _busy = true);
    try {
      await repo.saveSettings(feePercent: fee, supportWhatsapp: _whatsapp.text.trim(), dentpassInstapay: _instapay.text, showMemberCount: _showCount);
      if (mounted) showMessage(context, t.settingsSaved);
    } catch (e) {
      if (mounted) showMessage(context, errorText(context, e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = AppLocalizations.of(context);
    return FutureBuilder<AppSettings>(
      future: _loaded,
      builder: (context, snap) {
        if (snap.hasError) return ErrorView(error: snap.error!, onRetry: () => setState(() {}));
        if (!snap.hasData) return const LoadingView();
        return ListView(
          padding: const EdgeInsets.all(16),
          children: [
            TextField(
              controller: _fee,
              keyboardType: TextInputType.number,
              decoration: InputDecoration(labelText: t.feePercent, helperText: t.feePercentHelp, helperMaxLines: 3),
            ),
            const SizedBox(height: 4),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              value: _showCount,
              onChanged: (v) => setState(() => _showCount = v),
              title: Text(t.showMemberCount, style: const TextStyle(fontWeight: FontWeight.w700)),
              subtitle: Text(t.showMemberCountHint),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _instapay,
              textDirection: TextDirection.ltr,
              decoration: InputDecoration(labelText: t.dentpassInstapay, hintText: 'dentpass@instapay'),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _whatsapp,
              keyboardType: TextInputType.phone,
              textDirection: TextDirection.ltr,
              decoration: InputDecoration(labelText: t.supportWhatsapp, hintText: '01xxxxxxxxx'),
            ),
            const SizedBox(height: 20),
            FilledButton(onPressed: _busy ? null : _save, child: Text(t.saveChanges)),
          ],
        );
      },
    );
  }
}

// ------------------------------------------------------------------ fees
/// What each host owes DentPass, by month. Confirm when the money arrives.
class _Fees extends StatefulWidget {
  const _Fees();

  @override
  State<_Fees> createState() => _FeesState();
}

class _FeesState extends State<_Fees> {
  late Future<List<FeeMonth>> _items = repo.adminFees();

  void _reload() => setState(() => _items = repo.adminFees());

  Future<void> _confirm(FeeMonth m) async {
    final t = AppLocalizations.of(context);
    if (!await confirmAction(context, title: t.confirmFeesQuestion(priceText(context, m.feeEgp), m.hostName), action: t.confirmFees)) {
      return;
    }
    try {
      await repo.confirmFees(m.hostId, m.month);
      _reload();
    } catch (e) {
      if (mounted) showMessage(context, errorText(context, e));
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = AppLocalizations.of(context);
    return FutureBuilder<List<FeeMonth>>(
      future: _items,
      builder: (context, snap) {
        if (snap.hasError) return ErrorView(error: snap.error!, onRetry: _reload);
        if (!snap.hasData) return const LoadingView();
        final items = snap.data!;
        final open = items.where((m) => m.confirmedAt == null).fold<int>(0, (a, m) => a + m.feeEgp);
        return RefreshIndicator(
          onRefresh: () async => _reload(),
          child: ListView(
            padding: const EdgeInsets.all(16),
            children: [
              Text(t.feesOutstanding(priceText(context, open)), style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
              const SizedBox(height: 12),
              if (items.isEmpty) EmptyView(text: t.feesNothingYet),
              for (final m in items)
                Container(
                  margin: const EdgeInsets.only(bottom: 10),
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(14)),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Row(children: [
                      Expanded(child: Text(m.hostName, style: const TextStyle(fontWeight: FontWeight.w800))),
                      Text(priceText(context, m.feeEgp), style: const TextStyle(fontWeight: FontWeight.w800)),
                    ]),
                    Text('${monthName(context, m.month)} · ${t.bookingsCount(m.bookings)}',
                        style: const TextStyle(color: AppColors.muted)),
                    const SizedBox(height: 6),
                    if (m.confirmedAt != null)
                      Text(t.feesSettled, style: const TextStyle(color: AppColors.nile, fontWeight: FontWeight.w700))
                    else
                      Row(children: [
                        Expanded(
                          child: Text(m.hostPaidAt != null ? t.feesHostSaysPaid : t.feesDue,
                              style: TextStyle(
                                  color: m.hostPaidAt != null ? AppColors.blue : AppColors.amber, fontWeight: FontWeight.w700)),
                        ),
                        if (m.hostPhone != null)
                          IconButton(
                            tooltip: t.whatsapp,
                            onPressed: () => openWhatsApp(m.hostPhone!),
                            icon: const Icon(Icons.chat_outlined),
                          ),
                        TextButton(onPressed: () => _confirm(m), child: Text(t.confirmFees)),
                      ]),
                  ]),
                ),
            ],
          ),
        );
      },
    );
  }
}

/// Held payments: problems to decide, payouts and refunds to send, and the switch.
class _Money extends StatefulWidget {
  const _Money();

  @override
  State<_Money> createState() => _MoneyState();
}

class _MoneyState extends State<_Money> {
  late Future<AdminMoney> _data = repo.adminMoney();
  bool _busy = false;

  void _reload() => setState(() => _data = repo.adminMoney());

  Future<void> _run(Future<void> Function() step, [String? done]) async {
    setState(() => _busy = true);
    try {
      await step();
      if (mounted && done != null) showMessage(context, done);
      _reload();
    } catch (e) {
      if (mounted) showMessage(context, errorText(context, e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _decide(OpenDispute d, String outcome) async {
    final t = AppLocalizations.of(context);
    final note = await askText(context,
        title: outcome == 'host' ? t.payHostQuestion(d.hostName) : t.refundGuestQuestion(d.guestName),
        label: t.adminNoteLabel,
        action: outcome == 'host' ? t.payHost : t.refundGuest,
        maxLength: 500);
    if (note == null) return;
    await _run(() => repo.adminResolveDispute(d.bookingId, outcome, note));
  }

  Future<void> _sendPayout(Payout p) async {
    final t = AppLocalizations.of(context);
    final ref = await askText(context,
        title: t.payoutSendTitle(priceText(context, p.netEgp), p.hostName),
        help: t.payoutSendHelp(p.instapay ?? '-'),
        label: t.transferRef,
        action: t.markSent);
    if (ref == null) return;
    await _run(() => repo.adminMarkPayoutSent(p.id, ref));
  }

  Future<void> _sendRefund(RefundDue r) async {
    final t = AppLocalizations.of(context);
    final ref = await askText(context,
        title: t.refundSendTitle(priceText(context, r.amountEgp), r.guestName),
        help: t.refundSendHelp(r.guestInstapay ?? r.guestPhone ?? '-'),
        label: t.transferRef,
        action: t.markSent);
    if (ref == null) return;
    await _run(() => repo.adminMarkRefundSent(r.id, ref));
  }

  Widget _card(List<Widget> children) => Container(
        margin: const EdgeInsets.only(bottom: 10),
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(14)),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: children),
      );

  @override
  Widget build(BuildContext context) {
    final t = AppLocalizations.of(context);
    return FutureBuilder<AdminMoney>(
      future: _data,
      builder: (context, snap) {
        if (snap.hasError) return ErrorView(error: snap.error!, onRetry: _reload);
        if (!snap.hasData) return const LoadingView();
        final m = snap.data!;
        final held = m.mode == 'held';
        return RefreshIndicator(
          onRefresh: () async => _reload(),
          child: ListView(
            padding: const EdgeInsets.all(16),
            children: [
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                value: held,
                title: Text(t.heldModeSwitch, style: const TextStyle(fontWeight: FontWeight.w700)),
                subtitle: Text(held ? t.heldModeOn : t.heldModeOff),
                onChanged: _busy
                    ? null
                    : (v) async {
                        if (!await confirmAction(context, title: v ? t.heldModeOnQuestion : t.heldModeOffQuestion,
                            body: v ? t.heldModeOnBody : t.heldModeOffBody, action: t.yesSwitch)) {
                          return;
                        }
                        await _run(() => repo.adminSetPaymentsMode(v ? 'held' : 'direct'));
                      },
              ),
              const SizedBox(height: 4),
              Text(t.moneyHeldNow(priceText(context, m.heldEgp)), style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800)),
              const SizedBox(height: 4),
              Text(t.testersLine(m.testers), style: const TextStyle(color: AppColors.muted, height: 1.4)),
              const SizedBox(height: 16),
              ListHeading(t.problemsToDecide(m.disputes.length)),
              for (final d in m.disputes)
                _card([
                  if (d.test) const _TestChip(),
                  Text(d.title, style: const TextStyle(fontWeight: FontWeight.w800)),
                  const SizedBox(height: 2),
                  Text(t.disputeWho(d.guestName, d.hostName, priceText(context, d.amountEgp)),
                      style: const TextStyle(color: AppColors.body)),
                  const SizedBox(height: 6),
                  Text('${problemName(t, d.reason)}${d.note.isEmpty ? '' : ': ${d.note}'}',
                      style: const TextStyle(color: AppColors.danger, fontWeight: FontWeight.w600)),
                  if (d.hostNote != null) Text(t.hostSays(d.hostNote!), style: const TextStyle(color: AppColors.body)),
                  Text(d.checkedInAt != null ? t.checkedInLine : t.noCheckIn,
                      style: TextStyle(color: d.checkedInAt != null ? AppColors.nile : AppColors.amber, fontWeight: FontWeight.w600)),
                  const SizedBox(height: 10),
                  Row(children: [
                    Expanded(child: OutlinedButton(onPressed: _busy ? null : () => _decide(d, 'guest'), child: Text(t.refundGuest))),
                    const SizedBox(width: 10),
                    Expanded(child: FilledButton(onPressed: _busy ? null : () => _decide(d, 'host'), child: Text(t.payHost))),
                  ]),
                ]),
              const SizedBox(height: 8),
              ListHeading(t.payoutsToSend(m.payouts.length)),
              for (final p in m.payouts)
                _card([
                  if (p.test) const _TestChip(),
                  Row(children: [
                    Expanded(child: NameWithMark(name: p.hostName, verified: p.verified, style: const TextStyle(fontWeight: FontWeight.w800))),
                    Text(priceText(context, p.netEgp), style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800)),
                  ]),
                  Text(p.title, style: const TextStyle(color: AppColors.body)),
                  Text(t.payoutLine(priceText(context, p.grossEgp), priceText(context, p.feeEgp)),
                      style: const TextStyle(fontSize: 13, color: AppColors.muted)),
                  Text(p.instapay ?? t.noPayoutDetails,
                      textDirection: TextDirection.ltr,
                      style: TextStyle(fontWeight: FontWeight.w700, color: p.instapay == null ? AppColors.danger : AppColors.ink)),
                  if (p.sendAfter != null && p.sendAfter!.isAfter(DateTime.now()))
                    Text(t.payoutWaits(fullDate(context, p.sendAfter!)), style: const TextStyle(color: AppColors.amber, fontWeight: FontWeight.w600)),
                  const SizedBox(height: 8),
                  FilledButton(onPressed: _busy || p.instapay == null ? null : () => _sendPayout(p), child: Text(t.markSent)),
                ]),
              const SizedBox(height: 8),
              ListHeading(t.refundsToSend(m.refunds.length)),
              for (final r in m.refunds)
                _card([
                  if (r.test) const _TestChip(),
                  Row(children: [
                    Expanded(child: Text(r.guestName, style: const TextStyle(fontWeight: FontWeight.w800))),
                    Text(priceText(context, r.amountEgp), style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800)),
                  ]),
                  Text(r.title, style: const TextStyle(color: AppColors.body)),
                  Text(r.guestInstapay ?? r.guestPhone ?? '-',
                      textDirection: TextDirection.ltr, style: const TextStyle(fontWeight: FontWeight.w700)),
                  if (r.providerRef != null)
                    Text(t.gatewayRef(r.providerRef!), style: const TextStyle(fontSize: 12.5, color: AppColors.muted)),
                  const SizedBox(height: 8),
                  FilledButton(onPressed: _busy ? null : () => _sendRefund(r), child: Text(t.markSent)),
                ]),
            ],
          ),
        );
      },
    );
  }
}

class _TestChip extends StatelessWidget {
  const _TestChip();

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: 6),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
          decoration: BoxDecoration(color: AppColors.blueTint, borderRadius: BorderRadius.circular(8)),
          child: Text(AppLocalizations.of(context).testMoney,
              style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: AppColors.blue)),
        ),
      );
}
