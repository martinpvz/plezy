import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/utils/sort_key.dart';

void main() {
  test('folds case and Latin accents', () {
    expect(foldedSortKey('Élite'), 'elite');
    expect(foldedSortKey('ÁNGEL'), 'angel');
    expect(foldedSortKey('Pokémon: Año 2'), 'pokemon: ano 2');
    expect(foldedSortKey('Straße Œuvre'), 'strasse oeuvre');
    expect(foldedSortKey('Plain'), 'plain');
  });

  test('an accented title sorts before Z', () {
    final titles = ['Zorro', 'Élite', 'Ángel']..sort((a, b) => foldedSortKey(a).compareTo(foldedSortKey(b)));
    expect(titles, ['Ángel', 'Élite', 'Zorro']);
  });
}
