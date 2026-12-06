import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';

import 'package:tahanan/core/app_colors.dart';
import 'package:tahanan/main.dart';
import 'package:tahanan/state/app_state.dart';
import 'package:tahanan/state/theme_controller.dart';

void main() {
  testWidgets('app boots into the white-green theme', (tester) async {
    tester.view.physicalSize = const Size(1200, 2400);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final state = AppState()..loading = false;

    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider<ThemeController>(
            create: (_) => ThemeController(),
          ),
          ChangeNotifierProvider<AppState>.value(value: state),
        ],
        child: const TahananApp(),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 800));
    await tester.pump(const Duration(milliseconds: 600));

    expect(find.byType(Scaffold), findsWidgets);

    final context = tester.element(find.byType(Scaffold).first);
    expect(
      Theme.of(context).scaffoldBackgroundColor,
      AppColors.background,
    );
    expect(Theme.of(context).brightness, Brightness.light);
  });
}
