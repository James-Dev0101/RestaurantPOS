import 'package:flutter/material.dart';

const blue = Color(0xff334ee8);
const ink = Color(0xff171c35);
const muted = Color(0xff636a80);
const lavender = Color(0xffe5e9ff);

class Brand extends StatelessWidget {
  const Brand({this.icon, super.key});
  final Widget? icon;
  @override
  Widget build(BuildContext context) => FittedBox(
    fit: BoxFit.scaleDown,
    alignment: Alignment.centerLeft,
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        icon ??
            Container(
              width: 43,
              height: 43,
              decoration: BoxDecoration(
                color: blue,
                borderRadius: BorderRadius.circular(13),
              ),
              child: const Icon(
                Icons.room_service_rounded,
                size: 31,
                color: Colors.white,
              ),
            ),
        const SizedBox(width: 10),
        const Text(
          'Restaurant',
          style: TextStyle(
            color: ink,
            fontWeight: FontWeight.w900,
            fontSize: 26,
            letterSpacing: -1,
          ),
        ),
        const SizedBox(width: 7),
        const Text(
          'POS',
          style: TextStyle(
            color: blue,
            fontWeight: FontWeight.w800,
            fontSize: 15,
            letterSpacing: 1,
          ),
        ),
      ],
    ),
  );
}
