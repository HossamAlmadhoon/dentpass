import 'package:flutter/material.dart';

import 'package:dentpass/data/models.dart';
import 'package:dentpass/data/repo.dart';
import 'package:dentpass/l10n/app_localizations.dart';
import 'package:dentpass/screens/member_screen.dart';
import 'package:dentpass/screens/post_slot_screen.dart';
import 'package:dentpass/screens/review_sheet.dart';
import 'package:dentpass/services/shared_link.dart';
import 'package:dentpass/theme.dart';
import 'package:dentpass/ui/format.dart';
import 'package:dentpass/ui/kinds.dart';
import 'package:dentpass/ui/widgets.dart';

/// The host's view of one slot: who asked, accept or decline, edit, close or delete it,
/// and rate people afterwards.
class ManageSlotScreen extends StatefulWidget {
  const ManageSlotScreen({super.key, required this.slotId, required this.profile});
  final String slotId;
  final Profile profile;

  @override
  State<ManageSlotScreen> createState() => _ManageSlotScreenState();
}

class _ManageSlotScreenState extends State<ManageSlotScreen> {
  late Future<(Slot?, List<SlotRequest>)> _data = _fetch();
  String? _busyId;

  Future<(Slot?, List<SlotRequest>)> _fetch() async {
    final slot = await repo.slot(widget.slotId);
    final requests = await repo.slotRequests(widget.slotId);
    return (slot, requests);
  }

  void _reload() => setState(() => _data = _fetch());

  /// Held payments: the host types the guest's 4-digit code when they meet.
  Future<void> _checkIn(SlotRequest r) async {
    final t = AppLocalizations.of(context);
    final code = await askText(context, title: t.checkInTitle(r.fullName), label: t.checkinCodeLabel, action: t.checkIn,
        digits: 4, help: t.checkInHelp);
    if (code == null) return;
    setState(() => _busyId = r.id);
    try {
      final result = await repo.checkIn(r.id, code);
      if (!mounted) return;
      showMessage(context, switch (result) { 'ok' => t.checkedInDone, 'locked' => t.codeLocked, _ => t.wrongCode });
      _reload();
    } catch (e) {
      if (mounted) showMessage(context, errorText(context, e));
    } finally {
      if (mounted) setState(() => _busyId = null);
    }
  }

  Future<void> _reply(SlotRequest r) async {
    final t = AppLocalizations.of(context);
    final note = await askText(context, title: t.disputeReplyTitle, label: t.disputeReplyLabel, action: t.send, maxLength: 500);
    if (note == null) return;
    setState(() => _busyId = r.id);
    try {
      await repo.disputeReply(r.id, note);
      _reload();
    } catch (e) {
      if (mounted) showMessage(context, errorText(context, e));
    } finally {
      if (mounted) setState(() => _busyId = null);
    }
  }

  Future<void> _respond(SlotRequest r, bool accept) async {
    setState(() => _busyId = r.id);
    try {
      await repo.respond(r.id, accept);
      _reload();
    } catch (e) {
      if (mounted) showMessage(context, errorText(context, e));
    } finally {
      if (mounted) setState(() => _busyId = null);
    }
  }

  Future<void> _setOpen(bool open) async {
    try {
      await repo.setSlotOpen(widget.slotId, open);
      _reload();
    } catch (e) {
      if (mounted) showMessage(context, errorText(context, e));
    }
  }

  Future<void> _edit(Slot slot) async {
    final t = AppLocalizations.of(context);
    await Navigator.push(
      context,
      MaterialPageRoute(
        builder: (ctx) => PostSlotScreen(
          existing: slot,
          onPosted: (_) {
            Navigator.pop(ctx);
            showMessage(context, t.changesSaved);
          },
        ),
      ),
    );
    if (mounted) _reload();
  }

  Future<void> _duplicate(Slot slot) async {
    await Navigator.push(
      context,
      MaterialPageRoute(
        builder: (ctx) => PostSlotScreen(
          template: slot,
          onPosted: (id) => Navigator.pushReplacement(
            ctx,
            MaterialPageRoute(builder: (_) => ManageSlotScreen(slotId: id, profile: widget.profile)),
          ),
        ),
      ),
    );
  }

  bool _hasActive(List<SlotRequest> rs) =>
      rs.any((r) => r.status == BookingStatus.pending || r.status == BookingStatus.accepted);

  Future<void> _cancelSlot(Slot slot, List<SlotRequest> requests) async {
    final t = AppLocalizations.of(context);
    final accepted = requests.where((r) => r.status == BookingStatus.accepted).length;
    final late = accepted > 0 && slot.startsAt.difference(DateTime.now()) < const Duration(hours: 24);
    final done = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => _CancelSlotSheet(slot: slot, people: requests.where((r) => r.status == BookingStatus.pending || r.status == BookingStatus.accepted).length, late: late),
    );
    if (done == true && mounted) {
      showMessage(context, t.slotCancelledDone);
      _reload();
    }
  }

  Future<void> _delete(Slot slot) async {
    final t = AppLocalizations.of(context);
    if (!await confirmAction(context, title: t.deleteSlot, body: t.deleteSlotConfirm, action: t.delete, danger: true)) {
      return;
    }
    try {
      await repo.deleteSlot(slot.id, photoPaths: slot.photoPaths);
      if (!mounted) return;
      showMessage(context, t.slotDeleted);
      Navigator.pop(context);
    } catch (e) {
      if (mounted) showMessage(context, errorText(context, e));
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = AppLocalizations.of(context);
    return FutureBuilder<(Slot?, List<SlotRequest>)>(
      future: _data,
      builder: (context, snap) {
        final slot = snap.data?.$1;
        return Scaffold(
          appBar: AppBar(
            title: Text(t.requests, style: const TextStyle(fontWeight: FontWeight.w800)),
            actions: [
              if (slot != null)
                PopupMenuButton<String>(
                  tooltip: t.moreOptions,
                  onSelected: (v) => switch (v) {
                    'edit' => _edit(slot),
                    'copy' => _duplicate(slot),
                    'cancel' => _cancelSlot(slot, snap.data!.$2),
                    _ => _delete(slot),
                  },
                  itemBuilder: (_) => [
                    // After it starts the details are fixed; a slot that took place stays on record
                    if (!slot.hasStarted && !slot.isCancelled)
                    PopupMenuItem(
                      value: 'edit',
                      child: ListTile(leading: const Icon(Icons.edit_outlined), title: Text(t.editSlot)),
                    ),
                    PopupMenuItem(
                      value: 'copy',
                      child: ListTile(leading: const Icon(Icons.copy_all_outlined), title: Text(t.duplicate)),
                    ),
                    // Once anyone has asked, the slot is cancelled (with a reason), not deleted
                    if (!slot.hasStarted && !slot.isCancelled && _hasActive(snap.data!.$2)) ...[
                      const PopupMenuDivider(),
                      PopupMenuItem(
                        value: 'cancel',
                        child: ListTile(
                          leading: const Icon(Icons.event_busy_outlined, color: AppColors.danger),
                          title: Text(t.cancelSlot, style: const TextStyle(color: AppColors.danger)),
                        ),
                      ),
                    ],
                    if (!slot.hasStarted && !_hasActive(snap.data!.$2)) ...[
                    const PopupMenuDivider(),
                    PopupMenuItem(
                      value: 'delete',
                      child: ListTile(
                        leading: const Icon(Icons.delete_outline, color: AppColors.danger),
                        title: Text(t.deleteSlot, style: const TextStyle(color: AppColors.danger)),
                      ),
                    ),
                    ],
                  ],
                ),
            ],
          ),
          body: Builder(builder: (context) {
            if (snap.hasError) return ErrorView(error: snap.error!, onRetry: _reload);
            if (!snap.hasData) return const LoadingView();
            final (slot, requests) = snap.data!;
            if (slot == null) return EmptyView(text: t.errSlotClosed);
            final ks = kindStyle(slot.kind);

            return RefreshIndicator(
              onRefresh: () async => _reload(),
              child: ListView(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
                children: [
                  Container(
                    padding: const EdgeInsets.all(18),
                    decoration: BoxDecoration(color: ks.tint, borderRadius: BorderRadius.circular(18)),
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(kindName(t, slot.kind), style: TextStyle(fontWeight: FontWeight.w700, color: ks.ink)),
                      const SizedBox(height: 4),
                      Text(slot.title, style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w800)),
                      const SizedBox(height: 4),
                      Text(whenText(context, slot.startsAt, slot.endsAt), style: const TextStyle(color: AppColors.body)),
                      if (slot.kind != SlotKind.cover) ...[
                        const SizedBox(height: 4),
                        Text(availabilityText(t, slot), style: const TextStyle(fontWeight: FontWeight.w600)),
                      ],
                    ]),
                  ),
                  if (slot.isCancelled) ...[
                    const SizedBox(height: 10),
                    CancelledBanner(slot: slot, byYou: true),
                  ],
                  const SizedBox(height: 8),
                  if (!slot.hasEnded && !slot.isCancelled)
                    SwitchListTile(
                      contentPadding: const EdgeInsets.symmetric(horizontal: 4),
                      title: Text(t.takingRequests, style: const TextStyle(fontWeight: FontWeight.w700)),
                      value: slot.isOpen,
                      onChanged: _setOpen,
                    ),
                  if (slot.isOpen && !slot.hasEnded && !slot.isCancelled) ...[
                    OutlinedButton.icon(
                      onPressed: () => shareSlot(context, slot),
                      icon: const Icon(Icons.share_outlined),
                      label: Text(t.shareWhatsApp),
                    ),
                    const SizedBox(height: 12),
                  ],
                  const Divider(),
                  if (requests.isEmpty) EmptyView(text: t.noRequestsYet),
                  for (final r in requests)
                    _RequestTile(
                      request: r,
                      slotEnded: slot.hasEnded,
                      slotStarted: slot.hasStarted,
                      canCheckIn: DateTime.now().isAfter(slot.startsAt.subtract(const Duration(hours: 3))) &&
                          DateTime.now().isBefore(slot.endsAt.add(const Duration(hours: 12))),
                      onCheckIn: () => _checkIn(r),
                      onReply: () => _reply(r),
                      busy: _busyId == r.id,
                      onAccept: () => _respond(r, true),
                      onDecline: () => _respond(r, false),
                      onOpen: () => Navigator.push(
                        context,
                        MaterialPageRoute(builder: (_) => MemberScreen(userId: r.userId, viewer: widget.profile)),
                      ),
                      onRate: () async {
                        if (await showReviewSheet(context, bookingId: r.id, title: t.rateMember(r.fullName))) _reload();
                      },
                    ),
                ],
              ),
            );
          }),
        );
      },
    );
  }
}

class _RequestTile extends StatelessWidget {
  const _RequestTile({
    required this.request,
    required this.slotEnded,
    this.slotStarted = false,
    this.canCheckIn = false,
    this.onCheckIn,
    this.onReply,
    required this.busy,
    required this.onAccept,
    required this.onDecline,
    required this.onOpen,
    required this.onRate,
  });
  final SlotRequest request;
  final bool slotEnded;

  /// Requests can't be answered once the slot has begun (unanswered ones expire).
  final bool slotStarted;
  final bool canCheckIn;
  final VoidCallback? onCheckIn;
  final VoidCallback? onReply;
  final bool busy;
  final VoidCallback onAccept;
  final VoidCallback onDecline;
  final VoidCallback onOpen;
  final VoidCallback onRate;

  @override
  Widget build(BuildContext context) {
    final t = AppLocalizations.of(context);
    final r = request;
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 16),
      decoration: const BoxDecoration(border: Border(bottom: BorderSide(color: AppColors.line))),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        InkWell(
          onTap: onOpen,
          borderRadius: BorderRadius.circular(12),
          child: Row(children: [
            Avatar(name: r.fullName, photoUrl: null, dark: false),
            const SizedBox(width: 12),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                NameWithMark(name: r.fullName, verified: r.verified, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
                Wrap(crossAxisAlignment: WrapCrossAlignment.center, children: [
                  Text(roleName(t, r.role), style: const TextStyle(fontSize: 13, color: AppColors.muted)),
                  if (!r.verified) ...[
                    const SizedBox(width: 8),
                    Text(t.notVerifiedYet, style: const TextStyle(fontSize: 13, color: AppColors.amber, fontWeight: FontWeight.w600)),
                  ],
                  const SizedBox(width: 8),
                  RatingLine(rating: r.rating, count: r.reviews, compact: true),
                ]),
              ]),
            ),
            StatusChip(status: r.status, forHost: true, cancelledBy: r.cancelledBy),
          ]),
        ),
        if (r.offerEgp != null) ...[
          const SizedBox(height: 10),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            decoration: BoxDecoration(color: AppColors.blueTint, borderRadius: BorderRadius.circular(10)),
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              const Icon(Icons.local_offer_outlined, size: 18, color: AppColors.blue),
              const SizedBox(width: 6),
              Text(t.theirOffer(priceText(context, r.offerEgp!)),
                  style: const TextStyle(color: AppColors.blue, fontWeight: FontWeight.w700)),
            ]),
          ),
        ],
        if (r.status == BookingStatus.accepted && r.paidAt != null) ...[
          const SizedBox(height: 10),
          Row(children: [
            const Icon(Icons.payments_outlined, size: 18, color: AppColors.nile),
            const SizedBox(width: 6),
            Expanded(
              child: Text(t.saysPaid(fullDate(context, r.paidAt!.toLocal())),
                  style: const TextStyle(color: AppColors.nile, fontWeight: FontWeight.w700)),
            ),
          ]),
        ],
        for (final (show, icon, text, color) in [
          (r.confirmNeeded, Icons.help_outline, t.waitingForConfirm, AppColors.amber),
          (r.refundDue, Icons.currency_exchange, t.refundOwedTo(priceText(context, r.priceEgp)), AppColors.danger),
          (r.refundedAt != null, Icons.check_circle_outline, t.refundConfirmedLine, AppColors.nile),
          (r.lateCancels > 0, Icons.history_toggle_off, t.lateCancelsLine(r.lateCancels), AppColors.amber),
          // Held payments
          (r.isHeld && r.money == 'awaiting', Icons.lock_clock_outlined,
              t.awaitingPayment(r.payDueAt == null ? '' : '${dayText(context, r.payDueAt!)} ${time(context, r.payDueAt!)}'),
              AppColors.amber),
          (r.isHeld && r.money == 'held', Icons.verified_user_outlined, t.heldByDentpass(priceText(context, r.priceEgp)), AppColors.nile),
          (r.checkedInAt != null, Icons.how_to_reg_outlined, t.checkedInLine, AppColors.nile),
          (r.isHeld && r.money == 'released', Icons.check_circle_outline, t.releasedToYou, AppColors.nile),
          (r.isHeld && (r.money == 'refund_due' || r.money == 'refunded'), Icons.undo_rounded, t.refundedToGuest, AppColors.blue),
          (r.isHeld && r.money == 'disputed', Icons.gavel_rounded,
              t.problemReportedLine(problemName(t, r.disputeReason)), AppColors.danger),
        ])
          if (show) ...[
            const SizedBox(height: 8),
            Row(children: [
              Icon(icon, size: 18, color: color),
              const SizedBox(width: 6),
              Expanded(child: Text(text, style: TextStyle(color: color, fontWeight: FontWeight.w700))),
            ]),
          ],
        if (r.money == 'disputed') ...[
          if (r.disputeNote.isNotEmpty) ...[
            const SizedBox(height: 6),
            Text(r.disputeNote, style: const TextStyle(height: 1.45, color: AppColors.body)),
          ],
          const SizedBox(height: 8),
          if (r.disputeHostNote != null)
            Text(t.yourReply(r.disputeHostNote!), style: const TextStyle(height: 1.45, color: AppColors.muted))
          else
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: OutlinedButton(onPressed: busy ? null : onReply, child: Text(t.disputeReplyTitle)),
            ),
        ],
        if (r.status == BookingStatus.accepted && (!r.isHeld || r.money == 'held') && r.checkedInAt == null && canCheckIn) ...[
          const SizedBox(height: 10),
          FilledButton.icon(
            onPressed: busy ? null : onCheckIn,
            icon: const Icon(Icons.pin_outlined),
            label: Text(t.checkIn),
          ),
        ],
        if (r.message.isNotEmpty) ...[
          const SizedBox(height: 10),
          Text(r.message, style: const TextStyle(fontSize: 15, height: 1.5, color: AppColors.body)),
        ],
        if (r.status == BookingStatus.pending && !slotStarted) ...[
          const SizedBox(height: 12),
          Row(children: [
            Expanded(child: FilledButton(onPressed: busy ? null : onAccept, child: Text(t.accept))),
            const SizedBox(width: 10),
            Expanded(child: OutlinedButton(onPressed: busy ? null : onDecline, child: Text(t.decline))),
          ]),
        ],
        if (r.status == BookingStatus.accepted && r.phone != null && !slotEnded) ...[
          const SizedBox(height: 12),
          Row(children: [
            Expanded(
              child: OutlinedButton.icon(
                onPressed: () => callNumber(r.phone!),
                icon: const Icon(Icons.call_outlined),
                label: Text(t.call),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: OutlinedButton.icon(
                onPressed: () => openWhatsApp(r.phone!),
                icon: const Icon(Icons.chat_outlined),
                label: Text(t.whatsapp),
              ),
            ),
          ]),
        ],
        if (r.status == BookingStatus.accepted && slotEnded) ...[
          const SizedBox(height: 12),
          r.reviewed
              ? Row(children: [
                  const Icon(Icons.check_circle, color: AppColors.nile, size: 20),
                  const SizedBox(width: 6),
                  Text(t.rated, style: const TextStyle(fontWeight: FontWeight.w700, color: AppColors.nile)),
                ])
              : OutlinedButton.icon(
                  onPressed: onRate,
                  icon: const Icon(Icons.star_rounded, color: Color(0xFFB7791F)),
                  label: Text(t.rateMember(r.fullName)),
                ),
        ],
      ]),
    );
  }
}

/// Why the host is cancelling (required), with a warning when it counts as late.
class _CancelSlotSheet extends StatefulWidget {
  const _CancelSlotSheet({required this.slot, required this.people, required this.late});
  final Slot slot;
  final int people;
  final bool late;

  @override
  State<_CancelSlotSheet> createState() => _CancelSlotSheetState();
}

class _CancelSlotSheetState extends State<_CancelSlotSheet> {
  String? _reason;
  final _note = TextEditingController();
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _note.dispose();
    super.dispose();
  }

  Future<void> _send() async {
    final t = AppLocalizations.of(context);
    if (_reason == null || (_reason == 'other' && _note.text.trim().length < 3)) {
      setState(() => _error = t.cancelReasonNeeded);
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await repo.cancelSlot(widget.slot.id, _reason!, _note.text.trim());
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      if (mounted) setState(() => _error = errorText(context, e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = AppLocalizations.of(context);
    final reasons = {'patient': t.reasonPatient, 'emergency': t.reasonEmergency, 'other': t.reasonOther};
    return Padding(
      padding: EdgeInsets.fromLTRB(20, 0, 20, 20 + MediaQuery.viewInsetsOf(context).bottom),
      child: SingleChildScrollView(
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text(t.cancelSlot, style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w800)),
          const SizedBox(height: 6),
          Text(t.cancelSlotBody(widget.people), style: const TextStyle(color: AppColors.body, height: 1.45)),
          if (widget.late) ...[
            const SizedBox(height: 12),
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(color: AppColors.dangerTint, borderRadius: BorderRadius.circular(12)),
              child: Text(t.lateCancelWarningHost, style: const TextStyle(color: AppColors.danger, fontWeight: FontWeight.w600, height: 1.45)),
            ),
          ],
          const SizedBox(height: 12),
          SectionTitle(t.cancelReason),
          RadioGroup<String>(
            groupValue: _reason,
            onChanged: (v) => setState(() {
              _reason = v;
              _error = null;
            }),
            child: Column(children: [
              for (final e in reasons.entries)
                RadioListTile<String>(contentPadding: EdgeInsets.zero, value: e.key, title: Text(e.value)),
            ]),
          ),
          TextField(
            controller: _note,
            maxLength: 300,
            maxLines: 2,
            decoration: InputDecoration(labelText: _reason == 'other' ? t.cancelNoteRequired : t.cancelNoteOptional),
          ),
          if (_error != null) Text(_error!, style: const TextStyle(color: AppColors.danger, fontWeight: FontWeight.w600)),
          const SizedBox(height: 12),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: AppColors.danger),
            onPressed: _busy ? null : _send,
            child: Text(t.cancelSlotConfirm),
          ),
        ]),
      ),
    );
  }
}
