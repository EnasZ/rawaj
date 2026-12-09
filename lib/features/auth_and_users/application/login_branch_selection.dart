import 'package:rawaj/features/company_and_branches/domain/entities/company_entity.dart';

/// What the login screen should do with the branches the signed-in employee is
/// allowed to work in.
class LoginBranchSelection {
  const LoginBranchSelection({required this.branch, required this.choices});

  /// The branch the app opens on without asking, when there is only one.
  final BranchEntity? branch;

  /// The branches to offer when the employee has more than one.
  final List<BranchEntity> choices;

  bool get needsChoice => choices.length > 1;
}

/// Decides the branch step of the login flow.
///
/// An employee who is assigned to one branch is never asked: the app opens on
/// that branch, so the single-branch case behaves exactly as it did before.
/// With two or more branches the employee has to pick, because a cashier who is
/// dropped into whatever branch was last used opens the POS on another branch's
/// products. A remembered branch ([preferredBranchId]) is only moved to the top
/// of the list; it is never selected for the employee, since the point of the
/// step is that they choose where they are working.
LoginBranchSelection resolveLoginBranchSelection({
  required List<BranchEntity> branches,
  String? preferredBranchId,
}) {
  final selectable = branches.where((b) => b.isActive).toList();
  if (selectable.length <= 1) {
    return LoginBranchSelection(
      branch: selectable.isEmpty ? null : selectable.first,
      choices: const [],
    );
  }

  final preferred = preferredBranchId == null
      ? null
      : selectable.where((b) => b.id == preferredBranchId).firstOrNull;
  return LoginBranchSelection(
    branch: null,
    choices: [
      if (preferred != null) preferred,
      ...selectable.where((b) => b.id != preferred?.id),
    ],
  );
}
