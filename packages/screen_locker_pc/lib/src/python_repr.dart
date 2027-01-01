/// How Python shows a value of a JSON file in a message.
library;

import 'package:python_compat/python_compat.dart';

/// `repr(value)`: a text in quotes, `None` for null.
String pythonReprOfAny(Object? value) {
  final list = pythonStrOf([value]);
  return list.substring(1, list.length - 1);
}
