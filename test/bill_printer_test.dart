import 'package:flutter_test/flutter_test.dart';
import 'package:restaurant_pos/bill_printer.dart';
import 'package:restaurant_pos/pos.dart';

void main() {
  testWidgets('Receipt raster covers every row at both paper widths', (
    tester,
  ) async {
    await tester.runAsync(() async {
      final ticket = Ticket(
        '1',
        32,
        'Table 4',
        [
          {'name': 'Carabao', 'qty': 10, 'cents': 2500},
          {
            'name': 'လက်ဖက်ရည် with a long description that wraps',
            'qty': 1,
            'cents': 1500,
          },
        ],
        DateTime(2026, 12, 19),
        'open',
        null,
        null,
        500,
      );
      for (final width in [384, 576]) {
        final image = await drawBill('Tea House', ticket, width);
        final bytes = await encodeBill(image);
        expect(bytes.take(2), [27, 64]);
        var offset = 2, height = 0, dark = 0;
        while (offset < bytes.length - 4) {
          expect(bytes.sublist(offset, offset + 6), [
            29,
            118,
            48,
            0,
            width ~/ 8,
            0,
          ]);
          final rows = bytes[offset + 6];
          expect(rows, inInclusiveRange(1, 24));
          height += rows;
          offset += 8;
          final end = offset + rows * width ~/ 8;
          dark += bytes.sublist(offset, end).where((b) => b != 0).length;
          offset = end;
        }
        expect(height, image.height);
        expect(dark, greaterThan(100));
        expect(bytes.sublist(offset), [10, 10, 10, 10]);
        image.dispose();
      }
    });
    expect(tester.takeException(), isNull);
  });
}
