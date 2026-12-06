import 'dart:convert';

import 'models.dart';

int stamp(Account account) => account.updatedAt ?? account.createdAt;

int _compareIds(String a, String b) => a.compareTo(b);

/// What travels to the cloud: accounts and deletions only, never local settings or tokens.
Map<String, Object?> snapshot(VaultData source) {
  final ids = source.deleted.keys.toList()..sort(_compareIds);
  final accounts = [...source.accounts]..sort((a, b) => _compareIds(a.id, b.id));
  return {
    'version': 1,
    'accounts': [for (final account in accounts) account.toJson()],
    'deleted': {for (final id in ids) id: source.deleted[id]},
  };
}

/// Stable text for comparing two states; equal content gives equal text on every machine.
String fingerprint(VaultData source) => jsonEncode(snapshot(source));

/// Merges another copy into the local vault. The result is the same whichever
/// side is "local", so two machines settle on one state:
/// - per account, the newer change wins (ties broken by content);
/// - a deletion wins over any change made before it;
/// - one secret added on two machines keeps the oldest entry.
/// Local settings are kept as they are.
VaultData mergeVaults(VaultData local, VaultData remote) {
  final deleted = <String, int>{...local.deleted};
  remote.deleted.forEach((id, time) {
    final current = deleted[id] ?? 0;
    deleted[id] = time > current ? time : current;
  });

  final byId = <String, Account>{};
  for (final account in [...local.accounts, ...remote.accounts]) {
    final current = byId[account.id];
    if (current == null) {
      byId[account.id] = account;
      continue;
    }
    final diff = stamp(account) - stamp(current);
    if (diff > 0) {
      byId[account.id] = account;
    } else if (diff == 0) {
      final a = jsonEncode(account.toJson());
      final b = jsonEncode(current.toJson());
      if (a.compareTo(b) > 0) byId[account.id] = account;
    }
  }

  final alive = byId.values.where((account) {
    final gone = deleted[account.id];
    return !(gone != null && gone >= stamp(account));
  }).toList();

  final bySecret = <String, Account>{};
  for (final account in alive) {
    final kept = bySecret[account.secret];
    if (kept == null) {
      bySecret[account.secret] = account;
      continue;
    }
    final older =
        account.createdAt < kept.createdAt ||
        (account.createdAt == kept.createdAt && account.id.compareTo(kept.id) < 0);
    final winner = older ? account : kept;
    final loser = older ? kept : account;
    bySecret[account.secret] = winner;
    final current = deleted[loser.id] ?? 0;
    deleted[loser.id] = stamp(loser) > current ? stamp(loser) : current;
  }

  final keptIds = {for (final account in bySecret.values) account.id};
  final order = <String, int>{};
  for (var i = 0; i < local.accounts.length; i++) {
    order.putIfAbsent(local.accounts[i].id, () => i);
  }
  final accounts = alive.where((account) => keptIds.contains(account.id)).toList();
  // Stable sort: local order first, newcomers after, oldest first.
  final indexed = [for (var i = 0; i < accounts.length; i++) (i, accounts[i])];
  indexed.sort((x, y) {
    final ox = order[x.$2.id];
    final oy = order[y.$2.id];
    int byOrder;
    if (ox == null && oy == null) {
      byOrder = 0;
    } else if (ox == null) {
      byOrder = 1;
    } else if (oy == null) {
      byOrder = -1;
    } else {
      byOrder = ox - oy;
    }
    if (byOrder != 0) return byOrder;
    final byCreated = x.$2.createdAt - y.$2.createdAt;
    if (byCreated != 0) return byCreated;
    return x.$1 - y.$1;
  });

  return local.copyWith(accounts: [for (final item in indexed) item.$2], deleted: deleted);
}
