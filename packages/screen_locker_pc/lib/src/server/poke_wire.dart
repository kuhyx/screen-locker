/// The checks on a workout that the phone sends straight to the PC.
///
/// The contract is `docs/DOCS-workout-poke-contract.md`, with the fixture
/// `contracts/workout_poke_v1.json`. All of it is pure: the time comes in from
/// outside. The signature covers the bytes as they came, so nothing here ever
/// writes the JSON again.
library;

import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:python_compat/python_compat.dart';
import 'package:screen_locker_pc/src/python_repr.dart';

/// How old or how far ahead a request may be.
const int replayWindowMs = 120000;

const _version = 1;
const _keyLength = 64;

/// What the checks made of a request.
sealed class PokeVerdict {
  const new();
}

/// A request that passed every check.
final class PokeRequest extends PokeVerdict {
  /// Creates it.
  const new({
    required this.sentAtMs,
    required this.nonce,
    required this.sandbox,
    required this.recordId,
    required this.payload,
  });

  /// When the phone sent it, in milliseconds since 1970.
  final int sentAtMs;

  /// The id of this one request.
  final String nonce;

  /// Check and answer, but write and credit nothing.
  final bool sandbox;

  /// The id of the session in the sync.
  final String recordId;

  /// The session, exactly as the phone synced it.
  final Map<String, Object?> payload;
}

/// Why a request was refused, and with which HTTP status.
final class PokeRejection extends PokeVerdict {
  /// Creates it.
  const new(this.status, this.reason);

  /// The HTTP status.
  final int status;

  /// The reason, for the phone and the journal.
  final String reason;
}

/// Reads the shared key from the text of its file: 64 hex characters.
///
/// Throws a [FormatException] that says what is wrong with the key.
List<int> parsePokeKey(String text) {
  final key = pythonStrip(text);
  if (key.length != _keyLength) {
    throw FormatException(
      'key must be $_keyLength hex characters, got ${key.length}',
    );
  }
  if (!RegExp(r'^[0-9a-fA-F]+$').hasMatch(key)) {
    throw const FormatException('key is not valid hex');
  }
  return [
    for (var at = 0; at < _keyLength; at += 2)
      int.parse(key.substring(at, at + 2), radix: 16),
  ];
}

/// Whether [header] is the hex HMAC-SHA256 of [body] under [key].
bool pokeSignatureFits(List<int> key, List<int> body, String? header) {
  if (header == null || header.isEmpty) return false;
  final expected = Hmac(sha256, key).convert(body).toString();
  final given = pythonStrip(header).toLowerCase();
  // Always reads to the end, so the time does not tell where they differ.
  var differs = expected.length ^ given.length;
  for (var at = 0; at < expected.length && at < given.length; at++) {
    differs |= expected.codeUnitAt(at) ^ given.codeUnitAt(at);
  }
  return differs == 0;
}

/// The request ids of the last two minutes.
///
/// They go by the time the phone sent them, not by when they came: a request
/// from 120 s ahead stays valid that much longer, and so must its id.
class NonceCache {
  final Map<String, int> _seen = {};

  /// Notes [nonce]; false when it was there already.
  bool add(String nonce, {required int sentAtMs, required int nowMs}) {
    _seen.removeWhere((_, sent) => nowMs - sent > replayWindowMs);
    if (_seen.containsKey(nonce)) return false;
    _seen[nonce] = sentAtMs;
    return true;
  }

  /// How many it holds now.
  int get length => _seen.length;
}

/// Runs the checks of the contract in their order; the first that fails wins.
///
/// The signature (401), the age (401), the id not seen before (409), then the
/// version and the fields (400). The JSON is read only after the signature
/// fits.
PokeVerdict checkPoke({
  required List<int> key,
  required List<int> body,
  required String? signature,
  required NonceCache nonces,
  required int nowMs,
}) {
  if (!pokeSignatureFits(key, body, signature)) {
    return const PokeRejection(
      HttpStatus.unauthorized,
      'signature does not match the key',
    );
  }
  final Object? doc;
  try {
    doc = pythonJsonDecodeBytes(body);
  } on FormatException catch (error) {
    final reason = 'body is not UTF-8 JSON (${error.message})';
    return _bad(reason);
  }
  if (doc is! Map<String, Object?>) return _bad('body is not a JSON object');

  final sentAt = doc['sent_at_ms'];
  if (sentAt is! int) return _bad("field 'sent_at_ms' must be an int");
  final late = nowMs - sentAt;
  if (late.abs() > replayWindowMs) {
    final seconds = pythonFixed(late / 1000, 0);
    return PokeRejection(
      HttpStatus.unauthorized,
      'request is stale: sent_at_ms is ${late < 0 ? '' : '+'}$seconds s '
      'off the PC clock (+ = in the past), the window is 120 s; check '
      "the phone's clock",
    );
  }
  final nonce = doc['nonce'];
  if (nonce is! String || nonce.isEmpty) {
    return _bad("field 'nonce' must be a string");
  }
  if (!nonces.add(nonce, sentAtMs: sentAt, nowMs: nowMs)) {
    return PokeRejection(HttpStatus.conflict, 'nonce $nonce was already used');
  }

  final version = doc['v'];
  if (version is! int || version != _version) {
    final shown = pythonReprOfAny(version);
    return _bad('unsupported protocol version $shown; expected 1');
  }
  final sandbox = doc['sandbox'];
  if (sandbox is! bool) return _bad("field 'sandbox' must be true or false");
  final recordId = doc['record_id'];
  if (recordId is! String || recordId.isEmpty) {
    return _bad("field 'record_id' must be a non-empty string");
  }
  final payload = doc['payload'];
  if (payload is! Map<String, Object?>) {
    return _bad("field 'payload' must be a JSON object");
  }
  return PokeRequest(
    sentAtMs: sentAt,
    nonce: nonce,
    sandbox: sandbox,
    recordId: recordId,
    payload: payload,
  );
}

PokeRejection _bad(String reason) =>
    PokeRejection(HttpStatus.badRequest, reason);
