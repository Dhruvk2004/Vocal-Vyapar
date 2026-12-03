// The logo widget: its size, its label for screen readers, and that the sign-in and shop-code
// headers and the splash show it instead of the old mic placeholder.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vocal_vyapar/brand/vocal_vyapar_logo.dart';
import 'package:vocal_vyapar/screens/account/account_gate.dart';
import 'package:vocal_vyapar/screens/account/account_parts.dart';

Widget _wrap(Widget child) => MaterialApp(
  home: Scaffold(body: Center(child: child)),
);

void main() {
  testWidgets('draws at the size asked for', (tester) async {
    await tester.pumpWidget(_wrap(const VocalVyaparLogo(size: 72)));
    expect(tester.getSize(find.byType(VocalVyaparLogo)), const Size(72, 72));
  });

  testWidgets('is hidden from screen readers unless labelled', (tester) async {
    final handle = tester.ensureSemantics();
    await tester.pumpWidget(_wrap(const VocalVyaparLogo()));
    expect(find.bySemanticsLabel('Vocal Vyapar logo'), findsNothing);
    await tester.pumpWidget(
      _wrap(const VocalVyaparLogo(semanticLabel: 'Vocal Vyapar logo')),
    );
    expect(find.bySemanticsLabel('Vocal Vyapar logo'), findsOneWidget);
    handle.dispose();
  });

  test('repaints only when a colour changes', () {
    const a = LogoPainter(bubble: Colors.blue, bars: Colors.white);
    expect(
      a.shouldRepaint(
        const LogoPainter(bubble: Colors.blue, bars: Colors.white),
      ),
      isFalse,
    );
    expect(
      a.shouldRepaint(
        const LogoPainter(bubble: Colors.red, bars: Colors.white),
      ),
      isTrue,
    );
  });

  test('the bubble stays inside its 48 × 48 grid', () {
    final b = LogoPainter.bubblePath().getBounds();
    expect(b.left, greaterThanOrEqualTo(4));
    expect(b.top, greaterThanOrEqualTo(4));
    expect(b.right, lessThanOrEqualTo(44));
    expect(b.bottom, lessThanOrEqualTo(45));
  });

  testWidgets('the header shows the logo, not a mic', (tester) async {
    await tester.pumpWidget(
      _wrap(const BrandHeader.app(subtitle: 'Sign in to your shop')),
    );
    expect(find.byType(VocalVyaparLogo), findsOneWidget);
    expect(find.byIcon(Icons.mic), findsNothing);
    expect(find.text('Vocal Vyapar'), findsOneWidget);
  });

  testWidgets('the splash shows the logo, name, tagline and message', (
    tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(home: SplashScreen(message: 'Opening your shop…')),
    );
    expect(find.byType(VocalVyaparLogo), findsOneWidget);
    expect(find.text('Vocal Vyapar'), findsOneWidget);
    expect(find.text(SplashScreen.tagline), findsOneWidget);
    expect(find.text('Opening your shop…'), findsOneWidget);
  });
}
