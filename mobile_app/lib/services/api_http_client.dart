import 'package:http/http.dart' as http;

/// Reuses connections across services instead of opening a fresh client for
/// each top-level HTTP convenience call.
final http.Client appHttpClient = http.Client();
