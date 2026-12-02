import 'dart:convert';

class YJson {
  static String stringify(Object? value) {
    final buffer = StringBuffer();
    write(buffer, value);
    return buffer.toString();
  }

  static Object? parse(String text) => jsonDecode(text);

  static String toJsString(Object? value) {
    if (value == null) {
      return 'null';
    }
    if (value is double) {
      return stringify(value);
    }
    if (value is List) {
      return value.map((element) => element == null ? '' : toJsString(element)).join(',');
    }
    if (value is Map) {
      return '[object Object]';
    }
    return value.toString();
  }

  static void write(StringBuffer buffer, Object? value) {
    if (value == null || value is bool) {
      buffer.write('$value');
    } else if (value is int) {
      buffer.write(value);
    } else if (value is double) {
      if (!value.isFinite) {
        buffer.write('null');
      } else if (value == value.truncateToDouble() && value.abs() < 1e21) {
        buffer.write(value.toInt());
      } else {
        buffer.write(value);
      }
    } else if (value is String) {
      buffer.write(jsonEncode(value));
    } else if (value is List) {
      buffer.write('[');
      for (var index = 0; index < value.length; index++) {
        if (index > 0) {
          buffer.write(',');
        }
        write(buffer, value[index]);
      }
      buffer.write(']');
    } else if (value is Map) {
      buffer.write('{');
      var first = true;
      value.forEach((key, element) {
        if (!first) {
          buffer.write(',');
        }
        first = false;
        buffer.write(jsonEncode(key.toString()));
        buffer.write(':');
        write(buffer, element);
      });
      buffer.write('}');
    } else {
      buffer.write(jsonEncode(value));
    }
  }
}
