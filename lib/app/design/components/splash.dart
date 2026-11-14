import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../tokens.dart';
import 'brand.dart';

class BrandSplash extends StatelessWidget {
  const BrandSplash({super.key});

  @override
  Widget build(BuildContext context) => AnnotatedRegion<SystemUiOverlayStyle>(
    value: SystemUiOverlayStyle.light.copyWith(
      statusBarColor: VisualTokens.splashFill,
      systemNavigationBarColor: VisualTokens.splashFill,
    ),
    child: Scaffold(
      backgroundColor: VisualTokens.splashFill,
      body: Center(
        child: Container(
          width: 96,
          height: 96,
          decoration: BoxDecoration(
            color: VisualTokens.onHero,
            borderRadius: BorderRadius.circular(
              96 * VisualTokens.splashTileRadiusFraction,
            ),
          ),
          alignment: Alignment.center,
          child: const BrandMark(size: 64, splash: true),
        ),
      ),
    ),
  );
}
