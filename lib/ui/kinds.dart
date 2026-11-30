import 'package:flutter/material.dart';

import 'package:dentpass/data/models.dart';
import 'package:dentpass/l10n/app_localizations.dart';

class KindStyle {
  const KindStyle(this.tint, this.ink, this.icon, this.art);
  final Color tint;
  final Color ink;
  final IconData icon;

  /// The kind's picture from the clinic illustration (assets/art), shown when a slot has no photos.
  final String art;
}

KindStyle kindStyle(SlotKind k) => switch (k) {
      SlotKind.observe => const KindStyle(Color(0xFFDDF4F1), Color(0xFF0E6F69), Icons.visibility_outlined, 'assets/art/kind_observe.png'),
      SlotKind.course => const KindStyle(Color(0xFFECEBFD), Color(0xFF4B45C6), Icons.school_outlined, 'assets/art/kind_course.png'),
      SlotKind.rent => const KindStyle(Color(0xFFFFF4D6), Color(0xFF8A5A00), Icons.event_seat_outlined, 'assets/art/kind_rent.png'),
      SlotKind.cover => const KindStyle(Color(0xFFFCE4EA), Color(0xFFB23A57), Icons.swap_horiz, 'assets/art/kind_cover.png'),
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
