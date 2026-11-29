enum SlotKind { observe, course, rent, cover }

/// expired: nobody answered before the slot began.
enum BookingStatus { pending, accepted, declined, cancelled, expired }

enum VerificationStatus { unverified, pending, approved, rejected, suspended }

/// assistant = dental nurse / assistant; student = dental student or intern.
enum MemberRole { dentist, assistant, student }

T _enum<T extends Enum>(List<T> values, Object? raw, T fallback) {
  if (raw is! String) return fallback;
  for (final v in values) {
    if (v.name == raw) return v;
  }
  return fallback;
}

DateTime _date(Object? raw) => raw is String ? DateTime.parse(raw).toLocal() : DateTime.now();

int _int(Object? raw) => raw is num ? raw.toInt() : 0;

double? _double(Object? raw) => raw is num ? raw.toDouble() : (raw is String ? double.tryParse(raw) : null);

List<String> _strings(Object? raw) => raw is List ? raw.whereType<String>().toList() : const [];

class Profile {
  Profile({
    required this.id,
    required this.fullName,
    required this.phone,
    required this.role,
    required this.syndicateNo,
    required this.area,
    required this.status,
    required this.rejectionReason,
    required this.cardPath,
    required this.idPath,
    required this.isAdmin,
    required this.bio,
    required this.avatarPath,
    this.instapay,
  });

  final String id;
  final String fullName;
  final String? phone;
  final MemberRole role;
  final String? syndicateNo;
  final String? area;
  final VerificationStatus status;
  final String? rejectionReason;
  final String? cardPath;
  final String? idPath;
  final bool isAdmin;
  final String bio;
  final String? avatarPath;

  /// Where this member receives payments as a host (InstaPay address or number).
  final String? instapay;

  factory Profile.fromMap(Map<String, dynamic> m) => Profile(
        id: m['id'] as String,
        fullName: (m['full_name'] as String?) ?? '',
        phone: m['phone'] as String?,
        role: _enum(MemberRole.values, m['role'], MemberRole.dentist),
        syndicateNo: m['syndicate_no'] as String?,
        area: m['area'] as String?,
        status: _enum(VerificationStatus.values, m['status'], VerificationStatus.unverified),
        rejectionReason: m['rejection_reason'] as String?,
        cardPath: m['card_path'] as String?,
        idPath: m['id_path'] as String?,
        isAdmin: (m['is_admin'] as bool?) ?? false,
        bio: (m['bio'] as String?) ?? '',
        avatarPath: m['avatar_path'] as String?,
        instapay: m['instapay'] as String?,
      );

  /// Papers checked and approved: shows the verified mark and may post slots.
  bool get isVerified => status == VerificationStatus.approved;

  /// Name and mobile filled in: enough to browse and book.
  bool get hasBasics => fullName.trim().isNotEmpty && (phone ?? '').trim().isNotEmpty;
}

class Slot {
  Slot({
    required this.id,
    required this.hostId,
    required this.hostName,
    required this.kind,
    required this.title,
    required this.description,
    required this.area,
    required this.address,
    required this.startsAt,
    required this.endsAt,
    required this.capacity,
    required this.taken,
    required this.priceEgp,
    required this.needRole,
    required this.photoPath,
    required this.isOpen,
    required this.hostPhone,
    required this.photoPaths,
    required this.lat,
    required this.lng,
    required this.hostRating,
    required this.hostReviews,
    required this.exactLocation,
    this.negotiable = false,
    this.hostInstapay,
    this.hostAvatar,
    this.openTo = const [MemberRole.dentist, MemberRole.assistant, MemberRole.student],
    this.cancelledAt,
    this.cancelReason,
    this.cancelNote = '',
    this.timeChanges = 0,
    this.hostLateCancels = 0,
  });

  /// Cancelled by the host, with a reason: patient, emergency or other (with a note).
  final DateTime? cancelledAt;
  final String? cancelReason;
  final String cancelNote;
  bool get isCancelled => cancelledAt != null;

  /// Date, time or place changes after someone was accepted (at most one).
  final int timeChanges;

  /// The host's late cancellations in the last year.
  final int hostLateCancels;

  final String id;
  final String hostId;
  final String hostName;
  final SlotKind kind;
  final String title;
  final String description;
  final String area;
  final String address; // empty unless you are the host or your booking is accepted
  final DateTime startsAt;
  final DateTime endsAt;
  final int capacity;
  final int taken;
  final int priceEgp;
  final MemberRole? needRole;
  final String? photoPath;
  final bool isOpen;
  final String? hostPhone; // only once your booking is accepted
  final List<String> photoPaths;
  final double? lat; // rounded to about 1 km unless [exactLocation]
  final double? lng;
  final double? hostRating;
  final int hostReviews;
  final bool exactLocation;

  /// The host lets people suggest their own price.
  final bool negotiable;

  /// Where to pay the host; only once your booking is accepted.
  final String? hostInstapay;
  final String? hostAvatar;

  /// Which groups may book: dentists, nurses / assistants, students.
  final List<MemberRole> openTo;

  bool isOpenTo(MemberRole r) => kind == SlotKind.cover ? (needRole ?? MemberRole.dentist) == r : openTo.contains(r);

  bool get hasLocation => lat != null && lng != null;
  bool get hasEnded => endsAt.isBefore(DateTime.now());

  /// Once started, bookings can't be answered or cancelled and the details are fixed.
  bool get hasStarted => !startsAt.isAfter(DateTime.now());

  int get placesLeft => (capacity - taken).clamp(0, capacity);
  bool get isFull => kind != SlotKind.cover && placesLeft == 0;

  factory Slot.fromMap(Map<String, dynamic> m) => Slot(
        id: m['id'] as String,
        hostId: (m['host_id'] as String?) ?? '',
        hostName: (m['host_name'] as String?) ?? '',
        kind: _enum(SlotKind.values, m['kind'], SlotKind.observe),
        title: (m['title'] as String?) ?? '',
        description: (m['description'] as String?) ?? '',
        area: (m['area'] as String?) ?? '',
        address: (m['address'] as String?) ?? '',
        startsAt: _date(m['starts_at']),
        endsAt: _date(m['ends_at']),
        capacity: _int(m['capacity']),
        taken: _int(m['taken']),
        priceEgp: _int(m['price_egp']),
        needRole: m['need_role'] == null ? null : _enum(MemberRole.values, m['need_role'], MemberRole.dentist),
        photoPath: m['photo_path'] as String?,
        isOpen: (m['is_open'] as bool?) ?? true,
        hostPhone: m['host_phone'] as String?,
        photoPaths: () {
          final list = _strings(m['photo_paths']);
          if (list.isNotEmpty) return list;
          final single = m['photo_path'] as String?;
          return single == null ? <String>[] : [single];
        }(),
        lat: _double(m['lat']),
        lng: _double(m['lng']),
        hostRating: _double(m['host_rating']),
        hostReviews: _int(m['host_reviews']),
        exactLocation: (m['exact_location'] as bool?) ?? false,
        negotiable: (m['negotiable'] as bool?) ?? false,
        hostInstapay: m['host_instapay'] as String?,
        hostAvatar: m['host_avatar'] as String?,
        cancelledAt: m['cancelled_at'] == null ? null : _date(m['cancelled_at']),
        cancelReason: m['cancel_reason'] as String?,
        cancelNote: (m['cancel_note'] as String?) ?? '',
        timeChanges: _int(m['time_changes']),
        hostLateCancels: _int(m['host_late_cancels']),
        openTo: m['open_to'] is List
            ? [for (final r in m['open_to'] as List) _enum(MemberRole.values, r, MemberRole.dentist)]
            : const [MemberRole.dentist, MemberRole.assistant, MemberRole.student],
      );
}

class Booking {
  Booking({
    required this.id,
    required this.slotId,
    required this.status,
    required this.priceEgp,
    required this.feeEgp,
    required this.slot,
    this.offerEgp,
    this.paidAt,
    this.cancelledBy,
    this.confirmNeeded = false,
    this.refundDue = false,
    this.refundedAt,
    this.payMode = 'direct',
    this.money = 'none',
    this.payDueAt,
  });

  /// 'held': paid to DentPass in the app, which pays the host after the session. 'direct': paid to the host.
  final String payMode;

  /// none, awaiting (to pay), held, disputed, released (to the host), refund_due, refunded.
  final String money;

  /// Held mode: pay by this time or the place goes back.
  final DateTime? payDueAt;

  bool get isHeld => payMode == 'held';

  /// guest, host or system (released after an unconfirmed change).
  final String? cancelledBy;

  /// The host changed the date, time or place: the guest must confirm.
  final bool confirmNeeded;

  /// The host cancelled after this person paid: a refund is owed until they confirm it arrived.
  final bool refundDue;
  final DateTime? refundedAt;

  final String id;
  final String slotId;
  final BookingStatus status;
  final int priceEgp;
  final int feeEgp;
  final Slot? slot;

  /// The price this person suggested, when the host allowed offers.
  final int? offerEgp;

  /// When this person said they sent the money.
  final DateTime? paidAt;

  /// What the guest pays the host: the listed (or agreed) price, nothing added.
  /// DentPass's share ([feeEgp]) is settled by the host each month.
  int get totalEgp => priceEgp;

  bool get isActive => status == BookingStatus.pending || status == BookingStatus.accepted;

  factory Booking.fromMap(Map<String, dynamic> m) => Booking(
        id: m['id'] as String,
        slotId: m['slot_id'] as String,
        status: _enum(BookingStatus.values, m['status'], BookingStatus.pending),
        priceEgp: _int(m['price_egp']),
        feeEgp: _int(m['fee_egp']),
        slot: m['slots'] is Map<String, dynamic> ? Slot.fromMap(m['slots'] as Map<String, dynamic>) : null,
        offerEgp: m['offer_egp'] == null ? null : _int(m['offer_egp']),
        paidAt: m['paid_at'] == null ? null : _date(m['paid_at']),
        cancelledBy: m['cancelled_by'] as String?,
        confirmNeeded: (m['confirm_needed'] as bool?) ?? false,
        refundDue: (m['refund_due'] as bool?) ?? false,
        refundedAt: m['refunded_at'] == null ? null : _date(m['refunded_at']),
        payMode: (m['pay_mode'] as String?) ?? 'direct',
        money: (m['money'] as String?) ?? 'none',
        payDueAt: m['pay_due_at'] == null ? null : _date(m['pay_due_at']),
      );
}

/// A slot the signed-in user hosts, with how many requests wait for an answer.
class HostedSlot {
  HostedSlot({required this.slot, required this.pendingCount, required this.totalCount});

  final Slot slot;
  final int pendingCount;
  final int totalCount;

  factory HostedSlot.fromMap(Map<String, dynamic> m) {
    final bookings = (m['bookings'] as List?) ?? const [];
    return HostedSlot(
      slot: Slot.fromMap(m),
      pendingCount: bookings.where((b) => (b as Map)['status'] == 'pending').length,
      totalCount: bookings.length,
    );
  }
}

class SlotRequest {
  SlotRequest({
    required this.id,
    required this.userId,
    required this.rating,
    required this.reviews,
    required this.reviewed,
    required this.status,
    required this.message,
    required this.fullName,
    required this.role,
    required this.phone,
    this.verified = false,
    this.offerEgp,
    this.priceEgp = 0,
    this.paidAt,
    this.cancelledBy,
    this.confirmNeeded = false,
    this.refundDue = false,
    this.refundedAt,
    this.lateCancels = 0,
    this.payMode = 'direct',
    this.money = 'none',
    this.payDueAt,
    this.checkedInAt,
    this.disputeReason,
    this.disputeNote = '',
    this.disputeHostNote,
  });

  final String payMode;
  final String money;
  final DateTime? payDueAt;
  final DateTime? checkedInAt;
  final String? disputeReason;
  final String disputeNote;
  final String? disputeHostNote;
  bool get isHeld => payMode == 'held';

  final String? cancelledBy;
  final bool confirmNeeded;
  final bool refundDue;
  final DateTime? refundedAt;

  /// This person's late cancellations in the last year.
  final int lateCancels;

  final String id;
  final String userId;
  final bool verified;
  final int? offerEgp;

  /// What they agreed to pay (the listed price, or the accepted offer).
  final int priceEgp;
  final DateTime? paidAt;
  final double? rating;
  final int reviews;
  final bool reviewed;
  final BookingStatus status;
  final String message;
  final String fullName;
  final MemberRole role;
  final String? phone;

  factory SlotRequest.fromMap(Map<String, dynamic> m) => SlotRequest(
        id: m['id'] as String,
        userId: (m['user_id'] as String?) ?? '',
        rating: _double(m['rating']),
        reviews: _int(m['reviews']),
        reviewed: (m['reviewed'] as bool?) ?? false,
        status: _enum(BookingStatus.values, m['status'], BookingStatus.pending),
        message: (m['message'] as String?) ?? '',
        fullName: (m['full_name'] as String?) ?? '',
        role: _enum(MemberRole.values, m['role'], MemberRole.dentist),
        phone: m['phone'] as String?,
        verified: (m['verified'] as bool?) ?? false,
        offerEgp: m['offer_egp'] == null ? null : _int(m['offer_egp']),
        priceEgp: m['price_egp'] == null ? 0 : _int(m['price_egp']),
        paidAt: m['paid_at'] == null ? null : _date(m['paid_at']),
        cancelledBy: m['cancelled_by'] as String?,
        confirmNeeded: (m['confirm_needed'] as bool?) ?? false,
        refundDue: (m['refund_due'] as bool?) ?? false,
        refundedAt: m['refunded_at'] == null ? null : _date(m['refunded_at']),
        lateCancels: _int(m['late_cancels']),
        payMode: (m['pay_mode'] as String?) ?? 'direct',
        money: (m['money'] as String?) ?? 'none',
        payDueAt: m['pay_due_at'] == null ? null : _date(m['pay_due_at']),
        checkedInAt: m['checked_in_at'] == null ? null : _date(m['checked_in_at']),
        disputeReason: m['dispute_reason'] as String?,
        disputeNote: (m['dispute_note'] as String?) ?? '',
        disputeHostNote: m['dispute_host_note'] as String?,
      );
}

class AppNotification {
  AppNotification({
    required this.id,
    required this.type,
    required this.slotId,
    required this.slotTitle,
    required this.read,
    required this.createdAt,
  });

  final String id;
  final String type;
  final String? slotId;
  final String slotTitle;
  final bool read;
  final DateTime createdAt;

  factory AppNotification.fromMap(Map<String, dynamic> m) => AppNotification(
        id: m['id'] as String,
        type: (m['type'] as String?) ?? '',
        slotId: m['slot_id'] as String?,
        slotTitle: m['slots'] is Map
            ? ((m['slots'] as Map)['title'] as String? ?? '')
            : ((m['slot_title'] as String?) ?? ''),
        read: (m['read'] as bool?) ?? false,
        createdAt: _date(m['created_at']),
      );
}

/// A member's public page.
class Member {
  Member({
    required this.id,
    required this.fullName,
    required this.role,
    required this.area,
    required this.bio,
    required this.avatarPath,
    required this.memberSince,
    required this.rating,
    required this.reviews,
    required this.hosted,
    required this.attended,
    this.verified = false,
    this.hostCancelled = 0,
    this.lateCancels = 0,
  });

  /// Sessions this host cancelled after people asked, in the last year.
  final int hostCancelled;

  /// Late cancellations recorded in the last year.
  final int lateCancels;

  final String id;
  final String fullName;
  final bool verified;
  final MemberRole role;
  final String area;
  final String bio;
  final String? avatarPath;
  final DateTime memberSince;
  final double? rating;
  final int reviews;
  final int hosted;
  final int attended;

  factory Member.fromMap(Map<String, dynamic> m) => Member(
        id: m['id'] as String,
        fullName: (m['full_name'] as String?) ?? '',
        role: _enum(MemberRole.values, m['role'], MemberRole.dentist),
        area: (m['area'] as String?) ?? '',
        bio: (m['bio'] as String?) ?? '',
        avatarPath: m['avatar_path'] as String?,
        memberSince: _date(m['member_since']),
        rating: _double(m['rating']),
        reviews: _int(m['reviews']),
        hosted: _int(m['hosted']),
        attended: _int(m['attended']),
        verified: (m['verified'] as bool?) ?? false,
        hostCancelled: _int(m['host_cancelled']),
        lateCancels: _int(m['late_cancels']),
      );
}

class Review {
  Review({
    required this.id,
    required this.stars,
    required this.comment,
    required this.createdAt,
    required this.slotTitle,
    required this.reviewerId,
    required this.reviewerName,
  });

  final String id;
  final int stars;
  final String comment;
  final DateTime createdAt;
  final String slotTitle;
  final String reviewerId;
  final String reviewerName;

  factory Review.fromMap(Map<String, dynamic> m) => Review(
        id: m['id'] as String,
        stars: _int(m['stars']),
        comment: (m['comment'] as String?) ?? '',
        createdAt: _date(m['created_at']),
        slotTitle: (m['slot_title'] as String?) ?? '',
        reviewerId: (m['reviewer_id'] as String?) ?? '',
        reviewerName: (m['reviewer_name'] as String?) ?? '',
      );
}

/// Numbers on the admin overview.
/// A host in the directory: a verified dentist who has posted.
class HostSummary {
  HostSummary({
    required this.id,
    required this.fullName,
    required this.area,
    required this.bio,
    required this.avatarPath,
    required this.memberSince,
    required this.rating,
    required this.reviews,
    required this.hosted,
    required this.upcoming,
  });

  final String id;
  final String fullName;
  final String area;
  final String bio;
  final String? avatarPath;
  final DateTime memberSince;
  final double? rating;
  final int reviews;
  final int hosted;

  /// Open slots the viewer could book.
  final int upcoming;

  factory HostSummary.fromMap(Map<String, dynamic> m) => HostSummary(
        id: m['id'] as String,
        fullName: (m['full_name'] as String?) ?? '',
        area: (m['area'] as String?) ?? '',
        bio: (m['bio'] as String?) ?? '',
        avatarPath: m['avatar_path'] as String?,
        memberSince: _date(m['member_since']),
        rating: m['rating'] == null ? null : (m['rating'] as num).toDouble(),
        reviews: _int(m['reviews']),
        hosted: _int(m['hosted']),
        upcoming: _int(m['upcoming']),
      );
}

/// How many people are on DentPass. [show] is the admin's switch for showing it in the app.
class MemberCounts {
  MemberCounts(this.values);
  final Map<String, dynamic> values;

  bool get show => values['show'] == true;
  int count(String key) => _int(values[key]);
}

/// A member on the admin list, with what they've done.
class AdminMember {
  AdminMember({
    required this.profile,
    required this.joined,
    required this.posts,
    required this.bookings,
    required this.rating,
    required this.reviews,
    required this.reports,
    this.strikes = 0,
    this.paused = false,
    this.isTester = false,
  });

  /// Test account: with another tester, bookings use fake payments.
  final bool isTester;

  /// Late cancellations in the last 90 days not yet reviewed, and whether they paused this member.
  final int strikes;
  final bool paused;

  final Profile profile;
  final DateTime joined;
  final int posts;
  final int bookings;
  final double? rating;
  final int reviews;
  final int reports;

  factory AdminMember.fromMap(Map<String, dynamic> m) => AdminMember(
        profile: Profile.fromMap(m),
        joined: _date(m['created_at']),
        posts: _int(m['posts']),
        bookings: _int(m['bookings']),
        rating: m['rating'] == null ? null : (m['rating'] as num).toDouble(),
        reviews: _int(m['reviews']),
        reports: _int(m['reports']),
        strikes: _int(m['strikes']),
        paused: (m['paused'] as bool?) ?? false,
        isTester: (m['is_tester'] as bool?) ?? false,
      );
}

class AdminOverview {
  AdminOverview(this.values);
  final Map<String, dynamic> values;

  int count(String key) => _int(values[key]);
}

/// What the home screen shows: my next slot, requests waiting, what I host next.
class HomeSummary {
  HomeSummary({required this.next, required this.waiting, required this.hostingNext, this.toRate});

  final NextSlot? next;

  /// A finished booking from the last two weeks, not rated yet.
  final ({String bookingId, String slotId, String title})? toRate;
  final int waiting;
  final HostingNext? hostingNext;

  factory HomeSummary.fromMap(Map<String, dynamic> m) => HomeSummary(
        next: m['next'] is Map ? NextSlot.fromMap(Map<String, dynamic>.from(m['next'] as Map)) : null,
        waiting: _int(m['waiting']),
        hostingNext: m['hosting_next'] is Map
            ? HostingNext.fromMap(Map<String, dynamic>.from(m['hosting_next'] as Map))
            : null,
        toRate: m['to_rate'] is Map
            ? (
                bookingId: (m['to_rate'] as Map)['booking_id'] as String,
                slotId: (m['to_rate'] as Map)['slot_id'] as String,
                title: ((m['to_rate'] as Map)['title'] as String?) ?? '',
              )
            : null,
      );
}

class NextSlot {
  NextSlot({
    required this.slotId,
    required this.title,
    required this.kind,
    required this.startsAt,
    required this.endsAt,
    required this.area,
    required this.address,
    required this.lat,
    required this.lng,
    required this.hostName,
    required this.hostPhone,
  });

  final String slotId;
  final String title;
  final SlotKind kind;
  final DateTime startsAt;
  final DateTime endsAt;
  final String area;
  final String address;
  final double? lat;
  final double? lng;
  final String hostName;
  final String? hostPhone;

  factory NextSlot.fromMap(Map<String, dynamic> m) => NextSlot(
        slotId: m['slot_id'] as String,
        title: (m['title'] as String?) ?? '',
        kind: _enum(SlotKind.values, m['kind'], SlotKind.observe),
        startsAt: _date(m['starts_at']),
        endsAt: _date(m['ends_at']),
        area: (m['area'] as String?) ?? '',
        address: (m['address'] as String?) ?? '',
        lat: _double(m['lat']),
        lng: _double(m['lng']),
        hostName: (m['host_name'] as String?) ?? '',
        hostPhone: m['host_phone'] as String?,
      );
}

class HostingNext {
  HostingNext({required this.slotId, required this.title, required this.startsAt, required this.accepted});

  final String slotId;
  final String title;
  final DateTime startsAt;
  final int accepted;

  factory HostingNext.fromMap(Map<String, dynamic> m) => HostingNext(
        slotId: m['slot_id'] as String,
        title: (m['title'] as String?) ?? '',
        startsAt: _date(m['starts_at']),
        accepted: _int(m['accepted']),
      );
}

enum ReportReason { noShow, unsafe, fake, payment, behaviour, other }

String reportReasonKey(ReportReason r) => switch (r) {
      ReportReason.noShow => 'no_show',
      ReportReason.unsafe => 'unsafe',
      ReportReason.fake => 'fake',
      ReportReason.payment => 'payment',
      ReportReason.behaviour => 'behaviour',
      ReportReason.other => 'other',
    };

ReportReason reportReasonFrom(String? key) =>
    ReportReason.values.firstWhere((r) => reportReasonKey(r) == key, orElse: () => ReportReason.other);

class ReportItem {
  ReportItem({
    required this.id,
    required this.reason,
    required this.details,
    required this.status,
    required this.createdAt,
    required this.reporterName,
    required this.memberId,
    required this.memberName,
    required this.slotId,
    required this.slotTitle,
  });

  final String id;
  final ReportReason reason;
  final String details;
  final String status;
  final DateTime createdAt;
  final String reporterName;
  final String? memberId;
  final String memberName;
  final String? slotId;
  final String slotTitle;

  factory ReportItem.fromMap(Map<String, dynamic> m) => ReportItem(
        id: m['id'] as String,
        reason: reportReasonFrom(m['reason'] as String?),
        details: (m['details'] as String?) ?? '',
        status: (m['status'] as String?) ?? 'open',
        createdAt: _date(m['created_at']),
        reporterName: (m['reporter_name'] as String?) ?? '',
        memberId: m['member_id'] as String?,
        memberName: (m['member_name'] as String?) ?? '',
        slotId: m['slot_id'] as String?,
        slotTitle: (m['slot_title'] as String?) ?? '',
      );
}

class SlotAlert {
  SlotAlert({required this.id, required this.kinds, required this.area});

  final String id;
  final List<SlotKind>? kinds; // null = all types
  final String? area; // null = all areas

  factory SlotAlert.fromMap(Map<String, dynamic> m) => SlotAlert(
        id: m['id'] as String,
        kinds: m['kinds'] is List
            ? (m['kinds'] as List).map((k) => _enum(SlotKind.values, k, SlotKind.observe)).toList()
            : null,
        area: m['area'] as String?,
      );
}

class AppSettings {
  AppSettings({required this.feePercent, required this.supportWhatsapp, this.dentpassInstapay, this.showMemberCount = false});

  /// Whether members see how many people are on DentPass.
  final bool showMemberCount;

  /// DentPass's share of each accepted booking, paid by the host monthly. 0 during the pilot.
  final int feePercent;
  final String? supportWhatsapp;

  /// Where hosts send DentPass fees.
  final String? dentpassInstapay;

  factory AppSettings.fromMap(Map<String, dynamic> m) => AppSettings(
        feePercent: _int(m['fee_percent']),
        supportWhatsapp: m['support_whatsapp'] as String?,
        dentpassInstapay: m['instapay_handle'] as String?,
        showMemberCount: (m['show_member_count'] as bool?) ?? false,
      );
}

/// One month of a host's DentPass fees.
class FeeMonth {
  FeeMonth({
    required this.month,
    required this.bookings,
    required this.earnedEgp,
    required this.feeEgp,
    this.hostPaidAt,
    this.confirmedAt,
    this.hostId = '',
    this.hostName = '',
    this.hostPhone,
  });

  final DateTime month;
  final int bookings;
  final int earnedEgp;
  final int feeEgp;
  final DateTime? hostPaidAt;
  final DateTime? confirmedAt;

  // Filled in on the admin list
  final String hostId;
  final String hostName;
  final String? hostPhone;

  bool get owes => feeEgp > 0 && confirmedAt == null;

  factory FeeMonth.fromMap(Map<String, dynamic> m) => FeeMonth(
        month: DateTime.parse(m['month'] as String),
        bookings: _int(m['bookings']),
        earnedEgp: _int(m['earned_egp']),
        feeEgp: _int(m['fee_egp']),
        hostPaidAt: m['host_paid_at'] == null ? null : _date(m['host_paid_at']),
        confirmedAt: m['confirmed_at'] == null ? null : _date(m['confirmed_at']),
        hostId: (m['host_id'] as String?) ?? '',
        hostName: (m['full_name'] as String?) ?? '',
        hostPhone: m['phone'] as String?,
      );
}

/// Money a host is owed or was paid for a held booking.
class Payout {
  Payout({
    required this.id,
    required this.title,
    required this.grossEgp,
    required this.feeEgp,
    required this.netEgp,
    required this.status,
    required this.createdAt,
    this.startsAt,
    this.sentAt,
    this.sentRef,
    this.hostName = '',
    this.instapay,
    this.verified = false,
    this.sendAfter,
    this.test = false,
  });

  /// Fake money between test accounts.
  final bool test;

  final String id;
  final String title;
  final DateTime? startsAt;
  final int grossEgp;
  final int feeEgp;
  final int netEgp;

  /// due or sent
  final String status;
  final DateTime createdAt;
  final DateTime? sentAt;
  final String? sentRef;

  // Admin list
  final String hostName;
  final String? instapay;
  final bool verified;
  final DateTime? sendAfter;

  factory Payout.fromMap(Map<String, dynamic> m) => Payout(
        id: m['id'] as String,
        title: (m['title'] as String?) ?? '',
        startsAt: m['starts_at'] == null ? null : _date(m['starts_at']),
        grossEgp: _int(m['gross_egp']),
        feeEgp: _int(m['fee_egp']),
        netEgp: _int(m['net_egp']),
        status: (m['status'] as String?) ?? 'due',
        createdAt: _date(m['created_at']),
        sentAt: m['sent_at'] == null ? null : _date(m['sent_at']),
        sentRef: m['sent_ref'] as String?,
        hostName: (m['host_name'] as String?) ?? '',
        instapay: m['instapay'] as String?,
        verified: (m['verified'] as bool?) ?? false,
        sendAfter: m['send_after'] == null ? null : _date(m['send_after']),
        test: (m['test'] as bool?) ?? false,
      );
}

/// A payment DentPass owes back to a guest.
class RefundDue {
  RefundDue({
    required this.id,
    required this.amountEgp,
    required this.title,
    required this.guestName,
    this.guestPhone,
    this.guestInstapay,
    this.providerRef,
    this.note = '',
    this.test = false,
  });

  final bool test;

  final String id;
  final int amountEgp;
  final String title;
  final String guestName;
  final String? guestPhone;
  final String? guestInstapay;
  final String? providerRef;
  final String note;

  factory RefundDue.fromMap(Map<String, dynamic> m) => RefundDue(
        id: m['id'] as String,
        amountEgp: _int(m['amount_egp']),
        title: (m['title'] as String?) ?? '',
        guestName: (m['guest_name'] as String?) ?? '',
        guestPhone: m['guest_phone'] as String?,
        guestInstapay: m['guest_instapay'] as String?,
        providerRef: m['provider_ref'] as String?,
        note: (m['note'] as String?) ?? '',
        test: (m['test'] as bool?) ?? false,
      );
}

/// A problem a guest reported, waiting for an admin.
class OpenDispute {
  OpenDispute({
    required this.bookingId,
    required this.reason,
    required this.note,
    required this.title,
    required this.guestName,
    required this.hostName,
    required this.amountEgp,
    this.hostNote,
    this.checkedInAt,
    this.test = false,
  });

  final bool test;

  final String bookingId;
  final String reason;
  final String note;
  final String? hostNote;
  final String title;
  final String guestName;
  final String hostName;
  final int amountEgp;
  final DateTime? checkedInAt;

  factory OpenDispute.fromMap(Map<String, dynamic> m) => OpenDispute(
        bookingId: m['booking_id'] as String,
        reason: (m['reason'] as String?) ?? 'other',
        note: (m['note'] as String?) ?? '',
        hostNote: m['host_note'] as String?,
        title: (m['title'] as String?) ?? '',
        guestName: (m['guest_name'] as String?) ?? '',
        hostName: (m['host_name'] as String?) ?? '',
        amountEgp: _int(m['amount_egp']),
        checkedInAt: m['checked_in_at'] == null ? null : _date(m['checked_in_at']),
        test: (m['test'] as bool?) ?? false,
      );
}

/// Everything the admin Money tab shows.
class AdminMoney {
  AdminMoney({
    required this.mode,
    required this.heldEgp,
    required this.disputes,
    required this.payouts,
    required this.refunds,
    this.testers = 0,
  });

  final String mode;
  final int testers;
  final int heldEgp;
  final List<OpenDispute> disputes;
  final List<Payout> payouts;
  final List<RefundDue> refunds;

  factory AdminMoney.fromMap(Map<String, dynamic> m) {
    List<T> list<T>(String key, T Function(Map<String, dynamic>) make) =>
        ((m[key] as List?) ?? const []).map((e) => make(e as Map<String, dynamic>)).toList();
    return AdminMoney(
      mode: (m['mode'] as String?) ?? 'direct',
      heldEgp: _int(m['held_egp']),
      testers: _int(m['testers']),
      disputes: list('disputes', OpenDispute.fromMap),
      payouts: list('payouts', Payout.fromMap),
      refunds: list('refunds', RefundDue.fromMap),
    );
  }
}
