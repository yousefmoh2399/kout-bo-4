import 'package:flutter/material.dart';

import '../core/sound.dart';
import '../core/theme.dart';
import '../domain/card.dart';
import '../domain/rules.dart';
import 'card_view.dart';
import 'widgets.dart';

class DiwaniyaChallenges extends StatefulWidget {
  const DiwaniyaChallenges({super.key});

  @override
  State<DiwaniyaChallenges> createState() => _DiwaniyaChallengesState();
}

typedef _Position = ({
  String title,
  String explanation,
  Trick trick,
  Suit trump,
  int bid,
  List<PlayingCard> hand,
});

const _positions = <_Position>[
  (
    title: 'اتبع نوع اللمّة',
    explanation:
        'إذا معك ورقة من نوع اللمّة، لازم تتبع النوع. الحكم ما يلغي القاعدة.',
    trump: Suit.spades,
    bid: 6,
    trick: Trick(
      plays: [
        PlayedCard(player: 3, card: PlayingCard.suited(Suit.hearts, Rank.king)),
      ],
    ),
    hand: [
      PlayingCard.suited(Suit.spades, Rank.ace),
      PlayingCard.suited(Suit.hearts, Rank.seven),
      PlayingCard.suited(Suit.clubs, Rank.queen),
    ],
  ),
  (
    title: 'بداية لمّة بطلب ٨',
    explanation:
        'فريق المزايد بـ٨ يقدر يبدأ بالبكر. العوير ينتظر خروج أوراق الحكم الكبيرة.',
    trump: Suit.clubs,
    bid: 8,
    trick: Trick(),
    hand: [
      PlayingCard.joker(JokerKind.black),
      PlayingCard.joker(JokerKind.red),
    ],
  ),
  (
    title: 'البكر وسط اللمّة',
    explanation: 'تقدر تلعب البكر أثناء اللمّة حتى لو معك من نوعها.',
    trump: Suit.diamonds,
    bid: 5,
    trick: Trick(
      plays: [
        PlayedCard(player: 3, card: PlayingCard.suited(Suit.clubs, Rank.king)),
      ],
    ),
    hand: [
      PlayingCard.joker(JokerKind.red),
      PlayingCard.suited(Suit.diamonds, Rank.jack),
      PlayingCard.suited(Suit.spades, Rank.six),
    ],
  ),
];

class _DiwaniyaChallengesState extends State<DiwaniyaChallenges> {
  int _index = 0;
  int _correct = 0;
  PlayingCard? _selection;

  bool get _complete => _index == _positions.length;

  void _select(PlayingCard card, List<PlayingCard> legal) {
    if (_selection != null) return;
    final correct = legal.contains(card);
    setState(() {
      _selection = card;
      if (correct) _correct++;
    });
    SoundService.instance.play(correct ? Sfx.win : Sfx.click);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('تحديات الديوانية')),
      body: FeltBackground(
        child: SafeArea(
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 560),
              child: ListView(
                padding: const EdgeInsets.all(20),
                shrinkWrap: true,
                children: [
                  if (_complete)
                    GlassCard(
                      child: Column(
                        children: [
                          const Icon(
                            Icons.stars_outlined,
                            size: 44,
                            color: AppColors.gold,
                          ),
                          const SizedBox(height: 12),
                          Text(
                            'أجبت صح في $_correct من ${_positions.length} تحديات',
                          ),
                          const SizedBox(height: 16),
                          GoldButton(
                            label: 'ابدأ من جديد',
                            onPressed: () => setState(() {
                              _index = 0;
                              _correct = 0;
                              _selection = null;
                            }),
                          ),
                        ],
                      ),
                    )
                  else
                    _buildPosition(_positions[_index]),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildPosition(_Position position) {
    final legal = Rules.legalPlays(
      hand: position.hand,
      trick: position.trick,
      trump: position.trump,
      bid: position.bid,
      player: 0,
      bidderTeam: 0,
      playedCards: const [],
    );
    final selected = _selection;
    return GlassCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          LinearProgressIndicator(value: (_index + 1) / _positions.length),
          const SizedBox(height: 16),
          Text(
            position.title,
            style: Theme.of(context).textTheme.headlineSmall,
          ),
          const SizedBox(height: 8),
          Text(
            'الحكم ${position.trump.nameAr} ${position.trump.symbol} • طلب فريقك ${position.bid}',
          ),
          if (position.trick.plays.isNotEmpty) ...[
            const SizedBox(height: 16),
            for (final play in position.trick.plays)
              Text('افتُتحت اللمّة بـ${play.card.nameAr}'),
          ],
          const SizedBox(height: 16),
          const Text('اختر ورقة مسموح تلعبها'),
          const SizedBox(height: 12),
          Wrap(
            alignment: WrapAlignment.center,
            spacing: 12,
            runSpacing: 12,
            children: [
              for (final card in position.hand)
                Semantics(
                  button: true,
                  label: card.nameAr,
                  selected: card == selected,
                  child: InkWell(
                    borderRadius: BorderRadius.circular(8),
                    onTap: selected == null ? () => _select(card, legal) : null,
                    child: PlayingCardView(
                      card: card,
                      width: 56,
                      highlighted: selected != null && legal.contains(card),
                      dimmed: selected != null && !legal.contains(card),
                    ),
                  ),
                ),
            ],
          ),
          if (selected != null) ...[
            const SizedBox(height: 16),
            Semantics(
              liveRegion: true,
              child: Text(
                '${legal.contains(selected) ? 'صح!' : 'هالورقة ما تنلعب هنا.'} ${position.explanation}',
              ),
            ),
            const SizedBox(height: 12),
            GoldButton(
              label: _index == _positions.length - 1
                  ? 'اعرض النتيجة'
                  : 'الموقف التالي',
              onPressed: () => setState(() {
                _selection = null;
                _index++;
              }),
            ),
          ],
        ],
      ),
    );
  }
}
