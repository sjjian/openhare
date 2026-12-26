/// The JavaScript prelude evaluated into every script engine before the run.
///
/// Everything a script can reach is built here on top of one host primitive,
/// `__openhare_host_call`. The Dart side never holds a reference to a JS
/// function, so closing a run is just dropping its engine.
library;

import 'dart:convert';

/// Builds the prelude for one run.
String buildSandboxBootstrapScript({required String hostVersion}) {
  return '''
(function (global) {
  "use strict";

  const HOST_VERSION = ${jsonEncode(hostVersion)};

  async function rpc(method, params) {
    const raw = await global.${BootstrapGlobals.rpc}(method, JSON.stringify(params || {}));
    const envelope = JSON.parse(raw);
    if (envelope.error) {
      const error = new Error(envelope.error.message);
      error.code = envelope.error.code;
      if (envelope.error.data) error.data = envelope.error.data;
      throw error;
    }
    return envelope.result;
  }

  const api = {
    hostVersion: HOST_VERSION,
    getQueryResult: function (queryId, options) {
      const params = { queryId: String(queryId) };
      if (options && options.offset != null) params.offset = options.offset;
      if (options && options.limit != null) params.limit = options.limit;
      return rpc("getQueryResult", params);
    },
  };

  function formatArg(value) {
    if (value instanceof Error) return value.stack || value.message;
    if (typeof value === "object" && value !== null) {
      try { return JSON.stringify(value); } catch (_) { return String(value); }
    }
    return String(value);
  }

  function logAt(level, args) {
    const parts = [];
    for (let i = 0; i < args.length; i++) parts.push(formatArg(args[i]));
    try {
      Promise.resolve(global.${BootstrapGlobals.rpc}("console/log", JSON.stringify({
        level: level,
        message: parts.join(" "),
      }))).catch(function () {});
    } catch (_) {}
  }

  global.console = {
    log: function () { logAt("info", arguments); },
    info: function () { logAt("info", arguments); },
    warn: function () { logAt("warn", arguments); },
    error: function () { logAt("error", arguments); },
    debug: function () { logAt("debug", arguments); },
  };

  global.openhare = api;
  global.getQueryResult = api.getQueryResult;
})(globalThis);
''';
}

/// The names the prelude installs.
abstract final class BootstrapGlobals {
  static const String rpc = '__openhare_host_call';
}
