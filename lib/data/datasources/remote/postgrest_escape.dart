/// Makes user-typed text safe inside a PostgREST `or(...)` ilike filter.
///
/// Backslash escaping only exists inside double-quoted PostgREST strings, so
/// for the unquoted values these data sources send, the structural characters
/// `,` `(` `)` and `"` cannot be escaped at all: a comma would still split the
/// or() list and a parenthesis would still close the group. They are replaced
/// with a space instead (closest LIKE-safe meaning for search text). The LIKE
/// wildcards `%` and `_` are backslash-escaped for the LIKE pattern itself,
/// and the escape character goes first.
String escapePostgrestLike(String value) => value
    .replaceAll('\\', r'\\')
    .replaceAll('%', r'\%')
    .replaceAll('_', r'\_')
    .replaceAll(',', ' ')
    .replaceAll('(', ' ')
    .replaceAll(')', ' ')
    .replaceAll('"', ' ');
