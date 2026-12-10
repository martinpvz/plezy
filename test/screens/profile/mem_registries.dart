import 'dart:async';

import 'package:plezy/connection/connection.dart';
import 'package:plezy/connection/connection_registry.dart';
import 'package:plezy/profiles/profile.dart';
import 'package:plezy/profiles/profile_connection.dart';
import 'package:plezy/profiles/profile_connection_registry.dart';
import 'package:plezy/profiles/profile_registry.dart';

/// In-memory registries for widget tests. The real ones sit on Drift, whose
/// executor needs real async and would hang inside `testWidgets`' fake clock.
class MemProfileRegistry extends ProfileRegistry {
  MemProfileRegistry(super.db, [Iterable<Profile> initial = const []]) : rows = [...initial];

  final List<Profile> rows;
  final StreamController<List<Profile>> _changes = StreamController<List<Profile>>.broadcast();

  void _emit() => _changes.add(List.of(rows));

  @override
  Stream<List<Profile>> watchProfiles() async* {
    yield List.of(rows);
    yield* _changes.stream;
  }

  @override
  Future<List<Profile>> list() async => List.of(rows);

  @override
  Future<void> upsert(Profile profile) async {
    final i = rows.indexWhere((p) => p.id == profile.id);
    if (i < 0) {
      rows.add(profile);
    } else {
      rows[i] = profile;
    }
    _emit();
  }

  @override
  Future<void> rename(String id, String displayName, {void Function()? checkCurrent}) async {
    final i = rows.indexWhere((p) => p.id == id);
    rows[i] = rows[i].copyWith(displayName: displayName.trim());
    _emit();
  }

  @override
  Future<void> setAvatarKey(String id, String? avatarKey) async {
    final i = rows.indexWhere((p) => p.id == id);
    if (i < 0) return;
    rows[i] = rows[i].copyWith(avatarKey: avatarKey);
    _emit();
  }

  @override
  Future<void> markUsed(String id, DateTime at) async {}
}

class MemConnectionRegistry extends ConnectionRegistry {
  MemConnectionRegistry(super.db, [Iterable<Connection> initial = const []]) : rows = [...initial];

  final List<Connection> rows;

  @override
  Stream<List<Connection>> watchConnections() => Stream.value(List.of(rows));

  @override
  Future<List<Connection>> list() async => List.of(rows);

  @override
  Future<Connection?> get(String id) async => rows.where((c) => c.id == id).firstOrNull;
}

class MemProfileConnectionRegistry extends ProfileConnectionRegistry {
  MemProfileConnectionRegistry(super.db, [Iterable<ProfileConnection> initial = const []]) : rows = [...initial];

  final List<ProfileConnection> rows;
  final StreamController<void> _changes = StreamController<void>.broadcast();

  List<ProfileConnection> _forProfile(String id) => [
    for (final r in rows)
      if (r.profileId == id) r,
  ];

  @override
  Stream<List<ProfileConnection>> watchAll() async* {
    yield List.of(rows);
    yield* _changes.stream.map((_) => List.of(rows));
  }

  @override
  Stream<List<ProfileConnection>> watchForProfile(String profileId) async* {
    yield _forProfile(profileId);
    yield* _changes.stream.map((_) => _forProfile(profileId));
  }

  @override
  Future<List<ProfileConnection>> listForProfile(String profileId) async => _forProfile(profileId);

  @override
  Future<List<ProfileConnection>> listAll() async => List.of(rows);

  @override
  Future<void> setDefault(String profileId, String connectionId, {void Function()? checkCurrent}) async {
    for (var i = 0; i < rows.length; i++) {
      if (rows[i].profileId == profileId) rows[i] = rows[i].copyWith(isDefault: rows[i].connectionId == connectionId);
    }
    _changes.add(null);
  }
}
