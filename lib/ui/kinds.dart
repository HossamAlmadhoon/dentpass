import 'package:flutter/material.dart';

import 'package:dentpass/data/models.dart';
import 'package:dentpass/l10n/app_localizations.dart';
import 'package:dentpass/theme.dart';

class KindStyle {
  const KindStyle(this.tint, this.ink, this.icon, this.art);
  final Color tint;
  final Color ink;
  final IconData icon;

  /// The kind's artwork (assets/art), shown when a slot has no photos.
  final String art;
}

KindStyle kindStyle(SlotKind k) => switch (k) {
      SlotKind.observe => const KindStyle(AppColors.studio, AppColors.ink, Icons.visibility_outlined, 'assets/art/observe.png'),
      SlotKind.course => const KindStyle(AppColors.studio, AppColors.ink, Icons.school_outlined, 'assets/art/course.png'),
      SlotKind.rent => const KindStyle(AppColors.studio, AppColors.ink, Icons.chair_outlined, 'assets/art/rent.png'),
      SlotKind.cover => const KindStyle(AppColors.studio, AppColors.ink, Icons.swap_horiz, 'assets/art/cover.png'),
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
