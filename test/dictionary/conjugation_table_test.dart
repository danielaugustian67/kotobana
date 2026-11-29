import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kotobana/features/dictionary/conjugation.dart';
import 'package:kotobana/features/dictionary/conjugation_table.dart';

void main() {
  testWidgets('the table lists common forms, the rest behind All forms, and a tap speaks', (tester) async {
    final spoken = <String>[];
    final conj = Conjugator.fromPos(['v1'], written: '食べる', kana: 'たべる')!;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: ConjugationTable(conjugator: conj, speak: spoken.add),
          ),
        ),
      ),
    );
    expect(find.text('Polite'), findsOneWidget);
    expect(find.text('食べます'), findsOneWidget);
    expect(find.text('食べない'), findsOneWidget);
    expect(find.text('食べさせる'), findsNothing);
    await tester.tap(find.textContaining('All forms'));
    await tester.pump();
    expect(find.text('食べさせる'), findsOneWidget);
    await tester.tap(find.text('食べます'));
    expect(spoken, ['たべます']);
  });
}
