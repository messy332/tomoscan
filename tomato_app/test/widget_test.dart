// This is a basic Flutter widget test.
//
// To perform an interaction with a widget in your test, use the WidgetTester
// utility in the flutter_test package. For example, you can send tap and scroll
// gestures. You can also use WidgetTester to find child widgets in the widget
// tree, read text, and verify that the values of widget properties are correct.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:tomato_app/screens/auth/landing_screen.dart';
import 'package:tomato_app/screens/auth/login_screen.dart';
import 'package:tomato_app/screens/auth/register_screen.dart';

void main() {
  testWidgets('landing screen shows auth actions', (WidgetTester tester) async {
    await tester.pumpWidget(const MaterialApp(home: LandingScreen()));

    expect(
      find.text('AI-Powered Tomato\nMaturity & Quality\nClassification.'),
      findsOneWidget,
    );
    expect(find.text('Sign In'), findsOneWidget);
    expect(find.text('Create Account'), findsOneWidget);
    expect(find.text('Scan as guest'), findsOneWidget);
  });

  testWidgets('guest can open the scanner without an account', (
    WidgetTester tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    await tester.pumpWidget(const MaterialApp(home: LandingScreen()));

    await tester.ensureVisible(find.text('Scan as guest'));
    await tester.tap(find.text('Scan as guest'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    expect(find.text('Scan a tomato'), findsOneWidget);
    expect(
      find.text('Choose a clear photo to check its maturity.'),
      findsOneWidget,
    );
  });

  testWidgets('login shows validation messages under required fields', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(const MaterialApp(home: LoginScreen()));

    await tester.tap(find.text('Log In'));
    await tester.pump();

    expect(find.text('Enter a valid email'), findsOneWidget);
    expect(find.text('Password required'), findsOneWidget);
  });

  testWidgets('registration shows validation messages under required fields', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(const MaterialApp(home: RegisterScreen()));

    await tester.enterText(find.byType(TextFormField).at(2), 'Password1');
    await tester.tap(find.text('Register'));
    await tester.pump();

    expect(find.text('Name must be at least 2 characters'), findsOneWidget);
    expect(find.text('Enter a valid email'), findsOneWidget);
    expect(find.text('Passwords do not match'), findsOneWidget);
  });
}
