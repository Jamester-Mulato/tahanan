import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:provider/provider.dart';

import 'package:tahanan/core/app_theme.dart';
import 'package:tahanan/screens/login.dart';
import 'package:tahanan/services/api_client.dart';
import 'package:tahanan/state/app_state.dart';
import 'package:tahanan/widgets/premium/premium_kit.dart';

MockClient _loginFailsOnce() => MockClient((request) async {
      switch (request.url.path) {
        case '/api/auth/recaptcha':
          return http.Response(
            jsonEncode({'enabled': false, 'siteKey': ''}),
            200,
          );
        case '/api/auth/captcha':
          return http.Response(
            jsonEncode({
              'id': 'captcha-1',
              'question': 'What is 2 + 2?',
            }),
            200,
          );
        case '/api/auth/login':
          return http.Response(
            jsonEncode({
              'error': 'INVALID_CREDENTIALS',
              'message': 'Invalid username or password.',
              'details': {'attempts': 1},
            }),
            401,
          );
        default:
          return http.Response('{}', 404);
      }
    });

void main() {
  testWidgets('a failed sign-in shows the attempt count', (tester) async {
    final state = AppState(
      api: ApiClient(
        client: _loginFailsOnce(),
        baseUrl: 'http://127.0.0.1:8080',
      ),
    );

    await tester.pumpWidget(
      ChangeNotifierProvider<AppState>.value(
        value: state,
        child: MaterialApp(
          theme: AppTheme.lightTheme,
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context).copyWith(disableAnimations: true),
            child: child!,
          ),
          home: const LoginScreen(),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));

    final fields = find.byType(TextField);
    await tester.enterText(fields.at(0), 'devicetest');
    await tester.enterText(fields.at(1), 'DemoPass2026');
    await tester.enterText(fields.at(2), '4');

    final button = find.byType(SheenButton);
    await tester.ensureVisible(button);
    await tester.pump();
    await tester.tap(button);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    expect(find.text('Failed attempt 1 of 3'), findsOneWidget);

    // Let the entrance-reveal timers finish before the test tears down.
    await tester.pump(const Duration(seconds: 1));
  });
}
