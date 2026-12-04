import 'package:flutter/material.dart';

import 'package:dentpass/data/models.dart';
import 'package:dentpass/l10n/app_localizations.dart';

class KindStyle {
  const KindStyle(this.tint, this.ink, this.icon, this.art, this.photo);
  final Color tint;
  final Color ink;
  final IconData icon;

  /// The kind's drawing from the clinic illustration (assets/art), for empty screens.
  final String art;

  /// The kind's photo (assets/photos), shown when a slot has no photos of its own and on the
  /// service circles.
  final String photo;
}

KindStyle kindStyle(SlotKind k) => switch (k) {
      SlotKind.observe => const KindStyle(Color(0xFFDDF2EF), Color(0xFF0F6E69), Icons.visibility_outlined,
          'assets/art/kind_observe.png', 'assets/photos/kind_observe.jpg'),
      SlotKind.course => const KindStyle(Color(0xFFE5ECF8), Color(0xFF34589E), Icons.school_outlined,
          'assets/art/kind_course.png', 'assets/photos/kind_course.jpg'),
      SlotKind.rent => const KindStyle(Color(0xFFFFF1D6), Color(0xFF8A5A00), Icons.event_seat_outlined,
          'assets/art/kind_rent.png', 'assets/photos/kind_rent.jpg'),
      SlotKind.cover => const KindStyle(Color(0xFFFBE5EA), Color(0xFFA8364F), Icons.swap_horiz,
          'assets/art/kind_cover.png', 'assets/photos/kind_cover.jpg'),
    };

String kindName(AppLocalizations t, SlotKind k) => switch (k) {
      SlotKind.observe => t.kindObserve,
      SlotKind.course => t.kindCourse,
      SlotKind.rent => t.kindRent,
      SlotKind.cover => t.kindCover,
    };

String kindLine(AppLocalizations t, SlotKind k) => switch (k) {
      SlotKind.observe => t.kindObserveLine,
      SlotKind.course => t.kindCourseLine,
      SlotKind.rent => t.kindRentLine,
      SlotKind.cover => t.kindCoverLine,
    };

String actionLabel(AppLocalizations t, SlotKind k) => switch (k) {
      SlotKind.observe || SlotKind.course => t.actionBookSeat,
      SlotKind.rent => t.actionBookChair,
      SlotKind.cover => t.actionOfferCover,
    };

String roleName(AppLocalizations t, MemberRole r) => switch (r) {
      MemberRole.dentist => t.roleDentist,
      MemberRole.assistant => t.roleAssistant,
      MemberRole.student => t.roleStudent,
    };

/// Short labels for choosing a role.
String roleShort(AppLocalizations t, MemberRole r) => switch (r) {
      MemberRole.dentist => t.roleDentistShort,
      MemberRole.assistant => t.roleAssistantShort,
      MemberRole.student => t.roleStudentShort,
    };

/// "Dentists", "Dental nurses", "Students": for who a slot is open to.
String rolePlural(AppLocalizations t, MemberRole r) => switch (r) {
      MemberRole.dentist => t.groupDentists,
      MemberRole.assistant => t.groupNurses,
      MemberRole.student => t.groupStudents,
    };

String openToText(AppLocalizations t, List<MemberRole> roles) =>
    [for (final r in MemberRole.values) if (roles.contains(r)) rolePlural(t, r)].join(t.listSeparator);

/// The groups a new slot of this kind is open to, before the host changes it.
List<MemberRole> defaultOpenTo(SlotKind k) => switch (k) {
      SlotKind.rent => [MemberRole.dentist],
      SlotKind.cover => [MemberRole.dentist],
      _ => [MemberRole.dentist, MemberRole.assistant, MemberRole.student],
    };

String statusName(AppLocalizations t, BookingStatus s) => switch (s) {
      BookingStatus.pending => t.statusPending,
      BookingStatus.accepted => t.statusAccepted,
      BookingStatus.declined => t.statusDeclined,
      BookingStatus.cancelled => t.statusCancelled,
      BookingStatus.expired => t.statusExpired,
    };
