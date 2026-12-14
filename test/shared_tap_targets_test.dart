import 'package:edu_sense/core/theme.dart';
import 'package:edu_sense/widgets/common_widgets.dart';
import 'package:edu_sense/widgets/custom_button.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/test_env.dart';

void main() {
  for (final size in MaterialTapTargetSize.values) {
    testWidgets('target $size: filter dan aksi ringkas tetap dapat diketuk', (t) async {
      await prepareFonts();
      t.view.devicePixelRatio = 1;
      t.view.physicalSize = const Size(320, 640);
      addTearDown(t.view.reset);
      final selected = <String>[];
      var edits = 0;
      await t.pumpWidget(MaterialApp(
        theme: AppTheme.light.copyWith(materialTapTargetSize: size),
        home: Scaffold(body: Column(children: [
          FilterChips(options: const [('all', 'Semua'), ('izin', 'Izin')],
              selected: 'all', onSelected: selected.add),
          CustomButton(label: 'Edit', compact: true, onPressed: () => edits++),
        ])),
      ));
      final izin = t.getRect(find.widgetWithText(InkWell, 'Izin'));
      final edit = t.getRect(find.widgetWithText(InkWell, 'Edit'));
      for (final rect in [izin, edit]) {
        if (size == MaterialTapTargetSize.padded) {
          expect(rect.height, greaterThanOrEqualTo(kMinInteractiveDimension));
          expect(rect.width, greaterThanOrEqualTo(kMinInteractiveDimension));
        } else {
          expect(rect.height, 36);
        }
        await t.tapAt(rect.bottomCenter - const Offset(0, 2));
        await t.pumpAndSettle();
      }
      expect(selected, ['izin']);
      expect(edits, 1);
      expect(t.takeException(), isNull);
    });
  }
}
