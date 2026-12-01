/// Minimal `--key value` / `--flag` parser.
class CliArgs {
  /// Parses [argv].
  CliArgs(List<String> argv) {
    for (var i = 0; i < argv.length; i++) {
      final a = argv[i];
      if (!a.startsWith('--')) continue;
      final key = a.substring(2);
      if (i + 1 < argv.length && !argv[i + 1].startsWith('--')) {
        _v[key] = argv[++i];
      } else {
        _v[key] = 'true';
      }
    }
  }

  final Map<String, String> _v = {};

  /// String option.
  String str(String k, String def) => _v[k] ?? def;

  /// Int option.
  int integer(String k, int def) => int.tryParse(_v[k] ?? '') ?? def;

  /// Double option.
  double number(String k, double def) => double.tryParse(_v[k] ?? '') ?? def;

  /// Boolean option (`--flag` or `--flag true`).
  bool flag(String k, bool def) =>
      _v.containsKey(k) ? _v[k] != 'false' : def;
}
