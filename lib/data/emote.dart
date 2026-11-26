/// رسالة دردشة سريعة (عبارة جاهزة) من لاعب.
class Emote {
  const Emote({required this.seat, required this.text});
  final int seat;
  final String text;
}

/// العبارات السريعة بطابع الديوانية الكويتية (لا نسمح بنص حر لتفادي الإساءة).
const List<String> kQuickPhrases = [
  '👏 كفو والله!',
  '🔥 العب!',
  '😅 يا ساتر',
  '🤝 شريكي',
  '😎 باون؟',
  '⏳ يلا بسرعة',
  '🫖 حياكم بالديوانية',
  '🙏 معلش تعوضها',
  '👏 أحسنت!',
  '⏳ بسرعة',
  '😎 أنا الأقوى',
  '🙏 معلش',
];

// Keep IDs stable when changing labels or the order of the message picker.
const Map<String, String> kQuickVoiceIds = {
  '👏 كفو والله!': 'well_played',
  '🔥 العب!': 'play',
  '😅 يا ساتر': 'surprise',
  '🤝 شريكي': 'partner',
  '😎 باون؟': 'bid',
  '⏳ يلا بسرعة': 'your_move',
  '🫖 حياكم بالديوانية': 'welcome',
  '🙏 معلش تعوضها': 'next_time',
  '👏 أحسنت!': 'nice',
  '⏳ بسرعة': 'hurry',
  '😎 أنا الأقوى': 'confident',
  '🙏 معلش': 'sorry',
};

String? tableVoiceAsset(int seat, String phrase) {
  final id = kQuickVoiceIds[phrase];
  if (seat < 0 || seat > 3 || id == null) return null;
  return 'sounds/player_${seat}_$id.mp3';
}
