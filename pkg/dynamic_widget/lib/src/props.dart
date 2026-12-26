/// Tolerant readers for JSON-like widget property maps.
library;

Map<String, Object?>? asStringKeyMap(Object? value) {
  if (value is Map) {
    return {for (final entry in value.entries) '${entry.key}': entry.value};
  }
  return null;
}

Map<String, Object?> mapProp(Map<String, Object?> props, String key) =>
    asStringKeyMap(props[key]) ?? const {};

List<Object?> listProp(Map<String, Object?> props, String key) {
  final value = props[key];
  return value is List ? value : const [];
}

List<Map<String, Object?>> mapListProp(Map<String, Object?> props, String key) {
  final value = props[key];
  if (value is! List) return const [];
  final result = <Map<String, Object?>>[];
  for (final item in value) {
    final map = asStringKeyMap(item);
    if (map != null) result.add(map);
  }
  return result;
}

String stringProp(
  Map<String, Object?> props,
  String key, [
  String fallback = '',
]) {
  final value = props[key];
  if (value == null) return fallback;
  return '$value';
}

String? optionalStringProp(Map<String, Object?> props, String key) {
  final value = props[key];
  if (value == null) return null;
  return '$value';
}

bool boolProp(Map<String, Object?> props, String key, [bool fallback = false]) {
  final value = props[key];
  if (value is bool) return value;
  if (value is num) return value != 0;
  if (value is String) {
    if (value.toLowerCase() == 'true') return true;
    if (value.toLowerCase() == 'false') return false;
  }
  return fallback;
}

double doubleProp(
  Map<String, Object?> props,
  String key, [
  double fallback = 0,
]) {
  final value = props[key];
  if (value is num) return value.toDouble();
  if (value is String) return double.tryParse(value) ?? fallback;
  return fallback;
}

double? optionalDoubleProp(Map<String, Object?> props, String key) {
  final value = props[key];
  if (value == null) return null;
  if (value is num) return value.toDouble();
  if (value is String) return double.tryParse(value);
  return null;
}

int intProp(Map<String, Object?> props, String key, [int fallback = 0]) {
  final value = props[key];
  if (value is num) return value.toInt();
  if (value is String) return int.tryParse(value) ?? fallback;
  return fallback;
}
