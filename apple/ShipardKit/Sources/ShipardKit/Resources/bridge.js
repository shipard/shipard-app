// Obálka mostu `window.shipardNative` (kontrakt shipard:docs/native-bridge.md §2).
//
// Vkládá ji nativní část na začátek dokumentu, jen do hlavního rámce. Seznam
// povolených originů se doplní při sestavení konfigurace WebView; mimo ně
// objekt nevznikne. O tom, jestli se volání provede, ale rozhoduje nativní
// kontrola původu u každého volání — tahle kontrola je jen proto, aby webová
// aplikace most na cizí stránce vůbec neviděla.
(function () {
  'use strict';

  var allowed = __SHIPARD_ALLOWED_ORIGINS__;

  function isAllowedOrigin() {
    var location = window.location;
    if (allowed.origins.indexOf(location.origin) !== -1) return true;
    if (location.protocol !== 'https:' || location.port !== '') return false;
    var host = location.hostname;
    return allowed.domains.some(function (domain) {
      return host === domain || host.endsWith('.' + domain);
    });
  }

  if (window.top !== window || !isAllowedOrigin()) return;

  var handlers = window.webkit && window.webkit.messageHandlers;
  var handler = handlers && handlers.shipard;
  if (!handler) return;
  // Handler si obálka drží sama — stránka ho pozdější změnou `window.webkit` nevymění.
  var post = handler.postMessage.bind(handler);

  function fail(code, message) {
    return { code: code, message: message };
  }

  // Nativní strana odpovídá vždy obálkou {ok, result} / {ok, error}; tady se
  // z ní stane resolve, nebo reject objektem {code, message, details?} (§2.3).
  function call(method, params) {
    var message = { method: method };
    if (params !== undefined && params !== null) message.params = params;

    var reply;
    try {
      reply = post(message);
    } catch (error) {
      return Promise.reject(fail('INVALID_PARAMS', 'Message could not be sent: ' + String((error && error.message) || error)));
    }

    return reply.then(
      function (envelope) {
        if (envelope && envelope.ok === true) return envelope.result;
        var error = envelope && envelope.error;
        if (error && typeof error.code === 'string') throw error;
        throw fail('INTERNAL_ERROR', 'Native side replied outside the bridge envelope');
      },
      function (error) {
        throw fail('INTERNAL_ERROR', String((error && error.message) || error));
      }
    );
  }

  Object.defineProperty(window, 'shipardNative', {
    value: Object.freeze({ call: call }),
    writable: false,
    configurable: false,
    enumerable: true,
  });
})();
