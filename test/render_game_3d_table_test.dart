import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:test_build_game/bloc/game_bloc.dart';
import 'package:test_build_game/core/sound.dart';
import 'package:test_build_game/core/theme.dart';
import 'package:test_build_game/domain/card.dart';
import 'package:test_build_game/domain/deck.dart';
import 'package:test_build_game/domain/rules.dart';
import 'package:test_build_game/ui/game_page.dart';

void main() {
  setUpAll(() {
    TestWidgetsFlutterBinding.ensureInitialized();
    SoundService.instance.enabled.value = false;
  });

  testWidgets('Render and capture 3D Table in Landscape and Portrait', (
    tester,
  ) async {
    final output = Directory.systemTemp.createTempSync('kout-table-preview-');
    debugPrint('Table previews: ${output.path}');
    await tester.runAsync(() async {
      final font = FontLoader('Tajawal');
      font.addFont(rootBundle.load('assets/fonts/Tajawal-Regular.ttf'));
      final icons = FontLoader('MaterialIcons');
      icons.addFont(rootBundle.load('fonts/MaterialIcons-Regular.otf'));
      await Future.wait([font.load(), icons.load()]);
    });

    final hand0 = [
      const PlayingCard.suited(Suit.hearts, Rank.ace),
      const PlayingCard.suited(Suit.hearts, Rank.king),
      const PlayingCard.suited(Suit.hearts, Rank.queen),
      const PlayingCard.suited(Suit.hearts, Rank.jack),
      const PlayingCard.suited(Suit.spades, Rank.ace),
      const PlayingCard.suited(Suit.diamonds, Rank.king),
      const PlayingCard.joker(JokerKind.red),
      const PlayingCard.suited(Suit.clubs, Rank.ten),
    ];
    final hand1 = List.generate(
      7,
      (i) => PlayingCard.suited(Suit.clubs, Rank.values[i]),
    );
    final hand2 = List.generate(
      7,
      (i) => PlayingCard.suited(Suit.diamonds, Rank.values[i]),
    );
    final hand3 = List.generate(
      7,
      (i) => PlayingCard.suited(Suit.spades, Rank.values[i]),
    );

    final trickPlays = [
      const PlayedCard(
        player: 2,
        card: PlayingCard.suited(Suit.hearts, Rank.nine),
      ),
      const PlayedCard(
        player: 1,
        card: PlayingCard.suited(Suit.hearts, Rank.seven),
      ),
      const PlayedCard(
        player: 3,
        card: PlayingCard.suited(Suit.diamonds, Rank.eight),
      ),
    ];

    final state = GameState(
      phase: GamePhase.playing,
      scores: const [14, 8],
      tricksWon: const [2, 1],
      hands: [hand0, hand1, hand2, hand3],
      currentPlayer: 0,
      bidder: 0,
      highestBid: 6,
      bids: const [6, 0, 5, 0],
      dealer: 1,
      trump: Suit.hearts,
      roundNumber: 1,
      names: const ['أنت', 'عبود', 'سالم', 'عبدالله'],
      trick: Trick(plays: trickPlays),
      turnEndsAt: DateTime.now().add(const Duration(seconds: 18)),
      autoSeats: const {1, 3},
    );

    final theme = ThemeData(
      useMaterial3: true,
      fontFamily: 'Tajawal',
      brightness: Brightness.dark,
      scaffoldBackgroundColor: AppColors.feltDark,
      colorScheme: ColorScheme.fromSeed(
        seedColor: AppColors.felt,
        brightness: Brightness.dark,
        primary: AppColors.gold,
      ),
    );

    // --- Capture Landscape (844 x 390 - Matching competitor screenshot) ---
    tester.view.physicalSize = const Size(844, 390);
    tester.view.devicePixelRatio = 1.0;

    final blocLandscape = GameBloc(
      localSeat: 0,
      names: state.names,
      remote: true,
      botsEnabled: false,
    )..add(StateReceived(state));

    final landscapeKey = GlobalKey();

    await tester.pumpWidget(
      MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: theme,
        home: Directionality(
          textDirection: TextDirection.rtl,
          child: RepaintBoundary(
            key: landscapeKey,
            child: SizedBox(
              width: 844,
              height: 390,
              child: GamePage(bloc: blocLandscape),
            ),
          ),
        ),
      ),
    );

    await tester.pump();
    await tester.pump(const Duration(milliseconds: 1800));
    final renderContext = landscapeKey.currentContext!;
    await tester.runAsync(() async {
      for (final asset in [
        for (final card in Deck.build()) card.assetPath,
        for (var seat = 0; seat < 4; seat++) 'assets/diwaniya/player_$seat.jpg',
      ]) {
        await precacheImage(AssetImage(asset), renderContext);
      }
    });
    await tester.pump();

    await tester.runAsync(() async {
      final boundary =
          landscapeKey.currentContext!.findRenderObject()
              as RenderRepaintBoundary;
      final image = await boundary.toImage(pixelRatio: 2.0);
      final byteData = await image.toByteData(format: ui.ImageByteFormat.png);
      final bytes = byteData!.buffer.asUint8List();

      final outPathLandscape = '${output.path}/landscape.png';
      File(outPathLandscape).writeAsBytesSync(bytes);
    });

    await tester.pumpWidget(const SizedBox());
    await tester.pump();

    // --- Capture Portrait (390 x 844) ---
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;

    final blocPortrait = GameBloc(
      localSeat: 0,
      names: state.names,
      remote: true,
      botsEnabled: false,
    )..add(StateReceived(state));

    final portraitKey = GlobalKey();

    await tester.pumpWidget(
      MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: theme,
        home: Directionality(
          textDirection: TextDirection.rtl,
          child: RepaintBoundary(
            key: portraitKey,
            child: SizedBox(
              width: 390,
              height: 844,
              child: GamePage(bloc: blocPortrait),
            ),
          ),
        ),
      ),
    );

    await tester.pump();
    await tester.pump(const Duration(milliseconds: 1800));

    await tester.runAsync(() async {
      final boundary =
          portraitKey.currentContext!.findRenderObject()
              as RenderRepaintBoundary;
      final image = await boundary.toImage(pixelRatio: 2.0);
      final byteData = await image.toByteData(format: ui.ImageByteFormat.png);
      final bytes = byteData!.buffer.asUint8List();

      final outPathPortrait = '${output.path}/portrait.png';
      File(outPathPortrait).writeAsBytesSync(bytes);
    });

    await tester.pumpWidget(const SizedBox());
    await tester.pump();
  });
}
