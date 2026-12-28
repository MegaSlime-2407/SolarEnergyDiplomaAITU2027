double asDouble(Object? v, [double fallback = 0]) =>
    v is num ? v.toDouble() : fallback;

double? asDoubleOrNull(Object? v) => v is num ? v.toDouble() : null;

int asInt(Object? v, [int fallback = 0]) => v is num ? v.toInt() : fallback;
