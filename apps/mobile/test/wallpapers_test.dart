import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:pingo/design_system/appearance.dart';

void main() {
  test('20 bundled photo wallpapers, 5 per category, all present on disk and licensed', () {
    expect(photoWallpapers().length, 20);
    for (final (c, _) in photoWallpaperCategories) {
      expect(photoWallpapers(c).length, 5, reason: c);
    }
    for (final w in photoWallpapers()) {
      expect(isPhotoWallpaper(w), isTrue);
      expect(File(photoWallpaperAsset(w)).existsSync(), isTrue, reason: w);
    }
    final licence = File('assets/wallpapers/LICENSE.md').readAsStringSync();
    expect(licence, contains('Unsplash License'));
    expect(isPhotoWallpaper('dots'), isFalse);
  });
}
