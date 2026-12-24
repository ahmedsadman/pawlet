import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pawlet/theme/category_icons.dart';
import 'package:pawlet/theme/category_palette.dart';

void main() {
  final all = [for (final g in kCategoryIconGroups) ...g.$2];

  test('catalogue has exactly 64 unique keys', () {
    expect(all.length, 64);
    expect(all.toSet().length, 64);
  });

  test('group titles and sizes match the spec', () {
    expect(
      [for (final g in kCategoryIconGroups) (g.$1, g.$2.length)],
      [
        ('Food & drink', 8),
        ('Transport', 7),
        ('Home & utilities', 10),
        ('Shopping', 4),
        ('Health & care', 7),
        ('Family & pets', 5),
        ('Leisure & travel', 9),
        ('Money & work', 9),
        ('Giving & faith', 4),
        ('Other', 1),
      ],
    );
  });

  test('every default category icon is in the catalogue', () {
    for (final d in kDefaultCategories) {
      expect(all, contains(d.$3));
    }
  });

  test('fallback key is in the catalogue', () {
    expect(all, contains(kFallbackCategoryIcon));
  });

  test('categoryIcon resolves known keys to outlined icons', () {
    expect(categoryIcon('restaurant'), Icons.restaurant_outlined);
    expect(categoryIcon('mosque'), Icons.mosque_outlined);
  });

  test('every key resolves to a non-fallback icon except category', () {
    for (final k in all.where((k) => k != 'category')) {
      expect(categoryIcon(k), isNot(Icons.category_outlined), reason: k);
    }
  });

  test('unknown or null key falls back', () {
    expect(categoryIcon('nope'), Icons.category_outlined);
    expect(categoryIcon(null), Icons.category_outlined);
  });
}
