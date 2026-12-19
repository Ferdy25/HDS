import 'package:flutter/material.dart';

class HdsBootLogo extends StatelessWidget {
  const HdsBootLogo({super.key});
  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: const Color(0xFF141517),
    body: Center(
      child: ClipRRect(
        borderRadius: BorderRadius.circular(29),
        child: Image.asset(
          'android/app/src/main/res/drawable-nodpi/hds_book.jpg',
          width: 112,
          height: 112,
          fit: BoxFit.cover,
          semanticLabel: 'HDS',
        ),
      ),
    ),
  );
}
