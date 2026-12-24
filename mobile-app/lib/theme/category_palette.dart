// Expense category colors. Pure Dart so the data layer can seed from it.

/// The categories every install starts with, in display order, as
/// (name, ARGB color, icon key). Icon keys are resolved by `categoryIcon` in
/// `category_icons.dart`.
const List<(String name, int argb, String icon)> kDefaultCategories = [
  ('Grocery', 0xFFA6DA95, 'shopping_cart'),
  ('Restaurants', 0xFFF0C6C6, 'restaurant'),
  ('Shopping', 0xFFEED49F, 'shopping_bag'),
  ('Bills & Fees', 0xFFF5A97F, 'receipt_long'),
  ('Transportation', 0xFF8AADF4, 'directions_car'),
  ('Entertainment', 0xFFC6A0F6, 'movie'),
  ('Health', 0xFF8BD5CA, 'local_hospital'),
  ('Donation', 0xFFF5BDE6, 'volunteer_activism'),
];

/// Icon key for categories without a chosen (or a recognised) icon.
const String kFallbackCategoryIcon = 'category';

/// Catppuccin Macchiato accents, red excluded, offered when picking a color.
const List<int> kCategoryAccentPool = [
  0xFFF4DBD6, // rosewater
  0xFFF0C6C6, // flamingo
  0xFFF5BDE6, // pink
  0xFFC6A0F6, // mauve
  0xFFEE99A0, // maroon
  0xFFF5A97F, // peach
  0xFFEED49F, // yellow
  0xFFA6DA95, // green
  0xFF8BD5CA, // teal
  0xFF91D7E3, // sky
  0xFF7DC4E4, // sapphire
  0xFF8AADF4, // blue
  0xFFB7BDF8, // lavender
];
