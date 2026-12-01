import 'package:flutter/services.dart';

List<String> parseLabels(String raw) =>
    raw.split('\n').map((l) => l.trim()).where((l) => l.isNotEmpty).toList();

Future<List<String>> loadLabels(String asset) async =>
    parseLabels(await rootBundle.loadString(asset));
