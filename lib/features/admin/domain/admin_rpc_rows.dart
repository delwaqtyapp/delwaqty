/// Parses an object-shaped RPC result without treating null or a refusal-shaped
/// scalar as a successful empty object.
Map<String, dynamic> parseAdminRpcObject(
  Object? response, {
  required String operation,
}) {
  if (response is! Map) {
    throw FormatException('$operation returned a non-object response.');
  }
  try {
    return Map<String, dynamic>.from(response);
  } on TypeError {
    throw FormatException('$operation returned an invalid object response.');
  }
}

/// Parses a required string-array field. Empty arrays are valid data; missing,
/// malformed or refusal-shaped values remain errors.
List<String> parseAdminRpcStringList(
  Object? response, {
  required String operation,
  required String field,
}) {
  if (response is! List || response.any((value) => value is! String)) {
    throw FormatException('$operation returned an invalid $field list.');
  }
  return response.cast<String>();
}

/// Validates list-shaped admin RPC reads before they reach empty-state branches.
/// A genuine empty list stays empty; a refusal/error object remains a provider
/// error so the UI can offer retry instead of claiming there are no rows.
List<Map<String, dynamic>> parseAdminRpcRows(
  Object? response, {
  required String operation,
}) {
  if (response is! List) {
    throw FormatException('$operation returned a non-list response.');
  }

  final rows = <Map<String, dynamic>>[];
  for (var index = 0; index < response.length; index++) {
    final row = response[index];
    if (row is! Map) {
      throw FormatException('$operation returned a non-object row at $index.');
    }
    try {
      rows.add(Map<String, dynamic>.from(row));
    } on TypeError {
      throw FormatException('$operation returned an invalid row at $index.');
    }
  }
  return rows;
}
