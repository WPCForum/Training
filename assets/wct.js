// Whole Child, Together: shared helpers (accessibility modes, storage, database calls).
(function () {
  "use strict";
  var MODE_KEY = "wct-modes-v1";

  function store(key, value) {
    try {
      if (value === undefined) return JSON.parse(localStorage.getItem(key));
      localStorage.setItem(key, JSON.stringify(value));
    } catch (e) { return null; }
  }

  function setupModes() {
    var modes = store(MODE_KEY) || { easy: false, calm: false };
    function apply() {
      document.body.classList.toggle("easy", !!modes.easy);
      document.body.classList.toggle("calm", !!modes.calm);
      var e = document.getElementById("easyToggle"), c = document.getElementById("calmToggle");
      if (e) e.setAttribute("aria-pressed", !!modes.easy);
      if (c) c.setAttribute("aria-pressed", !!modes.calm);
    }
    ["easy", "calm"].forEach(function (m) {
      var b = document.getElementById(m + "Toggle");
      if (b) b.addEventListener("click", function () {
        modes[m] = !modes[m]; store(MODE_KEY, modes); apply();
      });
    });
    apply();
  }

  function speak(text) {
    if (!("speechSynthesis" in window)) return false;
    speechSynthesis.cancel();
    var u = new SpeechSynthesisUtterance(text);
    u.lang = "en-GB"; u.rate = 0.95;
    speechSynthesis.speak(u);
    return true;
  }

  function configured() {
    var c = window.WCT_CONFIG || {};
    return !!(c.supabaseUrl && c.supabaseKey);
  }

  async function rpc(fn, args) {
    var c = window.WCT_CONFIG || {};
    if (!configured()) throw new Error("Live questions aren't switched on yet.");
    var headers = { "apikey": c.supabaseKey, "Content-Type": "application/json" };
    if (/^eyJ/.test(c.supabaseKey)) headers["Authorization"] = "Bearer " + c.supabaseKey;
    var res;
    try {
      res = await fetch(c.supabaseUrl.replace(/\/$/, "") + "/rest/v1/rpc/" + fn, {
        method: "POST", headers: headers, body: JSON.stringify(args || {})
      });
    } catch (e) {
      throw new Error("Couldn't connect. Check the Wi-Fi or mobile signal and try again.");
    }
    var text = await res.text();
    var data = null;
    try { data = text ? JSON.parse(text) : null; } catch (e) { data = null; }
    if (!res.ok) {
      var msg = data && data.message ? data.message : "Something went wrong (" + res.status + ").";
      var err = new Error(msg);
      err.code = data && data.code;
      throw err;
    }
    return data;
  }

  function param(name) {
    return new URLSearchParams(location.search).get(name);
  }

  window.WCT = { store: store, setupModes: setupModes, speak: speak, rpc: rpc,
                 configured: configured, param: param };
})();
