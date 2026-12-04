import 'package:flutter/material.dart';

import 'package:dentpass/data/models.dart';
import 'package:dentpass/data/repo.dart';
import 'package:dentpass/l10n/app_localizations.dart';
import 'package:dentpass/screens/admin_screen.dart';
import 'package:dentpass/screens/manage_slot_screen.dart';
import 'package:dentpass/screens/member_screen.dart';
import 'package:dentpass/screens/slot_detail_screen.dart';
import 'package:dentpass/theme.dart';
import 'package:dentpass/ui/format.dart';
import 'package:dentpass/ui/widgets.dart';

class NotificationsScreen extends StatefulWidget {
  const NotificationsScreen({super.key, required this.profile});
  final Profile profile;

  @override
  State<NotificationsScreen> createState() => _NotificationsScreenState();
}

class _NotificationsScreenState extends State<NotificationsScreen> {
  late Future<List<AppNotification>> _items = _fetch();

  Future<List<AppNotification>> _fetch() async {
    final items = await repo.notifications();
    if (items.any((n) => !n.read)) await repo.markAllRead();
    return items;
  }

  String _text(AppLocalizations t, AppNotification n) => switch (n.type) {
        'booking_requested' => t.nRequested(n.slotTitle),
        'booking_accepted' => t.nAccepted(n.slotTitle),
        'booking_declined' => t.nDeclined(n.slotTitle),
        'booking_cancelled' => t.nCancelled(n.slotTitle),
        'verification_approved' => t.nApproved,
        'verification_rejected' => t.nRejected,
        'slot_updated' => t.nUpdated(n.slotTitle),
        'slot_cancelled' => t.nSlotCancelled(n.slotTitle),
        'review_received' => t.nReview(n.slotTitle),
        'account_suspended' => t.nSuspended,
        'account_reinstated' => t.nReinstated,
        'reminder' => t.nReminder(n.slotTitle),
        'host_reminder' => t.nHostReminder(n.slotTitle),
        'new_slot' => t.nNewSlot(n.slotTitle),
        'waitlist_spot' => t.nWaitlistSpot(n.slotTitle),
        'report_received' => t.nReport,
        'booking_paid' => t.nPaid(n.slotTitle),
        'booking_expired' => t.nExpired(n.slotTitle),
        'slot_cancelled_by_host' => t.nSlotCancelledByHost(n.slotTitle),
        'slot_changed_confirm' => t.nChangedConfirm(n.slotTitle),
        'booking_released' => t.nReleased(n.slotTitle),
        'refund_confirmed' => t.nRefundConfirmed(n.slotTitle),
        'strike_host' => t.nStrikeHost,
        'paused_host' => t.nPausedHost,
        'strike_guest' => t.nStrikeGuest,
        'paused_guest' => t.nPausedGuest,
        'member_strike' => t.nMemberStrike,
        'pause_lifted' => t.nPauseLifted,
        'booking_accepted_pay' => t.nAcceptedPay(n.slotTitle),
        'payment_received' => t.nPaymentReceived(n.slotTitle),
        'payment_missed' => t.nPaymentMissed(n.slotTitle),
        'checked_in' => t.nCheckedIn(n.slotTitle),
        'payment_released' => t.nPaymentReleased(n.slotTitle),
        'payout_sent' => t.nPayoutSent(n.slotTitle),
        'payment_disputed' => t.nPaymentDisputed(n.slotTitle),
        'dispute_closed' => t.nDisputeClosed(n.slotTitle),
        'refund_coming' => t.nRefundComing(n.slotTitle),
        'refund_sent' => t.nRefundSent(n.slotTitle),
        'payout_details_changed' => t.nPayoutDetailsChanged,
        'dispute_opened' || 'dispute_reply' => t.nDisputeAdmin(n.slotTitle),
        'refund_to_send' => t.nRefundToSend(n.slotTitle),
        'payout_to_send' => t.nPayoutToSend(n.slotTitle),
        'payment_problem' => t.nPaymentProblem,
        _ => t.nGeneric,
      };

  /// Each kind of news has its own picture and colour, so the list can be read at a glance.
  (IconData, Color, Color) _look(String type) => switch (type) {
        'booking_accepted' || 'verification_approved' || 'account_reinstated' =>
          (Icons.check_circle_outline, AppColors.nile, AppColors.nileTint),
        'booking_paid' => (Icons.payments_outlined, AppColors.nile, AppColors.nileTint),
        'booking_requested' => (Icons.inbox_outlined, AppColors.amber, AppColors.amberTint),
        'booking_declined' || 'booking_cancelled' || 'slot_cancelled' || 'slot_cancelled_by_host' || 'booking_released' || 'verification_rejected' || 'account_suspended' =>
          (Icons.cancel_outlined, AppColors.danger, AppColors.dangerTint),
        'booking_expired' => (Icons.timer_off_outlined, AppColors.body, AppColors.track),
        'slot_changed_confirm' => (Icons.event_repeat_outlined, AppColors.amber, AppColors.amberTint),
        'booking_accepted_pay' => (Icons.lock_clock_outlined, AppColors.nile, AppColors.nileTint),
        'payment_received' || 'checked_in' || 'payment_released' || 'payout_sent' || 'refund_sent' =>
          (Icons.verified_user_outlined, AppColors.nile, AppColors.nileTint),
        'payment_missed' => (Icons.timer_off_outlined, AppColors.danger, AppColors.dangerTint),
        'payment_disputed' || 'dispute_opened' || 'dispute_reply' || 'dispute_closed' || 'payment_problem' =>
          (Icons.gavel_rounded, AppColors.amber, AppColors.amberTint),
        'refund_coming' || 'refund_to_send' || 'payout_to_send' => (Icons.payments_outlined, AppColors.blue, AppColors.blueTint),
        'payout_details_changed' => (Icons.shield_outlined, AppColors.amber, AppColors.amberTint),
        'refund_confirmed' || 'pause_lifted' => (Icons.check_circle_outline, AppColors.nile, AppColors.nileTint),
        'strike_host' || 'strike_guest' || 'member_strike' => (Icons.warning_amber_rounded, AppColors.amber, AppColors.amberTint),
        'paused_host' || 'paused_guest' => (Icons.pause_circle_outline, AppColors.danger, AppColors.dangerTint),
        'reminder' || 'host_reminder' => (Icons.alarm_rounded, AppColors.blue, AppColors.blueTint),
        'waitlist_spot' => (Icons.event_available_outlined, AppColors.nile, AppColors.nileTint),
        'slot_updated' => (Icons.edit_calendar_outlined, AppColors.blue, AppColors.blueTint),
        'review_received' => (Icons.star_rounded, Stars.gold, AppColors.amberTint),
        'new_slot' => (Icons.campaign_outlined, AppColors.nile, AppColors.nileTint),
        'report_received' => (Icons.flag_outlined, AppColors.danger, AppColors.dangerTint),
        _ => (Icons.notifications_none, AppColors.muted, AppColors.track),
      };

  bool _canOpen(AppNotification n) =>
      n.type == 'review_received' || (n.type == 'report_received' && widget.profile.isAdmin) ||
      (_adminMoney.contains(n.type) && widget.profile.isAdmin) || n.slotId != null;

  static const _adminMoney = {'dispute_opened', 'dispute_reply', 'refund_to_send', 'payout_to_send', 'payment_problem'};

  void _open(AppNotification n) {
    final slotId = n.slotId;
    final Widget screen;
    if (n.type == 'review_received') {
      screen = MemberScreen(userId: widget.profile.id, viewer: widget.profile);
    } else if (n.type == 'report_received') {
      screen = const AdminScreen(initialTab: 4);
    } else if (_adminMoney.contains(n.type) && widget.profile.isAdmin) {
      screen = const AdminScreen(initialTab: 7);
    } else if (slotId == null) {
      return;
    } else if (n.type == 'booking_requested' || n.type == 'booking_cancelled' || n.type == 'host_reminder' || n.type == 'booking_paid' || n.type == 'refund_confirmed' ||
        n.type == 'payment_released' || n.type == 'payout_sent' || n.type == 'payment_disputed') {
      screen = ManageSlotScreen(slotId: slotId, profile: widget.profile);
    } else {
      screen = SlotDetailScreen(slotId: slotId, profile: widget.profile);
    }
    Navigator.push(context, MaterialPageRoute(builder: (_) => screen));
  }

  @override
  Widget build(BuildContext context) {
    final t = AppLocalizations.of(context);
    return Scaffold(
      appBar: AppBar(title: Text(t.notifications, style: const TextStyle(fontWeight: FontWeight.w800))),
      body: FutureBuilder<List<AppNotification>>(
        future: _items,
        builder: (context, snap) {
          if (snap.hasError) {
            return ErrorView(error: snap.error!, onRetry: () => setState(() => _items = _fetch()));
          }
          if (!snap.hasData) return const LoadingView();
          final items = snap.data!;
          if (items.isEmpty) return EmptyView(text: t.noNotifications);
          return ListView.separated(
            itemCount: items.length,
            separatorBuilder: (_, i) => const Divider(),
            itemBuilder: (context, i) {
              final n = items[i];
              return ListTile(
                contentPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 6),
                leading: Builder(builder: (_) {
                  final (icon, fg, bg) = _look(n.type);
                  return Badge(
                    isLabelVisible: !n.read,
                    smallSize: 10,
                    backgroundColor: AppColors.danger,
                    child: CircleAvatar(radius: 21, backgroundColor: bg, child: Icon(icon, color: fg, size: 22)),
                  );
                }),
                title: Text(_text(t, n),
                    style: TextStyle(fontSize: 15, fontWeight: n.read ? FontWeight.w500 : FontWeight.w700)),
                subtitle: Text('${dayText(context, n.createdAt)} ${time(context, n.createdAt)}'),
                onTap: _canOpen(n) ? () => _open(n) : null,
              );
            },
          );
        },
      ),
    );
  }
}
