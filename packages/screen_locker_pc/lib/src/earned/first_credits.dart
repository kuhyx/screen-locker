/// When each gate paid for the first time.
library;

import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:earned_time/earned_time.dart';
import 'package:python_compat/python_compat.dart';

/// Keeps the answer for as long as the ledger and the key hold the same bytes:
/// the status page asks it for each day, and each answer checks every row.
class FirstCredits {
  /// Creates it.
  new(this.earned);

  /// The rules of earned time.
  final EarnedTime earned;

  final _known = <(String, String), ((Digest, Digest), Day?)>{};

  /// The first credit of [earner] up to [day]. Null is "none" or "not known";
  /// the second is never kept.
  Day? of(Earner earner, File ledger, File keyFile, Day day) {
    final content = _content(ledger, keyFile);
    if (content == null) {
      return earned.maturity(earner, ledger, keyFile, day).firstCredit;
    }
    final at = (ledger.path, earner.name);
    var kept = _known[at];
    if (kept == null || kept.$1 != content) {
      final verdict = earned.maturity(earner, ledger, keyFile, Day.max);
      if (!verdict.checked) return null;
      kept = _known[at] = (content, verdict.firstCredit);
    }
    final first = kept.$2;
    return first != null && first <= day ? first : null;
  }

  (Digest, Digest)? _content(File ledger, File keyFile) {
    // Normal for a gate that this PC does not run.
    if (!ledger.existsSync()) return null;
    try {
      return (
        sha256.convert(ledger.readAsBytesSync()),
        sha256.convert(keyFile.readAsBytesSync()),
      );
    } on FileSystemException catch (error) {
      earned.log('First credit of ${ledger.path} is not kept: $error');
      return null;
    }
  }
}
