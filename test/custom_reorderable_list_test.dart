// by claude
import 'package:flutter/material.dart' hide ReorderableList, ReorderableDragStartListener;
import 'package:flutter_test/flutter_test.dart';

import 'package:namida/core/ntheme.dart';
import 'package:namida/ui/widgets/custom_reorderable_list.dart';

void main() {
  testWidgets('releasing a drag on its first frame cancels the reorder without throwing', (tester) async {
    final events = <String>[];
    await tester.pumpWidget(
      MaterialApp(
        home: NTheme(
          data: ThemeData(),
          child: Material(
            child: ReorderableList(
              itemCount: 5,
              itemExtent: 50.0,
              itemBuilder: (context, index) => ReorderableDragStartListener(
                key: ValueKey(index),
                index: index,
                child: Text('item $index'),
              ),
              onReorder: (oldIndex, newIndex) => events.add('reorder $oldIndex -> $newIndex'),
              onReorderCancel: () => events.add('cancel'),
            ),
          ),
        ),
      ),
    );

    final gesture = await tester.startGesture(tester.getCenter(find.text('item 1')));
    await gesture.moveBy(const Offset(0.0, 20.0));
    await gesture.up();

    expect(tester.takeException(), isNull);
    expect(events, ['cancel']);
    await tester.pumpAndSettle();
  });
}
