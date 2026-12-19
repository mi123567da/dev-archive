window.__ModuleLoader__.load({
  id: 'dsh-whale-widget',
  factory: function () {
    var module = { exports: {} };
    var exports = module.exports;
    // Gemini rides the same "not GPT" side of the desk as DeepSeek, so the
    // whale accepts either family instead of going blank on a Gemini model.
    var PROVIDER = /^(?:deepseek(?:-account|-official)?|antigravity|gemini(?:-[a-z]+)?)$/i;
    var MODEL = /(?:^|[/\s_-])(?:deepseek|gemini)(?!(?:[\s_-]+compatible)\b)(?:$|[/\s_-]|v?\d)/i;

    // A directory that has not resolved its selection yet is not evidence of
    // some other provider. Without this the widget stays invisible right after
    // a reload, when the binding exists but carries no model yet.
    function isKnownSelection(snapshot) {
      var current = snapshot && snapshot.current;
      return !!current && typeof current.provider === 'string' && current.provider.trim() !== '' &&
        typeof current.model === 'string' && current.model.trim() !== '';
    }

    // Only the current session selection and its exact catalog model count.
    // Provider display names and global defaults are deliberately not consulted.
    function isDeepSeekSelection(snapshot) {
      var current = snapshot && snapshot.current;
      if (!current || typeof current.provider !== 'string' || !current.provider.trim() ||
          typeof current.model !== 'string' || !current.model.trim()) return false;
      if (PROVIDER.test(current.provider) || MODEL.test(current.model)) return true;
      var groups = Array.isArray(snapshot.groups) ? snapshot.groups : [];
      for (var i = 0; i < groups.length; i++) {
        if (!groups[i] || groups[i].id !== current.provider) continue;
        var models = Array.isArray(groups[i].models) ? groups[i].models : [];
        for (var j = 0; j < models.length; j++) {
          var model = models[j];
          if (model && model.id === current.model && typeof model.name === 'string' && MODEL.test(model.name)) return true;
        }
      }
      return false;
    }

    // uiSession.current tracks the main-view retained binding, not the default
    // model and not whichever background conversation happened to emit an event.
    function watchEligibility(ctx, publish, timers) {
      var closed = false;
      var binding = null;
      var directory = null;
      var releaseDirectory = null;
      var retry = null;
      var retryIndex = 0;
      var delays = [60, 240, 540, 960, 1500, 3000, 3000];
      var activeSource = ctx.uiSession.current;
      function clearDirectory() {
        if (releaseDirectory) releaseDirectory();
        releaseDirectory = null;
        directory = null;
        if (retry !== null) timers.clear(retry);
        retry = null;
      }
      function readDirectory() {
        if (closed || !directory) return;
        try {
          var state = directory.store.getSnapshot();
          publish(!isKnownSelection(state) || isDeepSeekSelection(state));
        } catch (_) { publish(true); }
      }
      function resolveDirectory() {
        if (closed || !binding || !binding.key) return;
        try {
          directory = ctx.modelDirectories.directoryFor(binding.key);
          if (!directory || !directory.store || typeof directory.store.subscribe !== 'function') throw new Error('directory unavailable');
          releaseDirectory = directory.store.subscribe(readDirectory);
          readDirectory();
          if (typeof directory.load === 'function') Promise.resolve(directory.load()).catch(function () {});
          return;
        } catch (_) {
          clearDirectory();
          publish(false);
        }
        if (retryIndex < delays.length) retry = timers.set(function () {
          retry = null;
          resolveDirectory();
        }, delays[retryIndex++]);
      }
      function syncBinding() {
        if (closed) return;
        var next;
        try { next = activeSource.getSnapshot(); } catch (_) { next = null; }
        if (next === binding && directory) { readDirectory(); return; }
        clearDirectory();
        binding = next;
        retryIndex = 0;
        publish(false);
        resolveDirectory();
      }
      publish(false);
      var releaseActive = activeSource.subscribe(syncBinding);
      syncBinding();
      return function () {
        closed = true;
        releaseActive();
        clearDirectory();
        publish(false);
      };
    }

    exports.inject = ['uiSession', 'modelDirectories', 'sessions', 'remote', 'remote.session'];
    exports.apply = function (ctx) {
      ctx.effect(function () {
        var owner = {};
        window.__dshWhaleModelGateOwner = owner;
        function publish(allowed) {
          if (window.__dshWhaleModelGateOwner !== owner) return;
          var next = allowed === true;
          if (window.__dshWhaleModelEligible === next) return;
          window.__dshWhaleModelEligible = next;
          window.dispatchEvent(new CustomEvent('dsh-whale/model-eligibility', { detail: { allowed: next } }));
        }
        var release = watchEligibility(ctx, publish, {
          set: function (fn, delay) { return setTimeout(fn, delay); },
          clear: function (id) { clearTimeout(id); },
        });
        return function () {
          release();
          if (window.__dshWhaleModelGateOwner === owner) delete window.__dshWhaleModelGateOwner;
        };
      }, 'whale: active-model eligibility');
    };
    exports.__internals = { isDeepSeekSelection: isDeepSeekSelection, watchEligibility: watchEligibility };
    return module.exports;
  },
});
