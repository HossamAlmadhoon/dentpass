import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:url_launcher/url_launcher.dart';

import 'package:dentpass/data/areas.dart';
import 'package:dentpass/data/models.dart';
import 'package:dentpass/data/repo.dart';
import 'package:dentpass/l10n/app_localizations.dart';
import 'package:dentpass/theme.dart';
import 'package:dentpass/ui/format.dart';
import 'package:dentpass/ui/kinds.dart';

/// Turns a server error into a sentence the user can act on.
/// Unknown errors keep the technical detail on a second line, so testers can report it.
String errorText(BuildContext context, Object e) {
  final t = AppLocalizations.of(context);
  final String raw = switch (e) {
    PostgrestException(:final message) => message,
    AuthException(:final message) => message,
    StorageException(:final message) => message,
    _ => e.toString(),
  };
  final msg = raw.toLowerCase();
  if (msg.contains('slot full')) return t.errSlotFull;
  if (msg.contains('use cancel')) return t.errUseCancel;
  if (msg.contains('pay in the app')) return t.errPayInApp;
  if (msg.contains('payment window over')) return t.errPayWindowOver;
  if (msg.contains('payments not set up')) return t.errPaymentsNotSetUp;
  if (msg.contains('nothing to pay')) return t.errNothingToPay;
  if (msg.contains('too late to report')) return t.errTooLateToReport;
  if (msg.contains('not started')) return t.errNotStarted;
  if (msg.contains('already replied')) return t.errAlreadyReplied;
  if (msg.contains('reference needed')) return t.errReferenceNeeded;
  if (msg.contains('payout details just changed')) return t.errPayoutJustChanged;
  if (msg.contains('no payout details')) return t.noPayoutDetails;
  if (msg.contains('money pending')) return t.errMoneyPending;
  if (msg.contains('not now')) return t.errCheckInNotNow;
  if (msg.contains('nothing to') || msg.contains('not due')) return t.errChangedMeanwhile;
  if (msg.contains('reason needed')) return t.cancelReasonNeeded;
  if (msg.contains('slot cancelled')) return t.errSlotCancelled;
  if (msg.contains('too close to start')) return t.errTooClose;
  if (msg.contains('locked after acceptance')) return t.errLocked;
  if (msg.contains('only one change')) return t.errOneChange;
  if (msg.contains('booking paused')) return t.errBookingPaused;
  if (msg.contains('posting paused')) return t.errPostingPaused;
  if (msg.contains('cannot confirm')) return t.errCannotConfirm;
  if (msg.contains('already booked')) return t.errAlreadyBooked;
  if (msg.contains('slot closed')) return t.errSlotClosed;
  if (msg.contains('role mismatch')) return t.errRoleMismatch;
  if (msg.contains('invalid login')) return t.wrongLogin;
  if (msg.contains('already registered') || msg.contains('already been registered')) return t.errEmailTaken;
  if (msg.contains('email not confirmed')) return t.errEmailNotConfirmed;
  // Our own limits per person (posts, requests, reports, alerts) vs. the email service's limit
  if (msg.contains('too many requests') || msg.contains('too many alerts')) return t.errTooMany;
  if (msg.contains('rate limit') || msg.contains('too many')) return t.errEmailLimit;
  if (msg.contains('sending') && msg.contains('email')) return t.errEmailSend;
  if (msg.contains('should be different')) return t.errSamePassword;
  if (msg.contains('capacity below accepted')) return t.errCapacityBelowAccepted;
  if (msg.contains('already started')) return t.errAlreadyStarted;
  if (msg.contains('slot already happened')) return t.errSlotHappened;
  if (msg.contains('time in the past')) return t.errTimeInPast;
  if (msg.contains('month not over')) return t.errMonthNotOver;
  if (msg.contains('already answered') || msg.contains('cannot cancel') || msg.contains('invalid status change')) {
    return t.errChangedMeanwhile;
  }
  if (msg.contains('not finished')) return t.errNotFinished;
  if (e is StorageException) return '${t.errUpload}\n($raw)';
  if (e is AuthRetryableFetchException || msg.contains('failed to fetch') || msg.contains('socket')) {
    return t.errGeneric;
  }
  return raw.isEmpty ? t.errGeneric : '${t.errGeneric}\n($raw)';
}

void showMessage(BuildContext context, String text) {
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(text)));
}

Future<void> callNumber(String phone) => launchUrl(Uri(scheme: 'tel', path: phone));

/// Egyptian mobile numbers (01xxxxxxxxx) become wa.me/201xxxxxxxxx.
Future<void> openWhatsApp(String phone) {
  var digits = phone.replaceAll(RegExp(r'[^0-9]'), '');
  if (digits.startsWith('0')) digits = '20${digits.substring(1)}';
  return launchUrl(Uri.parse('https://wa.me/$digits'), mode: LaunchMode.externalApplication);
}

class LoadingView extends StatelessWidget {
  const LoadingView({super.key});

  @override
  Widget build(BuildContext context) => const Center(child: CircularProgressIndicator());
}

class ErrorView extends StatelessWidget {
  const ErrorView({super.key, required this.error, required this.onRetry});
  final Object error;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final t = AppLocalizations.of(context);
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(errorText(context, error), textAlign: TextAlign.center, style: const TextStyle(fontSize: 16)),
            const SizedBox(height: 16),
            OutlinedButton(onPressed: onRetry, child: Text(t.retry)),
          ],
        ),
      ),
    );
  }
}

class EmptyView extends StatelessWidget {
  const EmptyView({super.key, required this.text, this.actionLabel, this.onAction, this.icon = Icons.event_available_outlined});
  final String text;
  final String? actionLabel;
  final VoidCallback? onAction;

  /// Shown on a blush tile above the text; null for none.
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 36),
      child: Column(
        children: [
          if (icon != null) ...[
            IconTile(icon: icon!, size: 84, color: AppColors.soft),
            const SizedBox(height: 18),
          ],
          Text(text, textAlign: TextAlign.center, style: const TextStyle(fontSize: 16, height: 1.5, color: AppColors.body)),
          if (actionLabel != null) ...[
            const SizedBox(height: 18),
            ActionButton(label: actionLabel!, onTap: onAction, filled: true),
          ],
        ],
      ),
    );
  }
}

class StatusChip extends StatelessWidget {
  const StatusChip({super.key, required this.status, this.forHost = false, this.cancelledBy});
  final BookingStatus status;

  /// For cancelled bookings: who cancelled (guest, host or system).
  final String? cancelledBy;

  /// The host sees "New" for requests waiting on them, not "Waiting for the host".
  final bool forHost;

  @override
  Widget build(BuildContext context) {
    final t = AppLocalizations.of(context);
    final (bg, fg) = switch (status) {
      BookingStatus.pending => (AppColors.amberTint, AppColors.amber),
      BookingStatus.accepted => (AppColors.nileTint, AppColors.nile),
      BookingStatus.declined => (AppColors.dangerTint, AppColors.danger),
      BookingStatus.cancelled || BookingStatus.expired => (AppColors.track, AppColors.body),
    };
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(999)),
      child: Text(
          forHost && status == BookingStatus.pending
              ? t.newRequest
              : status == BookingStatus.cancelled && cancelledBy == 'host'
                  ? t.statusCancelledByHost
                  : status == BookingStatus.cancelled && cancelledBy == 'system'
                      ? t.statusReleased
                      : statusName(t, status),
          style: TextStyle(color: fg, fontSize: 13, fontWeight: FontWeight.w700)),
    );
  }
}

/// A row of "label  value" used on detail screens.
class FactRow extends StatelessWidget {
  const FactRow({super.key, required this.label, required this.value, this.note, this.noteColor});
  final String label;
  final String value;

  /// A smaller line under the value.
  final String? note;
  final Color? noteColor;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 14),
      decoration: const BoxDecoration(border: Border(bottom: BorderSide(color: AppColors.line))),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(width: 80, child: Text(label, style: const TextStyle(fontSize: 14, color: AppColors.muted))),
          const SizedBox(width: 12),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(value, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600, height: 1.4)),
              if (note != null)
                Padding(
                  padding: const EdgeInsets.only(top: 2),
                  child: Text(note!, style: TextStyle(fontSize: 13, height: 1.4, color: noteColor ?? AppColors.muted)),
                ),
            ]),
          ),
        ],
      ),
    );
  }
}

String availabilityText(AppLocalizations t, Slot s) {
  if (s.kind == SlotKind.cover) return t.openForOffers;
  if (s.isFull) return t.full;
  return t.placesLeft(s.placesLeft);
}

String priceText(BuildContext context, int amount) {
  final t = AppLocalizations.of(context);
  return amount == 0 ? t.free : t.priceEgp(money(context, amount));
}

/// A slot's picture: the host's first photo, or the kind's scene from the clinic drawing on
/// its own soft colour, over a faint dot grid like a chart.
class SlotMedia extends StatelessWidget {
  const SlotMedia({super.key, required this.slot, this.radius = 18, this.artScale = 0.86});
  final Slot slot;
  final double radius;
  final double artScale;

  @override
  Widget build(BuildContext context) {
    final ks = kindStyle(slot.kind);
    final plain = LayoutBuilder(
      builder: (context, c) => CustomPaint(
        painter: _DotGrid(color: ks.ink.withValues(alpha: 0.12)),
        child: Container(
          color: Colors.transparent,
          alignment: AlignmentDirectional.bottomEnd,
          padding: EdgeInsets.fromLTRB(c.maxHeight * 0.06, c.maxHeight * 0.06, c.maxHeight * 0.06, 0),
          child: Image.asset(ks.art, height: c.maxHeight * artScale, fit: BoxFit.contain, gaplessPlayback: true),
        ),
      ),
    );
    return ClipRRect(
      borderRadius: BorderRadius.circular(radius),
      child: ColoredBox(
        color: ks.tint,
        child: slot.photoPaths.isEmpty
            ? plain
            : Image.network(
                repo.photoUrl(slot.photoPaths.first),
                fit: BoxFit.cover,
                width: double.infinity,
                height: double.infinity,
                errorBuilder: (context, error, stack) => plain,
              ),
      ),
    );
  }
}

class _DotGrid extends CustomPainter {
  const _DotGrid({required this.color});
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final p = Paint()..color = color;
    const gap = 14.0;
    for (var y = gap / 2; y < size.height; y += gap) {
      for (var x = gap / 2; x < size.width; x += gap) {
        canvas.drawCircle(Offset(x, y), 1.1, p);
      }
    }
  }

  @override
  bool shouldRepaint(covariant _DotGrid old) => old.color != color;
}

/// A round badge holding one icon.
class IconTile extends StatelessWidget {
  const IconTile({super.key, required this.icon, this.size = 46, this.color = Colors.white, this.iconColor = AppColors.brand});
  final IconData icon;
  final double size;
  final Color color;
  final Color iconColor;

  @override
  Widget build(BuildContext context) => Container(
        width: size,
        height: size,
        decoration: BoxDecoration(color: color, shape: BoxShape.circle),
        child: Icon(icon, size: size * 0.48, color: iconColor),
      );
}

/// A small label over a picture.
class GlassTag extends StatelessWidget {
  const GlassTag({super.key, required this.child, this.dark = false});
  final Widget child;
  final bool dark;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
        decoration: BoxDecoration(
          color: dark ? AppColors.brand : Colors.white.withValues(alpha: 0.94),
          borderRadius: BorderRadius.circular(10),
        ),
        child: DefaultTextStyle.merge(
          style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: dark ? Colors.white : AppColors.ink),
          child: child,
        ),
      );
}

/// A small label naming a slot's kind, in that kind's colour, with its icon.
class TagPill extends StatelessWidget {
  const TagPill({super.key, required this.kind});
  final SlotKind kind;

  @override
  Widget build(BuildContext context) {
    final ks = kindStyle(kind);
    return Container(
      padding: const EdgeInsetsDirectional.fromSTEB(6, 3, 9, 3),
      decoration: BoxDecoration(color: ks.tint, borderRadius: BorderRadius.circular(8)),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        Icon(ks.icon, size: 14, color: ks.ink),
        const SizedBox(width: 5),
        Text(kindName(AppLocalizations.of(context), kind),
            style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: ks.ink)),
      ]),
    );
  }
}

/// A slot as a card: the picture, a kind label, the date and time, the title, then the host,
/// the price and a way in. [compact] is a row for lists.
class SlotCard extends StatelessWidget {
  const SlotCard({super.key, required this.slot, required this.onTap, this.trailing, this.distanceKm, this.compact = false});
  final Slot slot;
  final VoidCallback onTap;
  final Widget? trailing;
  final double? distanceKm;
  final bool compact;

  String _meta(BuildContext context) {
    final t = AppLocalizations.of(context);
    return [
      slot.hostName,
      areaName(context, slot.area),
      if (distanceKm != null) t.kmAway(distanceKm!.toStringAsFixed(1)),
    ].where((s) => s.isNotEmpty).join(Localizations.localeOf(context).languageCode == 'ar' ? '، ' : ', ');
  }

  @override
  Widget build(BuildContext context) => compact ? _row(context) : _card(context);

  Widget _when(BuildContext context, {double size = 13}) {
    final style = TextStyle(fontSize: size, color: AppColors.muted);
    return Wrap(spacing: 12, runSpacing: 2, crossAxisAlignment: WrapCrossAlignment.center, children: [
      Text('${dayLabel(context, slot.startsAt)} ${dayOfMonth(context, slot.startsAt)} ${monthShort(context, slot.startsAt)}',
          style: style),
      Row(mainAxisSize: MainAxisSize.min, children: [
        Icon(Icons.schedule_rounded, size: size + 2, color: AppColors.muted),
        const SizedBox(width: 4),
        Text(time(context, slot.startsAt), style: style),
      ]),
    ]);
  }

  Widget _card(BuildContext context) {
    final t = AppLocalizations.of(context);
    final few = slot.kind != SlotKind.cover && !slot.isFull && slot.placesLeft <= 1;
    return Material(
      color: Colors.white,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20), side: const BorderSide(color: AppColors.line)),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            AspectRatio(
              aspectRatio: 16 / 9,
              child: Stack(fit: StackFit.expand, children: [
                Hero(tag: 'slot-media-${slot.id}', child: SlotMedia(slot: slot, radius: 14)),
                PositionedDirectional(
                  bottom: 12,
                  start: 12,
                  child: GlassTag(
                    dark: few,
                    child: Text(availabilityText(t, slot), style: TextStyle(color: few ? AppColors.accent : null)),
                  ),
                ),
              ]),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(4, 14, 4, 0),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Wrap(spacing: 10, runSpacing: 6, crossAxisAlignment: WrapCrossAlignment.center, children: [
                  TagPill(kind: slot.kind),
                  _when(context),
                ]),
                const SizedBox(height: 10),
                Text(slot.title,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 19, fontWeight: FontWeight.w600, height: 1.45)),
                const SizedBox(height: 4),
                Row(children: [
                  Flexible(
                    child: Text(_meta(context),
                        maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 13.5, color: AppColors.body)),
                  ),
                  if (slot.hostName.isNotEmpty) ...[
                    const SizedBox(width: 6),
                    RatingLine(rating: slot.hostRating, count: slot.hostReviews, compact: true),
                  ],
                ]),
                if (trailing != null) ...[const SizedBox(height: 10), trailing!],
                const SizedBox(height: 14),
                Row(children: [
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(priceText(context, slot.priceEgp), style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
                      if (slot.negotiable)
                        Text(t.negotiable, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w500, color: AppColors.nile)),
                    ]),
                  ),
                  // The whole card opens the slot; this pill just makes it obvious
                  ExcludeSemantics(child: ActionButton(label: t.viewSlot, onTap: onTap, small: true)),
                ]),
              ]),
            ),
          ]),
        ),
      ),
    );
  }

  Widget _row(BuildContext context) {
    final t = AppLocalizations.of(context);
    return Material(
      color: Colors.white,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18), side: const BorderSide(color: AppColors.line)),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(10),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            SizedBox(width: 84, height: 84, child: SlotMedia(slot: slot, radius: 14, artScale: 0.92)),
            const SizedBox(width: 12),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Row(children: [
                  TagPill(kind: slot.kind),
                  const SizedBox(width: 8),
                  Flexible(child: _when(context, size: 12)),
                ]),
                const SizedBox(height: 6),
                Text(slot.title,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 15.5, fontWeight: FontWeight.w600, height: 1.4)),
                const SizedBox(height: 2),
                Text(_meta(context),
                    maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12.5, color: AppColors.muted)),
                const SizedBox(height: 6),
                Row(children: [
                  Expanded(
                    child: trailing ??
                        Text(availabilityText(t, slot),
                            style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w500, color: AppColors.body)),
                  ),
                  Text(priceText(context, slot.priceEgp), style: const TextStyle(fontSize: 14.5, fontWeight: FontWeight.w700)),
                ]),
              ]),
            ),
          ]),
        ),
      ),
    );
  }
}

/// The way into the next step: a rounded button whose words end with an arrow.
/// [filled] is navy with white words; otherwise white with a thin border.
/// [small] is a plain link-like "Details →" for inside cards.
class ActionButton extends StatelessWidget {
  const ActionButton({
    super.key,
    required this.label,
    required this.onTap,
    this.filled = false,
    this.small = false,
    this.icon = Icons.arrow_forward_rounded,
  });
  final String label;
  final VoidCallback? onTap;
  final bool filled;
  final bool small;

  /// Turns to face the reading direction by itself.
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    if (small) {
      return InkWell(
        borderRadius: BorderRadius.circular(10),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 8),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            Text(label, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: AppColors.brand)),
            const SizedBox(width: 6),
            Icon(icon, size: 17, color: AppColors.brand),
          ]),
        ),
      );
    }
    final enabled = onTap != null;
    final fg = !enabled ? AppColors.muted : (filled ? Colors.white : AppColors.brand);
    return Material(
      color: !enabled ? AppColors.track : (filled ? AppColors.brand : Colors.white),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: filled ? BorderSide.none : const BorderSide(color: AppColors.field, width: 1.3),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: SizedBox(
          height: 54,
          child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
            Flexible(
              child: Text(label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600, color: fg)),
            ),
            const SizedBox(width: 10),
            Icon(icon, size: 19, color: filled && enabled ? AppColors.accent : fg),
          ]),
        ),
      ),
    );
  }
}

/// A short label above a title: an aqua bar, then the words.
class Eyebrow extends StatelessWidget {
  const Eyebrow({super.key, required this.label, this.onDark = false});
  final String label;
  final bool onDark;

  @override
  Widget build(BuildContext context) => Row(mainAxisSize: MainAxisSize.min, children: [
        Container(
          width: 3,
          height: 16,
          decoration: BoxDecoration(color: AppColors.accent, borderRadius: BorderRadius.circular(2)),
        ),
        const SizedBox(width: 8),
        Flexible(
          child: Text(label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w500, color: onDark ? const Color(0xFFCFDCE8) : AppColors.body)),
        ),
      ]);
}

/// A headline with a curved aqua smile line under one word. [mark] must appear in [text];
/// if it does not, the headline shows plain.
class SmileTitle extends StatelessWidget {
  const SmileTitle({super.key, required this.text, required this.mark, this.size = 30, this.color = AppColors.ink});
  final String text;
  final String mark;
  final double size;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final style = TextStyle(fontSize: size, fontWeight: FontWeight.w600, height: 1.5, color: color);
    final i = mark.isEmpty ? -1 : text.indexOf(mark);
    if (i < 0) return Text(text, style: style);
    return Text.rich(
      TextSpan(style: style, children: [
        TextSpan(text: text.substring(0, i)),
        WidgetSpan(
          alignment: PlaceholderAlignment.baseline,
          baseline: TextBaseline.alphabetic,
          child: CustomPaint(
            foregroundPainter: _Smile(size: size),
            child: Text(mark, style: style.copyWith(color: AppColors.brand)),
          ),
        ),
        TextSpan(text: text.substring(i + mark.length)),
      ]),
    );
  }
}

/// The smile line: a soft curve under a word, thicker in the middle like a smile.
class _Smile extends CustomPainter {
  const _Smile({required this.size});
  final double size;

  @override
  void paint(Canvas canvas, Size box) {
    final y = box.height * 0.86;
    final dip = size * 0.22;
    final path = Path()
      ..moveTo(box.width * 0.02, y)
      ..quadraticBezierTo(box.width / 2, y + dip * 2, box.width * 0.98, y)
      ..quadraticBezierTo(box.width / 2, y + dip * 1.35, box.width * 0.02, y)
      ..close();
    canvas.drawPath(path, Paint()..color = AppColors.accent);
  }

  @override
  bool shouldRepaint(covariant _Smile old) => old.size != size;
}

/// Pick a photo from the gallery or camera. Shows whether one is already added.
class PhotoPickTile extends StatelessWidget {
  const PhotoPickTile({super.key, required this.label, required this.hasPhoto, required this.onPicked});
  final String label;
  final bool hasPhoto;
  final ValueChanged<XFile> onPicked;

  Future<void> _pick(BuildContext context) async {
    final source = await showModalBottomSheet<ImageSource>(
      context: context,
      builder: (ctx) => SafeArea(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          ListTile(
            leading: const Icon(Icons.photo_camera_outlined),
            title: Text(AppLocalizations.of(ctx).camera),
            onTap: () => Navigator.pop(ctx, ImageSource.camera),
          ),
          ListTile(
            leading: const Icon(Icons.photo_library_outlined),
            title: Text(AppLocalizations.of(ctx).gallery),
            onTap: () => Navigator.pop(ctx, ImageSource.gallery),
          ),
        ]),
      ),
    );
    if (source == null) return;
    final file = await ImagePicker().pickImage(source: source, imageQuality: 80, maxWidth: 1600);
    if (file != null) onPicked(file);
  }

  @override
  Widget build(BuildContext context) {
    final t = AppLocalizations.of(context);
    return Material(
      color: hasPhoto ? AppColors.nileTint : Colors.white,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(color: hasPhoto ? AppColors.nile : AppColors.field, width: 1.5),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: () => _pick(context),
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Row(children: [
            Icon(hasPhoto ? Icons.check_circle : Icons.add_a_photo_outlined,
                color: hasPhoto ? AppColors.nile : AppColors.muted),
            const SizedBox(width: 12),
            Expanded(child: Text(label, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600))),
            Text(hasPhoto ? t.photoAdded : t.addPhoto,
                style: TextStyle(fontSize: 13, color: hasPhoto ? AppColors.nile : AppColors.muted)),
          ]),
        ),
      ),
    );
  }
}

class SectionTitle extends StatelessWidget {
  const SectionTitle(this.text, {super.key});
  final String text;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: 10),
        child: Text(text, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
      );
}

/// "★ 4.8 (12)", or "New" for someone without ratings yet.
class RatingLine extends StatelessWidget {
  const RatingLine({super.key, required this.rating, required this.count, this.compact = false});
  final double? rating;
  final int count;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final t = AppLocalizations.of(context);
    final size = compact ? 12.5 : 14.0;
    if (count == 0 || rating == null) {
      return Text(t.newHost, style: TextStyle(fontSize: size, fontWeight: FontWeight.w600, color: AppColors.muted));
    }
    return Row(mainAxisSize: MainAxisSize.min, children: [
      Icon(Icons.star_rounded, size: size + 3, color: const Color(0xFFB7791F)),
      const SizedBox(width: 2),
      Text('${rating!.toStringAsFixed(1)} ($count)',
          style: TextStyle(fontSize: size, fontWeight: FontWeight.w700, color: AppColors.ink)),
    ]);
  }
}

/// A small heading above a group in a list, like "Upcoming" and "Past".
class ListHeading extends StatelessWidget {
  const ListHeading(this.text, {super.key});
  final String text;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(top: 4, bottom: 10),
        child: Text(text, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: AppColors.body)),
      );
}

/// Five stars, filled to the rating (halves included).
class Stars extends StatelessWidget {
  const Stars({super.key, required this.rating, this.size = 18});
  final double rating;
  final double size;

  static const gold = Color(0xFFB7791F);

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: AppLocalizations.of(context).starsOutOf5(rating.toStringAsFixed(1)),
      child: ExcludeSemantics(
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          for (var i = 1; i <= 5; i++)
            Icon(
              rating >= i
                  ? Icons.star_rounded
                  : rating >= i - 0.5
                      ? Icons.star_half_rounded
                      : Icons.star_outline_rounded,
              size: size,
              color: gold,
            ),
        ]),
      ),
    );
  }
}

/// The rating as a big number with stars and how many people rated: used on profiles and slot pages.
class RatingSummary extends StatelessWidget {
  const RatingSummary({super.key, required this.rating, required this.count});
  final double? rating;
  final int count;

  @override
  Widget build(BuildContext context) {
    final t = AppLocalizations.of(context);
    if (count == 0 || rating == null) {
      return Row(mainAxisSize: MainAxisSize.min, children: [
        const Stars(rating: 0, size: 18),
        const SizedBox(width: 8),
        Text(t.noRatingsYet, style: const TextStyle(color: AppColors.muted, fontWeight: FontWeight.w600)),
      ]);
    }
    return Row(mainAxisSize: MainAxisSize.min, children: [
      Text(rating!.toStringAsFixed(1), style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w800, height: 1)),
      const SizedBox(width: 8),
      Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
        Stars(rating: rating!, size: 17),
        Text(t.ratingsCount(count), style: const TextStyle(fontSize: 12, color: AppColors.muted)),
      ]),
    ]);
  }
}

/// A round photo, or initials when there's no photo.
class Avatar extends StatelessWidget {
  const Avatar({super.key, required this.name, required this.photoUrl, this.radius = 20, this.dark = true});
  final String name;
  final String? photoUrl;
  final double radius;
  final bool dark;

  @override
  Widget build(BuildContext context) {
    return CircleAvatar(
      radius: radius,
      backgroundColor: dark ? AppColors.brand : AppColors.soft,
      foregroundColor: dark ? Colors.white : AppColors.brand,
      foregroundImage: photoUrl == null ? null : NetworkImage(photoUrl!),
      child: Text(initials(name), style: TextStyle(fontSize: radius * 0.7, fontWeight: FontWeight.w700)),
    );
  }
}

/// Swipeable photos with dots.
class PhotoGallery extends StatefulWidget {
  const PhotoGallery({super.key, required this.urls, required this.tint});
  final List<String> urls;
  final Color tint;

  @override
  State<PhotoGallery> createState() => _PhotoGalleryState();
}

class _PhotoGalleryState extends State<PhotoGallery> {
  int _page = 0;

  @override
  Widget build(BuildContext context) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(20),
      child: AspectRatio(
        aspectRatio: 16 / 10,
        child: Stack(children: [
          PageView.builder(
            itemCount: widget.urls.length,
            onPageChanged: (i) => setState(() => _page = i),
            itemBuilder: (context, i) => Image.network(
              widget.urls[i],
              fit: BoxFit.cover,
              errorBuilder: (context, error, stack) => Container(color: widget.tint),
            ),
          ),
          if (widget.urls.length > 1)
            Positioned(
              bottom: 10,
              left: 0,
              right: 0,
              child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                for (var i = 0; i < widget.urls.length; i++)
                  Container(
                    width: i == _page ? 18 : 7,
                    height: 7,
                    margin: const EdgeInsets.symmetric(horizontal: 3),
                    decoration: BoxDecoration(
                      color: Colors.white.withValues(alpha: i == _page ? 1 : 0.6),
                      borderRadius: BorderRadius.circular(4),
                    ),
                  ),
              ]),
            ),
        ]),
      ),
    );
  }
}

Future<bool> confirmAction(BuildContext context, {required String title, String? body, required String action, bool danger = false}) async {
  final t = AppLocalizations.of(context);
  final ok = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text(title),
      content: body == null ? null : Text(body, style: const TextStyle(height: 1.5)),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(t.cancel)),
        FilledButton(
          style: danger ? FilledButton.styleFrom(backgroundColor: AppColors.danger, minimumSize: const Size(0, 44)) : FilledButton.styleFrom(minimumSize: const Size(0, 44)),
          onPressed: () => Navigator.pop(ctx, true),
          child: Text(action),
        ),
      ],
    ),
  );
  return ok == true;
}

/// The small check shown next to members whose syndicate card and ID were approved.
class VerifiedMark extends StatelessWidget {
  const VerifiedMark({super.key, this.size = 16});
  final double size;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: AppLocalizations.of(context).verifiedMark,
      child: Icon(Icons.verified, size: size, color: AppColors.nile, semanticLabel: AppLocalizations.of(context).verifiedMark),
    );
  }
}

/// A name, followed by the verified mark when the member is verified.
class NameWithMark extends StatelessWidget {
  const NameWithMark({super.key, required this.name, required this.verified, this.style, this.markSize = 16});
  final String name;
  final bool verified;
  final TextStyle? style;
  final double markSize;

  @override
  Widget build(BuildContext context) {
    return Row(mainAxisSize: MainAxisSize.min, children: [
      Flexible(child: Text(name, style: style, overflow: TextOverflow.ellipsis)),
      if (verified) ...[const SizedBox(width: 5), VerifiedMark(size: markSize)],
    ]);
  }
}

/// "Cancelled by the host" with the reason, on the slot page and the host's manage page.
class CancelledBanner extends StatelessWidget {
  const CancelledBanner({super.key, required this.slot, this.byYou = false});
  final Slot slot;
  final bool byYou;

  @override
  Widget build(BuildContext context) {
    final t = AppLocalizations.of(context);
    final reason = switch (slot.cancelReason) {
      'patient' => t.reasonPatient,
      'emergency' => t.reasonEmergency,
      _ => t.reasonOther,
    };
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(color: AppColors.dangerTint, borderRadius: BorderRadius.circular(14)),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        const Icon(Icons.event_busy_outlined, color: AppColors.danger),
        const SizedBox(width: 10),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(byYou ? t.youCancelledSlot : t.hostCancelledSlot,
                style: const TextStyle(color: AppColors.danger, fontWeight: FontWeight.w800)),
            const SizedBox(height: 2),
            Text(slot.cancelNote.isEmpty ? reason : '$reason: ${slot.cancelNote}', style: const TextStyle(height: 1.4)),
          ]),
        ),
      ]),
    );
  }
}

/// What the guest said went wrong.
String problemName(AppLocalizations t, String? reason) => switch (reason) {
      'host_no_show' => t.problemHostNoShow,
      'not_as_described' => t.problemNotAsDescribed,
      _ => t.reasonOther,
    };

/// A small dialog asking for one line of text (a code, a note, a reference). Null if cancelled.
Future<String?> askText(BuildContext context,
    {required String title, required String label, required String action, String? help, int? digits, int maxLength = 100}) {
  final t = AppLocalizations.of(context);
  final field = TextEditingController();
  return showDialog<String>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text(title),
      content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
        if (help != null) ...[
          Text(help, style: const TextStyle(color: AppColors.body, height: 1.4)),
          const SizedBox(height: 10),
        ],
        TextField(
          controller: field,
          autofocus: true,
          keyboardType: digits != null ? TextInputType.number : TextInputType.text,
          maxLength: digits ?? maxLength,
          textDirection: digits != null ? TextDirection.ltr : null,
          style: digits != null ? const TextStyle(fontSize: 24, letterSpacing: 8, fontWeight: FontWeight.w700) : null,
          decoration: InputDecoration(labelText: label, counterText: digits != null ? '' : null),
        ),
      ]),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx), child: Text(t.cancel)),
        FilledButton(
          onPressed: () {
            final v = latinDigits(field.text.trim());
            if (v.isEmpty || (digits != null && v.length != digits)) return;
            Navigator.pop(ctx, v);
          },
          child: Text(action),
        ),
      ],
    ),
  );
}

/// A white round icon button (dark: ink with white icon). [dot] marks something new.
class RoundButton extends StatelessWidget {
  const RoundButton({
    super.key,
    required this.icon,
    required this.tooltip,
    required this.onTap,
    this.badge = 0,
    this.dot = false,
    this.dark = false,
    this.size = 50,
  });
  final IconData icon;
  final String tooltip;
  final VoidCallback onTap;
  final int badge;
  final bool dot;
  final bool dark;
  final double size;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tooltip,
      child: Semantics(
        button: true,
        label: tooltip,
        child: Material(
          color: dark ? AppColors.brand : Colors.white,
          shape: const CircleBorder(),
          elevation: dark ? 0 : 0,
          child: InkWell(
            customBorder: const CircleBorder(),
            onTap: onTap,
            child: Container(
              width: size,
              height: size,
              decoration: BoxDecoration(shape: BoxShape.circle, boxShadow: dark ? null : lightShadow),
              child: Stack(alignment: Alignment.center, children: [
                Badge(
                  isLabelVisible: badge > 0,
                  backgroundColor: AppColors.accent,
                  textColor: AppColors.ink,
                  label: Text('$badge'),
                  child: Icon(icon, size: 22, color: dark ? Colors.white : AppColors.ink),
                ),
                if (dot)
                  PositionedDirectional(
                    top: size * 0.26,
                    end: size * 0.28,
                    child: Container(
                      width: 9,
                      height: 9,
                      decoration: BoxDecoration(
                        color: AppColors.danger,
                        shape: BoxShape.circle,
                        border: Border.all(color: Colors.white, width: 2),
                      ),
                    ),
                  ),
              ]),
            ),
          ),
        ),
      ),
    );
  }
}

/// Fades and lifts its child into place, a little after the ones before it.
class Appear extends StatefulWidget {
  const Appear({super.key, required this.child, this.index = 0});
  final Widget child;
  final int index;

  @override
  State<Appear> createState() => _AppearState();
}

class _AppearState extends State<Appear> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 460));

  @override
  void initState() {
    super.initState();
    Future.delayed(Duration(milliseconds: 60 * widget.index.clamp(0, 6)), () {
      if (mounted) _c.forward();
    });
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (MediaQuery.maybeDisableAnimationsOf(context) ?? false) return widget.child;
    final a = CurvedAnimation(parent: _c, curve: Curves.easeOutCubic);
    return FadeTransition(
      opacity: a,
      child: SlideTransition(position: Tween(begin: const Offset(0, 0.06), end: Offset.zero).animate(a), child: widget.child),
    );
  }
}

/// The big dark action: a mint handle to drag across, or just tap.
class SwipeToStart extends StatefulWidget {
  const SwipeToStart({super.key, required this.label, required this.onDone, this.icon = Icons.arrow_forward_rounded, this.light = false});
  final String label;
  final VoidCallback onDone;
  final IconData icon;

  /// Frosted, for dark backgrounds.
  final bool light;

  @override
  State<SwipeToStart> createState() => _SwipeToStartState();
}

class _SwipeToStartState extends State<SwipeToStart> with TickerProviderStateMixin {
  double _drag = 0;
  late final AnimationController _hint = AnimationController(vsync: this, duration: const Duration(milliseconds: 1400), value: 1);

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // The arrows pulse, unless motion is turned off
    if (MediaQuery.of(context).disableAnimations) {
      _hint.value = 1;
    } else if (!_hint.isAnimating) {
      _hint.repeat(reverse: true);
    }
  }

  @override
  void dispose() {
    _hint.dispose();
    super.dispose();
  }

  void _finish() {
    setState(() => _drag = 0);
    widget.onDone();
  }

  @override
  Widget build(BuildContext context) {
    final rtl = Directionality.of(context) == TextDirection.rtl;
    const knob = 54.0;
    return Semantics(
      button: true,
      label: widget.label,
      child: GestureDetector(
        onTap: _finish,
        child: LayoutBuilder(builder: (context, c) {
          final max = c.maxWidth - knob - 12;
          return Container(
            height: 66,
            decoration: BoxDecoration(
              color: widget.light ? Colors.white.withValues(alpha: 0.12) : AppColors.brand,
              borderRadius: BorderRadius.circular(999),
              border: widget.light ? Border.all(color: Colors.white.withValues(alpha: 0.2)) : null,
            ),
            child: Stack(alignment: Alignment.center, children: [
              Text(widget.label, style: const TextStyle(color: Colors.white, fontSize: 16, fontWeight: FontWeight.w700)),
              PositionedDirectional(
                end: 18,
                child: FadeTransition(
                  opacity: Tween(begin: 0.35, end: 1.0).animate(_hint),
                  // Drawn left-to-right on purpose, so the arrows point the way the knob travels
                  child: Directionality(
                    textDirection: TextDirection.ltr,
                    child: Icon(rtl ? Icons.keyboard_double_arrow_left_rounded : Icons.keyboard_double_arrow_right_rounded,
                        color: Colors.white),
                  ),
                ),
              ),
              PositionedDirectional(
                start: 6 + _drag,
                child: GestureDetector(
                  onHorizontalDragUpdate: (d) => setState(() => _drag = (_drag + (rtl ? -d.delta.dx : d.delta.dx)).clamp(0, max)),
                  onHorizontalDragEnd: (_) => _drag > max * 0.6 ? _finish() : setState(() => _drag = 0),
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 120),
                    width: knob,
                    height: knob,
                    decoration: const BoxDecoration(color: AppColors.accent, shape: BoxShape.circle),
                    child: Icon(widget.icon, color: AppColors.ink),
                  ),
                ),
              ),
            ]),
          );
        }),
      ),
    );
  }
}

/// Where a booking is: done steps ticked, the current one ringed.
class StepTracker extends StatelessWidget {
  const StepTracker({super.key, required this.steps, required this.current});
  final List<String> steps;

  /// Index of the step in progress; steps before it are done. steps.length = all done.
  final int current;

  @override
  Widget build(BuildContext context) {
    return Row(children: [
      for (var i = 0; i < steps.length; i++) ...[
        Expanded(
          child: Column(children: [
            Row(children: [
              Expanded(child: Container(height: 3, color: i == 0 ? Colors.transparent : (i <= current ? AppColors.brand : AppColors.track))),
              AnimatedContainer(
                duration: const Duration(milliseconds: 300),
                width: 26,
                height: 26,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: i < current ? AppColors.brand : (i == current ? AppColors.accent : AppColors.track),
                  border: i == current ? Border.all(color: AppColors.brand, width: 2) : null,
                ),
                child: i < current ? const Icon(Icons.check_rounded, size: 16, color: Colors.white) : null,
              ),
              Expanded(
                  child: Container(
                      height: 3,
                      color: i == steps.length - 1 ? Colors.transparent : (i < current ? AppColors.brand : AppColors.track))),
            ]),
            const SizedBox(height: 6),
            Text(steps[i],
                textAlign: TextAlign.center,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 11.5,
                  fontWeight: i == current ? FontWeight.w800 : FontWeight.w600,
                  color: i <= current ? AppColors.ink : AppColors.muted,
                )),
          ]),
        ),
      ],
    ]);
  }
}
