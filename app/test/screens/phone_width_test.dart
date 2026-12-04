// The web build in a wide browser window keeps the app phone-wide; a phone is unchanged.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vocal_vyapar/screens/phone_width.dart';

void main() {
  Future<Size> pumpAt(WidgetTester tester, Size window) async {
    tester.view.physicalSize = window;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    late Size seen;
    await tester.pumpWidget(
      MaterialApp(
        builder: (context, child) => PhoneWidth(child: child!),
        home: Builder(
          builder: (context) {
            seen = MediaQuery.sizeOf(context);
            return const Scaffold(body: Text('home'));
          },
        ),
      ),
    );
    return seen;
  }

  testWidgets('a laptop window: a 480-wide column in the middle', (
    tester,
  ) async {
    final seen = await pumpAt(tester, const Size(1280, 800));
    expect(seen, const Size(PhoneWidth.maxWidth, 800));
    expect(tester.getSize(find.byType(Scaffold)).width, PhoneWidth.maxWidth);
    expect(tester.getCenter(find.byType(Scaffold)).dx, 640);
  });

  testWidgets('a phone: the whole screen, nothing added', (tester) async {
    final seen = await pumpAt(tester, const Size(390, 844));
    expect(seen, const Size(390, 844));
    expect(tester.getSize(find.byType(Scaffold)), const Size(390, 844));
  });
}
