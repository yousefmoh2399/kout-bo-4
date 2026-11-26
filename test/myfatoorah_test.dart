import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:test_build_game/bloc/auth_cubit.dart';
import 'package:test_build_game/core/theme.dart';
import 'package:test_build_game/data/myfatoorah_service.dart';
import 'package:test_build_game/ui/store_page.dart';

void main() {
  test(
    'creates checkout using only the catalog product and platform',
    () async {
      final service = MyFatoorahService(
        invoke: (body) async {
          expect(body, {
            'action': 'mf_create',
            'product_id': 'coins_500',
            'method': 'all',
            'platform': 'web',
          });
          return {
            'ok': true,
            'payment_id': 'payment-123',
            'url': 'https://demo.myfatoorah.com/checkout',
          };
        },
      );
      final checkout = await service.createInvoice('coins_500', 'web');
      expect(checkout.id, 'payment-123');
      expect(checkout.url.host, 'demo.myfatoorah.com');
    },
  );

  test('refuses an invalid checkout URL', () async {
    final service = MyFatoorahService(
      invoke: (_) async => {
        'ok': true,
        'payment_id': 'payment-123',
        'url': 'http://demo.myfatoorah.com/checkout',
      },
    );
    await expectLater(
      service.createInvoice('coins_500', 'web'),
      throwsFormatException,
    );
  });

  test('reads only the server settlement state', () async {
    final service = MyFatoorahService(
      invoke: (body) async {
        expect(body, {'action': 'mf_status', 'payment_id': 'payment-123'});
        return {'ok': true, 'status': 'pending'};
      },
    );
    expect(await service.status('payment-123'), 'pending');
  });

  testWidgets('iOS store has no external payment or placeholder prices', (
    tester,
  ) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    tester.view.physicalSize = const Size(320, 660);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      BlocProvider<AuthCubit>(
        create: (_) => AuthCubit(null),
        child: MaterialApp(
          theme: AppTheme.dark,
          home: const Directionality(
            textDirection: TextDirection.rtl,
            child: StorePage(),
          ),
        ),
      ),
    );
    await tester.pump();
    expect(find.text('متجر النقاط'), findsOneWidget);
    expect(find.textContaining('App Store'), findsOneWidget);
    expect(find.textContaining('ماي فاتورة'), findsNothing);
    expect(find.text('0.500 د.ك'), findsNothing);
    final buttons = tester.widgetList<ElevatedButton>(
      find.byType(ElevatedButton),
    );
    expect(buttons, isNotEmpty);
    expect(buttons.every((button) => button.onPressed == null), isTrue);
    expect(tester.takeException(), isNull);
    debugDefaultTargetPlatformOverride = null;
  });
}
