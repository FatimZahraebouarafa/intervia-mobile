import 'package:flutter_test/flutter_test.dart';
import 'package:intervia/main.dart';

void main() {
  testWidgets('Affiche le formulaire puis le mode inscription', (tester) async {
    await tester.pumpWidget(const InterviaApp());
    await tester.pumpAndSettle();
    expect(find.text('intervia'), findsOneWidget);
    expect(find.text('Se connecter'), findsOneWidget);
    await tester.ensureVisible(find.text('Créer un compte'));
    await tester.tap(find.text('Créer un compte'));
    await tester.pumpAndSettle();
    expect(find.text('Prénom'), findsOneWidget);
    expect(find.text('Créer mon compte'), findsOneWidget);
  });
}
