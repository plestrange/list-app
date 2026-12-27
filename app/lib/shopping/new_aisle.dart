import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/shopping_models.dart';
import '../data/shopping_repository.dart';
import '../folders/folder_dialogs.dart';
import 'aisle_rules.dart';
import 'list_providers.dart';

String _key(String name) => name.trim().toLowerCase();

/// The aisle called [name], ignoring case and spaces around it.
Aisle? aisleNamed(List<Aisle> aisles, String name) {
  for (final a in aisles) {
    if (_key(a.name) == _key(name)) return a;
  }
  return null;
}

/// Whether [name] is what the list calls items without an aisle.
bool isOtherName(String name) => _key(name) == 'other';

/// The key of the starter aisle called [name], so that a new aisle gets its rules.
/// Null when there is none, or when one of [aisles] has them already.
String? ruleAisleFor(String name, List<Aisle> aisles, AisleRules? rules) {
  for (final rule in rules?.aisles ?? const <RuleAisle>[]) {
    if (_key(rule.name) == _key(name)) {
      return aisles.any((a) => a.ruleAisle == rule.key) ? null : rule.key;
    }
  }
  return null;
}

/// Asks for a name and makes the aisle, last on the list, or finds the one already
/// called that. The ID is empty for Other. Null when cancelled, or when the list's
/// aisles aren't loaded: it couldn't tell whether there is one.
Future<({String id, bool existed})?> showNewAisleDialog(
  BuildContext context,
  WidgetRef ref,
  String listId,
) async {
  final name = await showNameDialog(
    context,
    title: 'New aisle',
    action: 'Create',
  );
  if (name == null || !context.mounted) return null;
  if (isOtherName(name)) return (id: '', existed: true);
  final aisles = ref.read(aislesProvider(listId)).value;
  if (aisles == null) return null;
  if (aisleNamed(aisles, name) case final aisle?) {
    return (id: aisle.id, existed: true);
  }
  final id = ref
      .read(shoppingRepositoryProvider)
      .createAisle(
        listId,
        name,
        ruleAisle: ruleAisleFor(
          name,
          aisles,
          ref.read(aisleRulesProvider).value,
        ),
      );
  return (id: id, existed: false);
}
