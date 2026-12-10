import '../i18n/strings.g.dart';

/// One titled row of the built-in avatar picker.
class KAvatarRow {
  const KAvatarRow(this.id, this.keys);

  /// Row id (matches `profiles.avatars.rows`).
  final String id;
  final List<String> keys;

  String get title => switch (id) {
    'creatures' => t.profiles.avatars.rows.creatures,
    'characters' => t.profiles.avatars.rows.characters,
    'snacks' => t.profiles.avatars.rows.snacks,
    'kinora' => t.profiles.avatars.rows.kinora,
    _ => id,
  };
}

/// The built-in avatar catalog (artwork in `assets/kinora/avatars/`).
abstract final class KAvatarCatalog {
  static const rows = <KAvatarRow>[
    KAvatarRow('creatures', ['zorro', 'buho', 'gato', 'oso', 'panda', 'pinguino', 'rana', 'conejo']),
    KAvatarRow('characters', ['robot', 'alien', 'fantasma', 'vampiro', 'astronauta', 'ninja', 'pirata', 'mago']),
    KAvatarRow('snacks', ['palomitas', 'refresco', 'dona', 'helado', 'pizza', 'taco', 'elote', 'concha']),
    KAvatarRow('kinora', ['k-hueso', 'k-noche', 'k-oceano', 'k-atardecer', 'k-aurora', 'k-ciruela']),
  ];

  /// Every key, in display order.
  static final List<String> keys = [for (final row in rows) ...row.keys];
  static final Set<String> _keySet = keys.toSet();

  static bool contains(String key) => _keySet.contains(key);

  /// Asset path for [key], or null when it is not in the catalog.
  static String? assetPathFor(String key) => contains(key) ? 'assets/kinora/avatars/$key.webp' : null;

  /// Localized display name for [key] (falls back to the key itself).
  static String nameFor(String key) => switch (key) {
    'zorro' => t.profiles.avatars.names.zorro,
    'buho' => t.profiles.avatars.names.buho,
    'gato' => t.profiles.avatars.names.gato,
    'oso' => t.profiles.avatars.names.oso,
    'panda' => t.profiles.avatars.names.panda,
    'pinguino' => t.profiles.avatars.names.pinguino,
    'rana' => t.profiles.avatars.names.rana,
    'conejo' => t.profiles.avatars.names.conejo,
    'robot' => t.profiles.avatars.names.robot,
    'alien' => t.profiles.avatars.names.alien,
    'fantasma' => t.profiles.avatars.names.fantasma,
    'vampiro' => t.profiles.avatars.names.vampiro,
    'astronauta' => t.profiles.avatars.names.astronauta,
    'ninja' => t.profiles.avatars.names.ninja,
    'pirata' => t.profiles.avatars.names.pirata,
    'mago' => t.profiles.avatars.names.mago,
    'palomitas' => t.profiles.avatars.names.palomitas,
    'refresco' => t.profiles.avatars.names.refresco,
    'dona' => t.profiles.avatars.names.dona,
    'helado' => t.profiles.avatars.names.helado,
    'pizza' => t.profiles.avatars.names.pizza,
    'taco' => t.profiles.avatars.names.taco,
    'elote' => t.profiles.avatars.names.elote,
    'concha' => t.profiles.avatars.names.concha,
    'k-hueso' => t.profiles.avatars.names.kHueso,
    'k-noche' => t.profiles.avatars.names.kNoche,
    'k-oceano' => t.profiles.avatars.names.kOceano,
    'k-atardecer' => t.profiles.avatars.names.kAtardecer,
    'k-aurora' => t.profiles.avatars.names.kAurora,
    'k-ciruela' => t.profiles.avatars.names.kCiruela,
    _ => key,
  };
}

/// Parsed form of a persisted avatar key: `kinora:<key>` or `file:<fileName>`.
sealed class ProfileAvatarKey {
  const ProfileAvatarKey();

  static const catalogPrefix = 'kinora:';
  static const filePrefix = 'file:';

  static String catalog(String key) => '$catalogPrefix$key';
  static String file(String fileName) => '$filePrefix$fileName';

  /// Null for null, blank or malformed input (callers fall back to the default picture).
  static ProfileAvatarKey? parse(String? encoded) {
    if (encoded == null) return null;
    if (encoded.startsWith(catalogPrefix)) {
      final key = encoded.substring(catalogPrefix.length);
      return KAvatarCatalog.contains(key) ? CatalogAvatarKey(key) : null;
    }
    if (encoded.startsWith(filePrefix)) {
      final name = encoded.substring(filePrefix.length);
      // Reject anything that could escape the avatars directory.
      if (name.isEmpty || name.contains('/') || name.contains(r'\') || name.contains('..')) return null;
      return FileAvatarKey(name);
    }
    return null;
  }
}

final class CatalogAvatarKey extends ProfileAvatarKey {
  const CatalogAvatarKey(this.key);
  final String key;
}

final class FileAvatarKey extends ProfileAvatarKey {
  const FileAvatarKey(this.fileName);
  final String fileName;
}
