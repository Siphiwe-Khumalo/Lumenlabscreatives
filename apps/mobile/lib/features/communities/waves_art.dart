import 'package:material_ui/material_ui.dart';

import '../../core/models.dart';

/// Art direction for Waves: South African photos (Unsplash, bundled in the app) for the
/// "Explore by vibe" tiles and for each Wave's cover. Frontend only: a Wave's cover is picked
/// from what its name and description are about.
class WaveVibe {
  const WaveVibe(this.id, this.label, this.search, this.keywords, this.credit);
  final String id, label;

  /// What tapping the tile searches for.
  final String search;
  final List<String> keywords;
  final String credit; // photographer (Unsplash)

  String get asset => 'assets/waves/$id.jpg';
}

const waveVibes = [
  WaveVibe('food', 'Food & braai', 'food', ['food', 'braai', 'cook', 'recipe', 'kitchen', 'eat', 'chef', 'shisa', 'kota', 'bake'], 'Jaco Pretorius'),
  WaveVibe('nightlife', 'Music & nightlife', 'music', ['music', 'amapiano', 'dj', 'party', 'night', 'gig', 'dance', 'event', 'club'], 'Soweto Graphics'),
  WaveVibe('sport', 'Sport & fitness', 'sport', ['sport', 'run', 'gym', 'fit', 'soccer', 'football', 'rugby', 'cricket', 'netball', 'club'], 'Sweet Life'),
  WaveVibe('business', 'Business & hustle', 'business', ['business', 'hustle', 'startup', 'money', 'invest', 'career', 'jobs', 'market', 'sale', 'shop'], 'Simon Hurry'),
  WaveVibe('neighbourhood', 'My neighbourhood', 'street', ['street', 'neighbour', 'community', 'ward', 'kasi', 'township', 'res', 'estate', 'news', 'local'], 'Soweto Graphics'),
  WaveVibe('travel', 'Travel & outdoors', 'travel', ['travel', 'hike', 'trip', 'outdoor', 'mountain', 'road', 'camp', 'nature'], 'Timo Wielink'),
  WaveVibe('culture', 'Culture & heritage', 'culture', ['culture', 'heritage', 'tradition', 'art', 'church', 'faith', 'dance', 'language'], 'Steward Masweneng'),
  WaveVibe('beach', 'Beach & summer', 'beach', ['beach', 'surf', 'summer', 'durban', 'ocean', 'swim', 'holiday'], 'Brahm Meyer'),
  WaveVibe('style', 'Style & beauty', 'style', ['style', 'fashion', 'beauty', 'hair', 'nails', 'thrift', 'outfit', 'makeup'], 'Soweto Graphics'),
];

/// The hero photo on the Waves home (Sweet Life, Johannesburg).
const waveHeroAsset = 'assets/waves/hero.jpg';

/// The cover for a Wave: the vibe its name/description is about, else a stable pick.
WaveVibe vibeFor(Community cm) {
  final text = '${cm.name} ${cm.handle} ${cm.description}'.toLowerCase();
  for (final v in waveVibes) {
    if (v.keywords.any(text.contains)) return v;
  }
  final h = cm.id.codeUnits.fold<int>(0, (a, b) => (a * 31 + b) & 0x7fffffff);
  return waveVibes[h % waveVibes.length];
}

/// A rounded photo of a Wave's vibe (cards, headers).
class WaveCover extends StatelessWidget {
  const WaveCover({super.key, required this.community, this.width, this.height, this.radius = 18});
  final Community community;
  final double? width, height;
  final double radius;

  @override
  Widget build(BuildContext context) => ClipRRect(
        borderRadius: BorderRadius.circular(radius),
        child: Image.asset(vibeFor(community).asset, width: width, height: height, fit: BoxFit.cover, cacheWidth: 640),
      );
}

/// Credit line for the bundled photos.
String get wavePhotoCredits => 'Photos: ${{for (final v in waveVibes) v.credit, 'Sweet Life'}.join(', ')} on Unsplash';
