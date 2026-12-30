// The only file that touches WhatsApp's page. The hooks are filled in after the attachment-point check.
function createAdapter(page) {
  const missing = () => { throw new Error("not attached yet"); };
  return {
    // Provisional: confirm both signs of a login at the checkpoint.
    isLoggedIn: () => Object.keys(page.localStorage).some((k) => k.startsWith("last-wid"))
      || !!page.document.querySelector("#side, #pane-side"),
    hookRead: missing,
    hookTyping: missing,
    hookRevoke: missing,
  };
}
