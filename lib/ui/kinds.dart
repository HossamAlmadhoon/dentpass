import 'package:flutter/material.dart';

import 'package:dentpass/data/models.dart';
import 'package:dentpass/l10n/app_localizations.dart';

class KindStyle {
  const KindStyle(this.tint, this.ink, this.icon, {required this.dark});

  /// Soft background for the kind's icon and its picture when [dark] is false.
  final Color tint;

  /// Icons and text on [tint].
  final Color ink;
  final IconData icon;

  /// Whether a slot of this kind without photos shows a plum picture (true) or a sand one.
  final bool dark;
}

/// Watching and covering get plum pictures, courses and chairs sand ones, so a list alternates.
KindStyle kindStyle(SlotKind k) => switch (k) {
      SlotKind.observe => const KindStyle(Color(0xFFF5EEF2), Color(0xFF5A3A54), Icons.visibility_outlined, dark: true),
      SlotKind.course => const KindStyle(Color(0xFFF1E8E0), Color(0xFF6B4E3D), Icons.school_outlined, dark: false),
      SlotKind.rent => const KindStyle(Color(0xFFF1E8E0), Color(0xFF6B4E3D), Icons.event_seat_outlined, dark: false),
      SlotKind.cover => const KindStyle(Color(0xFFF5EEF2), Color(0xFF5A3A54), Icons.swap_horiz_rounded, dark: true),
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
