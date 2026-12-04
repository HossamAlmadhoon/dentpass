import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';

import 'package:dentpass/data/areas.dart';
import 'package:dentpass/data/models.dart';
import 'package:dentpass/data/repo.dart';
import 'package:dentpass/l10n/app_localizations.dart';
import 'package:dentpass/screens/booking_review_sheet.dart';
import 'package:dentpass/screens/info_screens.dart';
import 'package:dentpass/screens/manage_slot_screen.dart';
import 'package:dentpass/screens/member_screen.dart';
import 'package:dentpass/screens/review_sheet.dart';
import 'package:dentpass/services/calendar.dart';
import 'package:dentpass/services/shared_link.dart';
import 'package:dentpass/theme.dart';
import 'package:dentpass/ui/feedback.dart';
import 'package:dentpass/ui/format.dart';
import 'package:dentpass/ui/kinds.dart';
import 'package:dentpass/ui/maps.dart';
import 'package:dentpass/ui/widgets.dart';

class _Data {
  _Data(this.slot, this.booking, this.feePercent, this.rated, this.waiting);
  final Slot? slot;
  final Booking? booking;
  final int feePercent;
  final bool rated;

  /// On the waitlist for this (full) slot.
  final bool waiting;
}

class SlotDetailScreen extends StatefulWidget {
  const SlotDetailScreen({super.key, required this.slotId, required this.profile});
  final String slotId;
  final Profile profile;

  @override
  State<SlotDetailScreen> createState() => _SlotDetailScreenState();
}

class _SlotDetailScreenState extends State<SlotDetailScreen> {
  late Future<_Data> _data;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _data = _fetch();
  }

  Future<_Data> _fetch() async {
    final results = await Future.wait([
      repo.slot(widget.slotId),
      repo.myBookingFor(widget.slotId),
      repo.feePercent(),
      repo.myRatedBookingIds(),
      repo.onWaitlist(widget.slotId).catchError((_) => false),
    ]);
    final booking = results[1] as Booking?;
    final rated = results[3] as Set<String>;
    return _Data(results[0] as Slot?, booking, results[2] as int, booking != null && rated.contains(booking.id), results[4] as bool);
  }

  void _reload() => setState(() => _data = _fetch());

  Future<void> _book(Slot slot, int feePercent) async {
    final sent = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => BookingReviewSheet(slot: slot, feePercent: feePercent),
    );
    if (sent == true && mounted) {
      final t = AppLocalizations.of(context);
      _reload();
      await Navigator.push(
        context,
        MaterialPageRoute(
          builder: (ctx) => DoneScreen(
            title: slot.kind == SlotKind.cover ? t.statusPending : t.requestSentTitle,
            body: t.requestSentBody(slot.hostName),
            nextSteps: [
              t.nextHostReplies,
              if (slot.kind != SlotKind.cover && slot.priceEgp > 0) t.nextPayShown,
              if (slot.kind != SlotKind.cover) t.nextShowCode else t.nextCoverDay,
            ],
            primaryLabel: t.backToExplore,
            onPrimary: () => Navigator.of(ctx)..pop()..pop(),
            secondaryLabel: t.viewSlot,
            onSecondary: () => Navigator.pop(ctx),
          ),
        ),
      );
    }
  }

  Future<void> _waitlist(Slot slot, bool join) async {
    final t = AppLocalizations.of(context);
    setState(() => _busy = true);
    try {
      join ? await repo.joinWaitlist(slot.id) : await repo.leaveWaitlist(slot.id);
      if (mounted) showMessage(context, join ? t.waitlistJoined : t.waitlistLeft);
      _reload();
    } catch (e) {
      if (mounted) showMessage(context, errorText(context, e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _addToCalendar(Slot slot) async {
    final t = AppLocalizations.of(context);
    final location = [slot.address, areaName(context, slot.area)].where((s) => s.isNotEmpty).join(', ');
    final details = '${kindName(t, slot.kind)} · ${slot.hostName}';
    await showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (ctx) => SafeArea(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          ListTile(
            leading: const Icon(Icons.event_outlined),
            title: Text(t.phoneCalendar),
            onTap: () {
              Navigator.pop(ctx);
              openPhoneCalendar(buildIcs(
                id: slot.id, title: slot.title, start: slot.startsAt, end: slot.endsAt, location: location, details: details,
              ));
            },
          ),
          ListTile(
            leading: const Icon(Icons.calendar_month_outlined),
            title: Text(t.googleCalendar),
            onTap: () {
              Navigator.pop(ctx);
              openGoogleCalendar(title: slot.title, start: slot.startsAt, end: slot.endsAt, location: location, details: details);
            },
          ),
        ]),
      ),
    );
  }

  Future<void> _cancel(Booking b, Slot slot) async {
    final t = AppLocalizations.of(context);
    final label = slot.kind == SlotKind.cover ? t.cancelOffer : t.cancelBooking;
    // Same rule as the database: accepted, under 24 hours to go, and the host didn't change anything
    final late = b.status == BookingStatus.accepted && !b.confirmNeeded &&
        slot.startsAt.difference(DateTime.now()) < const Duration(hours: 24);
    if (!await confirmAction(context, title: label, body: late ? t.lateCancelWarningGuest : null, action: label, danger: late)) {
      return;
    }
    setState(() => _busy = true);
    try {
      await repo.cancelBooking(b.id);
      _reload();
    } catch (e) {
      if (mounted) showMessage(context, errorText(context, e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _openHost(Slot slot) => Navigator.push(
        context,
        MaterialPageRoute(builder: (_) => MemberScreen(userId: slot.hostId, viewer: widget.profile)),
      );

  @override
  Widget build(BuildContext context) {
    final t = AppLocalizations.of(context);
    return FutureBuilder<_Data>(
      future: _data,
      builder: (context, snap) {
        if (snap.hasError) return Scaffold(appBar: AppBar(), body: ErrorView(error: snap.error!, onRetry: _reload));
        if (!snap.hasData) return Scaffold(appBar: AppBar(), body: const LoadingView());
        final slot = snap.data!.slot;
        if (slot == null) return Scaffold(appBar: AppBar(), body: EmptyView(text: t.errSlotClosed));
        final booking = snap.data!.booking;
        final ks = kindStyle(slot.kind);
        final isHost = slot.hostId == widget.profile.id;

        final going = isHost || booking?.status == BookingStatus.accepted;
        final progress = isHost ? null : _progress(context, slot, booking, snap.data!.rated);
        final media = MediaQuery.of(context);
        return Scaffold(
          body: RefreshIndicator(
            onRefresh: () async => _reload(),
            child: ListView(
              padding: const EdgeInsets.only(bottom: 28),
              children: [
                // The picture (or the kind's art) carries over from the card that was tapped
                SizedBox(
                  height: 330 + media.padding.top,
                  child: Stack(fit: StackFit.expand, children: [
                    Hero(
                      tag: 'slot-media-${slot.id}',
                      child: SlotMedia(slot: slot, radius: 0, artScale: 0.8),
                    ),
                    // A soft fade so the round buttons read on any photo
                    const DecoratedBox(
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.topCenter,
                          end: Alignment.center,
                          colors: [Color(0x33000000), Color(0x00000000)],
                        ),
                      ),
                    ),
                    Positioned(
                      left: 16,
                      right: 16,
                      top: media.padding.top + 12,
                      child: Row(children: [
                        RoundButton(
                          icon: Icons.arrow_back_rounded, // turns to face right in Arabic by itself
                          tooltip: MaterialLocalizations.of(context).backButtonTooltip,
                          onTap: () => Navigator.maybePop(context),
                        ),
                        const Spacer(),
                        if (slot.isOpen && !slot.hasEnded)
                          RoundButton(icon: Icons.ios_share_rounded, tooltip: t.share, onTap: () => shareSlot(context, slot)),
                        if (!isHost) ...[
                          const SizedBox(width: 10),
                          RoundButton(
                            icon: Icons.flag_outlined,
                            tooltip: t.reportSlot,
                            onTap: () => showReportSheet(context, slotId: slot.id, memberId: slot.hostId, title: t.reportSlot),
                          ),
                        ],
                      ]),
                    ),
                    PositionedDirectional(
                      start: 20,
                      bottom: 18,
                      child: Row(children: [
                        GlassTag(
                          child: Row(mainAxisSize: MainAxisSize.min, children: [
                            Icon(ks.icon, size: 15, color: AppColors.ink),
                            const SizedBox(width: 6),
                            Text(kindName(t, slot.kind)),
                          ]),
                        ),
                        if (slot.photoPaths.length > 1) ...[
                          const SizedBox(width: 8),
                          GlassTag(
                            child: Row(mainAxisSize: MainAxisSize.min, children: [
                              const Icon(Icons.photo_library_outlined, size: 15, color: AppColors.ink),
                              const SizedBox(width: 6),
                              Text('${slot.photoPaths.length}'),
                            ]),
                          ),
                        ],
                      ]),
                    ),
                  ]),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 20, 20, 0),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                    Text(slot.title,
                        style: const TextStyle(fontSize: 25, fontWeight: FontWeight.w600, height: 1.4)),
                    const SizedBox(height: 16),
                    // When, time and price at a glance
                    Row(children: [
                      Expanded(
                        child: _FactTile(
                          icon: Icons.calendar_today_outlined,
                          label: dayLabel(context, slot.startsAt),
                          value: '${dayOfMonth(context, slot.startsAt)} ${monthShort(context, slot.startsAt)}',
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: _FactTile(
                          icon: Icons.schedule_rounded,
                          label: t.when,
                          value: time(context, slot.startsAt),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: _FactTile(
                          icon: Icons.payments_outlined,
                          label: slot.kind == SlotKind.cover ? t.pay : t.price,
                          value: priceText(context, slot.priceEgp),
                          dark: true,
                        ),
                      ),
                    ]),
                    if (progress != null) ...[
                      const SizedBox(height: 14),
                      progress,
                    ],
                    if (slot.isCancelled) ...[
                      const SizedBox(height: 14),
                      CancelledBanner(slot: slot, byYou: isHost),
                    ],
                    if (booking != null && booking.confirmNeeded && booking.status == BookingStatus.accepted) ...[
                      const SizedBox(height: 14),
                      _ConfirmChange(booking: booking, slot: slot, onDone: _reload, onCancel: () => _cancel(booking, slot)),
                    ],
                    if (!isHost && booking != null && booking.isHeld && booking.money != 'none') ...[
                      const SizedBox(height: 14),
                      _HeldBox(slot: slot, booking: booking, profile: widget.profile, onChanged: _reload),
                    ],
                    if (!isHost && booking != null && !booking.isHeld && booking.status == BookingStatus.accepted &&
                        !slot.hasEnded && !slot.isCancelled) ...[
                      const SizedBox(height: 14),
                      _CheckinCard(bookingId: booking.id),
                    ],
                    if (booking != null && booking.refundDue) ...[
                      const SizedBox(height: 14),
                      _RefundDue(booking: booking, onDone: _reload),
                    ],
                    if (!isHost && booking?.status == BookingStatus.accepted && slot.kind != SlotKind.cover &&
                        !booking!.isHeld && booking.totalEgp > 0) ...[
                      const SizedBox(height: 14),
                      _PayBox(slot: slot, booking: booking, onChanged: _reload),
                    ],
                    const SizedBox(height: 14),
                    // The host
                    Material(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(24),
                      child: InkWell(
                        borderRadius: BorderRadius.circular(24),
                        onTap: () => _openHost(slot),
                        child: Padding(
                          padding: const EdgeInsets.all(14),
                          child: Row(children: [
                            Avatar(
                              name: slot.hostName,
                              photoUrl: slot.hostAvatar == null ? null : repo.avatarUrl(slot.hostAvatar!),
                              radius: 24,
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                                NameWithMark(
                                  name: slot.hostName,
                                  verified: true,
                                  markSize: 15,
                                  style: const TextStyle(fontSize: 15.5, fontWeight: FontWeight.w800),
                                ),
                                const SizedBox(height: 3),
                                if (slot.hostReviews > 0 && slot.hostRating != null)
                                  Row(children: [
                                    Stars(rating: slot.hostRating!, size: 15),
                                    const SizedBox(width: 6),
                                    Text('${slot.hostRating!.toStringAsFixed(1)} (${slot.hostReviews})',
                                        style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700)),
                                  ])
                                else
                                  Text(t.noRatingsYet, style: const TextStyle(fontSize: 13, color: AppColors.body)),
                                // Trust where people decide: every host's papers were checked before posting
                                Padding(
                                  padding: const EdgeInsets.only(top: 3),
                                  child: Row(children: [
                                    const Icon(Icons.verified_outlined, size: 14, color: AppColors.nile),
                                    const SizedBox(width: 4),
                                    Flexible(
                                      child: Text(t.papersChecked,
                                          style: const TextStyle(fontSize: 12.5, color: AppColors.nile, fontWeight: FontWeight.w600)),
                                    ),
                                  ]),
                                ),
                                if (slot.hostLateCancels > 0)
                                  Text(t.hostLateCancelsLine(slot.hostLateCancels),
                                      style: const TextStyle(fontSize: 12.5, color: AppColors.amber, fontWeight: FontWeight.w600)),
                              ]),
                            ),
                            if (slot.hostPhone != null) ...[
                              RoundButton(icon: Icons.call_outlined, tooltip: t.callHost, onTap: () => callNumber(slot.hostPhone!), size: 44),
                              const SizedBox(width: 8),
                              RoundButton(
                                icon: Icons.chat_outlined,
                                tooltip: t.whatsapp,
                                onTap: () => openWhatsApp(slot.hostPhone!),
                                size: 44,
                                dark: true,
                              ),
                            ] else
                              const Icon(Icons.chevron_right, color: AppColors.muted),
                          ]),
                        ),
                      ),
                    ),
                    const SizedBox(height: 14),
                    // The details
                    Container(
                      padding: const EdgeInsets.fromLTRB(18, 8, 18, 16),
                      decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(24)),
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        FactRow(label: t.when, value: whenText(context, slot.startsAt, slot.endsAt)),
                        FactRow(
                          label: t.where,
                          value: slot.address.isNotEmpty
                              ? '${areaName(context, slot.area)}\n${slot.address}'
                              : '${areaName(context, slot.area)}\n${t.addressAfterAccept}',
                        ),
                        FactRow(
                          label: slot.kind == SlotKind.cover ? t.pay : t.price,
                          value: priceText(context, slot.priceEgp),
                          note: _priceNote(context, slot, booking, snap.data!.feePercent),
                          noteColor: slot.negotiable ? AppColors.nile : null,
                        ),
                        FactRow(
                          label: t.places,
                          value: slot.kind == SlotKind.cover && slot.needRole != null
                              ? t.needRoleLine(roleName(t, slot.needRole!))
                              : availabilityText(t, slot),
                        ),
                        if (slot.kind != SlotKind.cover) FactRow(label: t.openTo, value: openToText(t, slot.openTo)),
                        if (slot.description.isNotEmpty) ...[
                          const SizedBox(height: 14),
                          Text(slot.description, style: const TextStyle(fontSize: 15, height: 1.65, color: AppColors.body)),
                        ],
                      ]),
                    ),
                    if (slot.photoPaths.length > 1) ...[
                      const SizedBox(height: 14),
                      PhotoGallery(urls: [for (final p in slot.photoPaths) repo.photoUrl(p)], tint: ks.tint),
                    ],
                    if (slot.hasLocation) ...[
                      const SizedBox(height: 14),
                      ClipRRect(borderRadius: BorderRadius.circular(24), child: SlotMiniMap(slot: slot)),
                    ],
                    // Before the first request: how it goes, and what protects you
                    if (!isHost && booking == null && slot.isOpen && !slot.hasEnded) ...[
                      const SizedBox(height: 14),
                      _HowItGoes(slot: slot),
                    ],
                    if (going && !slot.hasEnded) ...[
                      const SizedBox(height: 14),
                      OutlinedButton.icon(
                        onPressed: () => _addToCalendar(slot),
                        icon: const Icon(Icons.event_available_outlined),
                        label: Text(t.addToCalendar),
                      ),
                    ],
                  ]),
                ),
              ],
            ),
          ),
          // The one next action always sits at the bottom
          bottomNavigationBar: Container(
            decoration: const BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
              boxShadow: [BoxShadow(color: Color(0x14000000), blurRadius: 24, offset: Offset(0, -6))],
            ),
            child: SafeArea(
              minimum: const EdgeInsets.fromLTRB(20, 14, 20, 14),
              child: _actions(context, slot, booking, isHost, snap.data!.feePercent, snap.data!.rated, snap.data!.waiting),
            ),
          ),
        );
      },
    );
  }

  /// Requested → accepted → paid → check-in → rate, with one line on what to do now.
  Widget? _progress(BuildContext context, Slot slot, Booking? b, bool rated) {
    if (b == null || slot.isCancelled) return null;
    if (b.status != BookingStatus.pending && b.status != BookingStatus.accepted) return null;
    final t = AppLocalizations.of(context);
    final needsPay = slot.kind != SlotKind.cover && b.totalEgp > 0;
    final paid = b.isHeld ? (b.money == 'held' || b.money == 'released') : b.paidAt != null;
    final checkedIn = b.isHeld && b.money == 'released';
    final steps = [
      t.stepRequest,
      t.stepAccepted,
      if (needsPay) t.stepPay,
      t.stepCheckIn,
      t.stepRate,
    ];
    final payAt = needsPay ? 2 : -1;
    final checkAt = needsPay ? 3 : 2;
    final rateAt = checkAt + 1;
    final int current;
    final String next;
    if (b.status == BookingStatus.pending) {
      current = 1;
      next = t.pendingHint;
    } else if (needsPay && !paid) {
      current = payAt;
      next = t.nextPay;
    } else if (!checkedIn && !slot.hasEnded) {
      current = checkAt;
      next = t.nextCheckIn;
    } else if (!rated) {
      current = rateAt;
      next = t.nextRate;
    } else {
      current = steps.length;
      next = t.rated;
    }
    return Container(
      padding: const EdgeInsets.fromLTRB(14, 16, 14, 14),
      decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(24)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        StepTracker(steps: steps, current: current),
        const SizedBox(height: 14),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          decoration: BoxDecoration(color: AppColors.lampTint, borderRadius: BorderRadius.circular(16)),
          child: Row(children: [
            const Icon(Icons.flag_circle_rounded, color: AppColors.amber, size: 20),
            const SizedBox(width: 8),
            Expanded(
              child: Text(next, style: const TextStyle(color: AppColors.ink, fontWeight: FontWeight.w700, height: 1.4)),
            ),
          ]),
        ),
      ]),
    );
  }

  /// Under the price: what you'll pay with the fee, your offer, or that the host takes offers.
  String? _priceNote(BuildContext context, Slot slot, Booking? booking, int feePercent) {
    final t = AppLocalizations.of(context);
    if (booking != null && booking.isActive) {
      final parts = <String>[
        if (booking.offerEgp != null) t.yourOffer(priceText(context, booking.offerEgp!)),
      ];
      return parts.isEmpty ? null : parts.join('\n');
    }
    if (slot.hostId == widget.profile.id) return slot.negotiable ? t.negotiableHint : null;
    return slot.negotiable ? t.negotiableHint : null;
  }

  Widget _actions(BuildContext context, Slot slot, Booking? booking, bool isHost, int feePercent, bool rated, bool waiting) {
    final t = AppLocalizations.of(context);
    if (isHost) {
      return FilledButton(
        onPressed: () async {
          await Navigator.push(
            context,
            MaterialPageRoute(builder: (_) => ManageSlotScreen(slotId: slot.id, profile: widget.profile)),
          );
          if (mounted) _reload();
        },
        child: Text(t.manageRequests),
      );
    }
    // After the slot: rate the host
    if (booking != null && booking.status == BookingStatus.accepted && slot.hasEnded) {
      return rated
          ? Row(mainAxisAlignment: MainAxisAlignment.center, children: [
              const Icon(Icons.check_circle, color: AppColors.nile),
              const SizedBox(width: 6),
              Text(t.rated, style: const TextStyle(fontWeight: FontWeight.w700, color: AppColors.nile)),
            ])
          : FilledButton.icon(
              onPressed: () async {
                if (await showReviewSheet(context, bookingId: booking.id, title: t.rateHost)) _reload();
              },
              icon: const Icon(Icons.star_rounded),
              label: Text(t.rateHost),
            );
    }
    if (booking != null && booking.isActive) {
      return Column(mainAxisSize: MainAxisSize.min, children: [
        // What happens next is in the steps card above
        StatusChip(status: booking.status),
        // Once it has started it can't be cancelled (it happened, or the request expires)
        if (!slot.hasStarted) ...[
          const SizedBox(height: 10),
          OutlinedButton(
            onPressed: _busy ? null : () => _cancel(booking, slot),
            child: Text(slot.kind == SlotKind.cover ? t.cancelOffer : t.cancelBooking),
          ),
        ],
      ]);
    }
    final roleMismatch = !slot.isOpenTo(widget.profile.role);
    final blockedReason = !slot.isOpen || slot.hasEnded
        ? t.errSlotClosed
        : slot.isFull
            ? t.errSlotFull
            : roleMismatch
                ? t.onlyFor(slot.kind == SlotKind.cover
                    ? rolePlural(t, slot.needRole ?? MemberRole.dentist)
                    : openToText(t, slot.openTo))
                : null;
    // Full, but a place may open: wait in line instead of a dead end
    if (slot.isOpen && !slot.hasEnded && slot.isFull && slot.kind != SlotKind.cover && !roleMismatch) {
      return Column(mainAxisSize: MainAxisSize.min, children: [
        Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: Text(waiting ? t.waitlistYoureIn : t.waitlistExplain,
              textAlign: TextAlign.center, style: const TextStyle(color: AppColors.body, height: 1.45)),
        ),
        waiting
            ? OutlinedButton(onPressed: _busy ? null : () => _waitlist(slot, false), child: Text(t.waitlistLeave))
            : FilledButton.icon(
                onPressed: _busy ? null : () => _waitlist(slot, true),
                icon: const Icon(Icons.notifications_active_outlined),
                label: Text(t.waitlistJoin),
              ),
      ]);
    }
    return Column(mainAxisSize: MainAxisSize.min, children: [
      if (blockedReason != null)
        Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: Text(blockedReason, textAlign: TextAlign.center, style: const TextStyle(color: AppColors.body)),
        ),
      Row(children: [
        Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(priceText(context, slot.priceEgp), style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w800)),
          Text(slot.kind == SlotKind.cover ? t.pay : t.price, style: const TextStyle(fontSize: 12.5, color: AppColors.muted)),
        ]),
        const SizedBox(width: 16),
        Expanded(
          child: FilledButton(
            onPressed: blockedReason == null ? () => _book(slot, feePercent) : null,
            child: Text(actionLabel(t, slot.kind)),
          ),
        ),
      ]),
    ]);
  }
}

/// After acceptance: how much to send, where, and "I've paid".
class _PayBox extends StatefulWidget {
  const _PayBox({required this.slot, required this.booking, required this.onChanged});
  final Slot slot;
  final Booking booking;
  final VoidCallback onChanged;

  @override
  State<_PayBox> createState() => _PayBoxState();
}

class _PayBoxState extends State<_PayBox> {
  bool _busy = false;

  Future<void> _markPaid() async {
    final t = AppLocalizations.of(context);
    if (!await confirmAction(context, title: t.markPaidQuestion, action: t.markPaid)) return;
    setState(() => _busy = true);
    try {
      await repo.markPaid(widget.booking.id);
      widget.onChanged();
    } catch (e) {
      if (mounted) showMessage(context, errorText(context, e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = AppLocalizations.of(context);
    final b = widget.booking;
    final instapay = widget.slot.hostInstapay;
    final paid = b.paidAt != null;

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: paid ? AppColors.nileTint : Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: paid ? AppColors.nileTint : AppColors.line, width: 1.5),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Icon(paid ? Icons.check_circle : Icons.payments_outlined, color: AppColors.nile),
          const SizedBox(width: 8),
          Expanded(
            child: Text(paid ? t.paidTitle : t.payTitle(priceText(context, b.totalEgp)),
                style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800)),
          ),
        ]),
        const SizedBox(height: 8),
        if (paid)
          Text(t.paidBody(fullDate(context, b.paidAt!.toLocal())), style: const TextStyle(color: AppColors.body, height: 1.45))
        else ...[
          if (instapay != null && instapay.isNotEmpty) ...[
            Text(t.payByInstapay, style: const TextStyle(color: AppColors.body)),
            const SizedBox(height: 6),
            Material(
              color: AppColors.ground,
              borderRadius: BorderRadius.circular(12),
              child: InkWell(
                borderRadius: BorderRadius.circular(12),
                onTap: () async {
                  await Clipboard.setData(ClipboardData(text: instapay));
                  if (context.mounted) showMessage(context, t.copied);
                },
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                  child: Row(children: [
                    Expanded(
                      child: Text(instapay,
                          textDirection: TextDirection.ltr,
                          textAlign: TextAlign.start,
                          style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
                    ),
                    const Icon(Icons.copy_rounded, size: 20, color: AppColors.nile),
                    const SizedBox(width: 4),
                    Text(t.copy, style: const TextStyle(color: AppColors.nile, fontWeight: FontWeight.w700)),
                  ]),
                ),
              ),
            ),
          ] else
            Text(t.askHostInstapay, style: const TextStyle(color: AppColors.body, height: 1.45)),
          const SizedBox(height: 12),
          FilledButton.icon(
            onPressed: _busy ? null : _markPaid,
            icon: const Icon(Icons.done_rounded),
            label: Text(t.markPaid),
          ),
        ],
      ]),
    );
  }
}

/// The host moved the date, time or place: still coming, or cancel for free.
class _ConfirmChange extends StatefulWidget {
  const _ConfirmChange({required this.booking, required this.slot, required this.onDone, required this.onCancel});
  final Booking booking;
  final Slot slot;
  final VoidCallback onDone;
  final VoidCallback onCancel;

  @override
  State<_ConfirmChange> createState() => _ConfirmChangeState();
}

class _ConfirmChangeState extends State<_ConfirmChange> {
  bool _busy = false;

  @override
  Widget build(BuildContext context) {
    final t = AppLocalizations.of(context);
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(color: AppColors.amberTint, borderRadius: BorderRadius.circular(16)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(t.changedTitle, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800)),
        const SizedBox(height: 4),
        Text(t.changedBody(whenText(context, widget.slot.startsAt, widget.slot.endsAt)),
            style: const TextStyle(height: 1.45)),
        const SizedBox(height: 12),
        Row(children: [
          Expanded(
            child: FilledButton(
              onPressed: _busy
                  ? null
                  : () async {
                      setState(() => _busy = true);
                      try {
                        await repo.confirmBooking(widget.booking.id);
                        widget.onDone();
                      } catch (e) {
                        if (context.mounted) showMessage(context, errorText(context, e));
                      } finally {
                        if (mounted) setState(() => _busy = false);
                      }
                    },
              child: Text(t.stillComing),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(child: OutlinedButton(onPressed: _busy ? null : widget.onCancel, child: Text(t.cancelFree))),
        ]),
      ]),
    );
  }
}

/// The host cancelled after you paid: they owe you a refund until you say it arrived.
class _RefundDue extends StatelessWidget {
  const _RefundDue({required this.booking, required this.onDone});
  final Booking booking;
  final VoidCallback onDone;

  @override
  Widget build(BuildContext context) {
    final t = AppLocalizations.of(context);
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(color: AppColors.dangerTint, borderRadius: BorderRadius.circular(16)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(t.refundOwedYou(priceText(context, booking.priceEgp)),
            style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: AppColors.danger)),
        const SizedBox(height: 4),
        Text(t.refundBody, style: const TextStyle(height: 1.45)),
        const SizedBox(height: 12),
        FilledButton(
          onPressed: () async {
            if (!await confirmAction(context, title: t.refundReceivedQuestion, action: t.refundReceived)) return;
            try {
              await repo.confirmRefund(booking.id);
              onDone();
            } catch (e) {
              if (context.mounted) showMessage(context, errorText(context, e));
            }
          },
          child: Text(t.refundReceived),
        ),
      ]),
    );
  }
}

/// Held payments, guest side: pay, show the check-in code, say "all good" or report a problem.
class _HeldBox extends StatefulWidget {
  const _HeldBox({required this.slot, required this.booking, required this.profile, required this.onChanged});
  final Slot slot;
  final Booking booking;
  final Profile profile;
  final VoidCallback onChanged;

  @override
  State<_HeldBox> createState() => _HeldBoxState();
}

class _HeldBoxState extends State<_HeldBox> {
  bool _busy = false;
  Future<String?>? _code;

  @override
  void initState() {
    super.initState();
    if (widget.booking.money == 'held') _code = repo.myCheckinCode(widget.booking.id);
  }

  Future<void> _run(Future<void> Function() step) async {
    setState(() => _busy = true);
    try {
      await step();
    } catch (e) {
      if (mounted) showMessage(context, errorText(context, e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _pay() => _run(() async {
        final url = await repo.startPayment(widget.booking.id);
        await launchUrl(Uri.parse(url), webOnlyWindowName: '_self');
      });

  Future<void> _allGood() async {
    final t = AppLocalizations.of(context);
    if (!await confirmAction(context, title: t.releaseQuestion, body: t.releaseBody, action: t.releaseNow)) return;
    await _run(() async {
      await repo.releasePayment(widget.booking.id);
      widget.onChanged();
    });
  }

  Future<void> _problem() async {
    final done = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => _ProblemSheet(bookingId: widget.booking.id),
    );
    if (done == true) widget.onChanged();
  }

  @override
  Widget build(BuildContext context) {
    final t = AppLocalizations.of(context);
    final b = widget.booking;
    final amount = priceText(context, b.priceEgp);
    final started = !widget.slot.startsAt.isAfter(DateTime.now());

    final (IconData icon, Color ink, Color tint, String title, String body) = switch (b.money) {
      'awaiting' => (Icons.lock_clock_outlined, AppColors.nile, Colors.white, t.heldPayTitle(amount),
          t.heldPayBody(b.payDueAt == null ? '' : '${dayText(context, b.payDueAt!)} ${time(context, b.payDueAt!)}')),
      'held' => (Icons.verified_user_outlined, AppColors.nile, AppColors.nileTint, t.heldTitle, t.heldBody),
      'disputed' => (Icons.gavel_rounded, AppColors.amber, AppColors.amberTint, t.disputedTitle, t.disputedBody),
      'released' => (Icons.check_circle_outline, AppColors.nile, AppColors.nileTint, t.releasedTitle,
          b.status == BookingStatus.cancelled ? t.releasedLateBody : t.releasedBody),
      'refund_due' => (Icons.undo_rounded, AppColors.blue, AppColors.blueTint, t.refundComingTitle(amount),
          (widget.profile.instapay ?? '').isEmpty ? t.refundComingNoInstapay : t.refundComingBody(widget.profile.instapay!)),
      _ => (Icons.check_circle_outline, AppColors.nile, AppColors.nileTint, t.refundedTitle(amount), t.refundedBody),
    };

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: tint,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: b.money == 'awaiting' ? AppColors.nile : tint, width: 1.5),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Icon(icon, color: ink),
          const SizedBox(width: 8),
          Expanded(child: Text(title, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800))),
        ]),
        const SizedBox(height: 6),
        Text(body, style: const TextStyle(color: AppColors.body, height: 1.45)),
        if (b.money == 'awaiting') ...[
          const SizedBox(height: 12),
          FilledButton.icon(
            onPressed: _busy ? null : _pay,
            icon: const Icon(Icons.lock_outline_rounded),
            label: Text(t.payNow(amount)),
          ),
        ],
        if (b.money == 'held')
          FutureBuilder<String?>(
            future: _code,
            builder: (context, snap) {
              if (snap.connectionState != ConnectionState.done) return const SizedBox(height: 8);
              final code = snap.data;
              return Padding(
                padding: const EdgeInsets.only(top: 12),
                child: code == null
                    ? Row(children: [
                        const Icon(Icons.how_to_reg_outlined, size: 18, color: AppColors.nile),
                        const SizedBox(width: 6),
                        Text(t.checkedIn, style: const TextStyle(color: AppColors.nile, fontWeight: FontWeight.w700)),
                      ])
                    : Container(
                        width: double.infinity,
                        padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 16),
                        decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(12)),
                        child: Column(children: [
                          Text(t.checkinCodeLabel, style: const TextStyle(fontSize: 13, color: AppColors.muted)),
                          const SizedBox(height: 2),
                          Text(code,
                              textDirection: TextDirection.ltr,
                              style: const TextStyle(fontSize: 34, fontWeight: FontWeight.w800, letterSpacing: 10)),
                          Text(t.checkinCodeHelp,
                              textAlign: TextAlign.center, style: const TextStyle(fontSize: 13, color: AppColors.body)),
                        ]),
                      ),
              );
            },
          ),
        if (b.money == 'held' && started) ...[
          const SizedBox(height: 12),
          FilledButton(onPressed: _busy ? null : _allGood, child: Text(t.releaseNow)),
          const SizedBox(height: 6),
          OutlinedButton(onPressed: _busy ? null : _problem, child: Text(t.reportProblem)),
        ],
      ]),
    );
  }
}

class _ProblemSheet extends StatefulWidget {
  const _ProblemSheet({required this.bookingId});
  final String bookingId;

  @override
  State<_ProblemSheet> createState() => _ProblemSheetState();
}

class _ProblemSheetState extends State<_ProblemSheet> {
  String? _reason;
  final _note = TextEditingController();
  bool _busy = false;

  @override
  void dispose() {
    _note.dispose();
    super.dispose();
  }

  Future<void> _send() async {
    final t = AppLocalizations.of(context);
    if (_reason == null || (_reason != 'host_no_show' && _note.text.trim().length < 3)) {
      showMessage(context, t.problemNeedsReason);
      return;
    }
    setState(() => _busy = true);
    try {
      await repo.reportProblem(widget.bookingId, _reason!, _note.text.trim());
      if (mounted) {
        showMessage(context, t.problemSent);
        Navigator.pop(context, true);
      }
    } catch (e) {
      if (mounted) showMessage(context, errorText(context, e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = AppLocalizations.of(context);
    final reasons = {
      'host_no_show': t.problemHostNoShow,
      'not_as_described': t.problemNotAsDescribed,
      'other': t.reasonOther,
    };
    return Padding(
      padding: EdgeInsets.fromLTRB(20, 0, 20, 20 + MediaQuery.viewInsetsOf(context).bottom),
      child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text(t.reportProblem, style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w800)),
        const SizedBox(height: 6),
        Text(t.problemIntro, style: const TextStyle(color: AppColors.body, height: 1.45)),
        const SizedBox(height: 8),
        RadioGroup<String>(
          groupValue: _reason,
          onChanged: (v) => setState(() => _reason = v),
          child: Column(children: [
            for (final e in reasons.entries)
              RadioListTile<String>(value: e.key, title: Text(e.value), contentPadding: EdgeInsets.zero),
          ]),
        ),
        TextField(
          controller: _note,
          maxLength: 500,
          maxLines: 3,
          decoration: InputDecoration(labelText: _reason == 'host_no_show' ? t.cancelNoteOptional : t.problemWhatHappened),
        ),
        const SizedBox(height: 8),
        FilledButton(onPressed: _busy ? null : _send, child: Text(t.problemSend)),
      ]),
    );
  }
}

/// The guest's check-in code for a booking paid directly to the host.
class _CheckinCard extends StatelessWidget {
  const _CheckinCard({required this.bookingId});
  final String bookingId;

  @override
  Widget build(BuildContext context) {
    final t = AppLocalizations.of(context);
    return FutureBuilder<String?>(
      future: repo.myCheckinCode(bookingId),
      builder: (context, snap) {
        if (snap.connectionState != ConnectionState.done || snap.hasError) return const SizedBox.shrink();
        final code = snap.data;
        return Container(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          decoration: BoxDecoration(color: AppColors.lampTint, borderRadius: BorderRadius.circular(16)),
          child: code == null
              ? Row(children: [
                  const Icon(Icons.how_to_reg_outlined, color: AppColors.nile),
                  const SizedBox(width: 8),
                  Text(t.checkedIn, style: const TextStyle(color: AppColors.nile, fontWeight: FontWeight.w800)),
                ])
              : Row(children: [
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(t.checkinCodeLabel, style: const TextStyle(fontWeight: FontWeight.w800)),
                      const SizedBox(height: 2),
                      Text(t.checkinCodeHelp, style: const TextStyle(fontSize: 13, color: AppColors.body, height: 1.4)),
                    ]),
                  ),
                  const SizedBox(width: 12),
                  Text(code,
                      textDirection: TextDirection.ltr,
                      style: const TextStyle(fontSize: 28, fontWeight: FontWeight.w800, letterSpacing: 6)),
                ]),
        );
      },
    );
  }
}

/// One of the three quick facts under the title.
class _FactTile extends StatelessWidget {
  const _FactTile({required this.icon, required this.label, required this.value, this.dark = false});
  final IconData icon;
  final String label;
  final String value;
  final bool dark;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.fromLTRB(12, 12, 12, 12),
        decoration: BoxDecoration(color: dark ? AppColors.glove : Colors.white, borderRadius: BorderRadius.circular(22)),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Container(
            width: 30,
            height: 30,
            decoration: BoxDecoration(color: dark ? AppColors.lamp : AppColors.gloveTint, shape: BoxShape.circle),
            child: Icon(icon, size: 16, color: AppColors.ink),
          ),
          const SizedBox(height: 10),
          Text(label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 12, color: dark ? const Color(0xFFD9D7FA) : AppColors.muted, fontWeight: FontWeight.w500)),
          const SizedBox(height: 2),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: AlignmentDirectional.centerStart,
            child: Text(value,
                maxLines: 1,
                style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: dark ? Colors.white : AppColors.ink)),
          ),
        ]),
      );
}

/// Three short steps from request to the day, and the promise that matters most when booking.
class _HowItGoes extends StatelessWidget {
  const _HowItGoes({required this.slot});
  final Slot slot;

  @override
  Widget build(BuildContext context) {
    final t = AppLocalizations.of(context);
    final steps = [
      t.howStepRequest,
      if (slot.kind != SlotKind.cover && slot.priceEgp > 0) t.howStepPay,
      if (slot.kind != SlotKind.cover) t.howStepCode else t.howStepCover,
    ];
    return Container(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
      decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(24)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(t.howBookingTitle, style: const TextStyle(fontSize: 15.5, fontWeight: FontWeight.w700)),
        const SizedBox(height: 10),
        for (final (i, step) in steps.indexed)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Row(children: [
              Container(
                width: 24,
                height: 24,
                alignment: Alignment.center,
                decoration: const BoxDecoration(color: AppColors.gloveTint, shape: BoxShape.circle),
                child: Text('${i + 1}', style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: AppColors.glove)),
              ),
              const SizedBox(width: 10),
              Expanded(child: Text(step, style: const TextStyle(fontSize: 14, height: 1.45, color: AppColors.body))),
            ]),
          ),
        const SizedBox(height: 4),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          decoration: BoxDecoration(color: AppColors.nileTint, borderRadius: BorderRadius.circular(14)),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            const Icon(Icons.shield_outlined, size: 18, color: AppColors.nile),
            const SizedBox(width: 8),
            Expanded(
              child: Text(t.promiseRefund, style: const TextStyle(fontSize: 13.5, height: 1.45, color: AppColors.ink)),
            ),
          ]),
        ),
      ]),
    );
  }
}
