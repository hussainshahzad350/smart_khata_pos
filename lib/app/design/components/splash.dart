import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'brand.dart';
import '../tokens.dart';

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
      body: SafeArea(
        child: Stack(
          fit: StackFit.expand,
          children: [
            Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    width: 96,
                    height: 96,
                    decoration: BoxDecoration(
                      color: VisualTokens.onHero,
                      borderRadius: BorderRadius.circular(24),
                    ),
                    alignment: Alignment.center,
                    child: const BrandMark(size: 64, splash: true),
                  ),
                  const SizedBox(height: 12),
                  const Text(
                    'Smart Khata',
                    textAlign: TextAlign.center,
                    style: VisualTokens.splashWordmark,
                  ),
                  const SizedBox(height: 12),
                  const SizedBox(
                    width: 240,
                    child: Text(
                      'Stock, sales and cash. Always clear.',
                      textAlign: TextAlign.center,
                      style: VisualTokens.splashTagline,
                    ),
                  ),
                ],
              ),
            ),
            PositionedDirectional(
              bottom: 48,
              start: 16,
              end: 16,
              child: Text(
                'OFFLINE · SIMPLE · YOURS',
                textAlign: TextAlign.center,
                style: VisualTokens.micro.copyWith(
                  color: VisualTokens.onHeroMuted,
                ),
              ),
            ),
          ],
        ),
      ),
    ),
  );
}
