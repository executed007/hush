// Feature rules. Knows nothing about WhatsApp; the adapter does the attaching.
function createHush(adapter, settings) {
  const ATTACH_LIMIT = 20; // seconds
  const names = ["ticks", "typing", "deleted"];
  const hooks = {
    ticks: () => adapter.hookRead(() => !settings.ticks),
    typing: () => adapter.hookTyping(() => !settings.typing),
    deleted: () => adapter.hookRevoke(() => "apply"),
  };
  const status = {};
  let loggedIn = false;
  let waited = 0;
  const setAll = (value) => names.forEach((n) => { status[n] = value; });
  setAll("loggedOut");

  // Called about once a second by the app. Returns the status of each feature.
  function tick(seconds) {
    let now;
    try {
      now = adapter.isLoggedIn();
    } catch (e) {
      setAll("broken"); // unclear is never treated as logged out, which would show the chats
      loggedIn = false;
      return { ...status };
    }
    if (!now) setAll("loggedOut");
    else if (!loggedIn) { setAll("pending"); waited = 0; }
    else waited += seconds;
    loggedIn = now;
    for (const n of names) {
      if (status[n] !== "pending") continue;
      try {
        if (hooks[n]()) status[n] = "working";
        else if (waited >= ATTACH_LIMIT) status[n] = "broken";
      } catch (e) {
        status[n] = "broken";
      }
    }
    return { ...status };
  }

  return { tick };
}
