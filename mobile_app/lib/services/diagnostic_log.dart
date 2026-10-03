import 'package:flutter/foundation.dart';

void performanceLog(Object? message) {
  if (kDebugMode) debugPrint(message?.toString() ?? 'null');
}
