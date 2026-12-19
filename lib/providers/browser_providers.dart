// lib/providers/browser_providers.dart
import 'package:arina_cave/features/browser/presentation/controllers/web_tab_manager.dart';
import 'package:arina_cave/services/ad_service.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

class BrowserProviders extends StatelessWidget {
  final Widget child;

  const BrowserProviders({super.key, required this.child});

  @override
  Widget build(BuildContext context) {
    return MultiProvider(
      providers: [
        ChangeNotifierProvider<WebTabManager>(
          create: (_) => WebTabManager(),
        ),
        Provider<AdService>.value(
          value: AdService.instance,
        ),
      ],
      child: child,
    );
  }
}