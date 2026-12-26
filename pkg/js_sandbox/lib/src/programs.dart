/// Programs tried for one run, in order.
///
/// QuickJS evaluates source as a plain script, where top-level `await` is a
/// syntax error and a top-level `return` is invalid. The source is wrapped as
/// an async function body instead. An expression is tried first so bare
/// expressions keep their value; a statement script falls through to the
/// second program.
List<String> sandboxPrograms(String source) => [
  _sandboxProgram('return{__openhareStatus:"ok",value:(\n$source\n)};'),
  _sandboxProgram('$source\nreturn{__openhareStatus:"ok",value:void 0};'),
];

String _sandboxProgram(String body) =>
    '(async()=>{try{\n'
    '$body\n'
    '}catch(e){const message=(e&&e.message?String(e.message)+"\\n":"")+'
    '(e&&e.stack?String(e.stack):String(e));'
    'return{__openhareStatus:"failed",message:message,'
    'code:(e&&e.code?String(e.code):"script_error")};}})()';

/// Failure details from a program that caught a JavaScript exception.
class SandboxFailure {
  const SandboxFailure(this.message, {this.code = 'script_error'});

  final String message;
  final String code;
}

/// Parses the failure envelope returned by a program.
SandboxFailure? sandboxFailure(Object? envelope) {
  if (envelope is! Map || envelope['__openhareStatus'] != 'failed') return null;
  final rawMessage = envelope['message'];
  final message = rawMessage is String && rawMessage.trim().isNotEmpty
      ? rawMessage.trim()
      : 'the script failed';
  final rawCode = envelope['code'];
  final code = rawCode is String && rawCode.trim().isNotEmpty
      ? rawCode.trim()
      : 'script_error';
  return SandboxFailure(message, code: code);
}

/// Unwraps the value from a successful envelope.
Object? sandboxValue(Object? envelope) {
  if (envelope is Map && envelope['__openhareStatus'] == 'ok') {
    return envelope['value'];
  }
  return envelope;
}
