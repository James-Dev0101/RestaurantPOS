import 'dart:typed_data' show BytesBuilder;
import 'dart:ui' as ui;
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'pos.dart';

const _channel = MethodChannel('restaurant_pos/bill');

class PrintBillButton extends StatelessWidget {
  const PrintBillButton(this.store, this.order, {super.key});
  final Restaurant store;
  final Ticket order;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 8),
    child: FilledButton.tonalIcon(
      icon: const Icon(Icons.print_outlined),
      label: const Text('Print Bill'),
      onPressed: () => showDialog<void>(
        context: context,
        barrierDismissible: false,
        builder: (_) => _BillDialog(store, order),
      ),
    ),
  );
}

class _BillDialog extends StatefulWidget {
  const _BillDialog(this.store, this.order);
  final Restaurant store;
  final Ticket order;
  @override
  State<_BillDialog> createState() => _BillState();
}

class _BillState extends State<_BillDialog> {
  int width = 384;
  List<Map> devices = [];
  String? address, error;
  bool loading = false, printing = false;
  ui.Image? image;
  bool get android =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  @override
  void initState() {
    super.initState();
    render();
    if (android) refresh();
  }

  @override
  void dispose() {
    image?.dispose();
    super.dispose();
  }

  Future<void> render() async {
    final dots = width;
    final result = await drawBill(widget.store.name, widget.order, dots);
    if (!mounted || width != dots) {
      result.dispose();
      return;
    }
    setState(() {
      image?.dispose();
      image = result;
    });
  }

  Future<void> refresh() async {
    setState(() {
      loading = true;
      error = null;
      address = null;
      devices = [];
    });
    try {
      final info = await _channel.invokeMapMethod<String, dynamic>('devices');
      if (!mounted) return;
      devices = List<Map>.from(info!['devices']);
      if (devices.any((d) => d['address'] == info['address'])) {
        address = info['address'];
      }
      if (width != info['width']) {
        width = info['width'];
        render();
      }
      if (devices.isEmpty) {
        error =
            'Pair your receipt printer in Bluetooth settings, then refresh.';
      }
    } on PlatformException catch (e) {
      error = e.message;
    } on MissingPluginException {
      error = 'Install the updated Android app to connect a printer.';
    } finally {
      if (mounted) setState(() => loading = false);
    }
  }

  Future<void> send() async {
    if (printing || image == null || address == null) return;
    setState(() {
      printing = true;
      error = null;
    });
    try {
      final bytes = await encodeBill(image!);
      await _channel.invokeMethod<void>('print', {
        'address': address,
        'width': width,
        'bytes': bytes,
      });
      if (!mounted) return;
      setState(() => printing = false);
      Navigator.pop(context);
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('Bill sent to printer')));
    } catch (e) {
      if (mounted) {
        setState(() {
          printing = false;
          error = e is PlatformException
              ? e.message
              : 'Unable to send the bill. Check the printer.';
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !printing,
    child: AlertDialog(
      title: const Text('Print Bill'),
      scrollable: true,
      content: SizedBox(
        width: 420,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (android) ...[
              if (loading) const LinearProgressIndicator(),
              if (devices.isNotEmpty)
                DropdownButton<String>(
                  isExpanded: true,
                  value: address,
                  hint: const Text('Choose paired printer'),
                  items: [
                    for (final d in devices)
                      DropdownMenuItem<String>(
                        value: d['address'],
                        child: Text(
                          "${d['name']} · ${d['address']}",
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                  ],
                  onChanged: printing
                      ? null
                      : (v) => setState(() {
                          address = v;
                          error = null;
                        }),
                ),
              Wrap(
                alignment: WrapAlignment.spaceBetween,
                children: [
                  TextButton.icon(
                    onPressed: printing
                        ? null
                        : () async {
                            try {
                              await _channel.invokeMethod<void>('settings');
                            } catch (_) {
                              if (mounted) {
                                setState(
                                  () => error =
                                      'Open Bluetooth settings on your device.',
                                );
                              }
                            }
                          },
                    icon: const Icon(Icons.bluetooth),
                    label: const Text('Bluetooth settings'),
                  ),
                  IconButton(
                    tooltip: 'Refresh printers',
                    onPressed: printing || loading ? null : refresh,
                    icon: const Icon(Icons.refresh),
                  ),
                ],
              ),
            ] else
              const Text(
                'Bluetooth printing requires an Android phone or tablet.',
              ),
            if (error != null)
              Text(
                error!,
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 10,
              children: [
                for (final dots in [384, 576])
                  ChoiceChip(
                    label: Text(dots == 384 ? '58 mm' : '80 mm'),
                    selected: width == dots,
                    onSelected: printing || loading
                        ? null
                        : (_) {
                            setState(() => width = dots);
                            render();
                          },
                  ),
              ],
            ),
            const SizedBox(height: 12),
            if (image != null)
              ColoredBox(
                color: Colors.white,
                child: RawImage(image: image, fit: BoxFit.fitWidth),
              ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: printing ? null : () => Navigator.pop(context),
          child: const Text('Close'),
        ),
        FilledButton.icon(
          onPressed:
              printing || loading || address == null || image?.width != width
              ? null
              : send,
          icon: const Icon(Icons.print_outlined),
          label: Text(printing ? 'Sending…' : 'Print'),
        ),
      ],
    ),
  );
}

String _amount(int value) => value.toString().replaceAllMapped(
  RegExp(r'\B(?=(\d{3})+(?!\d))'),
  (_) => ',',
);

Future<ui.Image> drawBill(String name, Ticket order, int width) async {
  final recorder = ui.PictureRecorder();
  final canvas = Canvas(recorder);
  canvas.drawColor(Colors.white, BlendMode.src);
  final w = width - 24.0;
  double y = 12;
  TextPainter layout(
    String text,
    double size,
    bool bold,
    double max,
    TextAlign align,
  ) {
    return TextPainter(
      text: TextSpan(
        text: text,
        style: TextStyle(
          color: Colors.black,
          fontSize: size,
          fontWeight: bold ? FontWeight.bold : FontWeight.w500,
          height: 1.25,
        ),
      ),
      textDirection: TextDirection.ltr,
      textAlign: align,
    )..layout(minWidth: max, maxWidth: max);
  }

  void line(
    String text, {
    double size = 21,
    bool bold = false,
    bool center = true,
  }) {
    final p = layout(
      text,
      size,
      bold,
      w,
      center ? TextAlign.center : TextAlign.left,
    );
    p.paint(canvas, Offset(12, y));
    y += p.height + 4;
    p.dispose();
  }

  void pair(String left, String right, {bool bold = false, double size = 21}) {
    final r = layout(right, size, bold, w * .55, TextAlign.right);
    final free = w - r.maxIntrinsicWidth - 10;
    if (free < 100) {
      r.dispose();
      line(left, bold: bold, center: false);
      line(right, size: size, bold: bold);
      return;
    }
    final l = layout(left, size, bold, free, TextAlign.left);
    l.paint(canvas, Offset(12, y));
    r.paint(canvas, Offset(12 + w * .45, y));
    y += (l.height > r.height ? l.height : r.height) + 4;
    l.dispose();
    r.dispose();
  }

  void rule() {
    y += 6;
    canvas.drawRect(Rect.fromLTWH(12, y, w, 2), Paint()..color = Colors.black);
    y += 10;
  }

  final paid = order.status == 'paid';
  final date = (order.closed ?? order.created).toLocal();
  String two(int n) => n.toString().padLeft(2, '0');
  line(name.trim(), size: 32, bold: true);
  line('Thank you for dining with us!', size: 19);
  rule();
  line(paid ? 'PAID RECEIPT' : 'GUEST BILL', bold: true, size: 25);
  pair(order.destination, '#${order.number}', bold: true);
  line(
    '${two(date.day)}/${two(date.month)}/${date.year}   ${two(date.hour)}:${two(date.minute)}',
    center: false,
    size: 19,
  );
  rule();
  pair('ITEM', 'MMK', bold: true, size: 18);
  for (final item in order.lines) {
    final int qty = item['qty'], price = item['cents'];
    line(item['name'], center: false, bold: true);
    pair('$qty × ${_amount(price)}', _amount(qty * price));
    y += 5;
  }
  rule();
  pair('Subtotal', _amount(order.subtotal));
  pair(
    'Tax (${taxPercent(order.taxBps)}%)',
    _amount(order.total - order.subtotal),
  );
  rule();
  pair(
    paid ? 'PAID' : 'DUE',
    'MMK ${_amount(order.total)}',
    size: 26,
    bold: true,
  );
  rule();
  line('We hope to see you again!', bold: true);
  final picture = recorder.endRecording();
  try {
    return await picture.toImage(width, y.ceil() + 12);
  } finally {
    picture.dispose();
  }
}

// ESC/POS GS v 0 strips keep the printer's raster buffer small.
Future<Uint8List> encodeBill(ui.Image image) async {
  final pixels = (await image.toByteData(format: ui.ImageByteFormat.rawRgba))!;
  final stride = image.width ~/ 8;
  final result = BytesBuilder()..add([27, 64]);
  for (int top = 0; top < image.height; top += 24) {
    final rows = (image.height - top).clamp(1, 24);
    result.add([29, 118, 48, 0, stride, 0, rows, 0]);
    final strip = Uint8List(rows * stride);
    for (int i = 0; i < rows * image.width; i++) {
      if (pixels.getUint8((top * image.width + i) * 4) < 160) {
        strip[i ~/ 8] |= 128 >> (i % 8);
      }
    }
    result.add(strip);
  }
  result.add([10, 10, 10, 10]);
  return result.takeBytes();
}
